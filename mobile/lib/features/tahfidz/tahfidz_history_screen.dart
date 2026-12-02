import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'tahfidz_controller.dart';
import 'tahfidz_history.dart';
import 'tahfidz_models.dart';
import 'tahfidz_repository.dart';
import 'tahfidz_widgets.dart';

class TahfidzHistoryScreen extends StatefulWidget {
  const TahfidzHistoryScreen(this.repository, {super.key});
  final TahfidzRepository repository;

  @override
  State<TahfidzHistoryScreen> createState() => _TahfidzHistoryScreenState();
}

class _TahfidzHistoryScreenState extends State<TahfidzHistoryScreen> {
  late final _controller = TahfidzController(widget.repository)
    ..addListener(_changed);
  final _items = <TahfidzHistoryEntry>[];
  TahfidzHistoryKey? _cursor;
  String _perspective = 'reciter';
  DateTimeRange? _range;
  int? _juz;
  String? _mode;
  String? _activity;
  bool _loaded = false;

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
      () => widget.repository.history((
        perspective: _perspective,
        from: _range == null ? null : tahfidzDate(_range!.start),
        until: _range == null ? null : tahfidzDate(_range!.end),
        juz: _juz,
        mode: _mode,
        activity: _activity,
        cursor: more ? _cursor : null,
      )),
    );
    if (!mounted || page == null) return;
    setState(() {
      if (!more) _items.clear();
      final existing = _items.map((item) => item.key.sessionId).toSet();
      _items.addAll(
        page.items.where((item) => existing.add(item.key.sessionId)),
      );
      _cursor = page.nextCursor == _cursor && more ? null : page.nextCursor;
      _loaded = true;
    });
  }

  void _filter(VoidCallback change) {
    setState(() {
      change();
      _items.clear();
      _cursor = null;
      _loaded = false;
    });
    unawaited(_load());
  }

  Future<void> _pickDates() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _range,
    );
    if (mounted && range != null && !_controller.busy) {
      _filter(() => _range = range);
    }
  }

  @override
  Widget build(BuildContext context) => TahfidzFrame(
    title: 'Riwayat Tahfidz',
    controller: _controller,
    refresh: _load,
    children: [
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'reciter', label: Text('Penyetor')),
          ButtonSegment(value: 'listener', label: Text('Penyimak')),
        ],
        selected: {_perspective},
        onSelectionChanged: _controller.busy
            ? null
            : (value) => _filter(() => _perspective = value.single),
      ),
      ExpansionTile(
        title: const Text('Filter riwayat'),
        children: [
          ListTile(
            title: Text(
              _range == null
                  ? 'Semua tanggal (WIB)'
                  : '${tahfidzDate(_range!.start)} – ${tahfidzDate(_range!.end)}',
            ),
            trailing: const Icon(Icons.event),
            onTap: _controller.busy ? null : _pickDates,
          ),
          ListTile(
            title: const Text('Juz'),
            trailing: DropdownButton<int>(
              value: _juz ?? 0,
              items: [
                const DropdownMenuItem(value: 0, child: Text('Semua juz')),
                for (var i = 1; i <= 30; i++)
                  DropdownMenuItem(value: i, child: Text('Juz $i')),
              ],
              onChanged: _controller.busy
                  ? null
                  : (value) => _filter(() => _juz = value == 0 ? null : value),
            ),
          ),
          ListTile(
            title: const Text('Mode'),
            trailing: DropdownButton<String>(
              value: _mode ?? '',
              items: const [
                DropdownMenuItem(value: '', child: Text('Semua mode')),
                DropdownMenuItem(value: 'listening', child: Text('Penyimakan')),
                DropdownMenuItem(value: 'exam', child: Text('Ujian')),
              ],
              onChanged: _controller.busy
                  ? null
                  : (value) =>
                        _filter(() => _mode = value == '' ? null : value),
            ),
          ),
          ListTile(
            title: const Text('Aktivitas'),
            trailing: DropdownButton<String>(
              value: _activity ?? '',
              items: const [
                DropdownMenuItem(value: '', child: Text('Semua aktivitas')),
                DropdownMenuItem(value: 'ziyadah', child: Text('Ziyadah')),
                DropdownMenuItem(value: 'murajaah', child: Text('Muraja’ah')),
                DropdownMenuItem(value: 'ikhtibar', child: Text('Ikhtibar')),
              ],
              onChanged: _controller.busy
                  ? null
                  : (value) =>
                        _filter(() => _activity = value == '' ? null : value),
            ),
          ),
          TextButton(
            onPressed: _controller.busy
                ? null
                : () => _filter(() {
                    _range = null;
                    _juz = null;
                    _mode = null;
                    _activity = null;
                  }),
            child: const Text('Hapus filter'),
          ),
        ],
      ),
      if (_loaded && _items.isEmpty)
        const ListTile(title: Text('Belum ada riwayat.')),
      for (final row in _items)
        Card(
          child: ListTile(
            leading: Icon(
              row.isValidEvidence ? Icons.verified_outlined : Icons.history,
            ),
            title: Text(tahfidzStatus(row.status)),
            subtitle: Text(
              [
                tahfidzDate(
                  DateTime.parse(row.key.createdAt)
                      .toUtc()
                      .add(const Duration(hours: 7)),
                ),
                ?row.peerName,
                if (row.testedAyahs case final count?) '$count ayat diuji',
              ].join(' · '),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () =>
                openTahfidz(context, 'sesi', {'id': row.key.sessionId}),
          ),
        ),
      if (_cursor != null)
        OutlinedButton(
          onPressed: _controller.busy ? null : () => _load(more: true),
          child: const Text('Muat berikutnya'),
        ),
    ],
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
