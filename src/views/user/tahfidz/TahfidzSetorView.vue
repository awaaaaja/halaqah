<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { errorMessage, toTahfidzError } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import { activityLabel, juzLabel, modeLabel, statusLabel } from '@/lib/tahfidz/format'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzStatus from '@/components/tahfidz/TahfidzStatus.vue'
import PairingPanel from '@/components/tahfidz/PairingPanel.vue'

const route = useRoute()
const router = useRouter()
const store = useTahfidzStore()
const { online } = useOnlineStatus()
const { surahName } = useSurahNames()

const loading = ref(true)
const busy = ref(false)
const error = ref('')
const target = ref(null)
const selectedMilestoneId = ref('')
const ayahStart = ref(1)
const ayahEnd = ref(1)
const activityType = ref('ziyadah')
const assessmentMode = ref('listening')
const session = ref(null)
const issued = ref(null)
const issueError = ref('')
let poller = null

const tickets = { create: { key: '', id: '' }, issue: { key: '', id: '' } }

const milestones = computed(() => target.value?.milestones || [])
const milestone = computed(() =>
  milestones.value.find(row => row.id === selectedMilestoneId.value) || null)
const ayahCount = computed(() => {
  const start = Number(ayahStart.value)
  const end = Number(ayahEnd.value)
  if (!Number.isInteger(start) || !Number.isInteger(end) || start < 1 || end < start) return 0
  return end - start + 1
})
const rangeValid = computed(() => {
  if (!milestone.value || !ayahCount.value) return false
  return Number(ayahStart.value) >= milestone.value.ayahStart &&
    Number(ayahEnd.value) <= milestone.value.ayahEnd
})
const canSubmit = computed(() =>
  !!milestone.value && rangeValid.value && activityType.value && assessmentMode.value && !busy.value)

const activities = [
  { value: 'ziyadah', label: 'Ziyadah', hint: 'Hafalan baru' },
  { value: 'murajaah', label: "Muraja'ah", hint: 'Mengulang hafalan' },
  { value: 'ikhtibar', label: 'Ikhtibar', hint: 'Ujian, wajib mode ujian' },
]

watch(activityType, value => {
  if (value === 'ikhtibar') assessmentMode.value = 'exam'
})

onMounted(load)
onBeforeUnmount(stopPolling)

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    target.value = await store.api.getTarget()
    chooseInitialMilestone()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loading.value = false
  }
}

function chooseInitialMilestone() {
  if (!milestones.value.length) return
  const querySurah = Number(route.query.surah)
  const queryStart = Number(route.query.start)
  let match = milestones.value.find(row =>
    row.surahNo === querySurah &&
    Number.isFinite(queryStart) && queryStart >= row.ayahStart && queryStart <= row.ayahEnd)
  if (!match && Number.isFinite(querySurah)) {
    match = milestones.value.find(row => row.surahNo === querySurah)
  }
  if (!match && target.value.position) {
    match = milestones.value.find(row =>
      row.surahNo === target.value.position.surahNo &&
      target.value.position.ayahNo >= row.ayahStart &&
      target.value.position.ayahNo <= row.ayahEnd)
  }
  selectMilestone((match || milestones.value[0]).id, queryStart)
  const preferredEnd = Number(route.query.end)
  if (milestone.value && Number.isInteger(preferredEnd) &&
      preferredEnd >= ayahStart.value && preferredEnd <= milestone.value.ayahEnd) {
    ayahEnd.value = preferredEnd
  }
}

function selectMilestone(id, preferredStart = null) {
  selectedMilestoneId.value = id
  const row = milestones.value.find(item => item.id === id)
  if (!row) return
  const start = Number(preferredStart)
  ayahStart.value = Number.isFinite(start) && start >= row.ayahStart && start <= row.ayahEnd
    ? start
    : row.ayahStart
  ayahEnd.value = row.ayahEnd
}

function ticketFor(bucket, key) {
  const ticket = tickets[bucket]
  if (ticket.key !== key) {
    tickets[bucket].key = key
    tickets[bucket].id = newRequestId()
  }
  return tickets[bucket].id
}

async function submit() {
  if (!canSubmit.value) return
  busy.value = true
  error.value = ''
  issueError.value = ''
  const key = JSON.stringify({
    target: target.value.targetId,
    surah: milestone.value.surahNo,
    start: Number(ayahStart.value),
    end: Number(ayahEnd.value),
    activity: activityType.value,
    mode: assessmentMode.value,
  })
  try {
    const created = await store.api.createSession({
      targetId: target.value.targetId,
      surahNo: milestone.value.surahNo,
      ayahStart: Number(ayahStart.value),
      ayahEnd: Number(ayahEnd.value),
      activityType: activityType.value,
      assessmentMode: assessmentMode.value,
      requestId: ticketFor('create', key),
    })
    tickets.create = { key: '', id: '' }
    session.value = created
    store.rememberPendingSession(created.sessionId)
    await issue(created)
    startPolling()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}

async function issue(current = session.value) {
  if (!current) return
  busy.value = true
  issueError.value = ''
  const key = `${current.sessionId}:${current.revision}`
  try {
    const result = await store.api.issuePairing({
      sessionId: current.sessionId,
      revision: current.revision,
      requestId: ticketFor('issue', key),
    })
    tickets.issue = { key: '', id: '' }
    if (!result.ok) {
      issueError.value = 'Kode sebelumnya tidak dapat ditampilkan ulang. Terbitkan kode baru.'
      session.value = result.session
      return
    }
    issued.value = result
    session.value = result.session
  } catch (e) {
    issueError.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}

function startPolling() {
  stopPolling()
  poller = setInterval(async () => {
    if (!session.value || !issued.value) return
    try {
      const latest = await store.api.getSession(session.value.sessionId)
      session.value = latest
      if (latest.status !== 'waiting_peer' && latest.status !== 'draft') {
        stopPolling()
        router.push(`/tahfidz/sesi/${latest.sessionId}`)
      }
    } catch {
      // transient polling failure; the manual refresh and session page remain available
    }
  }, 4000)
}

function stopPolling() {
  if (poller) clearInterval(poller)
  poller = null
}

async function cancel() {
  if (!session.value) return
  busy.value = true
  try {
    await store.api.cancelSession({
      sessionId: session.value.sessionId,
      revision: session.value.revision,
      requestId: newRequestId(),
    })
    store.rememberPendingSession(null)
    session.value = null
    issued.value = null
    stopPolling()
  } catch (e) {
    issueError.value = toTahfidzError(e).message
  } finally {
    busy.value = false
  }
}

function openSession() {
  if (!session.value) return
  router.push(`/tahfidz/sesi/${session.value.sessionId}`)
}
</script>

<template>
  <div>
    <TahfidzHeader title="Siapkan Setoran" subtitle="Pilih potongan surah, jenis kegiatan, dan mode penyimakan."
      back="/tahfidz" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: formulir dapat diisi, tetapi sesi dan kode pairing menunggu koneksi.
    </div>

    <div v-if="loading" class="h-40 rounded-2xl bg-white border border-gray-100 animate-pulse" />

    <TahfidzState v-else-if="store.capabilitiesState === 'error'"
      :variant="!online ? 'offline' : 'error'" title="Setoran tidak dapat dimuat"
      :message="store.capabilitiesError || error" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="!store.featureEnabled" variant="disabled" title="Tahfidz belum aktif"
      message="Setoran peer belum dibuka untuk akun Anda." />

    <TahfidzState v-else-if="!store.canPair" variant="disabled" title="Setoran peer belum tersedia"
      message="Akun Anda belum memenuhi syarat pairing: harus aktif dan berada dalam kelompok pilot." />

    <TahfidzState v-else-if="!target" title="Belum ada target aktif"
      message="Buat target hafalan terlebih dahulu sebelum menyiapkan setoran."
      action-label="Tentukan target" @action="$router.push('/tahfidz/target')" />

    <template v-else>
      <div v-if="error" class="mb-4">
        <TahfidzState variant="error" title="Setoran belum dibuat" :message="error"
          action-label="Coba lagi" @action="submit" />
      </div>

      <section v-if="issued" class="space-y-3">
        <div class="rounded-2xl border border-gray-100 bg-white p-4">
          <div class="flex items-center justify-between gap-2">
            <div>
              <p class="text-xs text-gray-500">Sesi {{ activityLabel(session.activityType) }} · {{ modeLabel(session.assessmentMode) }}</p>
              <p class="text-sm font-semibold text-gray-900 mt-0.5">
                {{ surahName(session.ayahs[0]?.surahNo) || 'Surah' }} : {{ session.ayahs[0]?.ayahNo }}-{{ session.ayahs.at(-1)?.ayahNo }}
              </p>
            </div>
            <TahfidzStatus :status="session.status" />
          </div>
          <p class="text-xs text-gray-500 mt-2">
            {{ session.ayahs.length }} ayat · {{ juzLabel(target.juz) }}
          </p>
        </div>

        <PairingPanel :qr-payload="issued.qrPayload" :manual-code="issued.manualCode"
          :expires-at="issued.tokenExpiresAt" :busy="busy"
          @expired="issueError = 'Kode pairing kedaluwarsa. Terbitkan kode baru.'"
          @reissue="issue(session)" />

        <p v-if="issueError" class="text-xs text-red-600">{{ issueError }}</p>

        <div class="flex gap-2">
          <button type="button" :disabled="busy" @click="openSession"
            class="flex-1 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-50">
            Buka halaman sesi
          </button>
          <button type="button" :disabled="busy" @click="cancel"
            class="px-4 py-2.5 rounded-xl border border-gray-200 text-sm font-medium text-gray-600 disabled:opacity-50">
            Batalkan
          </button>
        </div>
        <p class="text-[11px] text-gray-400 text-center">
          Halaman akan berpindah otomatis setelah penyimak memindai kode.
        </p>
      </section>

      <section v-else class="rounded-2xl border border-gray-100 bg-white p-5">
        <div class="flex items-start justify-between gap-2">
          <div>
            <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Target aktif</p>
            <p class="text-sm font-semibold text-gray-900 mt-0.5">{{ juzLabel(target.juz) }}</p>
          </div>
          <TahfidzStatus status="draft" />
        </div>

        <label class="block mt-4">
          <span class="text-xs font-medium text-gray-600">Potongan surah</span>
          <select v-model="selectedMilestoneId" @change="selectMilestone(selectedMilestoneId)"
            class="mt-1 w-full rounded-xl border border-gray-200 px-3 py-2.5 text-sm bg-white focus:border-brand-400 outline-none">
            <option v-for="row in milestones" :key="row.id" :value="row.id">
              Juz {{ row.juzNo }} · {{ surahName(row.surahNo) || `Surah ${row.surahNo}` }} : {{ row.ayahStart }}-{{ row.ayahEnd }}
            </option>
          </select>
        </label>

        <div class="mt-3 grid grid-cols-2 gap-3">
          <label class="block">
            <span class="text-xs font-medium text-gray-600">Ayat mulai</span>
            <input v-model.number="ayahStart" type="number" :min="milestone?.ayahStart" :max="milestone?.ayahEnd"
              class="mt-1 w-full rounded-xl border border-gray-200 px-3 py-2.5 text-sm focus:border-brand-400 outline-none" />
          </label>
          <label class="block">
            <span class="text-xs font-medium text-gray-600">Ayat akhir</span>
            <input v-model.number="ayahEnd" type="number" :min="milestone?.ayahStart" :max="milestone?.ayahEnd"
              class="mt-1 w-full rounded-xl border border-gray-200 px-3 py-2.5 text-sm focus:border-brand-400 outline-none" />
          </label>
        </div>
        <p class="mt-2 text-[11px]" :class="rangeValid ? 'text-gray-500' : 'text-red-600'">
          {{ rangeValid ? `${ayahCount} ayat dipilih dalam satu milestone.` : `Rentang harus berada di ${milestone?.ayahStart}-${milestone?.ayahEnd}.` }}
        </p>

        <fieldset class="mt-4">
          <legend class="text-xs font-medium text-gray-600">Jenis kegiatan</legend>
          <div class="mt-1.5 grid grid-cols-3 gap-1.5">
            <button v-for="item in activities" :key="item.value" type="button"
              class="rounded-xl border px-2 py-2 text-left transition"
              :class="activityType === item.value
                ? 'border-brand-600 bg-brand-50'
                : 'border-gray-200 bg-white hover:border-brand-200'"
              @click="activityType = item.value">
              <span class="block text-xs font-semibold text-gray-900">{{ item.label }}</span>
              <span class="block text-[10px] text-gray-500 leading-tight mt-0.5">{{ item.hint }}</span>
            </button>
          </div>
        </fieldset>

        <fieldset class="mt-3">
          <legend class="text-xs font-medium text-gray-600">Mode</legend>
          <div class="mt-1.5 grid grid-cols-2 gap-1.5">
            <button type="button" :disabled="activityType === 'ikhtibar'"
              class="rounded-xl border px-3 py-2.5 text-xs font-semibold transition disabled:opacity-40"
              :class="assessmentMode === 'listening' ? 'border-brand-600 bg-brand-50 text-brand-800' : 'border-gray-200 text-gray-600'"
              @click="assessmentMode = 'listening'">
              Penyimakan
            </button>
            <button type="button"
              class="rounded-xl border px-3 py-2.5 text-xs font-semibold transition"
              :class="assessmentMode === 'exam' ? 'border-brand-600 bg-brand-50 text-brand-800' : 'border-gray-200 text-gray-600'"
              @click="assessmentMode = 'exam'">
              Ujian
            </button>
          </div>
          <p v-if="assessmentMode === 'exam'" class="mt-1.5 text-[11px] text-amber-700">
            Mode ujian memerlukan penyimak dengan penugasan penguji aktif. Server menolak jika syarat belum terpenuhi.
          </p>
        </fieldset>

        <button type="button" :disabled="!canSubmit" @click="submit"
          class="mt-4 w-full py-3 rounded-xl bg-brand-700 text-white text-sm font-semibold hover:bg-brand-800 disabled:opacity-40 transition">
          {{ busy ? 'Menyiapkan...' : 'Buat sesi & terbitkan kode' }}
        </button>
        <p class="mt-2 text-[11px] text-gray-400 text-center">
          Kode berlaku singkat. Sesi baru tercatat setelah penyimak memindai dan kedua pihak menyetujui.
        </p>
      </section>
    </template>
  </div>
</template>
