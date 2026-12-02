import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'tahfidz_controller.dart';
import 'tahfidz_models.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_widgets.dart';

class TahfidzAdminScreen extends StatefulWidget {
  const TahfidzAdminScreen(this.repository, {super.key});
  final TahfidzRepository repository;

  @override
  State<TahfidzAdminScreen> createState() => _TahfidzAdminScreenState();
}

class _TahfidzAdminScreenState extends State<TahfidzAdminScreen> {
  late final _controller = TahfidzController(widget.repository)
    ..addListener(_changed);
  static const _flags = {
    'enabled': 'Aktifkan Tahfidz',
    'pairing_enabled': 'Aktifkan pairing',
    'exam_enabled': 'Aktifkan ujian',
    'pilot_only': 'Batasi ke grup pilot',
    'mentor_exam_assignment_enabled': 'Izinkan Murabbi mengatur penguji',
  };
  static const _rubricFields = {
    'tajwid_weight': 'Bobot tajwid',
    'fluency_weight': 'Bobot kefasihan',
    'mad_weight': 'Bobot mad',
    'passing_score': 'Ambang lulus',
    'min_coverage_pct': 'Cakupan minimum (%)',
  };
  final _rubric = {
    for (final field in _rubricFields.keys) field: TextEditingController(),
  };
  final _pilotIds = <String>{};
  final _audit = <TahfidzJson>[];
  TahfidzJson? _page, _config;
  int? _version;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load({bool more = false}) async {
    final page = await _controller.perform(
      () => widget.repository.adminSettings(
        after: more ? _page?.optionalText('next_cursor') : null,
      ),
    );
    if (!mounted || page == null) return;
    setState(() {
      _page = page;
      if (!more) {
        _audit.clear();
        final config = _config = tahfidzObject(page['config']);
        _pilotIds
          ..clear()
          ..addAll(config.list('pilot_ids').whereType<String>());
        final rubric = tahfidzObject(config['rubric']);
        _version = rubric.integer('version');
        for (final field in _rubric.keys) {
          _rubric[field]!.text = '${rubric[field] ?? ''}';
        }
      }
      _audit.addAll(page.list('audit').map(tahfidzObject));
    });
  }

  Future<void> _save() async {
    final config = _config!;
    if (!await confirmTahfidz(
          context,
          'Simpan konfigurasi?',
          'Akses mengikuti flag dan daftar grup pilot yang dipilih.',
          'Simpan',
        ) ||
        !mounted) {
      return;
    }
    final result = await _controller.send(TahfidzMutation.config, {
      'p_enabled': config['enabled'],
      'p_pairing_enabled': config['pairing_enabled'],
      'p_exam_enabled': config['exam_enabled'],
      'p_pilot_only': config['pilot_only'],
      'p_allow_mentor_assignments': config['mentor_exam_assignment_enabled'],
      'p_pilot_ids': _pilotIds.toList()..sort(),
      'p_expected_updated_at': config['updated_at'],
    });
    if (mounted && result != null) await _load();
  }

  Future<void> _publish() async {
    final numbers = {
      for (final (key, field) in _rubric.entries.map((e) => (e.key, e.value)))
        'p_$key': num.tryParse(field.text),
    };
    if (numbers.values.any(
      (value) => value == null || !value.isFinite || value < 0 || value > 100,
    )) {
      await _controller.perform<void>(
        () async => throw const TahfidzFailure('INVALID_RUBRIC'),
      );
      return;
    }
    if (!await confirmTahfidz(
          context,
          'Terbitkan rubrik?',
          'Sesi ujian berikutnya memakai versi baru.',
          'Terbitkan',
        ) ||
        !mounted) {
      return;
    }
    final result = await _controller.send(TahfidzMutation.rubric, numbers);
    if (mounted && result != null) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final page = _page;
    final disabled = _controller.busy;
    return TahfidzFrame(
      title: 'Pengaturan Tahfidz',
      backLocation: '/pengelola/hafalan',
      controller: _controller,
      refresh: _load,
      emptyLoading: page == null,
      children: [
        if (config != null && page != null) ...[
          const ListTile(title: Text('Akses dan pilot')),
          for (final entry in _flags.entries)
            SwitchListTile(
              title: Text(entry.value),
              value: config[entry.key] == true,
              onChanged: disabled
                  ? null
                  : (value) => setState(() => config[entry.key] = value),
            ),
          ExpansionTile(
            title: Text('Grup pilot (${_pilotIds.length})'),
            children: [
              for (final group in page.list('groups').map(tahfidzObject))
                CheckboxListTile(
                  title: Text(group.text('name')),
                  value: _pilotIds.contains(group.id('id')),
                  onChanged: disabled
                      ? null
                      : (value) => setState(() {
                          if (value == true) {
                            _pilotIds.add(group.id('id'));
                          } else {
                            _pilotIds.remove(group.id('id'));
                          }
                        }),
                ),
            ],
          ),
          FilledButton(
            onPressed: disabled ? null : _save,
            child: const Text('Simpan konfigurasi'),
          ),
          ListTile(
            title: const Text('Rubrik ujian'),
            subtitle: Text('Versi aktif $_version'),
          ),
          for (final field in _rubricFields.entries)
            TextField(
              controller: _rubric[field.key],
              enabled: !disabled,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: field.value),
            ),
          OutlinedButton(
            onPressed: disabled ? null : _publish,
            child: const Text('Terbitkan rubrik baru'),
          ),
          const ListTile(title: Text('Audit Tahfidz')),
          if (_audit.isEmpty)
            const ListTile(title: Text('Belum ada tindakan audit.')),
          for (final row in _audit)
            ListTile(
              title: Text(switch (row.text('action')) {
                'config' => 'Perubahan konfigurasi',
                'void' => 'Bukti dibatalkan',
                'replacement' => 'Sesi pengganti',
                'participant_erasure' => 'Penghapusan peserta',
                _ => 'Tindakan Tahfidz',
              }),
              subtitle: Text(
                [
                  if (row
                          .time('created_at')
                          ?.toUtc()
                          .add(const Duration(hours: 7))
                      case final date?)
                    '${tahfidzDate(date)} ${date.toIso8601String().substring(11, 16)} WIB',
                  ?row.optionalText('reason'),
                ].join('\n'),
              ),
            ),
          if (page.optionalText('next_cursor') != null)
            OutlinedButton(
              onPressed: disabled ? null : () => _load(more: true),
              child: const Text('Muat audit berikutnya'),
            ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    for (final field in _rubric.values) {
      field.dispose();
    }
    super.dispose();
  }
}
