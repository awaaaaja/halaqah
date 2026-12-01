import '../../core/auth/session.dart';
import 'study.dart';

const prayers = ['subuh', 'dzuhur', 'ashar', 'maghrib', 'isya'];
const statuses = {
  'belum': 'Belum',
  'tepat_waktu': 'Tepat waktu',
  'terlambat': 'Terlambat',
  'qadha': 'Qadha',
};

double worshipScore(Map<String, dynamic> log) {
  if (log['berhalangan'] == true) return 24.5;
  const mandatory = {'tepat_waktu': 4, 'terlambat': 2, 'qadha': 1};
  const night = {'tepat_waktu': 5, 'terlambat': 3, 'qadha': 1};
  final reading = log['bacaan_quran'];
  return (prayers.fold<int>(
            0,
            (sum, prayer) => sum + (mandatory[log['shalat_$prayer']] ?? 0),
          ) +
          (log['shalat_dhuha'] == true ? 3 : 0) +
          ((log['jumlah_rakaat'] as num?) ?? 0).clamp(0, 2) +
          (night[log['tahajjud']] ?? 0) +
          (reading is Map && reading.isNotEmpty ? 5 : 0))
      .toDouble();
}

({int days, int active, double mean}) worshipProgress(
  Iterable<Map<String, dynamic>> rows, {
  bool monitoring = false,
}) {
  final active = rows.where((row) => row['berhalangan'] != true);
  final scored = monitoring ? active : rows;
  return (
    days: rows.length,
    active: active.length,
    mean: scored.isEmpty
        ? 0
        : scored.map(worshipScore).reduce((a, b) => a + b) / scored.length,
  );
}

const worshipFields =
    'tanggal,updated_at,berhalangan,shalat_subuh,shalat_dzuhur,shalat_ashar,shalat_maghrib,shalat_isya,shalat_dhuha,jumlah_rakaat,rawatib_qobliyah,rawatib_badiyah,tahajjud,bacaan_quran';
const privateWorshipFields = '$worshipFields,alasan_berhalangan,catatan_harian';

extension WorshipBackend on StudyBackend {
  Future<void> verifyWorshipTarget(Profile scope, String owner) async {
    if (!monitoring ||
        scope.role == Role.member ||
        (scope.role == Role.mentor && scope.groupId == null)) {
      throw const SessionIssue('Monitoring belum tersedia untuk akses ini.');
    }
    await check(scope);
    var target = client
        .from('profiles')
        .select('id')
        .eq('id', owner)
        .eq('role', 'user')
        .eq('status_akun', 'aktif');
    if (scope.role == Role.mentor) {
      target = target.eq('group_id', scope.groupId!);
    }
    if (await target.maybeSingle() == null) {
      throw const SessionIssue('Anggota di luar cakupan.');
    }
    await check(scope);
  }

  Future<List<Map<String, dynamic>>> logs(
    Profile scope,
    DateTime month, {
    String? person,
  }) async {
    final owner = person ?? scope.id;
    final own = scope.role == Role.member && owner == scope.id;
    if (own) {
      await check(scope);
    } else {
      await verifyWorshipTarget(scope, owner);
    }
    return client
        .from('daily_worship_logs')
        .select(own ? privateWorshipFields : worshipFields)
        .eq('user_id', owner)
        .gte('tanggal', dayKey(DateTime(month.year, month.month)))
        .lt('tanggal', dayKey(DateTime(month.year, month.month + 1)))
        .order('tanggal');
  }

  Future<Map<String, dynamic>> saveLog(
    Profile scope,
    String date,
    Map<String, dynamic> snapshot,
    String? revision,
  ) async {
    member(scope);
    final parsed = parseDay(date);
    final now = DateTime.now();
    if (parsed == null ||
        parsed.isAfter(DateTime(now.year, now.month, now.day))) {
      throw const SessionIssue('Pilih tanggal yang valid hingga hari ini.');
    }
    await check(scope);
    final query = client.from('daily_worship_logs');
    if (revision == null) {
      return query
          .insert({...snapshot, 'user_id': scope.id, 'tanggal': date})
          .select(privateWorshipFields)
          .single();
    }
    final row = await query
        .update(snapshot)
        .eq('user_id', scope.id)
        .eq('tanggal', date)
        .eq('updated_at', revision)
        .select(privateWorshipFields)
        .maybeSingle();
    if (row == null) {
      throw const SessionIssue(
        'Catatan berubah di perangkat lain. Muat ulang sebelum menyimpan.',
      );
    }
    return row;
  }
}
