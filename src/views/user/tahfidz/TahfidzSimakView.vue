<script setup>
import { computed, nextTick, onBeforeUnmount, onMounted, ref } from 'vue'
import { useRouter } from 'vue-router'
import { useQrScanner } from '@/composables/useQrScanner'
import { useOnlineStatus } from '@/composables/useOnlineStatus'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useAuthStore } from '@/stores/authStore'
import { errorMessage, toTahfidzError } from '@/lib/tahfidz/errors'
import { newRequestId } from '@/lib/tahfidz/requestId'
import { normalizeTahfidzManualCode, parseTahfidzPairingQr } from '@/lib/tahfidz/pairingCode'
import TahfidzHeader from '@/components/tahfidz/TahfidzHeader.vue'
import TahfidzState from '@/components/tahfidz/TahfidzState.vue'

const router = useRouter()
const store = useTahfidzStore()
const auth = useAuthStore()
const { online } = useOnlineStatus()
const { isScanning, error: cameraError, startScanner, stopScanner, toggleCamera } = useQrScanner()

const loading = ref(true)
const claiming = ref(false)
const error = ref('')
const manualCode = ref('')
const claimTicket = ref({ key: '', id: '' })
const scannerOpen = ref(false)
const permissionDenied = ref(false)

const canUse = computed(() => store.featureEnabled && store.canPair)
const normalizedCode = computed(() => normalizeTahfidzManualCode(manualCode.value))

onMounted(async () => {
  try {
    await store.ensureCapabilities()
  } catch {
    // surface through capabilitiesError
  } finally {
    loading.value = false
  }
})
onBeforeUnmount(stopScanner)

async function openScanner() {
  error.value = ''
  permissionDenied.value = false
  scannerOpen.value = true
  await nextTick()
  await startScanner('tahfidz-scanner', handleScan)
  permissionDenied.value = !!cameraError.value && /izinkan|kamera/i.test(cameraError.value)
}

async function handleScan(value) {
  const payload = parseTahfidzPairingQr(value)
  if (!payload) {
    error.value = 'QR tidak dikenali. Pastikan memakai QR Tahfidz, bukan QR absensi.'
    return
  }
  await claim({ qrToken: payload }, payload)
}

async function submitManual() {
  if (!normalizedCode.value || claiming.value) return
  manualCode.value = normalizedCode.value
  await claim({ manualCode: normalizedCode.value }, normalizedCode.value)
}

async function claim({ qrToken = null, manualCode: code = null }, keyValue) {
  if (claiming.value) return
  claiming.value = true
  error.value = ''
  if (claimTicket.value.key !== keyValue) {
    claimTicket.value = { key: keyValue, id: newRequestId() }
  }
  try {
    const result = await store.api.claimPairing({
      requestId: claimTicket.value.id, qrToken, manualCode: code,
    })
    if (!result.ok) {
      error.value = toTahfidzError(new Error(result.error)).message
      return
    }
    claimTicket.value = { key: '', id: '' }
    store.rememberPendingSession(result.session.sessionId)
    await stopScanner()
    router.push(`/tahfidz/sesi/${result.session.sessionId}`)
  } catch (e) {
    error.value = errorMessage(e)
  } finally {
    claiming.value = false
  }
}
</script>

<template>
  <div>
    <TahfidzHeader title="Simak Setoran" subtitle="Pindai QR Tahfidz atau masukkan kode manual dari penyetor."
      :back="auth.profile?.role === 'admin' ? '/monitoring-tahfidz' : '/tahfidz'" />

    <div v-if="!online" class="mb-4 rounded-xl bg-amber-50 border border-amber-200 px-4 py-3 text-xs text-amber-800">
      Offline: pairing tidak dapat diproses. Tunggu koneksi pulih lalu coba lagi.
    </div>

    <div v-if="loading" class="h-40 rounded-2xl bg-white border border-gray-100 animate-pulse" />

    <TahfidzState v-else-if="store.capabilitiesState === 'error'"
      :variant="!online ? 'offline' : 'error'" title="Pemindai tidak dapat dimuat"
      :message="store.capabilitiesError" action-label="Muat ulang" @action="$router.go(0)" />

    <TahfidzState v-else-if="!canUse" variant="disabled" title="Penyimakan belum tersedia"
      message="Akun Anda belum memenuhi syarat pairing aktif dalam kelompok pilot." />

    <template v-else>
      <section class="rounded-2xl border border-gray-100 bg-white p-4">
        <div v-if="!scannerOpen" class="text-center py-4">
          <div class="w-12 h-12 rounded-full bg-brand-50 text-brand-700 flex items-center justify-center mx-auto">
            <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.6"
                d="M12 4v1m6 11h2m-6 0h-2v4m0-11v3m0 0h.01M12 12h4.01M16 20h4M4 12h4m12 0h.01M5 8h2a1 1 0 001-1V5a1 1 0 00-1-1H5a1 1 0 00-1 1v2a1 1 0 001 1zm12 0h2a1 1 0 001-1V5a1 1 0 00-1-1h-2a1 1 0 00-1 1v2a1 1 0 001 1zM5 20h2a1 1 0 001-1v-2a1 1 0 00-1-1H5a1 1 0 00-1 1v2a1 1 0 001 1z" />
            </svg>
          </div>
          <p class="text-sm font-semibold text-gray-900 mt-3">Aktifkan kamera</p>
          <p class="text-xs text-gray-500 mt-1 max-w-xs mx-auto">
            Browser akan meminta izin kamera. Jika ditolak, gunakan kode manual di bawah.
          </p>
          <button type="button" @click="openScanner"
            class="mt-4 px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold hover:bg-brand-800">
            Mulai memindai
          </button>
        </div>

        <div v-show="scannerOpen">
          <div id="tahfidz-scanner" class="overflow-hidden rounded-xl bg-black min-h-[240px]" />
          <p v-if="cameraError" class="mt-2 text-xs text-red-600">{{ cameraError }}</p>
          <p v-else-if="isScanning" class="mt-2 text-xs text-gray-500 text-center">
            Arahkan kamera ke QR Tahfidz. QR absensi akan ditolak.
          </p>
          <div class="mt-3 flex gap-2">
            <button type="button" @click="toggleCamera('tahfidz-scanner', handleScan)"
              class="flex-1 py-2 rounded-xl border border-gray-200 text-xs font-semibold text-gray-700">
              Ganti kamera
            </button>
            <button type="button" @click="scannerOpen = false; stopScanner()"
              class="flex-1 py-2 rounded-xl border border-gray-200 text-xs font-semibold text-gray-700">
              Tutup kamera
            </button>
          </div>
        </div>

        <p v-if="permissionDenied" class="mt-3 text-[11px] text-amber-700">
          Izin kamera ditolak. Buka pengaturan situs di browser, izinkan kamera, lalu muat ulang. Kode manual tetap bisa dipakai.
        </p>
      </section>

      <section class="mt-4 rounded-2xl border border-gray-100 bg-white p-4">
        <p class="text-sm font-semibold text-gray-900">Kode manual</p>
        <p class="text-xs text-gray-500 mt-0.5">Masukkan 8 karakter yang ditampilkan penyetor.</p>
        <div class="mt-2 flex gap-2">
          <input v-model="manualCode" type="text" inputmode="text" autocomplete="off" maxlength="12"
            placeholder="Contoh: ABCD2345"
            class="flex-1 min-w-0 rounded-xl border border-gray-200 px-3 py-2.5 text-sm font-mono uppercase tracking-widest focus:border-brand-400 outline-none"
            @keyup.enter="submitManual" />
          <button type="button" :disabled="!normalizedCode || claiming" @click="submitManual"
            class="px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold disabled:opacity-40">
            {{ claiming ? '...' : 'Klaim' }}
          </button>
        </div>
        <p v-if="manualCode && !normalizedCode" class="mt-1.5 text-[11px] text-red-600">
          Kode harus 8 karakter tanpa huruf I, O, atau 1/0.
        </p>
        <p v-if="error" class="mt-2 text-xs text-red-600">{{ error }}</p>
      </section>

      <section class="mt-4 rounded-2xl border border-amber-100 bg-amber-50/60 p-4">
        <p class="text-xs font-semibold text-amber-900">Sebelum menyimak</p>
        <ul class="mt-1.5 space-y-1 text-[11px] text-amber-800 list-disc list-inside">
          <li>Pastikan nama, rentang ayat, dan mode sesuai dengan yang disetorkan.</li>
          <li>Kedua pihak harus menyetujui sebelum sesi dimulai.</li>
          <li>Hasil review dikirim setelah penyimakan selesai; penyetor dapat menerima atau meminta koreksi.</li>
        </ul>
      </section>
    </template>
  </div>
</template>
