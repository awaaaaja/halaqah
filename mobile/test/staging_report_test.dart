import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/study/attendance_report_page.dart';
import 'package:halaqah_mobile/features/study/report.dart';
import 'package:halaqah_mobile/features/study/study.dart';
import 'package:http/io_client.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final config = Platform.environment;
  final http = config['STAGING_OUTPUT'] == null ? null : IOClient(HttpClient());
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'staging exports using the Flutter report pipeline',
    () async {
      final client = SupabaseClient(
        config['STAGING_URL']!,
        config['STAGING_KEY']!,
        httpClient: http,
      );
      addTearDown(() => http?.close());
      addTearDown(client.dispose);
      final login = await client.auth.signInWithPassword(
        email: config['STAGING_EMAIL'],
        password: config['STAGING_PASSWORD']!,
      );
      final scope = Profile(
        id: login.user!.id,
        name: 'QA Operator',
        role: Role.operator,
        status: AccountStatus.active,
      );
      final backend = StudyBackend(client, reports: true);
      final fonts = await loadReportFonts();
      final day = config['STAGING_REPORT_DAY']!;
      final group = config['STAGING_GROUP']!;
      final directory = config['STAGING_OUTPUT']!;
      for (final (name, groupId, status, sessions, checkIns, rows) in [
        ('all', null, null, 3, 3, 4),
        ('group', group, null, 2, 2, 3),
        ('status', group, 'izin', 1, 1, 1),
        ('empty', group, 'alpa', 0, 0, 0),
      ]) {
        final report = await fetchAttendanceReport(backend, scope, (
          from: day,
          until: day,
          group: groupId,
          groupLabel: groupId == null ? 'Semua' : 'Grup QA A',
          status: status,
        ));
        expect(report.sessions, sessions, reason: name);
        expect(report.recorded, checkIns, reason: name);
        expect(report.file.rows.length, rows, reason: name);
        if (rows == 0) continue;
        await File('$directory/flutter-$name.xlsx').writeAsBytes(
          await encodeReport((report.file, ReportType.xlsx, null)),
        );
        await File('$directory/flutter-$name.pdf').writeAsBytes(
          await encodeReport((report.file, ReportType.pdf, fonts)),
        );
        await File('$directory/flutter-$name.json').writeAsString(
          jsonEncode(
            report.file.rows.map((row) => row.take(7).toList()).toList(),
          ),
        );
      }
    },
    skip: config['STAGING_OUTPUT'] == null,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
