import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/app/app.dart';
import 'package:halaqah_mobile/app/brand.dart';
import 'package:halaqah_mobile/app/role_navigation.dart';
import 'package:halaqah_mobile/app/theme.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_test.dart' show FakeAuth;

void main() {
  testWidgets('web branding and role tabs stay usable at 320 dp', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = FakeAuth();
    addTearDown(auth.events.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: const HalaqahApp(allowSignup: false, allowEmailChange: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(HalaqahLogo), findsOneWidget);
    expect(find.text('Absensi Liqa'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'QA-SINTETIS');
    await tester.enterText(find.byType(TextFormField).at(1), 'fixture-only');
    await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
    await tester.pumpAndSettle();
    expect(find.byType(HalaqahRoleNavigation), findsOneWidget);
    await tester.tap(find.text('Profil'));
    await tester.pumpAndSettle();
    expect(find.byType(HalaqahRoleNavigation), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'top notice animates, replaces prior message and can be dismissed',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: halaqahTheme(),
          builder: (_, child) => HalaqahNoticeHost(child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(
                      onPressed: () =>
                          showHalaqahNotice(context, 'Akun tersimpan'),
                      child: const Text('Simpan'),
                    ),
                    TextButton(
                      onPressed: () => showHalaqahNotice(
                        context,
                        'Coba lagi',
                        tone: HalaqahNoticeTone.error,
                      ),
                      child: const Text('Gagal'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Simpan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      final slide = find
          .ancestor(
            of: find.text('Akun tersimpan'),
            matching: find.byType(SlideTransition),
          )
          .first;
      expect(
        tester.widget<SlideTransition>(slide).position.value.dy,
        lessThan(0),
      );
      expect(find.byType(SnackBar), findsNothing);
      await tester.tap(find.text('Gagal'));
      await tester.pumpAndSettle();
      expect(find.text('Akun tersimpan'), findsNothing);
      expect(find.text('Coba lagi'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Coba lagi'), findsNothing);
    },
  );
}
