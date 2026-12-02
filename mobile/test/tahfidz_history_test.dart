import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_history.dart';

void main() {
  final fixture = jsonDecode(
    File('tool/tahfidz_history_fixture.json').readAsStringSync(),
  ) as Map;
  final wire = fixture['page'] as Map<String, dynamic>;

  test(
    'history cursor retains the server microseconds from the shared fixture',
    () {
      final page = TahfidzHistoryPage.parse(wire)!;
      expect(page.perspective, 'reciter');
      expect(page.items.single.testedAyahs, 2);
      expect(page.nextCursor, page.items.single.key);
      expect(page.nextCursor!.createdAt, '2026-12-01T17:00:00.123456+00:00');
    },
  );

  test('history rejects a cursor not aligned with the page', () {
    expect(
      TahfidzHistoryPage.parse({
        ...wire,
        'next_cursor': {
          ...(wire['next_cursor'] as Map),
          'created_at': '2026-12-01T17:00:00Z',
        },
      }),
      isNull,
    );
  });
}
