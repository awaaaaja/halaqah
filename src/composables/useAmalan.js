import { ref } from 'vue'
import { supabase } from '@/lib/supabase'
import { hitungSkorHarian as hitungSkor, skorHarianPct, AMALAN_SKOR_MAX } from '@/lib/amalanScore'

export function useAmalan() {
  const logHarian = ref(null)
  const riwayatBulan = ref([])
  const loading = ref(false)

  async function getLog(userId, tanggal) {
    loading.value = true
    try {
      const { data, error } = await supabase
        .from('daily_worship_logs')
        .select('*')
        .eq('user_id', userId)
        .eq('tanggal', tanggal)
        .maybeSingle()
      if (error) throw error
      logHarian.value = data || null
      return data
    } finally {
      loading.value = false
    }
  }

  async function upsertLog(userId, tanggal, payload, previous) {
    const record = {
      user_id: userId,
      tanggal,
      shalat_subuh: payload.shalat_subuh || 'belum',
      shalat_dzuhur: payload.shalat_dzuhur || 'belum',
      shalat_ashar: payload.shalat_ashar || 'belum',
      shalat_maghrib: payload.shalat_maghrib || 'belum',
      shalat_isya: payload.shalat_isya || 'belum',
      shalat_dhuha: payload.shalat_dhuha || false,
      jumlah_rakaat: payload.jumlah_rakaat || null,
      rawatib_qobliyah: payload.rawatib_qobliyah || {},
      rawatib_badiyah: payload.rawatib_badiyah || {},
      catatan_harian: payload.catatan_harian || '',
      tahajjud: payload.tahajjud || 'belum',
      bacaan_quran: payload.bacaan_quran || {},
      berhalangan: payload.berhalangan || false,
      alasan_berhalangan: payload.alasan_berhalangan || ''
    }
    const table = supabase.from('daily_worship_logs')
    const query = previous
      ? table.update(record).eq('id', previous.id).eq('user_id', userId).eq('tanggal', tanggal)
      : table.insert(record)
    const guarded = previous
      ? (previous.updated_at === null ? query.is('updated_at', null) : query.eq('updated_at', previous.updated_at))
      : query
    const { data, error } = await guarded.select().maybeSingle()
    if (error && error.code !== '23505') throw error
    if (!data) throw new Error('Amalan tanggal ini berubah. Muat data terbaru sebelum mengubahnya lagi.')
    logHarian.value = data
    return data
  }

  async function getBulanan(userId, tahun, bulan) {
    const start = `${tahun}-${String(bulan).padStart(2, '0')}-01`
    const nextYear = bulan === 12 ? tahun + 1 : tahun
    const nextMonth = bulan === 12 ? 1 : bulan + 1
    const upper = `${nextYear}-${String(nextMonth).padStart(2, '0')}-01`
    loading.value = true
    try {
      const { data, error } = await supabase
        .from('daily_worship_logs')
        .select('*')
        .eq('user_id', userId)
        .gte('tanggal', start)
        .lt('tanggal', upper)
        .order('tanggal', { ascending: true })
      if (error) {
        console.error('[useAmalan] getBulanan:', error.message)
        riwayatBulan.value = []
        return []
      }
      riwayatBulan.value = data || []
      return data
    } finally {
      loading.value = false
    }
  }

  function hitungKonsistensi(logs, type = 'shalat_wajib') {
    const activeLogs = logs.filter(l => !l.berhalangan)
    const total = activeLogs.length
    if (total === 0) return 0
    if (type === 'shalat_wajib') {
      const wajibFields = ['shalat_subuh', 'shalat_dzuhur', 'shalat_ashar', 'shalat_maghrib', 'shalat_isya']
      let totalTepat = 0, totalAll = 0
      activeLogs.forEach(log => {
        wajibFields.forEach(f => {
          totalAll++
          if (log[f] === 'tepat_waktu') totalTepat++
        })
      })
      return totalAll > 0 ? Math.round((totalTepat / totalAll) * 100) : 0
    }
    if (type === 'dhuha') {
      const done = activeLogs.filter(l => l.shalat_dhuha).length
      return Math.round((done / total) * 100)
    }
    if (type === 'tahajjud') {
      const done = activeLogs.filter(l => l.tahajjud === 'tepat_waktu' || l.tahajjud === 'terlambat').length
      return Math.round((done / total) * 100)
    }
    if (type === 'quran') {
      const done = activeLogs.filter(l => l.bacaan_quran && Object.keys(l.bacaan_quran).length > 0).length
      return Math.round((done / total) * 100)
    }
    return 0
  }

  function hitungSkorHarian(log) {
    const score = hitungSkor(log)
    return { total: score, max: AMALAN_SKOR_MAX, score, pct: skorHarianPct(score) }
  }

  return {
    logHarian, riwayatBulan, loading,
    getLog, upsertLog, getBulanan,
    hitungKonsistensi, hitungSkorHarian
  }
}
