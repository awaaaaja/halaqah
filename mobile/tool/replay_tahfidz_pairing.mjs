import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { normalizeTahfidzManualCode, parseTahfidzPairingQr } from '../../src/lib/tahfidz/pairingCode.js';

const fixture = JSON.parse(await readFile(new URL('./tahfidz_pairing_fixture.json', import.meta.url), 'utf8'));
const denied = { ok: false, error: 'PAIRING_INVALID' };
export const claimSql = 'select tahfidz_claim_pairing_v1($1,$2,$3) as value';

export async function pairingFixture(db) {
  const pilot = randomUUID();
  const outside = randomUUID();
  const [reciter, first, second, wrongGroup, mentor, operator] = Array.from({ length: 6 }, () => randomUUID());
  for (const group of [pilot, outside]) {
    await db.query("insert into groups(id,nama_kelompok) values($1,'QA Tahfidz Group')", [group]);
  }
  for (const [id, role, group] of [
    [reciter, 'user', pilot], [first, 'user', pilot], [second, 'user', pilot],
    [wrongGroup, 'user', outside], [mentor, 'admin', pilot], [operator, 'super_admin', null],
  ]) {
    await db.query('insert into auth.users(id,email,raw_user_meta_data) values($1,$2,$3)',
      [id, 'qa-pairing-' + id + '@example.invalid', '{"nama":"QA Pairing"}']);
    await db.query("update profiles set role=$2,status_akun='aktif',group_id=$3 where id=$1", [id, role, group]);
  }
  await db.query('update groups set murabbi_id=$2 where id=$1', [pilot, mentor]);
  await db.query('insert into tahfidz_pilot_groups(group_id) values($1)', [pilot]);
  await db.exec('update tahfidz_config set enabled=true, pairing_enabled=true, exam_enabled=false, pilot_only=false');
  async function asActor(id, action) {
    await db.exec(id ? 'set role authenticated' : 'set role anon');
    try {
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [id ?? '']);
      return await action();
    } finally {
      await db.exec("reset role; select set_config('request.jwt.claim.sub','',false)");
    }
  }
  async function rpc(call, args) {
    return (await db.query('select ' + call + ' as value', args)).rows[0].value;
  }
  const target = await asActor(reciter,
    () => rpc('tahfidz_create_target_v1($1::smallint[],$2)', [[1,2], randomUUID()]));
  const create = (request = randomUUID(), start = 139, end = 141, type = 'ziyadah', mode = 'listening') =>
    rpc('tahfidz_create_session_v1($1,2::smallint,$2::smallint,$3::smallint,$4,$5,$6)',
      [target.target_id, start, end, type, mode, request]);
  const transition = (op, id, revision, request = randomUUID()) =>
    rpc('tahfidz_' + op + '_v1($1,$2,$3)', [id,revision,request]);
  const get = id => rpc('tahfidz_get_session_v1($1)', [id]);
  const claim = async (qr, manual = null, request = randomUUID()) =>
    (await db.query(claimSql, [request,qr,manual])).rows[0].value;
  return { pilot, outside, reciter, first, second, wrongGroup, mentor, operator, target, asActor, create, transition, get, claim };
}

export async function replayTahfidzPairing(db) {
  for (const { input, valid } of fixture.qr) assert.equal(parseTahfidzPairingQr(input), valid ? input : null);
  for (const { input, expected } of fixture.manual) assert.equal(normalizeTahfidzManualCode(input), expected);
  const tables = ['tahfidz_sessions', 'tahfidz_session_ayahs', 'tahfidz_pairing_tokens',
    'tahfidz_pairing_secret', 'tahfidz_pairing_attempts', 'tahfidz_request_log'];
  const count = async (sql, params = []) => (await db.query(sql, params)).rows[0].n;
  assert.equal(await count(`
    select count(*)::int as n from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname::text=any($1::text[]) and c.relrowsecurity
      and not has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE')
      and not has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE')
  `, [tables]), tables.length);
  const attendance = await count('select count(*)::int as n from public.attendances');
  const { pilot, outside, reciter, first, second, wrongGroup, mentor, operator, target, asActor, create,
    transition, get, claim } = await pairingFixture(db);
  await asActor(null, () => assert.rejects(claim(fixture.qr[0].input), { code: '42501' }));
  await asActor(operator, async () => {
    await assert.rejects(db.query('select * from tahfidz_pairing_secret'), { code: '42501' });
    await assert.rejects(db.query("select tahfidz_manual_hash('ABCD2345')"), { code: '42501' });
    await assert.rejects(create(), { message: 'FORBIDDEN' });
  });

  const createRequest = randomUUID();
  const draft = await asActor(reciter, async () => {
    await assert.rejects(create(randomUUID(), 141, 142), { message: 'INVALID_AYAH_RANGE' });
    await assert.rejects(create(randomUUID(), 139, 141, 'ikhtibar'), { message: 'INVALID_SESSION_MODE' });
    await assert.rejects(create(randomUUID(), 139, 141, 'ikhtibar', 'exam'), { message: 'EXAM_UNAVAILABLE' });
    const value = await create(createRequest);
    assert.equal(value.status, 'draft');
    assert.equal(value.revision, 0);
    assert.deepEqual(value.ayahs, [139,140,141].map(ayah_no => ({ surah_no: 2, ayah_no })));
    assert.equal(Date.parse(value.expires_at) - Date.parse(value.created_at), 30 * 60 * 1000);
    assert.deepEqual(await create(createRequest), value);
    await assert.rejects(create(createRequest, 140), { message: 'IDEMPOTENCY_CONFLICT' });
    await assert.rejects(create(), { message: 'PAIRING_CONFLICT' });
    await assert.rejects(db.query('select tahfidz_archive_target_v1($1,$2)', [target.target_id,randomUUID()]),
      { message: 'TARGET_HAS_ACTIVE_SESSION' });
    return value;
  });
  await asActor(first, () => assert.rejects(get(draft.session_id), { message: 'NOT_FOUND' }));

  const firstIssueKey = randomUUID();
  const firstIssue = await asActor(reciter, async () => {
    const result = await transition('issue_pairing',draft.session_id,0,firstIssueKey);
    assert.equal(result.ok,true);
    assert.equal(parseTahfidzPairingQr(result.qr_payload),result.qr_payload);
    assert.equal(normalizeTahfidzManualCode(result.manual_code),result.manual_code);
    assert.equal(result.session.revision,1);
    assert.ok(Date.parse(result.token_expires_at) <= Date.parse(result.session.expires_at));
    const lost = await transition('issue_pairing',draft.session_id,0,firstIssueKey);
    assert.deepEqual(lost, { ok:false,error:'TOKEN_REISSUE_REQUIRED',session:result.session });
    assert.deepEqual(await claim(result.qr_payload),denied);
    await assert.rejects(transition('issue_pairing',draft.session_id,0),{ message:'STALE_REVISION' });
    return result;
  });
  await asActor(wrongGroup, () => assert.rejects(get(draft.session_id),{ message:'NOT_FOUND' }));
  await asActor(wrongGroup, async () => assert.deepEqual(await claim(firstIssue.qr_payload),denied));
  await asActor(first, async () => {
    for (const {input,valid} of fixture.qr) if (!valid) assert.deepEqual(await claim(input),denied);
  });
  await db.query("update tahfidz_pairing_tokens set created_at=clock_timestamp()-interval '6 minutes', expires_at=clock_timestamp()-interval '1 minute' where session_id=$1", [draft.session_id]);
  await asActor(first, async () => assert.deepEqual(await claim(firstIssue.qr_payload),denied));
  const current = await asActor(reciter, () => transition('issue_pairing',draft.session_id,1));
  assert.notEqual(current.qr_payload,firstIssue.qr_payload);
  assert.equal(await count('select count(*)::int as n from tahfidz_pairing_tokens where session_id=$1 and revoked_at is null', [draft.session_id]),1);

  await db.query("update profiles set status_akun='nonaktif' where id=$1", [first]);
  await asActor(first, () => assert.rejects(claim(current.qr_payload),{ message:'ACCOUNT_INACTIVE' }));
  await db.query("update profiles set status_akun='aktif' where id=$1", [first]);
  await db.query("update profiles set status_akun='nonaktif' where id=$1", [reciter]);
  await asActor(first, async () => assert.deepEqual(await claim(current.qr_payload),denied));
  await db.query("update profiles set status_akun='aktif' where id=$1", [reciter]);

  const wrongCode = current.manual_code === 'ZZZZZZZZ' ? 'AAAAAAAA' : 'ZZZZZZZZ';
  const firstAttempt = randomUUID();
  const claimRequest = randomUUID();
  await asActor(first, async () => {
    assert.deepEqual(await claim(null,wrongCode,firstAttempt),denied);
    assert.deepEqual(await claim(null,' ' + wrongCode.toLowerCase() + ' ',firstAttempt),denied);
    await assert.rejects(claim(null,current.manual_code,firstAttempt),{ message:'IDEMPOTENCY_CONFLICT' });
    for (let i = 0; i < 4; i++) assert.deepEqual(await claim(null,wrongCode),denied);
    assert.deepEqual(await claim(null,current.manual_code),{ok:false,error:'PAIRING_RATE_LIMIT'});
  });
  assert.equal(await count('select attempt_count::int as n from tahfidz_pairing_attempts where actor_id=$1',[first]),5);
  await db.query("update tahfidz_pairing_attempts set window_started_at=clock_timestamp()-interval '61 seconds' where actor_id=$1",[first]);
  const claimResult = await asActor(first, async () => {
    const result = await claim(null,current.manual_code,claimRequest);
    assert.equal(result.ok,true);
    assert.equal(result.session.perspective,'listener');
    assert.equal(result.session.target_id,null);
    assert.deepEqual(await claim(null,current.manual_code,claimRequest),result);
    return result.session;
  });
  assert.equal(claimResult.status,'paired');
  assert.equal(claimResult.revision,3);
  await asActor(second, async () => {
    assert.deepEqual(await claim(current.qr_payload),denied);
    assert.deepEqual(await claim(null,current.manual_code),denied);
    await assert.rejects(get(draft.session_id),{ message:'NOT_FOUND' });
  });
  assert.equal(await count('select count(*)::int as n from tahfidz_pairing_tokens where session_id=$1 and consumed_at is not null',[draft.session_id]),1);

  await db.query('update profiles set group_id=$2 where id=$1',[first,outside]);
  await asActor(first, async () => {
    assert.equal((await get(draft.session_id)).reciter_name,null);
    await assert.rejects(transition('confirm_pairing',draft.session_id,3),{message:'FORBIDDEN'});
  });
  await db.query('update profiles set group_id=$2 where id=$1',[first,pilot]);
  const confirmRequest = randomUUID();
  await asActor(reciter, async () => {
    await assert.rejects(transition('start_session',draft.session_id,3),{message:'INVALID_STATE'});
    const confirmed = await transition('confirm_pairing',draft.session_id,3,confirmRequest);
    assert.equal(confirmed.revision,4);
    assert.equal(confirmed.listener_confirmed_at,null);
    assert.deepEqual(await transition('confirm_pairing',draft.session_id,3,confirmRequest),confirmed);
    assert.deepEqual(await transition('confirm_pairing',draft.session_id,3),confirmed);
    await assert.rejects(transition('start_session',draft.session_id,4),{message:'INVALID_STATE'});
  });
  await asActor(first, async () => {
    await assert.rejects(transition('confirm_pairing',draft.session_id,3),{message:'STALE_REVISION'});
    const confirmed = await transition('confirm_pairing',draft.session_id,4);
    assert.ok(confirmed.listener_confirmed_at);
    const startKey = randomUUID();
    const started = await transition('start_session',draft.session_id,5,startKey);
    assert.equal(started.status,'in_progress');
    assert.equal(started.expires_at,null);
    assert.ok(Date.parse(started.started_at) >= Date.parse(started.listener_confirmed_at));
    assert.ok(Date.parse(started.reciter_confirmed_at) >= Date.parse(started.paired_at));
    assert.deepEqual(await transition('start_session',draft.session_id,5,startKey),started);
  });
  await db.exec('update tahfidz_config set pairing_enabled=false');
  await asActor(first, async () => {
    const cancelKey = randomUUID();
    const cancelled = await transition('cancel_session',draft.session_id,6,cancelKey);
    assert.equal(cancelled.status,'cancelled');
    assert.deepEqual(await transition('cancel_session',draft.session_id,6,cancelKey),cancelled);
  });
  await db.exec('update tahfidz_config set pairing_enabled=true');

  const expired = await asActor(reciter, () => create());
  await db.query("update tahfidz_sessions set expires_at=clock_timestamp()-interval '1 second' where id=$1",[expired.session_id]);
  const fresh = await asActor(reciter, async () => {
    assert.equal((await get(expired.session_id)).status,'expired');
    await assert.rejects(transition('issue_pairing',expired.session_id,0),{message:'INVALID_STATE'});
    const next = await create();
    return transition('issue_pairing',next.session_id,0);
  });
  await asActor(mentor, async () => assert.equal((await claim(fresh.qr_payload)).ok,true));
  await db.query("update groups set murabbi_id=null where id=$1",[pilot]);
  await db.query("delete from auth.users where id=$1",[mentor]);
  await asActor(reciter, async () => assert.equal((await get(fresh.session.session_id)).status,'cancelled'));
  assert.equal(await count('select count(*)::int as n from public.attendances'), attendance);
  assert.equal(await count('select count(*)::int as n from public.tahfidz_ayah_progress where user_id=$1',[reciter]),0);
  await db.exec('update tahfidz_config set enabled=false,pairing_enabled=false,pilot_only=true');
  console.log('Tahfidz pairing verified: scope, single consumption, expiry, rotation, idempotency, persisted rate limiting, two confirmations and no attendance writes.');
}
