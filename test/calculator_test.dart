// N2's calculator is the app's own arithmetic, written down in its own
// grammar. The rules the spec fixes are the ones that silently break on real
// keypads: precedence (`12 + 3 * 4` is 24, not 60), bracket grouping, unary
// minus, decimals typed either way, left-associativity, and the boundary
// cases a keypad can produce by itself — division by zero, `1..2` from a
// double-tap on the point, and an empty display.
//
// No eval, no mirrors, no third-party expression package: a recursive-descent
// parser over the fixed grammar, here tested from the outside in.

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/utils/calculator.dart';

void main() {
  group('calculator: the grammar the keypad can produce', () {
    test('multiplication binds tighter than addition', () {
      expect(calculate('12 + 3 * 4'), 24);
    });

    test('brackets change the grouping', () {
      expect(calculate('(12 + 3) * 4'), 60);
    });

    test('unary minus on a number', () {
      expect(calculate('-5 + 2'), -3);
      expect(calculate('2 * -3'), -6);
    });

    test('unary plus is accepted and does nothing', () {
      expect(calculate('+5'), 5);
    });

    test('same-precedence operators are left-associative', () {
      // (100 - 20) - 5 = 75, not 100 - (20 - 5) = 85.
      expect(calculate('100 - 20 - 5'), 75);
      // (100 / 10) / 5 = 2, not 100 / (10 / 5) = 50.
      expect(calculate('100 / 10 / 5'), 2);
    });

    test('whitespace anywhere is ignored', () {
      expect(calculate('  7*6 '), 42);
    });

    test('a dot without leading digits is a decimal', () {
      expect(calculate('.5 + 1'), 1.5);
    });

    test('a dot without trailing digits is malformed', () {
      // The keypad's own double-tap: `5.` must never become 5.
      double? value;
      CalculatorError? error;
      value = calculate('5.', onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.malformed);
    });

    test('a repeated dot inside one number is malformed', () {
      double? value;
      CalculatorError? error;
      value = calculate('1..2', onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.malformed);
    });

    test('an expression with an unclosed bracket is malformed', () {
      double? value;
      CalculatorError? error;
      value = calculate('(5 + 2', onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.malformed);
    });

    test('trailing garbage after a valid expression is malformed', () {
      double? value;
      CalculatorError? error;
      value = calculate('5 5', onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.malformed);
    });
  });

  group('calculator: what a calculator must refuse to answer', () {
    test('division by zero is the error case, not a crash or infinity', () {
      double? value;
      CalculatorError? error;
      value = calculate('10 / 0', onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.divideByZero);
    });

    test('empty input means nothing to do, and reports so', () {
      double? value;
      CalculatorError? error;
      value = calculate('   ', onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.empty);
    });

    test('input past the 32-character cap is refused', () {
      final tooLong = '12345678' * 5; // 40 chars
      double? value;
      CalculatorError? error;
      value = calculate(tooLong, onError: (e) => error = e);
      expect(value, isNull);
      expect(error, CalculatorError.malformed);
    });
  });

  group('calculator: results the amount field can read back', () {
    test('binary float dust is knocked out by the result formatter', () {
      expect(formatResult(calculate('0.1 + 0.2')!), '0.3');
    });

    test('a whole number formats without a decimal tail', () {
      expect(formatResult(calculate('12 + 3 * 4')!), '24');
    });

    test('a fractional result keeps its digits', () {
      expect(formatResult(calculate('10 / 4')!), '2.5');
    });

    test('whatever the formatter writes, double.parse reads back', () {
      for (final expression in ['0.1 + 0.2', '12 + 3 * 4', '10 / 4', '.5']) {
        final text = formatResult(calculate(expression)!);
        expect(
          double.parse(text),
          closeTo(calculate(expression)!, 1e-9),
          reason: '"$expression" formats to "$text", which must itself parse',
        );
      }
    });

    test('a very large result stays finite or is refused', () {
      // Nearly the 32-char cap, pushed until the double cannot hold it.
      final huge = '9999999999999999999999999999999'; // 31 digits
      final value = calculate(huge);
      expect(value, isNotNull);
      expect(value!.isFinite, isTrue);
    });
  });
}
