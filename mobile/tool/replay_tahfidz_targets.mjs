import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';

const fixture = JSON.parse(await readFile(new URL('./tahfidz_targets_fixture.json', import.meta.url), 'utf8'));
const asValues = ({ juz_no, surah_no, ayah_start, ayah_end, sequence }) =>
  [juz_no, surah_no, ayah_start, ayah_end, sequence];

export async function replayTahfidzTargets(db) {
  const tables = [
    'tahfidz_targets', 'tahfidz_target_juz', 'tahfidz_milestones', 'tahfidz_target_ayahs',
    'tahfidz_ayah_progress', 'tahfidz_practice_positions', 'tahfidz_target_requests',
  ];
  const { rows: [catalog] } = await db.query(`
    select count(*)::int as secured
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relname::text = any($1::text[]) and c.relrowsecurity
      and not has_table_privilege('anon',c.oid,'SELECT,INSERT,UPDATE,DELETE')
      and not has_table_privilege('authenticated',c.oid,'SELECT,INSERT,UPDATE,DELETE')
  `, [tables]);
  assert.equal(catalog.secured, tables.length);

  for (const { selection, milestones } of fixture.plans) {
    const { rows } = await db.query('select * from public.tahfidz_plan_milestones($1::smallint[])', [selection]);
    assert.deepEqual(rows.map(asValues), milestones);
  }
  const { rows: [fullQuran] } = await db.query(
    'select sum(ayah_end - ayah_start + 1)::int as n from tahfidz_plan_milestones(array(select generate_series(1,30)::smallint))',
  );
  assert.equal(fullQuran.n, 6236);

  const group = randomUUID();
  const owner = randomUUID();
  const peer = randomUUID();
  const ungrouped = randomUUID();
  const pending = randomUUID();
  const inactive = randomUUID();
  const operator = randomUUID();
  await db.query("insert into groups(id,nama_kelompok) values($1,'Fixture Target')", [group]);
  for (const [id, role, status, groupId] of [
    [owner, 'user', 'aktif', group], [peer, 'user', 'aktif', group],
    [ungrouped, 'user', 'aktif', null], [pending, 'user', 'pending', group],
    [inactive, 'user', 'nonaktif', group], [operator, 'super_admin', 'aktif', null],
  ]) {
    await db.query('insert into auth.users values($1,$2,$3)',
      [id, 'qa-target-' + id + '@example.invalid', '{"nama":"QA Target"}']);
    await db.query('update profiles set role=$2,status_akun=$3,group_id=$4 where id=$1',
      [id, role, status, groupId]);
  }
  await db.query('insert into tahfidz_pilot_groups(group_id) values($1)', [group]);

  async function asActor(id, action) {
    await db.exec(id ? 'set role authenticated' : 'set role anon');
    try {
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [id ?? '']);
      return await action();
    } finally {
      await db.exec("reset role; select set_config('request.jwt.claim.sub','',false)");
    }
  }
  async function rpc(sql, params = []) {
    return (await db.query('select ' + sql + ' as value', params)).rows[0].value;
  }
  const create = (juz, request = randomUUID(), replace = false, date = null) =>
    rpc('tahfidz_create_target_v1($1::smallint[],$2,$3,$4)', [juz, request, date, replace]);
  const get = (id = null) => rpc('tahfidz_get_target_v1($1)', [id]);
  const archive = (id, request = randomUUID()) => rpc('tahfidz_archive_target_v1($1,$2)', [id, request]);
  const practice = (id, surah, ayah, state, request = randomUUID(), savePosition = true) =>
    rpc('tahfidz_save_practice_v1($1,$2::smallint,$3::smallint,$4,$5,$6)',
      [id, surah, ayah, state, request, savePosition]);
  const count = async (sql, params = []) => (await db.query(sql, params)).rows[0].n;

  await asActor(null, async () => {
    await assert.rejects(get(), { code: '42501' });
    await assert.rejects(create([1]), { code: '42501' });
  });
  await asActor(owner, async () => {
    assert.equal(await get(), null);
    await assert.rejects(create([1]), { message: 'FEATURE_DISABLED' });
  });
  await db.exec('update tahfidz_config set enabled=true');
  await asActor(ungrouped, () => assert.rejects(create([1]), { message: 'FEATURE_DISABLED' }));
  for (const actor of [pending, inactive]) {
    await asActor(actor, async () => {
      await assert.rejects(create([1]), { message: 'ACCOUNT_INACTIVE' });
      await assert.rejects(get(), { message: 'ACCOUNT_INACTIVE' });
    });
  }
  await asActor(operator, async () => {
    await assert.rejects(get(), { message: 'FORBIDDEN' });
    await assert.rejects(db.query('select * from tahfidz_targets'), { code: '42501' });
    await assert.rejects(db.query("update tahfidz_ayah_progress set needs_revision=true"), { code: '42501' });
    await assert.rejects(db.query('select tahfidz_target_snapshot($1,$2)', [owner, randomUUID()]), { code: '42501' });
  });

  const originalRequest = randomUUID();
  const first = await asActor(owner, async () => {
    for (const selection of fixture.invalidSelections) {
      await assert.rejects(create(selection), { message: 'INVALID_TARGET' });
    }
    await assert.rejects(create([2], null), { message: 'INVALID_REQUEST_ID' });
    const plan = fixture.plans[0];
    const initial = await create(plan.selection, originalRequest, false, '2027-01-15');
    assert.deepEqual(initial.juz, plan.juz);
    assert.deepEqual(initial.milestones.map(asValues), plan.milestones);
    assert.deepEqual(initial.progress, {
      total_ayahs: plan.total_ayahs, practice_ayahs: 0, verified_ayahs: 0,
      needs_revision_ayahs: 0, verified_pct: 0,
    });
    assert.equal(initial.position, null);
    assert.equal(initial.target_date, '2027-01-15');
    assert.deepEqual(await create([2, 3], originalRequest, false, '2027-01-15'), initial);
    await assert.rejects(create([3], originalRequest, false, '2027-01-15'), { message: 'IDEMPOTENCY_CONFLICT' });
    await assert.rejects(create([1]), { message: 'TARGET_ALREADY_ACTIVE' });
    assert.equal((await get()).target_id, initial.target_id);
    return initial.target_id;
  });
  await assert.rejects(db.query('insert into tahfidz_targets(user_id,request_id) values($1,$2)',
    [owner, randomUUID()]), { code: '23505' });
  assert.equal(await count('select count(*)::int as n from tahfidz_target_ayahs where target_id=$1', [first]), 237);
  assert.equal(await count('select count(*)::int as n from tahfidz_target_requests where target_id=$1', [first]), 1);

  await asActor(peer, async () => {
    assert.equal(await get(), null);
    for (const target of [first, randomUUID()]) {
      await assert.rejects(get(target), { message: 'NOT_FOUND' });
      await assert.rejects(archive(target), { message: 'NOT_FOUND' });
      await assert.rejects(practice(target, 2, 142, 'ready'), { message: 'NOT_FOUND' });
    }
    // An idempotency key in another account is a separate request.
    assert.notEqual((await create([2], originalRequest)).target_id, first);
  });

  const oldPracticeRequest = randomUUID();
  await asActor(owner, async () => {
    await assert.rejects(practice(first, 2, 141, 'learning'), { message: 'INVALID_AYAH_RANGE' });
    await assert.rejects(practice(first, 3, 93, 'learning'), { message: 'INVALID_AYAH_RANGE' });
    await assert.rejects(practice(first, 2, 142, 'passed'), { message: 'INVALID_PRACTICE' });
    const firstPractice = await practice(first, 2, 142, 'learning', oldPracticeRequest);
    assert.equal(firstPractice.position.ayah_no, 142);
    assert.equal(firstPractice.progress.practice_ayahs, 1);
    assert.equal(firstPractice.progress.verified_ayahs, 0);
    const latestPractice = await practice(first, 2, 253, 'ready');
    assert.equal(latestPractice.position.ayah_no, 253);
    assert.equal(latestPractice.progress.practice_ayahs, 2);
    assert.equal(latestPractice.progress.verified_ayahs, 0);
    assert.deepEqual(await practice(first, 2, 142, 'learning', oldPracticeRequest), latestPractice);
    await assert.rejects(practice(first, 2, 142, 'ready', oldPracticeRequest), { message: 'IDEMPOTENCY_CONFLICT' });
    const noMove = await practice(first, 2, 142, 'not_started', randomUUID(), false);
    assert.deepEqual(noMove.position, latestPractice.position);
    assert.equal(noMove.progress.practice_ayahs, 1);
  });
  assert.equal(await count('select count(*)::int as n from tahfidz_ayah_progress where first_verified_at is not null'), 0);
  // Model previously verified evidence as a server-owned fixture. Practice must preserve it.
  await db.query("update tahfidz_ayah_progress set first_verified_at=now(), last_verified_at=now(), last_tested_at=now(), needs_revision=true where user_id=$1 and surah_no=2 and ayah_no=253", [owner]);
  await asActor(owner, async () => {
    const updated = await practice(first, 2, 253, 'learning');
    assert.equal(updated.progress.verified_ayahs, 1);
    assert.equal(updated.progress.verified_pct, 0.4);
    assert.equal(updated.progress.needs_revision_ayahs, 1);
    const replacement = await create([3], randomUUID(), true);
    assert.notEqual(replacement.target_id, first);
    assert.equal(replacement.progress.verified_ayahs, 1);
    assert.equal(replacement.position, null);
    const prior = await get(first);
    assert.equal(prior.status, 'archived');
    assert.equal(prior.progress.total_ayahs, 237);
    assert.ok(Date.parse(prior.archived_at) >= Date.parse(prior.started_at));
    assert.equal((await create([3, 2], originalRequest, false, '2027-01-15')).status, 'archived');
    assert.equal((await get()).target_id, replacement.target_id);
    await assert.rejects(practice(first, 2, 142, 'ready'), { message: 'INVALID_STATE' });
    const archiveRequest = randomUUID();
    const archived = await archive(replacement.target_id, archiveRequest);
    assert.equal(archived.status, 'archived');
    assert.deepEqual(await archive(replacement.target_id, archiveRequest), archived);
    assert.deepEqual(await archive(replacement.target_id), archived);
    await assert.rejects(archive(first, archiveRequest), { message: 'IDEMPOTENCY_CONFLICT' });
    assert.equal(await get(), null);
  });

  await db.exec('update tahfidz_config set pilot_only=false');
  const standalone = await asActor(ungrouped, () => create([30]));
  await db.exec('update tahfidz_config set enabled=false,pilot_only=true');
  await asActor(ungrouped, async () => {
    assert.equal((await get(standalone.target_id)).target_id, standalone.target_id);
    await assert.rejects(archive(standalone.target_id), { message: 'FEATURE_DISABLED' });
    await assert.rejects(practice(standalone.target_id, 78, 1, 'ready'), { message: 'FEATURE_DISABLED' });
  });
  await db.query('delete from auth.users where id=$1', [owner]);
  for (const table of ['tahfidz_targets', 'tahfidz_ayah_progress', 'tahfidz_practice_positions', 'tahfidz_target_requests']) {
    assert.equal(await count('select count(*)::int as n from ' + table + ' where user_id=$1', [owner]), 0);
  }
  assert.equal(await count('select count(*)::int as n from tahfidz_target_ayahs where target_id=$1', [first]), 0);
  console.log('Tahfidz targets verified: canonical plans, scoped reads, replace/archive, retries, practice and account cleanup.');
}
