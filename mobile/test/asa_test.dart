import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/study/asa.dart';
import 'package:halaqah_mobile/features/study/study.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

AsaPeriod makePeriod({
  String code = 'ASA-FIXTURE',
  List<String> dates = const ['2026-06-16'],
  bool active = true,
}) => AsaPeriod.fromJson({
  'id': code,
  'periode': code,
  'nama_acara': 'ASA Uji',
  'tahun': 2026,
  'tanggal': dates,
  'is_active': active,
});

void main() {
  final fixture = jsonDecode(
    File('tool/asa_fixture.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final expected = fixture['expected'] as Map;
  final groupSessions = fixture['sessions'] as List;
  final logs = [
    (fixture['fullLog'] as Map).cast<String, dynamic>(),
    {'berhalangan': true},
  ];
  final period = makePeriod();

  test(
    'ASA stays disabled by default and cross-role reads stop before HTTP',
    () async {
      final client = SupabaseClient(
        'https://asa-fixture.example.invalid',
        'fixture-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((_) async => fail('ASA request outside scope')),
      );
      addTearDown(client.dispose);
      const member = Profile(
        id: 'fixture',
        name: 'Anggota Uji',
        role: Role.member,
        status: AccountStatus.active,
      );
      expect(StudyBackend(client).asa, isFalse);
      final blocked = throwsA(isA<SessionIssue>());
      await expectLater(StudyBackend(client).periods(member), blocked);
      await expectLater(
        StudyBackend(client, asa: true).ranking(member, period, 0),
        blocked,
      );
      await expectLater(
        StudyBackend(client, asa: true).rubric(member, period, 'other'),
        blocked,
      );
      await expectLater(
        StudyBackend(client, asa: true).calculate(member, period, 'other', {}),
        blocked,
      );
    },
  );

  test('member read requests only its two automatic scores and preserves null/zero', () async {
    const id = 'fixture-member';
    final payload = base64Url.encode(
      utf8.encode(jsonEncode({'sub': id, 'exp': 4102444800})),
    );
    final client = SupabaseClient(
      'https://asa-fixture.example.invalid',
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        final path = request.url.path;
        final Object response;
        if (path == '/auth/v1/token') {
          response = {
            'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.fixture',
            'refresh_token': 'fixture-refresh',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': {
              'id': id,
              'aud': 'authenticated',
              'app_metadata': {},
              'user_metadata': {},
              'created_at': '2026-01-01T00:00:00Z',
            },
          };
        } else if (path == '/rest/v1/profiles') {
          response = [
            {'role': 'user', 'status_akun': 'aktif', 'group_id': null},
          ];
        } else {
          expect(path, '/rest/v1/penilaian_user_view');
          expect(request.url.queryParameters['user_id'], 'eq.$id');
          expect(request.url.queryParameters['periode'], 'eq.${period.code}');
          expect(
            request.url.queryParameters['select'],
            'kehadiran,amalan_yaumi',
          );
          response = [
            {'kehadiran': 0, 'amalan_yaumi': null},
          ];
        }
        return http.Response(
          jsonEncode(response),
          200,
          request: request,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    addTearDown(client.dispose);
    await client.auth.signInWithPassword(
      email: 'fixture@example.invalid',
      password: 'fixture-only',
    );
    final result = await StudyBackend(client, asa: true).memberScore(
      const Profile(
        id: id,
        name: 'Anggota Uji',
        role: Role.member,
        status: AccountStatus.active,
      ),
      period,
    );
    expect(result, (attendance: 0, worship: null));
  });

  test('Dart shares the SQL replay fixtures for per-session attendance and daily worship', () {
    expect(
      attendancePercentage(
        groupSessions.where((row) => row['present'] == true).length,
        groupSessions.length,
      ),
      expected['attendance'],
    );
    expect(attendancePercentage(0, 0), expected['afterMove']);
    expect(worshipPercentage(logs), expected['worship']);
    expect(worshipPercentage([]), 0);
  });

  test('grade thresholds include the exact cutoff', () {
    for (final [num total, String expected]
        in (fixture['grades'] as List).cast<List>()) {
      expect(asaGrade(total), expected, reason: 'score $total');
    }
  });

  test(
    'rejects no active period, more than one active period and invalid dates',
    () {
      final issue = throwsA(isA<SessionIssue>());
      expect(() => activeAsaPeriod([]), issue);
      expect(
        () => activeAsaPeriod([period, makePeriod(code: 'SECOND')]),
        issue,
      );
      expect(() => activeAsaPeriod([makePeriod(dates: [])]), issue);
      expect(
        () => activeAsaPeriod([
          makePeriod(dates: ['2026-02-30']),
        ]),
        issue,
      );
      expect(
        activeAsaPeriod([period, makePeriod(active: false)]),
        same(period),
      );
    },
  );

  test('sends null for unedited rubric fields and preserves explicit zero', () {
    Map<String, Object?> args(Map<String, Object?> changes) =>
        asaCalculationArguments(
          target: 'fixture-member',
          period: period,
          changes: changes,
        );
    expect(args({})['p_posttest'], isNull);
    expect(args({'roadmap': 90})['p_posttest'], isNull);
    expect(args({'posttest': 0})['p_posttest'], 0);
    expect(args({})['p_sikap_kedisiplinan'], isNull);
    expect(() => args({'posttest': 101}), throwsA(isA<SessionIssue>()));
  });
}
