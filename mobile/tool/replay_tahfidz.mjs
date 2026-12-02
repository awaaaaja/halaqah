import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { parseTahfidzCapabilities } from '../../src/lib/tahfidz/capabilities.js';

const fixture = JSON.parse(await readFile(new URL('./tahfidz_fixture.json', import.meta.url), 'utf8'));
const tables = ['tahfidz_config', 'tahfidz_pilot_groups', 'tahfidz_quran_ayah'];
const pilot = '50000000-0000-4000-8000-000000000001';
const otherGroup = '50000000-0000-4000-8000-000000000002';
const roles = {
  member: ['user', 'aktif', pilot],
  mentor: ['admin', 'aktif', pilot],
  unassignedMentor: ['admin', 'aktif', null],
  operator: ['super_admin', 'aktif', null],
  outside: ['user', 'aktif', otherGroup],
  pending: ['user', 'pending', pilot],
  inactive: ['user', 'nonaktif', pilot],
  ungrouped: ['user', 'aktif', null],
};
const people = Object.fromEntries([...Object.keys(roles), 'missing'].map((name, index) =>
  [name, '50000000-0000-4000-8001-' + String(index + 1).padStart(12, '0')]));

export async function replayTahfidz(db, migration) {
  for (const [id, name] of [[pilot, 'Fixture pilot'], [otherGroup, 'Fixture nonpilot']]) {
    await db.query('insert into groups(id,nama_kelompok) values($1,$2)', [id, name]);
  }
  for (const [name, [role, status, group]] of Object.entries(roles)) {
    await db.query('insert into auth.users values($1,$2,$3)', [
      people[name], 'tahfidz-' + name.toLowerCase() + '@example.invalid',
      JSON.stringify({ nama: 'Fixture Tahfidz', nim: 'TAHFIDZ-' + name }),
    ]);
    await db.query('update profiles set role=$2,status_akun=$3,group_id=$4 where id=$1',
      [people[name], role, status, group]);
  }
  await db.query('update groups set murabbi_id=$2 where id=$1', [pilot, people.mentor]);

  async function runAs(role, id, action) {
    await db.exec(role === 'anon' ? 'set role anon' : 'set role authenticated');
    try {
      await db.query("select set_config('request.jwt.claim.sub',$1,false)", [id ?? '']);
      return await action();
    } finally {
      await db.exec("reset role; select set_config('request.jwt.claim.sub','',false)");
    }
  }
  async function legacyReads() {
    return runAs('authenticated', people.member, async () => {
      const { rows } = await db.query(
        'select id,role,status_akun,group_id from profiles where id=auth.uid()',
      );
      assert.equal(rows.length, 1);
      const { rows: [{ email }] } = await db.query("select get_email_by_nim('TAHFIDZ-member') as email");
      return { profile: rows[0], email };
    });
  }

  const legacy = await legacyReads();
  await db.exec(migration);
  assert.deepEqual(await legacyReads(), legacy);
  const { rows: [config] } = await db.query(
    'select id,enabled,pairing_enabled,exam_enabled,pilot_only,cross_group_enabled from tahfidz_config',
  );
  assert.deepEqual(config, {
    id: 1, enabled: false, pairing_enabled: false, exam_enabled: false,
    pilot_only: true, cross_group_enabled: false,
  });
  assert.equal((await db.query('select * from tahfidz_pilot_groups')).rows.length, 0);
  await assert.rejects(db.exec('insert into tahfidz_config(id) values(2)'), { code: '23514' });

  const { rows: verses } = await db.query(
    'select surah_no,ayah_no,juz_no,ordinal,source_version from tahfidz_quran_ayah order by ordinal',
  );
  const { surahAyahCounts, version, juzStarts } = fixture.dataset;
  assert.equal(surahAyahCounts.length, 114);
  assert.equal(juzStarts.length, 30);
  assert.equal(verses.length, 6236);
  const byVerse = new Map(juzStarts.map(([juz, surah, ayah]) => [surah + ':' + ayah, juz]));
  let ordinal = 0;
  let juz = 0;
  for (const [index, count] of surahAyahCounts.entries()) {
    for (let ayah = 1; ayah <= count; ayah++) {
      const surah = index + 1;
      juz = byVerse.get(surah + ':' + ayah) ?? juz;
      assert.deepEqual(verses[ordinal], {
        surah_no: surah, ayah_no: ayah, juz_no: juz, ordinal: ++ordinal, source_version: version,
      });
    }
  }
  assert.equal(juz, 30);

  const capabilities = 'select public.tahfidz_get_capabilities_v1() as value';
  await runAs('anon', null, async () => {
    await assert.rejects(db.query(capabilities), { code: '42501' });
    for (const table of tables) {
      await assert.rejects(db.query('select * from ' + table), { code: '42501' });
    }
  });
  await runAs('authenticated', people.operator, async () => {
    for (const table of tables) {
      await assert.rejects(db.query('select * from ' + table), { code: '42501' });
      await assert.rejects(db.query('delete from ' + table), { code: '42501' });
    }
    await assert.rejects(db.query('update tahfidz_config set enabled=true'), { code: '42501' });
    await assert.rejects(db.query('insert into tahfidz_pilot_groups values($1)', [pilot]), { code: '42501' });
  });

  await db.query('insert into tahfidz_pilot_groups(group_id) values($1)', [pilot]);
  // Even an enabled exam flag grants no exam capability before assignments exist.
  await db.exec('update tahfidz_config set exam_enabled=true');
  for (const { id, mode, actor, expected } of fixture.capabilities) {
    await db.query('update tahfidz_config set enabled=$1,pairing_enabled=$2,pilot_only=$3', [
      mode !== 'off', mode !== 'targetOnly', mode !== 'global',
    ]);
    await runAs('authenticated', people[actor], async () => {
      const { rows: [{ value }] } = await db.query(capabilities);
      assert.deepEqual(value, expected, id);
      assert.deepEqual(parseTahfidzCapabilities(value), {
        enabled: expected.enabled, canTarget: expected.can_target, canPair: expected.can_pair,
        canExam: expected.can_exam, canMonitor: expected.can_monitor, historyReadable: expected.history_readable,
      }, id);
    });
  }
  for (const invalid of fixture.invalidCapabilities) {
    assert.equal(parseTahfidzCapabilities(invalid), null);
  }

  // Existing deletion RPC still works for a pilot group without Liqa sessions.
  await runAs('authenticated', people.operator,
    () => db.query('select delete_group_safely($1,true)', [pilot]));
  assert.equal((await db.query('select * from tahfidz_pilot_groups')).rows.length, 0);
  await db.query('delete from auth.users where id=any($1::uuid[])', [Object.values(people)]);
  await db.query('delete from groups where id=$1', [otherGroup]);
  await db.exec('update tahfidz_config set enabled=false,pairing_enabled=false,exam_enabled=false,pilot_only=true');
  console.log('Tahfidz foundation verified: 6236 canonical ayat, 30 juz, 14 capability cases, denied direct access, old-client upgrade and pilot cleanup.');
}
