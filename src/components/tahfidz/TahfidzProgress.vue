<script setup>
import { computed } from 'vue'
import { formatNumber, formatPercent } from '@/lib/tahfidz/format'

const props = defineProps({
  progress: { type: Object, required: true },
  compact: { type: Boolean, default: false },
})

const pct = computed(() => {
  const value = props.progress?.verifiedPct
  if (Number.isFinite(value)) return Math.min(100, Math.max(0, value))
  const total = props.progress?.totalAyahs || 0
  const verified = props.progress?.verifiedAyahs || 0
  return total > 0 ? Math.round((verified / total) * 1000) / 10 : 0
})
</script>

<template>
  <div>
    <div class="flex items-end justify-between gap-3">
      <div>
        <p class="text-[11px] font-semibold uppercase tracking-wide text-gray-400">Ayat terverifikasi</p>
        <p class="text-2xl font-bold text-brand-900 leading-tight">
          {{ formatNumber(progress.verifiedAyahs) }}
          <span class="text-sm font-medium text-gray-400">/ {{ formatNumber(progress.totalAyahs) }}</span>
        </p>
      </div>
      <p class="text-xl font-bold text-brand-700">{{ formatPercent(pct) }}</p>
    </div>
    <div class="mt-3 h-2.5 rounded-full bg-gray-100 overflow-hidden" role="progressbar"
      :aria-valuenow="pct" aria-valuemin="0" aria-valuemax="100" aria-label="Progres hafalan">
      <div class="h-full rounded-full bg-gradient-to-r from-brand-600 to-brand-400 transition-all duration-500"
        :style="{ width: `${pct}%` }" />
    </div>
    <div v-if="!compact" class="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-xs text-gray-500">
      <span>Latihan: <strong class="text-gray-700">{{ formatNumber(progress.practiceAyahs) }}</strong></span>
      <span v-if="progress.needsRevisionAyahs > 0" class="text-amber-700">
        Perlu ulang: <strong>{{ formatNumber(progress.needsRevisionAyahs) }}</strong>
      </span>
    </div>
  </div>
</template>
