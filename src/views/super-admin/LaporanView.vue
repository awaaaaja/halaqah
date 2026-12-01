<script setup>
import { ref, onMounted, computed } from 'vue'
import { supabase } from '@/lib/supabase'
import { useAppStore } from '@/stores/appStore'
import * as XLSX from 'xlsx'
import jsPDF from 'jspdf'
import autoTable from 'jspdf-autotable'

const appStore = useAppStore()

const groups = ref([])
const filteredData = ref([])
const loading = ref(true)
const loadError = ref('')
const appliedRange = ref(null)
let reportRevision = 0
const pageSize = 200
const reportLimit = 5000

const dateStart = ref(new Date(Date.now() - 30 * 86400000).toISOString().split('T')[0])
const dateEnd = ref(new Date().toISOString().split('T')[0])
const filterGroup = ref('')
const filterStatus = ref('')

const summary = computed(() => {
  const d = filteredData.value
  const totalHadir = d.reduce((s, i) => s + i.hadir, 0)
  const totalIzin = d.reduce((s, i) => s + i.izin, 0)
  const totalAlpa = d.reduce((s, i) => s + i.alpa, 0)
  const grand = totalHadir + totalIzin + totalAlpa
  return { totalSesi: d.length, totalHadir, totalIzin, totalAlpa, grand, rate: grand ? Math.round(totalHadir / grand * 100) : 0 }
})

async function readReportPages(query) {
  const rows = []
  for (let start = 0; ; start += pageSize) {
    const { data, error } = await query().range(start, start + pageSize - 1)
    if (error) throw error
    rows.push(...data)
    if (rows.length > reportLimit) throw new Error('Pilih rentang tanggal yang lebih sempit.')
    if (data.length < pageSize) return rows
  }
}

async function loadData() {
  const range = {
    from: dateStart.value, until: dateEnd.value,
    group: filterGroup.value, status: filterStatus.value,
  }
  if (!range.from || !range.until || range.from > range.until) {
    appStore.showToast('Pilih rentang tanggal yang valid', 'warning')
    return
  }
  const revision = ++reportRevision
  loading.value = true
  loadError.value = ''
  try {
    const [groupRows, sessions] = await Promise.all([
      readReportPages(() => supabase.from('groups').select('id,nama_kelompok').order('nama_kelompok').order('id')),
      readReportPages(() => {
        let query = supabase.from('sessions')
          .select('id,tanggal,judul_materi,groups!inner(nama_kelompok),profiles!sessions_created_by_fkey(nama)')
          .gte('tanggal', range.from).lte('tanggal', range.until)
        if (range.group) query = query.eq('group_id', range.group)
        return query.order('tanggal', { ascending: false }).order('id')
      }),
    ])
    const attMap = {}
    let attendanceCount = 0
    for (let start = 0; start < sessions.length; start += 100) {
      if (revision !== reportRevision) return
      const ids = sessions.slice(start, start + 100).map(session => session.id)
      const rows = await readReportPages(() => {
        let query = supabase.from('attendances')
          .select('session_id,user_id,status,waktu_absen,profiles!attendances_user_id_fkey(nama,nim)')
          .in('session_id', ids)
        if (range.status) query = query.eq('status', range.status)
        return query.order('session_id').order('user_id')
      })
      attendanceCount += rows.length
      if (attendanceCount > reportLimit) throw new Error('Pilih rentang tanggal yang lebih sempit.')
      for (const row of rows) (attMap[row.session_id] ??= []).push(row)
    }
    if (revision !== reportRevision) return
    groups.value = groupRows
    const report = summarizeSessions(
      range.status ? sessions.filter(session => attMap[session.id]?.length) : sessions,
      attMap,
    )
    if (report.reduce((count, session) => count + Math.max(1, session.total), 0) > reportLimit) {
      throw new Error('Pilih rentang tanggal yang lebih sempit.')
    }
    appliedRange.value = range
    filteredData.value = report
  } catch (error) {
    if (revision !== reportRevision) return
    filteredData.value = []
    appliedRange.value = null
    loadError.value = error.message || 'Laporan belum dapat dimuat.'
  } finally {
    if (revision === reportRevision) loading.value = false
  }
}

function summarizeSessions(sessions, attMap) {
  return sessions.map(s => {
    const list = attMap[s.id] || []
    const hadir = list.filter(a => a.status === 'hadir').length
    const izin = list.filter(a => a.status === 'izin').length
    const alpa = list.filter(a => a.status === 'alpa').length
    return {
      id: s.id,
      tanggal: s.tanggal,
      judul_materi: s.judul_materi || '-',
      nama_kelompok: s.groups?.nama_kelompok || '-',
      murabbi: s.profiles?.nama || '-',
      hadir, izin, alpa, total: list.length,
      anggota: list.map(a => ({
        nama: a.profiles?.nama || '-',
        nim: a.profiles?.nim || '-',
        status: a.status,
        waktu: a.waktu_absen
      }))
    }
  })

}

function attendanceTime(value) {
  if (!value) return null
  const date = new Date(value)
  if (!Number.isFinite(date.getTime())) return null
  // Preserve the local clock fields when encoding a timezone-free report cell.
  return new Date(Date.UTC(date.getFullYear(), date.getMonth(), date.getDate(),
    date.getHours(), date.getMinutes(), date.getSeconds(), date.getMilliseconds()))
}

function exportExcel() {
  const rows = filteredData.value.flatMap(s => {
    if (s.anggota.length === 0) {
      return [{ Tanggal: s.tanggal, Kelompok: s.nama_kelompok, Materi: s.judul_materi, Murabbi: s.murabbi, Nama: '-', NIM: '-', Status: '-', Waktu: '-' }]
    }
    return s.anggota.map(a => {
      const time = attendanceTime(a.waktu)
      return {
        Tanggal: s.tanggal,
        Kelompok: s.nama_kelompok,
        Materi: s.judul_materi,
        Murabbi: s.murabbi,
        Nama: a.nama,
        NIM: a.nim,
        Status: a.status,
        Waktu: time ? (time.getTime() - Date.UTC(1899, 11, 30)) / 86400000 : '-'
      }
    })
  })

  const ws = XLSX.utils.json_to_sheet(rows)
  for (const [index, row] of rows.entries()) {
    if (typeof row.Waktu === 'number') ws[`H${index + 2}`].z = 'yyyy-mm-dd hh:mm:ss'
  }
  const wb = XLSX.utils.book_new()
  XLSX.utils.book_append_sheet(wb, ws, 'Laporan Absensi')
  XLSX.writeFile(wb, `Laporan_Absensi_${appliedRange.value.from}_${appliedRange.value.until}.xlsx`)
  appStore.showToast('Excel diunduh')
}

function exportPdf() {
  const doc = new jsPDF('l', 'mm', 'a4')
  doc.setFontSize(14)
  doc.text('Laporan Absensi Liqa', 14, 20)
  doc.setFontSize(10)
  doc.text(`Periode: ${appliedRange.value.from} s/d ${appliedRange.value.until}`, 14, 28)

  const rows = filteredData.value.flatMap(s =>
    s.anggota.length === 0
      ? [[s.tanggal, s.nama_kelompok, s.judul_materi, s.murabbi, '-', '-', '-', '-']]
      : s.anggota.map(a => {
        const time = attendanceTime(a.waktu)
        return [s.tanggal, s.nama_kelompok, s.judul_materi, s.murabbi, a.nama, a.nim, a.status,
          time ? time.toISOString().slice(0, 19).replace('T', ' ') : '-']
      })
  )

  autoTable(doc, {
    startY: 34,
    head: [['Tanggal', 'Kelompok', 'Materi', 'Murabbi', 'Nama', 'NIM', 'Status', 'Waktu']],
    body: rows,
    styles: { fontSize: 7 },
    headStyles: { fillColor: [4, 120, 87], textColor: 255 }
  })

  doc.save(`Laporan_Absensi_${appliedRange.value.from}_${appliedRange.value.until}.pdf`)
  appStore.showToast('PDF diunduh')
}

onMounted(loadData)
</script>

<template>
  <div>
    <div class="flex items-center justify-between mb-4">
      <div>
        <h1 class="text-xl font-bold text-emerald-900">Laporan</h1>
        <p class="text-sm text-gray-500">Rekap kehadiran liqa</p>
      </div>
    </div>

    <!-- Filters -->
    <div class="bg-white rounded-xl border border-gray-100 shadow-sm p-4 mb-4">
      <div class="grid grid-cols-2 md:grid-cols-4 gap-3">
        <div>
          <label class="text-xs font-medium text-gray-600">Dari Tanggal</label>
          <input type="date" v-model="dateStart"
            class="w-full px-3 py-2 border border-gray-300 rounded-lg text-sm" />
        </div>
        <div>
          <label class="text-xs font-medium text-gray-600">Sampai Tanggal</label>
          <input type="date" v-model="dateEnd"
            class="w-full px-3 py-2 border border-gray-300 rounded-lg text-sm" />
        </div>
        <div>
          <label class="text-xs font-medium text-gray-600">Kelompok</label>
          <select v-model="filterGroup" class="w-full px-3 py-2 border border-gray-300 rounded-lg text-sm">
            <option value="">Semua</option>
            <option v-for="g in groups" :key="g.id" :value="g.id">{{ g.nama_kelompok }}</option>
          </select>
        </div>
        <div>
          <label class="text-xs font-medium text-gray-600">Status</label>
          <select v-model="filterStatus" class="w-full px-3 py-2 border border-gray-300 rounded-lg text-sm">
            <option value="">Semua</option>
            <option value="hadir">Hadir</option>
            <option value="izin">Izin</option>
            <option value="alpa">Alpa</option>
          </select>
        </div>
        <div class="flex items-end gap-2">
          <button @click="loadData"
            class="flex-1 py-2 bg-emerald-700 text-white rounded-lg text-sm font-medium hover:bg-emerald-800">
            Cari
          </button>
        </div>
      </div>
    </div>

    <!-- Summary -->
    <div v-if="!loading" class="grid grid-cols-2 md:grid-cols-5 gap-3 mb-4">
      <div class="bg-white rounded-xl p-3 border border-gray-100 shadow-sm text-center">
        <p class="text-lg font-bold text-emerald-700">{{ summary.totalSesi }}</p>
        <p class="text-xs text-gray-500">Total Sesi</p>
      </div>
      <div class="bg-white rounded-xl p-3 border border-gray-100 shadow-sm text-center">
        <p class="text-lg font-bold text-emerald-700">{{ summary.grand }}</p>
        <p class="text-xs text-gray-500">Total Absen</p>
      </div>
      <div class="bg-white rounded-xl p-3 border border-gray-100 shadow-sm text-center">
        <p class="text-lg font-bold text-green-600">{{ summary.totalHadir }}</p>
        <p class="text-xs text-gray-500">Hadir</p>
      </div>
      <div class="bg-white rounded-xl p-3 border border-gray-100 shadow-sm text-center">
        <p class="text-lg font-bold text-yellow-600">{{ summary.totalIzin }}</p>
        <p class="text-xs text-gray-500">Izin</p>
      </div>
      <div class="bg-white rounded-xl p-3 border border-gray-100 shadow-sm text-center">
        <p class="text-lg font-bold text-red-600">{{ summary.totalAlpa }}</p>
        <p class="text-xs text-gray-500">Alpa</p>
      </div>
    </div>

    <!-- Export -->
    <div v-if="!loading && !loadError && filteredData.length > 0" class="flex gap-3 mb-4">
      <button @click="exportExcel"
        class="px-4 py-2 bg-emerald-700 text-white rounded-lg text-sm font-medium hover:bg-emerald-800 flex items-center gap-2">
        Export Excel
      </button>
      <button @click="exportPdf"
        class="px-4 py-2 border border-emerald-700 text-emerald-700 rounded-lg text-sm font-medium hover:bg-emerald-50 flex items-center gap-2">
        Export PDF
      </button>
    </div>

    <!-- Table -->
    <div v-if="loading" class="text-center py-8 text-gray-500">Memuat...</div>

    <div v-else-if="loadError" class="text-center py-8 text-red-700">
      {{ loadError }}
      <button type="button" class="underline" @click="loadData">Coba lagi</button>
    </div>

    <div v-else-if="filteredData.length === 0" class="text-center py-12 text-gray-500">
      Tidak ada data untuk periode ini.
    </div>

    <div v-else class="space-y-3">
      <div v-for="s in filteredData" :key="s.id"
        class="bg-white rounded-xl border border-gray-100 shadow-sm overflow-hidden">
        <div class="px-4 py-3 bg-gray-50 flex items-center justify-between">
          <div>
            <p class="font-medium text-gray-800">{{ s.tanggal }} — {{ s.nama_kelompok }}</p>
            <p class="text-sm text-gray-500">{{ s.judul_materi }}</p>
            <p class="text-xs text-gray-400">Dibuka oleh: {{ s.murabbi }}</p>
          </div>
          <div class="text-right text-sm">
            <span class="text-green-600 font-medium">{{ s.hadir }} H</span>
            <span class="text-yellow-600 font-medium mx-2">{{ s.izin }} I</span>
            <span class="text-red-600 font-medium">{{ s.alpa }} A</span>
          </div>
        </div>

        <!-- Detail anggota per sesi collapsed -->
        <details class="border-t border-gray-100">
          <summary class="px-4 py-2 text-xs text-emerald-700 font-medium cursor-pointer hover:bg-gray-50">
            Lihat anggota ({{ s.anggota.length }})
          </summary>
          <div v-if="s.anggota.length === 0" class="px-4 py-3 text-sm text-gray-500">
            Belum ada absen
          </div>
          <table v-else class="w-full text-sm">
            <thead>
              <tr class="border-t bg-gray-50 text-xs text-gray-500">
                <th class="text-left px-4 py-2">Nama</th>
                <th class="text-left px-4 py-2">NIM</th>
                <th class="text-center px-4 py-2">Status</th>
                <th class="text-right px-4 py-2">Waktu</th>
              </tr>
            </thead>
            <tbody>
              <tr v-for="a in s.anggota" :key="a.nama" class="border-t border-gray-50">
                <td class="px-4 py-2">{{ a.nama }}</td>
                <td class="px-4 py-2 text-gray-500">{{ a.nim }}</td>
                <td class="text-center px-4 py-2">
                  <span :class="{
                    'text-green-600 bg-green-50': a.status === 'hadir',
                    'text-yellow-600 bg-yellow-50': a.status === 'izin',
                    'text-red-600 bg-red-50': a.status === 'alpa'
                  }" class="px-2 py-0.5 rounded-full text-xs font-medium">
                    {{ a.status }}
                  </span>
                </td>
                <td class="text-right px-4 py-2 text-gray-400 text-xs">{{ new Date(a.waktu).toLocaleString('id-ID') }}</td>
              </tr>
            </tbody>
          </table>
        </details>
      </div>
    </div>
  </div>
</template>
