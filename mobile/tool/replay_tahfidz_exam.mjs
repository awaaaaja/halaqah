import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';
import { resolveSql, submitListeningReview } from './replay_tahfidz_review.mjs';

const golden = JSON.parse(await readFile(new URL('./tahfidz_exam_fixture.json',import.meta.url),'utf8'));
const invalidClaim = { ok:false,error:'PAIRING_INVALID' };

export async function replayTahfidzExam(db) {
  const value = async (sql,params = []) => (await db.query('select '+sql+' as value',params)).rows[0].value;
  const { rows:[defaults] } = await db.query(`
    select c.exam_enabled,c.mentor_exam_assignment_enabled,r.version,r.id,
      r.tajwid_weight::int,r.fluency_weight::int,r.mad_weight::int,r.passing_score::int,r.min_coverage_pct::int
    from tahfidz_config c join tahfidz_rubrics r on r.id=c.active_rubric_id
  `);
  const { id:initialRubric, ...settings } = defaults;
  assert.deepEqual(settings,{exam_enabled:false,mentor_exam_assignment_enabled:false,version:1,
    tajwid_weight:1,fluency_weight:1,mad_weight:1,passing_score:75,min_coverage_pct:100});
  const secured = await value(`(
    select count(*)::int from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname in ('tahfidz_rubrics','tahfidz_examiner_assignments','tahfidz_exam_admin_requests')
      and c.relrowsecurity
      and not has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE')
      and not has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE')
  )`);
  assert.equal(secured,3);
  const asaFingerprint = () => value("(select md5(jsonb_agg(to_jsonb(a) order by id)::text) from penilaian_asa a)");
  const beforeAsa = await asaFingerprint();
  for (const row of golden.boundaries) {
    const outcomes = row.allPassed ? golden.sample.map(v=>({...v,result:'passed'})) : golden.sample;
    const { rows:[actual] } = await db.query(
      'select * from tahfidz_score_exam($1,$2::jsonb,$3::jsonb)',[initialRubric,JSON.stringify(row.scores),JSON.stringify(outcomes)]);
    assert.equal(Number(actual.final_score),row.final);
    assert.equal(Number(actual.coverage_pct),row.coverage);
    assert.equal(actual.exam_passed,row.passed);
  }

  const { pilot,outside,reciter,first:examiner,second:unassigned,wrongGroup,mentor,operator,asActor,
    create,transition,claim,get } = await pairingFixture(db);
  const examine = (request = randomUUID()) => create(request,139,140,'ikhtibar','exam');
  const assign = (id,group,enabled,key = randomUUID()) =>
    value('tahfidz_set_examiner_v1($1,$2,$3,$4)',[id,group,enabled,key]);
  const config = (enabled,delegate,key = randomUUID()) =>
    value('tahfidz_set_exam_config_v1($1,$2,$3)',[enabled,delegate,key]);
  const rubric = (weights,passing,coverage,key = randomUUID()) =>
    value('tahfidz_create_rubric_v1($1,$2,$3,$4,$5,$6)',[...weights,passing,coverage,key]);
  const capabilities = () => value('tahfidz_get_capabilities_v1()');
  const submit = (session,revision,outcomes,scores,key = randomUUID()) =>
    submitListeningReview(db,session,revision,outcomes,key,null,scores == null ? null : JSON.stringify(scores));
  const confirmBoth = (session,revision) => asActor(reciter,
    () => transition('confirm_pairing',session,revision))
    .then(first => asActor(examiner, () => transition('confirm_pairing',session,first.revision)));

  await asActor(null, () => assert.rejects(assign(examiner,pilot,true),{code:'42501'}));
  await asActor(reciter, async () => {
    await assert.rejects(examine(),{message:'EXAM_UNAVAILABLE'});
    await assert.rejects(create(randomUUID(),139,140,'ikhtibar','listening'),{message:'INVALID_SESSION_MODE'});
    await assert.rejects(assign(examiner,pilot,true),{message:'FORBIDDEN'});
  });
  await asActor(mentor, async () => {
    await assert.rejects(assign(examiner,pilot,true),{message:'FORBIDDEN'});
    await assert.rejects(config(true,true),{message:'FORBIDDEN'});
    await assert.rejects(rubric([1,1,1],75,100),{message:'FORBIDDEN'});
  });
  await asActor(operator, async () => {
    await assert.rejects(db.query('select * from tahfidz_rubrics'),{code:'42501'});
    await assert.rejects(db.query("select tahfidz_rubric_projection($1)",[initialRubric]),{code:'42501'});
    await assert.rejects(rubric([0,0,0],75,100),{message:'INVALID_RUBRIC'});
    await assert.rejects(rubric([1,1,1],101,100),{message:'INVALID_RUBRIC'});
    await assert.rejects(rubric([1,1,1],75,101),{message:'INVALID_RUBRIC'});
    await assert.rejects(assign(wrongGroup,pilot,true),{message:'INVALID_EXAMINER_SCOPE'});
    await assign(wrongGroup,outside,true);
    const flagKey = randomUUID();
    const enabled = await config(true,true,flagKey);
    assert.deepEqual(await config(true,true,flagKey),enabled);
    await assert.rejects(config(false,true,flagKey),{message:'IDEMPOTENCY_CONFLICT'});
  });

  const draft = await asActor(reciter,examine);
  assert.equal(draft.rubric.version,1);
  assert.equal(draft.ayahs.length,2);
  const ready = await asActor(reciter, () => transition('issue_pairing',draft.session_id,0));
  for (const actor of [unassigned,mentor,wrongGroup]) {
    await asActor(actor, async () => assert.deepEqual(await claim(ready.qr_payload),invalidClaim));
  }
  await asActor(unassigned, async () => assert.equal((await capabilities()).can_exam,false));
  const grantRequest = randomUUID();
  const initialAssignment = await asActor(mentor, async () => {
    await assert.rejects(assign(wrongGroup,outside,true),{message:'FORBIDDEN'});
    await assert.rejects(assign(mentor,pilot,true),{message:'FORBIDDEN'});
    const result = await assign(examiner,pilot,true,grantRequest);
    assert.deepEqual(await assign(examiner,pilot,true,grantRequest),result);
    assert.deepEqual(await assign(examiner,pilot,true),result);
    return result;
  });
  await asActor(operator, () => assign(examiner,pilot,false));
  await asActor(examiner, async () => assert.deepEqual(await claim(ready.qr_payload),invalidClaim));
  const assignment = await asActor(operator, () => assign(examiner,pilot,true));
  assert.notEqual(assignment.assignment_id,initialAssignment.assignment_id);
  const paired = await asActor(examiner, async () => {
    assert.equal((await capabilities()).can_exam,true);
    return (await claim(ready.qr_payload)).session;
  });
  const confirmed = await confirmBoth(draft.session_id,paired.revision);
  const revokeKey = randomUUID();
  await asActor(operator, () => assign(examiner,pilot,false,revokeKey));
  await asActor(examiner, async () => {
    assert.equal((await capabilities()).can_exam,false);
    await assert.rejects(transition('start_session',draft.session_id,confirmed.revision),{message:'EXAMINER_REQUIRED'});
  });
  await asActor(operator, async () => {
    const granted = await assign(examiner,pilot,true);
    assert.notEqual(granted.assignment_id,assignment.assignment_id);
    assert.equal((await assign(examiner,pilot,false,revokeKey)).assignment_id,assignment.assignment_id);
  });
  const started = await asActor(examiner, () => transition('start_session',draft.session_id,confirmed.revision));
  const upgraded = await asActor(operator, async () => {
    const key = randomUUID();
    const result = await rubric([1,2,1],90,50,key);
    assert.equal(result.version,2);
    const retry = await rubric([1,2,1],90,50,key);
    assert.deepEqual(retry,result);
    await assert.rejects(rubric([1,2,1],95,50,key),{message:'IDEMPOTENCY_CONFLICT'});
    return result;
  });
  await assert.rejects(db.query('update tahfidz_rubrics set passing_score=0 where id=$1',[initialRubric]),
    {message:'IMMUTABLE_RUBRIC'});
  await assert.rejects(db.query('delete from tahfidz_rubrics where id=$1',[initialRubric]),
    {message:'IMMUTABLE_RUBRIC'});
  await assert.rejects(db.query('update tahfidz_sessions set rubric_id=$1 where id=$2',[upgraded.rubric_id,draft.session_id]),
    {message:'IMMUTABLE_RUBRIC'});

  const attemptSubmit = (scores,key = randomUUID()) => submit(draft.session_id,started.revision,golden.sample,scores,key);
  await asActor(operator, () => assign(examiner,pilot,false));
  await asActor(examiner, () => assert.rejects(attemptSubmit(golden.sampleScores),{message:'EXAMINER_REQUIRED'}));
  await asActor(operator, () => assign(examiner,pilot,true));
  await db.query('update profiles set group_id=$2 where id=$1',[examiner,outside]);
  await asActor(examiner, () => assert.rejects(attemptSubmit(golden.sampleScores),{message:'FORBIDDEN'}));
  await db.query('update profiles set group_id=$2 where id=$1',[examiner,pilot]);
  await asActor(operator, () => config(false,true));
  await asActor(examiner, () => assert.rejects(attemptSubmit(golden.sampleScores),{message:'EXAMINER_REQUIRED'}));
  await asActor(operator, () => config(true,true));
  const reviewed = await asActor(examiner, async () => {
    for (const scores of [
      null, [], {tajwid:85,mad:80},
      {...golden.sampleScores,tajwid:-1}, {...golden.sampleScores,mad:101},
      {...golden.sampleScores,fluency:85.5}, {...golden.sampleScores,tajwid:'85'},
      {...golden.sampleScores,final_score:100},
    ]) {
      await assert.rejects(attemptSubmit(scores),{message:'INVALID_EXAM_SCORES'});
    }
    const key = randomUUID();
    const result = await attemptSubmit(golden.sampleScores,key);
    assert.deepEqual(await attemptSubmit(golden.sampleScores,key),result);
    await assert.rejects(attemptSubmit({...golden.sampleScores,mad:81},key),{message:'IDEMPOTENCY_CONFLICT'});
    return result;
  });
  assert.equal(reviewed.rubric.version,1);
  assert.equal(reviewed.review.final_score,85);
  assert.equal(reviewed.review.coverage_pct,50);
  assert.equal(reviewed.review.exam_passed,false);
  assert.equal(reviewed.review.tested_count,2);
  await asActor(operator, () => assign(examiner,pilot,false));
  const completed = await asActor(reciter, async () => (await db.query(resolveSql,
    [draft.session_id,reviewed.revision,reviewed.review.assessment_id,'accept',randomUUID(),null])).rows[0].value);
  assert.equal(completed.review.exam_passed,false);
  assert.equal(await value('(select count(*)::int from tahfidz_ayah_progress where user_id=$1 and first_verified_at is not null)',[reciter]),1);

  await asActor(operator, () => assign(examiner,pilot,true));
  const next = await asActor(reciter, async () => {
    const session = await examine();
    return transition('issue_pairing',session.session_id,session.revision);
  });
  const nextPair = await asActor(examiner, () => claim(next.qr_payload));
  const nextConfirm = await confirmBoth(next.session.session_id,nextPair.session.revision);
  const nextReviewed = await asActor(examiner, async () => {
    const running = await transition('start_session',next.session.session_id,nextConfirm.revision);
    return submit(running.session_id,running.revision,golden.sample,{tajwid:80,fluency:100,mad:100});
  });
  assert.equal(nextReviewed.rubric.version,2);
  assert.equal(nextReviewed.review.final_score,95);
  assert.equal(nextReviewed.review.coverage_pct,50);
  assert.equal(nextReviewed.review.exam_passed,true);
  assert.equal((await asActor(reciter, () => get(draft.session_id))).review.final_score,85);

  const precise = await asActor(operator, () => rubric([1,1,1],75,66.67));
  const thirds = [...golden.sample, {...golden.sample[0],ayah_no:141}];
  const { rows:[justBelow] } = await db.query('select * from tahfidz_score_exam($1,$2::jsonb,$3::jsonb)',
    [precise.rubric_id,JSON.stringify(golden.sampleScores),JSON.stringify(thirds)]);
  assert.equal(Number(justBelow.coverage_pct),66.67);
  assert.equal(justBelow.exam_passed,false);
  assert.equal(await asaFingerprint(),beforeAsa);
  console.log('Tahfidz exam verified: scoped assignment, revocation at claim/start/submit, integer boundaries, sample coverage, immutable rubric snapshots, and independent ASA.');
}
