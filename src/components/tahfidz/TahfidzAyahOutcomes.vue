<script setup>
import { computed } from 'vue'
import { outcomeLabel } from '@/lib/tahfidz/format'

const props = defineProps({
  ayahs: { type: Array, required: true },
  modelValue: { type: Object, required: true },
  surahName: { type: String, default: '' },
  disabled: { type: Boolean, default: false },
})
const emit = defineEmits(['update:modelValue'])

const options = [
  { value: 'passed', label: 'Berhasil', tone: 'bg-emerald-600 text-white border-emerald-600' },
  { value: 'retry', label: 'Ulang', tone: 'bg-amber-500 text-white border-amber-500' },
  { value: 'not_tested', label: 'Tidak diuji', tone: 'bg-gray-600 text-white border-gray-600' },
]

function keyOf(ayah) {
  return `${ayah.surahNo}:${ayah.ayahNo}`
}

function setResult(ayah, result) {
  emit('update:modelValue', { ...props.modelValue, [keyOf(ayah)]: result })
}

function setAll(result) {
  const next = { ...props.modelValue }
  for (const ayah of props.ayahs) next[keyOf(ayah)] = result
  emit('update:modelValue', next)
}

const counts = computed(() => {
  const result = { passed: 0, retry: 0, not_tested: 0 }
  for (const ayah of props.ayahs) {
    const value = props.modelValue[keyOf(ayah)]
    if (value in result) result[value] += 1
  }
  return result
})

const complete = computed(() =>
  props.ayahs.every(ayah => props.modelValue[keyOf(ayah)]))
</script>

<template>
  <div class="rounded-2xl border border-gray-100 bg-white p-4">
    <div class="flex flex-wrap items-center justify-between gap-2">
      <div>
        <p class="text-sm font-semibold text-gray-900">Hasil per ayat</p>
        <p class="text-xs text-gray-500 mt-0.5">
          {{ counts.passed }} berhasil · {{ counts.retry }} perlu ulang · {{ counts.not_tested }} tidak diuji
        </p>
      </div>
      <div class="flex gap-2">
        <button type="button" :disabled="disabled" @click="setAll('passed')"
          class="px-3 py-1.5 rounded-lg bg-emerald-50 text-emerald-700 text-xs font-semibold hover:bg-emerald-100 disabled:opacity-50">
          Semua berhasil
        </button>
        <button type="button" :disabled="disabled" @click="setAll('not_tested')"
          class="px-3 py-1.5 rounded-lg bg-gray-100 text-gray-600 text-xs font-semibold hover:bg-gray-200 disabled:opacity-50">
          Semua tidak diuji
        </button>
      </div>
    </div>

    <ul class="mt-3 divide-y divide-gray-50 max-h-[26rem] overflow-y-auto -mx-1 px-1">
      <li v-for="ayah in ayahs" :key="keyOf(ayah)"
        class="py-2.5 flex flex-col sm:flex-row sm:items-center gap-2">
        <div class="min-w-0 sm:w-32 shrink-0">
          <p class="text-sm font-medium text-gray-800">
            {{ surahName || `Surah ${ayah.surahNo}` }} : {{ ayah.ayahNo }}
          </p>
          <p class="text-[11px] text-gray-400">{{ outcomeLabel(modelValue[keyOf(ayah)] || '') || 'Belum dipilih' }}</p>
        </div>
        <div class="flex gap-1.5 flex-1">
          <button v-for="option in options" :key="option.value" type="button" :disabled="disabled"
            class="flex-1 py-1.5 rounded-lg border text-[11px] font-semibold transition disabled:opacity-60"
            :class="modelValue[keyOf(ayah)] === option.value
              ? option.tone
              : 'bg-white text-gray-500 border-gray-200 hover:border-gray-300'"
            @click="setResult(ayah, option.value)">
            {{ option.label }}
          </button>
        </div>
      </li>
    </ul>
    <p v-if="!complete" class="mt-2 text-xs text-amber-700">
      Tandai seluruh ayat sebelum mengirim review.
    </p>
  </div>
</template>
