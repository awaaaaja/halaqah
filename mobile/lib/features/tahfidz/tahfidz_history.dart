typedef TahfidzHistoryKey = ({String sessionId, String createdAt});
typedef TahfidzHistoryEntry = ({
  TahfidzHistoryKey key,
  String status,
  bool isValidEvidence,
  int? testedAyahs,
  String? peerName,
});

class TahfidzHistoryPage {
  const TahfidzHistoryPage._(this.perspective, this.items, this.nextCursor);

  final String perspective;
  final List<TahfidzHistoryEntry> items;
  final TahfidzHistoryKey? nextCursor;

  static final _uuid = RegExp(
    r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _timestamp = RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d{1,6})?(?:Z|[+-]\d{2}:\d{2})$',
  );
  static const _statuses = {
    'draft',
    'waiting_peer',
    'paired',
    'in_progress',
    'reviewed',
    'disputed',
    'completed',
    'voided',
    'cancelled',
    'expired',
  };

  static TahfidzHistoryKey? _key(Object? value) {
    if (value case {'session_id': String id, 'created_at': String stamp}
        when _uuid.hasMatch(id) &&
            _timestamp.hasMatch(stamp) &&
            DateTime.tryParse(stamp) != null) {
      return (sessionId: id, createdAt: stamp);
    }
    return null;
  }

  static TahfidzHistoryPage? parse(Object? value) {
    if (value is! Map ||
        !const {'reciter', 'listener'}.contains(value['perspective']) ||
        value['items'] is! List ||
        (value['items'] as List).length > 100 ||
        !value.containsKey('next_cursor')) {
      return null;
    }
    final items = <TahfidzHistoryEntry>[];
    for (final row in value['items'] as List) {
      final key = _key(row);
      if (key == null ||
          row is! Map ||
          row['status'] is! String ||
          !_statuses.contains(row['status']) ||
          row['is_valid_evidence'] != (row['status'] == 'completed') ||
          !row.containsKey('tested_ayahs')) {
        return null;
      }
      final tested = row['tested_ayahs'];
      final valid = row['is_valid_evidence'] as bool;
      if (valid ? tested is! int || tested < 0 : tested != null) return null;
      items.add((
        key: key,
        status: row['status'] as String,
        isValidEvidence: valid,
        testedAyahs: tested as int?,
        peerName: row['peer_name'] is String
            ? row['peer_name'] as String
            : null,
      ));
    }
    final nextCursor = _key(value['next_cursor']);
    if (value['next_cursor'] != null &&
        (items.isEmpty || nextCursor != items.last.key)) {
      return null;
    }
    return TahfidzHistoryPage._(
      value['perspective'] as String,
      List.unmodifiable(items),
      nextCursor,
    );
  }
}
