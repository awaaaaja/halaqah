<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { loadQuranSurah } from '@/composables/useQuran'
import { errorMessage } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import { ordinalOf } from '@/lib/tahfidz/quranMeta'
import {
  formatDateTime, formatNumber, juzLabel, practiceLabel,
} from '@/lib/tahfidz/format'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzProgress from '@/components/tahfidz/TahfidzProgress.vue'

const route = useRoute()
const router = useRouter()
const store = useTahfidzStore()
const { online } = useOnlineStatus()
const { surahName } = useSurahNames()

const loading = ref(true)
const loadingAyahs = ref(false)
const error = ref('')
const ayahError = ref('')
const target = ref(null)
const ayahs = ref([])
const selectedMilestoneId = ref('')
const savingKey = ref('')
const reveal = ref(true)
const scrolledToPosition = ref(false)
const tickets = new Map()
const content = ref(null)
const contentState = ref('idle')
const audioError = ref(false)
const audio = ref(null)
const playing = ref(null)
const repeat = ref(false)
let contentGeneration = 0

const active = computed(() => target.value?.status === 'active')
const readerVisible = computed(() =>
  !loading.value && !error.value && store.featureEnabled && Boolean(target.value))
const milestones = computed(() => target.value?.milestones || [])
const milestone = computed(() =>
  milestones.value.find(row => row.id === selectedMilestoneId.value) || milestones.value[0] || null)
const position = computed(() => target.value?.position || null)

const stateOptions = [
  { value: 'not_started', label: 'Belum' },
  { value: 'learning', label: 'Belajar' },
  { value: 'ready', label: 'Siap' },
]

onMounted(load)
onBeforeUnmount(() => { contentGeneration += 1; stopAudio() })
watch(readerVisible, visible => { if (!visible) stopAudio() })

watch(() => milestone.value?.surahNo, number => {
  stopAudio()
  void loadContent(number)
})

const byNumber = computed(() => new Map((content.value?.ayat || []).map(row => [Number(row.nomorAyat), row])))

async function loadContent(number = milestone.value?.surahNo) {
  const generation = ++contentGeneration
  content.value = null
  if (!number) return
  contentState.value = 'loading'
  try {
    const result = await loadQuranSurah(number)
    if (generation !== contentGeneration) return
    content.value = result
    contentState.value = 'ready'
  } catch {
    if (generation === contentGeneration) contentState.value = 'failed'
  }
}

function audioSource(ayah) {
  return Object.values(byNumber.value.get(ayah)?.audio || {}).find(value => typeof value === 'string' && value.startsWith('https://'))
}

function stopAudio() {
  if (audio.value) {
    audio.value.pause()
    audio.value.removeAttribute('src')
    audio.value.load()
  }
  playing.value = null
}

async function toggleAudio(ayah) {
  const source = audioSource(ayah)
  if (!source || !audio.value) return
  if (playing.value === ayah) { stopAudio(); return }
  const player = audio.value
  audioError.value = false
  player.src = source
  playing.value = ayah
  try { await player.play() }
  catch { if (playing.value === ayah) { stopAudio(); audioError.value = true } }
}

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    target.value = await store.api.getTarget(route.params.id)
    const querySurah = Number(route.query.surah)
    const preferredSurah = querySurah || position.value?.surahNo
    const preferredAyah = Number(route.query.start) || position.value?.ayahNo
    const preferred = milestones.value.find(row => row.surahNo === preferredSurah &&
      (!preferredAyah || (row.ayahStart <= preferredAyah && row.ayahEnd >= preferredAyah)))
      || milestones.value.find(row => row.surahNo === preferredSurah)
    selectedMilestoneId.value = preferred?.id || milestones.value[0]?.id || ''
    if (selectedMilestoneId.value) await loadAyahs()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loading.value = false
  }
}

async function selectMilestone(id) {
  if (selectedMilestoneId.value === id || loadingAyahs.value) return
  selectedMilestoneId.value = id
  stopAudio()
  scrolledToPosition.value = false
  await loadAyahs()
}

async function loadAyahs() {
  const range = milestone.value
  if (!range || loadingAyahs.value) return
  loadingAyahs.value = true
  ayahError.value = ''
  const collected = []
  let cursor = ordinalOf(range.surahNo, range.ayahStart) - 1 || null
  const end = ordinalOf(range.surahNo, range.ayahEnd)
  try {
    do {
      const page = await store.api.getTargetProgress({
        targetId: route.params.id,
        surahNo: range.surahNo,
        afterOrdinal: cursor,
        limit: 100,
      })
      collected.push(...page.ayahs)
      cursor = page.nextCursor
    } while (cursor && cursor < end)
    ayahs.value = collected.filter(row =>
      row.surahNo === range.surahNo &&
      row.ayahNo >= range.ayahStart &&
      row.ayahNo <= range.ayahEnd)
    await nextTick()
    scrollToPosition()
  } catch (e) {
    ayahError.value = errorMessage(e)
  } finally {
    loadingAyahs.value = false
  }
}

function scrollToPosition() {
  if (scrolledToPosition.value || !milestone.value) return
  const pos = position.value
  if (!pos || pos.surahNo !== milestone.value.surahNo) return
  const element = document.getElementById(`ayah-${pos.surahNo}-${pos.ayahNo}`)
  if (element) {
    element.scrollIntoView({ behavior: 'smooth', block: 'center' })
    scrolledToPosition.value = true
  }
}

function ticketFor(key) {
  if (!tickets.has(key)) tickets.set(key, newRequestId())
  return tickets.get(key)
}

async function setState(row, state) {
  if (!active.value || savingKey.value) return
  const key = `${row.surahNo}:${row.ayahNo}:${state}`
  savingKey.value = key
  ayahError.value = ''
  try {
    const snapshot = await store.api.savePractice({
      targetId: route.params.id,
      surahNo: row.surahNo,
      ayahNo: row.ayahNo,
      practiceState: state,
      requestId: ticketFor(key),
      savePosition: true,
    })
    tickets.delete(key)
    target.value = snapshot
    ayahs.value = ayahs.value.map(item =>
      item.surahNo === row.surahNo && item.ayahNo === row.ayahNo
        ? { ...item, practiceState: state }
        : item)
  } catch (e) {
    ayahError.value = errorMessage(e)
  } finally {
    savingKey.value = ''
  }
}

function goSetor(start = milestone.value?.ayahStart, end = milestone.value?.ayahEnd) {
  if (!milestone.value) return
  router.push({
    path: '/tahfidz/setor',
    query: {
      surah: milestone.value.surahNo,
      start,
      end,
    },
  })
}

function readerLink() {
  return milestone.value ? `/quran/${milestone.value.surahNo}` : '/quran'
}
</script>

<template>
  <div>
    <TahfidzHeader title="Menghafal" :subtitle="target ? juzLabel(target.juz) : 'Memuat target...'"
      :back="target ? `/tahfidz/target/${route.params.id}` : '/tahfidz'" back-label="Target" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: status latihan terakhir tetap terlihat. Perubahan latihan memerlukan koneksi.
    </div>

    <div v-if="loading" class="h-40 rounded-2xl bg-white border border-gray-100 animate-pulse" />

    <TahfidzState v-else-if="error" :variant="!online ? 'offline' : 'error'"
      title="Latihan tidak dapat dibuka" :message="error" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="!store.featureEnabled" variant="disabled" title="Tahfidz belum aktif"
      message="Latihan tidak tersedia saat fitur dimatikan." />

    <template v-else-if="target">
      <section class="rounded-2xl border border-brand-100 bg-white p-5">
        <TahfidzProgress :progress="target.progress" />
        <p v-if="position" class="mt-3 text-xs text-gray-500">
          Posisi terakhir: {{ surahName(position.surahNo) || `Surah ${position.surahNo}` }} ayat {{ position.ayahNo }}
          · {{ formatDateTime(position.updatedAt) }}
        </p>
      </section>

      <section class="mt-4">
        <div class="flex gap-2 overflow-x-auto pb-2 -mx-1 px-1">
          <button v-for="row in milestones" :key="row.id" type="button"
            :disabled="loadingAyahs"
            class="shrink-0 rounded-xl border px-3 py-2 text-left transition"
            :class="row.id === selectedMilestoneId
              ? 'border-brand-600 bg-brand-50'
              : 'border-gray-200 bg-white hover:border-brand-200'"
            @click="selectMilestone(row.id)">
            <span class="block text-xs font-semibold text-gray-900">
              {{ surahName(row.surahNo) || `Surah ${row.surahNo}` }}
            </span>
            <span class="block text-[10px] text-gray-500">
              Juz {{ row.juzNo }} · {{ row.ayahStart }}-{{ row.ayahEnd }}
            </span>
          </button>
        </div>
      </section>

      <section v-if="milestone" class="mt-3 rounded-2xl border border-gray-100 bg-white p-4">
        <div class="flex flex-wrap items-start justify-between gap-2">
          <div>
            <h2 class="text-sm font-semibold text-gray-900">
              {{ surahName(milestone.surahNo) || `Surah ${milestone.surahNo}` }} : {{ milestone.ayahStart }}-{{ milestone.ayahEnd }}
            </h2>
            <p class="text-[11px] text-gray-500 mt-0.5">
              {{ formatNumber(milestone.practiceAyahs) }} terlatih · {{ formatNumber(milestone.verifiedAyahs) }} terverifikasi
            </p>
          </div>
          <div class="flex gap-2">
            <a :href="readerLink()" target="_blank" rel="noopener"
              class="px-3 py-2 rounded-lg border border-gray-200 text-xs font-semibold text-gray-700 hover:bg-gray-50">
              Buka teks
            </a>
            <button v-if="active && store.canPair" type="button" @click="goSetor()"
              class="px-3 py-2 rounded-lg bg-brand-700 text-white text-xs font-semibold">
              Siapkan setoran
            </button>
          </div>
        </div>

        <div class="mt-3 flex items-center justify-between rounded-xl bg-gray-50 px-3 py-2">
          <label class="text-xs text-gray-700"><input v-model="repeat" type="checkbox" /> Ulangi audio ayat</label>
          <button type="button" @click="reveal = !reveal"
            class="text-[11px] font-semibold text-brand-700 shrink-0 ml-3">
            {{ reveal ? 'Sembunyikan teks' : 'Tampilkan teks' }}
          </button>
        </div>
        <audio ref="audio" :loop="repeat" preload="none" @ended="stopAudio" />
        <p v-if="contentState === 'loading'" role="status" class="mt-3 text-sm">Memuat teks ayat…</p>
        <p v-if="contentState === 'failed'" class="mt-3 text-sm text-amber-800">
          Teks dan audio belum tersedia. Status latihan tetap dapat dibuka.
          <button class="underline" type="button" @click="loadContent()">Coba lagi</button>
        </p>
        <p v-if="audioError" role="status" class="mt-3 text-sm text-amber-800">Audio belum dapat diputar.</p>

        <p v-if="!active" class="mt-3 text-xs text-amber-700">
          Target sudah diarsipkan. Status latihan hanya dapat dibaca.
        </p>
        <p v-if="ayahError" class="mt-3 text-xs text-red-600">{{ ayahError }}</p>

        <div v-if="loadingAyahs" class="mt-4 space-y-2 animate-pulse">
          <div v-for="index in 5" :key="index" class="h-12 rounded-xl bg-gray-100" />
        </div>

        <ul v-else class="mt-3 divide-y divide-gray-50">
          <li v-for="row in ayahs" :id="`ayah-${row.surahNo}-${row.ayahNo}`" :key="`${row.surahNo}:${row.ayahNo}`"
            class="py-3 flex flex-col gap-2 rounded-lg px-2"
            :class="position && position.surahNo === row.surahNo && position.ayahNo === row.ayahNo
              ? 'bg-brand-50/60 ring-1 ring-brand-100'
              : ''">
            <div class="flex items-center gap-2 min-w-0 sm:w-44 shrink-0">
              <span class="w-8 h-8 rounded-full bg-gray-100 text-gray-600 text-[11px] font-bold flex items-center justify-center shrink-0">
                {{ row.ayahNo }}
              </span>
              <div class="min-w-0">
                <p class="text-xs font-medium text-gray-800">Ayat {{ row.ayahNo }}</p>
                <p class="text-[10px] text-gray-400">
                  <span v-if="row.firstVerifiedAt" class="text-emerald-700">Terverifikasi</span>
                  <span v-else>{{ practiceLabel(row.practiceState) }}</span>
                  <span v-if="row.needsRevision" class="text-amber-700"> · perlu ulang</span>
                </p>
              </div>
            </div>
            <p v-if="reveal && byNumber.get(row.ayahNo)?.teksArab" dir="rtl" lang="ar" class="text-right text-2xl leading-loose">
              {{ byNumber.get(row.ayahNo).teksArab }}
            </p>
            <div class="flex flex-wrap gap-3 text-sm text-brand-700">
              <button v-if="audioSource(row.ayahNo)" type="button" class="min-h-11" @click="toggleAudio(row.ayahNo)">
                {{ playing === row.ayahNo ? 'Hentikan audio' : 'Putar ayat' }}
              </button>
              <button v-if="active && store.canPair" type="button" class="min-h-11" @click="goSetor(row.ayahNo, row.ayahNo)">Setor ayat ini</button>
            </div>
            <div class="flex gap-1.5 flex-1">
              <button v-for="option in stateOptions" :key="option.value" type="button"
                :disabled="!active || !!savingKey"
                class="flex-1 py-1.5 rounded-lg border text-[11px] font-semibold transition disabled:opacity-50"
                :class="row.practiceState === option.value
                  ? 'bg-brand-700 text-white border-brand-700'
                  : 'bg-white text-gray-500 border-gray-200 hover:border-gray-300'"
                @click="setState(row, option.value)">
                {{ savingKey === `${row.surahNo}:${row.ayahNo}:${option.value}` ? '...' : option.label }}
              </button>
            </div>
            <p v-if="row.lastTestedAt" class="text-[10px] text-gray-400 sm:w-28 shrink-0 sm:text-right">
              Diuji {{ formatDateTime(row.lastTestedAt) }}
            </p>
          </li>
        </ul>
      </section>
    </template>
  </div>
</template>
