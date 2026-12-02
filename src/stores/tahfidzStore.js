import { defineStore } from 'pinia'
import { computed, ref } from 'vue'
import { tahfidzApi } from '@/lib/tahfidz/api'
import { errorMessage, toTahfidzError } from '@/lib/tahfidz/errors'

const PENDING_KEY = 'halaqah.tahfidz.pending-session'

function readPendingSession() {
  try {
    return window.sessionStorage.getItem(PENDING_KEY)
  } catch {
    return null
  }
}

export const useTahfidzStore = defineStore('tahfidz', () => {
  const capabilities = ref(null)
  const capabilitiesState = ref('idle')
  const capabilitiesError = ref('')
  const pendingSessionId = ref(readPendingSession())
  let inFlight = null

  const featureEnabled = computed(() => capabilities.value?.enabled === true)
  const canTarget = computed(() => capabilities.value?.canTarget === true)
  const canPair = computed(() => capabilities.value?.canPair === true)
  const canMonitor = computed(() => capabilities.value?.canMonitor === true)
  const canExam = computed(() => capabilities.value?.canExam === true)
  const historyReadable = computed(() => capabilities.value?.historyReadable === true)

  async function ensureCapabilities({ force = false } = {}) {
    if (!force && capabilitiesState.value === 'ready') return capabilities.value
    if (!force && inFlight) return inFlight

    capabilitiesState.value = 'loading'
    capabilitiesError.value = ''
    inFlight = tahfidzApi.getCapabilities()
      .then(value => {
        capabilities.value = value
        capabilitiesState.value = 'ready'
        return value
      })
      .catch(error => {
        capabilities.value = null
        capabilitiesState.value = 'error'
        capabilitiesError.value = errorMessage(error)
        throw toTahfidzError(error)
      })
      .finally(() => {
        inFlight = null
      })
    return inFlight
  }

  function rememberPendingSession(sessionId) {
    pendingSessionId.value = sessionId || null
    try {
      if (sessionId) window.sessionStorage.setItem(PENDING_KEY, sessionId)
      else window.sessionStorage.removeItem(PENDING_KEY)
    } catch {
      // sessionStorage can be unavailable in private modes; in-memory state still works.
    }
  }

  function reset() {
    capabilities.value = null
    capabilitiesState.value = 'idle'
    capabilitiesError.value = ''
    inFlight = null
    rememberPendingSession(null)
  }

  return {
    api: tahfidzApi,
    capabilities,
    capabilitiesState,
    capabilitiesError,
    featureEnabled,
    canTarget,
    canPair,
    canMonitor,
    canExam,
    historyReadable,
    pendingSessionId,
    ensureCapabilities,
    rememberPendingSession,
    reset,
  }
})
