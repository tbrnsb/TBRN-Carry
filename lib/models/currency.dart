/// A currency the app can display amounts in.
///
/// STORED BY NAME, never by index. An earlier build persisted an enum INDEX, and
/// growing this list is exactly the case that breaks: inserting GBP at index 2
/// would silently turn every saved US Dollar into Pounds, with no crash and
/// nothing to notice. [name] is the persisted value and the list may grow in any
/// order.
///
/// ORDER IS THE DISPLAY ORDER and nothing more. [rs] leads because this is a
/// Nepali app and the rupee is what nearly everybody here wants; the rest follow
/// the order they were asked for.
enum Currency { rs, usd, gbp, jpy, eur, cny, cad, aud, inr }

extension CurrencyX on Currency {
  /// The glyph for the amount, WITHOUT a leading space.
  ///
  /// A suffix currency's mark is placed after the figure with one space by
  /// `AppFormat.money`, so the token itself stays bare. The rupee keeps its
  /// trailing space because `Rs.` is a word-shaped mark: `Rs. 1,200`, while
  /// `$` and `€` read correctly as suffixes. INR's `₹` is a prefix with no gap.
  ///
  /// [cny] uses the renminbi glyph `CN¥` rather than a bare yen sign: ￥ and ¥
  /// are different characters, and a Chinese amount written with the Japanese
  /// glyph is wrong in a way a user reads immediately even if they cannot say
  /// why.
  String get symbol => switch (this) {
    Currency.rs => 'Rs. ',
    Currency.usd => '\$',
    Currency.gbp => '£',
    Currency.jpy => '¥',
    Currency.eur => '€',
    Currency.cny => 'CN¥',
    Currency.cad => 'C\$',
    Currency.aud => 'A\$',
    Currency.inr => '₹',
  };

  /// Whether the mark follows the figure: `1,234.50 $`.
  ///
  /// NPR and INR are the two prefix currencies (`Rs. 1,234.50`,
  /// `₹12,34,567.89`). Every other currency in the list is a suffix, which is
  /// how people write those marks in their own language. The sign stays before
  /// the whole figure either way.
  bool get symbolAfter => switch (this) {
    Currency.rs || Currency.inr => false,
    _ => true,
  };

  /// The short label shown in the picker.
  ///
  /// [symbol] for the marks that ARE the label, and a code for the two that are
  /// not: "C$" and "A$" are how Canadians and Australians write their own
  /// currencies at home, but in a list next to a bare "$" they are ambiguous, so
  /// the picker shows the ISO code and the amounts show the mark.
  String get name => switch (this) {
    Currency.rs => 'Rs.',
    Currency.usd => '\$',
    Currency.gbp => '£',
    Currency.jpy => '¥',
    Currency.eur => '€',
    Currency.cny => 'CN¥',
    Currency.cad => 'CAD',
    Currency.aud => 'AUD',
    Currency.inr => '₹',
  };

  /// The full name, for the picker's supporting line.
  String get title => switch (this) {
    Currency.rs => 'Nepalese Rupee',
    Currency.usd => 'US Dollar',
    Currency.gbp => 'Pound Sterling',
    Currency.jpy => 'Japanese Yen',
    Currency.eur => 'Euro',
    Currency.cny => 'Chinese Yuan',
    Currency.cad => 'Canadian Dollar',
    Currency.aud => 'Australian Dollar',
    Currency.inr => 'Indian Rupee',
  };

  /// The ISO code, which is what [name] falls back to and what makes the
  /// persisted value readable rather than opaque.
  String get code => switch (this) {
    Currency.rs => 'NPR',
    Currency.usd => 'USD',
    Currency.gbp => 'GBP',
    Currency.jpy => 'JPY',
    Currency.eur => 'EUR',
    Currency.cny => 'CNY',
    Currency.cad => 'CAD',
    Currency.aud => 'AUD',
    Currency.inr => 'INR',
  };

  double fromMinorUnits(int units) => units / 100;

  int toMinorUnits(num amount) => moneyMinorUnits(amount);

  /// Looks a currency up by its ISO code, ignoring case and surrounding space.
  static Currency? fromCode(String? code) {
    if (code == null) return null;
    final wanted = code.trim().toUpperCase();
    if (wanted.isEmpty) return null;
    for (final currency in Currency.values) {
      if (currency.code == wanted) return currency;
    }
    return null;
  }

  /// Looks a currency up by the symbol a stored record carries.
  ///
  /// Symbols are matched with surrounding whitespace removed: a record stamped
  /// under an older build may carry `'$'` while the picker passes `' $'`, and
  /// both name the same currency. This is what lets a per-record symbol keep
  /// its own placement after the current currency changes.
  static Currency? fromSymbol(String? symbol) {
    if (symbol == null) return null;
    final wanted = symbol.trim();
    if (wanted.isEmpty) return null;
    for (final currency in Currency.values) {
      if (currency.symbol.trim() == wanted) return currency;
    }
    return null;
  }
}

/// The app has always accepted two decimal places in every currency, including
/// JPY. Keep that precision in existing entries and when relabelling them.
const maxMoneyMinorUnits = 9007199254740991;

int moneyMinorUnits(num amount) {
  final scaled = amount * 100.0;
  if (!scaled.isFinite || scaled.abs() > maxMoneyMinorUnits) {
    throw const FormatException('Amount is outside the supported range');
  }
  return scaled.round();
}
