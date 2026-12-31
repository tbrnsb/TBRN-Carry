import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/review.dart';
import 'package:daily_companion/services/review_builder.dart';
import 'package:daily_companion/services/review_notes.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Expense expense(
  String id,
  DateTime date,
  int minor, {
  Currency unit = Currency.rs,
  ExpenseCover? cover,
  bool deleted = false,
  bool archived = false,
}) => Expense(
  id: id,
  date: date,
  amount: 0,
  amountInMinorUnits: minor,
  currency: unit,
  category: ExpenseCategory.food,
  description: id,
  cover: cover,
  deletedAt: deleted ? date : null,
  archivedAt: archived ? date : null,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('salary with partial protection, edits and reversals survives JSON', () {
    final jan = DateTime(2026);
    final feb = DateTime(2026, 2);
    final date = DateTime(2026, 1, 8);
    final plan = MoneyPlan(Currency.rs);
    final income = Income(
      amount: 80000,
      category: 'salary',
      description: 'Salary',
      purpose: IncomePurpose.savings,
      savedMinor: 1000000,
      date: date,
    );
    final salary = Income.fromJson(income.toJson());
    expect(salary.savingsAmount, 1000000);
    expect(salary.copyWith(description: 'Pay').savingsAmount, 1000000);
    expect(salary.copyWith(purpose: IncomePurpose.later).savingsAmount, 0);
    expect(
      Income.fromJson(income.toJson()..remove('savedMinor')).savingsAmount,
      8000000,
    );
    expect(() => income.copyWith(amount: 9999), throwsFormatException);
    expect(
      () => Income.fromJson(income.toJson()..['savedMinor'] = -1),
      throwsFormatException,
    );
    final rows = <Transaction>[salary];
    MoneyReview report(DateTime d) => buildMoneyReview(
      period: ReviewPeriod.at(
        ReviewSpan.month,
        d,
        CivilCalendar.ad,
        BudgetCalendar(),
      ),
      budgetCalendar: BudgetCalendar(),
      legacyCurrency: Currency.rs,
      plan: MoneyPlan.read(plan.toJson()),
      personalLedger: rows,
      now: d,
    );
    void check(int expected) {
      final r = report(date);
      expect(r.afterSavings.minor, expected);
      expect(
        r.savingsChange.minor,
        plan.savedDuring((start: jan, end: feb), rows, Currency.rs),
      );
      expect(MoneySnapshot(plan, rows, date).everyday, expected);
    }

    check(7000000);
    expect(report(date).income.minor, 8000000);
    expect(report(date).savedIncome.minor, 1000000);
    expect(report(date).savings.single.balance.minor, 1000000);
    plan.adjustSavings(savingsPot, 12345, date);
    check(6987655);
    plan.adjustSavings(savingsPot, -2345, date);
    check(6990000);
    rows.add(
      expense(
        'partly protected',
        date,
        40000,
        cover: const ExpenseCover(CoverSource.savings, 30000, savingsPot, 5000),
      ),
    );
    check(6975000);
    rows.add(expense('dollars', date, 900, unit: Currency.usd));
    rows.add(salary.withArchivedAt(date));
    rows.add(salary.withDeletedAt(date));
    check(6975000);
    expect(report(feb).afterSavings.minor, 0);
    plan.adjustSavings(savingsPot, -20000, feb);
    expect(report(feb).afterSavings.minor, 20000);
    final year = buildMoneyReview(
      period: ReviewPeriod.at(
        ReviewSpan.year,
        date,
        CivilCalendar.ad,
        BudgetCalendar(),
      ),
      budgetCalendar: BudgetCalendar(),
      legacyCurrency: Currency.rs,
      plan: plan,
      personalLedger: rows,
      now: feb,
    );
    expect(year.months.first.available.minor, 6975000);
    expect(year.months.last.afterSavings, 20000);
    expect(year.months.last.hasEntries, isTrue);
    expect(year.months.last.hasTransactions, isFalse);
    expect(
      year.months.fold<int>(0, (n, m) => n + m.afterSavings),
      year.afterSavings.minor,
    );
    expect(report(jan).afterSavings.minor, 6975000);
    expect(
      MoneySnapshot(MoneyPlan.read(plan.toJson()), rows, jan).everyday,
      6975000,
    );
  });

  test(
    'reviews merge standalone and unplanned spending by ID, not group name',
    () {
      final jan = DateTime(2026);
      final feb = DateTime(2026, 2);
      final plan = MoneyPlan(Currency.rs)
        ..groups[MoneyPlan.standaloneGroup] = 'Ungrouped'
        ..assign('food', MoneyPlan.standaloneGroup, jan)
        ..groups['user-group'] = 'Ungrouped'
        ..assign('gear', 'user-group', jan);
      final ledger = [
        expense('lunch', jan, 900),
        expense('breakfast', feb, 550),
        expense('bus', feb, 150).copyWith(category: ExpenseCategory.travel),
        expense('helmet', feb, 1000).copyWith(category: ExpenseCategory.gear),
      ];
      for (final span in [ReviewSpan.month, ReviewSpan.year]) {
        final review = buildMoneyReview(
          period: ReviewPeriod.at(
            span,
            feb,
            CivilCalendar.ad,
            BudgetCalendar(),
          ),
          budgetCalendar: BudgetCalendar(),
          legacyCurrency: Currency.rs,
          plan: MoneyPlan.read(plan.toJson()),
          personalLedger: ledger,
          now: feb,
        );
        expect(review.groups, hasLength(2));
        final personal = review.groups.singleWhere(
          (g) => g.name == 'Ungrouped',
        );
        final loose = review.groups.singleWhere(
          (g) => g.name == 'Ungrouped spending',
        );
        expect(personal.current.minor, 1000);
        expect(loose.current.minor, span == ReviewSpan.month ? 700 : 1600);
        expect(loose.previous.minor, span == ReviewSpan.month ? 900 : 0);
        expect(
          loose.current.minor + personal.current.minor,
          review.spending.minor,
        );
      }
    },
  );

  test('group money moves once, carries over and splits to the last cent', () {
    final start = DateTime(2026);
    final next = DateTime(2026, 2);
    final plan = MoneyPlan(Currency.rs)..groups['home'] = 'Home';
    final rows = <Transaction>[
      Income(
        amount: 80000,
        description: 'Salary',
        category: 'salary',
        purpose: IncomePurpose.savings,
        savedMinor: 1000000,
        date: start,
      ),
    ];
    MoneySnapshot at(DateTime day) =>
        MoneySnapshot(MoneyPlan.read(plan.toJson()), rows, day);
    plan.changeGroup('home', start, 1200000);
    expect(at(start).free, 5800000);
    expect(at(start).groupFunds['home'], 1200000);
    plan.fundCategory('food', 'home', start, 500000);
    expect(at(start).free, 5800000);
    expect(at(start).groupFunds['home'], 700000);
    rows.add(expense('groceries', start, 50000));
    expect(at(start).categories['food']!.left, 450000);
    expect(at(start).free, 5800000);
    expect(at(start).purchases.single.description, 'groceries');
    expect(at(next).groupFunds['home'], 700000);
    expect(at(next).categories['food']!.carried, 450000);
    expect(at(next).extraCost({'food': 800000}), 100000);
    expect(at(next).allocationCost({'food': 800000}), (
      unallocated: 100000,
      groups: 700000,
    ));
    plan.apply(next, {'food': 800000});
    expect(at(next).free, 5700000);
    expect(at(next).categories['food']!.left, 1250000);
    expect(at(start).free, 5800000);
    expect(() => plan.changeGroup('home', next, -1), throwsStateError);
    expect(() => plan.removeEmptyGroup('home', next), throwsStateError);
    final split = splitGroupFunds(10001, ['food', 'housing', 'utilities']);
    expect(split.values, [3334, 3334, 3333]);
    expect(splitGroupFunds(1200000, []), isEmpty);
    rows.removeLast();
    expect(at(next).categories['food']!.left, 1300000);
    expect(at(next).everyday, 7000000);
  });

  test('removal and re-enrollment preserve closed periods, not old funds', () {
    final jan = DateTime(2026);
    final feb = DateTime(2026, 2);
    final march = DateTime(2026, 3);
    final plan = MoneyPlan(Currency.rs)
      ..groups['living'] = 'Living'
      ..assign('food', 'living', jan);
    plan.month(jan)
      ..setTarget('food', 100000)
      ..setTarget('food', 90000)
      ..move('food', 5000);
    plan.removeCategory('food', effectiveMonth: feb);
    plan.assign('food', 'living', march);
    plan.month(march).setTarget('food', 20000);
    final restored = MoneyPlan.read(plan.toJson());
    final calendar = BudgetCalendar();
    final receipt = expense('lunch', DateTime(2026, 1, 8), 60000);
    MoneyReview review(DateTime date, {bool include = true}) =>
        buildMoneyReview(
          period: ReviewPeriod.at(
            ReviewSpan.month,
            date,
            CivilCalendar.ad,
            calendar,
          ),
          budgetCalendar: calendar,
          legacyCurrency: Currency.rs,
          plan: restored,
          personalLedger: [if (include) receipt],
          now: march,
        );
    final old = review(jan).allocations.single;
    expect(old.original.minor, 100000);
    expect(old.target.minor, 90000);
    expect(old.spent.minor, 60000);
    expect(old.moved.minor, 5000);
    expect(old.fundsLeft.minor, 35000);
    expect(
      review(jan, include: false).allocations.single.fundsLeft.minor,
      95000,
    );
    expect(review(feb).allocations, isEmpty);
    expect(review(march).allocations.single.fundsLeft.minor, 20000);
    expect(
      MoneySnapshot(restored, [receipt], march).categories['food']!.left,
      20000,
    );
  });

  test('retiring this month releases its balance even after re-enrolment', () {
    final jan = DateTime(2026);
    final plan = MoneyPlan(Currency.rs)
      ..groups['living'] = 'Living'
      ..assign('food', 'living', jan);
    plan.month(jan).setTarget('food', 100000);
    plan.removeCategory('food', effectiveMonth: jan);
    final calendar = BudgetCalendar();
    for (final rejoin in [false, true]) {
      if (rejoin) plan.assign('food', 'living', DateTime(2026, 2));
      final review = buildMoneyReview(
        period: ReviewPeriod.at(
          ReviewSpan.month,
          jan,
          CivilCalendar.ad,
          calendar,
        ),
        budgetCalendar: calendar,
        legacyCurrency: Currency.rs,
        plan: MoneyPlan.read(plan.toJson()),
        personalLedger: [expense('food', jan, 40000)],
        now: jan,
      );
      final row = review.allocations.single;
      expect(row.released, isTrue);
      expect(row.original.minor, 100000);
      expect(row.spent.minor, 40000);
      expect(review.carriedOut.minor, 0);
      expect(review.spending.minor, 40000);
    }
  });
  test('BS bridge window preserves ledger boundaries and plan evidence', () {
    final change = DateTime(2026, 4, 1);
    final newYear = DateTime(2026, 4, 14);
    final now = DateTime(2026, 4, 10);
    final budget = BudgetCalendar({change: CivilCalendar.bs});
    final day = ReviewPeriod.at(
      ReviewSpan.month,
      now,
      CivilCalendar.bs,
      budget,
    );
    expect(day.window, (start: change, end: newYear));
    expect(
      day.dates,
      matches(r'^Chaitra [0-9]+, 2082 BS to Chaitra [0-9]+, 2082 BS$'),
    );

    final march = DateTime(2026, 3, 1);
    final plan = MoneyPlan(Currency.rs)
      ..groups['living'] = 'Living'
      ..assign('food', 'living', march);
    plan.month(march).setTarget('food', 5000);
    plan.month(change)
      ..setTarget('food', 6000)
      ..setTarget('food', 7000)
      ..move('food', 1000);
    plan.principal.addAll([
      PrincipalEntry(change, 1000, PaymentMethod.cash, 'Contribution note'),
      PrincipalEntry(
        DateTime(2026, 4, 3),
        -400,
        PaymentMethod.cash,
        'Withdrawal note',
      ),
    ]);
    final ledger = [
      Income(
        id: 'salary',
        amount: 250,
        date: change,
        description: 'Salary',
        category: 'salary',
        purpose: IncomePurpose.savings,
      ),
      expense('prior', march, 4000),
      expense(
        'inside',
        change,
        12000,
        cover: const ExpenseCover(CoverSource.savings, 1000, savingsPot, 200),
      ),
      expense('next', newYear, 100000),
      expense('deleted', change, 100000, deleted: true),
      expense('archived', change, 100000, archived: true),
      expense('foreign', change, 100000, unit: Currency.usd),
    ];
    final result = buildMoneyReview(
      period: day,
      budgetCalendar: budget,
      legacyCurrency: Currency.rs,
      plan: plan,
      personalLedger: ledger,
      now: now,
      categoryBudgets: const [
        Budget(label: 'food', limit: 100),
        Budget(label: allCategoriesKey, limit: 150),
      ],
    );

    expect(result.income.minor, 25000);
    expect(result.spending.minor, 12000);
    expect(result.net.minor, 13000);
    expect(result.previousSpending.minor, 4000);
    expect(result.categories.single.change, 8000);
    expect(
      result.categories.single.difference.records.map((row) => row.minor),
      [12000, -4000],
    );
    expect(result.groups.single.name, 'Living');
    expect(result.protectedUsed.minor, 800);
    expect(result.protectedUsed.records.single.transaction?.id, 'inside');
    expect(result.contributions.minor, 1000);
    expect(result.withdrawals.minor, 400);
    expect(result.categoryLimits.first.left.minor, -2000);
    final total = result.categoryLimits.last;
    expect(total.name, 'All categories');
    expect(total.spent.minor, result.spending.minor);
    expect(total.left.minor, 3000);
    expect(total.spent.records.single.transaction?.id, 'inside');

    final allocation = result.allocations.single;
    expect(allocation.original.minor, 6000);
    expect(allocation.targetChange.minor, 1000);
    expect(allocation.moved.minor, 2000);
    expect(allocation.carried.minor, 1000);
    expect(allocation.fundsLeft.minor, -2000);
    expect(
      allocation.fundsLeft.records.map((row) => row.transaction?.id),
      containsAll(['prior', 'inside']),
    );
  });

  test('annual BS dates separate years and count recorded track segments', () {
    final budget = BudgetCalendar();
    final now = DateTime(2027, 7, 3);
    final anchor = DateTime(2026, 6, 7);
    final period = ReviewPeriod.at(
      ReviewSpan.year,
      anchor,
      CivilCalendar.bs,
      budget,
    );
    expect(period.name, '2083 BS');
    expect(period.window.start, DateTime(2026, 4, 14));

    final start = period.window.start.add(const Duration(hours: 8));
    DateTime at(int minute) => start.add(Duration(minutes: minute));
    final trip = Journey(
      id: 'recorded',
      origin: 'Ostervale',
      destination: 'Brindlecombe',
      startTime: start,
      endTime: at(60),
      completed: true,
      stops: [
        JourneyStop(
          id: 'stop1',
          journeyId: 'recorded',
          role: JourneyStopRole.origin,
          name: 'Ostervale',
          order: 0,
        ),
        JourneyStop(
          id: 'stop2',
          journeyId: 'recorded',
          role: JourneyStopRole.destination,
          name: 'Brindlecombe',
          arrivedAt: at(40),
          order: 1,
        ),
      ],
    );
    final unrecorded = Journey(
      id: 'no-track',
      origin: 'Ostervale',
      destination: 'Brindlecombe',
      startTime: DateTime(2026, 6, 8, 8),
      endTime: DateTime(2026, 6, 8, 9),
      completed: true,
    );
    final track = JourneyTrack(
      journeyId: trip.id,
      updatedAt: at(60),
      points: [
        TrackPoint(latitude: 27.70, longitude: 85.30, at: at(0)),
        TrackPoint(latitude: 27.71, longitude: 85.30, at: at(5)),
        TrackPoint(latitude: 28.70, longitude: 85.30, at: at(40)),
        TrackPoint(latitude: 28.71, longitude: 85.30, at: at(47)),
      ],
      gaps: [TrackGap(fromAt: at(5), toAt: at(40))],
    );
    final result = buildMoneyReview(
      period: period,
      budgetCalendar: budget,
      legacyCurrency: Currency.rs,
      plan: MoneyPlan(Currency.rs),
      personalLedger: [
        expense(
          'last',
          period.window.start.subtract(const Duration(seconds: 1)),
          4500,
        ),
        expense('new-year', period.window.start, 2000),
        expense('june', DateTime(2026, 6, 7), 3000),
        expense('next-year', period.window.end, 12000),
      ],
      now: now,
      journeys: [
        trip,
        unrecorded,
        Journey(id: 'draft', startTime: start, isDraft: true),
        Journey(id: 'upcoming', startTime: DateTime(2027, 8, 1)),
      ],
      trackFor: (id) => id == trip.id ? track : null,
    );

    expect(result.spending.minor, 5000);
    expect(result.previousSpending.minor, 4500);
    expect(result.months, hasLength(12));
    expect(result.mostExpensiveMonth?.spending.minor, 3000);
    expect(result.bestMonth?.spending.minor, 2000);
    final travel = result.travel!;
    expect(travel.journeys.map((j) => j.id), ['no-track', 'recorded']);
    expect(travel.recorded, hasLength(1));
    expect(travel.metres, closeTo(2224, 4));
    expect(travel.time, const Duration(minutes: 12));
    expect(travel.places.single.name, 'Brindlecombe');
    expect(travel.routes.single.count, 2);
  });

  test(
    'a review note stays local to the underlying period and currency',
    () async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime(2026, 4, 22);
      final budget = BudgetCalendar();
      final ad = ReviewPeriod.at(
        ReviewSpan.month,
        now,
        CivilCalendar.ad,
        budget,
      );
      final bs = ReviewPeriod.at(
        ReviewSpan.month,
        now,
        CivilCalendar.bs,
        budget,
      );
      await ReviewNotes.write(ad, Currency.rs, '  Plan a second trip. ');
      expect(await ReviewNotes.read(bs, Currency.rs), 'Plan a second trip.');
      expect(await ReviewNotes.read(ad, Currency.usd), isEmpty);
      await ReviewNotes.write(bs, Currency.rs, '  ');
      expect(await ReviewNotes.read(ad, Currency.rs), isEmpty);
    },
  );
}
