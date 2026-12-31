import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/utils/date_window.dart';

void main() {
  test('a new row with no explicit time carries the save instant', () {
    final openedAt = DateTime(2026, 11, 4, 10);
    final savedAt = DateTime(2026, 11, 4, 10, 7);

    expect(
      transactionTimestampForSave(
        shown: openedAt,
        customized: false,
        editing: false,
        now: savedAt,
      ),
      savedAt,
    );
  });

  test('an explicit date or time is preserved', () {
    final chosen = DateTime(2026, 10, 10, 9, 15);
    final savedAt = DateTime(2026, 11, 4, 10, 7);

    expect(
      transactionTimestampForSave(
        shown: chosen,
        customized: true,
        editing: false,
        now: savedAt,
      ),
      chosen,
    );
    expect(
      transactionTimestampForSave(
        shown: chosen,
        customized: false,
        editing: true,
        now: savedAt,
      ),
      chosen,
    );
  });
}
