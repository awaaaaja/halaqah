<script setup>
import { nextTick, onBeforeUnmount, ref, watch } from 'vue'
import QRCode from 'qrcode'
import { formatDateTime } from '@/lib/tahfidz/format'

const props = defineProps({
  qrPayload: { type: String, required: true },
  manualCode: { type: String, default: '' },
  expiresAt: { type: String, default: '' },
  busy: { type: Boolean, default: false },
})
const emit = defineEmits(['expired', 'reissue'])

const canvas = ref(null)
const qrError = ref('')
const remaining = ref(0)
const copied = ref('')
let timer = null
let expiredNotified = false

function tick() {
  if (!props.expiresAt) {
    remaining.value = 0
    return
  }
  const end = Date.parse(props.expiresAt)
  remaining.value = Number.isNaN(end) ? 0 : Math.max(0, Math.floor((end - Date.now()) / 1000))
  if (remaining.value === 0 && !expiredNotified) {
    expiredNotified = true
    emit('expired')
  }
}

function stopTimer() {
  if (timer) clearInterval(timer)
  timer = null
}

async function renderQr() {
  qrError.value = ''
  if (!props.qrPayload) return
  await nextTick()
  try {
    if (!canvas.value) return
    await QRCode.toCanvas(canvas.value, props.qrPayload, {
      width: 224,
      margin: 2,
      color: { dark: '#083f27', light: '#FFFFFF' },
    })
  } catch {
    qrError.value = 'QR gagal ditampilkan. Gunakan kode manual.'
  }
}

async function copy(value, label) {
  try {
    await navigator.clipboard.writeText(value)
    copied.value = label
    setTimeout(() => { if (copied.value === label) copied.value = '' }, 2000)
  } catch {
    copied.value = ''
  }
}

watch(() => props.qrPayload, () => {
  expiredNotified = false
  renderQr()
}, { immediate: true })
watch(() => props.expiresAt, () => {
  expiredNotified = false
  stopTimer()
  tick()
  timer = setInterval(tick, 1000)
}, { immediate: true })

onBeforeUnmount(stopTimer)
</script>

<template>
  <section class="rounded-2xl border border-brand-100 bg-gradient-to-b from-brand-50/70 to-white p-5">
    <div class="text-center">
      <p class="text-[11px] font-semibold uppercase tracking-[0.14em] text-brand-700">Kode pairing sementara</p>
      <p class="text-sm text-gray-500 mt-1">Minta penyimak memindai QR atau memasukkan kode manual.</p>
    </div>

    <div class="mt-4 flex justify-center">
      <div class="bg-white rounded-2xl p-3 shadow-sm border border-brand-100/70">
        <canvas ref="canvas" class="block w-[224px] h-[224px]" aria-label="QR pairing Tahfidz" />
      </div>
    </div>
    <p v-if="qrError" class="text-xs text-red-600 text-center mt-2">{{ qrError }}</p>

    <div class="mt-4 rounded-xl bg-white border border-gray-100 p-3 text-center">
      <p class="text-[11px] font-medium text-gray-400">Kode manual</p>
      <p class="font-mono text-2xl font-bold tracking-[0.28em] text-gray-900 mt-0.5">{{ manualCode }}</p>
      <button type="button" @click="copy(manualCode, 'code')"
        class="mt-2 text-xs font-semibold text-brand-700 hover:text-brand-900">
        {{ copied === 'code' ? 'Tersalin' : 'Salin kode' }}
      </button>
    </div>

    <p v-if="expiresAt" class="text-xs text-center mt-3"
      :class="remaining > 0 ? 'text-gray-500' : 'text-red-600 font-semibold'">
      <template v-if="remaining > 0">
        Berlaku {{ Math.floor(remaining / 60) }}:{{ String(remaining % 60).padStart(2, '0') }} lagi
        (sampai {{ formatDateTime(expiresAt) }})
      </template>
      <template v-else>Kode kedaluwarsa. Terbitkan kode baru.</template>
    </p>

    <button type="button" :disabled="busy" @click="$emit('reissue')"
      class="mt-3 w-full py-2.5 rounded-xl border border-brand-200 text-brand-800 text-sm font-semibold hover:bg-brand-50 disabled:opacity-50 transition">
      {{ busy ? 'Menerbitkan...' : 'Terbitkan kode baru' }}
    </button>
    <p class="text-[11px] text-gray-400 text-center mt-2">
      Kode hanya untuk sesi ini dan tidak menggantikan QR absensi.
    </p>
  </section>
</template>
