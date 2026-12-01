import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/session.dart';

final studyProvider = Provider<StudyBackend?>((ref) => null);

Widget studyBack(BuildContext context, Profile profile) => BackButton(
  onPressed: () {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(profile.role.home);
    }
  },
);

String dayKey(DateTime date) => [
  date.year.toString().padLeft(4, '0'),
  date.month.toString().padLeft(2, '0'),
  date.day.toString().padLeft(2, '0'),
].join('-');

DateTime? parseDay(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final date = DateTime.tryParse(value);
  return date != null && date.year > 0 && dayKey(date) == value ? date : null;
}

class StudyBackend {
  StudyBackend(
    this.client, {
    this.monitoring = false,
    this.asa = false,
    this.reports = false,
  });
  final SupabaseClient client;
  final bool monitoring;
  final bool asa;
  final bool reports;

  Future<void> check(Profile scope) async {
    if (client.auth.currentUser?.id != scope.id) {
      throw const SessionIssue('Sesi telah berubah.');
    }
    final row = await client
        .from('profiles')
        .select('role,status_akun,group_id')
        .eq('id', scope.id)
        .maybeSingle();
    if (client.auth.currentUser?.id != scope.id ||
        row?['role'] != scope.role.wire ||
        row?['status_akun'] != 'aktif' ||
        row?['group_id'] != scope.groupId) {
      throw const SessionIssue('Akses telah berubah. Buka kembali halaman.');
    }
  }

  Future<List<Map<String, dynamic>>> people(
    Profile scope, {
    String? group,
    int offset = 0,
  }) async {
    if (scope.role == Role.member ||
        (scope.role == Role.mentor && scope.groupId == null)) {
      return [];
    }
    await check(scope);
    var q = client
        .from('profiles')
        .select('id,nama,group_id,groups(nama_kelompok)')
        .eq('role', 'user')
        .eq('status_akun', 'aktif');
    final limit = scope.role == Role.mentor ? scope.groupId : group;
    if (limit != null) q = q.eq('group_id', limit);
    return q.order('nama').order('id').range(offset, offset + 24);
  }

  void member(Profile scope) {
    if (scope.role != Role.member) {
      throw const SessionIssue('Fitur ini khusus anggota.');
    }
  }
}

String studyError(Object error) => error is SessionIssue
    ? error.message
    : 'Permintaan belum dapat dikonfirmasi. Periksa koneksi dan coba lagi.';
