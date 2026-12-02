<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { useRoute } from 'vue-router'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useAuthStore } from '@/stores/authStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useSurahNames } from '@/composables/useSurahNames'
import { errorMessage, toTahfidzError } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import {
  activityLabel, formatDateTime, formatDuration, formatNumber, formatPercent,
  juzLabel, modeLabel, outcomeLabel, statusLabel,
} from '@/lib/tahfidz/format'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'
import TahfidzStatus from '@/components/tahfidz/TahfidzStatus.vue'
import TahfidzAyahOutcomes from '@/components/tahfidz/TahfidzAyahOutcomes.vue'
import PairingPanel from '@/components/tahfidz/PairingPanel.vue'

const route = useRoute()
const store = useTahfidzStore()
const auth = useAuthStore()
const mentor = computed(() => auth.profile?.role === 'admin')
const { online } = useOnlineStatus()
const { surahName } = useSurahNames()

const loading = ref(true)
const busy = ref(false)
const refreshing = ref(false)
const error = ref('')
const actionError = ref('')
const notice = ref('')
const session = ref(null)
const issued = ref(null)
const outcomes = ref({})
const comment = ref('')
const scores = ref({ tajwid: '', fluency: '', mad: '' })
const disputeReason = ref('')
const showDispute = ref(false)
const showCancel = ref(false)
let poller = null
let outcomesInitializedFor = ''

const tickets = new Map()

const isReciter = computed(() => session.value?.perspective === 'reciter')
const terminal = computed(() =>
  ['completed', 'cancelled', 'expired', 'voided'].includes(session.value?.status))
const myConfirmed = computed(() => isReciter.value
  ? !!session.value?.reciterConfirmedAt
  : !!session.value?.listenerConfirmedAt)
const bothConfirmed = computed(() => !!session.value?.reciterConfirmedAt && !!session.value?.listenerConfirmedAt)
const canStart = computed(() => session.value?.status === 'paired' && bothConfirmed.value)
const rangeLabel = computed(() => {
  if (!session.value?.ayahs.length) return '-'
  const first = session.value.ayahs[0]
  const last = session.value.ayahs[session.value.ayahs.length - 1]
  return `${surahName(first.surahNo) || `Surah ${first.surahNo}`} : ${first.ayahNo}-${last.ayahNo}`
})
const allOutcomesSet = computed(() =>
  session.value?.ayahs.every(ayah => outcomes.value[`${ayah.surahNo}:${ayah.ayahNo}`]) || false)
const scoresValid = computed(() => {
  if (session.value?.assessmentMode !== 'exam') return true
  return ['tajwid', 'fluency', 'mad'].every(key => {
    const value = Number(scores.value[key])
    return Number.isInteger(value) && value >= 0 && value <= 100
  })
})
const canSubmitReview = computed(() =>
  session.value?.status === 'in_progress' || session.value?.status === 'disputed')
const timeline = computed(() => {
  if (!session.value) return []
  return [
    { label: 'Sesi dibuat', at: session.value.createdAt },
    { label: 'Penyimak bergabung', at: session.value.pairedAt },
    { label: 'Penyetor menyetujui', at: session.value.reciterConfirmedAt },
    { label: 'Penyimak menyetujui', at: session.value.listenerConfirmedAt },
    { label: 'Sesi dimulai', at: session.value.startedAt },
    { label: 'Review dikirim', at: session.value.endedAt },
    { label: 'Selesai', at: session.value.completedAt },
  ].filter(item => item.at)
})

onMounted(load)
onBeforeUnmount(stopPolling)

async function load() {
  loading.value = true
  error.value = ''
  try {
    await store.ensureCapabilities()
    if (!store.featureEnabled) return
    session.value = await getAllowedSession()
    store.rememberPendingSession(terminal.value ? null : session.value.sessionId)
    initializeOutcomes()
    startPolling()
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    loading.value = false
  }
}

async function getAllowedSession() {
  const snapshot = await store.api.getSession(route.params.id)
  if (mentor.value && snapshot.perspective !== 'listener') {
    session.value = null
    stopPolling()
    throw new Error('FORBIDDEN')
  }
  return snapshot
}

function initializeOutcomes(force = false) {
  if (!session.value) return
  if (!force && outcomesInitializedFor === session.value.sessionId) return
  const reviewOutcomes = new Map(
    (session.value.review?.outcomes || []).map(row => [`${row.surahNo}:${row.ayahNo}`, row.result]))
  const next = {}
  for (const ayah of session.value.ayahs) {
    const key = `${ayah.surahNo}:${ayah.ayahNo}`
    next[key] = reviewOutcomes.get(key) || 'passed'
  }
  outcomes.value = next
  comment.value = session.value.review?.comment || ''
  if (session.value.review?.scores) {
    scores.value = {
      tajwid: session.value.review.scores.tajwid,
      fluency: session.value.review.scores.fluency,
      mad: session.value.review.scores.mad,
    }
  }
  outcomesInitializedFor = session.value.sessionId
}

async function refresh(silent = true) {
  if (refreshing.value) return
  refreshing.value = true
  try {
    const latest = await getAllowedSession()
    const statusChanged = latest.status !== session.value?.status
    session.value = latest
    if (statusChanged) initializeOutcomes(true)
    if (terminal.value) {
      stopPolling()
      store.rememberPendingSession(null)
    }
  } catch (e) {
    if (!silent) actionError.value = errorMessage(e)
  } finally {
    refreshing.value = false
  }
}

function startPolling() {
  stopPolling()
  if (terminal.value) return
  poller = setInterval(() => refresh(true), 5000)
}

function stopPolling() {
  if (poller) clearInterval(poller)
  poller = null
}

function ticketFor(key) {
  if (!tickets.has(key)) tickets.set(key, newRequestId())
  return tickets.get(key)
}

function clearTicket(key) {
  tickets.delete(key)
}

async function run(key, action, successMessage = '') {
  if (busy.value) return
  busy.value = true
  actionError.value = ''
  notice.value = ''
  try {
    await action(ticketFor(key))
    clearTicket(key)
    if (successMessage) notice.value = successMessage
  } catch (e) {
    actionError.value = errorMessage(e)
    const code = toTahfidzError(e).code
    if (code === 'STALE_REVISION' || code === 'INVALID_STATE' || code === 'STALE_ASSESSMENT') {
      await refresh(true)
    }
  } finally {
    busy.value = false
  }
}

function confirmPairing() {
  return run(`confirm:${session.value.revision}`, async requestId => {
    session.value = await store.api.confirmPairing({
      sessionId: session.value.sessionId,
      revision: session.value.revision,
      requestId,
    })
    notice.value = 'Persetujuan tersimpan. Menunggu pihak lain bila belum menyetujui.'
  })
}

function startSession() {
  return run(`start:${session.value.revision}`, async requestId => {
    session.value = await store.api.startSession({
      sessionId: session.value.sessionId,
      revision: session.value.revision,
      requestId,
    })
    notice.value = 'Sesi dimulai. Waktu mulai mengikuti server.'
  })
}

function cancelSession() {
  showCancel.value = false
  return run(`cancel:${session.value.revision}`, async requestId => {
    session.value = await store.api.cancelSession({
      sessionId: session.value.sessionId,
      revision: session.value.revision,
      requestId,
    })
    stopPolling()
    store.rememberPendingSession(null)
  })
}

async function issuePairing() {
  if (busy.value) return
  busy.value = true
  actionError.value = ''
  try {
    const key = `issue:${session.value.revision}`
    const result = await store.api.issuePairing({
      sessionId: session.value.sessionId,
      revision: session.value.revision,
      requestId: ticketFor(key),
    })
    clearTicket(key)
    if (!result.ok) {
      actionError.value = 'Kode sebelumnya tidak dapat ditampilkan ulang. Tekan terbitkan lagi untuk kode baru.'
      session.value = result.session
      return
    }
    issued.value = result
    session.value = result.session
  } catch (e) {
    actionError.value = errorMessage(e)
  } finally {
    busy.value = false
  }
}

function reviewPayload() {
  return session.value.ayahs.map(ayah => ({
    surah_no: ayah.surahNo,
    ayah_no: ayah.ayahNo,
    result: outcomes.value[`${ayah.surahNo}:${ayah.ayahNo}`],
  }))
}

async function submitReview() {
  if (!allOutcomesSet.value || !scoresValid.value) {
    actionError.value = !allOutcomesSet.value
      ? 'Tandai seluruh ayat sebelum mengirim review.'
      : 'Skor ujian harus bilangan bulat 0-100.'
    return
  }
  const payload = {
    sessionId: session.value.sessionId,
    revision: session.value.revision,
    outcomes: reviewPayload(),
    comment: comment.value.trim() || null,
    scores: session.value.assessmentMode === 'exam'
      ? { tajwid: Number(scores.value.tajwid), fluency: Number(scores.value.fluency), mad: Number(scores.value.mad) }
      : null,
  }
  const key = `submit:${JSON.stringify(payload)}`
  return run(key, async requestId => {
    session.value = await store.api.submitReview({ ...payload, requestId })
    notice.value = 'Review terkirim. Penyetor dapat menerima atau meminta koreksi.'
    initializeOutcomes()
  })
}

async function resolve(decision) {
  const review = session.value.review
  if (!review) return
  if (decision === 'dispute' && !disputeReason.value.trim()) {
    actionError.value = 'Tuliskan alasan koreksi.'
    return
  }
  showDispute.value = false
  const key = `resolve:${session.value.revision}:${review.assessmentId}:${decision}`
  return run(key, async requestId => {
    session.value = await store.api.resolveReview({
      sessionId: session.value.sessionId,
      revision: session.value.revision,
      assessmentId: review.assessmentId,
      decision,
      reason: decision === 'dispute' ? disputeReason.value.trim() : null,
      requestId,
    })
    disputeReason.value = ''
    notice.value = decision === 'accept'
      ? 'Review diterima dan progress diperbarui.'
      : 'Permintaan koreksi terkirim ke penyimak.'
    if (decision === 'accept') {
      store.rememberPendingSession(null)
      stopPolling()
    }
  })
}

function contractNotice() {
  return store.capabilitiesError || error.value
}
</script>

<template>
  <div>
    <TahfidzHeader title="Sesi Setoran" :subtitle="session ? `${activityLabel(session.activityType)} · ${modeLabel(session.assessmentMode)}` : 'Memuat sesi...'"
      :back="mentor ? '/monitoring-tahfidz' : '/tahfidz'" back-label="Tahfidz" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: status terakhir tetap terlihat. Konfirmasi, review, dan penerimaan memerlukan koneksi.
    </div>

    <div v-if="loading" class="h-48 rounded-2xl bg-white border border-gray-100 animate-pulse" />

    <TahfidzState v-else-if="store.capabilitiesState === 'error'"
      :variant="!online ? 'offline' : 'error'" title="Sesi tidak dapat dimuat"
      :message="contractNotice()" action-label="Coba lagi" @action="load" />

    <TahfidzState v-else-if="error"
      :variant="!online ? 'offline' : error.includes('tidak ditemukan') ? 'empty' : 'error'"
      title="Sesi tidak dapat dibuka" :message="error"
      :action-label="error.includes('tidak ditemukan') ? '' : 'Coba lagi'"
      @action="load">
      <router-link v-if="error.includes('tidak ditemukan')" to="/tahfidz/riwayat"
        class="inline-flex px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold">
        Buka riwayat
      </router-link>
    </TahfidzState>

    <template v-else-if="session">
      <section class="rounded-2xl border border-gray-100 bg-white p-5">
        <div class="flex items-start justify-between gap-3">
          <div class="min-w-0">
            <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">
              {{ isReciter ? 'Anda sebagai penyetor' : 'Anda sebagai penyimak' }}
            </p>
            <p class="text-sm font-semibold text-gray-900 mt-0.5 truncate">{{ rangeLabel }}</p>
            <p class="text-xs text-gray-500 mt-0.5">
              {{ session.ayahs.length }} ayat · {{ activityLabel(session.activityType) }} · {{ modeLabel(session.assessmentMode) }}
            </p>
          </div>
          <TahfidzStatus :status="session.status" />
        </div>

        <div class="mt-4 grid grid-cols-2 gap-3 text-xs">
          <div class="rounded-xl bg-gray-50 px-3 py-2">
            <p class="text-gray-400">Penyetor</p>
            <p class="font-semibold text-gray-800 truncate">
              {{ session.reciterName || 'Penyetor' }}<span v-if="isReciter" class="text-brand-700"> (Anda)</span>
            </p>
          </div>
          <div class="rounded-xl bg-gray-50 px-3 py-2">
            <p class="text-gray-400">Penyimak</p>
            <p class="font-semibold text-gray-800 truncate">
              {{ session.listenerName || 'Menunggu penyimak' }}<span v-if="!isReciter" class="text-brand-700"> (Anda)</span>
            </p>
          </div>
        </div>

        <div class="mt-3 flex flex-wrap gap-2 text-[11px]">
          <span class="px-2 py-1 rounded-full"
            :class="session.reciterConfirmedAt ? 'bg-emerald-50 text-emerald-700' : 'bg-gray-100 text-gray-500'">
            Penyetor {{ session.reciterConfirmedAt ? 'menyetujui' : 'belum menyetujui' }}
          </span>
          <span class="px-2 py-1 rounded-full"
            :class="session.listenerConfirmedAt ? 'bg-emerald-50 text-emerald-700' : 'bg-gray-100 text-gray-500'">
            Penyimak {{ session.listenerConfirmedAt ? 'menyetujui' : 'belum menyetujui' }}
          </span>
        </div>

        <button type="button" :disabled="refreshing" @click="refresh(false)"
          class="mt-3 text-xs font-semibold text-brand-700 hover:text-brand-900 disabled:opacity-50">
          {{ refreshing ? 'Menyegarkan...' : 'Muat ulang status' }}
        </button>
      </section>

      <div v-if="actionError" class="mt-3 rounded-xl bg-red-50 border border-red-100 px-4 py-3 text-xs text-red-700">
        {{ actionError }}
      </div>
      <div v-if="notice" class="mt-3 rounded-xl bg-emerald-50 border border-emerald-100 px-4 py-3 text-xs text-emerald-800">
        {{ notice }}
      </div>

      <!-- Reciter: pairing -->
      <template v-if="isReciter && (session.status === 'draft' || session.status === 'waiting_peer')">
        <PairingPanel v-if="issued" class="mt-4" :qr-payload="issued.qrPayload" :manual-code="issued.manualCode"
          :expires-at="issued.tokenExpiresAt" :busy="busy" @reissue="issuePairing" />
        <section v-else class="mt-4 rounded-2xl border border-brand-100 bg-brand-50/50 p-5 text-center">
          <p class="text-sm font-semibold text-brand-900">Sesi siap dipasangkan</p>
          <p class="text-xs text-brand-800/80 mt-1 max-w-sm mx-auto">
            Terbitkan QR dan kode manual, lalu minta penyimak memindainya sebelum batas waktu sesi.
          </p>
          <button type="button" :disabled="busy" @click="issuePairing"
            class="mt-3 px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-50">
            {{ busy ? 'Menerbitkan...' : 'Terbitkan QR & kode' }}
          </button>
        </section>
        <button type="button" :disabled="busy" @click="showCancel = true"
          class="mt-3 w-full py-2.5 rounded-xl border border-gray-200 text-sm text-gray-600 font-medium">
          Batalkan sesi
        </button>
      </template>

      <!-- Paired: confirmations -->
      <section v-else-if="session.status === 'paired'" class="mt-4 rounded-2xl border border-gray-100 bg-white p-5">
        <p class="text-sm font-semibold text-gray-900">Konfirmasi detail setoran</p>
        <p class="text-xs text-gray-500 mt-1">
          Periksa nama, rentang, jenis kegiatan, dan mode. Setelah sesi dimulai, detail tidak dapat diubah tanpa membatalkan sesi.
        </p>
        <div class="mt-3 rounded-xl bg-gray-50 p-3 text-xs text-gray-700 space-y-1">
          <p><span class="text-gray-400">Penyetor:</span> {{ session.reciterName || 'Penyetor' }}</p>
          <p><span class="text-gray-400">Penyimak:</span> {{ session.listenerName || 'Penyimak' }}</p>
          <p><span class="text-gray-400">Rentang:</span> {{ rangeLabel }}</p>
        </div>
        <button v-if="!myConfirmed" type="button" :disabled="busy" @click="confirmPairing"
          class="mt-3 w-full py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-50">
          {{ busy ? 'Menyimpan...' : 'Saya menyetujui detail ini' }}
        </button>
        <button v-else type="button" :disabled="busy || !bothConfirmed" @click="startSession"
          class="mt-3 w-full py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-40">
          {{ bothConfirmed ? 'Mulai sesi' : 'Menunggu persetujuan pihak lain' }}
        </button>
        <button type="button" :disabled="busy" @click="showCancel = true"
          class="mt-2 w-full py-2.5 rounded-xl border border-gray-200 text-sm text-gray-600 font-medium">
          Batalkan sesi
        </button>
      </section>

      <!-- Listener review form -->
      <template v-else-if="!isReciter && canSubmitReview">
        <section v-if="session.status === 'disputed'" class="mt-4 rounded-2xl border border-amber-200 bg-amber-50 p-4">
          <p class="text-xs font-semibold text-amber-900">Penyetor meminta koreksi</p>
          <p class="text-xs text-amber-800 mt-1">{{ session.review?.resolution?.reason || 'Periksa kembali hasil penyimakan.' }}</p>
        </section>

        <TahfidzAyahOutcomes v-model="outcomes" class="mt-4" :ayahs="session.ayahs"
          :surah-name="session.ayahs.length ? (surahName(session.ayahs[0].surahNo) || '') : ''"
          :disabled="busy" />

        <section v-if="session.assessmentMode === 'exam'" class="mt-3 rounded-2xl border border-gray-100 bg-white p-4">
          <p class="text-sm font-semibold text-gray-900">Skor ujian</p>
          <p v-if="session.rubric" class="text-[11px] text-gray-500 mt-0.5">
            Rubrik v{{ session.rubric.version }} · lulus {{ session.rubric.passingScore }} · cakupan minimal
            {{ formatPercent(session.rubric.minCoveragePct) }}
          </p>
          <div v-if="!store.canExam" class="mt-2 rounded-lg bg-amber-50 px-3 py-2 text-[11px] text-amber-800">
            Akun Anda tidak memiliki penugasan penguji aktif. Server akan menolak pengiriman skor ujian.
          </div>
          <div class="mt-3 grid grid-cols-3 gap-2">
            <label v-for="field in [['tajwid','Tajwid'],['fluency','Kefasihan'],['mad','Mad']]" :key="field[0]"
              class="block">
              <span class="text-[11px] font-medium text-gray-600">{{ field[1] }}</span>
              <input v-model.number="scores[field[0]]" type="number" min="0" max="100" step="1"
                class="mt-1 w-full rounded-xl border border-gray-200 px-2 py-2 text-sm focus:border-brand-400 outline-none" />
            </label>
          </div>
        </section>

        <section class="mt-3 rounded-2xl border border-gray-100 bg-white p-4">
          <label class="block">
            <span class="text-sm font-semibold text-gray-900">Catatan untuk penyetor (opsional)</span>
            <textarea v-model="comment" rows="3" maxlength="2000"
              class="mt-1.5 w-full rounded-xl border border-gray-200 px-3 py-2.5 text-sm focus:border-brand-400 outline-none"
              placeholder="Contoh: perhatikan panjang mad pada ayat kedua." />
          </label>
          <p class="text-[11px] text-gray-400 mt-1">{{ comment.length }}/2000</p>
        </section>

        <button type="button" :disabled="busy || !allOutcomesSet || !scoresValid" @click="submitReview"
          class="mt-3 w-full py-3 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-40">
          {{ busy ? 'Mengirim...' : 'Kirim hasil penyimakan' }}
        </button>
        <button type="button" :disabled="busy" @click="showCancel = true"
          class="mt-2 w-full py-2.5 rounded-xl border border-gray-200 text-sm text-gray-600 font-medium">
          Batalkan sesi
        </button>
      </template>

      <!-- Reciter: accept / dispute -->
      <template v-else-if="isReciter && session.status === 'reviewed'">
        <section class="mt-4 rounded-2xl border border-brand-100 bg-white p-5">
          <p class="text-sm font-semibold text-gray-900">Review dari penyimak</p>
          <p class="text-xs text-gray-500 mt-0.5">
            Dikirim {{ formatDateTime(session.review?.submittedAt) }} · versi {{ session.review?.version }}
          </p>
          <div class="mt-3 grid grid-cols-3 gap-2 text-center">
            <div class="rounded-xl bg-emerald-50 py-2">
              <p class="text-lg font-bold text-emerald-700">{{ session.review?.passedCount }}</p>
              <p class="text-[10px] text-emerald-700">Berhasil</p>
            </div>
            <div class="rounded-xl bg-amber-50 py-2">
              <p class="text-lg font-bold text-amber-700">{{ session.review?.retryCount }}</p>
              <p class="text-[10px] text-amber-700">Perlu ulang</p>
            </div>
            <div class="rounded-xl bg-gray-50 py-2">
              <p class="text-lg font-bold text-gray-600">{{ session.review?.notTestedCount }}</p>
              <p class="text-[10px] text-gray-500">Tidak diuji</p>
            </div>
          </div>
          <div v-if="session.assessmentMode === 'exam' && session.review?.scores" class="mt-3 rounded-xl bg-gray-50 p-3">
            <div class="grid grid-cols-3 gap-2 text-center text-xs">
              <div><p class="text-gray-400">Tajwid</p><p class="font-bold text-gray-800">{{ session.review.scores.tajwid }}</p></div>
              <div><p class="text-gray-400">Kefasihan</p><p class="font-bold text-gray-800">{{ session.review.scores.fluency }}</p></div>
              <div><p class="text-gray-400">Mad</p><p class="font-bold text-gray-800">{{ session.review.scores.mad }}</p></div>
            </div>
            <p class="text-center text-xs mt-2"
              :class="session.review.examPassed ? 'text-emerald-700 font-semibold' : 'text-amber-700 font-semibold'">
              Nilai {{ session.review.finalScore }} · cakupan {{ formatPercent(session.review.coveragePct) }} ·
              {{ session.review.examPassed ? 'Lulus' : 'Belum lulus' }}
            </p>
          </div>
          <p v-if="session.review?.comment" class="mt-3 text-sm text-gray-700 whitespace-pre-line">
            {{ session.review.comment }}
          </p>
          <ul class="mt-3 max-h-52 overflow-y-auto divide-y divide-gray-50 text-xs">
            <li v-for="row in session.review?.outcomes" :key="`${row.surahNo}:${row.ayahNo}`"
              class="py-1.5 flex items-center justify-between">
              <span class="text-gray-600">Ayat {{ row.ayahNo }}</span>
              <span :class="row.result === 'passed' ? 'text-emerald-700' : row.result === 'retry' ? 'text-amber-700' : 'text-gray-400'">
                {{ outcomeLabel(row.result) }}
              </span>
            </li>
          </ul>
        </section>

        <div class="mt-3 grid grid-cols-2 gap-2">
          <button type="button" :disabled="busy" @click="resolve('accept')"
            class="py-3 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-50">
            {{ busy ? 'Memproses...' : 'Terima hasil' }}
          </button>
          <button type="button" :disabled="busy" @click="showDispute = true"
            class="py-3 rounded-xl border border-amber-300 text-amber-800 text-sm font-semibold disabled:opacity-50">
            Minta koreksi
          </button>
        </div>
        <p class="mt-2 text-[11px] text-gray-400 text-center">
          Progress bertambah setelah hasil diterima. Anda tidak dapat mengubah skor atau hasil ayat.
        </p>
      </template>

      <!-- Waiting / completed / terminal -->
      <template v-else>
        <section class="mt-4 rounded-2xl border border-gray-100 bg-white p-5">
          <template v-if="session.status === 'in_progress'">
            <p class="text-sm font-semibold text-gray-900">Sesi sedang berlangsung</p>
            <p class="text-xs text-gray-500 mt-1">
              {{ isReciter ? 'Penyimak sedang mengisi hasil. Halaman akan diperbarui otomatis.' : 'Lanjutkan pengisian hasil penyimakan.' }}
            </p>
          </template>
          <template v-else-if="session.status === 'reviewed'">
            <p class="text-sm font-semibold text-gray-900">Menunggu persetujuan penyetor</p>
            <p class="text-xs text-gray-500 mt-1">Hasil sudah dikirim dan belum menambah progress sampai diterima.</p>
          </template>
          <template v-else-if="session.status === 'disputed'">
            <p class="text-sm font-semibold text-gray-900">Menunggu revisi penyimak</p>
            <p class="text-xs text-gray-500 mt-1">{{ session.review?.resolution?.reason || 'Penyetor meminta koreksi.' }}</p>
          </template>
          <template v-else-if="session.status === 'completed'">
            <div class="flex items-center gap-3">
              <span class="w-10 h-10 rounded-full bg-emerald-50 text-emerald-700 flex items-center justify-center">
                <svg class="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
                  <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M5 13l4 4L19 7" />
                </svg>
              </span>
              <div>
                <p class="text-sm font-semibold text-gray-900">Setoran selesai</p>
                <p class="text-xs text-gray-500">
                  {{ formatDateTime(session.completedAt) }} · durasi {{ formatDuration(session.durationSeconds) }}
                </p>
              </div>
            </div>
            <div class="mt-4 grid grid-cols-3 gap-2 text-center">
              <div class="rounded-xl bg-emerald-50 py-2">
                <p class="text-lg font-bold text-emerald-700">{{ session.review?.passedCount }}</p>
                <p class="text-[10px] text-emerald-700">Berhasil</p>
              </div>
              <div class="rounded-xl bg-amber-50 py-2">
                <p class="text-lg font-bold text-amber-700">{{ session.review?.retryCount }}</p>
                <p class="text-[10px] text-amber-700">Perlu ulang</p>
              </div>
              <div class="rounded-xl bg-gray-50 py-2">
                <p class="text-lg font-bold text-gray-600">{{ session.review?.testedCount }}</p>
                <p class="text-[10px] text-gray-500">Ayat diuji</p>
              </div>
            </div>
            <p v-if="isReciter && session.review?.passedCount" class="mt-3 text-xs text-gray-600">
              {{ formatNumber(session.review.passedCount) }} ayat berhasil menambah bukti progress target.
            </p>
            <p v-if="session.voidedAt" class="mt-3 rounded-xl bg-amber-50 px-3 py-2 text-xs text-amber-800">
              Sesi dibatalkan petugas pada {{ formatDateTime(session.voidedAt) }}. Bukti ini tidak dihitung dalam progress,
              tetapi tetap tercatat di riwayat.
            </p>
            <p v-if="session.review?.comment" class="mt-3 text-sm text-gray-700 whitespace-pre-line">
              {{ session.review.comment }}
            </p>
            <div class="mt-4 flex gap-2">
              <router-link v-if="isReciter && session.targetId" :to="`/tahfidz/target/${session.targetId}`"
                class="flex-1 py-2.5 rounded-xl bg-brand-700 text-white text-xs font-semibold text-center">
                Lihat target
              </router-link>
              <router-link to="/tahfidz/riwayat"
                class="flex-1 py-2.5 rounded-xl border border-gray-200 text-xs font-semibold text-gray-700 text-center">
                Riwayat
              </router-link>
            </div>
          </template>
          <template v-else-if="session.status === 'cancelled'">
            <p class="text-sm font-semibold text-gray-900">Sesi dibatalkan</p>
            <p class="text-xs text-gray-500 mt-1">Tidak ada progress yang dicatat. Anda dapat membuat setoran baru.</p>
            <router-link to="/tahfidz/setor"
              class="inline-flex mt-3 px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold">
              Setoran baru
            </router-link>
          </template>
          <template v-else-if="session.status === 'expired'">
            <p class="text-sm font-semibold text-gray-900">Sesi kedaluwarsa</p>
            <p class="text-xs text-gray-500 mt-1">Penyimak belum bergabung sebelum batas waktu. Buat sesi baru dengan kode segar.</p>
            <router-link to="/tahfidz/setor"
              class="inline-flex mt-3 px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold">
              Setoran baru
            </router-link>
          </template>
          <template v-else-if="session.status === 'voided'">
            <p class="text-sm font-semibold text-gray-900">Sesi dibatalkan petugas</p>
            <p class="text-xs text-gray-500 mt-1">
              Bukti sesi ini tidak dihitung dalam progress. Riwayat tetap tercatat.
              {{ session.voidedAt ? `Dibatalkan ${formatDateTime(session.voidedAt)}.` : '' }}
            </p>
          </template>
          <template v-else>
            <p class="text-sm font-semibold text-gray-900">{{ statusLabel(session.status) }}</p>
            <p class="text-xs text-gray-500 mt-1">Muat ulang untuk melihat status terbaru.</p>
          </template>
        </section>
      </template>

      <!-- Timeline -->
      <section v-if="timeline.length" class="mt-4 rounded-2xl border border-gray-100 bg-white p-4">
        <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Jejak waktu</p>
        <ol class="mt-2 space-y-2">
          <li v-for="item in timeline" :key="item.label" class="flex items-center gap-3 text-xs">
            <span class="w-1.5 h-1.5 rounded-full bg-brand-500 shrink-0" />
            <span class="text-gray-600 flex-1">{{ item.label }}</span>
            <span class="text-gray-400">{{ formatDateTime(item.at) }}</span>
          </li>
        </ol>
      </section>

      <section v-if="session.assessmentMode === 'exam' && session.rubric" class="mt-3 rounded-xl bg-gray-50 px-4 py-3 text-[11px] text-gray-500">
        Rubrik v{{ session.rubric.version }} · ambang lulus {{ session.rubric.passingScore }} · cakupan minimal
        {{ formatPercent(session.rubric.minCoveragePct) }} · bobot {{ session.rubric.tajwidWeight }}:{{ session.rubric.fluencyWeight }}:{{ session.rubric.madWeight }}
      </section>
    </template>

    <Teleport to="body">
      <div v-if="showDispute" class="fixed inset-0 z-[999] bg-black/40 flex items-end sm:items-center justify-center p-4"
        @click.self="showDispute = false">
        <div class="bg-white rounded-2xl p-6 w-full max-w-sm shadow-2xl animate-slide-up">
          <h3 class="text-lg font-bold text-gray-900">Minta koreksi</h3>
          <p class="text-sm text-gray-500 mt-1">Tuliskan bagian yang perlu diperiksa ulang. Alasan tersimpan di riwayat.</p>
          <textarea v-model="disputeReason" rows="4" maxlength="2000"
            class="mt-3 w-full rounded-xl border border-gray-200 px-3 py-2.5 text-sm focus:border-brand-400 outline-none"
            placeholder="Contoh: ayat 3 seharusnya perlu ulang." />
          <div class="mt-4 flex gap-3">
            <button type="button" class="flex-1 py-3 rounded-xl border border-gray-200 text-sm font-medium"
              @click="showDispute = false">Batal</button>
            <button type="button" :disabled="busy || !disputeReason.trim()"
              class="flex-1 py-3 rounded-xl bg-amber-600 text-white text-sm font-semibold disabled:opacity-50"
              @click="resolve('dispute')">Kirim</button>
          </div>
        </div>
      </div>

      <div v-if="showCancel" class="fixed inset-0 z-[999] bg-black/40 flex items-end sm:items-center justify-center p-4"
        @click.self="showCancel = false">
        <div class="bg-white rounded-2xl p-6 w-full max-w-sm shadow-2xl animate-slide-up">
          <h3 class="text-lg font-bold text-gray-900">Batalkan sesi?</h3>
          <p class="text-sm text-gray-500 mt-1">Sesi yang dibatalkan tidak menambah progress. Tindakan ini tercatat.</p>
          <div class="mt-5 flex gap-3">
            <button type="button" class="flex-1 py-3 rounded-xl border border-gray-200 text-sm font-medium"
              @click="showCancel = false">Kembali</button>
            <button type="button" :disabled="busy" class="flex-1 py-3 rounded-xl bg-red-600 text-white text-sm font-semibold disabled:opacity-50"
              @click="cancelSession">Batalkan</button>
          </div>
        </div>
      </div>
    </Teleport>
  </div>
</template>
