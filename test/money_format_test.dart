import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/utils/number_style.dart';

/// The decimal shapes are a promise about how many digits an amount carries.
/// A receipt that writes `1,250.5` for one value and `1,250.00` for another
/// reads as two different currencies, so every decimal style is pinned to two
/// places and the sign sits before the currency, not inside it.
void main() {
  tearDown(() {
    AppFormat.setNumberStyle(NumberStyle.auto);
    AppFormat.setCurrencyCode('NPR');
  });

  group('decimal number styles carry two places', () {
    test('commaDot pads a whole amount and keeps both decimals', () {
      expect(formatWith(NumberStyle.commaDot, 1250.5), '1,250.50');
      expect(formatWith(NumberStyle.commaDot, 1250), '1,250.00');
      expect(formatWith(NumberStyle.commaDot, 0), '0.00');
    });

    test('spaceDot pads a whole amount and keeps both decimals', () {
      expect(formatWith(NumberStyle.spaceDot, 1250.5), '1\u00A0250.50');
    });

    test('spaceComma pads a whole amount and keeps both decimals', () {
      expect(formatWith(NumberStyle.spaceComma, 1250.5), '1\u00A0250,50');
    });

    test('commaDotNoDecimals stays whole', () {
      expect(formatWith(NumberStyle.commaDotNoDecimals, 1250.5), '1,251');
    });
  });

  group('auto and Indian grouping', () {
    test('auto is Indian for rupees and three-digit for everything else', () {
      expect(
        formatWith(NumberStyle.auto, 1234567.89, currencyCode: 'NPR'),
        '12,34,567.89',
      );
      expect(
        formatWith(NumberStyle.auto, 1234567.89, currencyCode: 'INR'),
        '12,34,567.89',
      );
      expect(
        formatWith(NumberStyle.auto, 1234567.89, currencyCode: 'USD'),
        '1,234,567.89',
      );
      expect(
        formatWith(NumberStyle.auto, 1234567.89, currencyCode: 'EUR'),
        '1,234,567.89',
      );
    });

    test('indian is Indian whatever the currency', () {
      expect(
        formatWith(NumberStyle.indian, 1234567.89, currencyCode: 'USD'),
        '12,34,567.89',
      );
    });

    test('a concrete stored style is unchanged by the currency', () {
      expect(
        formatWith(NumberStyle.commaDot, 1234567.89, currencyCode: 'NPR'),
        '1,234,567.89',
      );
    });
  });

  test('signedMoney puts the sign before the whole figure', () {
    AppFormat.setNumberStyle(NumberStyle.auto);

    expect(AppFormat.signedMoney(1250.5, isExpense: true), '-Rs. 1,250.50');
    expect(AppFormat.signedMoney(1250.5, isExpense: false), '+Rs. 1,250.50');
    expect(
      AppFormat.signedMoney(1250.5, isExpense: true, symbol: '\$'),
      '-1,250.50 \$',
    );
  });

  group('money places the symbol and carries the sign up front', () {
    setUp(() {
      AppFormat.setNumberStyle(NumberStyle.auto);
      AppFormat.setCurrencyCode('NPR');
    });

    test('a negative amount reads -Rs. 1,250.50, not Rs. -1,250.50', () {
      expect(AppFormat.money(-1250.5), '-Rs. 1,250.50');
    });

    test('a positive amount keeps the plain prefix', () {
      expect(AppFormat.money(1250.5), 'Rs. 1,250.50');
    });

    test('zero is unsigned', () {
      expect(AppFormat.money(0), 'Rs. 0.00');
    });

    test('a fresh NPR install groups the Indian way', () {
      expect(AppFormat.money(1234567.89), 'Rs. 12,34,567.89');
    });

    test('INR is a prefix with no gap', () {
      expect(AppFormat.money(1234567.89, symbol: '₹'), '₹12,34,567.89');
    });

    test('dollars and euros follow the figure with one space', () {
      expect(AppFormat.money(1234.5, symbol: '\$'), '1,234.50 \$');
      expect(AppFormat.money(-1250.5, symbol: '€'), '-1,250.50 €');
      expect(AppFormat.money(1234.5, symbol: 'CN¥'), '1,234.50 CN¥');
    });

    test('a suffix never puts the sign on the symbol', () {
      expect(AppFormat.money(-1234.5, symbol: '\$'), isNot(contains('-\$')));
    });

    test('the whole-amount style takes the sign too, before any rounding', () {
      AppFormat.setNumberStyle(NumberStyle.commaDotNoDecimals);
      expect(AppFormat.money(-1250.5), '-Rs. 1,251');
    });

    test('spaceDot keeps the sign before the currency', () {
      AppFormat.setNumberStyle(NumberStyle.spaceDot);
      expect(AppFormat.money(-1250.5), '-Rs. 1\u00A0250.50');
    });

    test('spaceComma keeps the sign before the currency', () {
      AppFormat.setNumberStyle(NumberStyle.spaceComma);
      expect(AppFormat.money(-1250.5), '-Rs. 1\u00A0250,50');
    });

    test('an amount that rounds to zero still carries its sign', () {
      // -0.004 rounds to 0.00 under every two-decimal style. The sign is not
      // rounded away with it: the value WAS negative, and hiding that behind a
      // bare 0.00 would misreport the boundary case.
      expect(AppFormat.money(-0.004), '-Rs. 0.00');
      expect(AppFormat.money(0.004), 'Rs. 0.00');
    });
  });

  group('the date and time chips read in twelve-hour time', () {
    test('chipDateTime keeps the day and spells the clock like the app', () {
      final now = DateTime.now();
      final moment = DateTime(now.year, now.month, now.day, 19, 43);
      // intl's CLDR pattern puts a narrow no-break space before the marker;
      // that is the same 12-hour clock every other screen prints.
      expect(AppFormat.chipDateTime(moment), 'Today, 7:43\u202FPM');
    });

    test('timeOfChip is the same clock without the day', () {
      final moment = DateTime(2026, 10, 21, 19, 43);
      expect(AppFormat.timeOfChip(moment), '7:43\u202FPM');
    });
  });
}
