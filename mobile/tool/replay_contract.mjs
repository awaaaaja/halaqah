import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { replayAsa } from './replay_asa.mjs';
import { replayTahfidz } from './replay_tahfidz.mjs';
import { replayTahfidzTargets } from './replay_tahfidz_targets.mjs';
import { replayTahfidzPairing } from './replay_tahfidz_pairing.mjs';
import { replayTahfidzReview } from './replay_tahfidz_review.mjs';
import { replayTahfidzExam } from './replay_tahfidz_exam.mjs';
import { replayTahfidzHistory } from './replay_tahfidz_history.mjs';
import { replayTahfidzStaff } from './replay_tahfidz_staff.mjs';
import { replayTahfidzRegression } from './replay_tahfidz_regression.mjs';
import { replayTahfidzRelease } from './replay_tahfidz_release.mjs';

if (!process.argv[2]) throw new Error('Provide the path to a temporary @electric-sql/pglite package.');
const root = process.argv[2];
const { PGlite } = await import(pathToFileURL(resolve(root, 'dist/index.js')));
const { pgcrypto } = await import(pathToFileURL(resolve(root, 'dist/contrib/pgcrypto.js')));
const migrations = new URL('../../supabase/migrations/', import.meta.url);
const db = new PGlite({ extensions: { pgcrypto } });

try {
  // Synthetic stand-in for the Supabase-provided roles, Auth table, and request claims.
  await db.exec(`
    create role anon nologin;
    create role authenticated nologin;
    create schema auth;
    create table auth.users (id uuid primary key, email text, raw_user_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable
      as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
    create function auth.role() returns text language sql stable
      as $$ select nullif(current_setting('request.jwt.claim.role', true), '') $$;
    grant usage on schema auth to anon, authenticated;
    alter default privileges in schema public
      grant select, insert, update, delete on tables to anon, authenticated;
    create publication supabase_realtime;
  `);

  const files = (await readdir(migrations)).filter(name => name.endsWith('.sql')).sort();
  let hardeningMigration = '';
  for (const file of files) {
    const legacyAsa = file === '20261201090000_harden_asa_and_worship.sql';
    if (legacyAsa) {
      await db.exec(`INSERT INTO asa_settings (periode,tahun,tanggal,is_active) VALUES
        ('ASA-LEGACY-A',2025,ARRAY['2025-06-01'::date],true),
        ('ASA-LEGACY-B',2025,ARRAY['2025-06-02'::date],true),
        ('ASA-LEGACY-EMPTY',2025,'{}',true)`);
    }
    const migration = await readFile(new URL(file, migrations), 'utf8');
    if (file === '20261202180000_harden_baseline_definer_search_path.sql') hardeningMigration = migration;
    if (file === '20261202090000_tahfidz_foundation.sql') {
      await replayTahfidz(db, migration);
    } else {
      await db.exec(migration);
    }
    if (legacyAsa) {
      const { rows: [legacy] } = await db.query(`SELECT count(*)::int AS retained,
        count(*) FILTER (WHERE is_active)::int AS active FROM asa_settings WHERE periode LIKE 'ASA-LEGACY-%'`);
      assert.deepEqual(legacy, { retained: 3, active: 0 });
      console.log('Legacy ASA settings retained, with conflicting and invalid activations cleared.');
    }
    console.log('Applied', file);
  }

  const owner = '10000000-0000-4000-8000-000000000001';
  const pending = '10000000-0000-4000-8000-000000000002';
  const mentor = '10000000-0000-4000-8000-000000000003';
  const operator = '10000000-0000-4000-8000-000000000004';
  for (const [id, identifier] of [[owner, 'UJI-A'], [pending, 'UJI-B'], [mentor, 'UJI-C'], [operator, 'UJI-D']]) {
    await db.query('insert into auth.users values ($1,$2,$3)', [
      id, identifier.toLowerCase() + '@example.invalid',
      JSON.stringify({ nama: 'Profil fixture', nim: identifier }),
    ]);
  }
  await db.exec("insert into groups (id,nama_kelompok) values ('20000000-0000-4000-8000-000000000001','Kelompok Uji')");
  await db.query(`update profiles set group_id = '20000000-0000-4000-8000-000000000001',
    status_akun = 'aktif' where id != $1`, [pending]);
  await db.query("update profiles set role = 'admin' where id = $1", [mentor]);
  await db.query("update profiles set role = 'super_admin' where id = $1", [operator]);
  await db.query("insert into notes (user_id, isi_catatan) values ($1,'Catatan sintetis')", [owner]);

  const { rows: [grants] } = await db.query(`select
    has_column_privilege('authenticated','profiles','qr_token','SELECT') as qr_token_select,
    has_column_privilege('authenticated','profiles','role','UPDATE') as profile_role_update,
    has_column_privilege('authenticated','penilaian_asa','posttest','SELECT') as posttest_select`);
  assert.equal(grants.qr_token_select, false);

  for (const id of [owner, pending, mentor, operator]) {
    await db.exec('set role authenticated');
    await db.query("select set_config('request.jwt.claim.role','authenticated',false), set_config('request.jwt.claim.sub',$1,false)", [id]);
    const { rows: [row] } = await db.query(`select
      (select count(*)::int from profiles) as profiles,
      (select count(*)::int from groups) as groups,
      (select count(*)::int from notes) as notes,
      (select status_akun from profiles where id=auth.uid()) as status`);
    assert.equal(row.notes, id === owner ? 1 : 0);
    assert.equal(row.status, id === pending ? 'pending' : 'aktif');
    console.log('Fixture', row);
    await db.exec('reset role');
  }

  await db.exec('set role anon');
  const { rows: [nimLookup] } = await db.query(
    'select get_email_by_nim($1) as email', ['UJI-A'],
  );
  assert.equal(nimLookup.email, 'uji-a@example.invalid');
  await db.exec('reset role');
  await db.exec("select set_config('request.jwt.claim.sub','',false)");
  await db.query('update auth.users set email=$1 where id=$2', ['confirmed@example.invalid', owner]);
  assert.equal((await db.query('select email from profiles where id=$1', [owner])).rows[0].email, 'confirmed@example.invalid');
  await db.exec('set role anon');
  assert.equal((await db.query("select get_email_by_nim('UJI-A') as email")).rows[0].email, 'confirmed@example.invalid');
  await db.exec('reset role');

  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [operator]);
  await db.query("select approve_user($1,'aktif')", [pending]);
  const { rows: [approved] } = await db.query(
    'select status_akun from profiles where id=$1', [pending],
  );
  assert.equal(approved.status_akun, 'aktif');
  await db.exec('reset role');
  console.log('Fixture NIM lookup and approval assertions passed.');


  const group = '20000000-0000-4000-8000-000000000001';
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [mentor]);
  const { rows: [session] } = await db.query(
    "insert into sessions(group_id,judul_materi,created_by) values ($1,'Liqa fixture',$2) returning id",
    [group, mentor],
  );
  await assert.rejects(
    db.query("insert into sessions(group_id,created_by) values($1,$2)", [group, mentor]),
    { code: '23505' },
  );
  const checkIn = "insert into attendances(session_id,user_id,scanned_by,status) values($1,$2,$3,'hadir')";
  await db.query(checkIn, [session.id, owner, mentor]);
  await assert.rejects(db.query(checkIn, [session.id, owner, mentor]), { code: '23505' });
  await db.query("update sessions set is_open=false, ditutup_at=now() where id=$1", [session.id]);
  await assert.rejects(db.query(checkIn, [session.id, pending, mentor]), { code: '42501' });
  await db.exec('reset role');

  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [owner]);
  const countHistory = () => db.query(
    "select count(*)::int as total from attendances a join sessions s on s.id=a.session_id where a.user_id=auth.uid()",
  );
  assert.equal((await countHistory()).rows[0].total, 1);
  await assert.rejects(db.query("update profiles set role='super_admin' where id=$1", [owner]), { code: '42501' });
  await assert.rejects(db.query("update profiles set email='unconfirmed@example.invalid' where id=$1", [owner]), { code: '42501' });
  await db.exec('reset role');
  await db.exec("select set_config('request.jwt.claim.sub','',false)");
  await db.exec("update profiles set group_id=null where id='10000000-0000-4000-8000-000000000001'");
  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [owner]);
  const totalAfterMove = (await countHistory()).rows[0].total;
  assert.equal(totalAfterMove, 1);
  await db.exec('reset role');
  await db.exec("select set_config('request.jwt.claim.sub','',false)");
  console.log('Fixture attendance verified unique open session, unique check-in, and history visibility before/after a group change.');
  await replayAsa(db, { owner, mentor, operator, group });

  await db.exec('set role authenticated');
  await db.query("select set_config('request.jwt.claim.sub',$1,false)", [operator]);
  await assert.rejects(db.query(
    "select save_group_with_mentor(null,'Fixture gagal',null,null,$1)", [mentor],
  ), { code: '22023' });
  assert.equal((await db.query("select id from groups where nama_kelompok='Fixture gagal'")).rows.length, 0);
  const { rows: [{ id: temporaryGroup }] } = await db.query(
    "select save_group_with_mentor(null,'Fixture atomik',null,null,null) as id",
  );
  await assert.rejects(db.query('select set_group_mentor($1,$2,null)', [temporaryGroup, mentor]), { code: '40001' });
  await assert.rejects(db.query('select delete_group_safely($1,true)', [group]), { code: '23503' });
  assert.equal((await db.query('select group_id from profiles where id=$1', [mentor])).rows[0].group_id, group);
  await db.query('select delete_group_safely($1,false)', [temporaryGroup]);
  assert.equal((await db.query('select id from groups where id=$1', [temporaryGroup])).rows.length, 0);
  await db.exec('reset role');
  await db.exec("select set_config('request.jwt.claim.sub','',false)");
  console.log('Group contract verified: rollback on invalid mentor, stale assignments, and history-safe group deletion.');
  await replayTahfidzTargets(db);
  await replayTahfidzPairing(db);
  await replayTahfidzReview(db);
  await replayTahfidzExam(db);
  await replayTahfidzHistory(db);
  await replayTahfidzStaff(db);
  if (process.argv.includes('--clients')) {
    const { replayTahfidzClients } = await import('./replay_tahfidz_clients.mjs');
    await replayTahfidzClients(db);
  }
  const baselineMigrations = files.filter(file => !file.startsWith('20261202')).length;
  assert.equal(baselineMigrations, 23, 'baseline migration count changed');
  assert.equal(files.length - baselineMigrations, 10, 'additive Tahfidz migration count changed');
  await replayTahfidzRegression(db, { migrationCount: files.length });
  await replayTahfidzRelease(db, { hardeningMigration });
  console.log('Tahfidz release rehearsal verified: flags-off baseline, kill switch during an in-flight session, read-only history, re-enable/resume, and idempotent hardening forward-fix.');
  const queries = {
    version: 'show server_version',
    policies: "select tablename, cmd, count(*)::int from pg_policies where schemaname='public' group by tablename,cmd order by tablename,cmd",
    functions: `select proname, pg_get_function_identity_arguments(p.oid) as arguments,
      prosecdef as definer, pg_get_userbyid(proowner) as owner,
      has_function_privilege('anon',p.oid,'EXECUTE') as anon_execute,
      has_function_privilege('authenticated',p.oid,'EXECUTE') as authenticated_execute
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='public' and proname in ('calculate_penilaian','get_penilaian_with_profile',
        'get_my_qr_token','get_profile_by_token','get_email_by_nim','approve_user')
      order by proname,arguments`,
    view: "select relname, reloptions, pg_get_userbyid(relowner) as owner from pg_class where relname='penilaian_user_view'",
    publication: "select tablename from pg_publication_tables where pubname='supabase_realtime' order by tablename",
  };
  const catalog = {};
  for (const [name, query] of Object.entries(queries)) catalog[name] = (await db.query(query)).rows;
  console.log(JSON.stringify({ migrationCount: files.length, baselineMigrations, grants, ...catalog }, null, 2));
} finally {
  await db.close();
}
