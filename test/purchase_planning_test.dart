import 'dart:convert';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/purchase_planning.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  final store = StorageService();
  final today = DateTime(2026, 12, 22);
  final start = DateTime(2026, 12);
  Income pay(double amount, {IncomePurpose purpose = IncomePurpose.later}) =>
      Income(
        amount: amount,
        description: 'Pay',
        category: 'salary',
        date: today,
        purpose: purpose,
      );
  Schedule bill(
    int minor, {
    String category = 'food',
    DateTime? from,
    Currency unit = Currency.rs,
    bool payday = false,
  }) => Schedule(
    name: 'Bill',
    first: from ?? today,
    minor: minor,
    currency: unit,
    categoryId: category,
    payday: payday,
  );
  setUpAll(initTestStorage);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.clear();
  });
  tearDown(() => BudgetCalendar.current = BudgetCalendar());
  test('headphones show Rs. 300 needed without spending savings', () {
    final snapshot = MoneySnapshot(MoneyPlan(Currency.rs), [
      pay(6200),
      pay(10000, purpose: IncomePurpose.savings),
    ], today);
    final f = SpendingForecast(snapshot, [
      bill(200000),
      bill(600, payday: true),
      bill(500, unit: Currency.usd),
    ], today);
    expect(f.days, 10);
    expect(f.perDay, 42000);
    expect(f.after(450000), 170000);
    expect(f.needed(450000), 30000);
    expect(snapshot.protected, 1000000);
    expect(snapshot.spent, 0);
  });
  test('a category quote cannot spend cash needed for bills elsewhere', () {
    final p = MoneyPlan(Currency.rs)
      ..groups['home'] = 'Home'
      ..fundCategory('food', 'home', start, 500000);
    final snapshot = MoneySnapshot(p, [pay(6200)], today);
    final forecast = SpendingForecast(snapshot, [
      bill(200000, category: 'housing'),
    ], today);
    expect(forecast.funds['food'], 420000);
    expect(forecast.flexible, 0);
    expect(snapshot.categories['food']!.left, 500000);
    expect(
      SpendingForecast(snapshot, [
        bill(700000, category: 'housing'),
      ], today).funds['food'],
      0,
    );
  });
  test('reserve matching money once across several bills, never use another category', () {
    final p = MoneyPlan(Currency.rs);
    p.groups['home'] = 'Home';
    p.assign('food', 'home', start);
    p.assign('travel', 'home', start);
    p.apply(start, {'food': 150000, 'travel': 100000});
    final s = MoneySnapshot(p, [pay(6200)], today);
    final f = SpendingForecast(s, [bill(120000), bill(80000)], today);
    expect(f.bills, 200000);
    expect(f.reserved, 150000);
    expect(f.flexible, 320000);
    expect(f.perDay, 32000);
    expect(f.funds['food'], 0);
    expect(f.funds['travel'], 100000);
    expect(f.needed(420000), 0);
    expect(f.needed(420001), 1);
  });
  test('a changed price or donor can displace bill money, explicit savings can protect it', () {
    final p = MoneyPlan(Currency.rs);
    p.groups['home'] = 'Home';
    p.assign('food', 'home', start);
    p.apply(start, {'food': 200000});
    SpendingForecast forecast([ExpenseCover? cover, double cost = 0]) =>
        SpendingForecast(
          MoneySnapshot(p, [
            pay(6200),
            pay(1000, purpose: IncomePurpose.savings),
            if (cost > 0)
              Expense(
                amount: cost,
                category: ExpenseCategory.travel,
                description: 'Taxi',
                date: today,
                cover: cover,
              ),
          ], today),
          [bill(200000)],
          today,
        );
    final before = forecast();
    expect(before.displacedBy(forecast(null, 4200)), 0);
    expect(before.displacedBy(forecast(null, 4500)), 30000);
    expect(
      before.displacedBy(
        forecast(const ExpenseCover(CoverSource.category, 30000, 'food'), 4500),
      ),
      30000,
    );
    expect(
      before.displacedBy(
        forecast(
          const ExpenseCover(CoverSource.savings, 30000, savingsPot),
          4500,
        ),
      ),
      0,
    );
  });
  test('legacy trip budgets pin their original currency and protect it until removed', () async {
    SharedPreferences.setMockInitialValues({
      'currency': 1,
      'budget_limit_trip:lake': 900000,
    });
    final trip = Journey(
      id: 'lake',
      origin: 'Home',
      destination: 'Lake',
      startTime: today,
    );
    await store.addJourney(trip);
    final budgets = BudgetProvider();
    addTearDown(budgets.dispose);
    await budgets.load();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('currency_name', 'NPR');
    await budgets.load();
    expect(
      budgets.tripCurrency('lake', BudgetPeriod.month, Currency.rs),
      Currency.usd,
    );
    expect(await store.canRelabelTo(Currency.rs), isFalse);
    expect(await store.canRelabelTo(Currency.usd), isTrue);
    await store.deleteJourney('lake');
    expect(await store.canRelabelTo(Currency.rs), isTrue);
    await store.addJourney(trip);
    await budgets.clearLimit(scope: 'lake', label: 'lake');
    expect(await store.canRelabelTo(Currency.rs), isTrue);
  });
  test(
    'receipt written before cleanup consumes its idea exactly once on recovery',
    () async {
      final ledger = TransactionProvider();
      addTearDown(ledger.dispose);
      await ledger.initialize();
      const idea = PurchaseIdea('a', 'Tickets', 1100);
      const other = PurchaseIdea('b', 'Dinner', 1500);
      await ledger.editPlan(ledger.money(), (p) {
        p.ideas[idea.id] = idea;
        p.ideas[other.id] = other;
        p.showDaily = true;
      }, planningOnly: true);
      expect(await store.canRelabelTo(Currency.usd), isTrue);
      Expense receipt(PurchaseIdea i) => Expense(
        id: i.receiptId,
        currency: Currency.rs,
        amount: i.minor / 100,
        description: i.name,
        category: ExpenseCategory.other,
      );
      await store.addTransaction(receipt(idea));
      await store.recoverPurchases();
      await store.recoverPurchases();
      expect(ledger.planFor(Currency.rs).ideas.keys, ['b']);
      expect(await ledger.addTransaction(receipt(idea)), isFalse);
      expect(await ledger.addTransaction(receipt(other)), isTrue);
      expect(await ledger.addTransaction(receipt(other)), isFalse);
      expect(ledger.planFor(Currency.rs).ideas, isEmpty);
    },
  );
  test('overdue, paid, skipped, postponed and calendar cutoffs', () {
    final overdue = bill(10000, from: DateTime(2026, 11, 30));
    final paid = bill(3000)
        .update(changes: {0: const OccurrenceChange(payment: 'receipt')});
    final skipped = bill(4000)
        .update(changes: {0: const OccurrenceChange(skipped: true)});
    final later = bill(5000)
        .update(changes: {0: OccurrenceChange(due: DateTime(2027))});
    final s = MoneySnapshot(MoneyPlan(Currency.rs), [pay(50)], today);
    final f = SpendingForecast(s, [
      overdue,
      paid,
      skipped,
      later,
      bill(9000, from: DateTime(2027)),
    ], today);
    expect(f.bills, 20000);
    expect(f.perDay, 0);
    final last = DateTime(2026, 12, 31);
    expect(SpendingForecast(s, [], last).days, 1);
    BudgetCalendar.current = BudgetCalendar().plan(today, CivilCalendar.bs);
    final b = MoneySnapshot(MoneyPlan(Currency.rs), [], DateTime(2027));
    expect(
      SpendingForecast(b, [
        bill(1200, from: b.window.end),
      ], DateTime(2027)).bills,
      0,
    );
  });
  test(
    'optional planning survives backup without activating purchase prompts',
    () async {
      final ledger = TransactionProvider();
      addTearDown(ledger.dispose);
      await ledger.initialize();
      const idea = PurchaseIdea('abc', 'Headphones', 450000);
      await ledger.editPlan(
        ledger.money(at: today),
        (p) {
          p.ideas[idea.id] = idea;
          p.showDaily = true;
        },
        now: today,
        planningOnly: true,
      );
      final data = jsonDecode(
        jsonEncode(await store.exportBackup()),
      ) as Map<String, dynamic>;
      await store.clear();
      await store.importBackup(data);
      expect(ledger.money(at: today).active, isFalse);
      expect(ledger.planFor(Currency.rs).ideas.values.single.minor, 450000);
      expect(ledger.planFor(Currency.usd).ideas, isEmpty);
      expect(ledger.planFor(Currency.rs).showDaily, isTrue);
      data['boxes']['money_plans']['NPR']['ideas']['abc']['minor'] = -1;
      await expectLater(store.importBackup(data), throwsFormatException);
      expect(ledger.planFor(Currency.rs).ideas, hasLength(1));
    },
  );
  test('repeat drafts retain the purchase and currency without trip, GPS, funding or old time', () {
    final old = Expense(
      amount: 72.30,
      category: ExpenseCategory.travel,
      description: 'Taxi',
      currency: Currency.usd,
      date: start,
      journeyId: 'trip',
      journeyStopId: 'stop',
      paidByParticipantId: 'friend',
      latitude: 42,
      longitude: 12,
      locationCapturedAt: start,
      locationId: 'cafe',
      cover: const ExpenseCover(CoverSource.savings, 100, savingsPot),
      paymentMethod: PaymentMethod.online,
    );
    final fresh = repeatDraft(old, today) as Expense;
    expect(fresh.id, isNot(old.id));
    expect(fresh.date, today);
    expect(fresh.amountInMinorUnits, 7230);
    expect(fresh.currency, Currency.usd);
    expect(fresh.paymentMethod, PaymentMethod.online);
    expect(fresh.locationId, 'cafe');
    expect([
      fresh.journeyId,
      fresh.journeyStopId,
      fresh.paidByParticipantId,
      fresh.latitude,
      fresh.longitude,
      fresh.locationCapturedAt,
      fresh.cover,
    ], everyElement(isNull));
    expect(
      (repeatDraft(
        pay(300, purpose: IncomePurpose.savings),
        today,
      ) as Income).purpose,
      IncomePurpose.later,
    );
  });
  test('only one day remains in the annual budget on 31 December', () {
    final pace = TripPace.calculate(
      today: DateTime(2026, 12, 31),
      start: DateTime(2026, 12, 30),
      end: DateTime(2027, 1, 3),
      period: BudgetPeriod.year,
      limit: 100000,
      spent: 20000,
    );
    expect(pace.days, 1);
    expect(pace.remaining, 80000);
    expect(pace.perDay, pace.remaining);
  });
  test('trip pace includes both ends and respects the budget period', () {
    final pace = TripPace.calculate(
      today: today,
      start: DateTime(2026, 12, 24),
      end: DateTime(2027, 1, 5),
      period: BudgetPeriod.month,
      limit: 50000,
      spent: 10000,
    );
    expect(pace.days, 8);
    expect(pace.perDay, 5000);
    expect(
      TripPace.calculate(
        today: today,
        start: start,
        end: today,
        period: BudgetPeriod.week,
        limit: 10000,
        spent: 11500,
      ).remaining,
      -1500,
    );
    expect(
      TripPace.calculate(
        today: today,
        start: start,
        end: shiftDay(today, -1),
        period: BudgetPeriod.month,
        limit: 10000,
        spent: 5000,
      ).days,
      0,
    );
  });
  test('combined search spans years and includes the last day, excluding guests and archives', () async {
    final ledger = TransactionProvider();
    addTearDown(ledger.dispose);
    await ledger.initialize();
    final row = Expense(
      amount: 20,
      description: 'Train',
      category: ExpenseCategory.travel,
      currency: Currency.usd,
      date: DateTime(2025, 12, 31, 23, 59),
      locationId: 'station',
      journeyId: 'trip',
    );
    await ledger.addTransaction(row);
    await ledger.addTransaction(pay(150));
    await ledger.addTransaction(
      Expense(
        amount: 20,
        description: 'Train',
        category: ExpenseCategory.travel,
        currency: Currency.usd,
        date: row.date,
        locationId: 'station',
        journeyId: 'trip',
        paidByParticipantId: 'guest',
      ),
    );
    await ledger.loadTransactionsForMonth(2026, 12);
    final q = TransactionSearchQuery(
      text: 'train',
      currency: Currency.usd,
      from: DateTime(2025),
      through: DateTime(2025, 12, 31),
      place: 'station',
      journey: 'trip',
      categories: const {'expense:travel'},
    );
    expect(ledger.historyResults(q).single.id, row.id);
    expect(ledger.historyResults(q.copyWith(currency: Currency.rs)), isEmpty);
    expect(ledger.historyResults(q.copyWith(place: 'other')), isEmpty);
    expect(ledger.historyResults(q.copyWith(journey: 'other')), isEmpty);
    expect(
      ledger.historyResults(q.copyWith(through: DateTime(2025, 12, 30))),
      isEmpty,
    );
    await ledger.archiveTransaction(row.id);
    expect(ledger.historyResults(q), isEmpty);
  });
}
