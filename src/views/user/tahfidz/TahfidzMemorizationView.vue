<script setup>
import { computed, nextTick, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { errorMessage } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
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

const active = computed(() => target.value?.status === 'active')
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

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    target.value = await store.api.getTarget(route.params.id)
    const querySurah = Number(route.query.surah)
    const preferred = Number.isFinite(querySurah) && querySurah > 0
      ? milestones.value.find(row => row.surahNo === querySurah)
      : milestones.value.find(row => row.surahNo === position.value?.surahNo)
    selectedMilestoneId.value = preferred?.id || milestones.value[0]?.id || ''
    if (selectedMilestoneId.value) await loadAyahs()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loading.value = false
  }
}

async function selectMilestone(id) {
  if (selectedMilestoneId.value === id) return
  selectedMilestoneId.value = id
  scrolledToPosition.value = false
  await loadAyahs()
}

async function loadAyahs() {
  if (!milestone.value || loadingAyahs.value) return
  loadingAyahs.value = true
  ayahError.value = ''
  const collected = []
  let cursor = null
  try {
    do {
      const page = await store.api.getTargetProgress({
        targetId: route.params.id,
        surahNo: milestone.value.surahNo,
        afterOrdinal: cursor,
        limit: 100,
      })
      collected.push(...page.ayahs)
      cursor = page.nextCursor
    } while (cursor)
    ayahs.value = collected.filter(row =>
      row.surahNo === milestone.value.surahNo &&
      row.ayahNo >= milestone.value.ayahStart &&
      row.ayahNo <= milestone.value.ayahEnd)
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

function goSetor() {
  if (!milestone.value) return
  router.push({
    path: '/tahfidz/setor',
    query: {
      surah: milestone.value.surahNo,
      start: milestone.value.ayahStart,
      end: milestone.value.ayahEnd,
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
            <button v-if="active" type="button" @click="goSetor"
              class="px-3 py-2 rounded-lg bg-brand-700 text-white text-xs font-semibold">
              Siapkan setoran
            </button>
          </div>
        </div>

        <div class="mt-3 flex items-center justify-between rounded-xl bg-gray-50 px-3 py-2">
          <p class="text-[11px] text-gray-500">
            Teks lengkap dibuka di Reader. Integrasi latihan penuh menyusul.
          </p>
          <button type="button" @click="reveal = !reveal"
            class="text-[11px] font-semibold text-brand-700 shrink-0 ml-3">
            {{ reveal ? 'Sembunyikan status' : 'Tampilkan status' }}
          </button>
        </div>

        <p v-if="!active" class="mt-3 text-xs text-amber-700">
          Target sudah diarsipkan. Status latihan hanya dapat dibaca.
        </p>
        <p v-if="ayahError" class="mt-3 text-xs text-red-600">{{ ayahError }}</p>

        <div v-if="loadingAyahs" class="mt-4 space-y-2 animate-pulse">
          <div v-for="index in 5" :key="index" class="h-12 rounded-xl bg-gray-100" />
        </div>

        <ul v-else class="mt-3 divide-y divide-gray-50">
          <li v-for="row in ayahs" :id="`ayah-${row.surahNo}-${row.ayahNo}`" :key="`${row.surahNo}:${row.ayahNo}`"
            class="py-2.5 flex flex-col sm:flex-row sm:items-center gap-2 rounded-lg px-1"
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
                  <span v-else-if="reveal">{{ practiceLabel(row.practiceState) }}</span>
                  <span v-if="row.needsRevision" class="text-amber-700"> · perlu ulang</span>
                </p>
              </div>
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
            <p v-if="reveal && row.lastTestedAt" class="text-[10px] text-gray-400 sm:w-28 shrink-0 sm:text-right">
              Diuji {{ formatDateTime(row.lastTestedAt) }}
            </p>
          </li>
        </ul>
      </section>
    </template>
  </div>
</template>
