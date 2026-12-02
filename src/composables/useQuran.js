import { ref } from 'vue'
import { supabase } from '@/lib/supabase'

const API_BASE = 'https://equran.id/api/v2'
const detailCache = new Map()
const detailRequests = new Map()
const detailFreshness = 24 * 60 * 60 * 1000

export async function loadQuranSurah(number) {
  if (!Number.isInteger(number) || number < 1 || number > 114) throw new RangeError('Nomor surat tidak valid.')
  const cached = detailCache.get(number)
  if (cached && Date.now() - cached.at < detailFreshness) return cached.data
  if (!detailRequests.has(number)) {
    const request = (async () => {
      try {
        const response = await fetch(`${API_BASE}/surat/${number}`, { signal: AbortSignal.timeout(7000) })
        if (!response.ok) throw new Error('Konten surat tidak tersedia.')
        const { data } = await response.json()
        if (Number(data?.nomor) !== number || !Array.isArray(data?.ayat) || !data.ayat.length) {
          throw new Error('Konten surat tidak tersedia.')
        }
        if (detailCache.size >= 8) detailCache.delete(detailCache.keys().next().value)
        detailCache.set(number, { data, at: Date.now() })
        return data
      } catch (error) {
        if (cached) return cached.data
        throw error
      } finally {
        detailRequests.delete(number)
      }
    })()
    detailRequests.set(number, request)
  }
  return detailRequests.get(number)
}

export function useQuran() {
  const daftarSurat = ref([])
  const detailSurat = ref(null)
  const tafsirSurat = ref(null)
  const loading = ref(false)
  const error = ref(null)

  async function fetchDaftarSurat() {
    loading.value = true
    error.value = null
    try {
      const res = await fetch(`${API_BASE}/surat`)
      const json = await res.json()
      daftarSurat.value = json.data || []
    } catch (e) {
      error.value = e.message
    } finally {
      loading.value = false
    }
  }

  async function fetchDetailSurat(nomor) {
    loading.value = true
    error.value = null
    detailSurat.value = null
    try {
      detailSurat.value = await loadQuranSurah(Number(nomor))
    } catch (e) {
      error.value = e.message
    } finally {
      loading.value = false
    }
  }

  async function fetchTafsirSurat(nomor) {
    loading.value = true
    error.value = null
    tafsirSurat.value = null
    try {
      const res = await fetch(`${API_BASE}/tafsir/${nomor}`)
      const json = await res.json()
      tafsirSurat.value = json.data || null
    } catch (e) {
      error.value = e.message
    } finally {
      loading.value = false
    }
  }

  async function getBookmark(userId, suratNomor) {
    const { data } = await supabase
      .from('quran_bookmarks')
      .select('*')
      .eq('user_id', userId)
      .eq('surat_nomor', suratNomor)
      .maybeSingle()
    return data
  }

  async function getAllBookmarks(userId) {
    const { data } = await supabase
      .from('quran_bookmarks')
      .select('*')
      .eq('user_id', userId)
      .order('updated_at', { ascending: false })
    return data || []
  }

  async function saveBookmark(userId, suratNomor, ayatNomor = 1) {
    const { data, error: err } = await supabase
      .from('quran_bookmarks')
      .upsert(
        { user_id: userId, surat_nomor: suratNomor, ayat_nomor: ayatNomor },
        { onConflict: 'user_id, surat_nomor' }
      )
      .select()
      .single()
    if (err) throw err
    return data
  }

  return {
    daftarSurat, detailSurat, tafsirSurat, loading, error,
    fetchDaftarSurat, fetchDetailSurat, fetchTafsirSurat,
    getBookmark, getAllBookmarks, saveBookmark
  }
}
