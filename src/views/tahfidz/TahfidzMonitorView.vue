<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue'
import { useAuthStore } from '@/stores/authStore'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { tahfidzApi as api } from '@/lib/tahfidz/api'
import { errorMessage } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import { statusLabel } from '@/lib/tahfidz/format'
import { tahfidzReportHeadings as headings, tahfidzReportRows } from '@/lib/tahfidz/report'

const auth = useAuthStore()
const store = useTahfidzStore()
const operator = computed(() => auth.profile?.role === 'super_admin')
const filters = ref({ group: '', from: '', until: '', mode: '', activity: '' })
const view = ref('members')
const subject = ref(null)
const session = ref(null)
const data = ref(null)
const analytics = ref(null)
const items = ref([])
const error = ref('')
const loading = ref(false)
const note = ref('')
const visible = ref(false)
let generation = 0
let timer = null
let applied = null
const wib = new Intl.DateTimeFormat('id-ID', { dateStyle: 'medium', timeStyle: 'short', timeZone: 'Asia/Jakarta' })

function query(after = null) {
  return {
    group: filters.value.group || null, from: filters.value.from || null, until: filters.value.until || null,
    mode: filters.value.mode || null, activity: filters.value.activity || null,
    subject: subject.value, session: session.value, view: view.value, after,
  }
}

async function load(more = false) {
  if (more && (!data.value?.next_cursor || loading.value)) return
  const current = ++generation
  const after = more ? data.value.next_cursor : null
  const requested = more ? { ...applied, after } : query()
  loading.value = true
  error.value = ''
  if (!more) { data.value = null; items.value = [] }
  try {
    const page = await api.monitor(requested)
    if (current !== generation) return
    data.value = page
    if (!more) applied = requested
    items.value = more ? [...items.value, ...page.items] : page.items
  } catch (cause) {
    if (current !== generation) return
    data.value = null
    items.value = []
    error.value = errorMessage(cause)
  } finally {
    if (current === generation) loading.value = false
  }
}

function select(nextView, nextSubject = null, nextSession = null) {
  view.value = nextView; subject.value = nextSubject; session.value = nextSession
  note.value = ''; visible.value = false
  void load()
}

async function loadAnalytics() {
  try {
    analytics.value = await api.analytics()
  } catch {
    // The page-level monitor request owns the visible error; analytics is an additive overview.
  }
}

function drill(group) {
  filters.value.group = group || ''
  select('members')
}

function openPending(row) {
  if (operator.value) filters.value.group = row.group_id
  select('sessions', null, row.id)
}

async function change(action) {
  if (loading.value) return
  loading.value = true
  error.value = ''
  try { await action(); await load() }
  catch (cause) { error.value = errorMessage(cause) }
  finally { loading.value = false }
}

async function saveNote() {
  const body = note.value.trim()
  if (!subject.value || !body) return
  await change(async () => {
    await api.saveMentorNote(subject.value, body, visible.value, newRequestId())
    note.value = ''; visible.value = false
  })
}

async function updateExaminer(row) {
  if (!row.group_id) return
  await change(() => api.setExaminer(row.id, row.group_id, !row.is_examiner, newRequestId()))
}

async function voidEvidence(row) {
  const reason = window.prompt('Alasan pembatalan bukti (wajib)')?.trim()
  if (!reason || !window.confirm('Batalkan bukti dan hitung ulang progres anggota?')) return
  await change(() => api.voidEvidence(row, reason, newRequestId()))
}

async function exportReport(type) {
  if (loading.value) return
  loading.value = true
  error.value = ''
  const scope = { ...applied }
  try {
    const result = await api.report(scope)
    const title = 'Laporan Tahfidz'
    const rows = tahfidzReportRows(result.items)
    const group = data.value?.groups.find(row => row.id === scope.group)?.name || 'Semua kelompok'
    const filter = `${group} · ${scope.from || 'Semua awal'} – ${scope.until || 'Semua akhir'} WIB · ${scope.mode || 'Semua mode'} · ${scope.activity || 'Semua aktivitas'}`
    const summary = `${result.summary.completed_sessions} sesi sah · ${result.summary.tested_ayahs} pengujian ayat`
    if (type === 'xlsx') {
      const xlsx = await import('xlsx')
      if (!alive) return
      const book = xlsx.utils.book_new()
      xlsx.utils.book_append_sheet(book, xlsx.utils.aoa_to_sheet([headings, ...rows]), 'Sesi')
      xlsx.utils.book_append_sheet(book, xlsx.utils.aoa_to_sheet([[title], [filter], [summary]]), 'Filter')
      xlsx.writeFile(book, 'laporan-tahfidz.xlsx')
    } else {
      const [{ default: Pdf }, { default: autoTable }] = await Promise.all([import('jspdf'), import('jspdf-autotable')])
      if (!alive) return
      const pdf = new Pdf({ orientation: 'landscape' })
      pdf.text(title, 14, 16)
      pdf.setFontSize(9)
      pdf.text(pdf.splitTextToSize(`${filter}\n${summary}`, 260), 14, 23)
      autoTable(pdf, { startY: 38, head: [headings], body: rows })
      pdf.save('laporan-tahfidz.pdf')
    }
  } catch (cause) { if (alive) error.value = errorMessage(cause) }
  finally { if (alive) loading.value = false }
}

onMounted(async () => {
  if (!operator.value) void store.ensureCapabilities().catch(() => {})
  await Promise.all([load(), loadAnalytics()])
  timer = setInterval(async () => {
    if (document.hidden || loading.value || !data.value || subject.value || session.value) return
    const active = generation
    try {
      const summary = await api.monitor({ ...applied, limit: 1 })
      if (data.value && generation === active && !loading.value) data.value = { ...data.value, summary: summary.summary }
    } catch {
      if (generation === active) void load()
    }
    await loadAnalytics()
  }, 30000)
})
let alive = true
onBeforeUnmount(() => { alive = false; generation++; clearInterval(timer) })
</script>

<template>
  <main class="mx-auto max-w-4xl space-y-4 p-4">
    <header class="flex flex-wrap items-center justify-between gap-2">
      <div><h1 class="text-2xl font-bold">Monitoring Tahfidz</h1><p class="text-sm text-gray-600">{{ operator ? 'Semua kelompok' : 'Kelompok binaan' }}</p></div>
      <RouterLink v-if="store.canPair && !operator" to="/tahfidz/simak" class="rounded-lg bg-brand-700 px-4 py-3 text-white">Simak setoran</RouterLink>
      <RouterLink v-if="operator" to="/monitoring-tahfidz/pengaturan" class="rounded-lg bg-brand-700 px-4 py-3 text-white">Pengaturan Tahfidz</RouterLink>
    </header>
    <p v-if="error" role="alert" class="rounded-lg bg-red-50 p-3 text-red-800">{{ error }}</p>
    <section v-if="operator && analytics" class="space-y-2">
      <div class="flex flex-wrap items-center justify-between gap-2">
        <h2 class="text-lg font-bold">Ringkasan global</h2>
        <button v-if="filters.group" type="button" class="rounded border px-3 py-2" @click="drill(null)">Semua kelompok</button>
      </div>
      <div class="grid gap-2 sm:grid-cols-2 lg:grid-cols-3">
        <button v-for="group in analytics.groups" :key="group.id" type="button"
          class="rounded-xl border bg-white p-3 text-left" :aria-pressed="filters.group === group.id"
          @click="drill(group.id)">
          <strong class="block">{{ group.name }}</strong>
          <span class="block text-sm">{{ group.members }} anggota · {{ group.completed_sessions }} sesi sah</span>
          <span class="block text-sm">{{ group.tested_ayahs }} ayat diuji · {{ group.pending_review }} menunggu · {{ group.disputed }} koreksi</span>
        </button>
      </div>
    </section>
    <section v-if="analytics?.pending?.length" class="rounded-xl border bg-white p-4">
      <h2 class="font-bold">Menunggu tindakan</h2>
      <button v-for="row in analytics.pending" :key="row.id" type="button"
        class="block w-full border-b py-2 text-left" @click="openPending(row)">
        <span class="font-semibold">{{ row.member_name }}</span> · {{ statusLabel(row.status) }}
        <span class="block text-sm text-gray-600">{{ wib.format(new Date(row.created_at)) }} WIB · {{ row.group_name }}</span>
      </button>
    </section>
    <form class="grid gap-3 rounded-xl bg-white p-4 sm:grid-cols-3" @submit.prevent="select(view)">
      <label v-if="operator">Kelompok
        <select v-model="filters.group" class="w-full rounded border p-2"><option value="">Semua kelompok</option>
          <option v-for="group in data?.groups || []" :key="group.id" :value="group.id">{{ group.name }}</option>
        </select>
      </label>
      <label>Dari (WIB)<input v-model="filters.from" type="date" class="w-full rounded border p-2" /></label>
      <label>Sampai (WIB)<input v-model="filters.until" type="date" class="w-full rounded border p-2" /></label>
      <label>Mode<select v-model="filters.mode" class="w-full rounded border p-2"><option value="">Semua mode</option><option value="listening">Penyimakan</option><option value="exam">Ujian</option></select></label>
      <label>Aktivitas<select v-model="filters.activity" class="w-full rounded border p-2"><option value="">Semua aktivitas</option><option value="ziyadah">Ziyadah</option><option value="murajaah">Muraja’ah</option><option value="ikhtibar">Ikhtibar</option></select></label>
      <button class="rounded-lg border px-3 py-2" :disabled="loading">Terapkan filter</button>
    </form>
    <div v-if="data" class="grid grid-cols-2 gap-2 sm:grid-cols-5" aria-live="polite">
      <div v-for="([key,label]) in [['members','Anggota'],['completed_sessions','Sesi sah'],['tested_ayahs','Ayat diuji'],['pending_review','Menunggu keputusan'],['disputed','Perlu koreksi']]" :key="key" class="rounded-xl border bg-white p-3">
        <strong class="block text-lg">{{ data.summary[key] }}</strong><span class="text-sm">{{ label }}</span>
      </div>
    </div>
    <div class="flex flex-wrap gap-3">
      <button type="button" class="rounded-lg border px-3 py-2" :aria-pressed="view === 'members'" @click="select('members')">Anggota</button>
      <button type="button" class="rounded-lg border px-3 py-2" :aria-pressed="view === 'sessions'" @click="select('sessions')">Sesi</button>
      <button v-if="subject && view === 'members'" type="button" class="rounded-lg border px-3 py-2" @click="select('sessions', subject)">Sesi anggota ini</button>
      <button v-if="operator && data && !subject && !session" type="button" :disabled="loading" class="rounded-lg border px-3 py-2" @click="exportReport('pdf')">Unduh PDF</button>
      <button v-if="operator && data && !subject && !session" type="button" :disabled="loading" class="rounded-lg border px-3 py-2" @click="exportReport('xlsx')">Unduh XLSX</button>
    </div>
    <p v-if="loading" role="status">Memuat monitoring…</p>
    <p v-else-if="data && !items.length">Tidak ada data pada cakupan ini.</p>
    <div v-for="row in items" :key="row.id" class="rounded-xl border bg-white p-4">
      <template v-if="view === 'members'">
        <button type="button" class="font-semibold text-brand-800" @click="select('members', row.id)">{{ row.name }}</button>
        <p class="text-sm">{{ row.verified_ayahs }} ayat terverifikasi <span v-if="row.target_juz">· Juz {{ row.target_juz.join(', ') }}</span></p>
        <p v-if="row.target">Target {{ row.target.progress.verified_ayahs }} / {{ row.target.progress.total_ayahs }} ayat terverifikasi</p>
        <button v-if="subject && data?.can_assign && row.group_id" type="button" class="mt-2 rounded border px-3 py-2" :disabled="loading" @click="updateExaminer(row)">
          {{ row.is_examiner ? 'Cabut penugasan penguji' : 'Tugaskan sebagai penguji' }}
        </button>
      </template>
      <template v-else>
        <button type="button" class="font-semibold text-brand-800" @click="select('sessions', subject, row.id)">{{ row.member_name }} · {{ statusLabel(row.status) }}</button>
        <p class="text-sm">{{ wib.format(new Date(row.created_at)) }} WIB · {{ row.tested_ayahs ?? '–' }} ayat diuji</p>
        <p v-if="row.peer_name" class="text-sm">Penyimak {{ row.peer_name }}</p>
        <p v-if="row.range" class="text-sm">Surah {{ row.range.surah }} ayat {{ row.range.start }}–{{ row.range.end }}</p>
        <p v-if="row.score != null" class="text-sm">Nilai {{ row.score }} · Cakupan {{ row.coverage_pct }}%</p>
        <button v-if="operator && session && row.is_valid_evidence" type="button" :disabled="loading" class="mt-2 rounded border border-red-300 px-3 py-2 text-red-800" @click="voidEvidence(row)">Batalkan bukti</button>
      </template>
    </div>
    <button v-if="data?.next_cursor" :disabled="loading" class="rounded-lg border px-3 py-2" @click="load(true)">Muat berikutnya</button>
    <section v-if="subject && view === 'members' && data" class="rounded-xl border bg-white p-4">
      <h2 class="font-bold">Catatan Tahfidz</h2>
      <p v-for="row in data.notes" :key="row.id" class="whitespace-pre-wrap py-2 text-sm">{{ row.body }} <span v-if="row.visible_to_member" class="text-gray-500">· terlihat anggota</span></p>
      <form class="mt-2 space-y-2" @submit.prevent="saveNote">
        <label class="block">Catatan baru<textarea v-model="note" maxlength="2000" class="block w-full rounded border p-2" /></label>
        <label class="block"><input v-model="visible" type="checkbox" /> Tampilkan kepada anggota</label>
        <button :disabled="loading || !note.trim()" class="rounded-lg bg-brand-700 px-3 py-2 text-white">Simpan catatan</button>
      </form>
    </section>
  </main>
</template>
