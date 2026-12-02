import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { mkdtemp, readFile, readdir, realpath, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { setTimeout as pause } from 'node:timers/promises';
import { claimSql, pairingFixture } from './replay_tahfidz_pairing.mjs';
import { replayTahfidzReview, resolveSql, reviewFixture, startListeningSession, submitListeningReview } from './replay_tahfidz_review.mjs';
import { replayTahfidzExam } from './replay_tahfidz_exam.mjs';
import { checkTahfidzHistoryIndexes, replayTahfidzHistory } from './replay_tahfidz_history.mjs';

if (!process.argv[2]) throw Error('Pass the directory of a temporary embedded-postgres installation.');
const { default: EmbeddedPostgres } = await import(pathToFileURL(resolve(process.argv[2], 'dist/index.js')));
const temp = await realpath(tmpdir());
const directory = await mkdtemp(join(temp, 'halaqah-pairing-test-'));
const server = new EmbeddedPostgres({
  databaseDir: join(directory, 'db'),
  password: randomUUID(),
  port: 55433,
  initdbFlags: ['--encoding=UTF8'],
  postgresFlags: ['-h', '127.0.0.1'],
  onLog() {},
  onError() {},
});
const connections = [];
let running = false;

async function connect() {
  const client = server.getPgClient('postgres','127.0.0.1');
  connections.push(client);
  await client.connect();
  return client;
}

try {
  await server.initialise();
  await server.start();
  running = true;
  const owner = await connect();
  const first = await connect();
  const second = await connect();
  await owner.query(`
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
  const migrations = new URL('../../supabase/migrations/', import.meta.url);
  for (const file of (await readdir(migrations)).filter(name => name.endsWith('.sql')).sort()) {
    await owner.query(await readFile(new URL(file, migrations),'utf8'));
  }
  const db = { query: (...args) => owner.query(...args), exec: sql => owner.query(sql) };
  const { reciter, first: actorA, second: actorB, asActor, create, transition } = await pairingFixture(db);

  async function beginAs(client, actor) {
    await client.query('begin');
    await client.query('set local role authenticated');
    await client.query("select set_config('request.jwt.claim.sub',$1,true)",[actor]);
  }

  async function assertContended() {
    for (let i = 0; i < 80; i++) {
      const { rows } = await owner.query('select $1::integer = any(pg_blocking_pids($2)) as waiting',
        [first.processID,second.processID]);
      if (rows[0].waiting) return;
      await pause(50);
    }
    assert.fail('The two PostgreSQL transactions did not contend.');
  }

  for (const challengerUsesManualCode of [false,true]) {
    const issued = await asActor(reciter, async () => {
      const draft = await create();
      return transition('issue_pairing',draft.session_id,0);
    });
    await beginAs(first, actorA);
    await beginAs(second, actorB);
    const primary = await first.query(claimSql,[randomUUID(),issued.qr_payload,null]);
    assert.equal(primary.rows[0].value.ok,true);
    const contender = second.query(claimSql,[
      randomUUID(), challengerUsesManualCode ? null : issued.qr_payload,
      challengerUsesManualCode ? issued.manual_code : null,
    ]).then(result => ({ result }), error => ({ error }));
    await assertContended();
    await first.query('commit');
    const outcome = await contender;
    if (outcome.error) throw outcome.error;
    await second.query('commit');
    assert.deepEqual(outcome.result.rows[0].value,{ok:false,error:'PAIRING_INVALID'});
    const { rows: [stored] } = await owner.query(`
      select s.listener_id,s.revision,s.status,
        (select count(*)::int from tahfidz_pairing_tokens where session_id=s.id and consumed_at is not null) as consumed
      from tahfidz_sessions s where id=$1
    `,[issued.session.session_id]);
    assert.deepEqual(stored,{listener_id:actorA,revision:2,status:'paired',consumed:1});
    await asActor(reciter, () => transition('cancel_session',issued.session.session_id,2));
    console.log('Concurrent claims passed: QR vs ' + (challengerUsesManualCode ? 'manual code' : 'QR') +
      '; contender waited for the winner and exactly one credential was consumed.');
  }
  await replayTahfidzReview(db);
  const listening = await pairingFixture(db);
  const session = await startListeningSession(listening);
  const submitted = await listening.asActor(listening.first,
    () => submitListeningReview(db,session.session_id,session.revision,reviewFixture.revised));
  const input = [session.session_id,submitted.revision,submitted.review.assessment_id];
  await beginAs(first,listening.reciter);
  await beginAs(second,listening.reciter);
  const accepted = await first.query(resolveSql,[...input,'accept',randomUUID(),null]);
  assert.equal(accepted.rows[0].value.status,'completed');
  const { rows: [uncommitted] } = await owner.query(`
    select s.status, (select count(*)::int from tahfidz_ayah_progress where user_id=s.reciter_id) as progress
    from tahfidz_sessions s where id=$1
  `,[session.session_id]);
  assert.deepEqual(uncommitted,{status:'reviewed',progress:0});
  const other = second.query(resolveSql,[...input,'dispute',randomUUID(),'QA concurrent dispute'])
    .then(result => ({ result }),error => ({ error }));
  await assertContended();
  await first.query('commit');
  assert.equal((await other).error?.message,'STALE_REVISION');
  await second.query('rollback');
  const { rows: [committed] } = await owner.query(`
    select s.status,
      (select count(*)::int from tahfidz_ayah_progress where user_id=s.reciter_id) as progress,
      (select count(*)::int from tahfidz_assessment_resolutions where session_id=s.id) as decisions
    from tahfidz_sessions s where id=$1
  `,[session.session_id]);
  assert.deepEqual(committed,{status:'completed',progress:2,decisions:1});
  console.log('Concurrent review resolution passed: accept and projection commit together; the competing dispute was rejected.');
  await replayTahfidzExam(db);
  await replayTahfidzHistory(db);
  await checkTahfidzHistoryIndexes(db);

  const { rows: [{ n }] } = await owner.query('select count(*)::int as n from attendances');
  assert.equal(n,0);
} finally {
  await Promise.allSettled(connections.map(client => client.end()));
  if (running) await server.stop();
  if (dirname(await realpath(directory)) !== temp) throw Error('Unexpected temporary database path.');
  await rm(directory,{ recursive:true,force:true });
}
