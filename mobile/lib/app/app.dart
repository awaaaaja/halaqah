import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/session.dart';
import '../features/auth/auth_pages.dart';
import '../features/attendance/attendance.dart';
import '../features/attendance/history_page.dart';
import '../features/attendance/meeting_page.dart';
import '../features/attendance/member_qr_page.dart';
import '../features/auth/profile_page.dart';
import '../features/operations/operations.dart';
import '../features/operations/operations_page.dart';
import '../features/study/asa_page.dart';
import '../features/study/attendance_report_page.dart';
import '../features/study/notes_page.dart';
import '../features/study/quran_page.dart';
import '../features/study/study.dart';
import '../features/study/worship_page.dart';
import '../features/tahfidz/tahfidz_repository.dart';
import '../features/tahfidz/tahfidz_route.dart';
import '../features/tahfidz/tahfidz_widgets.dart';
import 'brand.dart';
import 'role_navigation.dart';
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
  Uri? _initialTahfidzLink;

  @override
  void initState() {
    super.initState();
    _session = ref.read(sessionProvider);
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _session.review();
        final profile = _session.profile;
        if (profile != null && profile.role != Role.operator) {
          ref.invalidate(
            tahfidzCapabilityProvider((
              id: profile.id,
              groupId: profile.groupId,
            )),
          );
        }
      },
    );
    _router = GoRouter(
      initialLocation: widget.initialLocation,
      refreshListenable: _session,
      redirect: (_, state) {
        final path = state.uri.path;
        if (_session.phase == SessionPhase.checking &&
            Role.values.any((role) => _isTahfidzPath(path, role))) {
          _initialTahfidzLink = state.uri;
        }
        if (_session.phase != SessionPhase.checking) {
          final initialLink = _initialTahfidzLink;
          _initialTahfidzLink = null;
          if (initialLink != null &&
              _session.phase == SessionPhase.active &&
              _isTahfidzPath(initialLink.path, _session.profile!.role) &&
              path == '/') {
            return initialLink.toString();
          }
        }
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
        ShellRoute(
          builder: (_, state, child) => _withNavigation(state.uri.path, child),
          routes: [
            for (final role in Role.values)
              GoRoute(
                path: role.home,
                builder: (_, _) => _shell(role, false),
                routes: [
                  GoRoute(
                    path: 'profil',
                    builder: (_, _) => _shell(role, true),
                  ),
                  for (final section in _operationsRoutes(role))
                    GoRoute(
                      path: section,
                      builder: (_, _) => _operationsPage(role, section),
                    ),
                  for (final section in _attendanceRoutes(role))
                    GoRoute(
                      path: section,
                      builder: (_, _) => _attendancePage(role, section),
                    ),
                  for (final section in _studyRoutes(role))
                    GoRoute(
                      path: section.$1,
                      builder: (_, _) => _studyPage(role, section.$1),
                    ),
                  GoRoute(
                    path: 'hafalan',
                    builder: (_, _) => _tahfidzPage(role, '', const {}),
                    routes: [
                      for (final section in _tahfidzSections(role))
                        GoRoute(
                          path: section,
                          builder: (_, state) => _tahfidzPage(
                            role,
                            section,
                            state.uri.queryParameters,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ],
    );
  }

  Widget _withNavigation(String path, Widget child) => ListenableBuilder(
    listenable: _session,
    builder: (_, _) {
      final profile = _session.profile;
      if (_session.phase != SessionPhase.active || profile == null) {
        return child;
      }
      return HalaqahRoleNavigation(
        key: ValueKey((profile.id, profile.role)),
        profile: profile,
        path: path,
        attendance: ref.read(attendanceRepositoryProvider) != null,
        operations: ref.read(operationsRepositoryProvider) != null,
        study: ref.read(studyProvider) != null,
        child: child,
      );
    },
  );

  static List<String> _attendanceRoutes(Role role) => switch (role) {
    Role.member => const ['qr', 'kehadiran'],
    Role.mentor => const ['sesi', 'scan', 'riwayat-sesi'],
    Role.operator => const [],
  };

  static List<(String, String, IconData)> _studyRoutes(Role role) =>
      switch (role) {
        Role.member => const [
          ('amalan', 'Amalan Yaumi', Icons.checklist),
          ('quran', 'Al-Qur’an', Icons.menu_book),
          ('catatan', 'Catatan Saya', Icons.edit_note),
          ('asa', 'Hasil ASA', Icons.assessment_outlined),
        ],
        Role.mentor => const [
          ('amalan', 'Monitoring amalan', Icons.checklist),
          ('asa', 'Penilaian ASA', Icons.assessment_outlined),
        ],
        Role.operator => const [
          ('laporan', 'Laporan kehadiran', Icons.bar_chart),
          ('amalan', 'Monitoring amalan', Icons.checklist),
          ('asa', 'Ranking ASA', Icons.assessment_outlined),
        ],
      };

  Widget _studyPage(Role role, String section) => ListenableBuilder(
    listenable: _session,
    builder: (_, _) {
      final scope = _session.profile;
      final backend = ref.read(studyProvider);
      if (_session.phase != SessionPhase.active ||
          scope == null ||
          scope.role != role ||
          backend == null) {
        return const SizedBox.shrink();
      }
      return _StudyNavigator(
        key: ValueKey((scope.id, scope.groupId, section)),
        backend,
        scope,
        section,
      );
    },
  );

  static List<String> _operationsRoutes(Role role) => switch (role) {
    Role.member => const [],
    Role.mentor => const ['anggota', 'kandidat'],
    Role.operator => const [
      'ringkasan',
      'operasional',
      'akun',
      'approval',
      'kelompok',
      'murabbi',
    ],
  };

  Widget _operationsPage(Role role, String section) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final profile = _session.profile;
      final repository = ref.read(operationsRepositoryProvider);
      if (profile == null || profile.role != role || repository == null) {
        return const SizedBox.shrink();
      }
      final key = ValueKey((profile.id, profile.groupId, section));
      if (section == 'operasional') return OperationsMenu(key: key);
      if (section == 'kelompok') {
        return GroupsPage(key: key, repository: repository);
      }
      if (section == 'ringkasan') {
        return DashboardPage(
          key: key,
          repository: repository,
          attendance: ref.read(attendanceRepositoryProvider),
        );
      }
      final roster = switch (section) {
        'anggota' => Roster.members,
        'kandidat' => Roster.candidates,
        'approval' => Roster.approval,
        'murabbi' => Roster.mentors,
        _ => Roster.accounts,
      };
      return RosterPage(
        key: key,
        roster: roster,
        repository: repository,
        profile: profile,
      );
    },
  );

  String _activeDestination(String path, Role role) {
    if (_isTahfidzPath(path, role)) return path;
    if (const {
      '/',
      '/login',
      '/register',
      '/pending',
      '/session',
    }.contains(path)) {
      return switch (role) {
        Role.member when ref.read(attendanceRepositoryProvider) != null =>
          '${role.home}/qr',
        Role.mentor when ref.read(attendanceRepositoryProvider) != null =>
          '${role.home}/sesi',
        Role.operator when ref.read(operationsRepositoryProvider) != null =>
          '${role.home}/ringkasan',
        _ => role.home,
      };
    }
    final routes = [
      'profil',
      ..._attendanceRoutes(role),
      ..._operationsRoutes(role),
      ..._studyRoutes(role).map((entry) => entry.$1),
    ];
    return routes.any((section) => path == '${role.home}/$section')
        ? path
        : role.home;
  }

  List<String> _tahfidzSections(Role role) => switch (role) {
    Role.member => tahfidzSections,
    Role.mentor => const ['simak', 'sesi'],
    Role.operator => const ['pengaturan'],
  };

  bool _isTahfidzPath(String path, Role role) =>
      path == '${role.home}/hafalan' ||
      _tahfidzSections(role)
          .any((section) => path == '${role.home}/hafalan/$section');

  Widget _tahfidzPage(Role role, String section, Map<String, String> query) =>
      ListenableBuilder(
        listenable: _session,
        builder: (_, _) {
          final profile = _session.profile;
          if (_session.phase != SessionPhase.active ||
              profile == null ||
              profile.role != role) {
            return const SizedBox.shrink();
          }
          return TahfidzRoute(
            (id: profile.id, groupId: profile.groupId),
            section,
            query,
            role: role,
            key: ValueKey((
              profile.id,
              profile.groupId,
              section,
              query['id'],
              query['surah'],
              query['start'],
              query['end'],
            )),
          );
        },
      );

  Widget _attendancePage(Role role, String section) => ListenableBuilder(
    listenable: _session,
    builder: (context, _) {
      final profile = _session.profile;
      final repository = ref.read(attendanceRepositoryProvider);
      if (profile == null || profile.role != role || repository == null) {
        return const SizedBox.shrink();
      }
      final groupId = profile.groupId;
      final key = ValueKey((profile.id, groupId, section));
      return switch (section) {
        'qr' => MemberQrPage(
          key: key,
          repository: repository,
          profile: profile,
        ),
        'kehadiran' => AttendanceHistoryPage<HistoryEntry>(
          key: key,
          title: 'Riwayat Kehadiran',
          load: (offset) => repository.memberHistory(profile.id, offset),
          itemBuilder: memberHistoryTile,
        ),
        'sesi' || 'scan' => MeetingPage(
          key: key,
          repository: repository,
          groupId: groupId,
          scanMode: section == 'scan',
          openHistory: section == 'sesi'
              ? () => context.push('/mentor/riwayat-sesi')
              : null,
        ),
        _ when groupId != null => AttendanceHistoryPage<Meeting>(
          key: key,
          title: 'Riwayat Sesi',
          load: (offset) => repository.mentorHistory(groupId, offset),
          itemBuilder: (context, item) =>
              mentorHistoryTile(context, item, repository),
        ),
        _ => Scaffold(
          appBar: AppBar(title: const Text('Riwayat Sesi')),
          body: const Center(
            child: Text('Belum ada kelompok. Hubungi Super Admin.'),
          ),
        ),
      };
    },
  );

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
        attendanceAvailable: ref.read(attendanceRepositoryProvider) != null,
        operationsAvailable: ref.read(operationsRepositoryProvider) != null,
        studySections: ref.read(studyProvider) == null
            ? const []
            : _studyRoutes(role),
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
    debugShowCheckedModeBanner: false,
    title: 'Halaqah',
    theme: halaqahTheme(),
    locale: const Locale('id', 'ID'),
    supportedLocales: const [Locale('id', 'ID')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    routerConfig: _router,
    builder: (_, child) =>
        HalaqahNoticeHost(child: child ?? const SizedBox.shrink()),
  );
}

class _StudyNavigator extends StatefulWidget {
  const _StudyNavigator(this.backend, this.scope, this.section, {super.key});
  final StudyBackend backend;
  final Profile scope;
  final String section;

  @override
  State<_StudyNavigator> createState() => _StudyNavigatorState();
}

class _StudyNavigatorState extends State<_StudyNavigator> {
  final _navigator = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) => NavigatorPopHandler<Object?>(
    onPopWithResult: (result) => _navigator.currentState?.pop(result),
    child: Navigator(
      key: _navigator,
      onGenerateRoute: (_) => MaterialPageRoute(
        builder: (context) {
          final backend = widget.backend;
          final scope = widget.scope;
          return switch (widget.section) {
            'amalan' when scope.role == Role.member => WorshipPage(
              backend,
              scope,
            ),
            'amalan' => WorshipRosterPage(backend, scope),
            'quran' => QuranPage(backend, scope),
            'catatan' => NotesPage(backend, scope),
            'asa' => AsaPage(backend, scope),
            _ => AttendanceReportPage(backend, scope),
          };
        },
      ),
    ),
  );
}

class RoleShell extends StatelessWidget {
  const RoleShell({
    super.key,
    required this.profile,
    required this.showProfile,
    required this.session,
    required this.allowEmailChange,
    required this.attendanceAvailable,
    required this.operationsAvailable,
    this.studySections = const [],
  });

  final Profile profile;
  final bool showProfile;
  final SessionController session;
  final bool allowEmailChange;
  final bool attendanceAvailable;
  final bool operationsAvailable;
  final List<(String, String, IconData)> studySections;

  @override
  Widget build(BuildContext context) {
    final label = switch (profile.role) {
      Role.member => 'Beranda',
      Role.mentor => 'Beranda',
      Role.operator => 'Dashboard',
    };
    final content = showProfile
        ? ProfilePage(
            profile: profile,
            session: session,
            allowEmailChange: allowEmailChange && profile.role == Role.member,
            shortcuts: [
              if (profile.role == Role.member && attendanceAvailable)
                OutlinedButton.icon(
                  onPressed: () => context.push('/anggota/kehadiran'),
                  icon: const Icon(Icons.history),
                  label: const Text('Riwayat Kehadiran'),
                ),
              if (profile.role == Role.member &&
                  studySections.any((section) => section.$1 == 'asa'))
                OutlinedButton.icon(
                  onPressed: () => context.push('/anggota/asa'),
                  icon: const Icon(Icons.assessment_outlined),
                  label: const Text('Hasil ASA'),
                ),
            ],
          )
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                clipBehavior: Clip.antiAlias,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const HalaqahLogo(size: 44),
                          const SizedBox(width: 12),
                          Text(
                            'Halaqah',
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: halaqahGreenDark),
                          ),
                        ],
                      ),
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
              if (operationsAvailable && profile.role == Role.mentor)
                ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: const Text('Anggota Saya'),
                  onTap: () => context.push('/mentor/anggota'),
                ),
              if (operationsAvailable && profile.role == Role.operator) ...[
                FilledButton.icon(
                  onPressed: () => context.push('/pengelola/ringkasan'),
                  icon: const Icon(Icons.dashboard_outlined),
                  label: const Text('Sesi aktif dan ringkasan'),
                ),
                OutlinedButton(
                  onPressed: () => context.push('/pengelola/operasional'),
                  child: const Text('Operasional'),
                ),
              ],
              if (attendanceAvailable) ...[
                const SizedBox(height: 16),
                if (profile.role == Role.member) ...[
                  FilledButton.icon(
                    onPressed: () => context.push('/anggota/qr'),
                    icon: const Icon(Icons.qr_code),
                    label: const Text('Tampilkan QR'),
                  ),
                  OutlinedButton(
                    onPressed: () => context.push('/anggota/kehadiran'),
                    child: const Text('Riwayat kehadiran'),
                  ),
                ] else if (profile.role == Role.mentor) ...[
                  FilledButton.icon(
                    onPressed: () => context.push('/mentor/sesi'),
                    icon: const Icon(Icons.event_note_outlined),
                    label: const Text('Kelola sesi'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => context.push('/mentor/scan'),
                    icon: const Icon(Icons.qr_code_scanner),
                    label: const Text('Scan absen'),
                  ),
                  TextButton(
                    onPressed: () => context.push('/mentor/riwayat-sesi'),
                    child: const Text('Riwayat sesi'),
                  ),
                ],
              ],
              for (final (route, title, routeIcon) in studySections)
                ListTile(
                  leading: Icon(routeIcon),
                  title: Text(title),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.push('${profile.role.home}/$route'),
                ),
              TahfidzEntry((
                id: profile.id,
                groupId: profile.groupId,
              ), role: profile.role),
            ],
          );
    return Scaffold(
      appBar: AppBar(title: Text(showProfile ? 'Profil' : label)),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: content,
          ),
        ),
      ),
    );
  }
}
