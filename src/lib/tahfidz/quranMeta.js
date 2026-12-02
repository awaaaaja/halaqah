// Metadata numerik untuk pratinjau target di UI.
// Sumber kanonis: migrasi 20261202090000_tahfidz_foundation.sql
// (Tanzil Quran Metadata v1.0, diverifikasi terhadap eQuran.id API v2).
// Server tetap otoritas: pratinjau ini hanya untuk pengalaman memilih juz.

const SURAH_AYAH_COUNTS = [
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128,
  111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73,
  54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60,
  49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52,
  44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19,
  26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3,
  6, 3, 5, 4, 5, 6,
]

const JUZ_STARTS = [
  [1, 1, 1], [2, 2, 142], [3, 2, 253], [4, 3, 93], [5, 4, 24], [6, 4, 148],
  [7, 5, 82], [8, 6, 111], [9, 7, 88], [10, 8, 41], [11, 9, 93], [12, 11, 6],
  [13, 12, 53], [14, 15, 1], [15, 17, 1], [16, 18, 75], [17, 21, 1],
  [18, 23, 1], [19, 25, 21], [20, 27, 56], [21, 29, 46], [22, 33, 31],
  [23, 36, 28], [24, 39, 32], [25, 41, 47], [26, 46, 1], [27, 51, 31],
  [28, 58, 1], [29, 67, 1], [30, 78, 1],
]

const surahStartOrdinal = []
let running = 0
for (const count of SURAH_AYAH_COUNTS) {
  surahStartOrdinal.push(running)
  running += count
}
const TOTAL_ORDINALS = running

function ordinalOf(surahNo, ayahNo) {
  return surahStartOrdinal[surahNo - 1] + ayahNo
}

function ayahAtOrdinal(ordinal) {
  for (let surahNo = 1; surahNo <= SURAH_AYAH_COUNTS.length; surahNo += 1) {
    const end = surahStartOrdinal[surahNo - 1] + SURAH_AYAH_COUNTS[surahNo - 1]
    if (ordinal <= end) return { surahNo, ayahNo: ordinal - surahStartOrdinal[surahNo - 1] }
  }
  return null
}

export function isValidJuzSelection(juz) {
  return Array.isArray(juz) && juz.length >= 1 && juz.length <= 30 &&
    juz.every(value => Number.isInteger(value) && value >= 1 && value <= 30)
}

export function planTargetMilestones(juzSelection) {
  const juz = [...new Set(juzSelection)].sort((a, b) => a - b)
  if (!isValidJuzSelection(juz)) return []

  const milestones = []
  let sequence = 0
  juz.forEach((juzNo, index) => {
    const start = JUZ_STARTS[juzNo - 1]
    const next = JUZ_STARTS[index + 1]
    const firstOrdinal = ordinalOf(start[1], start[2])
    const lastOrdinal = next ? ordinalOf(next[1], next[2]) - 1 : TOTAL_ORDINALS

    let currentSurah = null
    let ayahStart = null
    let ayahEnd = null
    for (let ordinal = firstOrdinal; ordinal <= lastOrdinal; ordinal += 1) {
      const ayah = ayahAtOrdinal(ordinal)
      if (!ayah) break
      if (ayah.surahNo !== currentSurah) {
        if (currentSurah !== null) {
          sequence += 1
          milestones.push({
            juzNo, surahNo: currentSurah, ayahStart, ayahEnd, sequence,
            totalAyahs: ayahEnd - ayahStart + 1,
          })
        }
        currentSurah = ayah.surahNo
        ayahStart = ayah.ayahNo
      }
      ayahEnd = ayah.ayahNo
    }
    if (currentSurah !== null) {
      sequence += 1
      milestones.push({
        juzNo, surahNo: currentSurah, ayahStart, ayahEnd, sequence,
        totalAyahs: ayahEnd - ayahStart + 1,
      })
    }
  })
  return milestones
}

export function summarizeJuzSelection(juzSelection) {
  const milestones = planTargetMilestones(juzSelection)
  return {
    milestones,
    totalAyahs: milestones.reduce((total, milestone) => total + milestone.totalAyahs, 0),
  }
}

export { SURAH_AYAH_COUNTS, JUZ_STARTS }
