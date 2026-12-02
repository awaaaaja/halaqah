<script setup>
import { computed, onMounted, ref, watch } from 'vue'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { errorMessage } from '@/lib/tahfidz/errors'
import {
  activityLabel, formatDateTime, formatDuration, modeLabel, statusLabel,
} from '@/lib/tahfidz/format'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzStatus from '@/components/tahfidz/TahfidzStatus.vue'

const store = useTahfidzStore()
const { online } = useOnlineStatus()
const { surahName } = useSurahNames()

const perspective = ref('reciter')
const loading = ref(true)
const loadingMore = ref(false)
const error = ref('')
const items = ref([])
const nextCursor = ref(null)
const filters = ref({ dateFrom: '', dateTo: '', juz: '', mode: '', activity: '' })
const appliedFilters = ref({ dateFrom: '', dateTo: '', juz: '', mode: '', activity: '' })
let requestToken = 0

const canRead = computed(() => store.featureEnabled || store.historyReadable)
const emptyMessage = computed(() => perspective.value === 'reciter'
  ? 'Belum ada setoran yang tercatat. Setoran muncul setelah review diterima.'
  : 'Belum ada sesi penyimakan. Sesi muncul setelah Anda menyimak setoran anggota lain.')

onMounted(load)
watch(perspective, () => load())

async function load() {
  const token = ++requestToken
  loading.value = true
  error.value = ''
  items.value = []
  nextCursor.value = null
  try {
    await store.ensureCapabilities()
    if (!canRead.value) return
    const page = await store.api.listHistory({
      perspective: perspective.value,
      limit: 20,
      dateFrom: appliedFilters.value.dateFrom || null,
      dateTo: appliedFilters.value.dateTo || null,
      juz: appliedFilters.value.juz ? Number(appliedFilters.value.juz) : null,
      mode: appliedFilters.value.mode || null,
      activity: appliedFilters.value.activity || null,
    })
    if (token !== requestToken) return
    items.value = page.items
    nextCursor.value = page.nextCursor
  } catch (e) {
    if (token === requestToken) error.value = errorMessage(e)
  } finally {
    if (token === requestToken) loading.value = false
  }
}

async function loadMore() {
  if (!nextCursor.value || loadingMore.value) return
  loadingMore.value = true
  error.value = ''
  try {
    const page = await store.api.listHistory({
      perspective: perspective.value,
      cursor: nextCursor.value,
      limit: 20,
      dateFrom: appliedFilters.value.dateFrom || null,
      dateTo: appliedFilters.value.dateTo || null,
      juz: appliedFilters.value.juz ? Number(appliedFilters.value.juz) : null,
      mode: appliedFilters.value.mode || null,
      activity: appliedFilters.value.activity || null,
    })
    items.value = [...items.value, ...page.items]
    nextCursor.value = page.nextCursor
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loadingMore.value = false
  }
}

function applyFilters() {
  appliedFilters.value = { ...filters.value }
  load()
}

function resetFilters() {
  filters.value = { dateFrom: '', dateTo: '', juz: '', mode: '', activity: '' }
  applyFilters()
}

function rangeText(item) {
  if (!item.surahNo) return 'Rentang tidak tersedia'
  const name = surahName(item.surahNo) || `Surah ${item.surahNo}`
  return `${name} : ${item.ayahStart}-${item.ayahEnd}`
}
</script>

<template>
  <div>
    <TahfidzHeader title="Riwayat Tahfidz" subtitle="Dua perspektif: setoran yang Anda sampaikan dan yang Anda simak."
      back="/tahfidz" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: riwayat yang sudah dimuat tetap terlihat. Halaman berikutnya memerlukan koneksi.
    </div>

    <div class="flex rounded-xl bg-gray-100 p-1">
      <button type="button" class="flex-1 py-2 rounded-lg text-xs font-semibold transition"
        :class="perspective === 'reciter' ? 'bg-white text-brand-800 shadow-sm' : 'text-gray-500'"
        @click="perspective = 'reciter'">
        Setoran Saya
      </button>
      <button type="button" class="flex-1 py-2 rounded-lg text-xs font-semibold transition"
        :class="perspective === 'listener' ? 'bg-white text-brand-800 shadow-sm' : 'text-gray-500'"
        @click="perspective = 'listener'">
        Aktivitas Menyimak
      </button>
    </div>

    <section class="mt-3 rounded-2xl border border-gray-100 bg-white p-3">
      <div class="grid grid-cols-2 gap-2">
        <label class="block">
          <span class="text-[11px] font-medium text-gray-500">Dari tanggal</span>
          <input v-model="filters.dateFrom" type="date"
            class="mt-1 w-full rounded-lg border border-gray-200 px-2.5 py-2 text-xs focus:border-brand-400 outline-none" />
        </label>
        <label class="block">
          <span class="text-[11px] font-medium text-gray-500">Sampai tanggal</span>
          <input v-model="filters.dateTo" type="date"
            class="mt-1 w-full rounded-lg border border-gray-200 px-2.5 py-2 text-xs focus:border-brand-400 outline-none" />
        </label>
        <label class="block">
          <span class="text-[11px] font-medium text-gray-500">Juz</span>
          <select v-model="filters.juz"
            class="mt-1 w-full rounded-lg border border-gray-200 px-2.5 py-2 text-xs bg-white focus:border-brand-400 outline-none">
            <option value="">Semua</option>
            <option v-for="juz in 30" :key="juz" :value="juz">Juz {{ juz }}</option>
          </select>
        </label>
        <label class="block">
          <span class="text-[11px] font-medium text-gray-500">Mode</span>
          <select v-model="filters.mode"
            class="mt-1 w-full rounded-lg border border-gray-200 px-2.5 py-2 text-xs bg-white focus:border-brand-400 outline-none">
            <option value="">Semua</option>
            <option value="listening">Penyimakan</option>
            <option value="exam">Ujian</option>
          </select>
        </label>
        <label class="block col-span-2">
          <span class="text-[11px] font-medium text-gray-500">Jenis kegiatan</span>
          <select v-model="filters.activity"
            class="mt-1 w-full rounded-lg border border-gray-200 px-2.5 py-2 text-xs bg-white focus:border-brand-400 outline-none">
            <option value="">Semua</option>
            <option value="ziyadah">Ziyadah</option>
            <option value="murajaah">Muraja'ah</option>
            <option value="ikhtibar">Ikhtibar</option>
          </select>
        </label>
      </div>
      <div class="mt-2 flex gap-2">
        <button type="button" @click="applyFilters"
          class="flex-1 py-2 rounded-lg bg-brand-700 text-white text-xs font-semibold">Terapkan filter</button>
        <button type="button" @click="resetFilters"
          class="px-3 py-2 rounded-lg border border-gray-200 text-xs font-medium text-gray-600">Reset</button>
      </div>
    </section>

    <div v-if="loading" class="mt-4 space-y-2 animate-pulse">
      <div v-for="index in 4" :key="index" class="h-24 rounded-2xl bg-white border border-gray-100" />
    </div>

    <TahfidzState v-else-if="store.capabilitiesState === 'error'"
      :variant="!online ? 'offline' : 'error'" title="Riwayat tidak dapat dimuat"
      :message="store.capabilitiesError || error" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="!canRead" variant="disabled" title="Riwayat belum tersedia"
      message="Riwayat Tahfidz terbuka setelah fitur aktif atau setelah Anda memiliki sesi." />

    <TahfidzState v-else-if="error && !items.length" :variant="!online ? 'offline' : 'error'"
      title="Riwayat tidak dapat dimuat" :message="error" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="!items.length" title="Belum ada riwayat" :message="emptyMessage">
      <router-link :to="perspective === 'reciter' ? '/tahfidz/setor' : '/tahfidz/simak'"
        class="inline-flex px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold">
        {{ perspective === 'reciter' ? 'Siapkan setoran' : 'Simak setoran' }}
      </router-link>
    </TahfidzState>

    <template v-else>
      <ul class="mt-4 space-y-2">
        <li v-for="item in items" :key="item.sessionId">
          <router-link :to="`/tahfidz/sesi/${item.sessionId}`"
            class="block rounded-2xl border border-gray-100 bg-white p-4 hover:border-brand-200 transition">
            <div class="flex items-start justify-between gap-2">
              <div class="min-w-0">
                <p class="text-sm font-semibold text-gray-900 truncate">
                  {{ item.peerName || (perspective === 'reciter' ? 'Penyimak' : 'Penyetor') }}
                </p>
                <p class="text-[11px] text-gray-500 mt-0.5">
                  {{ formatDateTime(item.createdAt) }} · {{ activityLabel(item.activityType) }} · {{ modeLabel(item.assessmentMode) }}
                </p>
              </div>
              <TahfidzStatus :status="item.status" />
            </div>
            <p class="text-xs text-gray-600 mt-2">{{ rangeText(item) }}</p>
            <div class="mt-1.5 flex flex-wrap gap-x-3 gap-y-1 text-[11px] text-gray-500">
              <span v-if="item.juz">Juz {{ item.juz }}</span>
              <span v-if="item.isValidEvidence">Bukti sah · {{ item.testedAyahs }} ayat diuji</span>
              <span v-else-if="item.voidedAt" class="text-gray-400">Dibatalkan petugas</span>
              <span v-else>Belum menjadi bukti</span>
              <span v-if="item.durationSeconds !== null">{{ formatDuration(item.durationSeconds) }}</span>
              <span v-if="item.examPassed !== null"
                :class="item.examPassed ? 'text-emerald-700' : 'text-amber-700'">
                Ujian {{ item.examPassed ? 'lulus' : 'belum lulus' }}
              </span>
              <span v-if="item.replacesSessionId" class="text-indigo-600">Sesi pengganti</span>
            </div>
          </router-link>
        </li>
      </ul>

      <p v-if="error" class="mt-3 text-xs text-red-600">{{ error }}</p>
      <button v-if="nextCursor" type="button" :disabled="loadingMore" @click="loadMore"
        class="mt-4 w-full py-2.5 rounded-xl border border-gray-200 bg-white text-sm font-semibold text-gray-700 disabled:opacity-50">
        {{ loadingMore ? 'Memuat...' : 'Muat lagi' }}
      </button>
      <p v-else class="mt-4 text-center text-[11px] text-gray-400">Semua riwayat untuk filter ini sudah dimuat.</p>
    </template>
  </div>
</template>
