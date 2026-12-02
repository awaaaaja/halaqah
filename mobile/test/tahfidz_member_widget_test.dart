import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/app/app.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_models.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_quran_index.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show FakeAuth;

void main() {
  test('Quran preview uses the real boundaries for nonconsecutive juz', () {
    expect(tahfidzJuzPreview({30, 2}), [
      'Juz 2 · 2:142–2:252 · 111 ayat',
      'Juz 30 · 78:1–114:6 · 564 ayat',
    ]);
    expect(tahfidzOrdinal(114, 6), 6236);
  });
  const sessionId = '00000000-0000-4000-8000-000000000008';
  final saved = tahfidzObject(
    jsonDecode(File('tool/tahfidz_history_fixture.json').readAsStringSync()),
  );
  final wire = tahfidzObject(saved['page']);
  const capabilities = {
    'contract_version': 1,
    'enabled': true,
    'can_target': true,
    'can_pair': true,
    'can_exam': false,
    'can_monitor': false,
    'history_readable': true,
  };
  const session = {
    'session_id': sessionId,
    'status': 'paired',
    'perspective': 'listener',
    'assessment_mode': 'listening',
    'revision': 1,
    'ayahs': [
      {'surah_no': 2, 'ayah_no': 139},
    ],
  };

  Future<void> open(
    WidgetTester tester,
    Role role,
    String path,
    Future<Object?> Function(String, TahfidzJson?) rpc,
  ) async {
    final auth = FakeAuth()..enter('fixture-member', role);
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          tahfidzRepositoryProvider.overrideWithValue(
            SupabaseTahfidzRepository.withRpc(rpc),
          ),
        ],
        child: HalaqahApp(
          allowSignup: false,
          allowEmailChange: false,
          initialLocation: path,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mentor deep link redirects before reading a member session', (
    tester,
  ) async {
    final calls = <String>[];
    await open(tester, Role.mentor, '/anggota/hafalan/sesi?id=$sessionId', (
      name,
      _,
    ) async {
      calls.add(name);
      return capabilities;
    });
    expect(calls, everyElement('tahfidz_get_capabilities_v1'));
    expect(find.text('Murabbi'), findsOneWidget);
  });

  testWidgets('history can be opened with feature off and uses shared cursor', (
    tester,
  ) async {
    TahfidzJson? second;
    final off = {
      ...capabilities,
      'enabled': false,
      'can_target': false,
      'can_pair': false,
    };
    await open(tester, Role.member, '/anggota/hafalan/riwayat', (
      name,
      args,
    ) async {
      if (name == 'tahfidz_get_capabilities_v1') return off;
      if (args?['p_cursor'] == null) return wire;
      second = args;
      return {...wire, 'items': [], 'next_cursor': null};
    });
    expect(find.text('Riwayat Tahfidz'), findsOneWidget);
    await tester.tap(find.text('Muat berikutnya'));
    await tester.pumpAndSettle();
    expect(second?['p_cursor'], wire['next_cursor']);
    expect(find.text('Muat berikutnya'), findsNothing);
  });

  testWidgets('claim retries the same request and opens scoped session', (
    tester,
  ) async {
    final requests = <String>[];
    await open(tester, Role.member, '/anggota/hafalan/simak', (
      name,
      args,
    ) async {
      switch (name) {
        case 'tahfidz_get_capabilities_v1':
          return capabilities;
        case 'tahfidz_claim_pairing_v1':
          requests.add(args!['p_request_id'] as String);
          expect(args['p_manual_code'], 'A2345678');
          if (requests.length == 1) throw const TahfidzFailure('OFFLINE');
          return {'ok': true, 'session': session};
        case 'tahfidz_get_session_v1':
          return session;
        case 'tahfidz_get_dashboard_v1':
          return {
            'active_target': null,
            'verified_ayahs': 0,
            'activity': {
              for (final role in ['reciter', 'listener'])
                role: {
                  'completed_sessions': 0,
                  'distinct_peers': 0,
                  'tested_ayahs': 0,
                },
            },
          };
        default:
          return {
            ...wire,
            'perspective': args?['p_perspective'],
            'items': [],
            'next_cursor': null,
          };
      }
    });
    await tester.enterText(find.byType(TextField), 'a2345678');
    await tester.tap(find.text('Klaim kode'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Koneksi terputus'), findsOneWidget);
    await tester.tap(find.text('Klaim kode'));
    await tester.pumpAndSettle();
    expect(requests, hasLength(2));
    expect(requests.toSet(), hasLength(1));
    expect(find.text('Konfirmasi pasangan'), findsWidgets);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
