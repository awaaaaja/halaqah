import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';

export const reviewFixture = JSON.parse(await readFile(new URL('./tahfidz_review_fixture.json', import.meta.url),'utf8'));
const submitSql = 'select tahfidz_submit_review_v1($1,$2,$3::jsonb,$4,$5,$6::jsonb) as value';
export const resolveSql = 'select tahfidz_resolve_review_v1($1,$2,$3,$4,$5,$6) as value';

export async function startListeningSession(fixture, listener = fixture.first) {
  const { reciter, asActor, create, transition, claim } = fixture;
  const issued = await asActor(reciter, async () => {
    const draft = await create();
    return transition('issue_pairing',draft.session_id,0);
  });
  const claimed = await asActor(listener, () => claim(issued.qr_payload));
  assert.equal(claimed.ok,true);
  const id = issued.session.session_id;
  const firstConfirmation = await asActor(reciter, () => transition('confirm_pairing',id,claimed.session.revision));
  return asActor(listener, async () => {
    const secondConfirmation = await transition('confirm_pairing',id,firstConfirmation.revision);
    return transition('start_session',id,secondConfirmation.revision);
  });
}

export async function submitListeningReview(db, sessionId, revision, outcomes, requestId = randomUUID(),
  comment = null, scores = null) {
  return (await db.query(submitSql,[sessionId,revision,JSON.stringify(outcomes),requestId,comment,scores])).rows[0].value;
}

export async function replayTahfidzReview(db) {
  const pairing = await pairingFixture(db);
  const { asActor, reciter, first: listener, second: outsider, target, get } = pairing;
  const { initial, revised, counts } = reviewFixture;
  const started = await startListeningSession(pairing);
  const id = started.session_id;
  const submit = (session, revision, outcomes, request, comment, scores) =>
    submitListeningReview(db,session,revision,outcomes,request,comment,scores);
  const resolve = async (session, revision, assessment, decision, request = randomUUID(), reason = null) =>
    (await db.query(resolveSql,[session,revision,assessment,decision,request,reason])).rows[0].value;
  const count = async (sql, params = []) => (await db.query(sql,params)).rows[0].n;
  const progressRows = async () => (await db.query(
    "select ayah_no,practice_state,first_verified_at,last_verified_at,last_tested_at,needs_revision from tahfidz_ayah_progress where user_id=$1 order by ayah_no",
    [reciter],
  )).rows;

  await db.query(`update tahfidz_sessions set created_at=created_at-interval '12 minutes',
    paired_at=paired_at-interval '12 minutes', started_at=date_trunc('second', started_at-interval '12 minutes') + interval '1 second',
    reciter_confirmed_at=reciter_confirmed_at-interval '12 minutes',
    listener_confirmed_at=listener_confirmed_at-interval '12 minutes' where id=$1`,[id]);
  await asActor(reciter, () => db.query(
    "select tahfidz_save_practice_v1($1,2::smallint,139::smallint,'ready',$2)",[target.target_id,randomUUID()],
  ));
  assert.equal(await count('select count(*)::int as n from tahfidz_ayah_progress where user_id=$1 and first_verified_at is not null',[reciter]),0);
  const legacyFingerprint = () => db.query(`select
    (select md5(jsonb_agg(to_jsonb(a) order by id)::text) from attendances a) as attendance,
    (select md5(jsonb_agg(to_jsonb(w) order by id)::text) from daily_worship_logs w) as worship,
    (select md5(jsonb_agg(to_jsonb(p) order by id)::text) from penilaian_asa p) as asa`);
  const baseline = await legacyFingerprint();

  await asActor(null, () => assert.rejects(submit(id,started.revision,initial),{ code:'42501' }));
  await asActor(reciter, () => assert.rejects(submit(id,started.revision,initial),{ message:'FORBIDDEN' }));
  await asActor(outsider, async () => {
    await assert.rejects(submit(id,started.revision,initial),{ message:'NOT_FOUND' });
    await assert.rejects(resolve(id,started.revision,randomUUID(),'accept'),{ message:'NOT_FOUND' });
  });
  const submitKey = randomUUID();
  const first = await asActor(listener, async () => {
    await assert.rejects(db.query('select * from tahfidz_assessments'),{ code:'42501' });
    await assert.rejects(db.query('update tahfidz_assessment_ayahs set result=$1',['passed']),{ code:'42501' });
    await assert.rejects(db.query(`select tahfidz_submit_review_v1(p_session_id=>$1,p_expected_revision=>$2,
      p_outcomes=>$3::jsonb,p_request_id=>$4,p_reviewer_id=>$5::uuid,p_passed_count=>2)`,
      [id,started.revision,JSON.stringify(initial),randomUUID(),outsider]),{ code:'42883' });
    for (const invalid of [
      null, {}, initial.slice(0,2), [initial[0],initial[0],initial[2]],
      [initial[0],initial[1],{...initial[2],ayah_no:142}],
      [initial[0],{...initial[1],surah_no:3},initial[2]],
      [initial[0],null,initial[2]],
      [initial[0],{...initial[1],ayah_no:'140'},initial[2]],
      [initial[0],{...initial[1],result:'complete'},initial[2]],
      [initial[0],{...initial[1],passed_count:3},initial[2]],
    ]) {
      await assert.rejects(submit(id,started.revision,invalid),{ message:'INVALID_ASSESSMENT' });
    }
    await assert.rejects(submit(id,started.revision,initial,randomUUID(),'X'.repeat(2001)),{ message:'INVALID_ASSESSMENT' });
    await assert.rejects(submit(id,started.revision,initial,randomUUID(),null,'{"tajwid":100}'),{ message:'INVALID_ASSESSMENT' });
    const reviewed = await submit(id,started.revision,initial,submitKey,'  QA awal  ');
    assert.equal(reviewed.status,'reviewed');
    assert.equal(reviewed.review.version,1);
    assert.equal(reviewed.review.comment,'QA awal');
    assert.equal(reviewed.review.scores,null);
    assert.equal(reviewed.rubric,null);
    assert.equal(reviewed.review.final_score,null);
    assert.equal(reviewed.review.coverage_pct,null);
    assert.equal(reviewed.review.exam_passed,null);
    assert.equal(reviewed.duration_seconds,Math.floor((Date.parse(reviewed.ended_at)-Date.parse(reviewed.started_at))/1000));
    assert.ok(reviewed.duration_seconds >= 719);
    for (const [key,value] of Object.entries(counts)) assert.equal(reviewed.review[key],value);
    assert.deepEqual(await submit(id,started.revision,[...initial].reverse(),submitKey,'QA awal'),reviewed);
    await assert.rejects(submit(id,started.revision,revised,submitKey,'QA awal'),{ message:'IDEMPOTENCY_CONFLICT' });
    await assert.rejects(submit(id,reviewed.revision,revised),{ message:'INVALID_STATE' });
    return reviewed;
  });
  assert.equal((await progressRows()).length,1);
  assert.equal((await progressRows())[0].last_tested_at,null);
  await asActor(listener,
    () => assert.rejects(resolve(id,first.revision,first.review.assessment_id,'accept'),{message:'FORBIDDEN'}));
  const disputeRequest = randomUUID();
  const disputed = await asActor(reciter, async () => {
    const visible = await get(id);
    assert.equal(visible.target_id,target.target_id);
    assert.deepEqual(visible.review,first.review);
    await assert.rejects(resolve(id,first.revision,first.review.assessment_id,'dispute'),{ message:'INVALID_RESOLUTION' });
    const rejected = await resolve(id,first.revision,first.review.assessment_id,'dispute',disputeRequest,'  Tolong cek ayat pertama  ');
    assert.equal(rejected.status,'disputed');
    assert.equal(rejected.review.resolution.reason,'Tolong cek ayat pertama');
    assert.deepEqual(await resolve(id,first.revision,first.review.assessment_id,'dispute',disputeRequest,'Tolong cek ayat pertama'),rejected);
    return rejected;
  });
  assert.equal((await progressRows())[0].first_verified_at,null);
  const resubmitted = await asActor(listener, () => submit(id,disputed.revision,revised,randomUUID(),'QA revisi'));
  assert.equal(resubmitted.review.version,2);
  assert.notEqual(resubmitted.review.assessment_id,first.review.assessment_id);
  assert.equal(resubmitted.ended_at,first.ended_at);
  assert.equal(resubmitted.duration_seconds,first.duration_seconds);
  assert.equal(resubmitted.review.resolution,null);
  assert.deepEqual(await asActor(listener,
    () => submit(id,started.revision,initial,submitKey,'QA awal')),resubmitted);
  assert.equal((await progressRows())[0].last_tested_at,null);
  assert.equal(await count('select count(*)::int as n from tahfidz_assessments where session_id=$1',[id]),2);
  await assert.rejects(db.query('update tahfidz_assessments set comment=null where id=$1',[first.review.assessment_id]),
    { message:'IMMUTABLE_REVIEW' });
  await assert.rejects(db.query("update tahfidz_assessment_ayahs set result='passed' where assessment_id=$1",[first.review.assessment_id]),
    { message:'IMMUTABLE_REVIEW' });
  await assert.rejects(db.query("update tahfidz_assessment_resolutions set reason='Ubah alasan' where assessment_id=$1",
    [first.review.assessment_id]),{ message:'IMMUTABLE_REVIEW' });
  await asActor(reciter,
    () => assert.rejects(resolve(id,resubmitted.revision,first.review.assessment_id,'accept'),{ message:'STALE_ASSESSMENT' }));
  await db.query("update profiles set status_akun='nonaktif' where id=$1",[listener]);
  await asActor(reciter,
    () => assert.rejects(resolve(id,resubmitted.revision,resubmitted.review.assessment_id,'accept'),{ message:'FORBIDDEN' }));
  await db.query("update profiles set status_akun='aktif' where id=$1",[listener]);

  const acceptKey = randomUUID();
  const accept = () => resolve(id,resubmitted.revision,resubmitted.review.assessment_id,'accept',acceptKey);
  // Inject a projection failure only for this synthetic reciter on the disposable database.
  await db.exec(`alter table tahfidz_ayah_progress add constraint qa_reject_review_projection
    check (user_id <> '${reciter}' or last_tested_at is null)`);
  try {
    await asActor(reciter, () => assert.rejects(accept(),{ code:'23514' }));
    const rolledBack = await asActor(reciter, () => get(id));
    assert.equal(rolledBack.status,'reviewed');
    assert.equal(rolledBack.final_assessment_id,null);
    assert.equal(rolledBack.completed_at,null);
    assert.equal(rolledBack.review.resolution,null);
    assert.equal(await count('select count(*)::int as n from tahfidz_request_log where actor_id=$1 and request_id=$2',[reciter,acceptKey]),0);
    assert.equal((await progressRows())[0].last_tested_at,null);
  } finally {
    await db.exec('alter table tahfidz_ayah_progress drop constraint qa_reject_review_projection');
  }

  const complete = await asActor(reciter, async () => {
    const accepted = await accept();
    assert.equal(accepted.status,'completed');
    assert.equal(accepted.final_assessment_id,resubmitted.review.assessment_id);
    assert.equal(accepted.review.resolution.decision,'accept');
    assert.ok(Date.parse(accepted.completed_at) >= Date.parse(accepted.reviewed_at));
    assert.deepEqual(await accept(),accepted);
    await assert.rejects(resolve(id,resubmitted.revision,resubmitted.review.assessment_id,'dispute',acceptKey,'Ubah'),
      { message:'IDEMPOTENCY_CONFLICT' });
    return accepted;
  });
  assert.deepEqual((await asActor(listener, () => get(id))).review,complete.review);
  const rows = await progressRows();
  assert.deepEqual(rows.map(v=>v.ayah_no),[139,140]);
  assert.equal(rows[0].practice_state,'ready');
  assert.ok(rows[0].first_verified_at && rows[0].last_verified_at);
  assert.equal(rows[0].needs_revision,false);
  assert.equal(rows[1].first_verified_at,null);
  assert.equal(rows[1].needs_revision,true);

  // Accept overlapping reviews out of order; latest tested evidence follows ended_at, not acceptance order.
  const older = await startListeningSession(pairing);
  const oldReviewed = await asActor(listener, () => submit(older.session_id,older.revision,revised));
  const newer = await startListeningSession(pairing);
  const newReviewed = await asActor(listener, () => submit(newer.session_id,newer.revision,initial));
  await asActor(reciter, async () => {
    await resolve(newer.session_id,newReviewed.revision,newReviewed.review.assessment_id,'accept');
    await resolve(older.session_id,oldReviewed.revision,oldReviewed.review.assessment_id,'accept');
  });
  const afterReordered = await progressRows();
  assert.equal(afterReordered[0].needs_revision,true);
  assert.equal(afterReordered[1].needs_revision,false);
  assert.ok(afterReordered[0].first_verified_at && afterReordered[0].last_verified_at);

  const unresolved = await startListeningSession(pairing);
  await asActor(listener, () => submit(unresolved.session_id,unresolved.revision,revised));
  await db.query('delete from auth.users where id=$1',[listener]);
  assert.equal((await asActor(reciter, () => get(unresolved.session_id))).status,'cancelled');
  assert.equal((await asActor(reciter, () => get(id))).status,'completed');
  assert.equal(await count('select count(*)::int as n from tahfidz_assessments where session_id=$1 and reviewer_id is not null',[id]),0);
  const after = await legacyFingerprint();
  assert.deepEqual(after.rows,baseline.rows);
  await db.exec('update tahfidz_config set enabled=false,pairing_enabled=false,pilot_only=true');
  console.log('Tahfidz listening review verified: exact outcomes, immutable revisions, scoped dispute/accept, atomic rollback and deterministic projection.');
}
