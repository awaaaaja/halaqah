const MESSAGES = {
  FEATURE_DISABLED: 'Fitur Tahfidz belum diaktifkan untuk kelompok Anda.',
  REPORT_FILTER_REQUIRED: 'Persempit filter tanggal atau kelompok untuk ekspor maksimal 1.000 sesi.',
  INVALID_CONFIG: 'Periksa kombinasi flag Tahfidz, pairing, dan ujian.',
  AUTH_REQUIRED: 'Sesi Anda berakhir. Silakan masuk kembali.',
  ACCOUNT_INACTIVE: 'Akun Anda belum aktif. Hubungi pembina kelompok.',
  FORBIDDEN: 'Anda tidak memiliki akses untuk tindakan ini.',
  INVALID_TARGET: 'Pilihan juz tidak valid. Periksa kembali.',
  TARGET_ALREADY_ACTIVE: 'Masih ada target aktif. Konfirmasi penggantian target terlebih dahulu.',
  TARGET_HAS_ACTIVE_SESSION: 'Target masih dipakai sesi yang berjalan. Selesaikan atau batalkan sesi itu.',
  INVALID_AYAH_RANGE: 'Rentang ayat tidak valid untuk target ini.',
  INVALID_SESSION_MODE: 'Jenis kegiatan dan mode tidak cocok. Ikhtibar wajib memakai mode ujian.',
  EXAM_UNAVAILABLE: 'Ujian belum tersedia untuk kelompok ini. Hubungi pembina.',
  INVALID_PRACTICE: 'Status latihan tidak valid.',
  INVALID_PROGRESS_FILTER: 'Filter progres tidak valid.',
  INVALID_HISTORY_FILTER: 'Filter riwayat tidak valid.',
  INVALID_CURSOR: 'Halaman riwayat tidak valid. Muat ulang daftar.',
  PAIRING_INVALID: 'QR atau kode tidak berlaku. Minta kode baru kepada penyetor.',
  PAIRING_RATE_LIMIT: 'Terlalu banyak percobaan kode. Tunggu satu menit lalu coba lagi.',
  PAIRING_CONFLICT: 'Sesi ini sudah dipasangkan dengan penyimak lain.',
  INVALID_STATE: 'Status sesi sudah berubah. Muat ulang untuk melihat keadaan terbaru.',
  STALE_REVISION: 'Data sesi sudah diperbarui pihak lain. Muat ulang lalu ulangi tindakan.',
  STALE_ASSESSMENT: 'Review sudah berubah. Muat ulang sebelum memberi keputusan.',
  INVALID_ASSESSMENT: 'Hasil review belum lengkap untuk semua ayat.',
  INVALID_RESOLUTION: 'Keputusan review tidak valid.',
  INVALID_REVISION: 'Revisi sesi tidak valid. Muat ulang halaman.',
  INVALID_REQUEST_ID: 'Permintaan tidak valid. Muat ulang lalu coba lagi.',
  IDEMPOTENCY_CONFLICT: 'Permintaan berbeda memakai kunci yang sama. Muat ulang lalu coba lagi.',
  TOKEN_REISSUE_REQUIRED: 'Kode sebelumnya tidak dapat ditampilkan ulang. Terbitkan kode baru.',
  EXAMINER_REQUIRED: 'Anda bukan penguji aktif untuk kelompok ini.',
  NOT_FOUND: 'Data tidak ditemukan atau bukan bagian dari akses Anda.',
  CONTRACT_UNAVAILABLE: 'Layanan Tahfidz belum tersedia di server. Coba lagi nanti.',
  OFFLINE: 'Tidak ada koneksi internet. Periksa jaringan lalu coba lagi.',
  UNKNOWN: 'Terjadi kendala saat memproses permintaan. Coba lagi.',
}

export class TahfidzError extends Error {
  constructor(code, message, cause) {
    super(message || MESSAGES[code] || MESSAGES.UNKNOWN)
    this.name = 'TahfidzError'
    this.code = MESSAGES[code] ? code : 'UNKNOWN'
    this.cause = cause
  }
}

function knownCode(raw) {
  return Object.keys(MESSAGES).find(code => raw.includes(code)) || null
}

export function toTahfidzError(error) {
  if (error instanceof TahfidzError) return error

  const message = String(error?.message || '')
  const code = knownCode(message)
  if (code) return new TahfidzError(code, null, error)

  if (error?.code === 'PGRST202' || /could not find the function|schema cache/i.test(message)) {
    return new TahfidzError('CONTRACT_UNAVAILABLE', null, error)
  }
  if (error?.code === 'PGRST301' || /jwt|token.*expired|invalid claim/i.test(message)) {
    return new TahfidzError('AUTH_REQUIRED', null, error)
  }
  if (error?.code === '42501') return new TahfidzError('FORBIDDEN', null, error)
  if (error?.code === '22023') return new TahfidzError('INVALID_STATE', null, error)
  if (error?.name === 'TypeError' || /failed to fetch|networkerror|load failed/i.test(message)) {
    return new TahfidzError('OFFLINE', null, error)
  }
  return new TahfidzError('UNKNOWN', null, error)
}

export function errorMessage(error) {
  const mapped = toTahfidzError(error)
  return mapped.message || MESSAGES.UNKNOWN
}

export function isOffline(error) {
  return toTahfidzError(error).code === 'OFFLINE'
}

export { MESSAGES as TAHFIDZ_ERROR_MESSAGES }
