import '../utils/civil_calendar.dart';
import 'index.dart';

enum ReviewSpan { month, year }

class ReviewPeriod {
  const ReviewPeriod(this.span, this.window, this.calendar, this.name);

  factory ReviewPeriod.at(
    ReviewSpan span,
    DateTime anchor,
    CivilCalendar calendar,
    BudgetCalendar budgetCalendar,
  ) {
    final day = dayOnly(anchor.toLocal());
    final effectiveCalendar = CivilCalendar.supported(day)
        ? calendar
        : CivilCalendar.ad;
    if (span == ReviewSpan.year) {
      final year = effectiveCalendar.parts(day).year;
      return ReviewPeriod(
        span,
        (
          start: effectiveCalendar.date(year, 1),
          end: effectiveCalendar.date(year + 1, 1),
        ),
        effectiveCalendar,
        '$year ${effectiveCalendar.name.toUpperCase()}',
      );
    }
    final window = budgetCalendar.window(day);
    final natural = effectiveCalendar.window(window.start);
    final name = natural == window
        ? effectiveCalendar.title(window.start)
        : _dates(effectiveCalendar, window);
    return ReviewPeriod(span, window, effectiveCalendar, name);
  }

  final ReviewSpan span;
  final DateWindow window;
  final CivilCalendar calendar;
  final String name;

  String get dates => _dates(calendar, window);
  String get title =>
      span == ReviewSpan.month ? 'Monthly review' : 'Year in review';

  bool contains(DateTime date) => containsReviewDate(window, date);
}

CategoryMeta reviewCategory(Transaction transaction) => switch (transaction) {
  final Income income => income.categoryMeta,
  final Expense expense => expense.categoryMeta,
};

String _dates(CivilCalendar calendar, DateWindow window) =>
    '${calendar.format(window.start)} to ${calendar.format(shiftDay(window.end, -1))}';

bool containsReviewDate(DateWindow window, DateTime date) =>
    !date.isBefore(window.start) && date.isBefore(window.end);

/// Amount an original record contributes to a report value. This may be a
/// fraction of the receipt (a savings draw) or signed (a rollover/comparison).
class ReviewEvidence {
  const ReviewEvidence(
    this.label,
    this.minor, {
    this.date,
    this.transaction,
    this.note,
  });

  factory ReviewEvidence.receipt(Transaction transaction, int minor) =>
      ReviewEvidence(
        reviewCategory(transaction).name,
        minor,
        date: transaction.date,
        transaction: transaction,
      );

  final String label;
  final int minor;
  final DateTime? date;
  final Transaction? transaction;
  final String? note;

  ReviewEvidence inverted() => ReviewEvidence(
    label,
    -minor,
    date: date,
    transaction: transaction,
    note: note,
  );
}

class ReviewAmount {
  factory ReviewAmount(Iterable<ReviewEvidence> entries) {
    final records = List<ReviewEvidence>.unmodifiable(entries);
    return ReviewAmount._(
      records,
      records.fold(0, (total, entry) => total + entry.minor),
    );
  }

  const ReviewAmount._(this.records, this.minor);

  final List<ReviewEvidence> records;
  final int minor;

  ReviewAmount minus(ReviewAmount other) =>
      ReviewAmount([...records, ...other.records.map((row) => row.inverted())]);
}

class ReviewComparison {
  const ReviewComparison(
    this.name,
    this.current,
    this.previous, {
    this.months = const {},
  });

  final String name;
  final ReviewAmount current;
  final ReviewAmount previous;
  final Map<String, ReviewAmount> months;

  int get change => current.minor - previous.minor;
  ReviewAmount get difference => current.minus(previous);
}

class ReviewPaymentMethod {
  const ReviewPaymentMethod(this.method, this.income, this.spending);

  final PaymentMethod? method;
  final ReviewAmount income, spending;

  String get label => method?.label ?? 'Unspecified';
}

class ReviewAllocation {
  const ReviewAllocation({
    required this.name,
    required this.original,
    required this.target,
    required this.carried,
    required this.moved,
    required this.spent,
    required this.fundsLeft,
    this.released = false,
  });

  final String name;
  final bool released;
  final ReviewAmount original, target, carried, moved, spent, fundsLeft;

  ReviewAmount get targetChange => target.minus(original);
}

class ReviewLimit {
  const ReviewLimit(this.name, this.limit, this.spent);

  final String name;
  final ReviewAmount limit, spent;

  ReviewAmount get left => limit.minus(spent);
}

class ReviewMonth {
  const ReviewMonth(this.name, this.income, this.spending, this.saved);
  final String name;
  final ReviewAmount income, spending, saved;

  bool get hasTransactions =>
      income.records.isNotEmpty || spending.records.isNotEmpty;
  bool get hasEntries => hasTransactions || saved.records.isNotEmpty;
  int get net => income.minor - spending.minor;
  int get afterSavings => net - saved.minor;
  ReviewAmount get available => income.minus(spending).minus(saved);
}

class ReviewSavings {
  const ReviewSavings(this.name, this.balance, this.target);

  final String name;
  final ReviewAmount balance;
  final ReviewAmount? target;
}

class ReviewJourneyMeasure {
  const ReviewJourneyMeasure(this.journey, this.metres, this.time);

  final Journey journey;
  final double metres;
  final Duration time;
}

class ReviewJourneyCount {
  const ReviewJourneyCount(this.name, this.count);

  final String name;
  final int count;
}

class ReviewTravel {
  const ReviewTravel({
    required this.journeys,
    required this.recorded,
    required this.places,
    required this.routes,
  });

  final List<Journey> journeys;
  final List<ReviewJourneyMeasure> recorded;
  final List<ReviewJourneyCount> places, routes;

  double get metres => recorded.fold(0, (n, trip) => n + trip.metres);
  Duration get time => recorded.fold(Duration.zero, (n, trip) => n + trip.time);
}

class MoneyReview {
  const MoneyReview({
    required this.period,
    required this.currency,
    required this.previousPeriod,
    required this.ledger,
    required this.income,
    required this.spending,
    required this.previousIncome,
    required this.previousSpending,
    required this.sources,
    required this.paymentMethods,
    required this.groups,
    required this.categories,
    required this.allocations,
    required this.categoryLimits,
    required this.savedIncome,
    required this.manualSavings,
    required this.previousSavedMinor,
    required this.protectedUsed,
    required this.savings,
    required this.contributions,
    required this.withdrawals,
    required this.investmentIncome,
    required this.months,
    required this.largestPurchases,
    this.travel,
  });

  final ReviewPeriod period, previousPeriod;
  final int previousSavedMinor;
  final Currency currency;
  final List<Transaction> ledger;
  final ReviewAmount income, spending, previousIncome, previousSpending;
  final List<ReviewComparison> sources, groups, categories;
  final List<ReviewPaymentMethod> paymentMethods;
  final List<ReviewAllocation> allocations;
  final List<ReviewLimit> categoryLimits;
  final ReviewAmount savedIncome,
      manualSavings,
      protectedUsed,
      contributions,
      withdrawals,
      investmentIncome;
  final List<ReviewSavings> savings;
  final List<ReviewMonth> months;
  final List<Expense> largestPurchases;
  final ReviewTravel? travel;

  ReviewAmount get net => income.minus(spending);
  ReviewAmount get savingsChange => ReviewAmount([
    ...savedIncome.records,
    ...manualSavings.records,
    for (final e in protectedUsed.records) e.inverted(),
  ]);
  ReviewAmount get afterSavings => net.minus(savingsChange);
  ReviewAmount get carriedIn =>
      ReviewAmount(allocations.expand((row) => row.carried.records));
  ReviewAmount get carriedOut =>
      ReviewAmount(allocations.expand((row) => row.fundsLeft.records));

  bool get hasMonthlySavings => months.any((m) => m.saved.minor != 0);

  ReviewMonth? get bestMonth => highestMonth(includeSavings: true);
  ReviewMonth? highestMonth({required bool includeSavings}) => months
      .where((m) => includeSavings ? m.hasEntries : m.hasTransactions)
      .fold<ReviewMonth?>(
        null,
        (best, current) =>
            best == null ||
                (includeSavings
                    ? current.afterSavings > best.afterSavings
                    : current.net > best.net)
            ? current
            : best,
      );

  ReviewMonth? get mostExpensiveMonth => months
      .where((m) => m.spending.records.isNotEmpty)
      .fold<ReviewMonth?>(
        null,
        (highest, current) =>
            highest == null || current.spending.minor > highest.spending.minor
            ? current
            : highest,
      );

  ReviewComparison? get largestSpendingChange => categories
      .where((c) => c.change != 0)
      .fold<ReviewComparison?>(
        null,
        (largest, current) =>
            largest == null || current.change.abs() > largest.change.abs()
            ? current
            : largest,
      );
}
