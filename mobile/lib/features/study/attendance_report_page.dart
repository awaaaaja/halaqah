import 'package:material_ui/material_ui.dart';

import '../../core/auth/session.dart';
import 'report.dart';
import 'study.dart';

typedef AttendanceFilters = ({
  String from,
  String until,
  String? group,
  String groupLabel,
  String? status,
});

class AttendanceReport {
  AttendanceReport(this.file, this.checkIns, this.sessions, this.days);
  final ReportSnapshot file;
  final Map<String, int> checkIns;
  final int sessions;
  final Map<String, ({int present, int recorded})> days;
  int get recorded => checkIns.values.fold(0, (a, b) => a + b);
  int get rate =>
      recorded == 0 ? 0 : ((checkIns['hadir'] ?? 0) / recorded * 100).round();
}

AttendanceReport makeAttendanceSnapshot(
  AttendanceFilters filter,
  List<Map<String, dynamic>> sessions,
  List<Map<String, dynamic>> attendance,
) {
  final lists = <String, List<Map<String, dynamic>>>{};
  for (final row in attendance) {
    if (filter.status == null || row['status'] == filter.status) {
      (lists[row['session_id'] as String] ??= []).add(row);
    }
  }
  final report = <List<Object?>>[];
  final counts = <String, int>{'hadir': 0, 'izin': 0, 'alpa': 0};
  final days = <String, ({int present, int recorded})>{};
  var sessionCount = 0;
  for (final session in sessions) {
    final list = lists[session['id']] ?? [];
    if (filter.status != null && list.isEmpty) continue;
    sessionCount++;
    final date = session['tanggal'] as String;
    final prefix = [
      date,
      (session['groups'] as Map?)?['nama_kelompok'] ?? '-',
      session['judul_materi'] ?? '-',
      (session['profiles'] as Map?)?['nama'] ?? '-',
    ];
    final day = days[date] ?? (present: 0, recorded: 0);
    var present = day.present, recorded = day.recorded;
    if (list.isEmpty) report.add([...prefix, '-', '-', '-', null]);
    for (final entry in list) {
      final profile = entry['profiles'] as Map?;
      final status = entry['status'] as String;
      final time = DateTime.tryParse(entry['waktu_absen'] as String? ?? '')
          ?.toLocal();
      report.add([
        ...prefix,
        profile?['nama'] ?? '-',
        profile?['nim'] ?? '-',
        status,
        time,
      ]);
      if (counts.containsKey(status)) {
        counts[status] = counts[status]! + 1;
        recorded++;
        if (status == 'hadir') present++;
      }
    }
    days[date] = (present: present, recorded: recorded);
  }
  return AttendanceReport(
    ReportSnapshot(
      'Laporan Absensi Liqa',
      '${filter.from} s/d ${filter.until} | ${filter.groupLabel} | ${filter.status ?? "Semua status"}',
      [
        'Tanggal',
        'Kelompok',
        'Materi',
        'Murabbi',
        'Nama',
        'NIM',
        'Status',
        'Waktu',
      ],
      report,
    ),
    counts,
    sessionCount,
    days,
  );
}

Future<void> verifyAttendanceReport(StudyBackend backend, Profile scope) async {
  if (!backend.reports || scope.role != Role.operator) {
    throw const SessionIssue('Laporan absensi menunggu verifikasi backend.');
  }
  await backend.check(scope);
}

Future<AttendanceReport> fetchAttendanceReport(
  StudyBackend backend,
  Profile scope,
  AttendanceFilters filter,
) async {
  if (parseDay(filter.from) == null ||
      parseDay(filter.until) == null ||
      filter.from.compareTo(filter.until) > 0) {
    throw const SessionIssue('Pilih rentang tanggal yang valid.');
  }
  await verifyAttendanceReport(backend, scope);
  final sessions = <Map<String, dynamic>>[];
  final attendance = <Map<String, dynamic>>[];
  for (var offset = 0; ; offset += 100) {
    await backend.check(scope);
    var request = backend.client
        .from('sessions')
        .select(
          'id,tanggal,judul_materi,groups!inner(nama_kelompok),profiles!sessions_created_by_fkey(nama)',
        )
        .gte('tanggal', filter.from)
        .lte('tanggal', filter.until);
    if (filter.group != null) request = request.eq('group_id', filter.group!);
    final page = await request
        .order('tanggal', ascending: false)
        .order('id', ascending: true)
        .range(offset, offset + 99);
    if (page.isEmpty) break;
    sessions.addAll(page);
    final ids = page.map((row) => row['id'] as String).toList();
    for (var position = 0; ; position += 250) {
      var query = backend.client
          .from('attendances')
          .select(
            'session_id,user_id,status,waktu_absen,profiles!attendances_user_id_fkey(nama,nim)',
          )
          .inFilter('session_id', ids);
      if (filter.status != null) query = query.eq('status', filter.status!);
      final rows = await query
          .order('session_id', ascending: true)
          .order('user_id', ascending: true)
          .range(position, position + 249);
      attendance.addAll(rows);
      if (attendance.length > reportLimit || sessions.length > reportLimit) {
        throw const SessionIssue(
          'Hasil terlalu besar. Pilih rentang atau kelompok yang lebih kecil.',
        );
      }
      if (rows.length < 250) break;
    }
    if (page.length < 100) break;
  }
  final report = makeAttendanceSnapshot(filter, sessions, attendance);
  if (report.file.rows.length > reportLimit) {
    throw const SessionIssue('Persempit rentang laporan.');
  }
  return report;
}

class AttendanceReportPage extends StatefulWidget {
  const AttendanceReportPage(this.backend, this.scope, {super.key});
  final StudyBackend backend;
  final Profile scope;
  @override
  State<AttendanceReportPage> createState() => _AttendanceReportPageState();
}

class _AttendanceReportPageState extends State<AttendanceReportPage> {
  DateTime _from = DateTime.now().subtract(const Duration(days: 30)),
      _until = DateTime.now();
  String? _group, _status;
  String _groupLabel = 'Semua kelompok';
  late final Future<List<Map<String, dynamic>>> _groups = _loadGroups();
  Future<AttendanceReport>? _report;
  int _page = 0;

  Future<List<Map<String, dynamic>>> _loadGroups() async {
    await verifyAttendanceReport(widget.backend, widget.scope);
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

  void _fetch() => setState(() {
    _page = 0;
    _report = fetchAttendanceReport(widget.backend, widget.scope, (
      from: dayKey(_from),
      until: dayKey(_until),
      group: _group,
      status: _status,
      groupLabel: _groupLabel,
    ));
  });

  Future<void> _pick(bool from) async {
    final selected = await showDatePicker(
      context: context,
      useRootNavigator: false,
      initialDate: from ? _from : _until,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (mounted && selected != null) {
      setState(() {
        if (from) {
          _from = selected;
        } else {
          _until = selected;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: studyBack(context, widget.scope),
      title: const Text('Laporan Kehadiran'),
    ),
    body: !widget.backend.reports
        ? const Center(child: Text('Laporan menunggu verifikasi backend.'))
        : ListView(
            children: [
              ExpansionTile(
                initiallyExpanded: true,
                title: const Text('Filter laporan'),
                childrenPadding: const EdgeInsets.all(12),
                children: [
                  Wrap(
                    spacing: 6,
                    children: [
                      OutlinedButton(
                        onPressed: () => _pick(true),
                        child: Text('Dari ${dayKey(_from)}'),
                      ),
                      OutlinedButton(
                        onPressed: () => _pick(false),
                        child: Text('Sampai ${dayKey(_until)}'),
                      ),
                    ],
                  ),
                  FutureBuilder(
                    future: _groups,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return Text(studyError(snapshot.error!));
                      }
                      final groups =
                          snapshot.data ?? const <Map<String, dynamic>>[];
                      return DropdownButtonFormField<String>(
                        initialValue: _group ?? '',
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Kelompok',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('Semua kelompok'),
                          ),
                          for (final row in groups)
                            DropdownMenuItem(
                              value: row['id'] as String,
                              child: Text(row['nama_kelompok'] as String),
                            ),
                        ],
                        onChanged: (value) => setState(() {
                          _group = value == '' ? null : value;
                          _groupLabel =
                              groups
                                      .where((row) => row['id'] == _group)
                                      .firstOrNull?['nama_kelompok']
                                  as String? ??
                              'Semua kelompok';
                        }),
                      );
                    },
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: _status ?? '',
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: [
                      for (final label in const [
                        ('', 'Semua status'),
                        ('hadir', 'Hadir'),
                        ('izin', 'Izin'),
                        ('alpa', 'Alpa'),
                      ])
                        DropdownMenuItem(
                          value: label.$1,
                          child: Text(label.$2),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => _status = value == '' ? null : value),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: _fetch,
                    child: const Text('Tampilkan laporan'),
                  ),
                ],
              ),
              _report == null
                  ? const Center(
                      child: Text('Pilih filter untuk membuat pratinjau.'),
                    )
                  : FutureBuilder(
                      future: _report,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError) {
                          return Center(
                            child: TextButton(
                              onPressed: _fetch,
                              child: Text(studyError(snapshot.error!)),
                            ),
                          );
                        }
                        final report = snapshot.requireData;
                        final rows = report.file.rows;
                        final page = rows.skip(_page * 25).take(25);
                        return Column(
                          children: [
                            ListTile(
                              title: Text(report.file.filter),
                              subtitle: Text(
                                '${report.sessions} sesi · ${report.recorded} absen · ${report.rate}% hadir\n'
                                'Hadir ${report.checkIns['hadir']} · Izin ${report.checkIns['izin']} · Alpa ${report.checkIns['alpa']}',
                              ),
                            ),
                            if (report.days.isNotEmpty)
                              ExpansionTile(
                                title: const Text('Tren harian'),
                                children: [
                                  for (final entry in report.days.entries.take(
                                    31,
                                  ))
                                    ListTile(
                                      title: Text(entry.key),
                                      subtitle: LinearProgressIndicator(
                                        value: entry.value.recorded == 0
                                            ? 0
                                            : entry.value.present /
                                                  entry.value.recorded,
                                      ),
                                      trailing: Text(
                                        '${entry.value.present}/${entry.value.recorded}',
                                      ),
                                    ),
                                ],
                              ),
                            ReportActions(
                              key: ValueKey(report),
                              enabled: true,
                              source: () async => report.file,
                              beforeShare: () => verifyAttendanceReport(
                                widget.backend,
                                widget.scope,
                              ),
                            ),
                            if (rows.isEmpty)
                              const ListTile(
                                title: Text(
                                  'Tidak ada data dengan filter ini.',
                                ),
                              ),
                            for (final row in page)
                              ListTile(
                                title: Text('${row[4]} · ${row[6]}'),
                                subtitle: Text(
                                  '${row[0]} · ${row[1]} · ${row[2]}',
                                ),
                              ),
                            if (rows.length > 25)
                              Wrap(
                                alignment: WrapAlignment.center,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  IconButton(
                                    tooltip: 'Halaman sebelumnya',
                                    onPressed: _page == 0
                                        ? null
                                        : () => setState(() => _page--),
                                    icon: const Icon(Icons.chevron_left),
                                  ),
                                  Text(
                                    'Halaman ${_page + 1} dari ${(rows.length / 25).ceil()}',
                                  ),
                                  IconButton(
                                    tooltip: 'Halaman berikutnya',
                                    onPressed: (_page + 1) * 25 >= rows.length
                                        ? null
                                        : () => setState(() => _page++),
                                    icon: const Icon(Icons.chevron_right),
                                  ),
                                ],
                              ),
                          ],
                        );
                      },
                    ),
            ],
          ),
  );
}
