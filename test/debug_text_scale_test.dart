// The 1.3x design captures run with `--dart-define=TEXT_SCALE=1.3`. The define
// is read once, guarded, and ignored by a release build. This tests the guard,
// which is the part that can quietly make the app unreadable.

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/main.dart';

void main() {
  group('parseDebugTextScale', () {
    test('accepts a sane scale', () {
      expect(parseDebugTextScale('1.3'), 1.3);
      expect(parseDebugTextScale(' 1.0 '), 1.0);
      expect(parseDebugTextScale('0.8'), 0.8);
      expect(parseDebugTextScale('2.0'), 2.0);
    });

    test('rejects an absent, malformed or extreme value', () {
      expect(parseDebugTextScale(''), isNull);
      expect(parseDebugTextScale('1,3'), isNull);
      expect(parseDebugTextScale('abc'), isNull);
      expect(parseDebugTextScale('0.5'), isNull);
      expect(parseDebugTextScale('2.5'), isNull);
      expect(parseDebugTextScale('-1'), isNull);
      expect(parseDebugTextScale('NaN'), isNull);
      expect(parseDebugTextScale('Infinity'), isNull);
    });

    test('the ambient scale is null without a define', () {
      // `flutter test` passes no TEXT_SCALE, so the app keeps the platform's
      // own scale; a defined value is what the media-query builder applies.
      expect(debugTextScale, isNull);
    });
  });
}
