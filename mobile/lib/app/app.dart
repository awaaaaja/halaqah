import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session.dart';
import '../features/auth/auth_pages.dart';
import '../features/auth/profile_page.dart';
import 'theme.dart';

class HalaqahApp extends ConsumerStatefulWidget {
  const HalaqahApp({
    super.key,
    required this.allowSignup,
    required this.allowEmailChange,
    this.initialLocation = '/',
  });
  final bool allowSignup;
  final bool allowEmailChange;
  final String initialLocation;

  @override
  ConsumerState<HalaqahApp> createState() => _HalaqahAppState();
}

class _HalaqahAppState extends ConsumerState<HalaqahApp> {
  late final SessionController _session;
  late final GoRouter _router;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _session = ref.read(sessionProvider);
    _lifecycle = AppLifecycleListener(onResume: _session.review);
    _router = GoRouter(
      initialLocation: widget.initialLocation,
      refreshListenable: _session,
      redirect: (_, state) {
        final path = state.uri.path;
        final target = switch (_session.phase) {
          SessionPhase.checking => '/',
          SessionPhase.signedOut =>
            path == '/register' && widget.allowSignup ? '/register' : '/login',
          SessionPhase.pending => '/pending',
          SessionPhase.unavailable || SessionPhase.inactive => '/session',
          SessionPhase.active => _activeDestination(
            path,
            _session.profile!.role,
          ),
        };
        return path == target ? null : target;
      },
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Memeriksa sesi',
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/login',
          builder: (_, _) =>
              LoginPage(session: _session, allowSignup: widget.allowSignup),
        ),
        GoRoute(
          path: '/register',
          builder: (_, _) => RegisterPage(session: _session),
        ),
        GoRoute(
          path: '/pending',
          builder: (_, _) => SessionPage(session: _session),
        ),
        GoRoute(
          path: '/session',
          builder: (_, _) => SessionPage(session: _session),
        ),
        for (final role in Role.values)
          GoRoute(
            path: role.home,
            builder: (_, _) => _shell(role, false),
            routes: [
              GoRoute(path: 'profil', builder: (_, _) => _shell(role, true)),
            ],
          ),
      ],
    );
  }

  String _activeDestination(String path, Role role) {
    final profilePath = '${role.home}/profil';
    return path == profilePath ? profilePath : role.home;
  }

  Widget _shell(Role role, bool showProfile) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final profile = _session.profile;
      if (profile == null || profile.role != role) {
        return const SizedBox.shrink();
      }
      return RoleShell(
        key: ValueKey(profile.id),
        profile: profile,
        showProfile: showProfile,
        session: _session,
        allowEmailChange: widget.allowEmailChange,
      );
    },
  );

  @override
  void dispose() {
    _lifecycle.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Halaqah',
    theme: halaqahTheme(),
    locale: const Locale('id', 'ID'),
    supportedLocales: const [Locale('id', 'ID')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: _router,
  );
}

class RoleShell extends StatelessWidget {
  const RoleShell({
    super.key,
    required this.profile,
    required this.showProfile,
    required this.session,
    required this.allowEmailChange,
  });

  final Profile profile;
  final bool showProfile;
  final SessionController session;
  final bool allowEmailChange;

  @override
  Widget build(BuildContext context) {
    final (label, icon) = switch (profile.role) {
      Role.member => ('Beranda', Icons.home_outlined),
      Role.mentor => ('Sesi', Icons.event_note_outlined),
      Role.operator => ('Ringkasan', Icons.dashboard_outlined),
    };
    final wide = MediaQuery.sizeOf(context).width >= 600;
    void select(int index) {
      context.go(
        index == 0 ? profile.role.home : '${profile.role.home}/profil',
      );
    }

    final content = showProfile
        ? ProfilePage(
            profile: profile,
            session: session,
            allowEmailChange: allowEmailChange && profile.role == Role.member,
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 32),
                      const SizedBox(height: 16),
                      Text(
                        profile.name,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      Text(profile.role.label),
                      if (profile.role != Role.operator)
                        Text(profile.groupName ?? 'Belum memiliki kelompok'),
                    ],
                  ),
                ),
              ),
            ],
          );
    return Scaffold(
      appBar: AppBar(title: Text(showProfile ? 'Profil' : label)),
      body: SafeArea(
        child: wide
            ? Row(
                children: [
                  NavigationRail(
                    selectedIndex: showProfile ? 1 : 0,
                    labelType: NavigationRailLabelType.all,
                    onDestinationSelected: select,
                    destinations: [
                      NavigationRailDestination(
                        icon: Icon(icon),
                        label: Text(label),
                      ),
                      const NavigationRailDestination(
                        icon: Icon(Icons.person_outline),
                        label: Text('Profil'),
                      ),
                    ],
                  ),
                  Expanded(child: content),
                ],
              )
            : content,
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: showProfile ? 1 : 0,
              onDestinationSelected: select,
              destinations: [
                NavigationDestination(icon: Icon(icon), label: label),
                const NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  label: 'Profil',
                ),
              ],
            ),
    );
  }
}
