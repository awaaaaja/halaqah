import 'package:material_ui/material_ui.dart';

import '../../core/auth/session.dart';
import '../../app/brand.dart';
import '../operations/directory_page.dart';
import 'asa.dart';
import 'report.dart';
import 'study.dart';

class AsaPage extends StatefulWidget {
  const AsaPage(this.backend, this.scope, {super.key});
  final StudyBackend backend;
  final Profile scope;
  @override
  State<AsaPage> createState() => _AsaPageState();
}

class _AsaPageState extends State<AsaPage> {
  late Future<List<AsaPeriod>> _periods = widget.backend.periods(widget.scope);
  String? _code;
  void _reload() =>
      setState(() => _periods = widget.backend.periods(widget.scope));

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _periods,
    builder: (context, snapshot) {
      final role = widget.scope.role;
      if (snapshot.connectionState != ConnectionState.done ||
          snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(
            leading: studyBack(context, widget.scope),
            title: const Text('Penilaian ASA'),
          ),
          body: Center(
            child: snapshot.hasError
                ? TextButton(
                    onPressed: _reload,
                    child: Text(studyError(snapshot.error!)),
                  )
                : const CircularProgressIndicator(),
          ),
        );
      }
      final periods = snapshot.requireData;
      if (role == Role.mentor) {
        try {
          final period = activeAsaPeriod(periods);
          return _MentorScores(widget.backend, widget.scope, period);
        } catch (error) {
          return Scaffold(
            appBar: AppBar(
              leading: studyBack(context, widget.scope),
              title: const Text('Penilaian ASA'),
            ),
            body: Center(
              child: TextButton(
                onPressed: _reload,
                child: Text(studyError(error)),
              ),
            ),
          );
        }
      }
      final available =
          periods.where((p) => p.code == _code).firstOrNull ??
          periods.where((p) => p.active).firstOrNull ??
          periods.firstOrNull;
      final header = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (role == Role.operator)
            OutlinedButton.icon(
              icon: const Icon(Icons.settings_outlined),
              label: const Text('Pengaturan periode'),
              onPressed: () async {
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) =>
                        _PeriodSettings(widget.backend, widget.scope),
                  ),
                );
                if (mounted) _reload();
              },
            ),
          if (available == null)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Belum ada periode ASA.'),
            )
          else
            DropdownButtonFormField<String>(
              key: ValueKey(available.code),
              initialValue: available.code,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Periode'),
              items: [
                for (final p in periods)
                  DropdownMenuItem(
                    value: p.code,
                    child: Text(p.code, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (value) => setState(() => _code = value),
            ),
        ],
      );
      if (role == Role.operator && available != null) {
        return DirectoryPage<Map<String, dynamic>>(
          leading: studyBack(context, widget.scope),
          key: ValueKey(available.code),
          title: 'Ranking ASA',
          showSearch: false,
          sourceHeader: (_) => Column(
            children: [
              header,
              if (widget.backend.reports)
                ReportActions(
                  enabled: true,
                  xlsx: false,
                  beforeShare: () => widget.backend.verifyAsa(widget.scope),
                  source: () =>
                      asaReport(widget.backend, widget.scope, available),
                ),
            ],
          ),
          load: (offset, _) =>
              widget.backend.ranking(widget.scope, available, offset),
          item: (context, row, _) => ListTile(
            title: Text(
              (row['profiles'] as Map?)?['nama'] as String? ?? 'Anggota',
            ),
            subtitle: Text(
              (row['profiles'] as Map?)?['groups']?['nama_kelompok']
                      as String? ??
                  'Tanpa kelompok',
            ),
            trailing: Text(
              row['total_nilai'] == null
                  ? 'Belum dinilai'
                  : '${row['total_nilai']} · ${asaGrade(row['total_nilai'] as num)}',
            ),
          ),
        );
      }
      return Scaffold(
        appBar: AppBar(
          leading: studyBack(context, widget.scope),
          title: const Text('Hasil ASA'),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            header,
            if (available != null)
              _MemberResult(
                key: ValueKey((_periods, available.id)),
                backend: widget.backend,
                scope: widget.scope,
                period: available,
              ),
          ],
        ),
      );
    },
  );
}

class _MemberResult extends StatefulWidget {
  const _MemberResult({
    super.key,
    required this.backend,
    required this.scope,
    required this.period,
  });
  final StudyBackend backend;
  final Profile scope;
  final AsaPeriod period;
  @override
  State<_MemberResult> createState() => _MemberResultState();
}

class _MemberResultState extends State<_MemberResult> {
  late Future<MemberScore?> _score = widget.backend.memberScore(
    widget.scope,
    widget.period,
  );

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _score,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(
            () => _score = widget.backend.memberScore(
              widget.scope,
              widget.period,
            ),
          ),
          child: Text(studyError(snapshot.error!)),
        );
      }
      final score = snapshot.data;
      if (score == null) {
        return const ListTile(title: Text('Penilaian belum tersedia.'));
      }
      return Column(
        children: [
          ListTile(
            title: const Text('Kehadiran'),
            trailing: Text(score.attendance?.toString() ?? 'Belum dinilai'),
          ),
          ListTile(
            title: const Text('Amalan Yaumi'),
            trailing: Text(score.worship?.toString() ?? 'Belum dinilai'),
          ),
        ],
      );
    },
  );
}

class _MentorScores extends StatelessWidget {
  const _MentorScores(this.backend, this.scope, this.period);
  final StudyBackend backend;
  final Profile scope;
  final AsaPeriod period;

  Future<void> _batch(BuildContext context) async {
    final rows = <Map<String, dynamic>>[];
    try {
      for (var offset = 0; ; offset += 25) {
        final page = await backend.people(scope, offset: offset);
        rows.addAll(page);
        if (page.length < 25) break;
        if (rows.length >= 500) {
          throw const SessionIssue('Batch melebihi 500 anggota.');
        }
      }
      if (!context.mounted || rows.isEmpty) return;
      final ok = await showDialog<bool>(
        useRootNavigator: false,
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Hitung ulang ASA?'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${rows.length} anggota · ${period.code}'),
                const SizedBox(height: 12),
                const Text('Dihitung ulang'),
                const Text('Kehadiran, Amalan Yaumi, total dan grade.'),
                const SizedBox(height: 12),
                const Text('Dipertahankan'),
                Text('${rubrics.values.join(', ')} dan catatan mentor.'),
                const SizedBox(height: 12),
                const Text(
                  'Rubrik peserta baru memakai 0. Nilai kosong peserta lama tetap kosong.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Hitung ulang'),
            ),
          ],
        ),
      );
      if (!context.mounted || ok != true) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _BatchResults(backend, scope, period, rows),
        ),
      );
    } catch (error) {
      if (context.mounted) {
        showHalaqahNotice(
          context,
          studyError(error),
          tone: HalaqahNoticeTone.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => DirectoryPage<Map<String, dynamic>>(
    leading: studyBack(context, scope),
    title: 'Nilai ${period.code}',
    showSearch: false,
    load: (offset, _) => backend.people(scope, offset: offset),
    sourceHeader: (_) => Column(
      children: [
        OutlinedButton(
          onPressed: scope.groupId == null ? null : () => _batch(context),
          child: const Text('Hitung ulang kelompok'),
        ),
        if (backend.reports && scope.groupId != null)
          ReportActions(
            xlsx: false,
            enabled: true,
            beforeShare: () => backend.verifyAsa(scope),
            source: () => asaReport(backend, scope, period),
          ),
      ],
    ),
    item: (context, row, act) => ListTile(
      title: Text(row['nama'] as String),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => act(() async {
        final original = await backend.rubric(
          scope,
          period,
          row['id'] as String,
        );
        if (context.mounted) {
          await Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  _RubricEditor(backend, scope, period, row, original),
            ),
          );
        }
      }),
    ),
  );
}

class _BatchResults extends StatefulWidget {
  const _BatchResults(this.backend, this.scope, this.period, this.people);
  final StudyBackend backend;
  final Profile scope;
  final AsaPeriod period;
  final List<Map<String, dynamic>> people;
  @override
  State<_BatchResults> createState() => _BatchResultsState();
}

class _BatchResultsState extends State<_BatchResults> {
  final _results = <String, String>{};
  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    for (final person in widget.people) {
      if (!mounted) return;
      final id = person['id'] as String;
      String result;
      try {
        await widget.backend.calculate(widget.scope, widget.period, id, {});
        result = 'Dihitung';
      } catch (error) {
        result = studyError(error);
      }
      if (!mounted) return;
      setState(() => _results[id] = result);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hasil batch ASA')),
    body: ListView.builder(
      itemCount: widget.people.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return ListTile(
            title: Text(
              '${_results.length}/${widget.people.length} selesai diproses',
            ),
          );
        }
        final row = widget.people[index - 1];
        return ListTile(
          title: Text(row['nama'] as String),
          subtitle: Text(_results[row['id']] ?? 'Menunggu'),
        );
      },
    ),
  );
}

class _RubricEditor extends StatefulWidget {
  const _RubricEditor(
    this.backend,
    this.scope,
    this.period,
    this.person,
    this.original,
  );
  final StudyBackend backend;
  final Profile scope;
  final AsaPeriod period;
  final Map<String, dynamic> person;
  final Map<String, dynamic>? original;
  @override
  State<_RubricEditor> createState() => _RubricEditorState();
}

class _RubricEditorState extends State<_RubricEditor> {
  final _changes = <String, Object?>{};
  String? _error;
  bool _busy = false;

  Future<void> _save() async {
    if (_changes.entries.any(
      (e) =>
          rubrics.containsKey(e.key) &&
          (e.value is! int || (e.value as int) < 0 || (e.value as int) > 100),
    )) {
      setState(() => _error = 'Rubrik harus bilangan bulat 0–100.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.backend.calculate(
        widget.scope,
        widget.period,
        widget.person['id'] as String,
        Map.of(_changes),
        original: widget.original,
        compare: true,
      );
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = studyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.person['nama'] as String)),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          '${widget.period.code} · Kehadiran ${widget.original?['kehadiran'] ?? '–'} · Amalan ${widget.original?['amalan_yaumi'] ?? '–'}',
        ),
        if (widget.original?['total_nilai'] case final num total)
          Text('Total $total · ${asaGrade(total)}'),
        for (final field in rubrics.entries)
          TextFormField(
            enabled: !_busy,
            initialValue: widget.original == null
                ? '0'
                : widget.original![field.key]?.toString(),
            decoration: InputDecoration(labelText: field.value),
            keyboardType: TextInputType.number,
            onChanged: (value) => _changes[field.key] = int.tryParse(value),
          ),
        TextFormField(
          enabled: !_busy,
          initialValue: widget.original?['catatan_mentor'] as String?,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Catatan mentor'),
          onChanged: (value) => _changes['catatan_mentor'] = value,
        ),
        if (_error != null) Text(_error!),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Menyimpan…' : 'Simpan dan hitung ulang'),
        ),
      ],
    ),
  );
}

class _PeriodSettings extends StatefulWidget {
  const _PeriodSettings(this.backend, this.scope);
  final StudyBackend backend;
  final Profile scope;
  @override
  State<_PeriodSettings> createState() => _PeriodSettingsState();
}

class _PeriodSettingsState extends State<_PeriodSettings> {
  late Future<List<AsaPeriod>> _periods = widget.backend.periods(widget.scope);
  bool _busy = false;
  String? _error;

  Future<void> _operate(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = studyError(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _periods = widget.backend.periods(widget.scope);
        });
      }
    }
  }

  Future<void> _edit(AsaPeriod? period) async {
    final values = [
      period?.code ?? '',
      period?.name ?? 'Adzkia Spiritual Academy',
      (period?.year ?? DateTime.now().year).toString(),
      period?.dates.join(', ') ?? '',
    ];
    final accepted = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (context) => AlertDialog(
        title: Text(period == null ? 'Tambah periode' : 'Edit periode'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, label) in const [
                'Kode',
                'Nama acara',
                'Tahun',
                'Tanggal YYYY-MM-DD, pisahkan koma',
              ].indexed)
                TextFormField(
                  enabled: index != 0 || period == null,
                  initialValue: values[index],
                  decoration: InputDecoration(labelText: label),
                  onChanged: (value) => values[index] = value,
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (mounted && accepted == true) {
      await _operate(
        () => widget.backend.savePeriod(
          widget.scope,
          period,
          values[0].trim(),
          values[1].trim(),
          int.tryParse(values[2]),
          values[3].split(',').map((date) => date.trim()).toList(),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Pengaturan ASA'),
      actions: [
        IconButton(
          onPressed: _busy ? null : () => _edit(null),
          icon: const Icon(Icons.add),
          tooltip: 'Tambah periode',
        ),
      ],
    ),
    body: FutureBuilder(
      future: _periods,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () => _operate(() async {}),
              child: Text(studyError(snapshot.error!)),
            ),
          );
        }
        final periods = snapshot.requireData;
        String? warning;
        try {
          activeAsaPeriod(periods);
        } catch (error) {
          warning = studyError(error);
        }
        return ListView(
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null || warning != null)
              ListTile(title: Text(_error ?? warning!)),
            for (final period in periods)
              ListTile(
                title: Text(period.code),
                subtitle: Text(
                  '${period.name} · ${period.dates.length} tanggal',
                ),
                onTap: _busy ? null : () => _edit(period),
                trailing: Switch(
                  value: period.active,
                  onChanged: _busy
                      ? null
                      : (value) => _operate(
                          () => widget.backend.setPeriodActive(
                            widget.scope,
                            period,
                            value,
                          ),
                        ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
