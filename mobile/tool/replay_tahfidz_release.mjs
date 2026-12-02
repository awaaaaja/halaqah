import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';
import { pairingFixture } from './replay_tahfidz_pairing.mjs';
import { startListeningSession, submitListeningReview, reviewFixture } from './replay_tahfidz_review.mjs';

// Release rehearsal: additive schema with flags off, kill switch during an
// in-flight session, read-only history while disabled, re-enable/resume, and
// re-applying the hardening migration as a forward-fix.
export async function replayTahfidzRelease(db, { hardeningMigration } = {}) {
  const fixture = await pairingFixture(db);
  const { reciter, first: listener, outside, operator, pilot, asActor, create, transition, get } = fixture;
  const rpc = async (call, params = []) =>
    (await db.query('select ' + call + ' as value', params)).rows[0].value;
  const config = async () => (await db.query('select * from tahfidz_config where id = 1')).rows[0];
  const capabilities = id => asActor(id, () => rpc('tahfidz_get_capabilities_v1()'));
  const history = id => asActor(id, () => rpc(
    "tahfidz_list_history_v1('reciter',NULL,20,NULL,NULL,NULL,NULL,NULL)"));
  const setConfig = async (overrides = {}, request = randomUUID()) => {
    const current = await config();
    const wanted = {
      enabled: true, pairing: true, exam: false, pilot_only: false,
      allowMentor: true, pilotIds: [], ...overrides,
    };
    return asActor(operator, () => rpc(
      'tahfidz_set_config_v1($1,$2,$3,$4,$5,$6::uuid[],$7,$8)',
      [wanted.enabled, wanted.pairing, wanted.exam, wanted.pilot_only,
        wanted.allowMentor, wanted.pilotIds, current.updated_at, request],
    ));
  };

  // Contract compatibility: capabilities keep the v1 field set that both web
  // and Flutter clients already parse; the release adds no required field.
  const base = await capabilities(reciter);
  assert.deepEqual(Object.keys(base).sort(), [
    'can_exam', 'can_monitor', 'can_pair', 'can_target', 'contract_version',
    'enabled', 'history_readable',
  ]);
  assert.equal(base.contract_version, 1);
  assert.equal(base.enabled, true);
  assert.equal(base.can_pair, true);

  // An in-flight session exists before the kill switch is flipped.
  const started = await startListeningSession(fixture);
  const sessionId = started.session_id;
  assert.equal((await asActor(reciter, () => get(sessionId))).status, 'in_progress');
  const inFlightHistory = await history(reciter);
  assert.ok(JSON.stringify(inFlightHistory).includes(sessionId));

  // Kill switch: turn the backend off while the session is in flight.
  const disabled = await setConfig({
    enabled: false, pairing: false, exam: false, pilot_only: true, pilotIds: [pilot],
  });
  assert.equal(disabled.enabled, false);
  assert.equal(disabled.pairing_enabled, false);
  const capsOff = await capabilities(reciter);
  assert.equal(capsOff.enabled, false);
  assert.equal(capsOff.can_pair, false);
  assert.equal(capsOff.can_monitor, false);
  assert.equal(capsOff.history_readable, true);
  const outsiderCapsOff = await capabilities(outside);
  assert.equal(outsiderCapsOff.enabled, false);

  // Writes fail closed, but the session row and history remain readable.
  await asActor(listener, () => assert.rejects(
    submitListeningReview(db, sessionId, started.revision, reviewFixture.initial),
    error => ['FORBIDDEN', 'PAIRING_INVALID', 'FEATURE_DISABLED'].includes(error.message),
  ));
  await asActor(reciter, () => assert.rejects(create(),
    error => ['FORBIDDEN', 'PAIRING_INVALID', 'FEATURE_DISABLED'].includes(error.message)));
  const persisted = (await db.query(
    'select status,revision,voided_at from tahfidz_sessions where id=$1', [sessionId],
  )).rows[0];
  assert.equal(persisted.status, 'in_progress');
  assert.equal(persisted.voided_at, null);
  const offHistory = await history(reciter);
  assert.ok(JSON.stringify(offHistory).includes(sessionId));
  const monitorOff = await asActor(operator, () => rpc(
    "tahfidz_monitor_v1(NULL,NULL,NULL,NULL,NULL,'members',NULL,20,NULL,NULL)"));
  assert.ok(monitorOff);

  // Re-enable and finish the same session without recreating it.
  const enabled = await setConfig({
    enabled: true, pairing: true, exam: false, pilot_only: false,
  });
  assert.equal(enabled.enabled, true);
  assert.equal((await capabilities(reciter)).can_pair, true);
  const resumed = await asActor(reciter, () => get(sessionId));
  assert.equal(resumed.status, 'in_progress');
  const reviewed = await asActor(listener, () =>
    submitListeningReview(db, sessionId, resumed.revision, reviewFixture.initial, randomUUID(), 'Sprint 13'));
  assert.equal(reviewed.status, 'reviewed');
  const completed = await asActor(reciter, () => (db.query(
    'select tahfidz_resolve_review_v1($1,$2,$3,$4,$5,$6) as value',
    [sessionId, reviewed.revision, reviewed.review.assessment_id, 'accept', randomUUID(), null],
  )).then(result => result.rows[0].value));
  assert.equal(completed.status, 'completed');

  // Completed history stays read-only readable with the feature disabled again.
  await setConfig({ enabled: false, pairing: false, exam: false, pilot_only: true, pilotIds: [pilot] });
  assert.equal((await capabilities(reciter)).history_readable, true);
  const completedHistory = await history(reciter);
  assert.ok(JSON.stringify(completedHistory).includes(sessionId));
  assert.ok(JSON.stringify(completedHistory).includes('completed'));
  const dashboard = await asActor(reciter, () => rpc('tahfidz_get_dashboard_v1()'));
  assert.ok(dashboard);

  // Pilot cohort rehearsal: only members of the approved pilot group become
  // eligible while the global switch is on; the operator keeps global access.
  await setConfig({ enabled: true, pairing: true, exam: false, pilot_only: true, pilotIds: [pilot] });
  assert.equal((await capabilities(reciter)).enabled, true);
  assert.equal((await capabilities(outside)).enabled, false);
  assert.equal((await capabilities(operator)).enabled, true);

  // Forward-fix rehearsal: re-applying the hardening migration is safe and
  // leaves every SECURITY DEFINER function with a pinned search_path.
  if (hardeningMigration) {
    await db.exec(hardeningMigration);
    const unlocked = (await db.query(`select count(*)::int as n from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
      where n.nspname='public' and p.prosecdef
        and coalesce(array_to_string(p.proconfig,','),'') not like '%search_path=%'`)).rows[0].n;
    assert.equal(unlocked, 0);
    assert.equal((await capabilities(reciter)).enabled, true);
  }

  // Restore the flag-off release baseline for any following suite.
  await setConfig({ enabled: false, pairing: false, exam: false, pilot_only: true, pilotIds: [pilot] });
}
