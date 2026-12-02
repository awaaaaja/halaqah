<script setup>
import { onBeforeUnmount, onMounted, ref } from 'vue'
import { tahfidzApi as api } from '@/lib/tahfidz/api'
import { errorMessage } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'

const data = ref(null)
const config = ref(null)
const audit = ref([])
const busy = ref(false)
const error = ref('')
const rubric = ref({})
let alive = true
const flagLabels = {
  enabled: 'Aktifkan Tahfidz', pairing_enabled: 'Aktifkan pairing', exam_enabled: 'Aktifkan ujian',
  pilot_only: 'Batasi ke grup pilot', mentor_exam_assignment_enabled: 'Izinkan Murabbi mengatur penguji',
}
const criteria = { tajwid: 'Bobot tajwid', fluency: 'Bobot kefasihan', mad: 'Bobot mad', passing: 'Ambang lulus', coverage: 'Cakupan minimum (%)' }
const date = new Intl.DateTimeFormat('id-ID', { dateStyle:'medium',timeStyle:'short',timeZone:'Asia/Jakarta' })
const tickets = new Map()
const ticket = (key) => {
  if (!tickets.has(key)) tickets.set(key,newRequestId())
  return tickets.get(key)
}

async function refresh(more = false) {
  const page = await api.getAdminSettings(more ? data.value?.next_cursor : null)
  if (!alive) return
  data.value = page
  audit.value = more ? [...audit.value,...page.audit] : page.audit
  if (!more) {
    config.value = { ...page.config, pilot_ids: [...page.config.pilot_ids] }
    const base = page.config.rubric
    rubric.value = { tajwid:base?.tajwid_weight ?? 1,fluency:base?.fluency_weight ?? 1,mad:base?.mad_weight ?? 1,
      passing:base?.passing_score ?? 75,coverage:base?.min_coverage_pct ?? 100 }
  }
}

async function run(action) {
  if (busy.value) return
  busy.value = true
  error.value = ''
  try { await action() } catch (cause) { if (alive) error.value = errorMessage(cause) }
  finally { if (alive) busy.value = false }
}

async function save() {
  if (!config.value || !window.confirm('Terapkan konfigurasi dan grup pilot Tahfidz?')) return
  await run(async () => {
    const key = JSON.stringify(config.value)
    await api.setConfig(config.value,ticket(key))
    tickets.delete(key)
    await refresh()
  })
}

async function publish() {
  if (!window.confirm('Simpan versi rubrik baru untuk sesi ujian berikutnya?')) return
  await run(async () => {
    const key = JSON.stringify(rubric.value)
    await api.createRubric(rubric.value,ticket(key))
    tickets.delete(key)
    await refresh()
  })
}
onMounted(() => run(() => refresh()))
onBeforeUnmount(() => { alive = false; tickets.clear() })
</script>

<template>
  <main class="mx-auto max-w-3xl space-y-4 p-4">
    <RouterLink to="/monitoring-tahfidz" class="text-brand-700">Kembali ke Monitoring Tahfidz</RouterLink>
    <h1 class="text-2xl font-bold">Pengaturan Tahfidz</h1>
    <p v-if="error" role="alert" class="rounded-lg bg-red-50 p-3 text-red-800">{{ error }}</p>
    <button type="button" :disabled="busy" class="rounded border px-3 py-2" @click="run(() => refresh())">Muat ulang</button>
    <form v-if="config" class="space-y-3 rounded-xl border bg-white p-4" @submit.prevent="save">
      <h2 class="font-bold">Akses dan pilot</h2>
      <label v-for="(label,key) in flagLabels" :key="key" class="block py-1">
        <input v-model="config[key]" type="checkbox" :disabled="busy" /> {{ label }}
      </label>
      <fieldset :disabled="busy" class="space-y-1"><legend class="font-semibold">Grup pilot</legend>
        <label v-for="group in data.groups" :key="group.id" class="block">
          <input v-model="config.pilot_ids" :value="group.id" type="checkbox" /> {{ group.name }}
        </label>
      </fieldset>
      <button :disabled="busy" class="rounded-lg bg-brand-700 px-4 py-2 text-white">Simpan konfigurasi</button>
    </form>
    <form v-if="config" class="space-y-3 rounded-xl border bg-white p-4" @submit.prevent="publish">
      <h2 class="font-bold">Rubrik ujian</h2>
      <p v-if="config.rubric" class="text-sm">Versi aktif {{ config.rubric.version }}</p>
      <div class="grid gap-2 sm:grid-cols-2">
        <label v-for="(label,key) in criteria" :key="key">{{ label }}
          <input v-model.number="rubric[key]" required type="number" min="0" max="100" step="any" class="block w-full rounded border p-2" />
        </label>
      </div>
      <button :disabled="busy" class="rounded-lg border px-4 py-2">Terbitkan versi baru</button>
    </form>
    <section v-if="data" class="space-y-2 rounded-xl border bg-white p-4">
      <h2 class="font-bold">Audit Tahfidz</h2>
      <p v-if="!audit.length">Belum ada tindakan audit.</p>
      <article v-for="row in audit" :key="row.id" class="border-b py-2">
        <p>{{ { config:'Perubahan konfigurasi',void:'Bukti dibatalkan',replacement:'Sesi pengganti',participant_erasure:'Penghapusan peserta' }[row.action] || row.action }} · {{ date.format(new Date(row.created_at)) }} WIB</p>
        <p v-if="row.reason" class="whitespace-pre-wrap text-sm">{{ row.reason }}</p>
        <p v-if="row.change_data?.after" class="text-sm">
          Tahfidz {{ row.change_data.after.enabled ? 'aktif' : 'nonaktif' }} · {{ row.change_data.after.pilot_ids.length }} grup pilot
        </p>
      </article>
      <button v-if="data.next_cursor" :disabled="busy" class="rounded border px-3 py-2" @click="run(() => refresh(true))">Muat audit berikutnya</button>
    </section>
  </main>
</template>
