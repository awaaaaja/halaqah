<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { errorMessage, isOffline } from '@/lib/tahfidz/errors'
import { formatNumber, juzLabel } from '@/lib/tahfidz/format'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzProgress from '@/components/tahfidz/TahfidzProgress.vue'

const store = useTahfidzStore()
const { online } = useOnlineStatus()
const loading = ref(true)
const error = ref('')
const dashboard = ref(null)
const pendingSessionId = computed(() => store.pendingSessionId)
const notes = ref([])
const alerts = ref([])
let poller
let alive = true
let polling = false

const target = computed(() => dashboard.value?.activeTarget || null)
const reciter = computed(() => dashboard.value?.activity?.reciter)
const listener = computed(() => dashboard.value?.activity?.listener)

onMounted(async () => {
  await load()
  if (!alive || !store.featureEnabled) return
  store.api.getMemberNotes().then(rows => { if (alive) notes.value = rows }).catch(() => {})
  void loadAlerts()
  poller = setInterval(loadAlerts, 30000)
})
onBeforeUnmount(() => { alive = false; clearInterval(poller) })

async function loadAlerts() {
  if (document.hidden || polling || !store.historyReadable) return
  polling = true
  try {
    const [reciter, listener] = await Promise.all(['reciter','listener'].map(perspective => store.api.listHistory({ perspective })))
    if (alive) alerts.value = [
      ...reciter.items.filter(row => row.status === 'reviewed').map(row => ({ id:row.sessionId, label:'Hasil siap diperiksa' })),
      ...listener.items.filter(row => row.status === 'disputed').map(row => ({ id:row.sessionId, label:'Sesi perlu koreksi' })),
    ]
  } catch { /* History remains available for an explicit retry. */ }
  finally { polling = false }
}

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    dashboard.value = await store.api.getDashboard()
  } catch (e) {
    error.value = errorMessage(e)
    if (isOffline(e)) {
      // keep last snapshot if any; the banner communicates the retry state
    }
  } finally {
    loading.value = false
  }
}
</script>

<template>
  <div>
    <TahfidzHeader title="Hafalan Saya" subtitle="Target, latihan, setoran, dan riwayat dalam satu tempat." />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Anda sedang offline. Data terakhir tetap terlihat, tetapi setoran dan review memerlukan koneksi.
    </div>

    <div v-if="loading" class="space-y-3 animate-pulse">
      <div class="h-32 rounded-2xl bg-white border border-gray-100" />
      <div class="h-24 rounded-2xl bg-white border border-gray-100" />
      <div class="h-24 rounded-2xl bg-white border border-gray-100" />
    </div>

    <TahfidzState v-else-if="store.capabilitiesState === 'error'"
      :variant="error && !online ? 'offline' : 'error'"
      title="Tahfidz belum dapat dimuat"
      :message="store.capabilitiesError || error"
      action-label="Coba lagi"
      @action="load" />

    <TahfidzState v-else-if="!store.featureEnabled"
      variant="disabled"
      title="Tahfidz belum aktif untuk akun Anda"
      message="Fitur ini dibuka bertahap untuk kelompok pilot. Riwayat yang sudah ada tetap dapat dibaca bila tersedia."
      :action-label="store.historyReadable ? '' : 'Muat ulang'"
      @action="load">
      <router-link v-if="store.historyReadable" to="/tahfidz/riwayat"
        class="inline-flex px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold">
        Buka riwayat
      </router-link>
    </TahfidzState>

    <TahfidzState v-else-if="error && !dashboard"
      :variant="!online ? 'offline' : 'error'"
      title="Gagal memuat dashboard"
      :message="error"
      action-label="Coba lagi"
      @action="load" />

    <template v-else-if="dashboard">
      <section v-if="notes.length || alerts.length" class="mb-4 rounded-xl border bg-white p-4">
        <RouterLink v-for="item in alerts" :key="item.id" :to="`/tahfidz/sesi/${item.id}`" class="block py-2 text-brand-700">{{ item.label }}</RouterLink>
        <h2 v-if="notes.length" class="font-semibold">Catatan Murabbi</h2>
        <p v-for="item in notes" :key="item.id" class="whitespace-pre-wrap py-2 text-sm">{{ item.body }}</p>
      </section>
      <router-link v-if="pendingSessionId" :to="`/tahfidz/sesi/${pendingSessionId}`"
        class="mb-4 flex items-center gap-3 rounded-2xl border border-indigo-100 bg-indigo-50/70 px-4 py-3 hover:bg-indigo-50 transition">
        <span class="w-9 h-9 rounded-xl bg-indigo-100 text-indigo-700 flex items-center justify-center shrink-0">
          <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.6" d="M12 8v4l3 3m6-3a9 9 0 11-18 0 9 9 0 0118 0z" />
          </svg>
        </span>
        <div class="min-w-0 flex-1">
          <p class="text-sm font-semibold text-indigo-900">Lanjutkan sesi setoran</p>
          <p class="text-xs text-indigo-700/80">Ada sesi yang belum selesai. Buka untuk melihat status terbaru.</p>
        </div>
        <span class="text-indigo-700 text-lg">›</span>
      </router-link>

      <section v-if="target" class="rounded-2xl border border-brand-100 bg-white p-5 shadow-sm">
        <div class="flex items-start justify-between gap-3">
          <div>
            <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Target aktif</p>
            <p class="text-sm font-semibold text-gray-900 mt-0.5">{{ juzLabel(target.juz) }}</p>
          </div>
          <router-link :to="`/tahfidz/target/${target.targetId}`"
            class="text-xs font-semibold text-brand-700 hover:text-brand-900 shrink-0">Detail</router-link>
        </div>
        <div class="mt-4">
          <TahfidzProgress :progress="target.progress" />
        </div>
        <div class="mt-4 grid grid-cols-2 gap-2">
          <router-link :to="`/tahfidz/menghafal/${target.targetId}`"
            class="py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold text-center hover:bg-brand-800 transition">
            Lanjut menghafal
          </router-link>
          <router-link to="/tahfidz/setor"
            class="py-2.5 rounded-xl border border-brand-200 text-brand-800 text-sm font-semibold text-center hover:bg-brand-50 transition">
            Siapkan setoran
          </router-link>
        </div>
      </section>

      <TahfidzState v-else-if="store.canTarget"
        title="Belum ada target hafalan"
        message="Pilih juz yang ingin dihafal. Target dapat diganti nanti tanpa menghapus riwayat."
        action-label="Tentukan target"
        @action="$router.push('/tahfidz/target')" />

      <TahfidzState v-else
        title="Belum ada target"
        message="Target hafalan dibuat oleh anggota. Anda tetap dapat menyimak setoran anggota lain." />

      <section class="mt-4 grid grid-cols-1 sm:grid-cols-2 gap-3">
        <article class="rounded-2xl border border-gray-100 bg-white p-4">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Sebagai penyetor</p>
          <div class="mt-2 grid grid-cols-2 gap-2 text-sm">
            <div>
              <p class="text-lg font-bold text-gray-900">{{ formatNumber(reciter.completedSessions) }}</p>
              <p class="text-[11px] text-gray-500">Sesi selesai</p>
            </div>
            <div>
              <p class="text-lg font-bold text-gray-900">{{ formatNumber(reciter.distinctPeers) }}</p>
              <p class="text-[11px] text-gray-500">Penyimak unik</p>
            </div>
            <div>
              <p class="text-lg font-bold text-gray-900">{{ formatNumber(reciter.testedAyahs) }}</p>
              <p class="text-[11px] text-gray-500">Ayat diuji</p>
            </div>
            <div>
              <p class="text-lg font-bold text-gray-900">
                {{ reciter.examSessions }}<span class="text-xs font-medium text-gray-400"> lulus {{ reciter.passedExams }}</span>
              </p>
              <p class="text-[11px] text-gray-500">Sesi ujian</p>
            </div>
          </div>
        </article>
        <article class="rounded-2xl border border-gray-100 bg-white p-4">
          <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Sebagai penyimak</p>
          <div class="mt-2 grid grid-cols-2 gap-2 text-sm">
            <div>
              <p class="text-lg font-bold text-gray-900">{{ formatNumber(listener.completedSessions) }}</p>
              <p class="text-[11px] text-gray-500">Sesi selesai</p>
            </div>
            <div>
              <p class="text-lg font-bold text-gray-900">{{ formatNumber(listener.distinctPeers) }}</p>
              <p class="text-[11px] text-gray-500">Penyetor unik</p>
            </div>
            <div>
              <p class="text-lg font-bold text-gray-900">{{ formatNumber(listener.testedAyahs) }}</p>
              <p class="text-[11px] text-gray-500">Ayat disimak</p>
            </div>
            <div>
              <p class="text-lg font-bold text-gray-900">
                {{ listener.examSessions }}<span class="text-xs font-medium text-gray-400"> lulus {{ listener.passedExams }}</span>
              </p>
              <p class="text-[11px] text-gray-500">Ujian dilakukan</p>
            </div>
          </div>
        </article>
      </section>

      <section class="mt-4 rounded-2xl border border-gray-100 bg-white p-4">
        <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Aksi cepat</p>
        <div class="mt-2 grid grid-cols-2 gap-2">
          <router-link to="/tahfidz/target"
            class="px-3 py-2.5 rounded-xl bg-gray-50 text-sm font-medium text-gray-700 hover:bg-gray-100">
            Target & milestone
          </router-link>
          <router-link to="/tahfidz/setor"
            class="px-3 py-2.5 rounded-xl bg-gray-50 text-sm font-medium text-gray-700 hover:bg-gray-100">
            Setor hafalan
          </router-link>
          <router-link to="/tahfidz/simak"
            class="px-3 py-2.5 rounded-xl bg-gray-50 text-sm font-medium text-gray-700 hover:bg-gray-100">
            Simak setoran
          </router-link>
          <router-link to="/tahfidz/riwayat"
            class="px-3 py-2.5 rounded-xl bg-gray-50 text-sm font-medium text-gray-700 hover:bg-gray-100">
            Riwayat
          </router-link>
        </div>
        <p v-if="!store.canPair" class="mt-3 text-[11px] text-gray-500">
          Setoran peer belum aktif untuk akun Anda. Latihan dan target tetap dapat digunakan.
        </p>
      </section>
    </template>
  </div>
</template>
