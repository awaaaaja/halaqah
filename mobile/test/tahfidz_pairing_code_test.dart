import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_pairing_code.dart';

void main() {
  final fixture = jsonDecode(
    File('tool/tahfidz_pairing_fixture.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('Tahfidz QR parser uses only the Tahfidz v1 namespace', () {
    for (final item in fixture['qr'] as List) {
      final input = item['input'] as String;
      expect(
        parseTahfidzPairingQr(input),
        item['valid'] == true ? input : null,
      );
    }
  });

  test('manual code normalization agrees with the shared fixture', () {
    for (final item in fixture['manual'] as List) {
      expect(
        normalizeTahfidzManualCode(item['input'] as String),
        item['expected'],
      );
    }
  });
}
