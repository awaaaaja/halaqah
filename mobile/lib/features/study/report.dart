import 'dart:io';

import 'package:excel/excel.dart' as xlsx;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pdf;
import 'package:share_plus/share_plus.dart';

import '../../core/auth/session.dart';
import 'asa.dart';
import 'study.dart';
import 'worship.dart';

const reportLimit = 5000;

class ReportSnapshot {
  ReportSnapshot(
    this.title,
    this.filter,
    List<String> headings,
    Iterable<List<Object?>> rows,
  ) : headings = List.unmodifiable(headings),
      rows = List.unmodifiable(rows.map(List<Object?>.unmodifiable));
  final String title, filter;
  final List<String> headings;
  final List<List<Object?>> rows;
}

enum ReportType { pdf, xlsx }

typedef ReportFonts = ({ByteData latin, ByteData arabic});

Future<ReportFonts> loadReportFonts() async {
  final latin = await rootBundle.load('assets/report_fonts/NotoSans.ttf');
  final arabic = await rootBundle.load(
    'assets/report_fonts/NotoSansArabic.ttf',
  );
  return (latin: latin, arabic: arabic);
}

Future<Uint8List> encodeReport(
  (ReportSnapshot, ReportType, ReportFonts?) job,
) async {
  final (report, type, fonts) = job;
  if (type == ReportType.xlsx) {
    final workbook = xlsx.Excel.createExcel();
    final sheet = workbook['Sheet1'];
    sheet.appendRow(report.headings.map(xlsx.TextCellValue.new).toList());
    for (final row in report.rows) {
      sheet.appendRow(
        row
            .map<xlsx.CellValue?>(
              (value) => switch (value) {
                int number => xlsx.IntCellValue(number),
                double number => xlsx.DoubleCellValue(number),
                DateTime date => xlsx.DateTimeCellValue.fromDateTime(date),
                String text => xlsx.TextCellValue(text),
                null => null,
                _ => xlsx.TextCellValue(value.toString()),
              },
            )
            .toList(),
      );
    }
    final metadata = workbook['Filter'];
    metadata.appendRow([xlsx.TextCellValue(report.title)]);
    metadata.appendRow([xlsx.TextCellValue(report.filter)]);
    metadata.appendRow([
      xlsx.TextCellValue('Baris data'),
      xlsx.IntCellValue(report.rows.length),
    ]);
    return Uint8List.fromList(workbook.encode()!);
  }
  if (fonts == null) throw StateError('PDF report fonts are required.');
  final baseFont = pdf.Font.ttf(fonts.latin);
  final document = pdf.Document(
    theme: pdf.ThemeData.withFont(
      base: baseFont,
      bold: baseFont,
      fontFallback: [pdf.Font.ttf(fonts.arabic)],
    ),
  );
  String display(Object? value) {
    final text = switch (value) {
      DateTime date =>
        '${dayKey(date)} ${date.toIso8601String().substring(11, 19)}',
      null => '-',
      _ => value.toString(),
    };
    // Keep a single cell short enough to fit on a page.
    return text.runes.length > 560
        ? '${String.fromCharCodes(text.runes.take(557))}...'
        : text;
  }

  final rtlText = RegExp(r'[\u0590-\u08FF]');
  pdf.Widget table(Iterable<List<Object?>> rows) =>
      pdf.TableHelper.fromTextArray(
        headers: report.headings,
        data: [for (final row in rows) row.map(display).toList()],
        cellPadding: const pdf.EdgeInsets.symmetric(horizontal: 5, vertical: 3),
        defaultColumnWidth: const pdf.FlexColumnWidth(),
        cellStyle: const pdf.TextStyle(fontSize: 8),
        cellBuilder: (_, value, _) => rtlText.hasMatch(value as String)
            ? pdf.Text(
                value,
                style: const pdf.TextStyle(fontSize: 8),
                textDirection: pdf.TextDirection.rtl,
              )
            : null,
        headerStyle: pdf.TextStyle(
          fontSize: 8,
          fontWeight: pdf.FontWeight.bold,
        ),
        headerDecoration: const pdf.BoxDecoration(color: PdfColors.green100),
      );
  const rowsPerBlock = 25;

  document.addPage(
    pdf.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      maxPages: 600,
      margin: const pdf.EdgeInsets.all(28),
      header: (context) => pdf.Column(
        crossAxisAlignment: pdf.CrossAxisAlignment.start,
        children: [
          pdf.Text(
            report.title,
            style: pdf.TextStyle(fontSize: 14, fontWeight: pdf.FontWeight.bold),
          ),
          pdf.Text(
            display(report.filter),
            style: const pdf.TextStyle(fontSize: 9),
          ),
          pdf.SizedBox(height: 8),
        ],
      ),
      footer: (context) => pdf.Align(
        alignment: pdf.Alignment.centerRight,
        child: pdf.Text(
          '${context.pageNumber}/${context.pagesCount}',
          style: const pdf.TextStyle(fontSize: 8),
        ),
      ),
      build: (_) => [
        for (
          var start = 0;
          start < report.rows.length;
          start += rowsPerBlock
        ) ...[
          if (start > 0) pdf.NewPage(),
          table(report.rows.skip(start).take(rowsPerBlock)),
        ],
        if (report.rows.isEmpty) ...[table([]), pdf.Text('Tidak ada data.')],
      ],
    ),
  );
  return document.save();
}

Future<void> withReportFile({
  required Directory base,
  required Uint8List bytes,
  required ReportType type,
  required Future<void> Function(File file) use,
}) async {
  final temporary = await base.createTemp('halaqah-report-');
  try {
    final file = File('${temporary.path}/laporan-halaqah.${type.name}');
    await file.writeAsBytes(bytes, flush: true);
    await use(file);
  } finally {
    try {
      await temporary.delete(recursive: true);
    } on FileSystemException {
      // The application cache remains subject to operating system eviction.
    }
  }
}

class ReportActions extends StatefulWidget {
  const ReportActions({
    super.key,
    required this.enabled,
    required this.source,
    required this.beforeShare,
    this.xlsx = true,
  });
  final bool enabled, xlsx;
  final Future<ReportSnapshot> Function() source;
  final Future<void> Function() beforeShare;
  @override
  State<ReportActions> createState() => _ReportActionsState();
}

class _ReportActionsState extends State<ReportActions> {
  bool _busy = false;
  bool _sharing = false;
  int _revision = 0;
  String? _message;

  Future<void> _export(BuildContext button, ReportType type) async {
    final box = button.findRenderObject() as RenderBox?;
    final origin = box == null
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final revision = ++_revision;
    bool current() => mounted && revision == _revision;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final source = await widget.source();
      if (!current()) return;
      final fonts = type == ReportType.pdf ? await loadReportFonts() : null;
      if (!current()) return;
      final bytes = await compute(encodeReport, (source, type, fonts));
      if (!current()) return;
      await widget.beforeShare();
      if (!current()) return;
      final base = await getTemporaryDirectory();
      if (!current()) return;
      await withReportFile(
        base: base,
        bytes: bytes,
        type: type,
        use: (file) async {
          if (!current()) return;
          setState(() => _sharing = true);
          final shared = await SharePlus.instance.share(
            ShareParams(
              files: [
                XFile(
                  file.path,
                  mimeType: type == ReportType.pdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
                ),
              ],
              sharePositionOrigin: origin,
            ),
          );
          if (current()) {
            setState(
              () => _message = shared.status == ShareResultStatus.dismissed
                  ? 'Berbagi dibatalkan.'
                  : 'Lembar berbagi ditutup.',
            );
          }
        },
      );
    } catch (error) {
      if (current()) setState(() => _message = studyError(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sharing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Wrap(
        spacing: 8,
        children: [
          for (final type in [ReportType.pdf, if (widget.xlsx) ReportType.xlsx])
            Builder(
              builder: (button) => OutlinedButton.icon(
                onPressed: _busy || !widget.enabled
                    ? null
                    : () => _export(button, type),
                icon: const Icon(Icons.ios_share),
                label: Text(type.name.toUpperCase()),
              ),
            ),
          if (_busy && !_sharing)
            TextButton(
              onPressed: () => setState(() {
                _revision++;
                _message = 'Ekspor dibatalkan.';
              }),
              child: const Text('Batal'),
            ),
        ],
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_message != null) Text(_message!),
    ],
  );
}

Future<ReportSnapshot> asaReport(
  StudyBackend backend,
  Profile scope,
  AsaPeriod period,
) async {
  if (!backend.reports || scope.role == Role.member) {
    throw const SessionIssue('Ekspor ASA belum tersedia.');
  }
  final rows = <List<Object?>>[];
  for (var offset = 0; ; offset += 25) {
    if (scope.role == Role.operator) {
      final page = await backend.ranking(scope, period, offset);
      for (final value in page) {
        final profile = value['profiles'] as Map?;
        rows.add(
          _asaRow(
            profile?['nama'] as String? ?? 'Anggota',
            (profile?['groups'] as Map?)?['nama_kelompok'] as String? ?? '-',
            value,
          ),
        );
      }
      if (page.length < 25) break;
    } else {
      await backend.verifyAsa(scope);
      final page = await backend.people(scope, offset: offset);
      final ids = page.map((person) => person['id'] as String).toList();
      final scores = ids.isEmpty
          ? <Map<String, dynamic>>[]
          : await backend.client
                .from('penilaian_asa')
                .select('user_id,kehadiran,amalan_yaumi,total_nilai')
                .eq('periode', period.code)
                .inFilter('user_id', ids);
      final byPerson = {for (final value in scores) value['user_id']: value};
      for (final person in page) {
        rows.add(
          _asaRow(
            person['nama'] as String,
            scope.groupName ?? '-',
            byPerson[person['id']],
          ),
        );
      }
      if (page.length < 25) break;
    }
    if (rows.length >= reportLimit) {
      throw const SessionIssue('Laporan terlalu besar untuk perangkat.');
    }
  }
  return ReportSnapshot(
    scope.role == Role.operator ? 'Ranking ASA' : 'Daftar Nilai ASA',
    period.code,
    ['Nama', 'Kelompok', 'Kehadiran', 'Amalan', 'Total', 'Grade'],
    rows,
  );
}

List<Object?> _asaRow(String name, String group, Map<String, dynamic>? value) {
  final total = value?['total_nilai'] as num?;
  return [
    name,
    group,
    value?['kehadiran'],
    value?['amalan_yaumi'],
    total,
    total == null ? 'Belum dinilai' : asaGrade(total),
  ];
}

Future<ReportSnapshot> worshipDetailReport(
  StudyBackend backend,
  Profile scope,
  DateTime month,
  ({String id, String name}) person, {
  List<Map<String, dynamic>>? snapshot,
}) async {
  if (!backend.monitoring || !backend.reports || scope.role == Role.member) {
    throw const SessionIssue('Ekspor amalan belum tersedia.');
  }
  final logs = snapshot ?? await backend.logs(scope, month, person: person.id);
  final progress = worshipProgress(logs, monitoring: true);
  return ReportSnapshot(
    'Detail Amalan',
    '${person.name} | ${dayKey(DateTime(month.year, month.month)).substring(0, 7)} | ${progress.days} hari',
    ['Tanggal', 'Status', ...prayers, 'Tahajjud', 'Skor'],
    [
      for (final row in logs)
        [
          row['tanggal'],
          row['berhalangan'] == true ? 'Berhalangan' : 'Tercatat',
          for (final prayer in prayers) statuses[row['shalat_$prayer']],
          statuses[row['tahajjud']],
          worshipScore(row),
        ],
    ],
  );
}

Future<ReportSnapshot> worshipSummaryReport(
  StudyBackend backend,
  Profile scope,
  DateTime month,
  String? group,
  String groupLabel,
) async {
  if (!backend.monitoring || !backend.reports || scope.role == Role.member) {
    throw const SessionIssue('Ekspor amalan belum tersedia.');
  }
  await backend.check(scope);
  final rows = <List<Object?>>[];
  final upper = dayKey(DateTime(month.year, month.month + 1));
  final lower = dayKey(DateTime(month.year, month.month));
  for (var offset = 0; ; offset += 25) {
    final page = await backend.people(scope, group: group, offset: offset);
    final ids = page.map((person) => person['id'] as String).toList();
    final logs = ids.isEmpty
        ? <Map<String, dynamic>>[]
        : await backend.client
              .from('daily_worship_logs')
              .select('user_id,$worshipFields')
              .inFilter('user_id', ids)
              .gte('tanggal', lower)
              .lt('tanggal', upper)
              .order('user_id')
              .order('tanggal')
              .limit(775);
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final log in logs) {
      (grouped[log['user_id'] as String] ??= []).add(log);
    }
    for (final person in page) {
      final progress = worshipProgress(
        grouped[person['id']] ?? [],
        monitoring: true,
      );
      rows.add([
        person['nama'],
        progress.days,
        progress.active,
        progress.active == 0
            ? null
            : double.parse(progress.mean.toStringAsFixed(2)),
      ]);
    }
    if (page.length < 25) break;
    if (rows.length >= reportLimit) {
      throw const SessionIssue('Pilih kelompok untuk memperkecil laporan.');
    }
  }
  return ReportSnapshot(
    'Ringkasan Amalan',
    '${lower.substring(0, 7)} | $groupLabel',
    ['Nama', 'Hari tercatat', 'Hari tanpa halangan', 'Rata-rata / 35'],
    rows,
  );
}
