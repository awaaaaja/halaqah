import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/study/attendance_report_page.dart';
import 'package:halaqah_mobile/features/study/report.dart';
import 'package:material_ui/material_ui.dart';

const fixtureFilter = (
  from: '2026-06-01',
  until: '2026-06-30',
  group: 'fixture-group',
  groupLabel: 'Kelompok Uji',
  status: null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('filter denominator excludes empty meetings and counts only matching attendance', () {
    final sessions = [
      {'id': 'one', 'tanggal': '2026-06-01'},
      {'id': 'empty', 'tanggal': '2026-06-01'},
    ];
    final attendance = [
      {'session_id': 'one', 'status': 'hadir'},
      {'session_id': 'one', 'status': 'izin'},
    ];
    final all = makeAttendanceSnapshot(fixtureFilter, sessions, attendance);
    expect(all.sessions, 2);
    expect(all.recorded, 2);
    expect(all.rate, 50);
    expect(all.file.rows, hasLength(3));
    expect(all.file.rows.last.skip(4), ['-', '-', '-', null]);

    final filtered = makeAttendanceSnapshot(
      (
        from: fixtureFilter.from,
        until: fixtureFilter.until,
        group: fixtureFilter.group,
        groupLabel: fixtureFilter.groupLabel,
        status: 'izin',
      ),
      sessions,
      attendance,
    );
    expect(filtered.sessions, 1);
    expect(filtered.recorded, 1);
    expect(filtered.rate, 0);
    expect(filtered.file.rows.single[6], 'izin');
  });

  test('encodes the same 1,000 immutable rows as XLSX and multipage PDF', () async {
    final sessions = [
      {
        'id': 'populated',
        'tanggal': '2026-06-16',
        'judul_materi': 'Materi sintetis',
      },
      {
        'id': 'empty',
        'tanggal': '2026-06-15',
        'judul_materi': 'Sesi tanpa absen',
      },
    ];
    final attendances = [
      for (var i = 1; i <= 999; i++)
        {
          'session_id': 'populated',
          'status': i.isEven ? 'hadir' : 'izin',
          'waktu_absen': '2026-06-16T09:32:00Z',
          'profiles': {
            'nama': i == 2
                ? 'Nur Āisyah أحمد'
                : 'Peserta Uji ${i.toString().padLeft(4, '0')}',
            'nim': '00$i',
          },
        },
    ];
    final report = makeAttendanceSnapshot(fixtureFilter, sessions, attendances);
    expect(report.file.rows, hasLength(1000));
    expect(report.recorded, 999);
    expect(report.checkIns, {'hadir': 499, 'izin': 500, 'alpa': 0});
    attendances.last['status'] = 'alpa';
    expect(report.file.rows[998][6], 'izin');
    expect(() => report.file.rows.first[0] = 'changed', throwsUnsupportedError);

    final fonts = await loadReportFonts();
    final timer = Stopwatch()..start();
    final xlsx = await encodeReport((report.file, ReportType.xlsx, null));
    final xlsxMillis = timer.elapsedMilliseconds;
    timer.reset();
    final pdf = await encodeReport((report.file, ReportType.pdf, fonts));
    final pdfMillis = timer.elapsedMilliseconds;
    final workbook = Excel.decodeBytes(xlsx);
    final sheet = workbook.tables['Sheet1']!;
    expect(sheet.maxRows, 1001);
    expect(
      sheet.rows.first.map((cell) => cell!.value.toString()),
      report.file.headings,
    );
    expect(sheet.rows[1][5]?.value, TextCellValue('001'));
    expect(sheet.rows[1][7]?.value, isA<DateTimeCellValue>());
    expect(sheet.rows[999][4]?.value, TextCellValue('Peserta Uji 0999'));
    expect(sheet.rows[1000][4]?.value, TextCellValue('-'));
    expect(workbook.tables['Filter']!.rows.last[1]?.value, IntCellValue(1000));
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    const range = String.fromEnvironment('REPORT_FIXTURE_DIR');
    if (range.isNotEmpty) {
      final output = Directory(range);
      await output.create(recursive: true);
      await File('${output.path}/absensi-sintetis.xlsx').writeAsBytes(xlsx);
      await File('${output.path}/absensi-sintetis.pdf').writeAsBytes(pdf);
      debugPrint(
        'Export fixture: XLSX $xlsxMillis ms / ${xlsx.length} B, PDF $pdfMillis ms / ${pdf.length} B',
      );
    }
  });

  test('cleans the temporary export on completion and failure', () async {
    final base = await Directory.systemTemp.createTemp('halaqah-export-test-');
    addTearDown(() => base.delete(recursive: true));
    Future<void> run(Future<void> Function(File) use) => withReportFile(
      base: base,
      bytes: Uint8List.fromList([1, 2, 3]),
      type: ReportType.pdf,
      use: use,
    );
    await run((file) async {
      expect(await file.readAsBytes(), [1, 2, 3]);
    });
    await expectLater(base.list(), emitsDone);
    await expectLater(
      run((file) async {
        throw StateError('share fixture');
      }),
      throwsStateError,
    );
    await expectLater(base.list(), emitsDone);
  });

  testWidgets(
    'cancelling the source prevents sharing and allows a later export',
    (tester) async {
      tester.view.physicalSize = const Size(320, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final source = Completer<ReportSnapshot>();
      var checked = false;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: Scaffold(
            body: ReportActions(
              enabled: true,
              xlsx: false,
              source: () => source.future,
              beforeShare: () async {
                checked = true;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('PDF'));
      await tester.pump();
      await tester.tap(find.text('Batal'));
      source.complete(ReportSnapshot('Uji', 'Semua', ['Nama'], []));
      await tester.pumpAndSettle();
      expect(checked, isFalse);
      expect(find.text('Ekspor dibatalkan.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        tester
            .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'PDF'))
            .onPressed,
        isNotNull,
      );
    },
  );
}
