import { TahfidzError } from './errors'
import { parseTahfidzCapabilities } from './capabilities'

const UUID = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i
const TIMESTAMP = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$/
const SESSION_STATUSES = new Set([
  'draft', 'waiting_peer', 'paired', 'in_progress', 'reviewed',
  'disputed', 'completed', 'voided', 'cancelled', 'expired',
])
const PRACTICE_STATES = new Set(['not_started', 'learning', 'ready'])
const OUTCOMES = new Set(['passed', 'retry', 'not_tested'])

export class TahfidzContractError extends TahfidzError {
  constructor(cause) {
    super('CONTRACT_UNAVAILABLE', 'Respons Tahfidz tidak dikenali. Muat ulang halaman.', cause)
    this.name = 'TahfidzContractError'
  }
}

function fail() {
  throw new TahfidzContractError()
}

function object(value) {
  if (!value || typeof value !== 'object' || Array.isArray(value)) fail()
  return value
}

function list(value) {
  if (!Array.isArray(value)) fail()
  return value
}

function text(value, { nullable = false } = {}) {
  if (value == null && nullable) return null
  if (typeof value !== 'string') fail()
  return value
}

function uuid(value, { nullable = false } = {}) {
  const parsed = text(value, { nullable })
  if (parsed === null) return null
  if (!UUID.test(parsed)) fail()
  return parsed
}

function timestamp(value, { nullable = false } = {}) {
  const parsed = text(value, { nullable })
  if (parsed === null) return null
  if (!TIMESTAMP.test(parsed) || Number.isNaN(Date.parse(parsed))) fail()
  return parsed
}

function integer(value, { nullable = false, min = -Infinity, max = Infinity } = {}) {
  if (value == null && nullable) return null
  if (!Number.isSafeInteger(value) || value < min || value > max) fail()
  return value
}

function numeric(value, { nullable = false } = {}) {
  if (value == null && nullable) return null
  if (typeof value !== 'number' || !Number.isFinite(value)) fail()
  return value
}

function boolean(value) {
  if (typeof value !== 'boolean') fail()
  return value
}

function enumeration(value, allowed) {
  if (typeof value !== 'string' || !allowed.has(value)) fail()
  return value
}

export function parseCapabilities(value) {
  const parsed = parseTahfidzCapabilities(value)
  if (!parsed) fail()
  return parsed
}

export function parseTarget(value) {
  if (value == null) return null
  const data = object(value)
  const progress = object(data.progress)
  const milestones = list(data.milestones).map(row => {
    const item = object(row)
    return {
      id: uuid(item.id),
      juzNo: integer(item.juz_no, { min: 1, max: 30 }),
      surahNo: integer(item.surah_no, { min: 1, max: 114 }),
      ayahStart: integer(item.ayah_start, { min: 1 }),
      ayahEnd: integer(item.ayah_end, { min: 1 }),
      sequence: integer(item.sequence, { min: 1 }),
      totalAyahs: integer(item.total_ayahs, { min: 0 }),
      practiceAyahs: integer(item.practice_ayahs, { min: 0 }),
      verifiedAyahs: integer(item.verified_ayahs, { min: 0 }),
      needsRevisionAyahs: integer(item.needs_revision_ayahs, { min: 0 }),
    }
  })

  return {
    targetId: uuid(data.target_id),
    status: enumeration(data.status, new Set(['active', 'archived'])),
    startedAt: timestamp(data.started_at),
    archivedAt: timestamp(data.archived_at, { nullable: true }),
    targetDate: data.target_date == null ? null : text(data.target_date),
    juz: list(data.juz).map(item => integer(item, { min: 1, max: 30 })),
    milestones,
    progress: {
      totalAyahs: integer(progress.total_ayahs, { min: 0 }),
      practiceAyahs: integer(progress.practice_ayahs, { min: 0 }),
      verifiedAyahs: integer(progress.verified_ayahs, { min: 0 }),
      needsRevisionAyahs: integer(progress.needs_revision_ayahs, { min: 0 }),
      verifiedPct: numeric(progress.verified_pct, { nullable: true }),
    },
    position: data.position == null ? null : (() => {
      const position = object(data.position)
      return {
        surahNo: integer(position.surah_no, { min: 1, max: 114 }),
        ayahNo: integer(position.ayah_no, { min: 1 }),
        updatedAt: timestamp(position.updated_at),
      }
    })(),
  }
}

export function parseRubric(value) {
  if (value == null) return null
  const data = object(value)
  return {
    rubricId: uuid(data.rubric_id),
    version: integer(data.version, { min: 1 }),
    tajwidWeight: numeric(data.tajwid_weight),
    fluencyWeight: numeric(data.fluency_weight),
    madWeight: numeric(data.mad_weight),
    passingScore: numeric(data.passing_score),
    minCoveragePct: numeric(data.min_coverage_pct),
  }
}

function parseOutcome(item) {
  const row = object(item)
  return {
    surahNo: integer(row.surah_no, { min: 1, max: 114 }),
    ayahNo: integer(row.ayah_no, { min: 1 }),
    result: enumeration(row.result, OUTCOMES),
  }
}

function parseReview(value) {
  if (value == null) return null
  const data = object(value)
  const scores = data.scores == null ? null : (() => {
    const row = object(data.scores)
    return {
      tajwid: integer(row.tajwid, { min: 0, max: 100 }),
      fluency: integer(row.fluency, { min: 0, max: 100 }),
      mad: integer(row.mad, { min: 0, max: 100 }),
    }
  })()
  return {
    assessmentId: uuid(data.assessment_id),
    version: integer(data.version, { min: 1 }),
    submittedAt: timestamp(data.submitted_at),
    comment: text(data.comment, { nullable: true }),
    scores,
    finalScore: numeric(data.final_score, { nullable: true }),
    coveragePct: numeric(data.coverage_pct, { nullable: true }),
    examPassed: data.exam_passed == null ? null : boolean(data.exam_passed),
    passedCount: integer(data.passed_count, { min: 0 }),
    retryCount: integer(data.retry_count, { min: 0 }),
    notTestedCount: integer(data.not_tested_count, { min: 0 }),
    testedCount: integer(data.tested_count, { min: 0 }),
    outcomes: list(data.outcomes).map(parseOutcome),
    resolution: data.resolution == null ? null : (() => {
      const row = object(data.resolution)
      return {
        decision: enumeration(row.decision, new Set(['accept', 'dispute'])),
        reason: text(row.reason, { nullable: true }),
        resolvedAt: timestamp(row.resolved_at),
      }
    })(),
  }
}

export function parseSession(value) {
  const data = object(value)
  return {
    sessionId: uuid(data.session_id),
    targetId: uuid(data.target_id, { nullable: true }),
    status: enumeration(data.status, SESSION_STATUSES),
    activityType: enumeration(data.activity_type, new Set(['ziyadah', 'murajaah', 'ikhtibar'])),
    assessmentMode: enumeration(data.assessment_mode, new Set(['listening', 'exam'])),
    rubric: parseRubric(data.rubric),
    revision: integer(data.revision, { min: 0 }),
    perspective: enumeration(data.perspective, new Set(['reciter', 'listener'])),
    createdAt: timestamp(data.created_at),
    expiresAt: timestamp(data.expires_at, { nullable: true }),
    pairedAt: timestamp(data.paired_at, { nullable: true }),
    startedAt: timestamp(data.started_at, { nullable: true }),
    cancelledAt: timestamp(data.cancelled_at, { nullable: true }),
    reciterConfirmedAt: timestamp(data.reciter_confirmed_at, { nullable: true }),
    listenerConfirmedAt: timestamp(data.listener_confirmed_at, { nullable: true }),
    reciterName: text(data.reciter_name, { nullable: true }),
    listenerName: text(data.listener_name, { nullable: true }),
    ayahs: list(data.ayahs || []).map(row => {
      const ayah = object(row)
      return {
        surahNo: integer(ayah.surah_no, { min: 1, max: 114 }),
        ayahNo: integer(ayah.ayah_no, { min: 1 }),
      }
    }),
    endedAt: timestamp(data.ended_at, { nullable: true }),
    reviewedAt: timestamp(data.reviewed_at, { nullable: true }),
    completedAt: timestamp(data.completed_at, { nullable: true }),
    durationSeconds: integer(data.duration_seconds, { nullable: true, min: 0 }),
    finalAssessmentId: uuid(data.final_assessment_id, { nullable: true }),
    voidedAt: timestamp(data.voided_at, { nullable: true }),
    replacesSessionId: uuid(data.replaces_session_id, { nullable: true }),
    isValidEvidence: data.is_valid_evidence === true,
    review: parseReview(data.review),
  }
}

export function parseDashboard(value) {
  const data = object(value)
  const activity = object(data.activity)
  const perspective = key => {
    const row = object(activity[key])
    return {
      completedSessions: integer(row.completed_sessions, { min: 0 }),
      distinctPeers: integer(row.distinct_peers, { min: 0 }),
      testedAyahs: integer(row.tested_ayahs, { min: 0 }),
      examSessions: integer(row.exam_sessions, { min: 0 }),
      passedExams: integer(row.passed_exams, { min: 0 }),
      averageExamScore: numeric(row.average_exam_score, { nullable: true }),
    }
  }
  return {
    activeTarget: parseTarget(data.active_target),
    verifiedAyahs: integer(data.verified_ayahs, { min: 0 }),
    activity: { reciter: perspective('reciter'), listener: perspective('listener') },
  }
}

export function parseProgressPage(value) {
  const data = object(value)
  return {
    target: parseTarget(data.target),
    ayahs: list(data.ayahs).map(row => {
      const item = object(row)
      return {
        ordinal: integer(item.ordinal, { min: 1, max: 6236 }),
        surahNo: integer(item.surah_no, { min: 1, max: 114 }),
        ayahNo: integer(item.ayah_no, { min: 1 }),
        juzNo: integer(item.juz_no, { min: 1, max: 30 }),
        practiceState: enumeration(item.practice_state, PRACTICE_STATES),
        firstVerifiedAt: timestamp(item.first_verified_at, { nullable: true }),
        lastVerifiedAt: timestamp(item.last_verified_at, { nullable: true }),
        lastTestedAt: timestamp(item.last_tested_at, { nullable: true }),
        needsRevision: boolean(item.needs_revision),
      }
    }),
    nextCursor: integer(data.next_cursor, { nullable: true, min: 1, max: 6236 }),
  }
}

export function parseHistoryPage(value) {
  const data = object(value)
  const items = list(data.items).map(row => {
    const item = object(row)
    const status = enumeration(item.status, SESSION_STATUSES)
    const valid = boolean(item.is_valid_evidence)
    return {
      sessionId: uuid(item.session_id),
      createdAt: timestamp(item.created_at),
      status,
      activityType: enumeration(item.activity_type, new Set(['ziyadah', 'murajaah', 'ikhtibar'])),
      assessmentMode: enumeration(item.assessment_mode, new Set(['listening', 'exam'])),
      juz: integer(item.juz, { nullable: true, min: 1, max: 30 }),
      surahNo: integer(item.surah_no, { nullable: true, min: 1, max: 114 }),
      ayahStart: integer(item.ayah_start, { nullable: true, min: 1 }),
      ayahEnd: integer(item.ayah_end, { nullable: true, min: 1 }),
      isValidEvidence: valid,
      testedAyahs: integer(item.tested_ayahs, { nullable: true, min: 0 }),
      examPassed: item.exam_passed == null ? null : boolean(item.exam_passed),
      durationSeconds: integer(item.duration_seconds, { nullable: true, min: 0 }),
      voidedAt: timestamp(item.voided_at, { nullable: true }),
      replacesSessionId: uuid(item.replaces_session_id, { nullable: true }),
      peerName: text(item.peer_name, { nullable: true }),
    }
  })
  const nextCursor = data.next_cursor == null ? null : (() => {
    const cursor = object(data.next_cursor)
    return {
      createdAt: timestamp(cursor.created_at),
      sessionId: uuid(cursor.session_id),
    }
  })()
  return {
    perspective: enumeration(data.perspective, new Set(['reciter', 'listener'])),
    items,
    nextCursor,
  }
}

export function parseClaimResult(value) {
  const data = object(value)
  if (data.ok === false) {
    if (typeof data.error !== 'string') fail()
    return { ok: false, error: data.error, session: null }
  }
  if (data.ok !== true) fail()
  return { ok: true, error: null, session: parseSession(data.session) }
}

export function parseIssuedPairing(value) {
  const data = object(value)
  if (data.ok === false) {
    if (data.error !== 'TOKEN_REISSUE_REQUIRED') fail()
    return {
      ok: false,
      error: 'TOKEN_REISSUE_REQUIRED',
      qrPayload: null,
      manualCode: null,
      tokenExpiresAt: null,
      session: parseSession(data.session),
    }
  }
  if (data.ok !== true) fail()
  const payload = text(data.qr_payload)
  if (!payload.startsWith('halaqah:tahfidz:v1:')) fail()
  return {
    ok: true,
    error: null,
    qrPayload: payload,
    manualCode: text(data.manual_code),
    tokenExpiresAt: timestamp(data.token_expires_at),
    session: parseSession(data.session),
  }
}
