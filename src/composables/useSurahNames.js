import { computed, onMounted } from 'vue'
import { useQuranStore } from '@/stores/quranStore'

export function useSurahNames() {
  const quranStore = useQuranStore()

  const names = computed(() => {
    const map = new Map()
    for (const surah of quranStore.daftarSurat) {
      map.set(Number(surah.nomor), surah.nama)
    }
    return map
  })

  onMounted(() => {
    quranStore.fetchDaftarSurat().catch(() => {})
  })

  function surahName(surahNo) {
    return names.value.get(Number(surahNo)) || ''
  }

  return { names, surahName }
}
