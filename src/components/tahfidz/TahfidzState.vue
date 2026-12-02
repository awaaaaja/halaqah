<script setup>
const props = defineProps({
  variant: { type: String, default: 'empty' },
  title: { type: String, required: true },
  message: { type: String, default: '' },
  actionLabel: { type: String, default: '' },
})
defineEmits(['action'])

const icons = {
  empty: 'M12 6.253v13m0-13C10.832 5.477 9.246 5 7.5 5S4.168 5.477 3 6.253v13C4.168 18.477 5.754 18 7.5 18s3.332.477 4.5 1.253m0-13C13.168 5.477 14.754 5 16.5 5c1.747 0 3.332.477 4.5 1.253v13C19.832 18.477 18.247 18 16.5 18c-1.746 0-3.332.477-4.5 1.253',
  error: 'M12 9v2m0 4h.01m-6.938 4h13.856c1.54 0 2.502-1.667 1.732-2.5L13.732 4c-.77-.833-1.964-.833-2.732 0L3.34 16.5C2.57 17.333 3.532 19 5.062 19z',
  disabled: 'M18.364 18.364A9 9 0 005.636 5.636m12.728 12.728A9 9 0 015.636 5.636m12.728 12.728L5.636 5.636',
  offline: 'M3 3l18 18M8.111 8.111A5 5 0 0012 17a5 5 0 004.899-4M5.5 5.5A9 9 0 0112 3c4.97 0 9 4.03 9 9 0 1.5-.37 2.9-1.02 4.14',
}
</script>

<template>
  <div class="rounded-2xl border px-5 py-8 text-center"
    :class="variant === 'error' || variant === 'offline'
      ? 'bg-red-50/60 border-red-100'
      : 'bg-white border-gray-100'">
    <div class="w-12 h-12 rounded-full mx-auto flex items-center justify-center mb-3"
      :class="variant === 'error' || variant === 'offline' ? 'bg-red-100 text-red-600' : 'bg-brand-50 text-brand-700'">
      <svg class="w-6 h-6" fill="none" stroke="currentColor" viewBox="0 0 24 24">
        <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.6" :d="icons[variant] || icons.empty" />
      </svg>
    </div>
    <h2 class="text-base font-semibold text-gray-900">{{ title }}</h2>
    <p v-if="message" class="text-sm text-gray-500 mt-1.5 max-w-sm mx-auto">{{ message }}</p>
    <button v-if="actionLabel" type="button" @click="$emit('action')"
      class="mt-4 inline-flex items-center justify-center px-4 py-2.5 rounded-xl bg-brand-700 text-white text-sm font-semibold hover:bg-brand-800 active:scale-[0.98] transition">
      {{ actionLabel }}
    </button>
    <div v-if="$slots.default" class="mt-4">
      <slot />
    </div>
  </div>
</template>
