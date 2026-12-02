<script setup>
import { computed } from 'vue'
import { statusLabel } from '@/lib/tahfidz/format'

const props = defineProps({
  status: { type: String, required: true },
})

const tone = computed(() => {
  switch (props.status) {
    case 'completed': return 'bg-emerald-50 text-emerald-700 border-emerald-200'
    case 'in_progress': return 'bg-sky-50 text-sky-700 border-sky-200'
    case 'reviewed': return 'bg-amber-50 text-amber-700 border-amber-200'
    case 'disputed': return 'bg-orange-50 text-orange-700 border-orange-200'
    case 'paired': return 'bg-brand-50 text-brand-700 border-brand-200'
    case 'waiting_peer': return 'bg-indigo-50 text-indigo-700 border-indigo-200'
    case 'cancelled':
    case 'expired':
    case 'voided': return 'bg-gray-100 text-gray-600 border-gray-200'
    default: return 'bg-gray-50 text-gray-600 border-gray-200'
  }
})
</script>

<template>
  <span class="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full border text-[11px] font-semibold"
    :class="tone">
    <span class="w-1.5 h-1.5 rounded-full bg-current opacity-70" />
    {{ statusLabel(status) }}
  </span>
</template>
