import { toTahfidzError } from './errors'
import {
  parseCapabilities, parseClaimResult, parseDashboard, parseHistoryPage,
  parseIssuedPairing, parseProgressPage, parseSession, parseTarget,
} from './dto'
import { supabase } from '@/lib/supabase'

function unwrap(result) {
  if (result?.error) throw toTahfidzError(result.error)
  return result?.data
}

export function createTahfidzApi(client) {
  async function rpc(name, args) {
    try {
      return unwrap(await client.rpc(name, args))
    } catch (error) {
      throw toTahfidzError(error)
    }
  }

  return {
    monitor({ group = null, subject = null, session = null, from = null, until = null,
      view = 'members', after = null, limit = 25, mode = null, activity = null } = {}) {
      return rpc('tahfidz_monitor_v1', { p_group_id: group, p_subject_id: subject, p_session_id: session,
        p_from: from, p_until: until, p_view: view, p_after: after, p_limit: limit, p_mode: mode, p_activity: activity })
    },
    saveMentorNote(subject, body, visible, requestId) {
      return rpc('tahfidz_save_mentor_note_v1', { p_subject_id: subject, p_body: body,
        p_visible_to_member: visible, p_request_id: requestId })
    },
    getMemberNotes() { return rpc('tahfidz_get_member_notes_v1') },
    getAdminSettings(after = null) { return rpc('tahfidz_get_admin_settings_v1', { p_after: after }) },
    setConfig(config, requestId) {
      return rpc('tahfidz_set_config_v1', { p_enabled: config.enabled, p_pairing_enabled: config.pairing_enabled,
        p_exam_enabled: config.exam_enabled, p_pilot_only: config.pilot_only,
        p_allow_mentor_assignments: config.mentor_exam_assignment_enabled, p_pilot_ids: config.pilot_ids,
        p_expected_updated_at: config.updated_at, p_request_id: requestId })
    },
    createRubric({ tajwid, fluency, mad, passing, coverage }, requestId) {
      return rpc('tahfidz_create_rubric_v1', { p_tajwid_weight: tajwid, p_fluency_weight: fluency,
        p_mad_weight: mad, p_passing_score: passing, p_min_coverage_pct: coverage, p_request_id: requestId })
    },
    voidEvidence(row, reason, requestId) {
      return rpc('tahfidz_void_session_v1', { p_session_id: row.id, p_expected_revision: row.revision,
        p_reason: reason, p_request_id: requestId })
    },
    report({ group, from, until, mode, activity }) {
      return rpc('tahfidz_report_v1', { p_group_id: group, p_from: from, p_until: until,
        p_mode: mode, p_activity: activity })
    },
    analytics() { return rpc('tahfidz_analytics_v1') },
    setExaminer(id, group, enabled, requestId) {
      return rpc('tahfidz_set_examiner_v1', { p_examiner_id: id, p_group_id: group, p_enabled: enabled, p_request_id: requestId })
    },
    async getCapabilities() {
      return parseCapabilities(await rpc('tahfidz_get_capabilities_v1'))
    },
    async getDashboard() {
      return parseDashboard(await rpc('tahfidz_get_dashboard_v1'))
    },
    async getTarget(targetId = null) {
      return parseTarget(await rpc('tahfidz_get_target_v1', { p_target_id: targetId }))
    },
    async createTarget({ juz, requestId, targetDate = null, replace = false }) {
      return parseTarget(await rpc('tahfidz_create_target_v1', {
        p_juz: juz, p_request_id: requestId, p_target_date: targetDate, p_replace: replace,
      }))
    },
    async archiveTarget({ targetId, requestId }) {
      return parseTarget(await rpc('tahfidz_archive_target_v1', {
        p_target_id: targetId, p_request_id: requestId,
      }))
    },
    async savePractice({ targetId, surahNo, ayahNo, practiceState, requestId, savePosition = true }) {
      return parseTarget(await rpc('tahfidz_save_practice_v1', {
        p_target_id: targetId,
        p_surah: surahNo,
        p_ayah: ayahNo,
        p_practice_state: practiceState,
        p_request_id: requestId,
        p_save_position: savePosition,
      }))
    },
    async getTargetProgress({ targetId = null, surahNo = null, afterOrdinal = null, limit = 100 }) {
      return parseProgressPage(await rpc('tahfidz_get_target_progress_v1', {
        p_target_id: targetId,
        p_surah_no: surahNo,
        p_after_ordinal: afterOrdinal,
        p_limit: limit,
      }))
    },
    async createSession({ targetId, surahNo, ayahStart, ayahEnd, activityType, assessmentMode, requestId }) {
      return parseSession(await rpc('tahfidz_create_session_v1', {
        p_target_id: targetId,
        p_surah: surahNo,
        p_ayah_start: ayahStart,
        p_ayah_end: ayahEnd,
        p_activity_type: activityType,
        p_assessment_mode: assessmentMode,
        p_request_id: requestId,
      }))
    },
    async issuePairing({ sessionId, revision, requestId }) {
      return parseIssuedPairing(await rpc('tahfidz_issue_pairing_v1', {
        p_session_id: sessionId, p_expected_revision: revision, p_request_id: requestId,
      }))
    },
    async claimPairing({ requestId, qrToken = null, manualCode = null }) {
      return parseClaimResult(await rpc('tahfidz_claim_pairing_v1', {
        p_request_id: requestId, p_qr_token: qrToken, p_manual_code: manualCode,
      }))
    },
    async confirmPairing({ sessionId, revision, requestId }) {
      return parseSession(await rpc('tahfidz_confirm_pairing_v1', {
        p_session_id: sessionId, p_expected_revision: revision, p_request_id: requestId,
      }))
    },
    async startSession({ sessionId, revision, requestId }) {
      return parseSession(await rpc('tahfidz_start_session_v1', {
        p_session_id: sessionId, p_expected_revision: revision, p_request_id: requestId,
      }))
    },
    async cancelSession({ sessionId, revision, requestId }) {
      return parseSession(await rpc('tahfidz_cancel_session_v1', {
        p_session_id: sessionId, p_expected_revision: revision, p_request_id: requestId,
      }))
    },
    async getSession(sessionId) {
      return parseSession(await rpc('tahfidz_get_session_v1', { p_session_id: sessionId }))
    },
    async submitReview({ sessionId, revision, outcomes, comment = null, scores = null, requestId }) {
      return parseSession(await rpc('tahfidz_submit_review_v1', {
        p_session_id: sessionId,
        p_expected_revision: revision,
        p_outcomes: outcomes,
        p_comment: comment,
        p_scores: scores,
        p_request_id: requestId,
      }))
    },
    async resolveReview({ sessionId, revision, assessmentId, decision, reason = null, requestId }) {
      return parseSession(await rpc('tahfidz_resolve_review_v1', {
        p_session_id: sessionId,
        p_expected_revision: revision,
        p_assessment_id: assessmentId,
        p_decision: decision,
        p_reason: reason,
        p_request_id: requestId,
      }))
    },
    async listHistory({
      perspective, cursor = null, limit = 20, dateFrom = null,
      dateTo = null, juz = null, mode = null, activity = null,
    }) {
      return parseHistoryPage(await rpc('tahfidz_list_history_v1', {
        p_perspective: perspective,
        p_cursor: cursor ? { created_at: cursor.createdAt, session_id: cursor.sessionId } : null,
        p_limit: limit,
        p_date_from: dateFrom,
        p_date_to: dateTo,
        p_juz: juz,
        p_mode: mode,
        p_activity: activity,
      }))
    },
  }
}

export const tahfidzApi = createTahfidzApi(supabase)
