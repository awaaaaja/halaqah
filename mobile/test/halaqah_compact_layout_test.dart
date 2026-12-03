import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/app/app.dart';
import 'package:halaqah_mobile/app/brand.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/attendance/attendance.dart';
import 'package:halaqah_mobile/features/study/study.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_repository.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show FakeAuth;

const _captureDirectory = String.fromEnvironment('HALAQAH_SCREENSHOTS');

class _AttendanceStub implements AttendanceRepository {
  @override
  Future<String?> myQr() async => 'qr-fixture-preview';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _StudyStub implements StudyBackend {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_captureDirectory.isEmpty) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    final image = await layer.toImage(Offset.zero & view.size, pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final directory = await Directory(_captureDirectory)
        .create(recursive: true);
    await File('${directory.path}/$name.png')
        .writeAsBytes(data!.buffer.asUint8List());
  });
}

void main() {
  testWidgets('compact navigation moves secondary tabs into a usable menu', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    if (_captureDirectory.isNotEmpty) {
      await tester.runAsync(() async {
        const flutterFonts = String.fromEnvironment('HALAQAH_FLUTTER_FONTS');
        for (final (name, file) in [
          ('Outfit', 'assets/brand/Outfit.ttf'),
          ('MaterialIcons', '$flutterFonts/materialicons-regular.otf'),
        ]) {
          final data = ByteData.sublistView(await File(file).readAsBytes());
          await (FontLoader(name)..addFont(Future.value(data))).load();
        }
      });
    }
    final auth = FakeAuth();
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(auth),
          attendanceRepositoryProvider.overrideWithValue(_AttendanceStub()),
          studyProvider.overrideWithValue(_StudyStub()),
          tahfidzRepositoryProvider.overrideWithValue(
            SupabaseTahfidzRepository.withRpc((name, args) async {
              return switch (name) {
                'tahfidz_get_capabilities_v1' => {
                  'contract_version': 1,
                  'enabled': true,
                  'can_target': true,
                  'can_pair': true,
                  'can_exam': false,
                  'can_monitor': false,
                  'history_readable': false,
                },
                'tahfidz_get_dashboard_v1' => {
                  'active_target': {
                    'target_id': '00000000-0000-4000-8000-000000000008',
                    'status': 'active',
                    'juz': [1, 2],
                    'milestones': [
                      {
                        'juz_no': 1,
                        'surah_no': 1,
                        'ayah_start': 1,
                        'ayah_end': 7,
                        'verified_ayahs': 4,
                      },
                    ],
                    'position': {'surah_no': 1, 'ayah_no': 5},
                    'progress': {
                      'total_ayahs': 259,
                      'verified_ayahs': 42,
                      'practice_ayahs': 53,
                      'needs_revision_ayahs': 5,
                    },
                  },
                  'verified_ayahs': 42,
                  'activity': {
                    for (final role in ['reciter', 'listener'])
                      role: {
                        'completed_sessions': 2,
                        'distinct_peers': 1,
                        'tested_ayahs': 12,
                      },
                  },
                },
                _ => throw StateError(name),
              };
            }),
          ),
        ],
        child: const HalaqahApp(allowSignup: false, allowEmailChange: false),
      ),
    );
    await tester.pumpAndSettle();
    if (_captureDirectory.isNotEmpty) {
      final logo = tester.element(find.byType(HalaqahLogo));
      await tester.runAsync(
        () => precacheImage(const AssetImage(halaqahLogoAsset), logo),
      );
      await tester.pumpAndSettle();
    }
    await _capture(tester, '01-masuk-320');
    await tester.enterText(find.byType(TextFormField).at(0), 'QA-SINTETIS');
    await tester.enterText(find.byType(TextFormField).at(1), 'fixture-only');
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(find.text('Lainnya'), findsOneWidget);
    await _capture(tester, '02-qr-saya-320');
    await tester.tap(find.text('Hafalan'));
    await tester.pumpAndSettle();
    expect(find.text('Ayat terverifikasi'), findsOneWidget);
    expect(find.text('Lanjut menghafal'), findsOneWidget);
    await _capture(tester, '03-hafalan-320');
    await tester.tap(find.text('Lainnya'));
    await tester.pumpAndSettle();
    await _capture(tester, '04-menu-320');
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.text('Riwayat Kehadiran'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hafalan'));
    await tester.pumpAndSettle();
    await _capture(tester, '05-hafalan-360');
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(320, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(find.text('Hafalan'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
