const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i
const timestamp = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$/
const statuses = new Set([
  'draft', 'waiting_peer', 'paired', 'in_progress', 'reviewed',
  'disputed', 'completed', 'voided', 'cancelled', 'expired',
])

function parseHistoryKey(value) {
  if (typeof value?.session_id !== 'string' || !uuid.test(value.session_id) ||
    typeof value.created_at !== 'string' || !timestamp.test(value.created_at) ||
    !Number.isFinite(Date.parse(value.created_at))) return null
  return { sessionId: value.session_id, createdAt: value.created_at }
}

export function parseTahfidzHistoryPage(value) {
  if (!['reciter', 'listener'].includes(value?.perspective) ||
    !Array.isArray(value.items) || value.items.length > 100) return null
  const items = []
  for (const row of value.items) {
    const key = parseHistoryKey(row)
    if (!key || !statuses.has(row.status) || row.is_valid_evidence !== (row.status === 'completed') ||
      (row.is_valid_evidence ? !Number.isSafeInteger(row.tested_ayahs) || row.tested_ayahs < 0 : row.tested_ayahs !== null)) return null
    items.push({ ...key, status: row.status, isValidEvidence: row.is_valid_evidence, testedAyahs: row.tested_ayahs })
  }
  const nextCursor = value.next_cursor === null ? null : parseHistoryKey(value.next_cursor)
  const last = items.at(-1)
  if (value.next_cursor !== null &&
    (!nextCursor || nextCursor.sessionId !== last?.sessionId || nextCursor.createdAt !== last?.createdAt)) return null
  return { perspective: value.perspective, items, nextCursor }
}
