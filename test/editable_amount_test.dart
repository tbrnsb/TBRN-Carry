import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/utils/format.dart';

/// The edit forms must show a stored amount exactly, not a rounded one.
///
/// Both the expense and income sheets used `toStringAsFixed(0)`, so a 1250.75
/// record opened as 1251 and a no-op save wrote the truncated number back.
void main() {
  test('a whole amount drops the decimal tail', () {
    expect(AppFormat.editableAmount(1250), '1250');
    expect(AppFormat.editableAmount(0), '0');
  });

  test('a fractional amount keeps every paisa', () {
    expect(AppFormat.editableAmount(1250.75), '1250.75');
    expect(AppFormat.editableAmount(0.5), '0.5');
  });

  test('a non-finite value is not turned into misleading text', () {
    expect(AppFormat.editableAmount(double.nan), '');
    expect(AppFormat.editableAmount(double.infinity), '');
  });
}
