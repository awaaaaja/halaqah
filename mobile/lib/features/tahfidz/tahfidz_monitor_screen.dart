import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../study/report.dart';
import 'tahfidz_capabilities.dart';
import 'tahfidz_controller.dart';
import 'tahfidz_models.dart';
import 'tahfidz_report.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_widgets.dart';

class TahfidzMonitorScreen extends StatefulWidget {
  const TahfidzMonitorScreen(
    this.repository, {
    required this.operator,
    this.capabilities,
    super.key,
  });
  final TahfidzRepository repository;
  final bool operator;
  final TahfidzCapabilities? capabilities;

  @override
  State<TahfidzMonitorScreen> createState() => _TahfidzMonitorScreenState();
}

class _TahfidzMonitorScreenState extends State<TahfidzMonitorScreen> {
  late final _controller = TahfidzController(widget.repository)
    ..addListener(_changed);
  final _note = TextEditingController();
  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  TahfidzJson? _page;
  TahfidzJson? _analytics;
  List<TahfidzJson> _items = [];
  var _view = 'members';
  String? _group, _subject, _session, _mode, _activity;
  DateTimeRange? _range;
  bool _visible = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) =>
          _foreground = state == AppLifecycleState.resumed,
    );
    unawaited(_initialize());
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (_foreground &&
          _subject == null &&
          _session == null &&
          _page != null &&
          !_controller.busy &&
          ModalRoute.isCurrentOf(context) == true) {
        unawaited(_refreshOverview());
      }
    });
  }

  Future<void> _initialize() async {
    await _load();
    await _loadAnalytics();
  }

  Future<void> _refreshOverview() async {
    await _refreshSummary();
    if (mounted && _subject == null && _session == null) {
      await _loadAnalytics();
    }
  }

  Future<void> _loadAnalytics() async {
    final value = await _controller.perform(
      () => widget.repository.analytics(),
    );
    if (!mounted || value == null) return;
    setState(() => _analytics = value);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  TahfidzJson _query({String? cursor, int limit = 25}) => {
    'p_group_id': _group,
    'p_subject_id': _subject,
    'p_session_id': _session,
    'p_from': _range == null ? null : tahfidzDate(_range!.start),
    'p_until': _range == null ? null : tahfidzDate(_range!.end),
    'p_view': _view,
    'p_after': cursor,
    'p_limit': limit,
    'p_mode': _mode,
    'p_activity': _activity,
  };

  Future<void> _refreshSummary() async {
    final snapshot = _page;
    final value = await _controller.perform(
      () => widget.repository.monitor(_query(limit: 1)),
    );
    if (!mounted || _page != snapshot || snapshot == null) return;
    setState(() {
      if (value == null) {
        _page = null;
        _items = [];
      } else {
        _page = {...snapshot, 'summary': value['summary']};
      }
    });
  }

  Future<void> _load({bool more = false}) async {
    if (!more && mounted) {
      setState(() {
        _page = null;
        _items = [];
      });
    }
    final page = await _controller.perform(
      () => widget.repository.monitor(
        _query(cursor: more ? _page?.optionalText('next_cursor') : null),
      ),
    );
    if (!mounted || page == null) return;
    setState(() {
      _page = page;
      _items.addAll(page.list('items').map(tahfidzObject));
    });
  }

  void _select(String view, {String? subject, String? session}) {
    setState(() {
      _view = view;
      _subject = subject;
      _session = session;
      _note.clear();
      _visible = false;
    });
    unawaited(_load());
  }

  Future<void> _dates() async {
    final next = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (mounted && next != null && !_controller.busy) {
      setState(() => _range = next);
      _select(_view);
    }
  }

  Future<void> _saveNote() async {
    final result = await _controller.send(TahfidzMutation.mentorNote, {
      'p_subject_id': _subject,
      'p_body': _note.text.trim(),
      'p_visible_to_member': _visible,
    });
    if (mounted && result != null) {
      _note.clear();
      await _load();
    }
  }

  Future<void> _assign(TahfidzJson row) async {
    final enabled = row['is_examiner'] != true;
    final confirmed = await confirmTahfidz(
      context,
      enabled ? 'Tugaskan penguji?' : 'Cabut penugasan?',
      row.text('name'),
      enabled ? 'Tugaskan' : 'Cabut',
    );
    if (!confirmed || !mounted) return;
    final result = await _controller.send(TahfidzMutation.examiner, {
      'p_examiner_id': row.id('id'),
      'p_group_id': row['group_id'],
      'p_enabled': enabled,
    });
    if (mounted && result != null) await _load();
  }

  Widget _option(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> changed,
  ) => ListTile(
    title: Text(label),
    trailing: DropdownButton<String>(
      value: value ?? '',
      items: [
        const DropdownMenuItem(value: '', child: Text('Semua')),
        for (final option in options.entries)
          DropdownMenuItem(value: option.key, child: Text(option.value)),
      ],
      onChanged: _controller.busy
          ? null
          : (selected) {
              changed(selected?.isEmpty == true ? null : selected);
              _select(_view);
            },
    ),
  );

  String _stamp(TahfidzJson row) {
    final time = row.time('created_at')?.toUtc().add(const Duration(hours: 7));
    return time == null
        ? ''
        : '${tahfidzDate(time)} ${time.toIso8601String().substring(11, 16)} WIB';
  }

  Future<ReportSnapshot> _report() async {
    final filter = _query();
    final groups = _page!.list('groups').map(tahfidzObject);
    final group =
        groups.where((row) => row['id'] == _group).firstOrNull?.text('name') ??
        'Semua kelompok';
    final snapshot = await widget.repository.report({
      for (final key in [
        'p_group_id',
        'p_from',
        'p_until',
        'p_mode',
        'p_activity',
      ])
        key: filter[key],
    });
    final summary = tahfidzObject(snapshot['summary']);
    return ReportSnapshot(
      'Laporan Tahfidz',
      '$group · ${filter['p_from'] ?? 'Semua awal'} – ${filter['p_until'] ?? 'Semua akhir'} WIB · '
          '${filter['p_mode'] ?? 'Semua mode'} · ${filter['p_activity'] ?? 'Semua aktivitas'} · '
          '${summary.integer('completed_sessions')} sesi sah · ${summary.integer('tested_ayahs')} pengujian ayat',
      tahfidzReportHeadings,
      tahfidzReportRows(snapshot.list('items')),
    );
  }

  Future<void> _void(TahfidzJson row) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => const _VoidEvidenceDialog(),
    );
    if (!mounted || reason == null) return;
    final result = await _controller.send(TahfidzMutation.voidSession, {
      'p_session_id': row.id('id'),
      'p_expected_revision': row.integer('revision'),
      'p_reason': reason,
    });
    if (mounted && result != null) {
      await _load();
      await _loadAnalytics();
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _page;
    final summary = page == null ? null : tahfidzObject(page['summary']);
    final groups =
        page?.list('groups').map(tahfidzObject) ?? const <TahfidzJson>[];
    final analytics = _analytics;
    final groupRows = analytics == null
        ? const <TahfidzJson>[]
        : analytics.list('groups').map(tahfidzObject).toList();
    final pendingRows = analytics == null
        ? const <TahfidzJson>[]
        : analytics.list('pending').map(tahfidzObject).toList();
    return TahfidzFrame(
      title: 'Monitoring Tahfidz',
      backLocation: widget.operator ? '/pengelola' : '/mentor',
      controller: _controller,
      refresh: _load,
      children: [
        if (widget.operator)
          OutlinedButton(
            onPressed: () => context.push('/pengelola/hafalan/pengaturan'),
            child: const Text('Pengaturan Tahfidz'),
          ),
        if (widget.capabilities?.canPair == true)
          FilledButton(
            onPressed: () => context.push('/mentor/hafalan/simak'),
            child: const Text('Simak setoran'),
          ),
        if (widget.operator && groupRows.isNotEmpty) ...[
          const ListTile(title: Text('Ringkasan global')),
          if (_group != null)
            TextButton(
              onPressed: _controller.busy
                  ? null
                  : () {
                      setState(() => _group = null);
                      _select('members');
                    },
              child: const Text('Semua kelompok'),
            ),
          for (final row in groupRows)
            Card(
              child: ListTile(
                title: Text(row.text('name')),
                subtitle: Text(
                  '${row.integer('members')} anggota · '
                  '${row.integer('completed_sessions')} sesi sah\n'
                  '${row.integer('tested_ayahs')} ayat diuji · '
                  '${row.integer('pending_review')} menunggu · '
                  '${row.integer('disputed')} koreksi',
                ),
                onTap: _controller.busy
                    ? null
                    : () {
                        setState(() => _group = row.id('id'));
                        _select('members');
                      },
              ),
            ),
        ],
        if (pendingRows.isNotEmpty) ...[
          const ListTile(title: Text('Menunggu tindakan')),
          for (final row in pendingRows)
            ListTile(
              title: Text(
                '${row.text('member_name')} · '
                '${tahfidzStatus(row.text('status'))}',
              ),
              subtitle: Text(
                '${_stamp(row)} · ${row.optionalText('group_name') ?? ''}',
              ),
              onTap: _controller.busy
                  ? null
                  : () {
                      if (widget.operator) {
                        setState(() => _group = row.optionalText('group_id'));
                      }
                      _select('sessions', session: row.id('id'));
                    },
            ),
        ],
        ExpansionTile(
          title: const Text('Filter monitoring'),
          children: [
            if (widget.operator && groups.isNotEmpty)
              _option('Kelompok', _group, {
                for (final row in groups) row.id('id'): row.text('name'),
              }, (value) => _group = value),
            ListTile(
              title: Text(
                _range == null
                    ? 'Semua tanggal (WIB)'
                    : '${tahfidzDate(_range!.start)} – ${tahfidzDate(_range!.end)}',
              ),
              onTap: _controller.busy ? null : _dates,
              trailing: _range == null
                  ? const Icon(Icons.event)
                  : IconButton(
                      tooltip: 'Hapus filter tanggal',
                      onPressed: _controller.busy
                          ? null
                          : () {
                              _range = null;
                              _select(_view);
                            },
                      icon: const Icon(Icons.close),
                    ),
            ),
            _option('Mode', _mode, {
              'listening': 'Penyimakan',
              'exam': 'Ujian',
            }, (value) => _mode = value),
            _option('Aktivitas', _activity, {
              'ziyadah': 'Ziyadah',
              'murajaah': 'Muraja’ah',
              'ikhtibar': 'Ikhtibar',
            }, (value) => _activity = value),
          ],
        ),
        if (summary != null)
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Anggota'),
                  trailing: Text('${summary.integer('members')}'),
                ),
                ListTile(
                  title: const Text('Sesi sah dan ayat diuji'),
                  subtitle: Text(
                    '${summary.integer('completed_sessions')} sesi · ${summary.integer('tested_ayahs')} pengujian ayat',
                  ),
                ),
                ListTile(
                  title: const Text('Keputusan dan koreksi'),
                  subtitle: Text(
                    '${summary.integer('pending_review')} menunggu keputusan · ${summary.integer('disputed')} perlu koreksi',
                  ),
                ),
              ],
            ),
          ),
        if (widget.operator &&
            page != null &&
            _subject == null &&
            _session == null)
          ReportActions(
            enabled: !_controller.busy,
            source: _report,
            beforeShare: () async {
              final check = await widget.repository.monitor(_query(limit: 1));
              if (check['operator'] != true) {
                throw const TahfidzFailure('FORBIDDEN');
              }
            },
          ),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'members', label: Text('Anggota')),
            ButtonSegment(value: 'sessions', label: Text('Sesi')),
          ],
          selected: {_view},
          onSelectionChanged: _controller.busy
              ? null
              : (value) => _select(value.single),
        ),
        if (_subject != null && _view == 'members')
          TextButton(
            onPressed: _controller.busy
                ? null
                : () => _select('sessions', subject: _subject),
            child: const Text('Sesi anggota ini'),
          ),
        if (page != null && _items.isEmpty)
          const ListTile(title: Text('Tidak ada data pada cakupan ini.')),
        for (final row in _items)
          if (_view == 'members')
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(row.text('name')),
                    subtitle: Text(
                      '${row.integer('verified_ayahs')} ayat terverifikasi',
                    ),
                    onTap: _controller.busy
                        ? null
                        : () => _select('members', subject: row.id('id')),
                  ),
                  if (TahfidzTarget.optional(row['target']) case final target?)
                    TahfidzTargetCard(target),
                  if (_subject != null &&
                      page?['can_assign'] == true &&
                      row['group_id'] != null)
                    TextButton(
                      onPressed: _controller.busy ? null : () => _assign(row),
                      child: Text(
                        row['is_examiner'] == true
                            ? 'Cabut penugasan penguji'
                            : 'Tugaskan penguji',
                      ),
                    ),
                ],
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: Text(
                      '${row.text('member_name')} · ${tahfidzStatus(row.text('status'))}',
                    ),
                    subtitle: Text(
                      [
                        _stamp(row),
                        if (row['tested_ayahs'] != null)
                          '${row['tested_ayahs']} ayat diuji',
                        if (row.optionalText('peer_name') case final name?)
                          'Penyimak $name',
                        if (row['range'] case final Map<String, Object?> range)
                          'Surah ${range['surah']} · Ayat ${range['start']}–${range['end']}',
                        if (row['score'] != null)
                          'Nilai ${row['score']} · Cakupan ${row['coverage_pct']}%',
                      ].join('\n'),
                    ),
                    onTap: _controller.busy
                        ? null
                        : () => _select(
                            'sessions',
                            subject: _subject,
                            session: row.id('id'),
                          ),
                  ),
                  if (widget.operator &&
                      _session != null &&
                      row['is_valid_evidence'] == true)
                    TextButton(
                      onPressed: _controller.busy ? null : () => _void(row),
                      child: const Text('Batalkan bukti'),
                    ),
                ],
              ),
            ),
        if (page?.optionalText('next_cursor') != null)
          OutlinedButton(
            onPressed: _controller.busy ? null : () => _load(more: true),
            child: const Text('Muat berikutnya'),
          ),
        if (_subject != null && _view == 'members' && page != null) ...[
          const ListTile(title: Text('Catatan Tahfidz')),
          for (final note in page.list('notes').map(tahfidzObject))
            ListTile(
              title: Text(note.text('body')),
              subtitle: note['visible_to_member'] == true
                  ? const Text('Terlihat anggota')
                  : null,
            ),
          TextField(
            controller: _note,
            enabled: !_controller.busy,
            maxLength: 2000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Catatan baru'),
            onChanged: (_) => setState(() {}),
          ),
          CheckboxListTile(
            value: _visible,
            onChanged: _controller.busy
                ? null
                : (value) => setState(() => _visible = value ?? false),
            title: const Text('Tampilkan kepada anggota'),
          ),
          FilledButton(
            onPressed: _controller.busy || _note.text.trim().isEmpty
                ? null
                : _saveNote,
            child: const Text('Simpan catatan'),
          ),
        ],
      ],
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    _note.dispose();
    _controller.dispose();
    super.dispose();
  }
}

class _VoidEvidenceDialog extends StatefulWidget {
  const _VoidEvidenceDialog();

  @override
  State<_VoidEvidenceDialog> createState() => _VoidEvidenceDialogState();
}

class _VoidEvidenceDialogState extends State<_VoidEvidenceDialog> {
  final _reason = TextEditingController();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Batalkan bukti?'),
    content: TextField(
      controller: _reason,
      maxLength: 2000,
      maxLines: 3,
      decoration: const InputDecoration(labelText: 'Alasan pembatalan'),
      onChanged: (_) => setState(() {}),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Kembali'),
      ),
      FilledButton(
        onPressed: _reason.text.trim().isEmpty
            ? null
            : () => Navigator.pop(context, _reason.text.trim()),
        child: const Text('Batalkan bukti dan hitung ulang'),
      ),
    ],
  );

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }
}
