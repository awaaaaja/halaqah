import 'tahfidz_history.dart';

typedef TahfidzJson = Map<String, Object?>;

final tahfidzUuid = RegExp(
  r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
  caseSensitive: false,
);

class TahfidzFailure implements Exception {
  const TahfidzFailure(this.code);
  final String code;

  String get message => switch (code) {
    'REPORT_FILTER_REQUIRED' =>
      'Persempit filter untuk ekspor maksimal 1.000 sesi.',
    'INVALID_CONFIG' => 'Periksa kombinasi flag Tahfidz, pairing, dan ujian.',
    'OFFLINE' => 'Koneksi terputus. Periksa koneksi dan coba lagi.',
    'STALE_REVISION' || 'REVISION_CONFLICT' || 'REVISION_MISMATCH' =>
      'Sesi berubah. Periksa status terbaru sebelum melanjutkan.',
    'FORBIDDEN' ||
    'NOT_FOUND' ||
    '42501' => 'Data Tahfidz tidak tersedia untuk akun ini.',
    'PAIRING_RATE_LIMIT' || 'PAIRING_RATE_LIMITED' =>
      'Terlalu banyak percobaan. Tunggu sebelum mencoba lagi.',
    'PAIRING_INVALID' => 'QR atau kode tidak berlaku. Minta kode baru.',
    'EXAM_UNAVAILABLE' ||
    'EXAMINER_REQUIRED' => 'Ujian belum tersedia untuk akun ini.',
    'ACTIVE_TARGET_EXISTS' =>
      'Masih ada target aktif. Muat ulang sebelum menggantinya.',
    'CONTRACT_UNAVAILABLE' =>
      'Layanan Tahfidz belum tersedia. Coba lagi nanti.',
    _ => 'Tindakan belum berhasil. Muat ulang atau coba lagi.',
  };
}

Never _invalid() => throw const TahfidzFailure('CONTRACT_UNAVAILABLE');

TahfidzJson tahfidzObject(Object? value) {
  if (value case Map<String, Object?> data) return data;
  return _invalid();
}

extension TahfidzFields on TahfidzJson {
  String text(String key) =>
      this[key] is String ? this[key] as String : _invalid();
  String? optionalText(String key) => this[key] == null ? null : text(key);
  String id(String key) {
    final value = text(key);
    return tahfidzUuid.hasMatch(value) ? value : _invalid();
  }

  int integer(String key, {int min = 0, int? max}) {
    final value = this[key];
    if (value is int && value >= min && (max == null || value <= max)) {
      return value;
    }
    return _invalid();
  }

  DateTime? time(String key) {
    final value = optionalText(key);
    if (value == null) return null;
    return DateTime.tryParse(value) ?? _invalid();
  }

  List<Object?> list(String key) =>
      this[key] is List<Object?> ? this[key] as List<Object?> : _invalid();
  String choice(String key, Set<String> options) {
    final value = text(key);
    return options.contains(value) ? value : _invalid();
  }
}

class TahfidzVerse {
  const TahfidzVerse(this.surah, this.ayah);

  factory TahfidzVerse.fromJson(TahfidzJson row) => TahfidzVerse(
    row.integer('surah_no', min: 1, max: 114),
    row.integer('ayah_no', min: 1),
  );
  final int surah;
  final int ayah;
  String get label => 'Surah $surah · Ayat $ayah';
  TahfidzJson outcome(String result) => {
    'surah_no': surah,
    'ayah_no': ayah,
    'result': result,
  };
}

class TahfidzMilestone {
  TahfidzMilestone(TahfidzJson row)
    : juz = row.integer('juz_no', min: 1, max: 30),
      surah = row.integer('surah_no', min: 1, max: 114),
      start = row.integer('ayah_start', min: 1),
      end = row.integer('ayah_end', min: 1),
      verified = row.integer('verified_ayahs');
  final int juz, surah, start, end, verified;
  String get label => 'Surah $surah · Ayat $start–$end';
}

class TahfidzTarget {
  TahfidzTarget(TahfidzJson data)
    : id = data.id('target_id'),
      active = data.choice('status', {'active', 'archived'}) == 'active',
      juz = List.unmodifiable(
        data
            .list('juz')
            .map((v) => v is int && v >= 1 && v <= 30 ? v : _invalid()),
      ),
      milestones = List.unmodifiable(
        data.list('milestones').map((v) => TahfidzMilestone(tahfidzObject(v))),
      ),
      progress = tahfidzObject(data['progress']),
      date = data.optionalText('target_date'),
      position = data['position'] == null
          ? null
          : TahfidzVerse.fromJson(tahfidzObject(data['position']));
  final String id;
  final bool active;
  final List<int> juz;
  final List<TahfidzMilestone> milestones;
  final TahfidzJson progress;
  final String? date;
  final TahfidzVerse? position;
  int get total => progress.integer('total_ayahs');
  int get verified => progress.integer('verified_ayahs');
  int get practiced => progress.integer('practice_ayahs');
  int get revision => progress.integer('needs_revision_ayahs');
  static TahfidzTarget? optional(Object? data) =>
      data == null ? null : TahfidzTarget(tahfidzObject(data));
}

class TahfidzDashboard {
  TahfidzDashboard(TahfidzJson data)
    : target = TahfidzTarget.optional(data['active_target']),
      verified = data.integer('verified_ayahs'),
      activity = tahfidzObject(data['activity']);
  final TahfidzTarget? target;
  final int verified;
  final TahfidzJson activity;
  int count(String perspective, String metric) =>
      tahfidzObject(activity[perspective]).integer(metric);
}

class TahfidzProgress {
  TahfidzProgress(TahfidzJson data)
    : target = TahfidzTarget.optional(data['target']),
      ayahs = List.unmodifiable(
        data.list('ayahs').map((entry) {
          final row = tahfidzObject(entry);
          return (
            verse: TahfidzVerse.fromJson(row),
            state: row.choice('practice_state', {
              'not_started',
              'learning',
              'ready',
            }),
            verified: row.time('first_verified_at') != null,
            revision: row['needs_revision'] is bool
                ? row['needs_revision'] as bool
                : _invalid(),
          );
        }),
      ),
      cursor = data['next_cursor'] == null
          ? null
          : data.integer('next_cursor', min: 1, max: 6236);
  TahfidzProgress.merge(TahfidzProgress previous, TahfidzProgress next)
    : target = next.target,
      ayahs = List.unmodifiable([...previous.ayahs, ...next.ayahs]),
      cursor = next.cursor;
  final TahfidzTarget? target;
  final List<({TahfidzVerse verse, String state, bool verified, bool revision})>
  ayahs;
  final int? cursor;
}

class TahfidzSession {
  TahfidzSession(TahfidzJson data)
    : id = data.id('session_id'),
      revision = data.integer('revision'),
      status = data.choice('status', {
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
      }),
      reciter =
          data.choice('perspective', {'reciter', 'listener'}) == 'reciter',
      exam = data.choice('assessment_mode', {'exam', 'listening'}) == 'exam',
      reciterConfirmed = data.time('reciter_confirmed_at') != null,
      listenerConfirmed = data.time('listener_confirmed_at') != null,
      peer = data.optionalText(
        data['perspective'] == 'reciter' ? 'listener_name' : 'reciter_name',
      ),
      expires = data.time('expires_at'),
      verses = List.unmodifiable(
        (data['ayahs'] == null ? const <Object?>[] : data.list('ayahs')).map(
          (row) => TahfidzVerse.fromJson(tahfidzObject(row)),
        ),
      ),
      review = data['review'] == null ? null : tahfidzObject(data['review']),
      evidence = data['is_valid_evidence'] == true;
  final String id, status;
  final int revision;
  final bool reciter, exam, reciterConfirmed, listenerConfirmed, evidence;
  final String? peer;
  final DateTime? expires;
  final List<TahfidzVerse> verses;
  final TahfidzJson? review;
  bool get terminal =>
      const {'completed', 'voided', 'cancelled', 'expired'}.contains(status);
  bool get unpaired => status == 'draft' || status == 'waiting_peer';
}

typedef TahfidzHistoryQuery = ({
  String perspective,
  String? from,
  String? until,
  int? juz,
  String? mode,
  String? activity,
  TahfidzHistoryKey? cursor,
});

String tahfidzStatus(String status) => switch (status) {
  'draft' => 'Draf',
  'waiting_peer' => 'Menunggu pasangan',
  'paired' => 'Konfirmasi pasangan',
  'in_progress' => 'Sedang berlangsung',
  'reviewed' => 'Menunggu keputusan penyetor',
  'disputed' => 'Perlu koreksi',
  'completed' => 'Selesai',
  'voided' => 'Bukti dibatalkan',
  'cancelled' => 'Dibatalkan',
  'expired' => 'Kedaluwarsa',
  _ => status,
};
