import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/auth/session.dart';
import '../features/tahfidz/tahfidz_repository.dart';
import 'theme.dart';

class HalaqahRoleNavigation extends ConsumerWidget {
  const HalaqahRoleNavigation({
    required this.profile,
    required this.path,
    required this.child,
    required this.attendance,
    required this.operations,
    required this.study,
    super.key,
  });

  final Profile profile;
  final String path;
  final Widget child;
  final bool attendance, operations, study;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = profile.role;
    final home = role.home;
    final available = ref.watch(tahfidzRepositoryProvider) != null;
    final capability = available && role != Role.operator
        ? ref
              .watch(
                tahfidzCapabilityProvider((
                  id: profile.id,
                  groupId: profile.groupId,
                )),
              )
              .asData
              ?.value
        : null;
    final items = <(String, IconData, String)>[
      switch (role) {
        Role.member when attendance => (
          'QR Saya',
          Icons.qr_code_2_outlined,
          '$home/qr',
        ),
        Role.member => ('Beranda', Icons.home_outlined, home),
        Role.mentor => (
          'Beranda',
          Icons.home_outlined,
          attendance ? '$home/sesi' : home,
        ),
        Role.operator => (
          'Dashboard',
          Icons.dashboard_outlined,
          operations ? '$home/ringkasan' : home,
        ),
      },
      if (role == Role.member && study) ...[
        ('Al-Qur’an', Icons.menu_book_outlined, '$home/quran'),
        ('Amalan', Icons.checklist_outlined, '$home/amalan'),
        ('Catatan', Icons.edit_note_outlined, '$home/catatan'),
      ],
      if (role == Role.mentor && attendance)
        ('Scan', Icons.qr_code_scanner_outlined, '$home/scan'),
      if (role == Role.mentor && operations)
        ('Anggota', Icons.groups_outlined, '$home/anggota'),
      if (role == Role.mentor && study)
        ('Monitoring', Icons.insights_outlined, '$home/amalan'),
      if (role == Role.mentor && study)
        ('Penilaian', Icons.assessment_outlined, '$home/asa'),
      if (role == Role.operator && operations) ...[
        ('Kelompok', Icons.groups_outlined, '$home/kelompok'),
        ('Akun', Icons.manage_accounts_outlined, '$home/akun'),
        ('Menu', Icons.grid_view_outlined, home),
      ],
      if (available &&
          (role == Role.operator || capability?.canMonitor == true))
        ('Tahfidz', Icons.bookmark_outline, '$home/hafalan'),
      if (role == Role.member &&
          (capability?.enabled == true || capability?.historyReadable == true))
        (
          'Hafalan',
          Icons.bookmark_outline,
          capability?.enabled == true
              ? '$home/hafalan'
              : '$home/hafalan/riwayat',
        ),
      ('Profil', Icons.person_outline, '$home/profil'),
    ];
    final reduced = MediaQuery.disableAnimationsOf(context);
    final active = items.indexWhere(
      (item) =>
          item.$3 == path ||
          (item.$3 != home && path.startsWith('${item.$3}/')) ||
          (path.startsWith('$home/hafalan') &&
              item.$3 == '$home/hafalan/riwayat'),
    );
    void go(String location) {
      if (path == location) return;
      HapticFeedback.selectionClick();
      context.go(location);
    }

    return Scaffold(
      body: child,
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: halaqahBorder)),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const labelWidth = 72.0;
                  final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
                  final slots = (constraints.maxWidth / (labelWidth * scale))
                      .floor()
                      .clamp(2, items.length);
                  final pinned = {
                    0,
                    for (final (index, item) in items.indexed)
                      if (item.$1 == 'Hafalan' || item.$1 == 'Tahfidz') index,
                    for (final (index, item) in items.indexed)
                      if (item.$1 != 'Menu') index,
                    ...List.generate(items.length, (index) => index),
                  };
                  final shown = slots == items.length
                      ? items.indexed.map((entry) => entry.$1).toSet()
                      : pinned.take(slots - 1).toSet();
                  final extra = items.indexed
                      .where((entry) => !shown.contains(entry.$1))
                      .toList();
                  final selection = active < 0 ? 0 : active;
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final (index, item) in items.indexed)
                        if (shown.contains(index))
                          Expanded(
                            child: _Tab(
                              label: item.$1,
                              icon: item.$2,
                              selected: index == selection,
                              reduced: reduced,
                              onTap: () => go(item.$3),
                            ),
                          ),
                      if (extra.isNotEmpty)
                        Expanded(
                          child: _Tab(
                            label: 'Lainnya',
                            icon: Icons.more_horiz,
                            selected: !shown.contains(selection),
                            reduced: reduced,
                            onTap: () async {
                              final location =
                                  await showModalBottomSheet<String>(
                                    context: context,
                                    useSafeArea: true,
                                    isScrollControlled: true,
                                    showDragHandle: true,
                                    builder: (context) => SafeArea(
                                      top: false,
                                      child: ListView(
                                        shrinkWrap: true,
                                        padding: const EdgeInsets.fromLTRB(
                                          16,
                                          0,
                                          16,
                                          12,
                                        ),
                                        children: [
                                          for (final (index, item) in extra)
                                            ListTile(
                                              leading: Icon(item.$2),
                                              title: Text(item.$1),
                                              selected: index == selection,
                                              onTap: () => Navigator.pop(
                                                context,
                                                item.$3,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                              if (context.mounted && location != null) {
                                go(location);
                              }
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.reduced,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected, reduced;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? halaqahGreen : halaqahMuted;
    final duration = reduced
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: duration,
                      height: 2,
                      width: selected ? 24 : 0,
                      decoration: BoxDecoration(
                        color: halaqahGreen,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 6),
                    AnimatedContainer(
                      duration: duration,
                      width: 44,
                      height: 27,
                      decoration: BoxDecoration(
                        color: selected ? halaqahMint : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: selected
                              ? halaqahMintBorder
                              : Colors.transparent,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Icon(icon, size: 20, color: color),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      label,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: color,
                        fontSize: 12,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
