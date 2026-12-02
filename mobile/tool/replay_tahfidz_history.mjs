import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { parseTahfidzHistoryPage } from '../../src/lib/tahfidz/history.js';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';
import { resolveSql,startListeningSession,submitListeningReview } from './replay_tahfidz_review.mjs';

const golden = JSON.parse(await readFile(new URL('./tahfidz_history_fixture.json',import.meta.url),'utf8'));
const verses = (start,...outcomes) => outcomes.map((result,i)=>({surah_no:2,ayah_no:start+i,result}));

export async function replayTahfidzHistory(db) {
  const portalPage = parseTahfidzHistoryPage(golden.page);
  assert.equal(portalPage.items[0].testedAyahs,2);
  assert.equal(portalPage.nextCursor.createdAt,'2026-12-01T17:00:00.123456+00:00');
  assert.equal(parseTahfidzHistoryPage({...golden.page,next_cursor:{...golden.page.next_cursor,created_at:'2026-12-01T17:00:00Z'}}),null);
  const value = async (sql,params = []) => (await db.query('select '+sql+' as value',params)).rows[0].value;
  const fixture = await pairingFixture(db);
  const { reciter,first,second,wrongGroup,operator,asActor,create,transition,claim,get,target } = fixture;
  const dashboard = () => value('tahfidz_get_dashboard_v1()');
  const history = (role, cursor=null, limit=20, from=null, to=null, juz=null, mode=null, activity=null) =>
    value('tahfidz_list_history_v1($1,$2::jsonb,$3,$4,$5,$6::smallint,$7,$8)',
      [role,cursor===null?null:JSON.stringify(cursor),limit,from,to,juz,mode,activity]);
  const progress = (id,after=null,limit=100) =>
    value('tahfidz_get_target_progress_v1($1,2::smallint,$2,$3)',[id,after,limit]);
  const remove = (session,reason,key=randomUUID()) =>
    value('tahfidz_void_session_v1($1,$2,$3,$4)',[session.session_id,session.revision,reason,key]);
  const replace = (original,targetId,key=randomUUID()) =>
    value('tahfidz_create_replacement_v1($1,$2,$3)',[original,targetId,key]);
  const readAyah = (id,ayah) => asActor(reciter,
    async () => (await progress(id,ayah+6,1)).ayahs[0]);
  const finalise = async (started,listener,outcomes) => {
    const reviewed = await asActor(listener, () => submitListeningReview(db,started.session_id,started.revision,
      outcomes,randomUUID(),'Komentar fixture privat'));
    const input = [started.session_id,reviewed.revision,reviewed.review.assessment_id,'accept',randomUUID(),null];
    return asActor(reciter,async () => {
      const accepted = (await db.query(resolveSql,input)).rows[0].value;
      assert.deepEqual((await db.query(resolveSql,input)).rows[0].value,accepted);
      return accepted;
    });
  };
  const finish = async (listener,start,outcomes,type='murajaah',targetId=target.target_id) => {
    const scoped = {...fixture,create:()=>value(
      "tahfidz_create_session_v1($1,2::smallint,$2::smallint,$3::smallint,$4,'listening',$5)",
      [targetId,start,start+outcomes.length-1,type,randomUUID()])};
    return finalise(await startListeningSession(scoped,listener),listener,verses(start,...outcomes));
  };
  async function expectMetrics(label) {
    const d = await asActor(reciter,dashboard);
    const {completed_sessions,distinct_peers,tested_ayahs} = d.activity.reciter;
    assert.deepEqual({completed_sessions,distinct_peers,tested_ayahs,verified_ayahs:d.verified_ayahs},golden.metrics[label]);
  }

  await asActor(reciter, () => db.query("select tahfidz_save_practice_v1($1,2::smallint,139::smallint,'ready',$2)",
    [target.target_id,randomUUID()]));
  const a = await finish(first,139,['passed','passed','retry'],'ziyadah');
  const b = await finish(first,139,['retry','passed','not_tested']);
  const c = await finish(second,140,['retry','passed']);
  const cancelled = await asActor(reciter,async () => {
    const draft=await create();
    return transition('cancel_session',draft.session_id,draft.revision);
  });
  // Make A and B tie on the complete microsecond-precision cursor key.
  await db.query("update tahfidz_sessions set created_at='2020-12-01T17:00:00.123456Z' where id in ($1,$2)",
    [a.session_id,b.session_id]);
  await db.query("update tahfidz_sessions set created_at='2020-12-01T16:59:59.999999Z' where id in ($1,$2)",
    [c.session_id,cancelled.session_id]);
  await expectMetrics('before_void');
  await asActor(first,async () => {
    const d = await dashboard();
    assert.equal(d.activity.listener.completed_sessions,2);
    assert.equal(d.activity.listener.distinct_peers,1);
    assert.equal(d.activity.listener.tested_ayahs,5);
    assert.equal((await history('listener')).items.length,2);
    assert.equal((await history('reciter')).items.length,0);
  });
  await asActor(wrongGroup,async () => {
    assert.equal((await history('reciter')).items.length,0);
    assert.equal((await dashboard()).verified_ayahs,0);
    await assert.rejects(progress(target.target_id),{message:'NOT_FOUND'});
  });
  await asActor(null,() => assert.rejects(history('reciter'),{code:'42501'}));
  await asActor(reciter,async () => {
    await assert.rejects(history('any'),{message:'INVALID_HISTORY_FILTER'});
    await assert.rejects(history('reciter',null,101),{message:'INVALID_HISTORY_FILTER'});
    await assert.rejects(history('reciter',null,10,'2020-12-03','2020-12-02'),{message:'INVALID_HISTORY_FILTER'});
    await assert.rejects(history('reciter',{created_at:'2026-12-01T17:00:00',session_id:a.session_id}),{message:'INVALID_CURSOR'});
    const page = await history('reciter',null,1,'2020-12-02','2020-12-02',1,'listening');
    assert.ok(parseTahfidzHistoryPage(page));
    assert.ok(page.next_cursor.created_at.includes('.123456'));
    const next = await history('reciter',page.next_cursor,1,'2020-12-02','2020-12-02',1,'listening');
    assert.equal(next.next_cursor,null);
    assert.deepEqual([page.items[0].session_id,next.items[0].session_id],[a.session_id,b.session_id].sort().reverse());
    assert.equal((await history('reciter',null,5,'2020-12-02','2020-12-02',2)).items.length,0);
    const filtered = await history('reciter',null,5,'2020-12-02','2020-12-02',1,'listening','murajaah');
    assert.deepEqual(filtered.items.map(x=>x.session_id),[b.session_id]);
    const versesPage = await progress(target.target_id,145,2);
    assert.deepEqual(versesPage.ayahs.map(x=>x.ayah_no),[139,140]);
    const following = await progress(target.target_id,versesPage.next_cursor,1);
    assert.equal(following.ayahs[0].ayah_no,141);
    assert.equal(versesPage.ayahs[0].practice_state,'ready');
    assert.equal(versesPage.ayahs[0].first_verified_at,a.completed_at);
    assert.equal(versesPage.ayahs[0].last_tested_at,b.ended_at);
    assert.equal(versesPage.ayahs[0].needs_revision,true);
    const cancelledSummary = (await history('reciter')).items.find(x=>x.session_id===cancelled.session_id);
    assert.equal(cancelledSummary.tested_ayahs,null);
    assert.equal(cancelledSummary.is_valid_evidence,false);
    await assert.rejects(remove(a,'Tanpa otoritas'),{message:'FORBIDDEN'});
  });

  const key = randomUUID();
  await db.exec(`alter table tahfidz_ayah_progress add constraint qa_history_void_rollback
    check (user_id <> '${reciter}' or surah_no <> 2 or ayah_no <> 139 or first_verified_at is not null)`);
  try {
    await asActor(operator,() => assert.rejects(remove(a,'Alasan fixture privat',key),{code:'23514'}));
    assert.equal((await asActor(reciter,() => get(a.session_id))).status,'completed');
    assert.equal(await value('(select count(*)::int from tahfidz_audit_logs where session_id=$1)',[a.session_id]),0);
  } finally {
    await db.exec('alter table tahfidz_ayah_progress drop constraint qa_history_void_rollback');
  }
  await asActor(operator,async () => {
    await assert.rejects(db.query('select * from tahfidz_audit_logs'),{code:'42501'});
    await assert.rejects(remove(cancelled,'Koreksi'),{message:'INVALID_STATE'});
    await assert.rejects(remove(a,' '),{message:'INVALID_CORRECTION'});
    const result = await remove(a,'  Alasan fixture privat  ',key);
    assert.equal(result.status,'voided');
    assert.deepEqual(await remove(a,'Alasan fixture privat',key),result);
    await assert.rejects(remove(a,'Alasan berbeda',key),{message:'IDEMPOTENCY_CONFLICT'});
    await assert.rejects(remove({...c,revision:c.revision-1},'Tidak sesuai revisi'),{message:'STALE_REVISION'});
  });
  assert.equal(await value("(select count(*)::int from tahfidz_audit_logs where session_id=$1 and action='void')",[a.session_id]),1);
  await expectMetrics('after_first_void');
  const recalculated = await readAyah(target.target_id,139);
  assert.equal(recalculated.first_verified_at,null);
  assert.equal(recalculated.last_verified_at,null);
  assert.equal(recalculated.last_tested_at,b.ended_at);
  assert.equal(recalculated.needs_revision,true);
  assert.equal(recalculated.practice_state,'ready');
  assert.equal((await readAyah(target.target_id,140)).first_verified_at,b.completed_at);
  assert.equal((await readAyah(target.target_id,140)).needs_revision,true);
  const voided = await asActor(reciter,() => get(a.session_id));
  assert.equal(voided.is_valid_evidence,false);
  assert.equal(voided.review.tested_count,3);
  await asActor(operator,() => remove(c,'Koreksi hasil kedua'));
  await expectMetrics('after_both_voids');
  assert.equal((await readAyah(target.target_id,140)).needs_revision,false);
  const orphanedEvidence = await readAyah(target.target_id,141);
  assert.equal(orphanedEvidence.first_verified_at,null);
  assert.equal(orphanedEvidence.last_tested_at,null);
  assert.equal(orphanedEvidence.needs_revision,false);

  const newTarget = await asActor(reciter,() =>
    value('tahfidz_create_target_v1(array[1]::smallint[],$1,null,true)',[randomUUID()]));
  assert.equal(newTarget.progress.verified_ayahs,1);
  assert.equal((await asActor(reciter,() => progress(target.target_id))).target.status,'archived');
  await asActor(second,() => assert.rejects(replace(a.session_id,newTarget.target_id),{message:'NOT_FOUND'}));
  const replacementKey = randomUUID();
  const replacement = await asActor(reciter,async () => {
    const draft = await replace(a.session_id,newTarget.target_id,replacementKey);
    assert.deepEqual(await replace(a.session_id,newTarget.target_id,replacementKey),draft);
    assert.equal(draft.replaces_session_id,a.session_id);
    assert.deepEqual(draft.ayahs,a.ayahs);
    await assert.rejects(replace(a.session_id,newTarget.target_id),{message:'REPLACEMENT_EXISTS'});
    return transition('issue_pairing',draft.session_id,draft.revision);
  });
  await asActor(second,async () => assert.deepEqual(await claim(replacement.qr_payload),{ok:false,error:'PAIRING_INVALID'}));
  const paired = await asActor(first,() => claim(replacement.qr_payload));
  const replacementId = replacement.session.session_id;
  const one = await asActor(first,() => transition('confirm_pairing',replacementId,paired.session.revision));
  const running = await asActor(reciter,async () => {
    await assert.rejects(transition('start_session',replacementId,one.revision),{message:'INVALID_STATE'});
    const both = await transition('confirm_pairing',replacementId,one.revision);
    return transition('start_session',replacementId,both.revision);
  });
  await finalise(running,first,verses(139,'passed','not_tested','not_tested'));
  await expectMetrics('after_replacement');
  assert.equal(await value("(select count(*)::int from tahfidz_audit_logs where session_id=$1 and action='replacement')",[replacementId]),1);

  await db.query('delete from auth.users where id=$1',[first]);
  await expectMetrics('after_listener_erasure');
  const erasedListener = await asActor(reciter,() => get(a.session_id));
  assert.equal(erasedListener.listener_name,null);
  assert.equal(erasedListener.review.comment,null);
  assert.equal(await value("(select reason is null from tahfidz_audit_logs where session_id=$1 and action='void')",[a.session_id]),true);
  const redacted = await asActor(reciter,async () => (await history('reciter')).items.find(x=>x.session_id===replacementId));
  assert.equal(redacted.peer_name,'Akun dihapus');
  assert.equal(redacted.is_valid_evidence,true);

  const finalSession = await finish(second,140,['passed','passed'],'murajaah',newTarget.target_id);
  assert.equal((await asActor(second,dashboard)).activity.listener.completed_sessions,1);
  await db.exec('update tahfidz_config set enabled=false,pairing_enabled=false');
  await asActor(reciter,async () => {
    assert.equal((await value('tahfidz_get_capabilities_v1()')).history_readable,true);
    assert.ok((await history('reciter')).items.length > 0);
    assert.ok((await progress(newTarget.target_id)).target);
  });
  await db.query('delete from auth.users where id=$1',[reciter]);
  const survivingListener = await asActor(second,() => get(finalSession.session_id));
  assert.equal(survivingListener.status,'voided');
  assert.equal(survivingListener.review,null);
  assert.equal(survivingListener.final_assessment_id,null);
  assert.equal(await value("(select count(*)::int from tahfidz_assessments where session_id=$1 and comment is not null)",[finalSession.session_id]),0);
  assert.equal((await asActor(second,dashboard)).activity.listener.completed_sessions,0);
  assert.equal(await value('(select count(*)::int from tahfidz_ayah_progress where user_id=$1)',[reciter]),0);
  assert.equal(await value('(select count(*)::int from tahfidz_targets where user_id=$1)',[reciter]),0);
  console.log('Tahfidz history verified: overlapping evidence, deterministic pagination, correction/replacement, and participant erasure.');
}

export async function checkTahfidzHistoryIndexes(db) {
  const {rows:actors} = await db.query(`
    insert into auth.users(id,email,raw_user_meta_data)
      select gen_random_uuid(),'qa-scale-history-' || n || '@example.invalid','{"nama":"QA Scale"}'
      from generate_series(1,24) n returning id
  `);
  const ids = actors.map(a=>a.id);
  await db.query(`
    insert into tahfidz_sessions(reciter_id,listener_id,reciter_group_snapshot,activity_type,assessment_mode,status,created_at,request_id)
    select ($1::uuid[])[a],($1::uuid[])[a%24+1],gen_random_uuid(),'murajaah','listening','cancelled',
      timestamptz '2020-12-01T00:00:00Z' + n * interval '1 minute',gen_random_uuid()
    from generate_series(1,24) a cross join generate_series(1,220) n
  `,[ids]);
  await db.exec('analyze tahfidz_sessions');
  for (const role of ['reciter','listener']) {
    const {rows:[{created_at,id}]} = await db.query(
      `select created_at,id from tahfidz_sessions where ${role}_id=$1 order by created_at desc,id desc offset 40 limit 1`,[ids[0]]);
    const {rows:[row]} = await db.query(`explain (analyze,buffers,format json)
      select id,created_at from tahfidz_sessions where ${role}_id=$1 and (created_at,id)<($2,$3)
      order by created_at desc,id desc limit 21`,[ids[0],created_at,id]);
    const plan = row['QUERY PLAN'][0].Plan;
    const scan = plan.Plans?.[0];
    assert.equal(scan?.['Index Name'],'tahfidz_history_'+role);
    assert.equal(plan['Actual Rows'],21);
  }
  console.log('History query plan verified: both scoped keysets use their ordered indexes on 5,280 synthetic sessions.');
}
