// N2's calculator keypad, as a bottom sheet.
//
// One screen's job: turn an exact expression into an amount FOR the form —
// never to the form. The sheet owns a display and a keypad; the form owns the
// field that receives the result. Pressing Done hands the double over; an
// error is shown inline and the sheet stays open, because a half-typed
// expression dismissed as wrong is a question the user asked twice.
//
// The arithmetic lives in `lib/utils/calculator.dart` — a fixed,
// recursive-descent grammar. This widget never parses: it only drives the
// parser, formats results through `formatResult`, and refuses to type beyond
// the parser's own cap.

import 'package:flutter/material.dart';
import 'package:daily_companion/utils/calculator.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_button.dart';

/// The keys that compute and the keys that move the cursor.
class _CalcKey {
  const _CalcKey(this.label, this.insert, {this.isIcon = false});

  final String label;

  /// The characters the expression buffer gains, `×`→`*`, `÷`→`/`.
  final String? insert;

  final bool isIcon;
}

const _digitGrid = <_CalcKey>[
  _CalcKey('7', '7'),
  _CalcKey('8', '8'),
  _CalcKey('9', '9'),
  _CalcKey('÷', '/'),
  _CalcKey('4', '4'),
  _CalcKey('5', '5'),
  _CalcKey('6', '6'),
  _CalcKey('×', '*'),
  _CalcKey('1', '1'),
  _CalcKey('2', '2'),
  _CalcKey('3', '3'),
  _CalcKey('-', '-'),
  _CalcKey('.', '.'),
  _CalcKey('0', '0'),
  _CalcKey('⌫', null, isIcon: true),
  _CalcKey('+', '+'),
];

class CalculatorSheet extends StatefulWidget {
  const CalculatorSheet({super.key, this.initial});

  /// An expression to continue from, usually the text already in the amount
  /// field being filled.
  final String? initial;

  /// Opens the sheet; the popped value is the amount, or null when the user
  /// backed out of an empty display.
  static Future<double?> show(BuildContext context, {String? initial}) {
    return showModalBottomSheet<double>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CalculatorSheet(initial: initial),
    );
  }

  @override
  State<CalculatorSheet> createState() => _CalculatorSheetState();
}

class _CalculatorSheetState extends State<CalculatorSheet> {
  late String _expression;
  String? _result;
  CalculatorError? _error;

  @override
  void initState() {
    super.initState();
    _expression = widget.initial ?? '';
  }

  void _type(String chars) {
    setState(() {
      _error = null;
      if (_expression.length + chars.length > calculatorMaxLength) return;
      _expression += chars;
      _result = null;
    });
  }

  void _backspace() {
    setState(() {
      _error = null;
      if (_expression.isEmpty) return;
      _expression = _expression.substring(0, _expression.length - 1);
      _result = null;
    });
  }

  void _clear() {
    setState(() {
      _error = null;
      _expression = '';
      _result = null;
    });
  }

  /// The one place errors become words. The sheet is already open; the answer
  /// to an unusable expression is the reason, inline, not a dismissal.
  String _message(CalculatorError error) => switch (error) {
    CalculatorError.empty => 'Nothing to calculate yet',
    CalculatorError.malformed =>
      'Cannot read that expression — check the '
          'digits and the dots',
    CalculatorError.divideByZero => 'Cannot divide by zero',
    CalculatorError.notFinite => 'That is too large to file',
  };

  /// Evaluates what is on the display, without closing anything.
  bool _evaluate() {
    var ok = false;
    setState(() {
      final value = calculate(_expression, onError: (error) => _error = error);
      if (value != null) {
        _result = _expression;
        ok = true;
      }
    });
    return ok;
  }

  void _done() {
    // An empty display hands null back: the user opened it and did not use it,
    // and the form must not learn that as a value.
    if (_expression.trim().isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    if (!_evaluate()) return;
    final value = calculate(_expression, onError: (_) {});
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    // The keypad keeps the sheet reachable with a thumb above the keyboard
    // zone a phone BottomSheet eats.
    final viewInsets = MediaQuery.viewPaddingOf(context).bottom;
    final resultValue = _result == null || _error != null
        ? null
        : calculate(_expression, onError: (_) {});

    return Padding(
      key: const ValueKey('calculator-sheet'),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg + viewInsets,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // THE DISPLAY. The expression the user built and the answer it
            // became, so a mistake is seen before Done is reached.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colorScheme.surfaceContainerHighest,
                borderRadius: AppRadii.surfaceRadius,
              ),
              child: Text(
                _expression.isEmpty
                    ? '0'
                    : _expression.replaceAll('*', '×').replaceAll('/', '÷'),
                style: textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            SizedBox(
              height: 28,
              child: _error == null && resultValue != null
                  ? Text(
                      '= ${formatResult(resultValue)}',
                      style: textTheme.bodyLarge?.copyWith(
                        color: colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : _error != null
                  ? Text(
                      _message(_error!),
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.error,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: AppSpacing.sm),
            for (var row = 0; row < _digitGrid.length; row += 4)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                child: Row(
                  children: [
                    for (var col = row; col < row + 4; col++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: AppSpacing.xs),
                          child: _keyWidget(_digitGrid[col], textTheme),
                        ),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.xs),
            // ONE SCREEN, ONE PRIMARY. Done files the answer, so it is the
            // filled button; "=" works out the answer, so it is outlined; Clear
            // is the quiet text action. Both used to be filled, which made the
            // row look like two competing endings.
            Row(
              children: [
                Expanded(
                  child: AppButton.tertiary(
                    key: const ValueKey('calc-clear'),
                    label: 'Clear',
                    onPressed: _clear,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: AppButton.secondary(
                    key: const ValueKey('calc-equals'),
                    label: '=',
                    onPressed: _expression.isEmpty ? null : _evaluate,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: AppButton.primary(
                    key: const ValueKey('calc-done'),
                    label: 'Done',
                    onPressed: _done,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _keyWidget(_CalcKey key, TextTheme textTheme) {
    return OutlinedButton(
      key: key.isIcon
          ? const ValueKey('calc-backspace')
          : ValueKey('calc-key-${key.label}'),
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        padding: EdgeInsets.zero,
      ),
      onPressed: key.isIcon
          ? _backspace
          : key.insert == null
          ? null
          : () => _type(key.insert!),
      child: key.isIcon
          ? const Icon(Icons.backspace_outlined, size: 20)
          : Text(key.label, style: textTheme.titleMedium),
    );
  }
}
