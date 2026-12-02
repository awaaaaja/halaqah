const fields = ['enabled', 'can_target', 'can_pair', 'can_exam', 'can_monitor', 'history_readable']

export function parseTahfidzCapabilities(value) {
  if (value?.contract_version !== 1 || fields.some(field => typeof value[field] !== 'boolean')) return null
  if (!value.enabled && fields.slice(1, -1).some(field => value[field])) return null

  return {
    enabled: value.enabled,
    canTarget: value.can_target,
    canPair: value.can_pair,
    canExam: value.can_exam,
    canMonitor: value.can_monitor,
    historyReadable: value.history_readable,
  }
}
