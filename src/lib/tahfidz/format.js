const WIB = 'Asia/Jakarta'

const dateTimeFormatter = new Intl.DateTimeFormat('id-ID', {
  timeZone: WIB, dateStyle: 'medium', timeStyle: 'short',
})
const dateFormatter = new Intl.DateTimeFormat('id-ID', {
  timeZone: WIB, dateStyle: 'medium',
})

export const ACTIVITY_LABELS = {
  ziyadah: 'Ziyadah',
  murajaah: "Muraja'ah",
  ikhtibar: 'Ikhtibar',
}

export const MODE_LABELS = {
  listening: 'Penyimakan',
  exam: 'Ujian',
}

export const STATUS_LABELS = {
  draft: 'Draft',
  waiting_peer: 'Menunggu penyimak',
  paired: 'Terpasang',
  in_progress: 'Berlangsung',
  reviewed: 'Menunggu persetujuan',
  disputed: 'Perlu koreksi',
  completed: 'Selesai',
  cancelled: 'Dibatalkan',
  expired: 'Kedaluwarsa',
  voided: 'Dibatalkan petugas',
}

export const PRACTICE_LABELS = {
  not_started: 'Belum',
  learning: 'Belajar',
  ready: 'Siap setor',
}

export const OUTCOME_LABELS = {
  passed: 'Berhasil',
  retry: 'Perlu ulang',
  not_tested: 'Tidak diuji',
}

export function formatDateTime(value) {
  if (!value) return '-'
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return '-'
  return dateTimeFormatter.format(date)
}

export function formatDate(value) {
  if (!value) return '-'
  const date = new Date(`${value}T00:00:00+07:00`)
  if (Number.isNaN(date.getTime())) return '-'
  return dateFormatter.format(date)
}

export function formatDuration(seconds) {
  if (!Number.isFinite(seconds) || seconds < 0) return '-'
  const total = Math.floor(seconds)
  const hours = Math.floor(total / 3600)
  const minutes = Math.floor((total % 3600) / 60)
  const rest = total % 60
  if (hours > 0) return `${hours}j ${minutes}m`
  if (minutes > 0) return `${minutes}m ${rest}d`
  return `${rest} detik`
}

export function formatPercent(value) {
  if (!Number.isFinite(value)) return '0%'
  return `${Number.isInteger(value) ? value : value.toFixed(1)}%`
}

export function formatNumber(value) {
  if (!Number.isFinite(value)) return '0'
  return new Intl.NumberFormat('id-ID').format(value)
}

export function activityLabel(value) {
  return ACTIVITY_LABELS[value] || value || '-'
}

export function modeLabel(value) {
  return MODE_LABELS[value] || value || '-'
}

export function statusLabel(value) {
  return STATUS_LABELS[value] || value || '-'
}

export function practiceLabel(value) {
  return PRACTICE_LABELS[value] || value || '-'
}

export function outcomeLabel(value) {
  return OUTCOME_LABELS[value] || value || '-'
}

export function surahLabel(surahNo, name) {
  return name ? `Surah ${name}` : `Surah ${surahNo}`
}

export function rangeLabel(surahNo, ayahStart, ayahEnd, name) {
  return `${surahLabel(surahNo, name)}: ${ayahStart}-${ayahEnd}`
}

export function juzLabel(juz) {
  return Array.isArray(juz) && juz.length ? `Juz ${juz.join(', ')}` : 'Juz belum dipilih'
}

export function juzRangeLabel(milestones) {
  if (!Array.isArray(milestones) || !milestones.length) return '-'
  const juz = [...new Set(milestones.map(item => item.juzNo))].sort((a, b) => a - b)
  return juzLabel(juz)
}
