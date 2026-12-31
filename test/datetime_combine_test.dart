// N2's time picker does not exist until a date and a chosen clock time can
// become ONE DateTime that the ledger stores and every screen reads back
// unchanged. The combine step is where a date re-pick used to (correctly) keep
// the hour, and it is the place where midnight-truncation and DST-unaware
// construction would creep in — so it gets its own pure tests.
//
// `combineDateAndTime` lives in `lib/utils/format.dart` beside the other
// date/time words, because both the expense and the income form need it.

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/utils/format.dart';

void main() {
  group('combineDateAndTime', () {
    test('an ordinary afternoon joins the right day at the right time', () {
      final result = combineDateAndTime(DateTime(2026, 10, 28), 14, 32);
      expect(result.year, 2026);
      expect(result.month, 10);
      expect(result.day, 28);
      expect(result.hour, 14);
      expect(result.minute, 32);
      expect(result.isUtc, isFalse, reason: 'the ledger lives in local time');
    });

    test('midnight and the last minute of the day are ordinary times', () {
      final start = combineDateAndTime(DateTime(2026, 10, 28), 0, 0);
      expect(start.hour, 0);
      expect(start.minute, 0);

      final end = combineDateAndTime(DateTime(2026, 10, 28), 23, 59);
      expect(end.hour, 23);
      expect(end.minute, 59);
      expect(end.day, 28, reason: '23:59 still belongs to the chosen day');
    });

    test('re-picking the date keeps the stored clock time', () {
      // The editing case: a row filed Oct 21 at 09:15 moves to Oct 28 and must
      // arrive at 09:15, not midnight.
      final stored = DateTime(2026, 10, 21, 9, 15);
      final moved = combineDateAndTime(
        DateTime(2026, 10, 28),
        stored.hour,
        stored.minute,
      );
      expect(moved.day, 28);
      expect(moved.hour, 9);
      expect(moved.minute, 15);
    });

    test('a time the same wall clock already holds survives the combine', () {
      // The result must be usable as the next combine's date input: pick a
      // date, then a time, then re-pick the date — nothing drifts.
      final first = combineDateAndTime(DateTime(2026, 10, 28), 21, 45);
      final second = combineDateAndTime(
        DateTime(2026, 10, 30),
        first.hour,
        first.minute,
      );
      expect(second.day, 30);
      expect(second.hour, 21);
      expect(second.minute, 45);
    });

    test('the result stores in the ledger and reads back whole', () {
      // Hive round-trips through its own adapter; what matters here is that the
      // value a form produced does not lose its time on a plain copy. The
      // stored DateTime is compared component-wise, as the screens read it.
      final value = combineDateAndTime(DateTime(2026, 10, 28), 9, 15);
      final stored = DateTime.fromMillisecondsSinceEpoch(
        value.millisecondsSinceEpoch,
      );
      expect(stored.hour, 9);
      expect(stored.minute, 15);
      expect(stored.day, 28);
    });
  });
}
