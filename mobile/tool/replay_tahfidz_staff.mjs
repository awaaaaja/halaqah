import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';
import { resolveSql,startListeningSession,submitListeningReview } from './replay_tahfidz_review.mjs';

export async function replayTahfidzStaff(db) {
  const f = await pairingFixture(db);
  const { pilot, outside, reciter, first, second, wrongGroup, mentor, operator, asActor } = f;
  const value = async (sql,params=[]) => (await db.query('SELECT '+sql+' AS value',params)).rows[0].value;
  const monitor = ({group=null, subject=null, session=null, from=null, until=null, view='members', after=null, limit=25}={}) =>
    value('tahfidz_monitor_v1($1,$2,$3,$4,$5,$6,$7,$8)',[group,subject,session,from,until,view,after,limit]);
  const note = (subject,body,visible,key=randomUUID()) =>
    value('tahfidz_save_mentor_note_v1($1,$2,$3,$4)',[subject,body,visible,key]);
  const notes = () => value('tahfidz_get_member_notes_v1()');
  const settings = (cursor=null) => value('tahfidz_get_admin_settings_v1($1)',[cursor]);
  const config = (enabled,pair,exam,stamp,key=randomUUID(),groups=[pilot]) =>
    value('tahfidz_set_config_v1($1,$2,$3,true,false,$4,$5,$6)',[enabled,pair,exam,groups,stamp,key]);
  const report = (group=null,from=null,until=null) => value('tahfidz_report_v1($1,$2,$3)',[group,from,until]);
  const analytics = () => value('tahfidz_analytics_v1()');
  const forbidden = {code:'42501'};
  const asaCount = () => value('(SELECT count(*) FROM penilaian_asa)');
  const asaFingerprint = () => value(
    "(SELECT count(*)::text || ':' || coalesce(sum(sikap_kedisiplinan+keaktifan+roadmap+posttest+kehadiran+amalan_yaumi),0)::text || ':' || coalesce(sum(total_nilai),0)::text FROM penilaian_asa)"
  );
  const asaBefore = await asaCount();
  const asaValuesBefore = await asaFingerprint();

  await asActor(null,()=>assert.rejects(monitor(),forbidden));
  await asActor(reciter,()=>assert.rejects(monitor(),forbidden));
  await asActor(mentor,async()=>{
    const page = await monitor({limit:1});
    assert.equal(page.group_id,pilot);
    assert.equal(page.summary.members,3);
    assert.equal(page.items.length,1);
    const dashboard = await analytics();
    assert.equal(dashboard.operator,false);
    assert.equal(dashboard.group_id,pilot);
    assert.equal(dashboard.groups.length,1);
    assert.equal(dashboard.groups[0].id,pilot);
    assert.deepEqual(dashboard.summary,page.summary);
    const next = await monitor({limit:1,after:page.next_cursor});
    assert.notEqual(next.items[0].id,page.items[0].id);
    await assert.rejects(monitor({group:outside}),forbidden);
    await assert.rejects(monitor({subject:wrongGroup}),forbidden);
    await assert.rejects(settings(),forbidden);
    await assert.rejects(report(),forbidden);
    await assert.rejects(note(wrongGroup,'Outside',false),forbidden);
    const key = randomUUID();
    const saved = await note(reciter,'Shared fixture',true,key);
    assert.deepEqual(await note(reciter,'Shared fixture',true,key),saved);
    await note(reciter,'Private fixture',false);
  });
  await asActor(reciter,async()=>{
    assert.equal((await notes()).length,1);
    await assert.rejects(db.query('SELECT body FROM tahfidz_mentor_notes'),forbidden);
  });
  await asActor(wrongGroup,async()=>assert.deepEqual(await notes(),[]));
  const running = await startListeningSession(f);
  const outcomes = [
    {surah_no:2,ayah_no:139,result:'passed'},
    {surah_no:2,ayah_no:140,result:'retry'},
    {surah_no:2,ayah_no:141,result:'not_tested'},
  ];
  const review = await asActor(first,()=>submitListeningReview(db,running.session_id,running.revision,outcomes,randomUUID(),'Sensitive fixture'));
  assert.equal((await asActor(mentor,()=>monitor({view:'sessions',subject:reciter}))).summary.pending_review,1);
  const queue = await asActor(mentor,()=>analytics());
  assert.equal(queue.summary.pending_review,1);
  assert.equal(queue.pending.some(row=>row.id===running.session_id && row.status==='reviewed'),true);
  assert.equal(JSON.stringify(queue).includes('Sensitive fixture'),false);
  const pendingKeys = new Set(queue.pending.flatMap(row=>Object.keys(row)));
  for (const key of ['peer_name','comment','qr_token','token','body']) {
    assert.equal(pendingKeys.has(key),false);
  }
  const final = await asActor(reciter,async()=>(await db.query(resolveSql,[
    running.session_id,review.revision,review.review.assessment_id,'accept',randomUUID(),null,
  ])).rows[0].value);
  await db.query("UPDATE tahfidz_sessions SET created_at='2026-01-01T17:00:00Z' WHERE id=$1",[running.session_id]);
  await db.query('UPDATE profiles SET group_id=$2 WHERE id=$1',[first,outside]);
  const scoped = await asActor(mentor,()=>monitor({view:'sessions',session:running.session_id,from:'2026-01-02',until:'2026-01-02'}));
  assert.equal(scoped.items[0].peer_name,null);
  assert.equal(scoped.items[0].tested_ayahs,2);
  assert.equal(scoped.items[0].range.end,141);
  assert.equal(JSON.stringify(scoped).includes('Sensitive fixture'),false);
  assert.equal((await asActor(mentor,()=>monitor({view:'sessions',from:'2026-01-01',until:'2026-01-01'}))).items.length,0);
  const global = await asActor(operator,()=>report(pilot,'2026-01-02','2026-01-02'));
  assert.deepEqual(global.summary,scoped.summary);
  assert.equal(global.items[0].tested_ayahs,2);
  assert.equal(Object.hasOwn(global.items[0],'peer_name'),false);
  assert.equal(JSON.stringify(global).includes('Sensitive fixture'),false);
  const parity = await asActor(operator,()=>monitor({group:pilot,view:'sessions',from:'2026-01-02',until:'2026-01-02'}));
  const parityRows = parity.items.map(row=>{
    const {id,revision,range,peer_name,...rest} = row;
    return rest;
  });
  assert.deepEqual(global.items,parityRows);
  const globalDashboard = await asActor(operator,()=>analytics());
  const globalMonitor = await asActor(operator,()=>monitor());
  assert.equal(globalDashboard.operator,true);
  assert.deepEqual(globalDashboard.summary,globalMonitor.summary);
  assert.equal(globalDashboard.groups.some(row=>row.id===pilot),true);
  assert.equal(JSON.stringify(globalDashboard).includes('Sensitive fixture'),false);
  const exportKeys = new Set(global.items.flatMap(row=>Object.keys(row)));
  for (const key of ['id','revision','range','peer_name','qr_payload','token','comment','body']) {
    assert.equal(exportKeys.has(key),false);
  }
  await asActor(mentor,()=>assert.rejects(value('tahfidz_void_session_v1($1,$2,$3,$4)',[final.session_id,final.revision,'Fixture',randomUUID()]),forbidden));
  await asActor(operator,()=>value('tahfidz_void_session_v1($1,$2,$3,$4)',[final.session_id,final.revision,'Fixture',randomUUID()]));
  assert.equal((await asActor(operator,()=>report(pilot))).summary.completed_sessions,0);
  const afterVoid = await asActor(operator,()=>analytics());
  const afterVoidPilot = afterVoid.groups.find(row=>row.id===pilot);
  assert.equal(afterVoidPilot.completed_sessions,0);
  assert.equal(afterVoidPilot.pending_review,0);
  assert.equal(afterVoid.pending.some(row=>row.id===final.session_id),false);
  assert.deepEqual(afterVoid.summary,(await asActor(operator,()=>monitor())).summary);

  await asActor(operator,async()=>{
    const initial = await settings();
    assert.ok(initial.config.rubric.version);
    const stamp = initial.config.updated_at;
    await assert.rejects(config(false,true,false,stamp),{message:'INVALID_CONFIG'});
    await assert.rejects(config(true,true,false,stamp,randomUUID(),[randomUUID()]),{message:'INVALID_PILOT_GROUP'});
    const key = randomUUID();
    const changed = await config(false,false,false,stamp,key);
    assert.deepEqual(await config(false,false,false,stamp,key),changed);
    await assert.rejects(config(true,true,false,stamp),{message:'STALE_REVISION'});
    const audit = (await settings()).audit;
    assert.equal(audit.filter(entry=>entry.id===key).length,1);
    assert.ok(audit.some(entry=>entry.action==='void'));
    await assert.rejects(settings(randomUUID()),{message:'INVALID_CURSOR'});
    await config(true,true,false,changed.updated_at);
  });
  await asActor(operator,async()=>{
    const current = await settings();
    await config(false,false,false,current.config.updated_at);
  });
  await asActor(mentor,()=>assert.rejects(analytics(),forbidden));
  const operatorOff = await asActor(operator,()=>analytics());
  assert.equal(operatorOff.operator,true);
  assert.ok(operatorOff.summary);
  await asActor(operator,async()=>{
    const current = await settings();
    await config(true,true,false,current.config.updated_at);
  });
  assert.equal((await asActor(mentor,()=>analytics())).group_id,pilot);
  await db.query('UPDATE profiles SET group_id=$2 WHERE id=$1',[reciter,outside]);
  await asActor(mentor,()=>assert.rejects(monitor({subject:reciter}),forbidden));
  await asActor(reciter,async()=>assert.deepEqual(await notes(),[]));
  await db.query('UPDATE groups SET murabbi_id=$2 WHERE id=$1',[pilot,second]);
  await asActor(mentor,()=>assert.rejects(monitor(),forbidden));
  await db.query('UPDATE groups SET murabbi_id=$2 WHERE id=$1',[pilot,mentor]);
  await db.query('UPDATE profiles SET group_id=NULL WHERE id=$1',[mentor]);
  await asActor(mentor,()=>assert.rejects(monitor(),forbidden));
  await db.query("UPDATE profiles SET status_akun='nonaktif' WHERE id=$1",[operator]);
  await asActor(operator,()=>assert.rejects(settings(),forbidden));
  await asActor(operator,()=>assert.rejects(report(),forbidden));
  await asActor(operator,()=>assert.rejects(analytics(),forbidden));
  assert.equal(await asaCount(),asaBefore);
  assert.equal(await asaFingerprint(),asaValuesBefore);
  console.log('Tahfidz staff verified: live scope, peer redaction, notes ownership, WIB reports, report parity, global analytics, audited flags, and authorized void.');
}
