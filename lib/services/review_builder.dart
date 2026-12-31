import '../models/index.dart';
import '../models/money_plan.dart';
import '../models/payment_purpose.dart';
import '../models/review.dart';
import '../utils/civil_calendar.dart';

/// The caller supplies the wide personal ledger. This keeps the membership
/// rule for shared-trip expenses in TransactionProvider.
MoneyReview buildMoneyReview({
  required ReviewPeriod period,
  required BudgetCalendar budgetCalendar,
  required Currency legacyCurrency,
  required MoneyPlan plan,
  required Iterable<Transaction> personalLedger,
  required DateTime now,
  Iterable<Budget> categoryBudgets = const [],
  Iterable<Journey> journeys = const [],
  JourneyTrack? Function(String)? trackFor,
}) {
  final previous = ReviewPeriod.at(
    period.span,
    shiftDay(period.window.start, -1),
    period.calendar,
    budgetCalendar,
  );
  final data =
      personalLedger
          .where(
            (t) =>
                !t.isDeleted &&
                !t.isArchived &&
                t.currencyOr(legacyCurrency) == plan.currency,
          )
          .toList()
        ..sort((a, b) {
          final byDate = b.date.compareTo(a.date);
          return byDate == 0 ? a.id.compareTo(b.id) : byDate;
        });
  final current = _ReviewSlice(data.where((t) => period.contains(t.date)));
  final prior = _ReviewSlice(data.where((t) => previous.contains(t.date)));
  final start = period.window.start;
  final end = period.window.end;
  final historicExpenses = data.whereType<Expense>().where(
    (expense) => expense.date.isBefore(end),
  );
  final periods = plan.months.entries.where((entry) => entry.key.isBefore(end));
  final monthly = period.span == ReviewSpan.month;
  final retired = {
    for (final entry in periods)
      if (!entry.key.isBefore(start)) ...entry.value.retired.keys,
  };
  final previousAllocations = {
    if (monthly)
      for (final past in plan.pastAllocations)
        if (!start.isBefore(past.start) && start.isBefore(past.end))
          past.id: past,
  };
  final contributions = <ReviewEvidence>[];
  final withdrawals = <ReviewEvidence>[];
  for (final entry in plan.principal.where((p) => period.contains(p.date))) {
    final addition = entry.amount > 0;
    (addition ? contributions : withdrawals).add(
      ReviewEvidence(
        addition ? 'Investment contribution' : 'Investment withdrawal',
        entry.amount.abs(),
        date: entry.date,
        note: entry.note,
      ),
    );
  }
  // Keep undated legacy balances, but exclude manual changes from a
  // later budget period when this report is opened against an older cutoff.
  final currentPlanEnd = budgetCalendar.window(now).end;
  final savingsByPot = <String, List<ReviewEvidence>>{
    for (final entry in plan.manualBalancesBefore(currentPlanEnd).entries)
      entry.key: [
        if (entry.value != 0) ReviewEvidence('Net manual changes', entry.value),
      ],
  };
  for (final entry in data.where((t) => t.date.isBefore(currentPlanEnd))) {
    if (entry is Income) {
      final pot = switch (entry.purpose) {
        IncomePurpose.savings => savingsPot,
        IncomePurpose.investing => investmentPot,
        _ => null,
      };
      savingsByPot[pot]?.add(
        ReviewEvidence.receipt(
          entry,
          pot == savingsPot ? entry.savingsAmount : entry.amountInMinorUnits,
        ),
      );
    } else if (entry is Expense) {
      final cover = entry.cover;
      if (cover != null && cover.source == CoverSource.savings) {
        savingsByPot[cover.from]?.add(
          ReviewEvidence.receipt(entry, -cover.draw),
        );
      }
    }
  }
  final movements = plan
      .savingsMovements(period.window, data, legacyCurrency)
      .toList(growable: false);
  final savedIncome = ReviewAmount([
    for (final move in movements)
      if (move.receipt case final Income income)
        ReviewEvidence.receipt(income, move.amount),
  ]);
  final manualSavings = ReviewAmount([
    for (final move in movements)
      if (move.receipt == null)
        ReviewEvidence(
          move.amount > 0 ? 'Added to savings' : 'Released from savings',
          move.amount,
          date: move.date,
          note: plan.pots[move.pot]?.name,
        ),
  ]);
  final protectedUsed = ReviewAmount([
    for (final move in movements)
      if (move.receipt case final Expense expense)
        ReviewEvidence.receipt(expense, -move.amount),
  ]);
  final monthSlices = <ReviewMonth>[];
  final spendingByMonth = <String, Map<String, _ReviewBucket>>{};
  if (!monthly) {
    final year = period.calendar.parts(start).year;
    final savingsByMonth = <int, List<ReviewEvidence>>{};
    for (final record in [
      ...savedIncome.records,
      ...manualSavings.records,
      for (final draw in protectedUsed.records) draw.inverted(),
    ]) {
      final month = period.calendar.parts(record.date!.toLocal()).month;
      (savingsByMonth[month] ??= []).add(record);
    }
    final rowsByMonth = <int, List<Transaction>>{};
    for (final transaction in current.ledger) {
      final month = period.calendar.parts(transaction.date.toLocal()).month;
      rowsByMonth.putIfAbsent(month, () => []).add(transaction);
    }
    final nowMonth = period.calendar.window(now).start;
    for (var month = 1; month <= 12; month++) {
      final monthStart = period.calendar.date(year, month);
      final rows = rowsByMonth[month] ?? const <Transaction>[];
      final moves = savingsByMonth[month] ?? const <ReviewEvidence>[];
      if (rows.isEmpty && moves.isEmpty && monthStart.isAfter(nowMonth)) {
        continue;
      }
      final slice = _ReviewSlice(rows);
      final name = period.calendar.title(monthStart);
      monthSlices.add(
        ReviewMonth(name, slice.income, slice.spending, ReviewAmount(moves)),
      );
      spendingByMonth[name] = slice.categoryTotals;
    }
  }

  final paymentRows = <PaymentMethod?, List<Transaction>>{};
  if (!monthly) {
    for (final receipt in current.ledger) {
      paymentRows.putIfAbsent(receipt.paymentMethod, () => []).add(receipt);
    }
  }

  return MoneyReview(
    period: period,
    previousPeriod: previous,
    currency: plan.currency,
    ledger: current.ledger,
    income: current.income,
    spending: current.spending,
    previousIncome: prior.income,
    previousSavedMinor: plan.savedDuring(previous.window, data, legacyCurrency),
    previousSpending: prior.spending,
    sources: _compare(current.incomeTotals, prior.incomeTotals),
    paymentMethods: [
      for (final method in [...PaymentMethod.values, null])
        if (paymentRows[method] case final rows?)
          ReviewPaymentMethod(
            method,
            _amount(rows.where((row) => row.isIncome)),
            _amount(rows.where((row) => row.isExpense)),
          ),
    ],
    categories: _compare(
      current.categoryTotals,
      prior.categoryTotals,
      spendingByMonth,
    ),
    groups: _compare(_groups(current, plan), _groups(prior, plan)),
    allocations: monthly
        ? [
            for (final category in {
              ...plan.membership.keys,
              ...previousAllocations.keys,
              ...retired,
            })
              if (previousAllocations.containsKey(category) ||
                  retired.contains(category) ||
                  (plan.enrolled[category]?.isBefore(end) ?? false))
                _allocation(
                  category,
                  previousAllocations[category]?.start ??
                      (retired.contains(category)
                          ? start
                          : plan.enrolled[category]),
                  retired.contains(category) &&
                      !previousAllocations.containsKey(category) &&
                      !(plan.enrolled[category]?.isBefore(end) ?? false),
                  period.window,
                  historicExpenses,
                  previousAllocations[category]?.months.entries.where(
                        (entry) => entry.key.isBefore(end),
                      ) ??
                      periods,
                ),
          ]
        : const [],
    categoryLimits: [
      if (monthly && period.contains(now) && legacyCurrency == plan.currency)
        for (final budget in categoryBudgets)
          if (!budget.isJourneyLevel && budget.period == BudgetPeriod.month)
            if (budget.limit case final double limit)
              ReviewLimit(
                isAllCategories(budget.label)
                    ? 'All categories'
                    : _categoryName(budget.label),
                ReviewAmount([
                  ReviewEvidence(
                    'Current monthly limit',
                    plan.currency.toMinorUnits(limit),
                  ),
                ]),
                isAllCategories(budget.label)
                    ? current.spending
                    : ReviewAmount(
                        current.categoryTotals[budget.label]?.records ??
                            const [],
                      ),
              ),
    ],
    savedIncome: savedIncome,
    manualSavings: manualSavings,
    protectedUsed: protectedUsed,
    savings: [
      for (final entry in plan.pots.entries)
        if (entry.key != investmentPot)
          ReviewSavings(
            entry.value.name,
            ReviewAmount(savingsByPot[entry.key] ?? const []),
            entry.value.target == null
                ? null
                : ReviewAmount([
                    ReviewEvidence('Current goal target', entry.value.target!),
                  ]),
          ),
    ],
    contributions: ReviewAmount(contributions),
    withdrawals: ReviewAmount(withdrawals),
    investmentIncome: _amount(
      current.ledger.whereType<Income>().where(
        (t) => t.category == 'investment',
      ),
    ),
    months: monthSlices,
    largestPurchases:
        ([...current.ledger.whereType<Expense>()]..sort((a, b) {
              final byAmount = b.amountInMinorUnits.compareTo(
                a.amountInMinorUnits,
              );
              if (byAmount != 0) return byAmount;
              final byDate = b.date.compareTo(a.date);
              return byDate == 0 ? a.id.compareTo(b.id) : byDate;
            }))
            .take(5)
            .toList(growable: false),
    travel: monthly ? null : _travel(period, now, journeys, trackFor),
  );
}

String _categoryName(String id) => CategoryRegistry.metaById(id)?.name ?? id;

ReviewAmount _amount(Iterable<Transaction> rows) => ReviewAmount(
  rows.map((t) => ReviewEvidence.receipt(t, t.amountInMinorUnits)),
);

typedef _ReviewBucket = ({String name, List<ReviewEvidence> records});

class _ReviewSlice {
  _ReviewSlice(Iterable<Transaction> rows) : ledger = List.unmodifiable(rows) {
    for (final row in ledger) {
      final meta = reviewCategory(row);
      final groups = row.isExpense ? categoryTotals : incomeTotals;
      groups
          .putIfAbsent(meta.id, () => (name: meta.name, records: []))
          .records
          .add(ReviewEvidence.receipt(row, row.amountInMinorUnits));
    }
  }

  final List<Transaction> ledger;
  final categoryTotals = <String, _ReviewBucket>{};
  final incomeTotals = <String, _ReviewBucket>{};

  ReviewAmount get income =>
      ReviewAmount(incomeTotals.values.expand((x) => x.records));
  ReviewAmount get spending =>
      ReviewAmount(categoryTotals.values.expand((x) => x.records));
}

Map<String, _ReviewBucket> _groups(_ReviewSlice slice, MoneyPlan plan) {
  final groups = <String, _ReviewBucket>{};
  for (final entry in slice.categoryTotals.entries) {
    final group = plan.membership[entry.key];
    final name = group == MoneyPlan.standaloneGroup ? null : plan.groups[group];
    final bucket = groups.putIfAbsent(
      name == null ? '' : group!,
      () => (name: name ?? 'Ungrouped spending', records: []),
    );
    bucket.records.addAll(entry.value.records);
  }
  return groups;
}

List<ReviewComparison> _compare(
  Map<String, _ReviewBucket> current,
  Map<String, _ReviewBucket> previous, [
  Map<String, Map<String, _ReviewBucket>> months = const {},
]) =>
    [
      for (final id in {...current.keys, ...previous.keys})
        ReviewComparison(
          current[id]?.name ?? previous[id]!.name,
          ReviewAmount(current[id]?.records ?? const []),
          ReviewAmount(previous[id]?.records ?? const []),
          months: {
            for (final month in months.entries)
              if (month.value[id] case final bucket?)
                month.key: ReviewAmount(bucket.records),
          },
        ),
    ]..sort((a, b) {
      final byAmount = b.current.minor.compareTo(a.current.minor);
      return byAmount == 0 ? a.name.compareTo(b.name) : byAmount;
    });

ReviewAllocation _allocation(
  String category,
  DateTime? from,
  bool released,
  DateWindow window,
  Iterable<Expense> expenses,
  Iterable<MapEntry<DateTime, PlanMonth>> periods,
) {
  final name = _categoryName(category);

  final original = <ReviewEvidence>[];
  final target = <ReviewEvidence>[];
  final carried = <ReviewEvidence>[];
  final moved = <ReviewEvidence>[];
  final spent = <ReviewEvidence>[];
  for (final entry in periods) {
    final date = entry.key;
    final row = entry.value;
    final current = !date.isBefore(window.start);
    final initial = row.original[category] ?? row.retired[category];
    final replacement = row.targets[category];
    final transfer = row.transfers[category];
    if (current && initial != null) {
      original.add(ReviewEvidence('Original target', initial, date: date));
    }
    if (replacement != null) {
      (current ? target : carried).add(
        ReviewEvidence('Plan target', replacement, date: date),
      );
    }
    if (transfer != null && transfer != 0) {
      (current ? moved : carried).add(
        ReviewEvidence('Allocation transfers (net)', transfer, date: date),
      );
    }
  }
  if (from != null) {
    for (final expense in expenses) {
      if (expense.date.isBefore(from)) continue;
      final current = !expense.date.isBefore(window.start);
      final cover = expense.cover;
      if (expense.categoryMeta.id == category) {
        (current ? spent : carried).add(
          ReviewEvidence.receipt(
            expense,
            current ? expense.amountInMinorUnits : -expense.amountInMinorUnits,
          ),
        );
        if (cover != null) {
          (current ? moved : carried).add(
            ReviewEvidence.receipt(expense, cover.minor),
          );
        }
      }
      if (cover != null &&
          cover.source == CoverSource.category &&
          cover.from == category) {
        (current ? moved : carried).add(
          ReviewEvidence.receipt(expense, -cover.draw),
        );
      }
    }
  }
  final available = ReviewAmount([...carried, ...target, ...moved]);

  return ReviewAllocation(
    name: name,
    original: ReviewAmount(original),
    target: ReviewAmount(target),
    carried: ReviewAmount(carried),
    moved: ReviewAmount(moved),
    spent: ReviewAmount(spent),
    released: released,
    fundsLeft: released
        ? ReviewAmount(const [])
        : available.minus(ReviewAmount(spent)),
  );
}

ReviewTravel _travel(
  ReviewPeriod period,
  DateTime now,
  Iterable<Journey> journeys,
  JourneyTrack? Function(String)? trackFor,
) {
  final taken = <Journey>[];
  final measurements = <ReviewJourneyMeasure>[];
  final places = <String, ReviewJourneyCount>{};
  final routes = <String, ReviewJourneyCount>{};
  for (final journey in journeys) {
    if (journey.isDraft || journey.startTime.isAfter(now)) continue;

    if (period.contains(journey.startTime)) {
      taken.add(journey);
      final from = journey.origin.trim();
      final to = journey.destination.trim();
      if (journey.completed &&
          _isPlace(from) &&
          _isPlace(to) &&
          _placeKey(from) != _placeKey(to)) {
        _increment(
          routes,
          '${_placeKey(from)}\u0000${_placeKey(to)}',
          '$from to $to',
        );
      }
    }

    for (final stop in journey.displayRouteStops) {
      if (stop.role == JourneyStopRole.origin) continue;
      final arrived = stop.arrivedAt;
      final name = stop.name.trim();
      if (arrived == null ||
          !period.contains(arrived) ||
          arrived.isAfter(now) ||
          (journey.endTime?.isBefore(arrived) ?? false) ||
          !_isPlace(name)) {
        continue;
      }
      _increment(places, stop.locationId ?? _placeKey(name), name);
    }

    final track = trackFor?.call(journey.id);
    if (track == null) continue;
    var duration = Duration.zero;
    bool inPeriod(TrackPoint point) =>
        period.contains(point.at) &&
        !point.at.isAfter(now) &&
        !point.at.isBefore(journey.startTime) &&
        !(journey.endTime?.isBefore(point.at) ?? false);
    DateTime? first, last;
    for (final segment in track.segments()) {
      final visible = segment.where(inPeriod).toList();
      if (visible.length < 2) continue;
      final from = visible.first.at;
      final to = visible.last.at;
      first ??= from;
      last = to;
      duration += to.difference(from);
    }
    if (first != null && last != null) {
      final metres = track.distanceMetersBetween(first, last);
      if (metres != null) {
        measurements.add(ReviewJourneyMeasure(journey, metres, duration));
      }
    }
  }
  return ReviewTravel(
    journeys: taken..sort((a, b) => b.startTime.compareTo(a.startTime)),
    recorded: measurements
      ..sort((a, b) => b.journey.startTime.compareTo(a.journey.startTime)),
    places: _rank(places),
    routes: _rank(routes),
  );
}

bool _isPlace(String name) =>
    name.isNotEmpty &&
    !const {'start', 'destination'}.contains(_placeKey(name));

String _placeKey(String name) =>
    name.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

void _increment(
  Map<String, ReviewJourneyCount> counts,
  String key,
  String name,
) {
  final old = counts[key];
  counts[key] = ReviewJourneyCount(old?.name ?? name, (old?.count ?? 0) + 1);
}

List<ReviewJourneyCount> _rank(Map<String, ReviewJourneyCount> counts) =>
    counts.values.toList()..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount == 0 ? a.name.compareTo(b.name) : byCount;
    });
