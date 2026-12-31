import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/utils/format.dart';

void main() {
  group('AppFormat.distance', () {
    // The reported bug: a place showing "49314 m away". The table below is the
    // whole contract — under a kilometre stays metres, above it becomes
    // kilometres with the decimal trimmed, and anything that is not a real
    // distance is a dash rather than a number pretending to mean something.
    const table = <(double, String)>[
      (0, '0 m'),
      (1, '1 m'),
      (500, '500 m'),
      (999, '999 m'),
      // Just under a kilometre rounds to a metre value that crosses the
      // boundary: writing "1000 m" is the same nobody-counts-metres fault
      // 1049 m was, so the rounded digits decide the unit too.
      (999.49, '999 m'),
      (999.6, '1 km'),
      (1000, '1 km'),
      (1050, '1.1 km'),
      (1500, '1.5 km'),
      (49314, '49.3 km'),
      (100000, '100 km'),
      (-1, '—'),
      (double.nan, '—'),
      (double.infinity, '—'),
      (double.negativeInfinity, '—'),
    ];

    for (final (metres, expected) in table) {
      test('$metres renders $expected', () {
        expect(AppFormat.distance(metres), expected);
      });
    }

    test('spoken spells the unit out for a screen reader', () {
      expect(AppFormat.distance(49314, spoken: true), '49.3 kilometres away');
      expect(AppFormat.distance(850, spoken: true), '850 metres away');
      expect(AppFormat.distance(1000, spoken: true), '1 kilometre away');
    });
  });
}
