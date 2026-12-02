import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_capabilities.dart';

void main() {
  final fixture = jsonDecode(
    File('tool/tahfidz_fixture.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  test('capability DTO preserves the shared wire cases', () {
    for (final scenario in fixture['capabilities'] as List) {
      final expected = scenario['expected'] as Map<String, dynamic>;
      final result = TahfidzCapabilities.parse(expected);
      expect(result, isNotNull, reason: scenario['id'] as String);
      expect({
        'contract_version': 1,
        'enabled': result!.enabled,
        'can_target': result.canTarget,
        'can_pair': result.canPair,
        'can_exam': result.canExam,
        'can_monitor': result.canMonitor,
        'history_readable': result.historyReadable,
      }, expected);
    }
  });

  test('unknown versions and malformed capabilities fail closed', () {
    for (final value in fixture['invalidCapabilities'] as List) {
      expect(TahfidzCapabilities.parse(value), isNull);
    }
  });
}
