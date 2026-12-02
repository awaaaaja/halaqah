<script setup>
defineProps({
  title: { type: String, required: true },
  subtitle: { type: String, default: '' },
  back: { type: String, default: '' },
  backLabel: { type: String, default: 'Kembali' },
})
</script>

<template>
  <header class="mb-5">
    <router-link v-if="back" :to="back"
      class="inline-flex items-center gap-1.5 text-xs font-medium text-brand-700 hover:text-brand-900 mb-3">
      <svg class="w-4 h-4" fill="none" stroke="currentColor" viewBox="0 0 24 24">
        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M15 19l-7-7 7-7" />
      </svg>
      {{ backLabel }}
    </router-link>
    <p class="text-[11px] font-semibold uppercase tracking-[0.14em] text-brand-600">Tahfidz</p>
    <h1 class="text-2xl font-bold text-gray-900 mt-1 leading-tight">{{ title }}</h1>
    <p v-if="subtitle" class="text-sm text-gray-500 mt-1">{{ subtitle }}</p>
    <slot />
  </header>
</template>
