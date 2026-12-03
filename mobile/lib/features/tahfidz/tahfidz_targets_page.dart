import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/brand.dart';
import '../../app/theme.dart';
import 'tahfidz_capabilities.dart';
import 'tahfidz_controller.dart';
import 'tahfidz_models.dart';
import 'tahfidz_quran_index.dart';
import 'tahfidz_recitation.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_widgets.dart';

class TahfidzTargetsPage extends StatefulWidget {
  const TahfidzTargetsPage(
    this.repository,
    this.capabilities,
    this.section,
    this.query, {
    super.key,
  });
  final TahfidzRepository repository;
  final TahfidzCapabilities capabilities;
  final String section;
  final Map<String, String> query;

  @override
  State<TahfidzTargetsPage> createState() => _TahfidzTargetsPageState();
}

class _TahfidzTargetsPageState extends State<TahfidzTargetsPage> {
  late final _controller = TahfidzController(widget.repository)
    ..addListener(_changed);
  final _juz = <int>{};
  final _start = TextEditingController();
  final _end = TextEditingController();
  TahfidzDashboard? _dashboard;
  TahfidzProgress? _progress;
  TahfidzTarget? _target;
  TahfidzMilestone? _milestone;
  TahfidzVerse? _focused;
  bool _resumePractice = true;
  String? _resume;
  final _notes = <TahfidzJson>[];
  final _alerts = <({String id, String label})>[];
  DateTime? _date;
  var _activity = 'ziyadah';
  var _mode = 'listening';

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    await _controller.perform(() async {
      final dashboard = await widget.repository.dashboard();
      if (!mounted) return;
      _dashboard = dashboard;
      _target = dashboard.target;
      if (_target case final target?) {
        final wanted =
            int.tryParse(widget.query['surah'] ?? '') ?? target.position?.surah;
        final start =
            int.tryParse(widget.query['start'] ?? '') ?? target.position?.ayah;
        final candidates = target.milestones.where(
          (row) =>
              row.surah == wanted &&
              (start == null || (start >= row.start && start <= row.end)),
        );
        if (target.milestones.isNotEmpty) {
          _select(candidates.firstOrNull ?? target.milestones.first, start);
        }
        if (widget.section == 'latihan') {
          final row = _milestone;
          if (row != null) {
            final ayah = _resumePractice
                ? int.tryParse(_start.text) ?? row.start
                : row.start;
            _focused = TahfidzVerse(row.surah, ayah);
          }
          final value = await widget.repository.progress(
            target.id,
            surah: _milestone?.surah,
            cursor: _practiceCursor,
          );
          if (mounted) _progress = value;
        }
      }
      if (widget.section.isEmpty && widget.capabilities.historyReadable) {
        final pages = await Future.wait(
          ['reciter', 'listener'].map(
            (role) => widget.repository.history((
              perspective: role,
              from: null,
              until: null,
              juz: null,
              mode: null,
              activity: null,
              cursor: null,
            )),
          ),
        );
        if (!mounted) return;
        _alerts
          ..clear()
          ..addAll([
            for (final row in pages[0].items.where(
              (row) => row.status == 'reviewed',
            ))
              (id: row.key.sessionId, label: 'Hasil siap diperiksa'),
            for (final row in pages[1].items.where(
              (row) => row.status == 'disputed',
            ))
              (id: row.key.sessionId, label: 'Sesi perlu koreksi'),
          ]);
        final candidates = pages
            .expand((page) => page.items)
            .where(
              (row) => !const {
                'completed',
                'voided',
                'cancelled',
                'expired',
              }.contains(row.status),
            )
            .toList();
        candidates.sort(
          (a, b) =>
              DateTime.parse(b.key.createdAt)
                  .compareTo(DateTime.parse(a.key.createdAt)),
        );
        _resume = candidates.firstOrNull?.key.sessionId;
        try {
          final notes = await widget.repository.memberNotes();
          if (mounted) {
            _notes
              ..clear()
              ..addAll(notes.map(tahfidzObject));
          }
        } on TahfidzFailure {
          // Older staging contracts can still show the dashboard and history.
        }
      }
    });
  }

  void _select(TahfidzMilestone row, [int? preferred]) {
    _milestone = row;
    _start.text =
        (preferred != null && preferred >= row.start && preferred <= row.end
                ? preferred
                : row.start)
            .toString();
    _end.text = row.end.toString();
    final preferredEnd = int.tryParse(widget.query['end'] ?? '');
    if (preferredEnd != null &&
        preferredEnd >= int.parse(_start.text) &&
        preferredEnd <= row.end) {
      _end.text = preferredEnd.toString();
    }
  }

  int? get _milestoneStartCursor {
    final row = _milestone;
    if (row == null) return null;
    final offset = tahfidzOrdinal(row.surah, row.start) - 1;
    return offset == 0 ? null : offset;
  }

  int? get _practiceCursor {
    final row = _milestone;
    final position = _target?.position;
    if (!_resumePractice ||
        row == null ||
        position == null ||
        position.surah != row.surah ||
        position.ayah < row.start ||
        position.ayah > row.end) {
      return _milestoneStartCursor;
    }
    final offset = tahfidzOrdinal(position.surah, position.ayah) - 1;
    return offset == 0 ? null : offset;
  }

  bool get _morePractice {
    final cursor = _progress?.cursor;
    final row = _milestone;
    return cursor != null &&
        row != null &&
        cursor < tahfidzOrdinal(row.surah, row.end);
  }

  Future<void> _chooseMilestone(TahfidzMilestone row) async {
    setState(() {
      _select(row);
      _progress = null;
      _resumePractice = false;
      _focused = TahfidzVerse(row.surah, row.start);
    });
    if (widget.section == 'latihan') await _loadProgress();
  }

  Future<void> _loadProgress({bool more = false}) async {
    final value = await _controller.perform(
      () => widget.repository.progress(
        _target!.id,
        surah: _milestone?.surah,
        cursor: more ? _progress?.cursor : _milestoneStartCursor,
      ),
    );
    if (!mounted || value == null) return;
    setState(() {
      _progress = more && _progress != null
          ? TahfidzProgress.merge(_progress!, value)
          : value;
      _target = value.target;
      final previous = _milestone;
      if (previous != null) {
        _milestone = _target?.milestones
            .where(
              (item) =>
                  item.juz == previous.juz &&
                  item.surah == previous.surah &&
                  item.start == previous.start &&
                  item.end == previous.end,
            )
            .firstOrNull;
      }
    });
  }

  Future<void> _saveTarget() async {
    final replace = _target != null;
    if (replace &&
        !await confirmTahfidz(
          context,
          'Ganti target?',
          'Target sebelumnya masuk arsip. Riwayat hafalan tetap tersedia.',
          'Ganti target',
        )) {
      return;
    }
    if (!mounted) return;
    final juz = _juz.toList()..sort();
    final result = await _controller.send(TahfidzMutation.createTarget, {
      'p_juz': juz,
      'p_replace': replace,
      'p_target_date': _date == null ? null : tahfidzDate(_date!),
    });
    if (mounted && result != null) {
      showHalaqahNotice(context, 'Target hafalan tersimpan.');
      _juz.clear();
      await _load();
    }
  }

  Future<void> _archive() async {
    if (!await confirmTahfidz(
      context,
      'Arsipkan target?',
      'Riwayat hafalan tetap tersedia.',
      'Arsipkan',
    )) {
      return;
    }
    if (!mounted) return;
    final result = await _controller.send(TahfidzMutation.archiveTarget, {
      'p_target_id': _target!.id,
    });
    if (mounted && result != null) await _load();
  }

  bool get _validRange {
    final row = _milestone;
    final start = int.tryParse(_start.text);
    final end = int.tryParse(_end.text);
    return row != null &&
        start != null &&
        end != null &&
        start >= row.start &&
        end <= row.end &&
        end >= start;
  }

  Future<void> _createSession() async {
    final id = await _controller.send(TahfidzMutation.createSession, {
      'p_target_id': _target!.id,
      'p_surah': _milestone!.surah,
      'p_ayah_start': int.parse(_start.text),
      'p_ayah_end': int.parse(_end.text),
      'p_activity_type': _activity,
      'p_assessment_mode': _mode,
    });
    if (mounted && id != null) {
      openTahfidz(context, 'sesi', {'id': TahfidzSession(id).id});
    }
  }

  Widget _milestones() => InputDecorator(
    decoration: const InputDecoration(labelText: 'Bagian target'),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<TahfidzMilestone>(
        isExpanded: true,
        value: _milestone,
        items: [
          for (final row in _target!.milestones)
            DropdownMenuItem(
              value: row,
              child: Text(
                'Juz ${row.juz} · ${row.label}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _controller.busy
            ? null
            : (row) {
                if (row != null) unawaited(_chooseMilestone(row));
              },
      ),
    ),
  );

  List<Widget> _home() {
    final cap = widget.capabilities;
    final data = _dashboard;
    final target = _target;
    final actions = <(String, IconData, String)>[
      if (cap.canTarget) ('Target hafalan', Icons.flag_outlined, 'target'),
      if (cap.canPair && target != null)
        ('Setor hafalan', Icons.qr_code_2, 'setor'),
      if (cap.canPair) ('Simak setoran', Icons.qr_code_scanner, 'simak'),
      if (cap.historyReadable) ('Riwayat', Icons.history, 'riwayat'),
    ];
    return [
      for (final alert in _alerts)
        Card(
          child: ListTile(
            title: Text(alert.label),
            leading: const Icon(Icons.notifications_outlined),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openTahfidz(context, 'sesi', {'id': alert.id}),
          ),
        ),
      if (_resume case final id?)
        Card(
          color: const Color(0xffeef2ff),
          child: ListTile(
            leading: const Icon(
              Icons.play_circle_outline,
              color: Color(0xff3730a3),
            ),
            title: const Text('Lanjutkan sesi setoran'),
            subtitle: const Text('Buka sesi untuk melihat status terbaru.'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openTahfidz(context, 'sesi', {'id': id}),
          ),
        ),
      if (target != null)
        TahfidzTargetCard(
          target,
          onDetail: cap.canTarget ? () => openTahfidz(context, 'target') : null,
          actions: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              if (cap.canTarget)
                FilledButton(
                  onPressed: () => openTahfidz(context, 'latihan'),
                  child: const Text('Lanjut menghafal'),
                ),
              if (cap.canPair)
                OutlinedButton(
                  onPressed: () => openTahfidz(context, 'setor'),
                  child: const Text('Siapkan setoran'),
                ),
            ],
          ),
        )
      else
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.flag_outlined, color: halaqahGreen),
                const SizedBox(height: 10),
                Text(
                  'Belum ada target hafalan',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                if (cap.canTarget) ...[
                  const SizedBox(height: 4),
                  const Text('Pilih juz yang ingin dihafal.'),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => openTahfidz(context, 'target'),
                    child: const Text('Tentukan target'),
                  ),
                ],
              ],
            ),
          ),
        ),
      if (actions.isNotEmpty)
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Aksi cepat',
                  style: TextStyle(
                    color: halaqahMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final scaledWidth = MediaQuery.textScalerOf(context)
                        .scale(132);
                    final columns = constraints.maxWidth >= 2 * scaledWidth + 8
                        ? 2
                        : 1;
                    final width =
                        (constraints.maxWidth - 8 * (columns - 1)) / columns;
                    return Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final (label, icon, section) in actions)
                          SizedBox(
                            width: width,
                            child: Material(
                              color: halaqahMint,
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(12),
                                ),
                                side: BorderSide(color: halaqahControlBorder),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => openTahfidz(context, section),
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(icon, size: 18, color: halaqahGreen),
                                      const SizedBox(width: 7),
                                      Flexible(
                                        child: Text(
                                          label,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      if (data != null)
        for (final (role, label) in [
          ('reciter', 'Sebagai penyetor'),
          ('listener', 'Sebagai penyimak'),
        ])
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: halaqahMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      Expanded(
                        child: _metric(
                          data.count(role, 'completed_sessions'),
                          'Sesi selesai',
                        ),
                      ),
                      Expanded(
                        child: _metric(
                          data.count(role, 'distinct_peers'),
                          role == 'reciter' ? 'Penyimak unik' : 'Penyetor unik',
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Expanded(
                        child: _metric(
                          data.count(role, 'tested_ayahs'),
                          role == 'reciter' ? 'Ayat diuji' : 'Ayat disimak',
                        ),
                      ),
                      Expanded(
                        child: _metric(
                          tahfidzObject(data.activity[role])['exam_sessions']
                                  as int? ??
                              0,
                          'Sesi ujian',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      if (_notes.isNotEmpty)
        Card(
          child: Column(
            children: [
              const ListTile(title: Text('Catatan Murabbi')),
              for (final note in _notes)
                ListTile(title: Text(note.text('body'))),
            ],
          ),
        ),
    ];
  }

  Widget _metric(int amount, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$amount', style: Theme.of(context).textTheme.titleLarge),
        Text(label, style: const TextStyle(color: halaqahMuted)),
      ],
    ),
  );

  List<Widget> _targetForm() => [
    if (_target case final target?) ...[
      TahfidzTargetCard(target),
      for (final row in target.milestones)
        ListTile(
          title: Text('Juz ${row.juz} · ${row.label}'),
          subtitle: Text(
            '${row.verified} dari ${row.end - row.start + 1} ayat terverifikasi',
          ),
          onTap: () => openTahfidz(context, 'latihan', {
            'surah': '${row.surah}',
            'start': '${row.start}',
          }),
        ),
      TextButton(
        onPressed: _controller.busy ? null : _archive,
        child: const Text('Arsipkan target'),
      ),
    ],
    Text('Pilih juz', style: Theme.of(context).textTheme.titleMedium),
    Wrap(
      spacing: 8,
      runSpacing: 4,
      children: [
        for (var juz = 1; juz <= 30; juz++)
          FilterChip(
            label: Text('Juz $juz'),
            selected: _juz.contains(juz),
            onSelected: _controller.busy
                ? null
                : (selected) => setState(() {
                    if (selected) {
                      _juz.add(juz);
                    } else {
                      _juz.remove(juz);
                    }
                  }),
          ),
      ],
    ),
    if (_juz.isNotEmpty) ...[
      const SizedBox(height: 12),
      Text('${_juz.length} juz dipilih'),
      ...tahfidzJuzPreview(_juz).map((range) => Text(range)),
    ],
    OutlinedButton.icon(
      icon: const Icon(Icons.event),
      label: Text(
        _date == null ? 'Tanggal target (opsional)' : tahfidzDate(_date!),
      ),
      onPressed: _controller.busy
          ? null
          : () async {
              final now = DateTime.now();
              final result = await showDatePicker(
                context: context,
                firstDate: DateTime(now.year, now.month, now.day),
                lastDate: DateTime(now.year + 5),
                initialDate: _date ?? now,
              );
              if (mounted && result != null) setState(() => _date = result);
            },
    ),
    if (_date != null)
      TextButton(
        onPressed: () => setState(() => _date = null),
        child: const Text('Hapus tanggal'),
      ),
    FilledButton(
      onPressed: _juz.isEmpty || _controller.busy ? null : _saveTarget,
      child: Text(_target == null ? 'Buat target' : 'Ganti target'),
    ),
  ];

  List<Widget> _practice() => [
    if (_target == null)
      const ListTile(title: Text('Buat target untuk mulai latihan.'))
    else ...[
      TahfidzTargetCard(_target!),
      _milestones(),
      if (_focused case final verse?) TahfidzRecitation(verse: verse),
      if (_resumePractice && _practiceCursor != _milestoneStartCursor)
        TextButton(
          onPressed: _controller.busy
              ? null
              : () => _chooseMilestone(_milestone!),
          child: const Text('Awal bagian'),
        ),
      OutlinedButton(
        onPressed: () {
          setState(() => _focused = null);
          context.push('/anggota/quran');
        },
        child: const Text('Buka Al-Qur’an'),
      ),
      if (_milestone case final row? when widget.capabilities.canPair)
        FilledButton(
          onPressed: () {
            final verse = _focused;
            setState(() => _focused = null);
            openTahfidz(context, 'setor', {
              'surah': '${row.surah}',
              'start': '${verse?.ayah ?? row.start}',
              'end': '${verse?.ayah ?? row.end}',
            });
          },
          child: Text(_focused == null ? 'Setor bagian ini' : 'Setor ayat ini'),
        ),
      if (_progress case final page?)
        for (final item in page.ayahs.where(
          (item) =>
              _milestone == null ||
              (item.verse.ayah >= _milestone!.start &&
                  item.verse.ayah <= _milestone!.end),
        ))
          _practiceCard(item.verse, item.state, item.verified, item.revision),
      if (_morePractice)
        OutlinedButton(
          onPressed: _controller.busy ? null : () => _loadProgress(more: true),
          child: const Text('Muat ayat berikutnya'),
        ),
    ],
  ];

  Widget _practiceCard(
    TahfidzVerse verse,
    String state,
    bool verified,
    bool revision,
  ) {
    final selected =
        _focused?.surah == verse.surah && _focused?.ayah == verse.ayah;
    final busy = _controller.busy || _target?.active != true;
    return Card(
      color: selected ? halaqahMint : Colors.white,
      child: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: halaqahCanvas,
              child: Text('${verse.ayah}'),
            ),
            title: Text('Ayat ${verse.ayah}'),
            subtitle: Text(
              revision
                  ? 'Perlu diulang'
                  : verified
                  ? 'Terverifikasi'
                  : switch (state) {
                      'learning' => 'Belajar',
                      'ready' => 'Siap disetor',
                      _ => 'Belum dilatih',
                    },
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _focused = verse),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
            child: Row(
              children: [
                for (final (value, label) in [
                  ('not_started', 'Belum'),
                  ('learning', 'Belajar'),
                  ('ready', 'Siap'),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Semantics(
                        selected: state == value,
                        child: state == value
                            ? FilledButton(
                                onPressed: busy
                                    ? null
                                    : () => _savePractice(verse, value),
                                child: Text(label),
                              )
                            : OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () => _savePractice(verse, value),
                                child: Text(label),
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _savePractice(TahfidzVerse verse, String state) async {
    final result = await _controller.send(TahfidzMutation.practice, {
      'p_target_id': _target!.id,
      'p_surah': verse.surah,
      'p_ayah': verse.ayah,
      'p_practice_state': state,
      'p_save_position': true,
    });
    if (mounted && result != null) {
      setState(() => _focused = verse);
      await _loadProgress();
    }
  }

  List<Widget> _setor() => [
    if (_target == null)
      const ListTile(title: Text('Buat target untuk memulai setoran.'))
    else ...[
      _milestones(),
      const SizedBox(height: 12),
      TextField(
        controller: _start,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Ayat awal'),
        onChanged: (_) => setState(() {}),
      ),
      TextField(
        controller: _end,
        keyboardType: TextInputType.number,
        decoration: const InputDecoration(labelText: 'Ayat akhir'),
        onChanged: (_) => setState(() {}),
      ),
      if (!_validRange) const Text('Pilih rentang ayat dalam bagian target.'),
      DropdownButtonFormField<String>(
        initialValue: _activity,
        decoration: const InputDecoration(labelText: 'Aktivitas'),
        items: [
          const DropdownMenuItem(value: 'ziyadah', child: Text('Ziyadah')),
          const DropdownMenuItem(value: 'murajaah', child: Text('Muraja’ah')),
          const DropdownMenuItem(value: 'ikhtibar', child: Text('Ikhtibar')),
        ],
        onChanged: _controller.busy
            ? null
            : (value) {
                if (value != null) {
                  setState(() {
                    _activity = value;
                    _mode = value == 'ikhtibar' ? 'exam' : 'listening';
                  });
                }
              },
      ),
      if (_activity == 'ikhtibar')
        const Text('Ikhtibar wajib memakai mode ujian.')
      else
        DropdownButtonFormField<String>(
          key: ValueKey(_activity),
          initialValue: _mode,
          decoration: const InputDecoration(labelText: 'Mode penilaian'),
          items: const [
            DropdownMenuItem(value: 'listening', child: Text('Penyimakan')),
            DropdownMenuItem(value: 'exam', child: Text('Ujian')),
          ],
          onChanged: _controller.busy
              ? null
              : (value) {
                  if (value != null) setState(() => _mode = value);
                },
        ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: _controller.busy || !_validRange ? null : _createSession,
        child: const Text('Buat sesi'),
      ),
    ],
  ];

  @override
  Widget build(BuildContext context) => TahfidzFrame(
    title: switch (widget.section) {
      'target' => 'Target hafalan',
      'latihan' => 'Latihan hafalan',
      'setor' => 'Setor hafalan',
      _ => 'Hafalan',
    },
    controller: _controller,
    refresh: _load,
    emptyLoading: _dashboard == null,
    children: _dashboard == null
        ? []
        : switch (widget.section) {
            'target' => _targetForm(),
            'latihan' => _practice(),
            'setor' => _setor(),
            _ => _home(),
          },
  );

  @override
  void dispose() {
    _controller.dispose();
    _start.dispose();
    _end.dispose();
    super.dispose();
  }
}
