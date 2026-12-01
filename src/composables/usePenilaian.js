import { ref } from 'vue'
import { supabase } from '@/lib/supabase'

export function usePenilaian() {
  const loading = ref(false)
  const asaSettings = ref([])
  const penilaian = ref(null)
  const penilaianList = ref([])

  async function getAsaSettings() {
    const { data, error } = await supabase
      .from('asa_settings')
      .select('*')
      .order('tahun', { ascending: false })
    if (error) {
      console.error('[usePenilaian] getAsaSettings:', error.message)
      return []
    }
    asaSettings.value = data || []
    return data || []
  }

  async function getAsaActive() {
    const { data, error } = await supabase
      .from('asa_settings')
      .select('*')
      .eq('is_active', true)
      .maybeSingle()
    if (error) {
      console.error('[usePenilaian] getAsaActive:', error.message)
      return null
    }
    return data
  }

  async function createAsaSettings(payload) {
    const { data, error } = await supabase
      .from('asa_settings')
      .insert({ ...payload, is_active: false })
      .select()
      .single()
    if (error) throw error
    return data
  }

  async function updateAsaSettings(id, payload) {
    const { data, error } = await supabase
      .from('asa_settings')
      .update({ ...payload, updated_at: new Date().toISOString() })
      .eq('id', id)
      .select()
      .single()
    if (error) throw error
    return data
  }

  async function setActiveAsaSettings(id) {
    const { error } = await supabase.rpc('set_active_asa_period', { p_id: id })
    if (error) throw error
  }

  async function deleteAsaSettings(id) {
    const { error } = await supabase
      .from('asa_settings')
      .delete()
      .eq('id', id)
    if (error) throw error
  }

  // ponytail: user view — only safe columns (kehadiran + amalan_yaumi)
  async function getPenilaian(userId, periode) {
    const { data, error } = await supabase
      .from('penilaian_user_view')
      .select('user_id, periode, kehadiran, amalan_yaumi')
      .eq('user_id', userId)
      .eq('periode', periode)
      .maybeSingle()
    if (error) {
      console.error('[usePenilaian] getPenilaian:', error.message)
      return null
    }
    penilaian.value = data
    return data
  }

  // Admin view — all columns
  async function getPenilaianFull(userId, periode) {
    const { data, error } = await supabase
      .from('penilaian_asa')
      .select('*')
      .eq('user_id', userId)
      .eq('periode', periode)
      .maybeSingle()
    if (error) {
      console.error('[usePenilaian] getPenilaianFull:', error.message)
      return null
    }
    return data
  }

  async function getPenilaianBatch(periode, groupId) {
    loading.value = true
    try {
      const { data, error } = await supabase
        .rpc('get_penilaian_with_profile', {
          p_periode: periode,
          p_group_id: groupId || null
        })
      if (error) {
        console.error('[usePenilaian] getPenilaianBatch:', error.message)
        penilaianList.value = []
        return []
      }
      penilaianList.value = data || []
      return data || []
    } finally {
      loading.value = false
    }
  }

  async function calculateAuto(userId, periode, manualFields = {}) {
    const { error } = await supabase
      .rpc('calculate_penilaian', {
        p_user_id: userId,
        p_periode: periode,
        p_sikap_kedisiplinan: manualFields.sikap_kedisiplinan ?? null,
        p_keaktifan: manualFields.keaktifan ?? null,
        p_roadmap: manualFields.roadmap ?? null,
        p_posttest: manualFields.posttest ?? null,
        p_catatan_mentor: manualFields.catatan_mentor ?? null
      })
    if (error) throw error
    const updated = await getPenilaianFull(userId, periode)
    return updated
  }

  return {
    loading, asaSettings, penilaian, penilaianList,
    getAsaSettings, getAsaActive, createAsaSettings, updateAsaSettings,
    setActiveAsaSettings, deleteAsaSettings,
    getPenilaian, getPenilaianFull, getPenilaianBatch, calculateAuto
  }
}
