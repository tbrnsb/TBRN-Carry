import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/review.dart';
import 'package:daily_companion/services/review_builder.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';

const _unit = Currency.rs;

Expense _expense(
  String name,
  DateTime date,
  int minor, {
  ExpenseCategory category = ExpenseCategory.food,
  PaymentMethod? method,
  Currency unit = _unit,
  ExpenseCover? cover,
  DateTime? archivedAt,
  DateTime? deletedAt,
}) => Expense(
  id: name,
  description: name,
  date: date,
  amount: unit.fromMinorUnits(minor),
  amountInMinorUnits: minor,
  currency: unit,
  category: category,
  paymentMethod: method,
  cover: cover,
  archivedAt: archivedAt,
  deletedAt: deletedAt,
);

Income _income(
  String name,
  DateTime date,
  int minor, {
  String category = 'salary',
  PaymentMethod? method = PaymentMethod.online,
  IncomePurpose purpose = IncomePurpose.later,
}) => Income(
  id: name,
  description: name,
  date: date,
  amount: _unit.fromMinorUnits(minor),
  amountInMinorUnits: minor,
  currency: _unit,
  category: category,
  paymentMethod: method,
  purpose: purpose,
);

void main() {
  test('a full year reconciles the review, payment methods and money plan', () {
    final today = DateTime(2026, 12, 30);
    final start = DateTime(2026);
    final budgetCalendar = BudgetCalendar();
    final plan = MoneyPlan(_unit)
      ..groups['living'] = 'Living'
      ..assign('food', 'living', start)
      ..assign('housing', 'living', start)
      ..pots[savingsPot] = SavingPot(
        'Laptop and repairs',
        target: 4500000,
        deadline: DateTime(2027, 3, 15),
      );
    final ledger = <Transaction>[];
    for (var month = 1; month <= 12; month++) {
      DateTime date(int day) => DateTime(2026, month, day);
      plan.month(date(1))
        ..setTarget('food', 250000)
        ..setTarget('housing', 650000);
      ledger.addAll([
        _income('Salary $month', date(1), 2000000),
        _income(
          'Set aside $month',
          date(5),
          month == 1 ? 1000000 : 100000,
          purpose: IncomePurpose.savings,
        ),
        _expense(
          'Rent $month',
          date(2),
          650000,
          category: ExpenseCategory.housing,
          method: PaymentMethod.online,
        ),
        _expense(
          'Groceries $month',
          date(10),
          210050 + 200 * month,
          method: PaymentMethod.cash,
        ),
        _expense(
          'Bus fares $month',
          date(15),
          75000 + 1000 * month,
          category: ExpenseCategory.travel,
          method: PaymentMethod.cash,
        ),
        if (month % 3 == 0)
          _income(
            'Repair work $month',
            date(22),
            320025,
            category: 'freelance',
            method: PaymentMethod.cash,
          ),
      ]);
      if (month % 3 == 0) {
        plan.principal.add(
          PrincipalEntry(date(24), 200000, PaymentMethod.online, 'Index fund'),
        );
      }
    }
    final laptop = _expense(
      'Laptop',
      DateTime(2026, 12, 27),
      4250050,
      category: ExpenseCategory.gear,
      method: PaymentMethod.online,
      cover: const ExpenseCover(CoverSource.savings, 150000, savingsPot),
    );
    ledger.addAll([
      laptop,
      _income(
        'Fund dividend',
        DateTime(2026, 10, 23),
        20075,
        category: 'investment',
      ),
      _expense('Older receipt', DateTime(2026, 7, 16), 27500),
      _expense(
        'Archived laptop',
        DateTime(2026, 11, 10),
        6800000,
        archivedAt: today,
      ),
      _expense(
        'Voided duplicate',
        DateTime(2026, 11, 12),
        6800000,
        deletedAt: today,
      ),
      _expense(
        'Travel book in yen',
        DateTime(2026, 5, 17),
        2300,
        unit: Currency.jpy,
      ),
      _expense('Prior year', DateTime(2025, 12, 31, 23, 59), 60000),
      _expense('Next year', DateTime(2027, 1, 1), 90000),
    ]);
    plan.principal.add(
      PrincipalEntry(today, -75000, PaymentMethod.online, 'Part sold'),
    );

    final restored = MoneyPlan.read(plan.toJson());
    final period = ReviewPeriod.at(
      ReviewSpan.year,
      today,
      CivilCalendar.ad,
      budgetCalendar,
    );
    final result = buildMoneyReview(
      period: period,
      budgetCalendar: budgetCalendar,
      legacyCurrency: _unit,
      plan: restored,
      personalLedger: ledger,
      now: today,
    );

    expect(result.months, hasLength(12));
    expect(result.income.minor, 27400175);
    expect(result.spending.minor, 15591750);
    expect(result.net.minor, 11808425);
    expect(result.previousSpending.minor, 60000);
    expect(result.categoryLimits, isEmpty);
    expect(result.savedIncome.minor, 2100000);
    expect(result.protectedUsed.minor, 150000);
    expect(result.protectedUsed.records.single.transaction, laptop);
    expect(result.savings.single.balance.minor, 1950000);
    expect(result.contributions.minor, 800000);
    expect(result.withdrawals.minor, 75000);
    expect(result.investmentIncome.minor, 20075);
    expect(result.mostExpensiveMonth?.name, 'December 2026');
    expect(result.largestPurchases.first, laptop);

    final methods = {
      for (final method in result.paymentMethods) method.method: method,
    };
    expect(methods[PaymentMethod.online]?.income.minor, 26120075);
    expect(methods[PaymentMethod.online]?.spending.minor, 12050050);
    expect(methods[PaymentMethod.cash]?.income.minor, 1280100);
    expect(methods[PaymentMethod.cash]?.spending.minor, 3514200);
    expect(
      methods[null]?.spending.records.single.transaction?.id,
      'Older receipt',
    );
    for (final row in result.paymentMethods) {
      for (final receipt in [...row.income.records, ...row.spending.records]) {
        expect(receipt.transaction?.paymentMethod, row.method);
      }
    }

    final beforeNextYear = ledger.where((entry) => !entry.date.isBefore(start));
    final snapshot = MoneySnapshot(restored, beforeNextYear, today);
    expect(snapshot.total, result.net.minor);
    expect(snapshot.principal, 725000);
    expect(snapshot.protected, 1950000);
    expect(snapshot.everyday, result.net.minor - 725000 - 1950000);
  });
}
