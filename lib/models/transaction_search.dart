import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import 'custom_category.dart';
import 'currency.dart';
import '../utils/civil_calendar.dart';
import 'expense_category_meta.dart';
import 'transaction.dart';

/// How search results are ordered. The order is part of the query, so it
/// survives a sheet edit and a rebuild without a second piece of state.
enum TransactionSort { newest, oldest, biggest, smallest }

extension TransactionSortX on TransactionSort {
  String get label => switch (this) {
    TransactionSort.newest => 'Most recent',
    TransactionSort.oldest => 'Oldest first',
    TransactionSort.biggest => 'Biggest first',
    TransactionSort.smallest => 'Smallest first',
  };
}

/// What a transaction search is narrowed by, and how its results are ordered.
///
/// A value, not a widget: the same query decides what the screen shows and what
/// a test asserts about it, so the two cannot disagree. Immutable, so the
/// provider can hold one and compare rather than mutate a list in place.
@immutable
class TransactionSearchQuery {
  const TransactionSearchQuery({
    this.text = '',
    this.currency,
    this.from,
    this.through,
    this.place,
    this.journey,
    this.minAmount,
    this.maxAmount,
    this.categories = const <String>{},
    this.sort = TransactionSort.newest,
  });

  /// Nothing typed, no bound set, no category picked.
  static const TransactionSearchQuery none = TransactionSearchQuery();

  /// Free text, matched against the description.
  final String text;
  final Currency? currency;
  final DateTime? from, through;
  final String? place, journey;

  /// Inclusive lower bound on the amount, or null for no lower bound.
  final double? minAmount;

  /// Inclusive upper bound on the amount, or null for no upper bound.
  final double? maxAmount;

  /// Category filter keys the user picked: the side plus the resolved category
  /// id, as built by [searchCategoryKey]. An EMPTY set means "no category
  /// filter", not "match nothing" — otherwise opening the search and picking
  /// nothing would silently return zero results, which is the opposite of what a
  /// user who has not touched the category filter expects.
  ///
  /// THE SIDE IS PART OF THE KEY because `other` is the same id on both sides of
  /// the ledger: an expense filed as Other and an income filed as Other Income
  /// are two different categories, and a filter that stored bare ids could only
  /// ever select both or neither.
  final Set<String> categories;

  /// Result order. Not a narrowing criterion, so it does not increment
  /// [activeCriteria] — it never hides a row.
  final TransactionSort sort;

  /// True when nothing has been narrowed, so the caller can skip the work and
  /// show the ordinary month.
  bool get isEmpty =>
      text.trim().isEmpty &&
      minAmount == null &&
      maxAmount == null &&
      categories.isEmpty &&
      currency == null &&
      from == null &&
      through == null &&
      place == null &&
      journey == null;

  bool get isNotEmpty => !isEmpty;

  /// How many criteria are in play. Drives the badge on the
  /// filters button, so a user who cannot see the sheet still knows something is
  /// hiding rows from them.
  int get activeCriteria {
    var n = 0;
    if (text.trim().isNotEmpty) n++;
    if (minAmount != null || maxAmount != null) n++;
    if (categories.isNotEmpty) n++;
    if (currency != null) n++;
    if (from != null || through != null) n++;
    if (place != null) n++;
    if (journey != null) n++;
    return n;
  }

  /// Filter and order rows already scoped to the user's ledger.
  List<Transaction> resultsFor(
    Iterable<Transaction> rows, {
    Currency fallback = Currency.rs,
  }) {
    final results =
        (isEmpty ? rows : rows.where((t) => matches(t, fallback: fallback)))
            .toList();
    return results..sort(_compareForSort);
  }

  /// The result order the search screen asked for.
  ///
  /// Every tie is broken by the newest row, so two equal amounts do not swap
  /// places from one rebuild to the next and make the list look unstable.
  int _compareForSort(Transaction a, Transaction b) {
    final byDate = b.date.compareTo(a.date);
    final byCreated = b.createdAt.compareTo(a.createdAt);
    switch (sort) {
      case TransactionSort.newest:
        return byDate != 0 ? byDate : byCreated;
      case TransactionSort.oldest:
        final byOldest = a.date.compareTo(b.date);
        return byOldest != 0 ? byOldest : a.createdAt.compareTo(b.createdAt);
      case TransactionSort.biggest:
        final byAmount = b.amount.compareTo(a.amount);
        return byAmount != 0 ? byAmount : (byDate != 0 ? byDate : byCreated);
      case TransactionSort.smallest:
        final byAmount = a.amount.compareTo(b.amount);
        return byAmount != 0 ? byAmount : (byDate != 0 ? byDate : byCreated);
    }
  }

  /// Whether [transaction] satisfies every criterion in play.
  ///
  /// Criteria are ANDed. A user who types a word and picks a category is
  /// asking for both, and offering either would be a filter they did not ask
  /// for.
  bool matches(Transaction transaction, {Currency fallback = Currency.rs}) {
    if (currency != null && transaction.currencyOr(fallback) != currency) {
      return false;
    }
    if (from != null && transaction.date.isBefore(dayOnly(from!))) return false;
    if (through != null && !transaction.date.isBefore(shiftDay(through!, 1))) {
      return false;
    }
    if (place != null && transaction.locationId != place) return false;
    if (journey != null &&
        (transaction is! Expense || transaction.journeyId != journey)) {
      return false;
    }
    final needle = text.trim().toLowerCase();
    if (needle.isNotEmpty && !_matchesText(transaction, needle)) {
      return false;
    }
    if (minAmount != null && transaction.amount < minAmount!) return false;
    if (maxAmount != null && transaction.amount > maxAmount!) return false;
    if (categories.isNotEmpty) {
      // Matched on the RESOLVED category id rather than the enum name. An
      // `other` row filed under a custom name has a different id from every
      // built-in category, so filtering on the enum would either drop those rows
      // or lump them in with a category the user never picked. The side is in
      // the key for the same reason: `other` names an expense bucket and an
      // income bucket that are not the same category.
      if (!categories.contains(categoryFilterKeyOf(transaction))) return false;
    }
    return true;
  }

  /// The free-text search, over every field the result row SHOWS.
  ///
  /// It used to check [Transaction.description] and nothing else, so typing a
  /// category name returned nothing while the list underneath plainly displayed
  /// that category on every matching row. The search was not broken, it was
  /// searching less than it was showing — and the user's evidence that it was
  /// broken was the row directly below the field.
  ///
  /// Fields searched are exactly the ones a result row displays: the
  /// description, the category AS LABELLED, the amount, and the date. Anything
  /// not displayed is not searched, because a hit the user cannot see is a
  /// result they cannot explain.
  bool _matchesText(Transaction transaction, String needle) {
    // The CATEGORY AS LABELLED, not the enum name. `effectiveCategoryName` is
    // what the row shows, and it differs from `category.name` for a custom
    // category and for a raw stored id, so searching the enum would miss the
    // exact word the user read off the screen.
    if (transaction.effectiveCategoryName.toLowerCase().contains(needle)) {
      return true;
    }
    if (transaction.description.toLowerCase().contains(needle)) return true;
    // An amount, so "450" finds the row showing Rs 450. Matched against the
    // digits of the amount rather than the formatted string, so it does not
    // depend on the currency symbol or on thousands separators.
    if (_digitsOnly(transaction.amount.toString()).contains(needle)) {
      if (needle.isNotEmpty && _isAllDigits(needle)) return true;
    }
    // The date as it is shown, and as digits, so both "4 oct" and "10/04"
    // reach the row.
    final formatted = DateFormat.yMMMd().format(transaction.date).toLowerCase();
    if (formatted.contains(needle)) return true;
    final iso = DateFormat('yyyy-MM-dd').format(transaction.date);
    if (iso.contains(needle)) return true;
    return false;
  }

  /// Digits only, so a formatted amount and a typed number compare alike.
  static String _digitsOnly(String value) =>
      value.replaceAll(RegExp(r'[^0-9]'), '');

  static bool _isAllDigits(String value) => RegExp(r'^[0-9]+$').hasMatch(value);

  TransactionSearchQuery copyWith({
    String? text,
    Currency? currency,
    DateTime? from,
    DateTime? through,
    String? place,
    String? journey,
    bool clearCurrency = false,
    bool clearFrom = false,
    bool clearThrough = false,
    bool clearPlace = false,
    bool clearJourney = false,
    double? minAmount,
    double? maxAmount,
    Set<String>? categories,
    TransactionSort? sort,
    bool clearMin = false,
    bool clearMax = false,
  }) {
    return TransactionSearchQuery(
      text: text ?? this.text,
      currency: clearCurrency ? null : currency ?? this.currency,
      from: clearFrom ? null : from ?? this.from,
      through: clearThrough ? null : through ?? this.through,
      place: clearPlace ? null : place ?? this.place,
      journey: clearJourney ? null : journey ?? this.journey,
      minAmount: clearMin ? null : (minAmount ?? this.minAmount),
      maxAmount: clearMax ? null : (maxAmount ?? this.maxAmount),
      categories: categories ?? this.categories,
      sort: sort ?? this.sort,
    );
  }

  TransactionSearchQuery cleared() => const TransactionSearchQuery(text: '');

  @override
  bool operator ==(Object other) =>
      other is TransactionSearchQuery &&
      other.text == text &&
      other.currency == currency &&
      other.from == from &&
      other.through == through &&
      other.place == place &&
      other.journey == journey &&
      other.minAmount == minAmount &&
      other.maxAmount == maxAmount &&
      setEquals(other.categories, categories) &&
      other.sort == sort;

  @override
  int get hashCode => Object.hash(
    text,
    minAmount,
    maxAmount,
    currency,
    from,
    through,
    place,
    journey,
    Object.hashAllUnordered(categories),
    sort,
  );
}

/// A category offered in the search's category filter.
///
/// Built from the registry rather than hardcoded, so a category added later
/// appears here without touching this file. [id] is the value stored in
/// [TransactionSearchQuery.categories], and it carries the SIDE: an expense
/// "Other" and an income "Other" are two options with two identities.
class SearchCategoryOption {
  const SearchCategoryOption({
    required this.categoryId,
    required this.label,
    required this.type,
  });

  /// The resolved category id a transaction's [CategoryMeta.id] reports, such as
  /// `food`, `custom:coffee`, or `other`.
  final String categoryId;

  /// What the chip says.
  final String label;

  /// Which half of the ledger the category belongs to.
  final TransactionType type;

  /// The side-aware identity the query stores.
  String get id => searchCategoryKey(type, categoryId);
}

/// The filter key for one side's category id.
///
/// The category id alone is NOT unique: both the expense and the income registry
/// hold an id called `other`. Prefixing the side keeps them apart, and the prefix
/// is parsed back by [searchCategoryLabel] for the criteria chips.
String searchCategoryKey(TransactionType type, String categoryId) =>
    '${type.name}:$categoryId';

/// The key a [transaction] is matched by in a category filter.
String categoryFilterKeyOf(Transaction transaction) =>
    searchCategoryKey(transaction.type, transaction.categoryMeta.id);

/// The category id inside a filter key, or the key itself when it is a bare id.
///
/// Tolerates a bare id so a query built before the side was part of the key — or
/// typed by a caller that only has the id — still resolves to a sensible label.
String searchCategoryIdOfKey(String key) {
  for (final type in TransactionType.values) {
    final prefix = '${type.name}:';
    if (key.startsWith(prefix) && key.length > prefix.length) {
      return key.substring(prefix.length);
    }
  }
  return key;
}

/// The label for a stored filter key, falling back to the id itself.
///
/// The options are the source of truth because a custom category follows a
/// rename and only the registry knows the current name.
String searchCategoryLabel(String key) {
  for (final option in searchCategoryOptions()) {
    if (option.id == key) return option.label;
  }
  final id = searchCategoryIdOfKey(key);
  return CategoryRegistry.metaById(id)?.name ?? id;
}

/// Every category a search can filter on: the user's expense categories, the
/// income categories, and every custom category they have added.
///
/// Built from the registry, not a hardcoded list, so a custom category appears
/// here the moment it exists. Grouped by side — all expenses, then all income —
/// and each side keeps the registry's order, with `other` last because it is the
/// bucket that leads somewhere else rather than naming a thing.
///
/// A LABEL USED ON BOTH SIDES is qualified with its side. The identity was
/// already side-aware, but two chips reading "Refund" with no way to tell which
/// half of the ledger each one filters is a UI that asks the user to guess.
List<SearchCategoryOption> searchCategoryOptions() {
  final options = <SearchCategoryOption>[];
  final seen = <String>{};

  void add(TransactionType type, String categoryId, String label) {
    if (!seen.add(searchCategoryKey(type, categoryId))) return;
    options.add(
      SearchCategoryOption(categoryId: categoryId, label: label, type: type),
    );
  }

  for (final meta in CategoryRegistry.metasOthersLast(
    CategoryRegistry.expenseCategories(),
  )) {
    add(TransactionType.expense, meta.id, meta.name);
  }

  // `customCategories` is keyed by every id a record has answered to, so the
  // same record can appear more than once after a rename. First one wins, and
  // first is the stable id.
  final custom = <String, CustomCategory>{};
  for (final category in CategoryRegistry.customCategories) {
    custom.putIfAbsent(category.id, () => category);
  }

  for (final category in custom.values) {
    if (category.kind == CategoryKind.expense) {
      add(TransactionType.expense, category.id, category.name);
    }
  }

  for (final meta in CategoryRegistry.metasOthersLast(
    CategoryRegistry.incomeCategories(),
  )) {
    add(TransactionType.income, meta.id, meta.name);
  }

  for (final category in custom.values) {
    if (category.kind == CategoryKind.income) {
      add(TransactionType.income, category.id, category.name);
    }
  }

  // A label used twice is qualified, so no two chips read the same and filter
  // different things. The side is enough for the ordinary collision (a custom
  // expense named after an income category); a collision WITHIN one side needs
  // the id as well, because "Other · Expense" twice would still be ambiguous.
  final labelUses = <String, int>{};
  final sideLabelUses = <String, int>{};
  for (final option in options) {
    final label = option.label.trim().toLowerCase();
    labelUses[label] = (labelUses[label] ?? 0) + 1;
    final sideLabel = '${option.type.name}:$label';
    sideLabelUses[sideLabel] = (sideLabelUses[sideLabel] ?? 0) + 1;
  }
  final result = <SearchCategoryOption>[];
  for (final option in options) {
    final label = option.label.trim().toLowerCase();
    if (labelUses[label]! == 1) {
      result.add(option);
      continue;
    }
    final sameSide = sideLabelUses['${option.type.name}:$label']! > 1;
    result.add(
      SearchCategoryOption(
        categoryId: option.categoryId,
        label: sameSide
            ? '${option.label}, ${option.type.label}, ${option.categoryId}'
            : '${option.label}, ${option.type.label}',
        type: option.type,
      ),
    );
  }
  return List.unmodifiable(result);
}

/// What the day picker means.
///
/// A SENTINEL, not null. `showModalBottomSheet` resolves to null both when the
/// user taps "Whole month" and when the sheet is swiped away, and the two are
/// not the same intention: one clears the day filter and one changes nothing at
/// all. Treating a dismiss as "clear the filter" means selecting a day and then
/// dismissing the sheet changes the view without being asked to, which is the
/// wrong result on a very common gesture.
enum DayPickResult {
  /// The sheet was swiped away, or the back button pressed. CHANGE NOTHING.
  dismissed,

  /// "Whole month": drop the day filter.
  wholeMonth,

  /// A specific day was tapped.
  day,
}

/// The picker's outcome, with the day when there is one.
///
/// Three states rather than a nullable date, because the information the caller
/// needs is not "is there a date" but "what did the user MEAN".
class DayPick {
  const DayPick._(this.result, this.day);

  const DayPick.dismissed() : this._(DayPickResult.dismissed, null);

  const DayPick.wholeMonth() : this._(DayPickResult.wholeMonth, null);

  const DayPick.day(DateTime value) : this._(DayPickResult.day, value);

  final DayPickResult result;

  /// Non-null only when [result] is [DayPickResult.day].
  final DateTime? day;

  bool get isDismissed => result == DayPickResult.dismissed;
}
