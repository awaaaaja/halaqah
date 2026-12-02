const tahfidzQr = /^halaqah:tahfidz:v1:[0-9a-f]{64}$/
const manualCode = /^[A-HJ-NP-Za-hj-np-z2-9]{8}$/

export function parseTahfidzPairingQr(value) {
  return typeof value === 'string' && value.length === 83 && tahfidzQr.test(value) ? value : null
}

export function normalizeTahfidzManualCode(value) {
  if (typeof value !== 'string') return null
  const code = value.trim()
  return code.length === 8 && manualCode.test(code) ? code.toUpperCase() : null
}
