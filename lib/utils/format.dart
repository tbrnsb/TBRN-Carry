import 'package:intl/intl.dart';

import 'civil_calendar.dart';

import 'package:daily_companion/models/currency.dart';
import 'package:daily_companion/utils/number_style.dart';

class AppFormat {
  AppFormat._();

  /// The default currency prefix: rupees.
  ///
  /// Named once so a screen with no settings yet (a fallback, a preview, a
  /// test) still writes the same prefix as every configured screen.
  static const String rupeeSymbol = 'Rs. ';

  /// The number shape in force, set once from the user's choice.
  ///
  /// A STATIC rather than a parameter on every call. `money` has around thirty
  /// call sites spread across screens, widgets and services, and threading a
  /// format choice through all of them means a new argument nobody can forget to
  /// pass -- and a forgotten one is a screen silently disagreeing with every
  /// other screen about how a number is written. The value is set in exactly one
  /// place, when settings load, and read everywhere else.
  ///
  /// Set BEFORE the first frame that draws an amount, which is why `load()` is
  /// awaited in `main()`.
  ///
  /// [NumberStyle.auto] is the default: rupees group in the Indian lakh/crore
  /// shape and every other currency groups in threes.
  static NumberStyle numberStyle = NumberStyle.auto;

  /// The ISO code of the currency in force, set by `SettingsProvider`.
  ///
  /// Only `auto` grouping reads it: NPR and INR group as `12,34,567.89`, every
  /// other code groups as `1,234,567.89`. Symbol PLACEMENT is resolved from the
  /// symbol itself (see [_symbolFollowsAmount]), so a stored record keeps its
  /// own old placement after the currency changes.
  static String currencyCode = 'NPR';

  /// Adopts [style] as [numberStyle] and returns it, for a call site that both
  /// sets and persists.
  static NumberStyle setNumberStyle(NumberStyle style) => numberStyle = style;

  /// Adopts [code] as the currency `auto` grouping follows.
  static String setCurrencyCode(String code) => currencyCode = code;

  /// The currency in force, when a symbol does not name one.
  static Currency get currency =>
      CurrencyX.fromCode(currencyCode) ?? Currency.rs;

  static String alsoCurrencyBalances(
    Map<Currency, double> balances,
    Currency primary, {
    NumberStyle? style,
  }) {
    final amounts = [
      for (final currency in Currency.values)
        if (currency != primary)
          if (balances[currency] case final double value)
            '${currency.code} ${formatWith(style ?? numberStyle, value, currencyCode: currency.code)}',
    ];
    return amounts.isEmpty ? '' : 'Also: ${amounts.join(' · ')}';
  }

  /// Formats [value] with the currency symbol in its own place.
  ///
  /// [symbol] is the bare mark (`'Rs. '`, `'$'`, `'₹'`), not a hand-spaced
  /// prefix. Prefix currencies (NPR, INR) put it before the figure; every other
  /// currency puts it after, with one space: `1,234.50 $`. An explicit
  /// [symbolAfter] wins, which is the escape hatch for a caller with a mark
  /// this app does not know.
  ///
  /// A negative amount carries its sign BEFORE the whole figure: `-Rs. 1,250.50`
  /// and `-1,250.50 $`, never `Rs. -1,250.50` or `1,250.50 -$`.
  ///
  /// A STORED record may carry a symbol from the currency that was current when
  /// it was written. [CurrencyX.fromSymbol] resolves that mark back to its
  /// currency, so an old `Rs.` row still reads as a prefix after the app has
  /// been switched to dollars.
  static String money(
    double value, {
    String symbol = rupeeSymbol,
    bool? symbolAfter,
  }) {
    final sign = value < 0 ? '-' : '';
    final after = symbolAfter ?? _symbolFollowsAmount(symbol);
    // The mark names the currency the amount belongs to. A stored record keeps
    // its old mark, so its grouping follows that currency too rather than the
    // one currently in force.
    final groupingCode = CurrencyX.fromSymbol(symbol)?.code ?? currencyCode;
    final amount = formatWith(
      numberStyle,
      value.abs(),
      currencyCode: groupingCode,
    );
    if (after) return '$sign$amount ${symbol.trim()}';
    return '$sign$symbol$amount';
  }

  /// Whether [symbol] belongs after the figure.
  ///
  /// A mark with a leading space is an already-placed suffix; one with a
  /// trailing space is the rupee's prefix form. Otherwise the symbol itself is
  /// looked up in [Currency] so a per-record old mark keeps its own placement,
  /// falling back to the currency currently in force.
  static bool _symbolFollowsAmount(String symbol) {
    // An explicitly placed suffix (`' $'`) states its own position.
    if (symbol.startsWith(' ') || symbol.startsWith('\u00A0')) return true;
    // A known currency mark wins over its spacing: a caller may pass the old
    // hand-spaced `'€ '`, and that is still a suffix.
    final named = CurrencyX.fromSymbol(symbol);
    if (named != null) return named.symbolAfter;
    // An unknown mark with a trailing space is a prefix fallback (`'Rs. '`).
    if (symbol.endsWith(' ') || symbol.endsWith('\u00A0')) return false;
    return currency.symbolAfter;
  }

  /// An amount as it should appear inside an editable field.
  ///
  /// The form is not a receipt: it must round-trip exactly. `toStringAsFixed(0)`
  /// turned 1250.75 into 1251 the moment an edit sheet opened, and saving
  /// without touching the field wrote the truncated number back. Whole amounts
  /// drop the `.0`; everything else keeps the decimal text Dart already has.
  static String editableAmount(double value) {
    if (!value.isFinite) return '';
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    return value.toString();
  }

  /// Money with an explicit direction: expense negative, income positive.
  static String signedMoney(
    double value, {
    required bool isExpense,
    String symbol = rupeeSymbol,
  }) {
    final amount = money(value.abs(), symbol: symbol);
    return isExpense ? '-$amount' : '+$amount';
  }

  /// A date in the user's local zone.
  ///
  /// Arrivals captured from the position stream are UTC instants, while the
  /// rest of the ledger is local. Formatting the raw value printed a UTC clock
  /// time on a Nepal phone — five hours and forty-five minutes early. The
  /// conversion belongs HERE, at the one formatting edge, so every screen that
  /// shows a moment agrees. [DateTime.toLocal] is a no-op on a local value.
  static String shortDate(DateTime date) => CivilCalendar.display.format(date);

  static String dateTime(DateTime date) =>
      CivilCalendar.display == CivilCalendar.bs
      ? '${shortDate(date)}, ${time(date)}'
      : DateFormat.yMMMd().add_jm().format(date.toLocal());

  static String time(DateTime date) => DateFormat.jm().format(date.toLocal());

  /// A day without the year, in the app's short date style: `Nov 16`.
  ///
  /// The stats sheet and the pack card both need to name a trip's day where
  /// there is room for a day and not for a full date. One helper so the two
  /// cannot drift into `16 Nov` and `Nov 16` on neighbouring screens.
  static String dayMonth(DateTime date) =>
      CivilCalendar.display.format(date, year: false);

  /// Same-day ranges collapse to one day; otherwise `Nov 3 to Nov 4`.
  ///
  /// No clock and no year: these are list rows, and the year is the list's
  /// context rather than each row's fact.
  static String dayMonthRange(DateTime start, DateTime? end) {
    final from = start.toLocal();
    final to = end?.toLocal();
    if (to == null ||
        (to.year == from.year &&
            to.month == from.month &&
            to.day == from.day)) {
      return dayMonth(from);
    }
    return '${dayMonth(from)} to ${dayMonth(to)}';
  }

  /// A length of time in the largest unit that carries information.
  ///
  /// Days-aware, because the device showed an average trip of three days as
  /// "72h 0m". That is arithmetically correct and useless to read: nobody thinks
  /// in 72-hour units, and a trailing "0m" is noise on every whole hour.
  ///
  /// Only the units that say something: two days is "2d 3h", not "2d 3h 0m".
  static String duration(double minutes) {
    if (minutes <= 0) return '0m';
    final whole = minutes.round();
    final days = whole ~/ (60 * 24);
    final hours = (whole ~/ 60) % 24;
    final mins = whole % 60;
    if (days > 0) return hours > 0 ? '${days}d ${hours}h' : '${days}d';
    if (hours > 0) return mins > 0 ? '${hours}h ${mins}m' : '${hours}h';
    return '${mins}m';
  }

  /// A distance from the user, in the unit a person would actually say.
  ///
  /// The Places list printed `49314 m away` — arithmetically metres, and
  /// useless: nobody counts forty-nine thousand metres. Under a kilometre,
  /// metres; above it, kilometres to one decimal with a bare `.0` dropped
  /// (`1 km`, never `1.0 km`).
  ///
  /// Negative, NaN and infinite are no fix at all, and a wrong number is worse
  /// than an honest dash — that is what the dash is for.
  ///
  /// [spoken] spells the unit out for a screen reader: `49.3 kilometres away`
  /// instead of the visually short `49.3 km`, which a screen reader can glide
  /// past without the unit landing.
  static String distance(double metres, {bool spoken = false}) {
    if (metres.isNaN || metres.isInfinite || metres < 0) return '—';
    // ONE rounding decides the unit AND the digits. The unit used to read the
    // raw value while the digits read the rounded one, so 999.6 printed
    // "1000 m" — a unit the raw rule allowed, with digits that contradict it.
    final rounded = metres.round();
    if (rounded < 1000) {
      if (!spoken) return '$rounded m';
      return '$rounded ${rounded == 1 ? 'metre' : 'metres'} away';
    }
    final fixed = (rounded / 1000).toStringAsFixed(1);
    final km = fixed.endsWith('.0')
        ? fixed.substring(0, fixed.length - 2)
        : fixed;
    if (!spoken) return '$km km';
    return '$km ${km == '1' ? 'kilometre' : 'kilometres'} away';
  }

  static String relativeDay(DateTime date) {
    final local = date.toLocal();
    final now = DateTime.now();
    final day = DateTime(local.year, local.month, local.day);
    final today = DateTime(now.year, now.month, now.day);
    final diff = today.difference(day).inDays;
    final time = DateFormat.jm().format(local);
    if (diff == 0) return 'Today, $time';
    if (diff == 1) return 'Yesterday, $time';
    return '${shortDate(local)}, $time';
  }

  /// The date-picker chip's label, WITH the clock time.
  ///
  /// `Today, 7:43 PM`, `Yesterday, 8:05 PM`, `Oct 21, 2026, 9:15 AM`. Before N2
  /// the chip showed only the first half (`Today`, `Oct 21`) while the row it
  /// filed carried the full timestamp — a backdated expense at 9:15 announced a
  /// day and silently filed a time the user never set. The year is part of the
  /// non-relative form on purpose: splitting `relativeDay` at the first comma
  /// dropped it, so a retroactive expense said "Oct 21" with no way to tell
  /// which October it was. Twelve-hour here, matching every other clock in the
  /// app.
  static String chipDateTime(DateTime date) =>
      '${chipDate(date)}, ${timeOfChip(date)}';

  /// When the clock has its own control, show only the date here.
  static String chipDate(DateTime date) {
    final local = date.toLocal();
    final relative = relativeDay(local);
    return relative.startsWith('Today') || relative.startsWith('Yesterday')
        ? relative.split(',').first
        : shortDate(local);
  }

  /// The time-picker chip's label: the clock time on its own, `2:32 PM`.
  ///
  /// Distinct from [chipDateTime], which carries the day; two chips, two keys,
  /// so the label always tells the user which one they are about to press.
  static String timeOfChip(DateTime date) =>
      DateFormat.jm().format(date.toLocal());
}

/// Joins a date with a chosen clock time into one local [DateTime].
///
/// DST-safe by construction: the day is built at its midnight — a time that
/// exists in every zone — and the clock time is ADDED as a duration. Building
/// `DateTime(y, m, d, 23, 30)` directly is the unsafe shortcut, because on a
/// spring-forward night that wall time may not exist and Dart would silently
/// re-normalise it to a different moment, losing the user's pick. Adding a
/// duration can skip a nonexistent wall time but never re-labels one, so the
/// stored instant is what was chosen.
///
/// Takes plain hour/minute rather than a `TimeOfDay`, so this pure file stays
/// free of a Flutter import; the sheets pass `time.hour, time.minute`.
///
/// Both date-picker flows go through this, so a re-picked day and a re-picked
/// time cannot disagree about which one preserves the other.
DateTime combineDateAndTime(DateTime date, int hour, int minute) {
  return DateTime(
    date.year,
    date.month,
    date.day,
  ).add(Duration(hours: hour, minutes: minute));
}
