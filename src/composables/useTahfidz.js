import { computed } from 'vue'
import { useTahfidzStore } from '@/stores/tahfidzStore'
import { useOnlineStatus } from '@/composables/useOnlineStatus'

export function useTahfidz() {
  const store = useTahfidzStore()
  const { online } = useOnlineStatus()

  return {
    store,
    api: store.api,
    capabilities: computed(() => store.capabilities),
    online,
  }
}
