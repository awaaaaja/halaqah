import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/app/app.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_models.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_report.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show FakeAuth;

void main() {
  const groupId = '00000000-0000-4000-8000-0000000000a1';
  const memberId = '00000000-0000-4000-8000-0000000000b1';
  const sessionId = '00000000-0000-4000-8000-0000000000c1';

  final fixture = tahfidzObject(
    jsonDecode(File('tool/tahfidz_staff_fixture.json').readAsStringSync()),
  );

  test('report projection keeps WIB ordering and drops private fields', () {
    final rows = tahfidzReportRows(fixture.list('items')).toList();
    expect(rows, [
      [
        '2026-12-02 00:00',
        'Anggota Sintetis',
        'ikhtibar',
        'exam',
        'completed',
        2,
        85,
      ],
      [
        '2026-12-01 23:59',
        'Anggota Sintetis',
        'murajaah',
        'listening',
        'voided',
        null,
        null,
      ],
    ]);
    expect(rows.toString(), isNot(contains('not for export')));
  });

  test('shared report fixture matches the web projection', () {
    final report = tahfidzObject(
      jsonDecode(File('tool/tahfidz_report_fixture.json').readAsStringSync()),
    );
    final rows = tahfidzReportRows(report.list('items')).toList();
    expect(rows, report.list('expected_rows'));
    for (final fragment in report.list('forbidden_fragments')) {
      expect(rows.toString().contains(fragment as String), isFalse);
    }
  });

  TahfidzJson pageFor(TahfidzJson args) {
    final view = args['p_view'] == 'sessions' ? 'sessions' : 'members';
    final subject = args['p_subject_id'];
    return tahfidzObject({
      'operator': false,
      'group_id': groupId,
      'can_assign': false,
      'groups': [
        {'id': groupId, 'name': 'Kelompok Binaan'},
      ],
      'summary': {
        'members': 2,
        'completed_sessions': 1,
        'tested_ayahs': 4,
        'pending_review': 1,
        'disputed': 0,
      },
      'items': view == 'sessions'
          ? [
              {
                'id': sessionId,
                'member_name': 'Anggota Uji',
                'peer_name': null,
                'group_id': groupId,
                'status': 'completed',
                'revision': 2,
                'created_at': '2026-12-01T17:00:00Z',
                'mode': 'listening',
                'activity': 'ziyadah',
                'is_valid_evidence': true,
                'tested_ayahs': 4,
                'score': 82,
                'coverage_pct': 100,
                'range': {'surah': 2, 'start': 139, 'end': 141},
              },
            ]
          : [
              {
                'id': memberId,
                'name': 'Anggota Uji',
                'group_id': groupId,
                'target_juz': [2],
                'verified_ayahs': 4,
                'is_examiner': false,
              },
            ],
      'next_cursor': null,
      'notes': subject == null
          ? null
          : [
              {
                'id': '00000000-0000-4000-8000-0000000000d1',
                'body': 'Catatan Uji',
                'visible_to_member': true,
                'created_at': '2026-12-01T17:00:00Z',
              },
            ],
    });
  }

  Future<List<(String, TahfidzJson?)>> open(
    WidgetTester tester,
    Role role,
    String path,
  ) async {
    final calls = <(String, TahfidzJson?)>[];
    final auth = FakeAuth()..enter('fixture-staff', role);
    addTearDown(auth.events.close);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          tahfidzRepositoryProvider.overrideWithValue(
            SupabaseTahfidzRepository.withRpc((name, args) async {
              calls.add((name, args));
              return switch (name) {
                'tahfidz_get_capabilities_v1' => {
                  'contract_version': 1,
                  'enabled': true,
                  'can_target': false,
                  'can_pair': true,
                  'can_exam': false,
                  'can_monitor': true,
                  'history_readable': true,
                },
                'tahfidz_monitor_v1' => pageFor(args ?? const {}),
                'tahfidz_analytics_v1' => {
                  'operator': false,
                  'group_id': groupId,
                  'summary': {
                    'members': 2,
                    'completed_sessions': 1,
                    'tested_ayahs': 4,
                    'pending_review': 1,
                    'disputed': 0,
                  },
                  'groups': [
                    {
                      'id': groupId,
                      'name': 'Kelompok Binaan',
                      'members': 2,
                      'completed_sessions': 1,
                      'tested_ayahs': 4,
                      'pending_review': 1,
                      'disputed': 0,
                    },
                  ],
                  'pending': [
                    {
                      'id': sessionId,
                      'member_name': 'Anggota Uji',
                      'group_id': groupId,
                      'group_name': 'Kelompok Binaan',
                      'status': 'reviewed',
                      'created_at': '2026-12-01T17:00:00Z',
                      'tested_ayahs': 4,
                    },
                  ],
                  'generated_at': '2026-12-02T02:00:00Z',
                },
                'tahfidz_save_mentor_note_v1' => {
                  'id': args?['p_request_id'],
                  'body': args?['p_body'],
                  'visible_to_member': args?['p_visible_to_member'],
                  'created_at': '2026-12-01T17:00:00Z',
                },
                _ => throw const TahfidzFailure('CONTRACT_UNAVAILABLE'),
              };
            }),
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
    return calls;
  }

  testWidgets('mentor monitor stays in the live group and redacts peers', (
    tester,
  ) async {
    final calls = await open(tester, Role.mentor, '/mentor/hafalan');

    expect(find.text('Monitoring Tahfidz'), findsOneWidget);
    expect(find.text('Kelompok Binaan'), findsNothing);
    expect(find.text('Simak setoran'), findsOneWidget);
    expect(find.text('Pengaturan Tahfidz'), findsNothing);
    expect(find.text('4 ayat terverifikasi'), findsOneWidget);
    expect(find.text('Menunggu tindakan'), findsOneWidget);

    await tester.tap(find.text('Sesi'));
    await tester.pumpAndSettle();
    expect(find.text('Anggota Uji · Selesai'), findsOneWidget);
    expect(find.textContaining('Penyimak'), findsNothing);
    expect(find.textContaining('Ayat 139–141'), findsOneWidget);

    await tester.tap(find.text('Anggota').last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Anggota Uji'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Anggota Uji'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Catatan Uji'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Catatan Uji'), findsOneWidget);
    expect(find.text('Terlihat anggota'), findsOneWidget);

    await tester.ensureVisible(find.byType(TextField).last);
    await tester.enterText(find.byType(TextField).last, 'Perbaiki mad');
    await tester.tap(find.text('Tampilkan kepada anggota'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Simpan catatan'));
    await tester.tap(find.text('Simpan catatan'));
    await tester.pumpAndSettle();

    final monitor = calls.where((row) => row.$1 == 'tahfidz_monitor_v1');
    expect(monitor.every((row) => row.$2?['p_group_id'] == null), isTrue);
    expect(monitor.any((row) => row.$2?['p_subject_id'] == memberId), isTrue);
    final note = calls.singleWhere(
      (row) => row.$1 == 'tahfidz_save_mentor_note_v1',
    );
    expect(note.$2?['p_subject_id'], memberId);
    expect(note.$2?['p_body'], 'Perbaiki mad');
    expect(note.$2?['p_visible_to_member'], isTrue);

    await tester.dragUntilVisible(
      find.textContaining('Menunggu keputusan penyetor'),
      find.byType(ListView),
      const Offset(0, 300),
    );
    await tester.tap(find.textContaining('Menunggu keputusan penyetor'));
    await tester.pumpAndSettle();
    final pending = calls.where((row) => row.$1 == 'tahfidz_monitor_v1').last;
    expect(pending.$2?['p_session_id'], sessionId);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });

  testWidgets('operator monitor exposes group scope and settings', (
    tester,
  ) async {
    final calls = <(String, TahfidzJson?)>[];
    final auth = FakeAuth()..enter('fixture-operator', Role.operator);
    addTearDown(auth.events.close);
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          tahfidzRepositoryProvider.overrideWithValue(
            SupabaseTahfidzRepository.withRpc((name, args) async {
              calls.add((name, args));
              return switch (name) {
                'tahfidz_monitor_v1' => tahfidzObject({
                  'operator': true,
                  'group_id': null,
                  'can_assign': true,
                  'groups': [
                    {'id': groupId, 'name': 'Kelompok Binaan'},
                    {
                      'id': '00000000-0000-4000-8000-0000000000e1',
                      'name': 'Kelompok Lain',
                    },
                  ],
                  'summary': {
                    'members': 5,
                    'completed_sessions': 2,
                    'tested_ayahs': 9,
                    'pending_review': 1,
                    'disputed': 0,
                  },
                  'items': [],
                  'next_cursor': null,
                  'notes': null,
                }),
                'tahfidz_analytics_v1' => tahfidzObject({
                  'operator': true,
                  'group_id': null,
                  'summary': {
                    'members': 5,
                    'completed_sessions': 2,
                    'tested_ayahs': 9,
                    'pending_review': 1,
                    'disputed': 0,
                  },
                  'groups': [
                    {
                      'id': groupId,
                      'name': 'Kelompok Binaan',
                      'members': 3,
                      'completed_sessions': 1,
                      'tested_ayahs': 4,
                      'pending_review': 1,
                      'disputed': 0,
                    },
                    {
                      'id': '00000000-0000-4000-8000-0000000000e1',
                      'name': 'Kelompok Lain',
                      'members': 2,
                      'completed_sessions': 1,
                      'tested_ayahs': 5,
                      'pending_review': 0,
                      'disputed': 0,
                    },
                  ],
                  'pending': [
                    {
                      'id': sessionId,
                      'member_name': 'Anggota Uji',
                      'group_id': groupId,
                      'group_name': 'Kelompok Binaan',
                      'status': 'reviewed',
                      'created_at': '2026-12-01T17:00:00Z',
                      'tested_ayahs': 4,
                    },
                  ],
                  'generated_at': '2026-12-02T02:00:00Z',
                }),
                _ => throw const TahfidzFailure('CONTRACT_UNAVAILABLE'),
              };
            }),
          ),
        ],
        child: HalaqahApp(
          allowSignup: false,
          allowEmailChange: false,
          initialLocation: '/pengelola/hafalan',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pengaturan Tahfidz'), findsOneWidget);
    expect(find.text('Simak setoran'), findsNothing);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('Ringkasan global'), findsOneWidget);
    expect(find.text('Menunggu tindakan'), findsOneWidget);

    await tester.tap(find.text('Kelompok Lain'));
    await tester.pumpAndSettle();
    final drilled = calls.where((row) => row.$1 == 'tahfidz_monitor_v1');
    expect(
      drilled.last.$2?['p_group_id'],
      '00000000-0000-4000-8000-0000000000e1',
    );

    await tester.tap(find.text('Semua kelompok'));
    await tester.pumpAndSettle();
    expect(
      calls
          .where((row) => row.$1 == 'tahfidz_monitor_v1')
          .last
          .$2?['p_group_id'],
      isNull,
    );

    await tester.tap(find.text('Filter monitoring'));
    await tester.pumpAndSettle();
    expect(find.text('Kelompok'), findsOneWidget);

    await tester.tap(find.byType(DropdownButton<String>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kelompok Binaan').last);
    await tester.pumpAndSettle();
    final monitor = calls.where((row) => row.$1 == 'tahfidz_monitor_v1');
    expect(monitor.last.$2?['p_group_id'], groupId);

    await tester.tap(find.textContaining('Menunggu keputusan penyetor'));
    await tester.pumpAndSettle();
    expect(monitor.last.$2?['p_session_id'], sessionId);
    expect(monitor.last.$2?['p_group_id'], groupId);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
}
