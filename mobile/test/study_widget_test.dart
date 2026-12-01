import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/study/notes_page.dart';
import 'package:halaqah_mobile/features/study/quran_page.dart';
import 'package:halaqah_mobile/features/study/study.dart';
import 'package:halaqah_mobile/features/study/worship.dart';
import 'package:halaqah_mobile/features/study/worship_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _memberId = '10000000-0000-4000-8000-000000000001';
const _operatorId = '10000000-0000-4000-8000-000000000004';

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

Profile _member() => const Profile(
  id: _memberId,
  name: 'Anggota Uji',
  role: Role.member,
  status: AccountStatus.active,
);

Profile _operator() => const Profile(
  id: _operatorId,
  name: 'Pengelola Uji',
  role: Role.operator,
  status: AccountStatus.active,
);

http.Response _json(int status, Object body) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// MockClient copies `response.request` into the streamed response and the
/// postgrest parser dereferences it, so every fixture response is rebuilt
/// against the request it answers.
MockClient _mock(
  FutureOr<http.Response> Function(http.Request request) handler,
) => MockClient((request) async {
  final response = await handler(request);
  return http.Response.bytes(
    response.bodyBytes,
    response.statusCode,
    request: request,
    headers: response.headers,
  );
});

String _label(DateTime month) =>
    '${_monthNames[month.month - 1]} ${month.year}';

http.Response _session(String sub) {
  final payload = base64Url.encode(
    utf8.encode(
      jsonEncode({
        'sub': sub,
        'exp':
            DateTime.now()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
      }),
    ),
  );
  return _json(200, {
    'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.fixture',
    'refresh_token': 'fixture-refresh',
    'expires_in': 3600,
    'token_type': 'bearer',
    'user': {
      'id': sub,
      'email': 'uji@example.invalid',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00.000Z',
    },
  });
}

/// Shared routes: session, profile re-check and the sign-out endpoint.
MockClient _routes({
  required String sub,
  required http.Response Function(http.Request request) rest,
}) => _mock((request) async {
  if (request.method == 'POST' && request.url.path == '/auth/v1/token') {
    return _session(sub);
  }
  if (request.method == 'POST' && request.url.path == '/auth/v1/logout') {
    return http.Response('', 204);
  }
  if (request.method == 'GET' && request.url.path == '/auth/v1/user') {
    return _json(200, {
      'id': sub,
      'email': 'uji@example.invalid',
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00.000Z',
    });
  }
  if (request.url.path == '/rest/v1/profiles') {
    return _json(200, [
      {'role': 'user', 'status_akun': 'aktif', 'group_id': null},
    ]);
  }
  return rest(request);
});

Future<SupabaseClient> _fixtureClient(
  WidgetTester tester,
  MockClient routes, {
  bool signedIn = true,
}) async {
  // Supabase starts a real JSON isolate even with an in-memory HTTP fixture.
  // Initialize it outside the widget test's fake clock so disposal can finish.
  final client = (await tester.runAsync(() async {
    final fixture = SupabaseClient(
      'https://study-fixture.example.invalid',
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      realtimeClientOptions: RealtimeClientOptions(
        transport: (_, _) => throw const SocketException('Offline fixture'),
      ),
      httpClient: routes,
    );
    addTearDown(fixture.dispose);
    if (signedIn) {
      await fixture.auth.signInWithPassword(
        email: 'uji@example.invalid',
        password: 'fixture-only',
      );
    }
    return fixture;
  }))!;
  return client;
}

/// The pumped WorshipPage subscribes to Realtime; close the channel and the
/// socket explicitly so no reconnect/leave timers survive the test.
Future<void> _closeRealtime(WidgetTester tester, SupabaseClient client) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  await client.realtime.disconnect();
  await tester.pump();
}

/// TextFormFields do not expose their `labelText`, so the label rendered by
/// the InputDecorator identifies the field.
Finder _field(String label) => find.widgetWithText(TextFormField, label);

/// Drags [target] into a tappable position inside the topmost list.
Future<void> _scrollToHit(WidgetTester tester, Finder target) async {
  final list = find.byType(ListView).first;
  for (var i = 0; i < 12 && target.hitTestable().evaluate().isEmpty; i += 1) {
    await tester.drag(list, const Offset(0, -400));
    await tester.pumpAndSettle();
  }
  expect(
    target.hitTestable(),
    findsOneWidget,
    reason: 'expected $target to become tappable',
  );
}

({String gte, String lt}) _monthRange(Uri url) {
  final range = url.queryParametersAll['tanggal'] ?? const <String>[];
  return (
    gte: range
        .firstWhere(
          (value) => value.startsWith('gte.'),
          orElse: () => 'gte.0001-01-01',
        )
        .substring(4),
    lt: range
        .firstWhere(
          (value) => value.startsWith('lt.'),
          orElse: () => 'lt.9999-12-31',
        )
        .substring(3),
  );
}

void main() {
  group('amalan calendar', () {
    testWidgets('progress, missing days and month navigation', (tester) async {
      final now = DateTime.now();
      final monthPrefix =
          '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}';
      final fixture = <Map<String, dynamic>>[
        {
          'tanggal': dayKey(now),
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
        {
          'tanggal': dayKey(DateTime(now.year, now.month, now.day + 1)),
          'berhalangan': true,
        },
      ];
      final visible = fixture
          .where((row) => (row['tanggal'] as String).startsWith(monthPrefix))
          .toList();
      final progress = worshipProgress(visible);

      final client = await _fixtureClient(
        tester,
        _routes(
          sub: _memberId,
          rest: (request) {
            expect(request.method, 'GET');
            expect(request.url.path, '/rest/v1/daily_worship_logs');
            expect(request.url.queryParameters['user_id'], 'eq.$_memberId');
            final range = _monthRange(request.url);
            return _json(
              200,
              visible.where((row) {
                final date = row['tanggal'] as String;
                return date.compareTo(range.gte) >= 0 &&
                    date.compareTo(range.lt) < 0;
              }).toList(),
            );
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: WorshipPage(StudyBackend(client), _member())),
      );
      await tester.pumpAndSettle();

      expect(
        find.text(
          '${progress.days} hari tercatat · '
          '${progress.mean.toStringAsFixed(1)}/35',
        ),
        findsOneWidget,
      );
      expect(
        find.text('${progress.active} hari tanpa halangan'),
        findsOneWidget,
      );
      expect(find.text(_label(now)), findsOneWidget);
      expect(
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (widget) =>
                    widget is IconButton &&
                    widget.tooltip == 'Bulan berikutnya',
              ),
            )
            .onPressed,
        isNull,
      );

      await tester.tap(find.byTooltip('Bulan sebelumnya'));
      await tester.pumpAndSettle();
      final previous = DateTime(now.year, now.month - 1);
      expect(find.text(_label(previous)), findsOneWidget);
      expect(find.text('0 hari tercatat · 0.0/35'), findsOneWidget);
      expect(find.text('0 hari tanpa halangan'), findsOneWidget);
      expect(find.text('Belum tercatat'), findsWidgets);

      await tester.tap(find.byTooltip('Bulan berikutnya'));
      await tester.pumpAndSettle();
      expect(find.text(_label(now)), findsOneWidget);
      expect(
        find.text(
          '${progress.days} hari tercatat · '
          '${progress.mean.toStringAsFixed(1)}/35',
        ),
        findsOneWidget,
      );

      await _closeRealtime(tester, client);
    });

    testWidgets('editor previews the score and saves the chosen day', (
      tester,
    ) async {
      final now = DateTime.now();
      final chosenDate = dayKey(DateTime(now.year, now.month));
      final saved = <Map<String, dynamic>>[];
      Map<String, dynamic>? insertBody;

      final client = await _fixtureClient(
        tester,
        _routes(
          sub: _memberId,
          rest: (request) {
            switch ((request.method, request.url.path)) {
              case ('GET', '/rest/v1/daily_worship_logs'):
                final range = _monthRange(request.url);
                return _json(
                  200,
                  saved.where((row) {
                    final date = row['tanggal'] as String;
                    return date.compareTo(range.gte) >= 0 &&
                        date.compareTo(range.lt) < 0;
                  }).toList(),
                );
              case ('POST', '/rest/v1/daily_worship_logs'):
                insertBody = jsonDecode(request.body) as Map<String, dynamic>;
                final row = <String, dynamic>{
                  ...insertBody!,
                  'updated_at': '2026-12-01T00:00:00.000Z',
                };
                saved.add(row);
                return _json(201, row);
              default:
                return fail(
                  'Unexpected fixture request: '
                  '${request.method} ${request.url.path}',
                );
            }
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: WorshipPage(StudyBackend(client), _member())),
      );
      await tester.pumpAndSettle();
      expect(find.text('0 hari tercatat · 0.0/35'), findsOneWidget);
      expect(find.text('Belum tercatat'), findsWidgets);

      await tester.tap(find.text('Belum tercatat').first);
      await tester.pumpAndSettle();
      expect(find.text('Skor 0.0/35'), findsOneWidget);

      await tester.tap(find.text('Berhalangan'));
      await tester.pump();
      expect(find.text('Skor 24.5/35'), findsOneWidget);

      final save = find.widgetWithText(FilledButton, 'Simpan');
      await _scrollToHit(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(insertBody, isNotNull);
      expect(insertBody!['user_id'], _memberId);
      expect(insertBody!['tanggal'], chosenDate);
      expect(find.text('Skor 0.0/35'), findsNothing);
      expect(find.text('Berhalangan · 24,5/35'), findsOneWidget);

      await _closeRealtime(tester, client);
    });
  });

  group('catatan', () {
    testWidgets('list stays scoped and filters by search, tag and date', (
      tester,
    ) async {
      final notes = <Map<String, dynamic>>[
        {
          'id': 'note-1',
          'tanggal': '2026-11-20',
          'materi': 'Kajian Tafsir',
          'isi_catatan': 'Isi tafsir sintetis',
          'lokasi': 'Masjid Uji',
          'pemateri': 'Ustadz Uji',
          'tags': ['tafsir'],
          'updated_at': '2026-11-20T10:00:00.000Z',
        },
        {
          'id': 'note-2',
          'tanggal': '2026-12-01',
          'materi': 'Halaqah Rutin',
          'isi_catatan': 'Isi halaqah bersama murabbi',
          'lokasi': 'Ruang liqa',
          'pemateri': 'Murabbi',
          'tags': ['halaqah'],
          'updated_at': '2026-12-01T10:00:00.000Z',
        },
      ];
      final noteRequests = <Uri>[];

      final client = await _fixtureClient(
        tester,
        _routes(
          sub: _memberId,
          rest: (request) {
            noteRequests.add(request.url);
            expect(request.method, 'GET');
            expect(request.url.path, '/rest/v1/notes');
            final params = request.url.queryParameters;
            expect(params['user_id'], 'eq.$_memberId');
            if (params.containsKey('tags')) {
              expect(params['tags'], 'cs.{"halaqah"}');
              return _json(
                200,
                notes
                    .where((note) => (note['tags'] as List).contains('halaqah'))
                    .toList(),
              );
            }
            if (params.containsKey('tanggal')) {
              final date = params['tanggal']!.substring(3);
              return _json(
                200,
                notes.where((note) => note['tanggal'] == date).toList(),
              );
            }
            if (params.containsKey('or')) {
              final term =
                  RegExp(r'ilike\."%([^%]*)%"')
                      .firstMatch(params['or']!)
                      ?.group(1)
                      ?.toLowerCase() ??
                  '';
              return _json(
                200,
                notes.where((note) {
                  final haystack =
                      '${note['materi']} ${note['isi_catatan']} ${note['lokasi']}'
                          .toLowerCase();
                  return haystack.contains(term);
                }).toList(),
              );
            }
            return _json(200, notes);
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: NotesPage(StudyBackend(client), _member())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kajian Tafsir'), findsOneWidget);
      expect(find.text('Halaqah Rutin'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'tafsir');
      await tester.tap(find.byTooltip('Cari'));
      await tester.pumpAndSettle();
      expect(find.text('Kajian Tafsir'), findsOneWidget);
      expect(find.text('Halaqah Rutin'), findsNothing);

      await tester.enterText(find.byType(TextField), '#halaqah');
      await tester.tap(find.byTooltip('Cari'));
      await tester.pumpAndSettle();
      expect(find.text('Halaqah Rutin'), findsOneWidget);
      expect(find.text('Kajian Tafsir'), findsNothing);
      expect(noteRequests.last.queryParameters['tags'], 'cs.{"halaqah"}');

      await tester.enterText(find.byType(TextField), '2026-11-20');
      await tester.tap(find.byTooltip('Cari'));
      await tester.pumpAndSettle();
      expect(find.text('Kajian Tafsir'), findsOneWidget);
      expect(noteRequests.last.queryParameters['tanggal'], 'eq.2026-11-20');

      await tester.enterText(find.byType(TextField), 'halaqah');
      await tester.tap(find.byTooltip('Cari'));
      await tester.pumpAndSettle();
      expect(find.text('Halaqah Rutin'), findsOneWidget);

      for (final uri in noteRequests) {
        expect(uri.queryParameters['user_id'], 'eq.$_memberId');
      }
    });

    testWidgets('failed save keeps the draft, update and delete are confirmed', (
      tester,
    ) async {
      final notes = <Map<String, dynamic>>[
        {
          'id': 'note-1',
          'tanggal': '2026-11-20',
          'materi': 'Kajian Tafsir',
          'isi_catatan': 'Isi tafsir sintetis',
          'lokasi': 'Masjid Uji',
          'pemateri': 'Ustadz Uji',
          'tags': ['tafsir'],
          'updated_at': '2026-11-20T10:00:00.000Z',
        },
      ];
      var insertFails = true;
      var deletes = 0;
      var updates = 0;

      final client = await _fixtureClient(
        tester,
        _routes(
          sub: _memberId,
          rest: (request) {
            expect(request.url.path, '/rest/v1/notes');
            switch (request.method) {
              case 'GET':
                final params = request.url.queryParameters;
                expect(params['user_id'], 'eq.$_memberId');
                if (params.containsKey('id')) {
                  final id = params['id']!.substring(3);
                  return _json(
                    200,
                    notes.where((note) => note['id'] == id).toList(),
                  );
                }
                return _json(200, notes);
              case 'POST':
                final body = jsonDecode(request.body) as Map<String, dynamic>;
                expect(body['user_id'], _memberId);
                if (insertFails) {
                  return _json(500, {
                    'message': 'fixture insert gagal',
                    'code': 'XX000',
                    'details': null,
                    'hint': null,
                  });
                }
                final note = <String, dynamic>{
                  ...body,
                  'updated_at': '2026-12-01T12:00:00.000Z',
                };
                notes.add(note);
                return _json(201, note);
              case 'PATCH':
                updates++;
                expect(request.url.queryParameters['user_id'], 'eq.$_memberId');
                final id = request.url.queryParameters['id']!.substring(3);
                final updateBody =
                    jsonDecode(request.body) as Map<String, dynamic>;
                final index = notes.indexWhere((note) => note['id'] == id);
                notes[index] = {...notes[index], ...updateBody};
                return _json(200, notes[index]);
              case 'DELETE':
                deletes++;
                expect(request.url.queryParameters['user_id'], 'eq.$_memberId');
                final id = request.url.queryParameters['id']!.substring(3);
                notes.removeWhere((note) => note['id'] == id);
                return _json(200, {'id': id});
              default:
                return fail(
                  'Unexpected fixture request: '
                  '${request.method} ${request.url.path}',
                );
            }
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: NotesPage(StudyBackend(client), _member())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kajian Tafsir'), findsOneWidget);

      await tester.tap(find.byTooltip('Tambah'));
      await tester.pumpAndSettle();
      expect(find.text('Catatan baru'), findsOneWidget);

      await tester.enterText(_field('Materi'), 'Draft halaqah');
      await tester.enterText(_field('Isi catatan'), 'Isi draft halaqah');
      final save = find.widgetWithText(FilledButton, 'Simpan');
      await _scrollToHit(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Permintaan belum dapat dikonfirmasi. Periksa koneksi dan coba lagi.',
        ),
        findsOneWidget,
      );
      expect(find.text('Draft halaqah'), findsOneWidget);
      expect(find.text('Catatan baru'), findsOneWidget);

      insertFails = false;
      await _scrollToHit(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.text('Catatan baru'), findsNothing);
      expect(find.text('Draft halaqah'), findsOneWidget);

      await tester.tap(find.text('Draft halaqah'));
      await tester.pumpAndSettle();
      expect(find.text('Detail catatan'), findsOneWidget);
      await tester.enterText(_field('Materi'), 'Materi diperbarui');
      await _scrollToHit(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(updates, 1);
      expect(find.text('Detail catatan'), findsNothing);
      expect(find.text('Materi diperbarui'), findsOneWidget);

      await tester.tap(find.text('Materi diperbarui'));
      await tester.pumpAndSettle();
      expect(find.text('Detail catatan'), findsOneWidget);
      await tester.tap(find.byTooltip('Hapus catatan'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus catatan?'), findsOneWidget);
      expect(deletes, 0);
      await tester.tap(find.widgetWithText(TextButton, 'Batal'));
      await tester.pumpAndSettle();
      expect(find.text('Hapus catatan?'), findsNothing);
      expect(deletes, 0);

      await tester.tap(find.byTooltip('Hapus catatan'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Hapus'));
      await tester.pumpAndSettle();
      expect(deletes, 1);
      expect(find.text('Detail catatan'), findsNothing);
      expect(find.text('Materi diperbarui'), findsNothing);
    });

    testWidgets('a non-member profile never reaches catatan data', (
      tester,
    ) async {
      var requests = 0;
      final client = await _fixtureClient(
        tester,
        _mock((request) async {
          requests++;
          return _json(500, {'message': 'unexpected'});
        }),
        signedIn: false,
      );

      await tester.pumpWidget(
        MaterialApp(home: NotesPage(StudyBackend(client), _operator())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Daftar belum dapat dimuat.'), findsOneWidget);
      expect(find.text('Coba lagi'), findsOneWidget);
      expect(requests, 0);
    });

    testWidgets('logout blocks the next catatan read', (tester) async {
      final client = await _fixtureClient(
        tester,
        _routes(
          sub: _memberId,
          rest: (request) {
            expect(request.url.path, '/rest/v1/notes');
            return _json(200, [
              {
                'id': 'note-1',
                'tanggal': '2026-12-01',
                'materi': 'Kajian Tafsir',
                'isi_catatan': 'Isi sintetis',
                'lokasi': 'Masjid Uji',
                'pemateri': 'Ustadz Uji',
                'tags': <String>[],
                'updated_at': '2026-12-01T10:00:00.000Z',
              },
            ]);
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(home: NotesPage(StudyBackend(client), _member())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Kajian Tafsir'), findsOneWidget);

      await client.auth.signOut();
      await tester.tap(find.byTooltip('Muat ulang'));
      await tester.pumpAndSettle();
      expect(find.text('Daftar belum dapat dimuat.'), findsOneWidget);
    });
  });

  group('quran reader', () {
    testWidgets('RTL text, tafsir, empty audio status and bookmark', (
      tester,
    ) async {
      final content = QuranContent(
        client: _mock((request) {
          switch ((request.method, request.url.host, request.url.path)) {
            case ('GET', 'equran.id', '/api/v2/surat'):
              return _json(200, {
                'data': [
                  {
                    'nomor': 1,
                    'namaLatin': 'Al-Fatihah',
                    'nama': 'الفاتحة',
                    'arti': 'Pembuka',
                  },
                  {
                    'nomor': 112,
                    'namaLatin': 'Al-Ikhlas',
                    'nama': 'الإخلاص',
                    'arti': 'Ikhlas',
                  },
                ],
              });
            case ('GET', 'equran.id', '/api/v2/surat/1'):
              return _json(200, {
                'data': {
                  'nomor': 1,
                  'nama': 'الفاتحة',
                  'audioFull': <String, dynamic>{},
                  'ayat': [
                    {
                      'nomorAyat': 1,
                      'teksArab': 'بِسْمِ اللَّهِ الرَّحْمَنِ',
                      'teksLatin': 'Bismillah',
                      'teksIndonesia': 'Dengan nama Allah',
                      'audio': <String, dynamic>{},
                    },
                    {
                      'nomorAyat': 2,
                      'teksArab': 'الْحَمْدُ لِلَّهِ',
                      'teksLatin': 'Alhamdulillah',
                      'teksIndonesia': 'Segala puji bagi Allah',
                      'audio': <String, dynamic>{},
                    },
                  ],
                },
              });
            case ('GET', 'equran.id', '/api/v2/tafsir/1'):
              return _json(200, {
                'data': {
                  'nomor': 1,
                  'tafsir': [
                    {'ayat': 1, 'teks': 'Tafsir sintetis ayat 1'},
                  ],
                },
              });
            default:
              return _json(404, {'message': 'unexpected'});
          }
        }),
        cache: () async => throw const FileSystemException('Cache unavailable'),
      );
      addTearDown(content.close);

      final client = await _fixtureClient(
        tester,
        _routes(
          sub: _memberId,
          rest: (request) {
            if (request.url.path == '/rest/v1/quran_bookmarks') {
              if (request.method == 'GET') {
                return _json(200, [
                  {'ayat_nomor': 2},
                ]);
              }
              final body = jsonDecode(request.body) as Map<String, dynamic>;
              return _json(201, {'ayat_nomor': body['ayat_nomor']});
            }
            return _json(500, {'message': 'unexpected'});
          },
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: QuranPage(StudyBackend(client), _member(), content: content),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Al-Fatihah'), findsOneWidget);
      expect(find.text('Al-Ikhlas'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('الفاتحة')).textDirection,
        TextDirection.rtl,
      );

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump();
      expect(find.text('Surat tidak ditemukan.'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'al-ikhl');
      await tester.pump();
      expect(find.text('Al-Ikhlas'), findsOneWidget);
      expect(find.text('Al-Fatihah'), findsNothing);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await tester.tap(find.text('Al-Fatihah'));
      await tester.pumpAndSettle();

      expect(find.text('Lanjut ayat 2'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.text('بِسْمِ اللَّهِ الرَّحْمَنِ'))
            .textDirection,
        TextDirection.rtl,
      );
      expect(find.text('Dengan nama Allah'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Putar surat'));
      await tester.pump();
      expect(find.text('Audio qari ini belum tersedia.'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, 'Tafsir'));
      await tester.pumpAndSettle();
      expect(find.text('Tafsir sintetis ayat 1'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, 'Tafsir'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Simpan ayat 1'));
      await tester.pumpAndSettle();
      expect(find.text('Bookmark ayat 1 tersimpan.'), findsOneWidget);
      expect(find.text('Lanjut ayat 1'), findsOneWidget);
    });
  });
}
