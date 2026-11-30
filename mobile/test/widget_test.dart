import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/app/app.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late FakeAuth auth;

  setUp(() => auth = FakeAuth());
  tearDown(() => auth.events.close());

  Future<void> open(
    WidgetTester tester, {
    String path = '/',
    bool signup = false,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(auth)],
        child: HalaqahApp(
          allowSignup: signup,
          allowEmailChange: true,
          initialLocation: path,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('login routes each role and logout clears the shell', (
    tester,
  ) async {
    for (final role in Role.values) {
      auth.nextRole = role;
      await open(tester);
      await tester.enterText(find.byType(TextFormField).at(0), 'UJI-A');
      await tester.enterText(find.byType(TextFormField).at(1), 'fixture-123');
      await tester.tap(find.widgetWithText(FilledButton, 'Masuk'));
      await tester.pumpAndSettle();
      expect(auth.lastIdentifier, 'UJI-A');
      expect(find.text(role.label), findsOneWidget);
      await tester.tap(find.text('Profil'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Keluar'));
      await tester.tap(find.text('Keluar'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(FilledButton, 'Masuk'), findsOneWidget);
    }
  });

  testWidgets('blocks a foreign role route and keeps true ownership', (
    tester,
  ) async {
    auth.enter('fixture-a', Role.member);
    await open(tester, path: '/pengelola/profil');
    expect(find.text('Anggota'), findsOneWidget);
    expect(find.text('Super Admin'), findsNothing);
    auth.enter('fixture-b', Role.mentor);
    auth.events.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Murabbi'), findsOneWidget);
    expect(find.text('Anggota'), findsNothing);
  });

  testWidgets('pending can recheck status and inactive signs out', (
    tester,
  ) async {
    auth.enter('fixture-a', Role.member, status: AccountStatus.pending);
    await open(tester);
    expect(find.text('Akun sedang ditinjau'), findsOneWidget);
    auth.enter('fixture-a', Role.member);
    await tester.tap(find.text('Periksa status'));
    await tester.pumpAndSettle();
    expect(find.text('Anggota'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    auth.enter('fixture-a', Role.member, status: AccountStatus.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Akun nonaktif'), findsOneWidget);
    expect(auth.identity, isNull);
  });

  testWidgets('missing profile and refresh failure are recoverable', (
    tester,
  ) async {
    auth.identity = (id: 'fixture-a', expired: true);
    auth.refreshFails = true;
    await open(tester);
    expect(find.textContaining('Periksa koneksi'), findsOneWidget);
    auth.refreshFails = false;
    await tester.tap(find.text('Periksa status'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Profil belum tersedia'), findsOneWidget);
    auth.enter('fixture-a', Role.member);
    await tester.tap(find.text('Periksa status'));
    await tester.pumpAndSettle();
    auth.events.addError(StateError('simulated offline'));
    await tester.pumpAndSettle();
    expect(find.text('Anggota'), findsNothing);
    expect(find.text('Periksa status'), findsOneWidget);
  });

  testWidgets(
    'a delayed profile from the prior user cannot reopen that shell',
    (tester) async {
      auth.enter('fixture-a', Role.member);
      final oldProfile = auth.currentProfile;
      final response = Completer<Profile?>();
      auth.delayedId = 'fixture-a';
      auth.delayedProfile = response.future;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(auth)],
          child: const HalaqahApp(allowSignup: false, allowEmailChange: false),
        ),
      );
      await tester.pump();
      auth.enter('fixture-b', Role.mentor);
      auth.events.add(null);
      await tester.pumpAndSettle();
      response.complete(oldProfile);
      await tester.pumpAndSettle();
      expect(find.text('Murabbi'), findsOneWidget);
      expect(find.text('Anggota'), findsNothing);
    },
  );

  testWidgets('signup without a session shows email confirmation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await open(tester, path: '/register', signup: true);
    final fields = [
      'Peserta Uji',
      'UJI-B',
      'Program Uji',
      'A',
      '2026',
      '',
      'fixture@example.invalid',
      'fixture-123',
      'fixture-123',
    ];
    for (var index = 0; index < fields.length; index++) {
      final input = find.byType(TextFormField).at(index);
      await tester.ensureVisible(input);
      await tester.enterText(input, fields[index]);
    }
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Daftar');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(auth.registration?.nim, 'UJI-B');
    expect(
      find.textContaining('Periksa email untuk konfirmasi'),
      findsOneWidget,
    );
  });

  testWidgets('signup route can be disabled or opened explicitly', (
    tester,
  ) async {
    await open(tester, path: '/register');
    expect(find.text('NIM atau email'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await open(tester, signup: true);
    await tester.tap(find.text('Daftar'));
    await tester.pumpAndSettle();
    expect(find.text('Nama lengkap'), findsOneWidget);
  });
}

class FakeAuth implements AuthRepository {
  final events = StreamController<void>.broadcast();
  Profile? currentProfile;
  Role nextRole = Role.member;
  String? lastIdentifier;
  Registration? registration;
  bool refreshFails = false;
  String? delayedId;
  Future<Profile?>? delayedProfile;

  @override
  Identity? identity;

  void enter(
    String id,
    Role role, {
    AccountStatus status = AccountStatus.active,
  }) {
    identity = (id: id, expired: false);
    currentProfile = Profile(
      id: id,
      name: 'Profil fixture',
      role: role,
      status: status,
    );
  }

  @override
  Stream<void> get changes => events.stream;

  @override
  Future<void> refreshSession() async {
    if (refreshFails) throw StateError('Offline');
    identity = (id: identity!.id, expired: false);
  }

  @override
  Future<Profile?> profile(String id) async {
    final delayed = delayedProfile;
    return id == delayedId && delayed != null ? await delayed : currentProfile;
  }

  @override
  Future<void> login(String identifier, String password) async {
    lastIdentifier = identifier;
    enter('fixture-a', nextRole);
  }

  @override
  Future<void> logout() async {
    identity = null;
  }

  @override
  Future<bool> register(Registration form) async {
    registration = form;
    return false;
  }

  @override
  Future<void> updatePassword(String password) async {}

  @override
  Future<void> updateProfile(String id, String name, String? phone) async {}

  @override
  Future<void> requestEmailChange(String email) async {}
}
