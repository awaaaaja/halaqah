// Sprint 04 policy replay: notes, daily_worship_logs and quran_bookmarks.
//
// Runs the real Supabase migrations on PGlite, then replays the row-level
// security decisions the app depends on:
//   * catatan (notes) are private to their owner — no admin back door;
//   * amalan (daily_worship_logs) are owner-CRUD with scoped staff reads;
//   * quran bookmarks are owner-only;
//   * the updated_at trigger is the optimistic "revision" used by the
//     race-edit guards, so a stale revision matches zero rows.
//
// Usage: node tool/replay_study.mjs <path-to-pglite-package>

import assert from 'node:assert/strict';
import { readdir, readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

if (!process.argv[2]) throw new Error('Provide the path to a temporary @electric-sql/pglite package.');
const root = process.argv[2];
const { PGlite } = await import(pathToFileURL(resolve(root, 'dist/index.js')));
const { pgcrypto } = await import(pathToFileURL(resolve(root, 'dist/contrib/pgcrypto.js')));
const migrations = new URL('../../supabase/migrations/', import.meta.url);
const db = new PGlite({ extensions: { pgcrypto } });

const owner = '10000000-0000-4000-8000-000000000001';
const other = '10000000-0000-4000-8000-000000000002';
const mentor = '10000000-0000-4000-8000-000000000003';
const operator = '10000000-0000-4000-8000-000000000004';
const staleRevision = '2026-01-01T00:00:00+00:00';

/** Runs [body] as `authenticated` with the given user's JWT claim. */
async function asUser(id, body) {
  await db.exec('set role authenticated');
  await db.query(
    "select set_config('request.jwt.claim.role','authenticated',false), set_config('request.jwt.claim.sub',$1,false)",
    [id],
  );
  try {
    return await body();
  } finally {
    await db.exec('reset role');
    await db.exec("select set_config('request.jwt.claim.sub','',false)");
  }
}

const count = async (table) =>
  (await db.query(`select count(*)::int as n from ${table}`)).rows[0].n;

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

  const files = (await readdir(migrations)).filter((name) => name.endsWith('.sql')).sort();
  for (const file of files) {
    await db.exec(await readFile(new URL(file, migrations), 'utf8'));
  }
  console.log('Applied', files.length, 'migrations');

  for (const [id, identifier] of [
    [owner, 'UJI-A'],
    [other, 'UJI-B'],
    [mentor, 'UJI-C'],
    [operator, 'UJI-D'],
  ]) {
    await db.query('insert into auth.users values ($1,$2,$3)', [
      id,
      identifier.toLowerCase() + '@example.invalid',
      JSON.stringify({ nama: 'Profil fixture', nim: identifier }),
    ]);
  }
  await db.exec("insert into groups (id,nama_kelompok) values ('20000000-0000-4000-8000-000000000001','Kelompok Uji')");
  await db.query(`update profiles set group_id = '20000000-0000-4000-8000-000000000001',
    status_akun = 'aktif' where id != $1`, [other]);
  await db.query("update profiles set role = 'admin' where id = $1", [mentor]);
  await db.query("update profiles set role = 'super_admin' where id = $1", [operator]);
  await db.query("update profiles set status_akun = 'aktif' where id = $1", [other]);

  // One row per table for each member, written through RLS as the owner.
  await asUser(owner, async () => {
    await db.query(
      "insert into notes (user_id,tanggal,materi,isi_catatan,tags) values ($1,'2026-11-20','Kajian Tafsir','Isi sintetis',array['tafsir'])",
      [owner],
    );
    await db.query(
      "insert into daily_worship_logs (user_id,tanggal,shalat_subuh,berhalangan) values ($1,'2026-11-20','tepat_waktu',false)",
      [owner],
    );
    await db.query('insert into quran_bookmarks (user_id,surat_nomor,ayat_nomor) values ($1,1,2)', [owner]);
  });
  await asUser(other, async () => {
    await db.query("insert into notes (user_id,isi_catatan) values ($1,'Catatan orang lain')", [other]);
    await db.query("insert into daily_worship_logs (user_id,tanggal,shalat_subuh) values ($1,'2026-11-21','tepat_waktu')", [other]);
  });

  // ---- Catatan: owner-only, including against admins ----
  await asUser(owner, async () => {
    assert.equal(await count('notes'), 1, 'owner reads only their own note');
    await assert.rejects(
      db.query('insert into notes (user_id,isi_catatan) values ($1,$2)', [other, 'nyasar']),
      { code: '42501' },
      'inserting a note for someone else violates RLS',
    );
    const update = await db.query("update notes set isi_catatan='diubah' where user_id=$1 returning id", [other]);
    assert.equal(update.rows.length, 0, 'another member\'s note is invisible to updates');
    const remove = await db.query('delete from notes where user_id=$1 returning id', [other]);
    assert.equal(remove.rows.length, 0, 'another member\'s note is invisible to deletes');
  });
  await asUser(other, async () => {
    assert.equal(await count('notes'), 1, 'the second member reads only their own note');
  });
  for (const admin of [mentor, operator]) {
    await asUser(admin, async () => {
      assert.equal(await count('notes'), 0, 'admins have no policy on catatan');
    });
  }

  // ---- Catatan: the updated_at trigger backs the race-edit guard ----
  await db.exec('alter table notes disable trigger trg_notes_updated_at');
  await db.query("update notes set updated_at=$1 where user_id=$2", [staleRevision, owner]);
  await db.exec('alter table notes enable trigger trg_notes_updated_at');
  await asUser(owner, async () => {
    const fresh = await db.query(
      `update notes set isi_catatan='revisi satu'
       where user_id=$1 and updated_at=$2
       returning id, updated_at > $2::timestamptz as bumped`,
      [owner, staleRevision],
    );
    assert.equal(fresh.rows.length, 1, 'a matching revision updates the note');
    assert.equal(fresh.rows[0].bumped, true, 'the trigger rewrites updated_at');
    const stale = await db.query(
      "update notes set isi_catatan='revisi dua' where user_id=$1 and updated_at=$2 returning id",
      [owner, staleRevision],
    );
    assert.equal(stale.rows.length, 0, 'a stale revision matches no row (PostgREST 406 -> conflict)');
  });

  // ---- Amalan: owner CRUD, admin read-only ----
  await asUser(owner, async () => {
    assert.equal(await count('daily_worship_logs'), 1, 'owner reads only their own logs');
    await assert.rejects(
      db.query("insert into daily_worship_logs (user_id,tanggal) values ($1,'2026-11-22')", [other]),
      { code: '42501' },
      'writing an amalan for someone else violates RLS',
    );
    const update = await db.query("update daily_worship_logs set catatan_harian='x' where user_id=$1 returning id", [other]);
    assert.equal(update.rows.length, 0, 'another member\'s log is invisible to updates');
  });
  await asUser(other, async () => {
    assert.equal(await count('daily_worship_logs'), 1, 'the second member reads only their own logs');
  });

  for (const admin of [mentor, operator]) {
    await asUser(admin, async () => {
      assert.equal(
        await count('daily_worship_logs'),
        admin === mentor ? 1 : 2,
        'mentors read their current group, operators read across groups',
      );
      await assert.rejects(
        db.query("insert into daily_worship_logs (user_id,tanggal) values ($1,'2026-11-23')", [owner]),
        { code: '42501' },
        'admins cannot write amalan for members',
      );
      const update = await db.query(
        "update daily_worship_logs set catatan_harian='admin' where user_id=$1 returning id",
        [owner],
      );
      assert.equal(update.rows.length, 0, 'the admin policy is SELECT-only');
    });
  }

  // ---- Amalan: race-edit guard uses the same updated_at revision ----
  await db.exec('alter table daily_worship_logs disable trigger trg_daily_worship_logs_updated_at');
  await db.query('update daily_worship_logs set updated_at=$1 where user_id=$2', [staleRevision, owner]);
  await db.exec('alter table daily_worship_logs enable trigger trg_daily_worship_logs_updated_at');
  await asUser(owner, async () => {
    const fresh = await db.query(
      `update daily_worship_logs set catatan_harian='revisi satu'
       where user_id=$1 and updated_at=$2
       returning id, updated_at > $2::timestamptz as bumped`,
      [owner, staleRevision],
    );
    assert.equal(fresh.rows.length, 1, 'a matching revision updates the log');
    assert.equal(fresh.rows[0].bumped, true, 'the trigger rewrites updated_at');
    const stale = await db.query(
      "update daily_worship_logs set catatan_harian='revisi dua' where user_id=$1 and updated_at=$2 returning id",
      [owner, staleRevision],
    );
    assert.equal(stale.rows.length, 0, 'a stale revision matches no row (PostgREST 406 -> conflict)');
  });

  // ---- Bookmark: owner-only ----
  await asUser(owner, async () => {
    assert.equal(await count('quran_bookmarks'), 1, 'owner reads only their own bookmark');
    await assert.rejects(
      db.query('insert into quran_bookmarks (user_id,surat_nomor) values ($1,2)', [other]),
      { code: '42501' },
      'writing a bookmark for someone else violates RLS',
    );
  });
  await asUser(other, async () => {
    assert.equal(await count('quran_bookmarks'), 0, 'the bookmark of another member stays hidden');
    const remove = await db.query('delete from quran_bookmarks where user_id=$1 returning id', [owner]);
    assert.equal(remove.rows.length, 0, 'another member\'s bookmark is invisible to deletes');
  });
  await asUser(mentor, async () => {
    assert.equal(await count('quran_bookmarks'), 0, 'admins have no policy on bookmarks');
  });

  const queries = {
    policies: `select tablename, cmd, count(*)::int from pg_policies
      where schemaname='public' and tablename in ('notes','daily_worship_logs','quran_bookmarks')
      group by tablename, cmd order by tablename, cmd`,
    triggers: `select tgname, relname from pg_trigger t
      join pg_class c on c.oid=t.tgrelid
      where not tgisinternal and tgname like 'trg_%updated_at'
      order by relname`,
    publication: `select tablename from pg_publication_tables
      where pubname='supabase_realtime'
      and tablename in ('notes','daily_worship_logs','quran_bookmarks')
      order by tablename`,
  };
  const catalog = {};
  for (const [name, query] of Object.entries(queries)) catalog[name] = (await db.query(query)).rows;
  console.log(JSON.stringify({ migrationCount: files.length, ...catalog }, null, 2));
  console.log('Sprint 04 policy replay passed.');
} finally {
  await db.close();
}
