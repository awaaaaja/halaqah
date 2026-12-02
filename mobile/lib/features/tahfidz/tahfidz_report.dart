import 'tahfidz_models.dart';
import 'tahfidz_widgets.dart';

const tahfidzReportHeadings = [
  'Waktu WIB',
  'Penyetor',
  'Aktivitas',
  'Mode',
  'Status',
  'Ayat diuji',
  'Nilai',
];

Iterable<List<Object?>> tahfidzReportRows(Iterable<Object?> items) =>
    items.map(tahfidzObject).map((row) {
      final date = row
          .time('created_at')!
          .toUtc()
          .add(const Duration(hours: 7));
      return [
        '${tahfidzDate(date)} ${date.toIso8601String().substring(11, 16)}',
        row['member_name'],
        row['activity'],
        row['mode'],
        row['status'],
        row['tested_ayahs'],
        row['score'],
      ];
    });
