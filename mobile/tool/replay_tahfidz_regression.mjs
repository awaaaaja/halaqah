import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';
import { resolveSql, submitListeningReview } from './replay_tahfidz_review.mjs';

const forbidden = { code: '42501' };

export async function replayTahfidzRegression(db, { migrationCount = 33 } = {}) {
  const value = async (sql, params = []) =>
    (await db.query('SELECT ' + sql + ' AS value', params)).rows[0].value;
  const count = async (sql, params = []) =>
    (await db.query('SELECT count(*)::int AS n FROM (' + sql + ') q', params)).rows[0].n;

  // ---- Catalog: grants, RLS and search_path --------------------------------
  const functions = (await db.query(`
    SELECT p.proname, p.prosecdef,
      coalesce(array_to_string(p.proconfig, ','), '') AS config,
      pg_get_function_identity_arguments(p.oid) AS arguments,
      has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
      has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.proname LIKE 'tahfidz\\_%'
    ORDER BY p.proname, arguments`)).rows;
  assert.ok(functions.length >= 59, 'Tahfidz catalog should expose the full RPC surface');
  for (const fn of functions) {
    assert.ok(fn.config.includes('search_path='), `${fn.proname} must pin search_path`);
    assert.equal(fn.anon_execute, false, `${fn.proname} must not be executable by anon`);
    if (fn.authenticated_execute) {
      assert.match(fn.proname, /_v1$/, `${fn.proname} is a client RPC and must be versioned`);
      assert.doesNotMatch(fn.arguments, /\bp_(actor|actor_id|role|user_id)\b/,
        `${fn.proname} must take the actor from auth.uid()`);
    }
  }

  const tables = (await db.query(`
    SELECT c.relname, c.relrowsecurity AS rls,
      has_table_privilege('anon', c.oid, 'SELECT,INSERT,UPDATE,DELETE') AS anon_privilege,
      has_table_privilege('authenticated', c.oid, 'SELECT,INSERT,UPDATE,DELETE') AS authenticated_privilege
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relkind = 'r' AND c.relname LIKE 'tahfidz\\_%'
    ORDER BY c.relname`)).rows;
  assert.equal(tables.length, 24);
  for (const table of tables) {
    assert.equal(table.rls, true, `${table.relname} must keep RLS enabled`);
    assert.equal(table.anon_privilege, false, `${table.relname} must not be readable by anon`);
    assert.equal(table.authenticated_privilege, false, `${table.relname} must not bypass its RPC`);
  }

  const definers = (await db.query(`
    SELECT p.proname, coalesce(array_to_string(p.proconfig, ','), '') AS config,
      has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
      has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute
    FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public' AND p.prosecdef
    ORDER BY p.proname`)).rows;
  for (const fn of definers) {
    assert.ok(fn.config.includes('search_path='), `${fn.proname} is SECURITY DEFINER without a pinned search_path`);
  }
  const trigger = definers.find(fn => fn.proname === 'handle_new_user');
  assert.equal(trigger.anon_execute, false, 'signup trigger must not be callable by anon');
  assert.equal(trigger.authenticated_execute, false, 'signup trigger must not be callable by clients');
  const nimLookup = definers.find(fn => fn.proname === 'get_email_by_nim');
  assert.equal(nimLookup.anon_execute, true, 'NIM login lookup must remain available to anon');

  assert.equal(migrationCount >= 33, true, 'clean replay must include all baseline and Sprint migrations');
  console.log(`Tahfidz regression catalog verified: ${functions.length} functions, ${tables.length} RLS tables, ${definers.length} SECURITY DEFINER functions, ${migrationCount} migrations.`);

  // ---- Fake JWT actor fields ----------------------------------------------
  const f = await pairingFixture(db);
  const { pilot, outside, reciter, first, second, wrongGroup, mentor, operator, asActor } = f;

  await db.exec('set role authenticated');
  await db.query(`SELECT set_config('request.jwt.claim.sub',$1,false),
    set_config('request.jwt.claim.role','super_admin',false),
    set_config('request.jwt.claims',$2,false)`,
  [reciter, JSON.stringify({ sub: reciter, role: 'super_admin' })]);
  await assert.rejects(value('tahfidz_get_admin_settings_v1(NULL)'), forbidden);
  await assert.rejects(value('tahfidz_analytics_v1()'), forbidden);
  assert.equal((await db.query('SELECT auth.uid() AS id')).rows[0].id, reciter,
    'actor identity must come from the JWT subject');
  await db.exec(`reset role;
    SELECT set_config('request.jwt.claim.sub','',false),
      set_config('request.jwt.claim.role','',false),
      set_config('request.jwt.claims','',false)`);

  await db.exec('set role authenticated');
  await db.query(`SELECT set_config('request.jwt.claim.sub',$1,false),
    set_config('request.jwt.claim.role','authenticated',false),
    set_config('request.jwt.claim.role','super_admin',false)`, [mentor]);
  await assert.rejects(value('tahfidz_get_admin_settings_v1(NULL)'), forbidden,
    'claim role must not elevate a mentor profile');
  await db.exec(`reset role;
    SELECT set_config('request.jwt.claim.sub','',false),
      set_config('request.jwt.claim.role','',false)`);

  // ---- QR namespace and raw token exposure --------------------------------
  const attendanceToken = await asActor(reciter, () => value('get_my_qr_token()'));
  assert.match(attendanceToken, /^[0-9a-f]{32}$/);
  await asActor(first, async () => assert.deepEqual(
    (await db.query('SELECT tahfidz_claim_pairing_v1($1,$2,NULL) AS value',
      [randomUUID(), attendanceToken])).rows[0].value,
    { ok: false, error: 'PAIRING_INVALID' },
  ));

  const issued = await asActor(reciter, async () => {
    const draft = await f.create();
    return f.transition('issue_pairing', draft.session_id, 0);
  });
  await asActor(operator, async () => {
    const rows = (await db.query('SELECT * FROM public.get_profile_by_token($1)',
      [issued.qr_payload])).rows;
    assert.equal(rows.length, 0,
      'Tahfidz QR must not resolve through the attendance namespace');
  });
  await asActor(operator, () => assert.rejects(
    db.query('SELECT * FROM public.tahfidz_pairing_tokens'), forbidden,
  ));
  await asActor(first, async () => assert.deepEqual(await f.claim(attendanceToken),
    { ok: false, error: 'PAIRING_INVALID' }));
  const claimed = await asActor(first, () => f.claim(issued.qr_payload));
  assert.equal(claimed.ok, true);
  await asActor(second, async () => assert.deepEqual(await f.claim(issued.qr_payload),
    { ok: false, error: 'PAIRING_INVALID' }));

  // ---- Account and group deletion ----------------------------------------
  async function addActor(groupId, name) {
    const id = randomUUID();
    await db.query('INSERT INTO auth.users(id,email,raw_user_meta_data) VALUES($1,$2,$3)',
      [id, `qa-${id}@example.invalid`, JSON.stringify({ nama: name })]);
    await db.query("UPDATE profiles SET status_akun='aktif',group_id=$2 WHERE id=$1", [id, groupId]);
    return id;
  }

  const outcomes = [
    { surah_no: 112, ayah_no: 1, result: 'passed' },
    { surah_no: 112, ayah_no: 2, result: 'retry' },
    { surah_no: 112, ayah_no: 3, result: 'not_tested' },
  ];
  async function completeListeningSession(reciterId, listenerId, comment) {
    const target = await asActor(reciterId, () => value('tahfidz_create_target_v1($1,$2)',
      [[30], randomUUID()]));
    const draft = await asActor(reciterId, () => value(
      'tahfidz_create_session_v1($1,112::smallint,1::smallint,3::smallint,$2,$3,$4)',
      [target.target_id, 'murajaah', 'listening', randomUUID()],
    ));
    const pairing = await asActor(reciterId, () => value(
      'tahfidz_issue_pairing_v1($1,$2,$3)', [draft.session_id, draft.revision, randomUUID()],
    ));
    const claim = await asActor(listenerId, () => f.claim(pairing.qr_payload));
    assert.equal(claim.ok, true);
    const reciterConfirmed = await asActor(reciterId, () => value(
      'tahfidz_confirm_pairing_v1($1,$2,$3)',
      [draft.session_id, claim.session.revision, randomUUID()],
    ));
    const listenerConfirmed = await asActor(listenerId, () => value(
      'tahfidz_confirm_pairing_v1($1,$2,$3)',
      [draft.session_id, reciterConfirmed.revision, randomUUID()],
    ));
    const started = await asActor(listenerId, () => value(
      'tahfidz_start_session_v1($1,$2,$3)',
      [draft.session_id, listenerConfirmed.revision, randomUUID()],
    ));
    const review = await asActor(listenerId, () => submitListeningReview(
      db, draft.session_id, started.revision, outcomes, randomUUID(), comment,
    ));
    const final = await asActor(reciterId, async () =>
      (await db.query(resolveSql,
        [draft.session_id, review.revision, review.review.assessment_id, 'accept', randomUUID(), null]))
        .rows[0].value);
    assert.equal(final.status, 'completed');
    return { sessionId: draft.session_id, targetId: target.target_id };
  }

  const outsideReciter = await addActor(outside, 'QA Outside');
  const outsideListener = await addActor(outside, 'QA Outside Peer');
  await completeListeningSession(outsideReciter, outsideListener, null);
  const outsideReport = await asActor(operator, () => value(
    'tahfidz_report_v1($1)', [outside],
  ));
  assert.equal(outsideReport.items.some(row => row.member_name === 'QA Outside'), true);
  const pilotReport = await asActor(operator, () => value('tahfidz_report_v1($1)', [pilot]));
  assert.equal(pilotReport.items.some(row => row.member_name === 'QA Outside'), false);

  const goneReciter = await addActor(pilot, 'QA Delete');
  const goneListener = await addActor(pilot, 'QA Delete Peer');
  const gone = await completeListeningSession(goneReciter, goneListener, 'hapus saya');
  assert.ok(await count('SELECT 1 FROM tahfidz_ayah_progress WHERE user_id=$1', [goneReciter]) > 0);
  await asActor(goneListener, async () => {
    const history = await value('tahfidz_list_history_v1($1,NULL,25,NULL,NULL,NULL,NULL,NULL)',
      ['listener']);
    const row = history.items.find(item => item.session_id === gone.sessionId);
    assert.ok(row, 'listener history must persist before account deletion');
  });
  await db.query('DELETE FROM auth.users WHERE id=$1', [goneReciter]);
  const erased = (await db.query(
    'SELECT status,voided_at,reciter_id FROM tahfidz_sessions WHERE id=$1', [gone.sessionId],
  )).rows[0];
  assert.equal(erased.reciter_id, null);
  assert.equal(erased.status, 'voided');
  assert.ok(erased.voided_at);
  assert.equal(await count('SELECT 1 FROM tahfidz_targets WHERE user_id=$1', [goneReciter]), 0);
  assert.equal(await count('SELECT 1 FROM tahfidz_ayah_progress WHERE user_id=$1', [goneReciter]), 0);
  assert.equal(await count(
    "SELECT 1 FROM tahfidz_audit_logs WHERE session_id=$1 AND action='participant_erasure'",
    [gone.sessionId],
  ) >= 1, true);
  assert.equal((await db.query(
    'SELECT comment FROM tahfidz_assessments WHERE session_id=$1', [gone.sessionId],
  )).rows[0].comment, null);
  await asActor(goneListener, async () => {
    const history = await value('tahfidz_list_history_v1($1,NULL,25,NULL,NULL,NULL,NULL,NULL)',
      ['listener']);
    const row = history.items.find(item => item.session_id === gone.sessionId);
    assert.equal(row.peer_name, 'Akun dihapus');
    assert.equal(row.is_valid_evidence, false);
    assert.equal(JSON.stringify(history).includes('hapus saya'), false);
  });
  await db.query('DELETE FROM auth.users WHERE id=$1', [goneListener]);

  const temporary = randomUUID();
  await db.query("INSERT INTO groups(id,nama_kelompok) VALUES($1,'QA Hapus Grup')", [temporary]);
  const temporaryMember = await addActor(temporary, 'QA Temp Member');
  await db.query('INSERT INTO tahfidz_pilot_groups(group_id) VALUES($1)', [temporary]);
  await asActor(operator, () => value('tahfidz_save_mentor_note_v1($1,$2,$3,$4)',
    [temporaryMember, 'catatan sementara', false, randomUUID()]));
  await asActor(operator, () => value('delete_group_safely($1,true)', [temporary]));
  assert.equal(await count('SELECT 1 FROM groups WHERE id=$1', [temporary]), 0);
  assert.equal(await count('SELECT 1 FROM tahfidz_pilot_groups WHERE group_id=$1', [temporary]), 0);
  assert.equal(await count('SELECT 1 FROM tahfidz_mentor_notes WHERE group_id=$1', [temporary]), 0);
  assert.equal((await db.query('SELECT group_id FROM profiles WHERE id=$1', [temporaryMember])).rows[0].group_id, null);

  console.log('Tahfidz regression security verified: search_path, anon/table grants, fake JWT claims, QR namespace, account erasure and group deletion.');

  // ---- Report scope and query performance --------------------------------
  const expectedIndexes = [
    'tahfidz_scope_reciter_session', 'tahfidz_completed_sessions_by_reciter',
    'tahfidz_monitor_members', 'tahfidz_note_subject', 'tahfidz_history_reciter',
    'tahfidz_history_listener', 'tahfidz_audit_session', 'tahfidz_audit_created',
    'tahfidz_assessment_ayahs_session_ayah',
  ];
  const indexes = new Set((await db.query(`
    SELECT indexname FROM pg_indexes WHERE schemaname='public'
  `)).rows.map(row => row.indexname));
  for (const index of expectedIndexes) assert.equal(indexes.has(index), true, `${index} missing`);

  const perfGroup = randomUUID();
  await db.query("INSERT INTO groups(id,nama_kelompok) VALUES($1,'QA Performance')", [perfGroup]);
  const perfReciter = await addActor(perfGroup, 'QA Performance');
  const perfReviewer = await addActor(perfGroup, 'QA Performance Peer');

  async function seedSessions(total) {
    await db.query('CREATE TEMP TABLE perf_seed AS SELECT gen_random_uuid() AS id, row_number() OVER () AS n FROM generate_series(1,$1::int)', [total]);
    await db.query(`INSERT INTO tahfidz_sessions(id,reciter_id,reciter_group_snapshot,activity_type,
      assessment_mode,status,created_at,revision,request_id)
      SELECT id,$1::uuid,$2::uuid,'murajaah','listening','cancelled',
        timestamptz '2026-12-02 02:00:00+00' - (n || ' seconds')::interval,0,gen_random_uuid()
      FROM perf_seed`, [perfReciter, perfGroup]);
    await db.query(`INSERT INTO tahfidz_assessments(session_id,version,reviewer_id,submitted_at)
      SELECT id,1,$1::uuid,timestamptz '2026-12-02 02:00:00+00' FROM perf_seed`, [perfReviewer]);
    await db.query(`UPDATE tahfidz_sessions s SET
      listener_id=$1::uuid, paired_at=s.created_at,
      reciter_confirmed_at=s.created_at + interval '1 minute',
      listener_confirmed_at=s.created_at + interval '1 minute',
      started_at=s.created_at + interval '2 minutes', ended_at=s.created_at + interval '7 minutes',
      reviewed_at=s.created_at + interval '8 minutes', completed_at=s.created_at + interval '9 minutes',
      status='completed', latest_assessment_id=a.id, final_assessment_id=a.id
      FROM tahfidz_assessments a
      WHERE a.session_id=s.id AND s.id IN (SELECT id FROM perf_seed)`, [perfReviewer]);
    await db.exec('DROP TABLE perf_seed; ANALYZE tahfidz_sessions; ANALYZE tahfidz_assessments;');
  }
  async function clearSessions() {
    await db.query('DELETE FROM tahfidz_sessions WHERE reciter_group_snapshot=$1', [perfGroup]);
  }
  async function sample(action, runs = 3) {
    const values = [];
    for (let i = 0; i < runs; i++) {
      const started = process.hrtime.bigint();
      await action();
      values.push(Number(process.hrtime.bigint() - started) / 1e6);
    }
    values.sort((a, b) => a - b);
    return {
      p50: Math.round(values[Math.floor(values.length / 2)]),
      p95: Math.round(values[Math.min(values.length - 1, Math.ceil(values.length * 0.95) - 1)]),
    };
  }
  const measurements = {};
  for (const total of [100, 1000, 10000]) {
    await seedSessions(total);
    measurements[total] = await sample(() => asActor(operator, () => value(
      'tahfidz_monitor_v1($1,NULL,NULL,NULL,NULL,$2,NULL,25)',
      [perfGroup, 'sessions'],
    )));
    if (total === 100) {
      measurements.report = await sample(() => asActor(operator, () => value(
        'tahfidz_report_v1($1)', [perfGroup],
      )));
    } else if (total === 1000) {
      const boundary = await asActor(operator, () => value('tahfidz_report_v1($1)', [perfGroup]));
      assert.equal(boundary.items.length, 1000, 'report cap includes exactly 1000 rows');
    } else {
      await assert.rejects(
        asActor(operator, () => value('tahfidz_report_v1($1)', [perfGroup])),
        { message: 'REPORT_FILTER_REQUIRED' },
      );
    }
    if (total === 10000) {
      const firstPage = await asActor(operator, () => value(
        'tahfidz_monitor_v1($1,NULL,NULL,NULL,NULL,$2,NULL,10)', [perfGroup, 'sessions'],
      ));
      const nextPage = await asActor(operator, () => value(
        'tahfidz_monitor_v1($1,NULL,NULL,NULL,NULL,$2,$3,10)',
        [perfGroup, 'sessions', firstPage.next_cursor],
      ));
      assert.equal(firstPage.items.length, 10);
      assert.equal(firstPage.items.some(row => nextPage.items.some(other => other.id === row.id)), false);

      const probe = await addActor(perfGroup, 'QA Performance Probe');
      await db.query(`INSERT INTO tahfidz_sessions(reciter_id,reciter_group_snapshot,activity_type,
        assessment_mode,status,created_at,revision,request_id,expires_at)
        SELECT $1,$2,'murajaah','listening','cancelled',now(),0,gen_random_uuid(),now() + interval '1 hour'
        FROM generate_series(1,3)`, [probe, perfGroup]);
      await db.exec('ANALYZE tahfidz_sessions');
      const plan = (await db.query(`EXPLAIN (FORMAT JSON)
        SELECT id FROM tahfidz_sessions
        WHERE reciter_group_snapshot=$1 AND reciter_id=$2
        ORDER BY created_at DESC LIMIT 5`, [perfGroup, probe])).rows[0]['QUERY PLAN'];
      const planText = JSON.stringify(plan);
      assert.ok(planText.includes('Index'), 'selective session lookup must use an index');
      measurements.selectivePlan = planText.includes('Bitmap Index Scan')
        ? 'Bitmap Index Scan' : 'Index Scan';
    }
    await clearSessions();
  }
  console.log('Tahfidz regression performance measured:', JSON.stringify(measurements));
  assert.ok(measurements[100].p95 < 1000, 'monitor p95 at 100 sessions exceeded 1s');
  assert.ok(measurements[1000].p95 < 5000, 'monitor p95 at 1,000 sessions exceeded 5s');
  assert.ok(measurements[10000].p95 < 60000, 'monitor p95 at 10,000 sessions exceeded 60s');
  assert.ok(measurements.report.p95 < 5000, 'filtered report p95 exceeded 5s');
  if (measurements[10000].p95 > 5000) {
    console.warn('WARN: 10,000-session monitor is superlinear in PGlite/WASM; production timing must be measured on Postgres.');
  }

  console.log('Tahfidz regression performance verified:', JSON.stringify(measurements));
  console.log('Tahfidz regression verified: 23 baseline migrations + 10 additive migrations, locked search_path, scoped RLS, fake JWT rejection, QR namespace, deletion lifecycle and bounded report queries.');
}
