import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/session.dart';
import '../operations/directory_page.dart';
import 'report.dart';
import 'study.dart';
import 'worship.dart';

class WorshipPage extends StatefulWidget {
  const WorshipPage(
    this.backend,
    this.scope, {
    super.key,
    this.person,
    this.initialMonth,
  });
  final StudyBackend backend;
  final Profile scope;
  final ({String id, String name})? person;
  final DateTime? initialMonth;
  @override
  State<WorshipPage> createState() => _WorshipPageState();
}

class _WorshipPageState extends State<WorshipPage> {
  late DateTime _month = widget.initialMonth ?? DateTime.now();
  late Future<List<Map<String, dynamic>>> _rows;
  RealtimeChannel? _channel;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _listen(Future<List<Map<String, dynamic>>> snapshot) async {
    try {
      await snapshot;
      if (!mounted || _channel != null || !identical(snapshot, _rows)) return;
      final owner = widget.person?.id ?? widget.scope.id;
      final client = widget.backend.client;
      _channel = client
          .channel('mobile-worship:$owner')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'daily_worship_logs',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'user_id',
              value: owner,
            ),
            callback: (_) => _scheduleRefresh(),
          )
          .subscribe((status, _) {
            if (status == RealtimeSubscribeStatus.subscribed) {
              _scheduleRefresh();
            }
          });
    } catch (_) {
      // The initial request exposes retry and authorization errors.
    }
  }

  void _scheduleRefresh() {
    _debounce?.cancel();
    if (mounted) {
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted) setState(_refresh);
      });
    }
  }

  void _refresh() {
    _rows = widget.backend.logs(
      widget.scope,
      _month,
      person: widget.person?.id,
    );
    if (_channel == null) unawaited(_listen(_rows));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    final channel = _channel;
    if (channel != null) {
      unawaited(widget.backend.client.removeChannel(channel));
    }
    super.dispose();
  }

  Future<void> _edit(String date, Map<String, dynamic>? row) async {
    if (widget.person != null) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _WorshipEditor(
          date,
          row,
          (snapshot, revision) =>
              widget.backend.saveLog(widget.scope, date, snapshot, revision),
        ),
      ),
    );
    if (mounted && changed == true) setState(_refresh);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final month = _month;
    final person = widget.person;
    final current = month.year == now.year && month.month == now.month;
    return Scaffold(
      appBar: AppBar(
        leading: studyBack(context, widget.scope),
        title: Text(person?.name ?? 'Amalan Yaumi'),
      ),
      body: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Bulan sebelumnya',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() {
                  _month = DateTime(_month.year, _month.month - 1);
                  _refresh();
                }),
              ),
              Text(MaterialLocalizations.of(context).formatMonthYear(_month)),
              IconButton(
                tooltip: 'Bulan berikutnya',
                icon: const Icon(Icons.chevron_right),
                onPressed: current
                    ? null
                    : () => setState(() {
                        _month = DateTime(_month.year, _month.month + 1);
                        _refresh();
                      }),
              ),
            ],
          ),
          Expanded(
            child: FutureBuilder(
              future: _rows,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                if (snapshot.hasError) {
                  return Center(
                    child: TextButton(
                      onPressed: () => setState(_refresh),
                      child: Text(studyError(snapshot.error!)),
                    ),
                  );
                }
                final rows = snapshot.requireData;
                final byDate = {for (final row in rows) row['tanggal']: row};
                final progress = worshipProgress(
                  rows,
                  monitoring: widget.person != null,
                );
                return ListView.builder(
                  itemCount:
                      1 +
                      (current
                          ? now.day
                          : DateTime(_month.year, _month.month + 1, 0).day),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Column(
                        children: [
                          ListTile(
                            title: Text(
                              '${progress.days} hari tercatat · ${progress.mean.toStringAsFixed(1)}/35',
                            ),
                            subtitle: Text(
                              '${progress.active} hari tanpa halangan',
                            ),
                          ),
                          if (person != null && widget.backend.reports)
                            ReportActions(
                              key: ValueKey((
                                person.id,
                                month.year,
                                month.month,
                              )),
                              enabled: true,
                              xlsx: false,
                              source: () async => worshipDetailReport(
                                widget.backend,
                                widget.scope,
                                month,
                                person,
                                snapshot: rows,
                              ),
                              beforeShare: () => widget.backend
                                  .verifyWorshipTarget(widget.scope, person.id),
                            ),
                        ],
                      );
                    }
                    final date = DateTime(_month.year, _month.month, index);
                    final key = dayKey(date);
                    final row = byDate[key];
                    final label = Text(
                      MaterialLocalizations.of(context).formatShortDate(date),
                    );
                    final status = row == null
                        ? 'Belum tercatat'
                        : row['berhalangan'] == true
                        ? 'Berhalangan · 24,5/35'
                        : '${worshipScore(row)}/35';
                    if (widget.person != null && row != null) {
                      return ExpansionTile(
                        title: label,
                        subtitle: Text(status),
                        children: [
                          for (final prayer in prayers)
                            ListTile(
                              title: Text(prayer),
                              trailing: Text(
                                statuses[row['shalat_$prayer']] ?? 'Belum',
                              ),
                            ),
                          ListTile(
                            title: const Text('Tahajjud'),
                            trailing: Text(
                              statuses[row['tahajjud']] ?? 'Belum',
                            ),
                          ),
                        ],
                      );
                    }
                    return ListTile(
                      title: label,
                      subtitle: Text(status),
                      onTap: widget.person == null
                          ? () => _edit(key, row)
                          : null,
                      trailing: widget.person == null
                          ? const Icon(Icons.edit_outlined)
                          : null,
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WorshipEditor extends StatefulWidget {
  const _WorshipEditor(this.date, this.original, this.save);
  final String date;
  final Map<String, dynamic>? original;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>, String?)
  save;
  @override
  State<_WorshipEditor> createState() => _WorshipEditorState();
}

class _WorshipEditorState extends State<_WorshipEditor> {
  late final Map<String, dynamic> _draft = {
    for (final field in privateWorshipFields.split(','))
      if (field != 'tanggal' &&
          field != 'updated_at' &&
          widget.original?.containsKey(field) == true)
        field: widget.original![field],
  };
  late final Map<String, dynamic> _reading = Map.of(
    (_draft['bacaan_quran'] as Map?)?.cast<String, dynamic>() ?? {},
  );
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final start = _reading['ayat_awal'];
    final end = _reading['ayat_akhir'];
    final surah = _reading['surah'];
    if (_reading.isNotEmpty &&
        (surah is! int ||
            surah < 1 ||
            surah > 114 ||
            start is! int ||
            end is! int ||
            start < 1 ||
            end < start ||
            end > 286)) {
      setState(() => _error = 'Isi nomor surat dan rentang ayat yang valid.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save({
        ..._draft,
        'bacaan_quran': Map.of(_reading),
      }, widget.original?['updated_at'] as String?);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = studyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('Amalan ${widget.date}')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Skor ${worshipScore({..._draft, 'bacaan_quran': _reading})}/35',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        SwitchListTile(
          title: const Text('Berhalangan'),
          value: _draft['berhalangan'] == true,
          onChanged: _busy
              ? null
              : (value) => setState(() => _draft['berhalangan'] = value),
        ),
        if (_draft['berhalangan'] == true)
          TextFormField(
            enabled: !_busy,
            initialValue: _draft['alasan_berhalangan'] as String?,
            decoration: const InputDecoration(labelText: 'Alasan (opsional)'),
            onChanged: (value) => _draft['alasan_berhalangan'] = value,
          ),
        for (final prayer in [
          ...prayers.map((p) => ('shalat_$p', p)),
          ('tahajjud', 'Tahajjud'),
        ])
          DropdownButtonFormField<String>(
            initialValue: statuses.containsKey(_draft[prayer.$1])
                ? _draft[prayer.$1] as String
                : 'belum',
            decoration: InputDecoration(labelText: prayer.$2),
            items: [
              for (final status in statuses.entries)
                DropdownMenuItem(value: status.key, child: Text(status.value)),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _draft[prayer.$1] = value),
          ),
        SwitchListTile(
          title: const Text('Salat Dhuha'),
          value: _draft['shalat_dhuha'] == true,
          onChanged: _busy
              ? null
              : (value) => setState(() => _draft['shalat_dhuha'] = value),
        ),
        TextFormField(
          enabled: !_busy,
          initialValue: _draft['jumlah_rakaat']?.toString(),
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Jumlah rakaat'),
          onChanged: (value) =>
              setState(() => _draft['jumlah_rakaat'] = int.tryParse(value)),
        ),
        for (final type in const [
          ('rawatib_qobliyah', 'Rawatib qabliyah'),
          ('rawatib_badiyah', 'Rawatib ba’diyah'),
        ])
          ExpansionTile(
            title: Text(type.$2),
            children: [
              for (final prayer in prayers)
                CheckboxListTile(
                  title: Text(prayer),
                  value: (_draft[type.$1] as Map?)?[prayer] == true,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() {
                          _draft[type.$1] = {
                            ...?(_draft[type.$1] as Map?),
                            prayer: value == true,
                          };
                        }),
                ),
            ],
          ),
        for (final field in const [
          ('surah', 'Nomor surat'),
          ('ayat_awal', 'Ayat awal'),
          ('ayat_akhir', 'Ayat akhir'),
        ])
          TextFormField(
            enabled: !_busy,
            initialValue: _reading[field.$1]?.toString(),
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: field.$2),
            onChanged: (value) => setState(() {
              if (value.trim().isEmpty) {
                _reading.remove(field.$1);
              } else {
                _reading[field.$1] = int.tryParse(value);
              }
            }),
          ),
        TextFormField(
          enabled: !_busy,
          initialValue: _draft['catatan_harian'] as String?,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Catatan harian'),
          onChanged: (value) => _draft['catatan_harian'] = value,
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(_error!),
          ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Menyimpan…' : 'Simpan'),
        ),
      ],
    ),
  );
}

class WorshipRosterPage extends StatefulWidget {
  const WorshipRosterPage(this.backend, this.scope, {super.key});
  final StudyBackend backend;
  final Profile scope;
  @override
  State<WorshipRosterPage> createState() => _WorshipRosterPageState();
}

class _WorshipRosterPageState extends State<WorshipRosterPage> {
  late final Future<List<Map<String, dynamic>>> _groups = _loadGroups();
  DateTime _month = DateTime.now();
  String? _group;
  String? _groupName;

  Future<List<Map<String, dynamic>>> _loadGroups() async {
    await widget.backend.check(widget.scope);
    final groups = <Map<String, dynamic>>[];
    for (var offset = 0; ; offset += 100) {
      final rows = await widget.backend.client
          .from('groups')
          .select('id,nama_kelompok')
          .order('nama_kelompok')
          .order('id')
          .range(offset, offset + 99);
      groups.addAll(rows);
      if (rows.length < 100) return groups;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.backend.monitoring) {
      return Scaffold(
        appBar: AppBar(
          leading: studyBack(context, widget.scope),
          title: const Text('Monitoring amalan'),
        ),
        body: const Center(
          child: Text('Monitoring menunggu verifikasi cakupan server.'),
        ),
      );
    }
    final group = _group;
    final month = _month;
    final groupName = _groupName ?? widget.scope.groupName ?? 'Semua kelompok';
    final now = DateTime.now();
    final current = month.year == now.year && month.month == now.month;
    return DirectoryPage<Map<String, dynamic>>(
      leading: studyBack(context, widget.scope),
      key: ValueKey(_group),
      title: 'Monitoring amalan',
      showSearch: false,
      sourceHeader: (_) => Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Bulan sebelumnya',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(
                  () => _month = DateTime(month.year, month.month - 1),
                ),
              ),
              Flexible(
                child: Text(
                  MaterialLocalizations.of(context).formatMonthYear(month),
                ),
              ),
              IconButton(
                tooltip: 'Bulan berikutnya',
                icon: const Icon(Icons.chevron_right),
                onPressed: current
                    ? null
                    : () => setState(
                        () => _month = DateTime(month.year, month.month + 1),
                      ),
              ),
            ],
          ),
          if (widget.scope.role == Role.operator)
            FutureBuilder(
              future: _groups,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Text(studyError(snapshot.error!));
                return DropdownButtonFormField<String>(
                  initialValue: _group ?? '',
                  decoration: const InputDecoration(labelText: 'Kelompok'),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Semua kelompok'),
                    ),
                    for (final group
                        in snapshot.data ?? const <Map<String, dynamic>>[])
                      DropdownMenuItem(
                        value: group['id'] as String,
                        child: Text(group['nama_kelompok'] as String),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _group = value == '' ? null : value;
                    _groupName =
                        snapshot.data
                                ?.where((row) => row['id'] == _group)
                                .firstOrNull?['nama_kelompok']
                            as String?;
                  }),
                );
              },
            ),
          if (widget.backend.reports)
            ReportActions(
              key: ValueKey((group, month.year, month.month)),
              enabled: true,
              xlsx: false,
              source: () => worshipSummaryReport(
                widget.backend,
                widget.scope,
                month,
                group,
                groupName,
              ),
              beforeShare: () => widget.backend.check(widget.scope),
            ),
        ],
      ),
      load: (offset, _) =>
          widget.backend.people(widget.scope, group: _group, offset: offset),
      item: (context, row, _) => ListTile(
        title: Text(row['nama'] as String),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => WorshipPage(
              widget.backend,
              widget.scope,
              initialMonth: month,
              person: (id: row['id'] as String, name: row['nama'] as String),
            ),
          ),
        ),
      ),
    );
  }
}
