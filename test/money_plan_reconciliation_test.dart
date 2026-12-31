import 'dart:math' as math;

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/review.dart';
import 'package:daily_companion/services/review_builder.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

MoneyReview _review(
  MoneyPlan plan,
  List<Transaction> ledger,
  DateTime when, {
  ReviewSpan span = ReviewSpan.month,
}) => buildMoneyReview(
  period: ReviewPeriod.at(span, when, CivilCalendar.ad, BudgetCalendar()),
  budgetCalendar: BudgetCalendar(),
  legacyCurrency: Currency.rs,
  plan: plan,
  personalLedger: ledger,
  now: when,
);

Income _salary(DateTime date, int save) => Income(
  id: 'pay-${date.month}',
  amount: 80000,
  date: date,
  description: 'Salary',
  category: 'salary',
  purpose: IncomePurpose.savings,
  savedMinor: save,
);

Expense _purchase(DateTime date, int cost, {int fromSavings = 0}) => Expense(
  id: 'purchase-${date.month}-${date.day}',
  amount: 0,
  amountInMinorUnits: cost,
  date: date,
  category: ExpenseCategory.food,
  description: 'Groceries',
  cover: fromSavings == 0
      ? null
      : ExpenseCover(CoverSource.savings, fromSavings, savingsPot),
);

void main() {
  test('a missing salary cannot release phantom cash from a different pot', () {
    final jan = DateTime(2026);
    final feb = DateTime(2026, 2);
    final mar = DateTime(2026, 3);
    final plan = MoneyPlan(Currency.rs)
      ..pots['bike'] = const SavingPot('Bicycle', base: 120000)
      ..adjustSavings(savingsPot, -70000, feb)
      ..adjustSavings('bike', -10000, mar);
    final salary = _salary(jan, 100000);
    final ledger = <Transaction>[
      salary.withDeletedAt(mar),
      _purchase(feb, 100000, fromSavings: 30000),
    ];
    final febReport = _review(plan, ledger, feb);
    expect(febReport.afterSavings.minor, -100000);
    expect(febReport.protectedUsed.minor, 0);
    expect(febReport.manualSavings.minor, 0);
    expect(febReport.savings.last.balance.minor, 120000);
    expect(MoneySnapshot(plan, ledger, feb).potDeficit, 100000);
    ledger[0] = salary.copyWith(savedMinor: 80000);
    expect(_review(plan, ledger, feb).afterSavings.minor, -20000);
    expect(_review(plan, ledger, mar).previousSavedMinor, -80000);
    ledger[0] = salary;
    expect(_review(plan, ledger, feb).afterSavings.minor, 0);
    expect(_review(plan, ledger, mar).previousSavedMinor, -100000);
    expect(_review(plan, ledger, mar).afterSavings.minor, 10000);
    expect(MoneySnapshot(plan, ledger, mar).potDeficit, 0);
  });

  test(
    'a later deposit repairs a deficit before increasing protected cash',
    () {
      final jan = DateTime(2026);
      final feb = DateTime(2026, 2);
      final plan = MoneyPlan(Currency.rs);
      final rows = <Transaction>[
        _salary(feb, 50000),
        _purchase(jan, 25000, fromSavings: 25000),
      ];
      expect(_review(plan, rows, jan).protectedUsed.minor, 0);
      expect(_review(plan, rows, feb).savingsChange.minor, 25000);
      final year = _review(plan, rows, feb, span: ReviewSpan.year);
      expect(year.months.first.afterSavings, -25000);
      expect(year.months.last.afterSavings, 7975000);
      expect(year.afterSavings.minor, 7950000);
      expect(year.afterSavings.minor, MoneySnapshot(plan, rows, feb).everyday);
    },
  );

  test('a year of backdated payments reconciles down to one paisa', () {
    final random = math.Random(8901);
    final plan = MoneyPlan(Currency.rs)
      ..groups['home'] = 'Household'
      ..pots['repairs'] = const SavingPot('Repairs');
    final rows = <Transaction>[];
    final expected = <int>[];
    var cash = 0, savings = 0, repairs = 0;
    for (var month = 1; month <= 12; month++) {
      DateTime on(int day) => DateTime(2026, month, day);
      final salary = _salary(on(1), 50000 + random.nextInt(100000));
      final missing = month % 4 == 1;
      rows.add(missing ? salary.withArchivedAt(on(28)) : salary);
      if (!missing) {
        cash += 8000000;
        savings += salary.savedMinor!;
      }
      plan.changeGroup('home', on(1), 600000);
      plan.fundCategory('food', 'home', on(1), 500000);
      for (var day = 2; day <= 28; day++) {
        final cost = 100 + random.nextInt(30000);
        final draw = day.isEven ? random.nextInt(cost) : 0;
        final purchase = _purchase(on(day), cost, fromSavings: draw);
        final deleted = day % 7 == 0;
        rows.add(deleted ? purchase.withDeletedAt(on(28)) : purchase);
        if (!deleted) {
          cash -= cost;
          savings -= draw;
        }
      }
      final delta = month.isEven ? -15000 : 35000;
      plan.adjustSavings('repairs', delta, on(10));
      repairs += delta;
      expected.add(cash - repairs - math.max<int>(0, savings));
    }
    // Storage order and a restart cannot affect the answer.
    rows.shuffle(random);
    final restored = MoneyPlan.read(plan.toJson());
    final year = _review(
      restored,
      rows,
      DateTime(2026, 12),
      span: ReviewSpan.year,
    );
    expect(year.months, hasLength(12));
    var previous = 0, lastSaved = 0;
    for (var i = 0; i < 12; i++) {
      final date = DateTime(2026, i + 1);
      final snapshot = MoneySnapshot(restored, rows, date);
      final monthly = _review(restored, rows, date);
      expect(snapshot.everyday, expected[i]);
      expect(snapshot.groupHeld('home') + snapshot.free, expected[i]);
      expect(monthly.afterSavings.minor, expected[i] - previous);
      expect(monthly.previousSavedMinor, lastSaved);
      expect(year.months[i].afterSavings, expected[i] - previous);
      expect(
        monthly.allocations.single.fundsLeft.minor,
        snapshot.categories['food']!.left,
      );
      lastSaved = monthly.savingsChange.minor;
      previous = expected[i];
    }
    expect(year.afterSavings.minor, expected.last);
  });

  test(
    'earlier payments and their funding produce the saved preset balances',
    () {
      final date = DateTime(2026);
      final rows = <Transaction>[
        _salary(date, 100000),
        _purchase(date, 12500, fromSavings: 3000),
        _purchase(DateTime(2026, 1, 2), 5000).copyWith(
          cover: const ExpenseCover(CoverSource.category, 3500, 'travel', 1000),
        ),
        _purchase(
          DateTime(2026, 1, 3),
          6000,
        ).copyWith(cover: const ExpenseCover(CoverSource.unallocated, 6000)),
        _purchase(DateTime(2026, 1, 4), 9000).copyWith(currency: Currency.usd),
        _purchase(DateTime(2026, 1, 5), 8000).copyWith(deletedAt: date),
        _purchase(DateTime(2026, 1, 6), 7000).copyWith(archivedAt: date),
        _purchase(DateTime(2025, 12, 31), 20000),
        _purchase(DateTime(2026, 2), 30000),
      ];
      final plan = MoneyPlan(Currency.rs);
      final before = MoneySnapshot(plan, rows, date);
      expect(before.unplannedSpent('food'), 11000);
      expect(before.unplannedSpent('travel'), 2500);
      const split = {'food': 10000, 'travel': 4000};
      final cost = before.newGroupCost(16000, split);
      expect(cost.undivided, 2000);
      expect(cost.requiredCash, 3500);
      expect(cost.alreadySpent, 12500);
      expect(cost.overspent, 1000);
      plan.groups['home'] = 'Home';
      plan.changeGroup('home', date, 16000);
      for (final e in split.entries) {
        plan.fundCategory(e.key, 'home', date, e.value);
      }
      final after = MoneySnapshot(plan, rows, date);
      expect(after.groupHeld('home'), cost.requiredCash);
      expect(after.free, before.free - cost.requiredCash);
      expect(after.categories['food']!.left, -1000);
      expect(after.categoryDeficit, cost.overspent);
      expect(after.categories['travel']!.left, 1500);
      expect(after.groupFunds['home'], cost.undivided);
      expect(after.maxCategoryTopUp('food', 'home'), after.free + 3000);
    },
  );
  test('a multi-category preview predicts the exact change in free cash', () {
    final random = math.Random(1194);
    for (var run = 0; run < 100; run++) {
      final start = DateTime(2026);
      final plan = MoneyPlan(Currency.rs)
        ..groups['home'] = 'Home'
        ..groups['personal'] = 'Personal'
        ..changeGroup('home', start, random.nextInt(800000))
        ..changeGroup('personal', start, random.nextInt(200000));
      final rows = [
        _salary(start, 1000000),
        _purchase(DateTime(2026, 1, 4), random.nextInt(300000)),
      ];
      final proposed = <String, int>{};
      for (final id in ['food', 'housing', 'travel']) {
        final group = id == 'travel' ? 'personal' : 'home';
        plan.fundCategory(id, group, start, random.nextInt(250000));
        proposed[id] = random.nextInt(350000);
      }
      final before = MoneySnapshot(plan, rows, start);
      final cost = before.allocationCost(proposed);
      for (final entry in proposed.entries) {
        plan.setAllocation(entry.key, start, entry.value);
      }
      final after = MoneySnapshot(plan, rows, start);
      expect(after.everyday, before.everyday);
      expect(after.free, before.free - cost.unallocated);
      int held(MoneySnapshot s) => s.groupFunds.values.fold(0, (a, b) => a + b);
      expect(held(after), held(before) - cost.groups);
    }
  });
}
