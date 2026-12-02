import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/auth/session.dart';
import 'tahfidz_admin_screen.dart';
import 'tahfidz_history_screen.dart';
import 'tahfidz_listen_page.dart';
import 'tahfidz_models.dart';
import 'tahfidz_monitor_screen.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_session_page.dart';
import 'tahfidz_targets_page.dart';
import 'tahfidz_widgets.dart';

class TahfidzEntry extends ConsumerWidget {
  const TahfidzEntry(this.scope, {super.key, this.role = Role.member});
  final TahfidzScope scope;
  final Role role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(tahfidzRepositoryProvider) == null) {
      return const SizedBox.shrink();
    }
    if (role == Role.operator) {
      return ListTile(
        leading: const Icon(Icons.bookmark_outline),
        title: const Text('Monitoring Tahfidz'),
        onTap: () => context.push('/pengelola/hafalan'),
      );
    }
    final value = ref.watch(tahfidzCapabilityProvider(scope)).asData?.value;
    if (role == Role.mentor) {
      if (value?.canMonitor != true) return const SizedBox.shrink();
      return ListTile(
        leading: const Icon(Icons.bookmark_outline),
        title: const Text('Monitoring Tahfidz'),
        onTap: () => context.push('/mentor/hafalan'),
      );
    }
    if (value == null || (!value.enabled && !value.historyReadable)) {
      return const SizedBox.shrink();
    }
    return ListTile(
      leading: const Icon(Icons.bookmark_outline),
      title: const Text('Hafalan'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () =>
          context.push(value.enabled ? tahfidzHome : '$tahfidzHome/riwayat'),
    );
  }
}

class TahfidzRoute extends ConsumerWidget {
  const TahfidzRoute(
    this.scope,
    this.section,
    this.query, {
    super.key,
    this.role = Role.member,
  });
  final TahfidzScope scope;
  final String section;
  final Map<String, String> query;
  final Role role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repository = ref.watch(tahfidzRepositoryProvider);
    if (repository == null) {
      return const TahfidzFrame(
        title: 'Hafalan',
        children: [Text('Tahfidz belum tersedia.')],
      );
    }
    if (role == Role.operator) {
      return section == 'pengaturan'
          ? TahfidzAdminScreen(repository)
          : TahfidzMonitorScreen(repository, operator: true);
    }
    final capability = ref.watch(tahfidzCapabilityProvider(scope));
    return capability.when(
      skipLoadingOnRefresh: true,
      loading: () => const TahfidzFrame(
        title: 'Hafalan',
        children: [
          Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Memeriksa akses Tahfidz',
            ),
          ),
        ],
      ),
      error: (_, _) => TahfidzFrame(
        title: 'Hafalan',
        children: [
          const Text('Akses Tahfidz belum dapat diperiksa.'),
          OutlinedButton(
            onPressed: () => ref.invalidate(tahfidzCapabilityProvider(scope)),
            child: const Text('Coba lagi'),
          ),
        ],
      ),
      data: (cap) {
        if (role == Role.mentor) {
          final id = query['id'];
          if (cap?.canMonitor == true && section.isEmpty) {
            return TahfidzMonitorScreen(
              repository,
              operator: false,
              capabilities: cap,
            );
          }
          if (cap?.canPair == true && section == 'simak') {
            return TahfidzListenPage(repository, home: '/mentor/hafalan');
          }
          if (cap != null &&
              (cap.canPair || cap.historyReadable) &&
              section == 'sesi' &&
              id != null &&
              tahfidzUuid.hasMatch(id)) {
            return TahfidzSessionPage(repository, cap, id, listenerOnly: true);
          }
          return const TahfidzFrame(
            title: 'Monitoring Tahfidz',
            backLocation: '/mentor',
            children: [Text('Akses Tahfidz belum tersedia untuk akun ini.')],
          );
        }
        final allowed =
            cap != null &&
            switch (section) {
              'riwayat' || 'sesi' => cap.historyReadable || cap.canPair,
              'simak' || 'setor' => cap.canPair,
              'target' || 'latihan' => cap.canTarget,
              _ => cap.enabled,
            };
        if (!allowed) {
          return TahfidzFrame(
            title: 'Hafalan',
            children: [
              const Text('Akses Tahfidz belum tersedia untuk akun ini.'),
              if (cap?.historyReadable == true)
                OutlinedButton(
                  onPressed: () => openTahfidz(context, 'riwayat'),
                  child: const Text('Riwayat Tahfidz'),
                ),
              OutlinedButton(
                onPressed: () =>
                    ref.invalidate(tahfidzCapabilityProvider(scope)),
                child: const Text('Periksa akses lagi'),
              ),
            ],
          );
        }
        final id = query['id'];
        return switch (section) {
          'riwayat' => TahfidzHistoryScreen(repository),
          'simak' => TahfidzListenPage(repository),
          'sesi' when id != null && tahfidzUuid.hasMatch(id) =>
            TahfidzSessionPage(repository, cap, id),
          'sesi' => const TahfidzFrame(
            title: 'Sesi Tahfidz',
            children: [Text('Tautan sesi tidak valid.')],
          ),
          _ => TahfidzTargetsPage(repository, cap, section, query),
        };
      },
    );
  }
}
