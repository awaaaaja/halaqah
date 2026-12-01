import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/study/notes_page.dart';
import 'package:halaqah_mobile/features/study/quran_page.dart';
import 'package:halaqah_mobile/features/study/study.dart';
import 'package:halaqah_mobile/features/study/worship.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// MockClient copies `response.request` into the streamed response and the
// postgrest parser dereferences it, so fixtures answering REST calls must
// carry the request they respond to.
http.Response _response(int status, String body, {http.BaseRequest? request}) =>
    http.Response(
      body,
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );

Profile _profile(Role role, {String? group}) => Profile(
  id: role == Role.member ? 'member-self' : '${role.wire}-scope',
  name: 'Fixture ${role.label}',
  role: role,
  status: AccountStatus.active,
  groupId: group,
);

void main() {
  group('worshipScore fixtures', () {
    test('an empty log scores 0', () {
      expect(worshipScore(const {}), 0);
      expect(worshipScore(const {'berhalangan': false, 'bacaan_quran': {}}), 0);
    });

    test('every prayer on time with all extras reaches the 35 maximum', () {
      expect(
        worshipScore(const {
          'shalat_subuh': 'tepat_waktu',
          'shalat_dzuhur': 'tepat_waktu',
          'shalat_ashar': 'tepat_waktu',
          'shalat_maghrib': 'tepat_waktu',
          'shalat_isya': 'tepat_waktu',
          'shalat_dhuha': true,
          'jumlah_rakaat': 40,
          'tahajjud': 'tepat_waktu',
          'bacaan_quran': {'surah': 1, 'ayat_awal': 1, 'ayat_akhir': 7},
        }),
        35,
      );
    });

    test('berhalangan always reports 24,5 regardless of other fields', () {
      expect(
        worshipScore(const {
          'berhalangan': true,
          'shalat_subuh': 'tepat_waktu',
          'tahajjud': 'qadha',
          'bacaan_quran': {'surah': 2},
        }),
        24.5,
      );
    });

    test('terlambat, qadha and rawatib notes do not change the scale', () {
      expect(
        worshipScore(const {
          'shalat_subuh': 'terlambat',
          'shalat_dzuhur': 'qadha',
          'shalat_ashar': 'belum',
          'shalat_maghrib': 'belum',
          'shalat_isya': 'belum',
          'rawatib_qobliyah': {'subuh': true},
          'rawatib_badiyah': {'subuh': true},
          'catatan_harian': 'catatan tidak menambah skor',
        }),
        3,
      );
    });
  });

  group('worshipProgress fixtures', () {
    final rows = [
      const {
        'tanggal': '2026-12-01',
        'shalat_subuh': 'tepat_waktu',
        'shalat_dzuhur': 'tepat_waktu',
        'shalat_ashar': 'tepat_waktu',
        'shalat_maghrib': 'tepat_waktu',
        'shalat_isya': 'tepat_waktu',
        'shalat_dhuha': true,
        'jumlah_rakaat': 2,
        'tahajjud': 'tepat_waktu',
        'bacaan_quran': {'surah': 1},
      },
      const {'tanggal': '2026-12-02', 'berhalangan': true},
    ];

    test('own view averages 35 and 24,5 across recorded days', () {
      final progress = worshipProgress(rows);
      expect(progress.days, 2);
      expect(progress.active, 1);
      expect(progress.mean, 29.75);
    });

    test('monitoring excludes berhalangan days from the mean', () {
      final progress = worshipProgress(rows, monitoring: true);
      expect(progress.days, 2);
      expect(progress.active, 1);
      expect(progress.mean, 35);
    });

    test('a month without logs stays at zero', () {
      final progress = worshipProgress(const [], monitoring: true);
      expect(progress.days, 0);
      expect(progress.active, 0);
      expect(progress.mean, 0);
    });
  });

  group('date guards', () {
    test('dayKey pads every calendar component', () {
      expect(dayKey(DateTime(2026, 1, 5)), '2026-01-05');
      expect(dayKey(DateTime(2026, 12, 31)), '2026-12-31');
    });

    test('parseDay rejects malformed and impossible dates', () {
      expect(parseDay('2026-02-30'), isNull);
      expect(parseDay('2026-13-01'), isNull);
      expect(parseDay('05-01-2026'), isNull);
      expect(parseDay('20260105'), isNull);
      expect(parseDay(''), isNull);
      expect(dayKey(parseDay('2026-01-05')!), '2026-01-05');
    });

    test(
      'saveLog rejects invalid and future dates before any request',
      () async {
        final backend = StudyBackend(
          SupabaseClient(
            'http://127.0.0.1:1',
            'fixture-key',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
        );
        addTearDown(backend.client.dispose);
        final member = _profile(Role.member);
        final tomorrow = dayKey(DateTime.now().add(const Duration(days: 1)));

        await expectLater(
          backend.saveLog(member, '2026-02-30', const {}, null),
          throwsA(
            isA<SessionIssue>().having(
              (error) => error.message,
              'message',
              contains('tanggal yang valid'),
            ),
          ),
        );
        await expectLater(
          backend.saveLog(member, tomorrow, const {}, null),
          throwsA(isA<SessionIssue>()),
        );
        await expectLater(
          backend.saveLog(
            _profile(Role.operator),
            '2026-01-05',
            const {},
            null,
          ),
          throwsA(
            isA<SessionIssue>().having(
              (error) => error.message,
              'message',
              contains('khusus anggota'),
            ),
          ),
        );
      },
    );
  });

  group('monitoring scope guards run before any request', () {
    late StudyBackend personal;
    late StudyBackend monitored;

    setUp(() {
      personal = StudyBackend(
        SupabaseClient(
          'http://127.0.0.1:1',
          'fixture-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
      );
      monitored = StudyBackend(
        SupabaseClient(
          'http://127.0.0.1:1',
          'fixture-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
        monitoring: true,
      );
      addTearDown(personal.client.dispose);
      addTearDown(monitored.client.dispose);
    });

    test(
      'a member never reads another account even with monitoring on',
      () async {
        final member = _profile(Role.member);
        await expectLater(
          monitored.logs(member, DateTime(2026, 12), person: 'someone-else'),
          throwsA(
            isA<SessionIssue>().having(
              (error) => error.message,
              'message',
              contains('Monitoring belum tersedia'),
            ),
          ),
        );
        await expectLater(
          personal.logs(member, DateTime(2026, 12), person: 'someone-else'),
          throwsA(isA<SessionIssue>()),
        );
      },
    );

    test(
      'a mentor without a group and a backend without monitoring are denied',
      () async {
        final mentor = _profile(Role.mentor);
        final operator = _profile(Role.operator);
        await expectLater(
          monitored.logs(mentor, DateTime(2026, 12), person: 'member-x'),
          throwsA(isA<SessionIssue>()),
        );
        await expectLater(
          personal.logs(operator, DateTime(2026, 12), person: 'member-x'),
          throwsA(isA<SessionIssue>()),
        );
        await expectLater(
          personal.logs(operator, DateTime(2026, 12)),
          throwsA(isA<SessionIssue>()),
        );
      },
    );

    test('a member without monitoring cannot list the roster', () async {
      expect(await personal.people(_profile(Role.member)), isEmpty);
      // A mentor with a group reaches the session check, which fails without
      // a signed-in client instead of leaking a roster.
      await expectLater(
        personal.people(_profile(Role.mentor, group: 'g')),
        throwsA(isA<SessionIssue>()),
      );
    });
  });

  group('race edit', () {
    test('saveLog reports a conflict when the stored revision moved on', () async {
      final client = SupabaseClient(
        'https://study-fixture.example.invalid',
        'fixture-key',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          switch ((request.method, request.url.path)) {
            case ('POST', '/auth/v1/token'):
              final payload = base64Url.encode(
                utf8.encode(
                  jsonEncode({
                    'sub': 'member-self',
                    'exp':
                        DateTime.now()
                            .add(const Duration(hours: 1))
                            .millisecondsSinceEpoch ~/
                        1000,
                  }),
                ),
              );
              return _response(
                200,
                jsonEncode({
                  'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.fixture',
                  'refresh_token': 'synthetic-refresh',
                  'expires_in': 3600,
                  'token_type': 'bearer',
                  'user': {
                    'id': 'member-self',
                    'email': 'uji@example.invalid',
                    'app_metadata': <String, dynamic>{},
                    'user_metadata': <String, dynamic>{},
                    'aud': 'authenticated',
                    'created_at': '2026-01-01T00:00:00.000Z',
                  },
                }),
              );
            case ('GET', '/rest/v1/profiles'):
              return _response(
                200,
                '[{"role":"user","status_akun":"aktif","group_id":null}]',
                request: request,
              );
            case ('PATCH', '/rest/v1/daily_worship_logs'):
              // PostgREST answers a mutation whose revision filter matched no
              // row with 406; maybeSingle maps it to null.
              return _response(
                406,
                jsonEncode({
                  'code': 'PGRST116',
                  'details': 'Results contain 0 rows, application/vnd.pgrst.object+json requires 1 row',
                  'hint': null,
                  'message':
                      'JSON object requested, multiple (or no) rows returned',
                }),
                request: request,
              );
            default:
              return fail(
                'Unexpected fixture request: ${request.method} ${request.url.path}',
              );
          }
        }),
      );
      addTearDown(client.dispose);
      await client.auth.signInWithPassword(
        email: 'uji@example.invalid',
        password: 'fixture-only',
      );
      final backend = StudyBackend(client);
      final yesterday = dayKey(
        DateTime.now().subtract(const Duration(days: 1)),
      );
      await expectLater(
        backend.saveLog(_profile(Role.member), yesterday, const {
          'berhalangan': true,
        }, '2026-01-01T00:00:00.000Z'),
        throwsA(
          isA<SessionIssue>().having(
            (error) => error.message,
            'message',
            contains('berubah di perangkat lain'),
          ),
        ),
      );
    });
  });

  group('note tags', () {
    test('tags are trimmed, deduplicated and empty entries dropped', () {
      expect(noteTags(' tafsir ,  kajian ,, tafsir , , Subuh '), [
        'tafsir',
        'kajian',
        'Subuh',
      ]);
      expect(noteTags(''), isEmpty);
      expect(noteTags(' , , '), isEmpty);
    });
  });

  group('quran content', () {
    test('validSurah accepts only 1 to 114', () {
      expect(validSurah(0), isFalse);
      expect(validSurah(1), isTrue);
      expect(validSurah(114), isTrue);
      expect(validSurah(115), isFalse);
      expect(validSurah(-7), isFalse);
    });

    test('invalid surah numbers fail before any request', () async {
      final content = QuranContent(
        client: MockClient((_) async => throw StateError('must not be called')),
        cache: () async => Directory.systemTemp.createTemp('quran-cache'),
      );
      addTearDown(content.close);
      await expectLater(
        content.load(number: 0),
        throwsA(
          isA<SessionIssue>().having(
            (error) => error.message,
            'message',
            contains('di luar rentang'),
          ),
        ),
      );
      await expectLater(
        content.load(tafsir: true),
        throwsA(isA<SessionIssue>()),
      );
    });

    test('a broken connection falls back to the offline cache', () async {
      final dir = Directory.systemTemp.createTempSync('quran-cache-offline');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/equran-v2-surat-1.json')
        ..writeAsStringSync(
          '{"data":{"nomor":1,"nama":"Al-Fatihah","ayat":[{"nomorAyat":1}]}}',
        )
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      var requests = 0;
      final content = QuranContent(
        client: MockClient((_) async {
          requests++;
          throw const SocketException('fixture offline');
        }),
        cache: () async => dir,
      );
      addTearDown(content.close);

      final data = await content.load(number: 1) as Map<String, dynamic>;
      expect(data['nomor'], 1);
      expect(data['nama'], 'Al-Fatihah');
      expect(requests, 1);
    });

    test('a slow service times out and reports the offline message', () async {
      final dir = Directory.systemTemp.createTempSync('quran-cache-slow');
      addTearDown(() => dir.deleteSync(recursive: true));
      final content = QuranContent(
        client: MockClient((_) => Completer<http.Response>().future),
        cache: () async => dir,
        timeout: const Duration(milliseconds: 50),
      );
      addTearDown(content.close);

      await expectLater(
        content.load(number: 1),
        throwsA(
          isA<SessionIssue>().having(
            (error) => error.message,
            'message',
            contains('Sambungkan internet'),
          ),
        ),
      );
    });

    test('an empty payload is treated as unavailable content', () async {
      final dir = Directory.systemTemp.createTempSync('quran-cache-empty');
      addTearDown(() => dir.deleteSync(recursive: true));
      final content = QuranContent(
        client: MockClient((_) async => _response(200, '{"data":{}}')),
        cache: () async => dir,
      );
      addTearDown(content.close);

      await expectLater(
        content.load(number: 3),
        throwsA(
          isA<SessionIssue>().having(
            (error) => error.message,
            'message',
            contains('Sambungkan internet'),
          ),
        ),
      );
    });

    test('a fresh cached surah opens again without another request', () async {
      final dir = Directory.systemTemp.createTempSync('quran-cache-write');
      addTearDown(() => dir.deleteSync(recursive: true));
      final body =
          '{"data":{"nomor":112,"nama":"Al-Ikhlas","ayat":[{"nomorAyat":1}]}}';
      var requests = 0;
      final content = QuranContent(
        client: MockClient((_) async {
          requests++;
          return _response(200, body);
        }),
        cache: () async => dir,
      );
      addTearDown(content.close);

      final data = await content.load(number: 112) as Map<String, dynamic>;
      expect(data['nomor'], 112);
      expect(
        File('${dir.path}/equran-v2-surat-112.json').readAsStringSync(),
        body,
      );
      expect(await content.load(number: 112), data);
      expect(requests, 1);
    });
  });
}
