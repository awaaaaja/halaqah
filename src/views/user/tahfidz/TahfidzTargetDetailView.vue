<script setup>
import { computed, onMounted, ref } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { errorMessage } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import { formatDate, formatNumber, juzLabel } from '@/lib/tahfidz/format'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzProgress from '@/components/tahfidz/TahfidzProgress.vue'

const route = useRoute()
const router = useRouter()
const store = useTahfidzStore()
const { online } = useOnlineStatus()
const { surahName } = useSurahNames()

const loading = ref(true)
const error = ref('')
const target = ref(null)
const busy = ref(false)
const confirmArchive = ref(false)

const active = computed(() => target.value?.status === 'active')
const milestones = computed(() => target.value?.milestones || [])

onMounted(load)

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    target.value = await store.api.getTarget(route.params.id)
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loading.value = false
  }
}

function milestonePercent(row) {
  if (!row.totalAyahs) return 0
  return Math.round((row.verifiedAyahs / row.totalAyahs) * 1000) / 10
}

async function archive() {
  confirmArchive.value = false
  if (!target.value || busy.value) return
  busy.value = true
  try {
    await store.api.archiveTarget({ targetId: target.value.targetId, requestId: newRequestId() })
    router.push('/tahfidz/target')
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <div>
    <TahfidzHeader title="Detail Target" :subtitle="target ? juzLabel(target.juz) : 'Memuat target...'"
      back="/tahfidz/target" back-label="Target" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: data terakhir di perangkat tetap ditampilkan bila sudah dimuat.
    </div>

    <div v-if="loading" class="h-40 rounded-2xl bg-white border border-gray-100 animate-pulse" />

    <TahfidzState v-else-if="error" :variant="!online ? 'offline' : 'error'"
      title="Target tidak dapat dimuat" :message="error" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="!store.featureEnabled" variant="disabled" title="Tahfidz belum aktif"
      message="Target tidak dapat dibuka saat fitur dimatikan." />

    <template v-else-if="target">
      <section class="rounded-2xl border border-brand-100 bg-white p-5">
        <div class="flex items-start justify-between gap-3">
          <div>
            <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">
              {{ active ? 'Target aktif' : 'Target diarsipkan' }}
            </p>
            <p class="text-sm font-semibold text-gray-900 mt-0.5">{{ juzLabel(target.juz) }}</p>
            <p v-if="target.targetDate" class="text-xs text-gray-500 mt-0.5">
              Target tanggal {{ formatDate(target.targetDate) }}
            </p>
          </div>
          <span class="text-[11px] px-2 py-1 rounded-full font-semibold"
            :class="active ? 'bg-brand-50 text-brand-700' : 'bg-gray-100 text-gray-600'">
            {{ active ? 'Aktif' : 'Arsip' }}
          </span>
        </div>
        <div class="mt-4"><TahfidzProgress :progress="target.progress" /></div>
        <div v-if="active" class="mt-4 flex flex-wrap gap-2">
          <router-link :to="`/tahfidz/menghafal/${target.targetId}`"
            class="px-3 py-2 rounded-xl bg-brand-700 text-white text-xs font-semibold">Lanjut menghafal</router-link>
          <router-link to="/tahfidz/setor"
            class="px-3 py-2 rounded-xl border border-brand-200 text-brand-800 text-xs font-semibold">Siapkan setoran</router-link>
          <button type="button" :disabled="busy" @click="confirmArchive = true"
            class="px-3 py-2 rounded-xl border border-gray-200 text-gray-600 text-xs font-semibold disabled:opacity-50">
            Arsipkan
          </button>
        </div>
      </section>

      <section class="mt-4">
        <div class="flex items-center justify-between">
          <h2 class="text-sm font-semibold text-gray-900">Milestone</h2>
          <p class="text-xs text-gray-500">{{ milestones.length }} potongan surah</p>
        </div>
        <ul class="mt-2 space-y-2">
          <li v-for="row in milestones" :key="row.id"
            class="rounded-2xl border border-gray-100 bg-white p-4">
            <div class="flex items-start justify-between gap-3">
              <div class="min-w-0">
                <p class="text-sm font-semibold text-gray-900 truncate">
                  {{ surahName(row.surahNo) || `Surah ${row.surahNo}` }}
                  <span class="text-gray-400 font-normal">: {{ row.ayahStart }}-{{ row.ayahEnd }}</span>
                </p>
                <p class="text-[11px] text-gray-500 mt-0.5">
                  Juz {{ row.juzNo }} · {{ formatNumber(row.totalAyahs) }} ayat
                </p>
              </div>
              <p class="text-sm font-bold text-brand-700 shrink-0">{{ milestonePercent(row) }}%</p>
            </div>
            <div class="mt-2 h-1.5 rounded-full bg-gray-100 overflow-hidden">
              <div class="h-full rounded-full bg-brand-500" :style="{ width: `${milestonePercent(row)}%` }" />
            </div>
            <div class="mt-2 flex flex-wrap gap-x-3 gap-y-1 text-[11px] text-gray-500">
              <span>Terlatih {{ formatNumber(row.practiceAyahs) }}</span>
              <span>Terverifikasi {{ formatNumber(row.verifiedAyahs) }}</span>
              <span v-if="row.needsRevisionAyahs" class="text-amber-700">Perlu ulang {{ row.needsRevisionAyahs }}</span>
            </div>
            <router-link v-if="active" :to="`/tahfidz/menghafal/${target.targetId}?surah=${row.surahNo}`"
              class="inline-flex mt-2 text-xs font-semibold text-brand-700 hover:text-brand-900">
              Buka latihan →
            </router-link>
          </li>
        </ul>
      </section>
    </template>

    <Teleport to="body">
      <div v-if="confirmArchive" class="fixed inset-0 z-[999] bg-black/40 flex items-end sm:items-center justify-center p-4"
        @click.self="confirmArchive = false">
        <div class="bg-white rounded-2xl p-6 w-full max-w-sm shadow-2xl animate-slide-up">
          <h3 class="text-lg font-bold text-gray-900">Arsipkan target?</h3>
          <p class="text-sm text-gray-500 mt-1">Riwayat dan progress tetap tersimpan.</p>
          <div class="mt-5 flex gap-3">
            <button type="button" class="flex-1 py-3 rounded-xl border border-gray-200 text-sm font-medium"
              @click="confirmArchive = false">Batal</button>
            <button type="button" class="flex-1 py-3 rounded-xl bg-red-600 text-white text-sm font-semibold"
              @click="archive">Arsipkan</button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>
