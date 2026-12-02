import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/study/quran_page.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_models.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_recitation.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_report.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('Tahfidz report matches the shared WIB and projection fixture', () {
    final fixture = tahfidzObject(
      jsonDecode(File('tool/tahfidz_staff_fixture.json').readAsStringSync()),
    );
    expect(
      tahfidzReportRows(fixture.list('items')).toList(),
      fixture.list('rows'),
    );
  });

  testWidgets(
    'same Surah across Juz 1 and 2 selects the actual verse and hides text',
    (tester) async {
      var calls = 0;
      final content = QuranContent(
        cache: () async =>
            throw const FileSystemException('No disk in widget fixture'),
        client: MockClient((request) async {
          calls++;
          expect(request.url.path, '/api/v2/surat/2');
          return http.Response(
            jsonEncode({
              'data': {
                'nomor': 2,
                'ayat': [
                  {'nomorAyat': 141, 'teksArab': 'قُلْ', 'audio': {}},
                  {
                    'nomorAyat': 142,
                    'teksArab': 'سَيَقُولُ',
                    'audio': {'01': 'https://example.invalid/142.mp3'},
                  },
                ],
              },
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(content.close);
      Future<void> open(int ayah) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: TahfidzRecitation(
                verse: TahfidzVerse(2, ayah),
                content: content,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await open(141);
      expect(find.text('قُلْ'), findsOneWidget);
      expect(find.text('Putar ayat'), findsNothing);
      await open(142);
      expect(find.text('قُلْ'), findsNothing);
      expect(find.text('سَيَقُولُ'), findsOneWidget);
      expect(find.text('Putar ayat'), findsOneWidget);
      expect(find.text('Ulangi audio'), findsOneWidget);
      await tester.tap(find.text('Sembunyikan teks'));
      await tester.pumpAndSettle();
      expect(find.text('سَيَقُولُ'), findsNothing);
      await tester.tap(find.text('Tampilkan teks'));
      await tester.pumpAndSettle();
      expect(find.text('سَيَقُولُ'), findsOneWidget);
      expect(calls, 1);
    },
  );

  testWidgets(
    'unavailable eQuran leaves the feature with an independent retry',
    (tester) async {
      final content = QuranContent(
        cache: () async => throw const FileSystemException('No cached fixture'),
        client: MockClient((_) async => http.Response('', 503)),
      );
      addTearDown(content.close);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TahfidzRecitation(
              verse: const TahfidzVerse(2, 142),
              content: content,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Muat ulang teks'), findsOneWidget);
      expect(
        find.textContaining('Status latihan tetap dapat dibuka'),
        findsOneWidget,
      );
    },
  );
}
