import '../../core/auth/session.dart';
import 'study.dart';
import 'worship.dart';

typedef MemberScore = ({int? attendance, int? worship});
const rubrics = {
  'sikap_kedisiplinan': 'Sikap dan kedisiplinan',
  'keaktifan': 'Keaktifan',
  'roadmap': 'Roadmap',
  'posttest': 'Posttest',
};
const _periodFields =
    'id,periode,nama_acara,tahun,tanggal,is_active,updated_at';
const _scoreFields =
    'user_id,periode,kehadiran,amalan_yaumi,sikap_kedisiplinan,keaktifan,roadmap,posttest,catatan_mentor,total_nilai,updated_at';

String asaGrade(num total) {
  final rounded = (total * 100).round();
  return rounded >= 9000
      ? 'A'
      : rounded >= 8000
      ? 'B'
      : rounded >= 7000
      ? 'C'
      : 'D';
}

int attendancePercentage(int present, int sessions) =>
    sessions == 0 ? 0 : (present / sessions * 100).round();
int worshipPercentage(Iterable<Map<String, dynamic>> rows) =>
    (worshipProgress(rows).mean / 35 * 100).round();

class AsaPeriod {
  AsaPeriod.fromJson(Map<String, dynamic> row)
    : id = row['id'] as String,
      code = row['periode'] as String,
      name = row['nama_acara'] as String,
      year = row['tahun'] as int,
      active = row['is_active'] == true,
      dates = List<String>.unmodifiable(
        (row['tanggal'] as List?)?.cast<String>() ?? [],
      ),
      revision = row['updated_at'] as String?;
  final String id, code, name;
  final int year;
  final bool active;
  final List<String> dates;
  final String? revision;
}

AsaPeriod activeAsaPeriod(List<AsaPeriod> periods) {
  final active = periods.where((period) => period.active).toList();
  if (active.length != 1 ||
      active.single.dates.isEmpty ||
      active.single.dates.any((date) => parseDay(date) == null)) {
    throw const SessionIssue(
      'Tetapkan satu periode aktif dengan tanggal melalui Pengaturan ASA.',
    );
  }
  return active.single;
}

Map<String, Object?> asaCalculationArguments({
  required String target,
  required AsaPeriod period,
  required Map<String, Object?> changes,
}) {
  final args = <String, Object?>{'p_user_id': target, 'p_periode': period.code};
  for (final field in rubrics.keys) {
    final value = changes[field];
    if (changes.containsKey(field) &&
        (value is! int || value < 0 || value > 100)) {
      throw SessionIssue(
        '${rubrics[field]} perlu nilai eksplisit 0–100 sebelum dihitung.',
      );
    }
    args['p_$field'] = value;
  }
  args['p_catatan_mentor'] = changes['catatan_mentor'];
  return args;
}

extension AsaBackend on StudyBackend {
  Future<void> verifyAsa(Profile scope) async {
    if (!asa) {
      throw const SessionIssue(
        'Penilaian ASA menunggu verifikasi akses server.',
      );
    }
    await check(scope);
  }

  Future<List<AsaPeriod>> periods(Profile scope) async {
    await verifyAsa(scope);
    final rows = <AsaPeriod>[];
    for (var offset = 0; ; offset += 100) {
      final batch = await client
          .from('asa_settings')
          .select(_periodFields)
          .order('tahun', ascending: false)
          .order('id')
          .range(offset, offset + 99);
      rows.addAll(batch.map(AsaPeriod.fromJson));
      if (batch.length < 100) return rows;
    }
  }

  Future<MemberScore?> memberScore(Profile scope, AsaPeriod period) async {
    member(scope);
    await verifyAsa(scope);
    final row = await client
        .from('penilaian_user_view')
        .select('kehadiran,amalan_yaumi')
        .eq('user_id', scope.id)
        .eq('periode', period.code)
        .maybeSingle();
    if (row == null) return null;
    return (
      attendance: row['kehadiran'] as int?,
      worship: row['amalan_yaumi'] as int?,
    );
  }

  Future<void> _target(Profile scope, String target) async {
    if (scope.role == Role.member ||
        (scope.role == Role.mentor && scope.groupId == null)) {
      throw const SessionIssue('Kelompok penilaian belum tersedia.');
    }
    await verifyAsa(scope);
    var query = client
        .from('profiles')
        .select('id')
        .eq('id', target)
        .eq('role', 'user')
        .eq('status_akun', 'aktif');
    if (scope.role == Role.mentor) query = query.eq('group_id', scope.groupId!);
    if (await query.maybeSingle() == null) {
      throw const SessionIssue('Anggota di luar cakupan.');
    }
    await check(scope);
  }

  Future<Map<String, dynamic>?> rubric(
    Profile scope,
    AsaPeriod period,
    String target,
  ) async {
    await _target(scope, target);
    return client
        .from('penilaian_asa')
        .select(_scoreFields)
        .eq('periode', period.code)
        .eq('user_id', target)
        .maybeSingle();
  }

  Future<List<Map<String, dynamic>>> ranking(
    Profile scope,
    AsaPeriod period,
    int offset,
  ) async {
    if (scope.role != Role.operator) {
      throw const SessionIssue('Ranking khusus Super Admin.');
    }
    await verifyAsa(scope);
    return client
        .from('penilaian_asa')
        .select('$_scoreFields,profiles(nama,group_id,groups(nama_kelompok))')
        .eq('periode', period.code)
        .order('total_nilai', ascending: false, nullsFirst: false)
        .order('user_id')
        .range(offset, offset + 24);
  }

  Future<void> calculate(
    Profile scope,
    AsaPeriod period,
    String target,
    Map<String, Object?> changes, {
    Map<String, dynamic>? original,
    bool compare = false,
  }) async {
    if (scope.role != Role.mentor) {
      throw const SessionIssue('Perhitungan ini tersedia untuk Murabbi.');
    }
    final current = activeAsaPeriod(await periods(scope));
    if (current.id != period.id ||
        current.revision != period.revision ||
        current.dates.join(',') != period.dates.join(',')) {
      throw const SessionIssue('Periode aktif telah berubah.');
    }
    if (compare) {
      final latest = await rubric(scope, current, target);
      if (latest?['updated_at'] != original?['updated_at']) {
        throw const SessionIssue(
          'Nilai berubah. Buka ulang sebelum menyimpan.',
        );
      }
    }
    final args = asaCalculationArguments(
      target: target,
      period: current,
      changes: changes,
    );
    await _target(scope, target);
    await client.rpc<void>('calculate_penilaian', params: args);
  }

  Future<void> savePeriod(
    Profile scope,
    AsaPeriod? existing,
    String code,
    String name,
    int? year,
    List<String> dates,
  ) async {
    if (scope.role != Role.operator) {
      throw const SessionIssue('Pengaturan periode khusus Super Admin.');
    }
    if (code.isEmpty ||
        name.isEmpty ||
        year == null ||
        year < 1900 ||
        year > 9999 ||
        dates.isEmpty ||
        dates.any((day) => parseDay(day) == null)) {
      throw const SessionIssue(
        'Isi kode, nama acara, tahun, dan daftar tanggal yang valid.',
      );
    }
    await verifyAsa(scope);
    final unique = dates.toSet().toList()..sort();
    final payload = {
      'periode': existing?.code ?? code,
      'nama_acara': name,
      'tahun': year,
      'tanggal': unique,
    };
    final table = client.from('asa_settings');
    if (existing == null) {
      await table
          .insert({...payload, 'is_active': false})
          .select('id')
          .single();
    } else {
      var query = table
          .update({
            ...payload,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', existing.id);
      if (existing.revision != null) {
        query = query.eq('updated_at', existing.revision!);
      }
      if (await query.select('id').maybeSingle() == null) {
        throw const SessionIssue('Periode telah berubah. Muat ulang.');
      }
    }
  }

  Future<void> setPeriodActive(
    Profile scope,
    AsaPeriod period,
    bool value,
  ) async {
    if (scope.role != Role.operator) {
      throw const SessionIssue('Pengaturan periode khusus Super Admin.');
    }
    await verifyAsa(scope);
    if (value) {
      await client.rpc<void>(
        'set_active_asa_period',
        params: {'p_id': period.id},
      );
      return;
    }
    var query = client
        .from('asa_settings')
        .update({
          'is_active': value,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', period.id);
    if (period.revision != null) {
      query = query.eq('updated_at', period.revision!);
    }
    if (await query.select('id').maybeSingle() == null) {
      throw const SessionIssue('Periode telah berubah. Muat ulang.');
    }
  }
}
