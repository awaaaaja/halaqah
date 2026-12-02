class TahfidzCapabilities {
  const TahfidzCapabilities._({
    required this.enabled,
    required this.canTarget,
    required this.canPair,
    required this.canExam,
    required this.canMonitor,
    required this.historyReadable,
  });

  final bool enabled;
  final bool canTarget;
  final bool canPair;
  final bool canExam;
  final bool canMonitor;
  final bool historyReadable;

  static TahfidzCapabilities? parse(Object? value) {
    if (value
        case {
          'contract_version': int version,
          'enabled': bool enabled,
          'can_target': bool canTarget,
          'can_pair': bool canPair,
          'can_exam': bool canExam,
          'can_monitor': bool canMonitor,
          'history_readable': bool historyReadable,
        }
        when version == 1) {
      if (!enabled && (canTarget || canPair || canExam || canMonitor)) {
        return null;
      }
      return TahfidzCapabilities._(
        enabled: enabled,
        canTarget: canTarget,
        canPair: canPair,
        canExam: canExam,
        canMonitor: canMonitor,
        historyReadable: historyReadable,
      );
    }
    return null;
  }
}
