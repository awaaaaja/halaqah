<script setup>
import { computed, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { errorMessage, isOffline } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import { juzLabel } from '@/lib/tahfidz/format'
import { summarizeJuzSelection } from '@/lib/tahfidz/quranMeta'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzProgress from '@/components/tahfidz/TahfidzProgress.vue'

const router = useRouter()
const store = useTahfidzStore()
const { online } = useOnlineStatus()
const { surahName } = useSurahNames()

const loading = ref(true)
const busy = ref(false)
const error = ref('')
const notice = ref('')
const target = ref(null)
const selected = ref([])
const targetDate = ref('')
const replace = ref(false)
const confirmReplace = ref(false)
const confirmArchive = ref(false)
const expanded = ref(false)

let createTicket = { key: '', id: '' }
let archiveTicket = { key: '', id: '' }

const juzNumbers = Array.from({ length: 30 }, (_, index) => index + 1)
const preview = computed(() => summarizeJuzSelection(selected.value))
const milestones = computed(() => preview.value.milestones)
const grouped = computed(() => {
  const map = new Map()
  for (const milestone of milestones.value) {
    if (!map.has(milestone.juzNo)) map.set(milestone.juzNo, [])
    map.get(milestone.juzNo).push(milestone)
  }
  return [...map.entries()].map(([juzNo, rows]) => ({ juzNo, rows }))
})
const visibleGroups = computed(() => expanded.value ? grouped.value : grouped.value.slice(0, 3))

onMounted(load)

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    target.value = await store.api.getTarget()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loading.value = false
  }
}

function toggleJuz(juzNo) {
  const index = selected.value.indexOf(juzNo)
  if (index >= 0) selected.value.splice(index, 1)
  else selected.value.push(juzNo)
  selected.value.sort((a, b) => a - b)
  notice.value = ''
}

function ticketFor(key) {
  if (createTicket.key !== key) createTicket = { key, id: newRequestId() }
  return createTicket.id
}

async function submit() {
  if (!selected.value.length || busy.value) return
  if (target.value?.status === 'active' && !replace.value) {
    confirmReplace.value = true
    return
  }
  await createTarget()
}

async function createTarget() {
  confirmReplace.value = false
  busy.value = true
  error.value = ''
  notice.value = ''
  const key = JSON.stringify({
    juz: selected.value, date: targetDate.value || null, replace: replace.value,
  })
  try {
    const created = await store.api.createTarget({
      juz: selected.value,
      requestId: ticketFor(key),
      targetDate: targetDate.value || null,
      replace: replace.value,
    })
    createTicket = { key: '', id: '' }
    notice.value = 'Target berhasil dibuat.'
    selected.value = []
    replace.value = false
    router.push(`/tahfidz/target/${created.targetId}`)
  } catch (e) {
    error.value = errorMessage(e)
    if (isOffline(e)) notice.value = 'Target belum dikonfirmasi server. Coba lagi saat koneksi pulih.'
  } finally {
    busy.value = false
  }
}

async function archiveTarget() {
  confirmArchive.value = false
  if (!target.value || busy.value) return
  busy.value = true
  error.value = ''
  const key = target.value.targetId
  if (archiveTicket.key !== key) archiveTicket = { key, id: newRequestId() }
  try {
    await store.api.archiveTarget({ targetId: target.value.targetId, requestId: archiveTicket.id })
    archiveTicket = { key: '', id: '' }
    notice.value = 'Target diarsipkan. Riwayat hafalan tetap tersimpan.'
    target.value = null
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <div>
    <TahfidzHeader title="Target & Milestone" subtitle="Pilih juz, tinjau pembagian surah, lalu buat target."
      back="/tahfidz" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: pratinjau juz tetap bisa dihitung, tetapi target baru menunggu koneksi.
    </div>

    <div v-if="loading" class="h-40 rounded-2xl bg-white border border-gray-100 animate-pulse" />

    <TahfidzState v-else-if="store.capabilitiesState === 'error'"
      :variant="!online ? 'offline' : 'error'" title="Target tidak dapat dimuat"
      :message="store.capabilitiesError || error" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="!store.featureEnabled" variant="disabled" title="Tahfidz belum aktif"
      message="Target hanya tersedia setelah fitur diaktifkan untuk kelompok pilot." />

    <TahfidzState v-else-if="!store.canTarget" variant="disabled" title="Target tidak tersedia untuk peran ini"
      message="Halaman target khusus anggota. Peran Murabbi akan memakai monitoring pada sprint berikutnya." />

    <template v-else>
      <TahfidzState v-if="error" variant="error" title="Terjadi kendala" :message="error"
        action-label="Muat ulang" @action="load" class="mb-4" />
      <div v-if="notice" class="mb-4 rounded-xl bg-emerald-50 border border-emerald-200 px-4 py-3 text-sm text-emerald-800">
        {{ notice }}
      </div>

      <section v-if="target" class="rounded-2xl border border-brand-100 bg-white p-5 mb-4">
        <div class="flex items-start justify-between gap-3">
          <div>
            <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Target aktif</p>
            <p class="text-sm font-semibold text-gray-900 mt-0.5">{{ juzLabel(target.juz) }}</p>
          </div>
          <span class="text-[11px] px-2 py-1 rounded-full bg-brand-50 text-brand-700 font-semibold">Aktif</span>
        </div>
        <div class="mt-4"><TahfidzProgress :progress="target.progress" /></div>
        <div class="mt-4 flex flex-wrap gap-2">
          <router-link :to="`/tahfidz/target/${target.targetId}`"
            class="px-3 py-2 rounded-xl bg-brand-700 text-white text-xs font-semibold">Lihat milestone</router-link>
          <button type="button" :disabled="busy" @click="confirmArchive = true"
            class="px-3 py-2 rounded-xl border border-gray-200 text-xs font-semibold text-gray-700 hover:bg-gray-50 disabled:opacity-50">
            Arsipkan target
          </button>
        </div>
      </section>

      <section class="rounded-2xl border border-gray-100 bg-white p-5">
        <h2 class="text-sm font-semibold text-gray-900">
          {{ target ? 'Buat target pengganti' : 'Pilih juz hafalan' }}
        </h2>
        <p class="text-xs text-gray-500 mt-1">
          {{ target ? 'Membuat target baru akan mengarsipkan target aktif. Hafalan terverifikasi tetap tersimpan.' : 'Boleh lebih dari satu juz. Milestone mengikuti batas juz dan surah.' }}
        </p>

        <div class="mt-3 grid grid-cols-6 sm:grid-cols-10 gap-1.5">
          <button v-for="juzNo in juzNumbers" :key="juzNo" type="button"
            class="aspect-square rounded-lg text-xs font-semibold border transition"
            :class="selected.includes(juzNo)
              ? 'bg-brand-700 text-white border-brand-700 shadow-sm'
              : 'bg-white text-gray-600 border-gray-200 hover:border-brand-300'"
            :aria-pressed="selected.includes(juzNo)"
            @click="toggleJuz(juzNo)">
            {{ juzNo }}
          </button>
        </div>

        <div class="mt-4 rounded-xl bg-gray-50 border border-gray-100 p-3">
          <div class="flex items-center justify-between text-sm">
            <span class="font-medium text-gray-700">
              {{ selected.length ? juzLabel(selected) : 'Belum ada juz dipilih' }}
            </span>
            <span class="text-gray-500 text-xs">
              {{ preview.totalAyahs }} ayat · {{ milestones.length }} milestone
            </span>
          </div>

          <div v-if="milestones.length" class="mt-3 space-y-2">
            <div v-for="group in visibleGroups" :key="group.juzNo">
              <p class="text-[11px] font-semibold text-gray-400 uppercase tracking-wide">Juz {{ group.juzNo }}</p>
              <ul class="mt-1 space-y-1">
                <li v-for="row in group.rows" :key="row.sequence"
                  class="flex items-center justify-between text-xs text-gray-600">
                  <span>{{ surahName(row.surahNo) || `Surah ${row.surahNo}` }} : {{ row.ayahStart }}-{{ row.ayahEnd }}</span>
                  <span class="text-gray-400">{{ row.totalAyahs }} ayat</span>
                </li>
              </ul>
            </div>
            <button v-if="grouped.length > 3" type="button" @click="expanded = !expanded"
              class="text-xs font-semibold text-brand-700">
              {{ expanded ? 'Ringkas' : `Lihat semua ${grouped.length} juz` }}
            </button>
          </div>
        </div>

        <label class="block mt-4">
          <span class="text-xs font-medium text-gray-600">Tanggal target (opsional)</span>
          <input v-model="targetDate" type="date"
            class="mt-1 w-full rounded-xl border border-gray-200 px-3 py-2.5 text-sm focus:border-brand-400 focus:ring-2 focus:ring-brand-100 outline-none" />
        </label>

        <label v-if="target" class="mt-3 flex items-start gap-2 text-xs text-gray-600">
          <input v-model="replace" type="checkbox" class="mt-0.5 rounded border-gray-300 text-brand-700 focus:ring-brand-500" />
          Saya memahami target aktif akan diarsipkan dan diganti target baru.
        </label>

        <button type="button" :disabled="!selected.length || busy || (!!target && !replace)"
          class="mt-4 w-full py-3 rounded-xl bg-brand-700 text-white text-sm font-semibold hover:bg-brand-800 disabled:opacity-40 transition"
          @click="submit">
          {{ busy ? 'Menyimpan...' : target ? 'Buat target pengganti' : 'Buat target' }}
        </button>
      </section>
    </template>

    <Teleport to="body">
      <div v-if="confirmReplace" class="fixed inset-0 z-[999] bg-black/40 flex items-end sm:items-center justify-center p-4"
        @click.self="confirmReplace = false">
        <div class="bg-white rounded-2xl p-6 w-full max-w-sm shadow-2xl animate-slide-up">
          <h3 class="text-lg font-bold text-gray-900">Ganti target aktif?</h3>
          <p class="text-sm text-gray-500 mt-1">
            Target lama diarsipkan, bukan dihapus. Progress dan riwayat tetap tersimpan.
          </p>
          <div class="mt-5 flex gap-3">
            <button type="button" class="flex-1 py-3 rounded-xl border border-gray-200 text-sm font-medium"
              @click="confirmReplace = false">Batal</button>
            <button type="button" class="flex-1 py-3 rounded-xl bg-brand-700 text-white text-sm font-semibold"
              @click="createTarget">Lanjut</button>
          </div>
        </div>
      </div>

      <div v-if="confirmArchive" class="fixed inset-0 z-[999] bg-black/40 flex items-end sm:items-center justify-center p-4"
        @click.self="confirmArchive = false">
        <div class="bg-white rounded-2xl p-6 w-full max-w-sm shadow-2xl animate-slide-up">
          <h3 class="text-lg font-bold text-gray-900">Arsipkan target?</h3>
          <p class="text-sm text-gray-500 mt-1">
            Target tidak lagi aktif. Anda dapat membuat target baru kapan saja.
          </p>
          <div class="mt-5 flex gap-3">
            <button type="button" class="flex-1 py-3 rounded-xl border border-gray-200 text-sm font-medium"
              @click="confirmArchive = false">Batal</button>
            <button type="button" class="flex-1 py-3 rounded-xl bg-red-600 text-white text-sm font-semibold"
              @click="archiveTarget">Arsipkan</button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>
