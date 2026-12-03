import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'tahfidz_controller.dart';
import 'tahfidz_models.dart';

const tahfidzHome = '/anggota/hafalan';
const tahfidzSections = [
  'target',
  'latihan',
  'setor',
  'simak',
  'sesi',
  'riwayat',
];

void openTahfidz(
  BuildContext context,
  String section, [
  Map<String, String> query = const {},
]) {
  context.push(
    Uri(
      path: '$tahfidzHome/$section',
      queryParameters: query.isEmpty ? null : query,
    ).toString(),
  );
}

String tahfidzDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

Future<bool> confirmTahfidz(
  BuildContext context,
  String title,
  String description,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Kembali'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class TahfidzFrame extends StatelessWidget {
  const TahfidzFrame({
    super.key,
    required this.title,
    required this.children,
    this.controller,
    this.refresh,
    this.emptyLoading = false,
    this.backLocation,
  });
  final String title;
  final List<Widget> children;
  final TahfidzController? controller;
  final Future<void> Function()? refresh;
  final bool emptyLoading;
  final String? backLocation;

  @override
  Widget build(BuildContext context) {
    final error = controller?.error;
    final busy = controller?.busy ?? false;
    final content = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        if (busy && !emptyLoading)
          const LinearProgressIndicator(semanticsLabel: 'Memuat Tahfidz'),
        if (error != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text(error.message, semanticsLabel: error.message),
              trailing: refresh == null
                  ? null
                  : IconButton(
                      tooltip: 'Muat ulang',
                      onPressed: busy ? null : () => unawaited(refresh!()),
                      icon: const Icon(Icons.refresh),
                    ),
            ),
          ),
        if (emptyLoading && busy)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          ),
        ...children,
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        leading: BackButton(
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(
                backLocation ?? (title == 'Hafalan' ? '/anggota' : tahfidzHome),
              );
            }
          },
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: refresh == null
                ? content
                : RefreshIndicator(onRefresh: refresh!, child: content),
          ),
        ),
      ),
    );
  }
}

class TahfidzTargetCard extends StatelessWidget {
  const TahfidzTargetCard(
    this.target, {
    super.key,
    this.onDetail,
    this.actions,
  });
  final TahfidzTarget target;
  final VoidCallback? onDetail;
  final Widget? actions;

  @override
  Widget build(BuildContext context) => Card(
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: halaqahMintBorder),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Juz ${target.juz.join(', ')}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (onDetail != null)
                TextButton(onPressed: onDetail, child: const Text('Detail')),
            ],
          ),
          if (target.date != null) Text('Tanggal target ${target.date}'),
          const SizedBox(height: 10),
          Text(
            'Ayat terverifikasi',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: halaqahMuted),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${target.verified} / ${target.total}',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: halaqahGreenDark),
                ),
              ),
              Text(
                '${target.total == 0 ? 0 : (100 * target.verified / target.total).round()}%',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: halaqahGreen),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            borderRadius: BorderRadius.circular(10),
            minHeight: 8,
            value: target.total == 0
                ? 0
                : (target.verified / target.total).clamp(0, 1).toDouble(),
            semanticsLabel: 'Progres terverifikasi',
          ),
          const SizedBox(height: 8),
          Text(
            '${target.practiced} dilatih · ${target.revision} perlu diulang',
          ),
          if (target.position case final position?)
            Text('Posisi terakhir · ${position.label}'),
          if (actions case final row?) ...[const SizedBox(height: 12), row],
        ],
      ),
    ),
  );
}
