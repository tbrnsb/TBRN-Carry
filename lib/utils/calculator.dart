// The calculator behind the amount field (N2).
//
// A small recursive-descent parser over a FIXED grammar, because the
// alternatives are all worse: `eval` does not exist in Dart, mirrors are
// runtime reflection the app does not ship, and a third-party expression
// package would hand an unreviewed parser the job of being correct about
// money. The grammar is four operations, brackets and decimals — what a
// keypad can produce. Anything else is malformed.
//
// ```
// expression := term (('+' | '-') term)*
// term       := factor (('*' | '/') factor)*
// factor     := ('+' | '-') factor | primary
// primary    := number | '(' expression ')'
// number     := digits ['.' digits] | '.' digits
// ```
//
// Whitespace is ignored. Operators are left-associative. There is no
// exponent, no percentage, no implicit multiplication. `5.` is invalid and
// `.5` is valid, because only the trailing dot can come from a keypad slip.

/// Why [calculate] returned null.
enum CalculatorError {
  /// Empty (or all-whitespace) input: nothing was typed yet.
  empty,

  /// The input does not fit the grammar — unknown characters, `5.`, `1..2`,
  /// an unclosed bracket, trailing operators or garbage, or an input longer
  /// than the 32-character cap the keypad enforces.
  malformed,

  /// A division whose divisor is exactly zero.
  divideByZero,

  /// The result is not a number the ledger can store (overflow).
  notFinite,
}

/// The longest expression the keypad will accept.
const int calculatorMaxLength = 32;

/// Evaluates [input] against the fixed grammar.
///
/// Returns the value, or null when the input evaluates to nothing — with the
/// reason delivered to [onError] so the sheet can phrase it inline. Errors do
/// not close the caller; they are data.
double? calculate(String input, {void Function(CalculatorError)? onError}) {
  final parser = _Parser(input);
  final value = parser.parse();
  if (value == null) {
    onError?.call(parser.error);
    return null;
  }
  if (value.isNaN || value.isInfinite) {
    onError?.call(CalculatorError.notFinite);
    return null;
  }
  return value;
}

/// Formats a calculator result for the amount field.
///
/// Plain decimal, no thousands separators — the field's own validator runs
/// `double.tryParse` on this text, so anything else would save a row from a
/// screen that showed a different number. Two decimals is paise precision;
/// trailing zeros drop so `24` does not dress up as `24.00`.
String formatResult(double value) {
  assert(value.isFinite, 'only calculator results reach the formatter');
  final text = value.toStringAsFixed(2);
  if (text.endsWith('00')) {
    return text.substring(0, text.length - 3);
  }
  if (text.endsWith('0')) {
    return text.substring(0, text.length - 1);
  }
  return text;
}

class _Parser {
  _Parser(this._source);

  final String _source;
  int _pos = 0;
  CalculatorError _error = CalculatorError.malformed;
  bool _failed = false;

  CalculatorError get error => _error;

  double? parse() {
    if (_source.trim().isEmpty) {
      _failed = true;
      _error = CalculatorError.empty;
      return null;
    }
    if (_source.length > calculatorMaxLength) {
      _failed = true;
      _error = CalculatorError.malformed;
      return null;
    }

    final value = _expression();
    _skipWhitespace();
    if (!_failed && _pos != _source.length) {
      // Something followed a complete expression: trailing "+" or ")" from
      // the wrong direction. Half an answer is never an answer.
      _fail();
      return null;
    }
    return _failed ? null : value;
  }

  // expression := term (('+' | '-') term)*
  double? _expression() {
    var start = _term();
    if (start == null) return null;
    var value = start;
    for (;;) {
      _skipWhitespace();
      final op = _peek();
      if (op != '+' && op != '-') return value;
      _pos++;
      final right = _term();
      if (right == null) return null;
      value = op == '+' ? value + right : value - right;
    }
  }

  // term := factor (('*' | '/') factor)*
  double? _term() {
    var start = _factor();
    if (start == null) return null;
    var value = start;
    for (;;) {
      _skipWhitespace();
      final op = _peek();
      if (op != '*' && op != '/') return value;
      _pos++;
      final right = _factor();
      if (right == null) return null;
      if (op == '*') {
        value = value * right;
      } else {
        if (right == 0) {
          _failed = true;
          _error = CalculatorError.divideByZero;
          return null;
        }
        value = value / right;
      }
    }
  }

  // factor := ('+' | '-') factor | primary
  double? _factor() {
    _skipWhitespace();
    final op = _peek();
    if (op == '+' || op == '-') {
      _pos++;
      var value = _factor();
      if (value == null) return null;
      return op == '-' ? -value : value;
    }
    return _primary();
  }

  // primary := number | '(' expression ')'
  double? _primary() {
    _skipWhitespace();
    if (_peek() == '(') {
      _pos++;
      var value = _expression();
      if (value == null) return null;
      _skipWhitespace();
      if (_peek() != ')') {
        _fail();
        return null;
      }
      _pos++;
      return value;
    }
    return _number();
  }

  // number := digits ['.' digits] | '.' digits
  double? _number() {
    final digits = StringBuffer();
    // Leading digits are optional only when a dot replaces them: `.5` is a
    // number, nothing without either half is not.
    while (_isDigit(_peek())) {
      digits.writeCharCode(_source.codeUnitAt(_pos++));
    }
    if (_peek() == '.') {
      _pos++;
      if (!_isDigit(_peek())) {
        // `5.` — a dot with nothing after it is a half-typed number, and the
        // only unambiguous reading is that the user is not done. Refused.
        _fail();
        return null;
      }
      digits.write('.');
      while (_isDigit(_peek())) {
        digits.writeCharCode(_source.codeUnitAt(_pos++));
      }
    }
    if (digits.isEmpty) {
      _fail();
      return null;
    }
    return double.parse(digits.toString());
  }

  bool _isDigit(String? code) =>
      code != null && code.codeUnitAt(0) >= 0x30 && code.codeUnitAt(0) <= 0x39;

  /// The character at the cursor, or null at the end.
  String? _peek() => _pos < _source.length ? _source[_pos] : null;

  void _skipWhitespace() {
    while (true) {
      final c = _peek();
      if (c == null || (c != ' ' && c != '\t')) break;
      _pos++;
    }
  }

  void _fail() {
    _failed = true;
    _error = CalculatorError.malformed;
  }
}
