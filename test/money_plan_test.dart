import 'dart:convert';

import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/services/planning_reminders.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = StorageService();
  final now = DateTime(2026, 12, 19);
  final start = DateTime(2026, 12);
  late TransactionProvider ledger;
  MoneySnapshot current() => ledger.money(at: now);
  Future<void> edit(void Function(MoneyPlan) change) =>
      ledger.editPlan(current(), change, now: now);
  Future<void> deposit(
    double amount, {
    IncomePurpose purpose = IncomePurpose.later,
    Currency currency = Currency.rs,
  }) async {
    expect(
      await ledger.addTransaction(
        Income(
          amount: amount,
          category: 'salary',
          description: 'Pay',
          purpose: purpose,
          date: now,
          currency: currency,
        ),
      ),
      true,
    );
  }

  Future<void> salary() async {
    await deposit(20000);
    await deposit(10000, purpose: IncomePurpose.savings);
    await edit((p) {
      p.groups['living'] = 'Living';
      p.groups['travel'] = 'Transport';
      p.assign('food', 'living', start);
      p.assign('travel', 'travel', start);
      p.apply(start, {'food': 1500000, 'travel': 300000});
    });
  }

  Expense expense(double amount, {ExpenseCover? cover, DateTime? date}) =>
      Expense(
        amount: amount,
        category: ExpenseCategory.travel,
        description: 'Bus',
        date: date ?? now,
        cover: cover,
      );
  setUpAll(initTestStorage);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.clear();
    ledger = TransactionProvider();
    await ledger.initialize();
  });
  tearDown(() {
    ledger.dispose();
    BudgetCalendar.current = BudgetCalendar();
  });
  test(
    'a funded group and partial savings survive a complete backup and restore',
    () async {
      final income = Income(
        amount: 80000,
        category: 'salary',
        description: 'Salary',
        purpose: IncomePurpose.savings,
        savedMinor: 1000000,
        date: now,
      );
      expect(await ledger.addTransaction(income), isTrue);
      await edit((p) {
        p.groups['home'] = 'Home';
        p.changeGroup('home', start, 1200000);
        p.fundCategory('food', 'home', start, 500000);
        p.adjustSavings(savingsPot, 25000, now);
      });
      final data = jsonDecode(
        jsonEncode(await store.exportBackup()),
      ) as Map<String, dynamic>;
      await store.clear();
      await store.importBackup(data);
      await ledger.initialize();
      expect(current().protected, 1025000);
      expect(current().free, 5775000);
      expect(current().groupFunds['home'], 700000);
      expect(current().categories['food']!.left, 500000);
      expect(
        current().plan.savedDuring(
          current().window,
          ledger.allLiveMyLedgerTransactions(),
          Currency.rs,
        ),
        1025000,
      );
      await expectLater(
        edit((p) => p.changeGroup('home', start, 5775001)),
        throwsStateError,
      );
      expect(current().free, 5775000);
      await ledger.archiveTransaction(income.id);
      expect(current().protected, 25000);
      await ledger.unarchiveTransaction(income.id);
      expect(current().protected, 1025000);
      await ledger.updateTransaction(income.copyWith(savedMinor: 1200000));
      expect(current().protected, 1225000);
      expect(current().free, 5575000);
      final month =
          data['boxes']['money_plans']['NPR']['months'][start
              .toIso8601String()];
      month['groupChanges']['home'] = -1;
      await expectLater(store.importBackup(data), throwsFormatException);
      expect(current().free, 5575000);
    },
  );

  test(
    'salary, savings, partial allocation, multiple paydays and transfers',
    () async {
      await salary();
      final s = current();
      expect(
        [s.total, s.everyday, s.protected, s.free, s.principal],
        [3000000, 2000000, 1000000, 200000, 0],
      );
      expect(ledger.actualBalance, 30000);
      await deposit(1000);
      expect(current().free, 300000);
      await expectLater(
        edit((p) => p.apply(start, {'food': 100})),
        throwsStateError,
      );
      await expectLater(
        edit((p) => p.month(start).setTarget('food', 1800001)),
        throwsStateError,
      );
      await edit((p) {
        p.month(start)
          ..move('food', -20000)
          ..move('travel', 20000);
        p.reorder('travel', 'living', 0);
      });
      expect(current().month.original['travel'], 300000);
      expect(current().categories['travel']!.left, 320000);
      expect(current().plan.membership.keys.first, 'travel');
      await expectLater(
        ledger.editPlan(s, (p) => p.groups.clear(), now: now),
        throwsStateError,
      );
      expect((await store.getAllTransactions()).length, 3);
    },
  );
  test('changing Online to Cash moves only the payment split and keeps the budget charged once', () async {
    await salary();
    final bus = expense(125.50).copyWith(paymentMethod: PaymentMethod.online);
    expect(await ledger.addTransaction(bus), isTrue);
    void checkPlan() {
      expect(current().categories['travel']!.left, 287450);
      expect(current().everyday, 1987450);
      expect(current().protected, 1000000);
      expect(current().free, 200000);
      expect(current().total, 2987450);
    }

    checkPlan();
    expect(ledger.actualPaymentSplit.online, -125.50);
    expect(ledger.actualPaymentSplit.cash, 0);
    await ledger.updateTransaction(
      bus.copyWith(paymentMethod: PaymentMethod.cash),
    );
    checkPlan();
    expect(ledger.actualPaymentSplit.online, 0);
    expect(ledger.actualPaymentSplit.cash, -125.50);
    await ledger.archiveTransaction(bus.id);
    expect(current().categories['travel']!.left, 300000);
    expect(ledger.actualPaymentSplit.cash, 0);
    await ledger.unarchiveTransaction(bus.id);
    checkPlan();
    expect(ledger.actualPaymentSplit.cash, -125.50);
  });

  test(
    'receipt funding is atomic through edits, archive, deletion and restore',
    () async {
      await salary();
      final t = expense(
        3300,
        cover: const ExpenseCover(CoverSource.savings, 30000, savingsPot),
      );
      expect(current().need('travel', 330000), 30000);
      await ledger.addTransaction(t);
      expect(current().protected, 970000);
      expect(current().categories['travel']!.left, 0);
      expect(current().free, 200000);
      await ledger.moveToTrash(t.id);
      expect(current().protected, 1000000);
      await ledger.restoreFromTrash(t.id);
      expect(current().protected, 970000);
      await ledger.archiveTransaction(t.id);
      expect(current().protected, 1000000);
      await ledger.unarchiveTransaction(t.id);
      expect(current().protected, 970000);
      await ledger.updateTransaction(
        t.copyWith(amount: 3400, clearCover: true),
      );
      expect(current().protected, 1000000);
      expect(current().shortfall, 40000);
      await edit((p) => p.month(start).move('travel', 40000));
      expect(current().shortfall, 0);
      expect(current().free, 160000);
    },
  );
  test('a deficit never silently consumes savings or frees money', () async {
    await salary();
    await ledger.addTransaction(expense(20500));
    expect(current().protected, 1000000);
    expect(current().everyday, -50000);
    expect(current().shortfall, 1750000);
    await expectLater(
      edit((p) => p.pots['x'] = const SavingPot('X', base: 1)),
      throwsStateError,
    );
    await expectLater(
      edit((p) => p.invest(1, now, PaymentMethod.cash, '')),
      throwsStateError,
    );
  });
  test(
    'retrying a salary or purchase cannot double the live balance',
    () async {
      final pay = Income(
        amount: 1000,
        date: now,
        description: 'Salary',
        category: 'salary',
        purpose: IncomePurpose.savings,
        savedMinor: 20000,
      );
      final bus = expense(50);
      expect(await ledger.addTransaction(pay), isTrue);
      expect(await ledger.addTransaction(pay.copyWith(amount: 1500)), isFalse);
      expect(await ledger.addTransaction(bus), isTrue);
      expect(await ledger.addTransaction(bus), isFalse);
      expect(ledger.recorded.value, 2);
      expect(current().everyday, 75000);
      await ledger.initialize();
      expect(current().everyday, 75000);
      await ledger.moveToTrash(pay.id);
      expect(await ledger.addTransaction(pay), isFalse);
      expect(current().everyday, -5000);
      await ledger.restoreFromTrash(pay.id);
      expect(current().everyday, 75000);
    },
  );
  test(
    'overspending cannot shrink both a group and unallocated cash',
    () async {
      await salary();
      await edit((p) {
        p.reorder('travel', 'living', 1);
        p.changeGroup('living', start, 10000);
      });
      await ledger.addTransaction(expense(3050));
      final s = current();
      expect(s.categories['travel']!.left, -5000);
      expect(s.categoryDeficit, 5000);
      expect(s.potDeficit, 0);
      expect(s.groupHeld('living'), 1510000);
      expect(s.free, 185000);
      expect(s.free + s.groupHeld('living'), s.everyday);
      await edit((p) => p.month(start).move('travel', 5000));
      expect(current().categoryDeficit, 0);
      expect(current().free, 185000);
      expect(current().everyday, s.everyday);
    },
  );
  test(
    'reject a stale transfer after a purchase but allow text edits',
    () async {
      await salary();
      final before = current();
      final bus = expense(100);
      await ledger.addTransaction(bus);
      void transfer(MoneyPlan p) => p.changeGroup('travel', start, 5000);
      await expectLater(
        ledger.editPlan(before, transfer, now: now),
        throwsStateError,
      );
      expect(current().groupFunds, isEmpty);
      final after = current();
      await ledger.updateTransaction(bus.copyWith(description: 'Late bus'));
      await ledger.editPlan(after, transfer, now: now);
      expect(current().groupHeld('travel'), 295000);
      expect(current().free, 195000);
    },
  );
  test(
    'widget honors prior savings through salary edits and restores',
    () async {
      final jan = DateTime(2027, 1, 8);
      final income = Income(
        amount: 80000,
        date: now,
        description: 'Salary',
        category: 'salary',
        purpose: IncomePurpose.savings,
        savedMinor: 1000000,
      );
      await ledger.addTransaction(income);
      await ledger.editPlan(
        ledger.money(at: jan),
        (p) => p.adjustSavings(savingsPot, -400000, jan),
        now: jan,
      );
      await ledger.addTransaction(
        expense(
          5000,
          date: jan,
          cover: const ExpenseCover(CoverSource.savings, 500000, savingsPot),
        ),
      );
      void check(int saved, int deficit, int available) {
        final snapshot = ledger.money(at: jan);
        final widget = HomeWidgetSnapshotBuilder.build(
          transactions: ledger,
          settings: SettingsProvider(),
          now: jan,
        );
        expect(widget.monthSavedMinor, saved);
        expect(snapshot.potDeficit, deficit);
        expect(snapshot.everyday, available);
        expect(widget.islandAmount, (available - current().everyday) / 100);
      }

      check(-900000, 0, 7400000);
      await ledger.updateTransaction(income.copyWith(savedMinor: 200000));
      check(-200000, 700000, 7500000);
      await ledger.archiveTransaction(income.id);
      check(0, 900000, -500000);
      await ledger.unarchiveTransaction(income.id);
      check(-200000, 700000, 7500000);
      await ledger.updateTransaction(income);
      check(-900000, 0, 7400000);
    },
  );
  test('unallocated and category covers preserve original targets', () async {
    await salary();
    await ledger.addTransaction(
      expense(3500, cover: const ExpenseCover(CoverSource.unallocated, 50000)),
    );
    await ledger.addTransaction(
      expense(
        100,
        cover: const ExpenseCover(CoverSource.category, 10000, 'food'),
      ),
    );
    expect(current().free, 150000);
    expect(current().categories['food']!.left, 1490000);
    expect(current().categories['travel']!.left, 0);
    expect(current().month.original['travel'], 300000);
  });
  test(
    'December carry, backdated edits, preset reuse and BS boundary',
    () async {
      await salary();
      final row = expense(2750);
      await ledger.addTransaction(row);
      final jan = DateTime(2027, 1, 5);
      final next = ledger.money(at: jan);
      expect(next.categories['travel']!.carried, 25000);
      await deposit(5000);
      await ledger.editPlan(
        ledger.money(at: jan),
        (p) => p.apply(DateTime(2027), {'travel': 300000}),
        now: jan,
      );
      expect(ledger.money(at: jan).categories['travel']!.left, 325000);
      await ledger.updateTransaction(row.copyWith(amount: 2800));
      expect(ledger.money(at: jan).categories['travel']!.left, 320000);
      BudgetCalendar.current = BudgetCalendar().plan(now, CivilCalendar.bs);
      final first = BudgetCalendar.current.window(jan);
      expect(ledger.money(at: first.end).categories['travel']!.carried, 320000);
      expect(
        SavingPot('Goal', target: 10001, deadline: first.end).monthly(0, jan),
        5001,
      );
    },
  );
  test('principal affects cash and widget, never expense or income', () async {
    await deposit(10000, purpose: IncomePurpose.investing);
    await deposit(700, currency: Currency.usd);
    await edit(
      (p) => p.invest(
        1000000,
        now,
        PaymentMethod.online,
        'Fund',
        pot: investmentPot,
      ),
    );
    expect(ledger.actualBalance, 0);
    expect(current().protected, 0);
    expect(current().principal, 1000000);
    expect(ledger.actualBalancesByCurrency[Currency.usd], 700);
    await edit((p) => p.invest(-250000, now, PaymentMethod.online, 'Returned'));
    await expectLater(
      edit((p) => p.invest(-750001, now, PaymentMethod.online, '')),
      throwsStateError,
    );
    await ledger.addTransaction(
      Income(
        amount: 150,
        category: 'investment',
        description: 'Dividend',
        date: now,
      ),
    );
    final snap = HomeWidgetSnapshotBuilder.build(
      transactions: ledger,
      settings: SettingsProvider(),
      now: now,
    );
    expect(current().earnings, 15000);
    expect(ledger.actualBalance, 2650);
    expect(snap.totalBalance, 2650);
    expect(snap.runningBalance.last, 2650);
    expect(snap.monthSpent, 0);
    expect(snap.monthIncome, 10150);
    expect(ledger.actualPaymentSplit.total, 2650);
  });
  test(
    'backup validates plans before replacement, missing box clears plans',
    () async {
      await salary();
      await edit((p) {
        p.presets['College'] = Map.of(p.month(start).targets);
        p.warnNear = false;
      });
      final data = jsonDecode(
        jsonEncode(await store.exportBackup()),
      ) as Map<String, dynamic>;
      await store.clear();
      expect(store.planFor(Currency.rs).groups, isEmpty);
      await store.importBackup(data);
      await ledger.initialize();
      expect(current().free, 200000);
      expect(current().plan.presets['College']!['travel'], 300000);
      expect(current().plan.warnNear, false);
      data['boxes']['money_plans']['NPR']['membership']['food'] = 'missing';
      await expectLater(store.importBackup(data), throwsFormatException);
      expect(current().free, 200000);
      data['boxes'].remove('money_plans');
      await store.importBackup(data);
      expect(store.planFor(Currency.rs).groups, isEmpty);
    },
  );

  test('investments cannot exceed cash after an unresolved expense', () async {
    await deposit(10000, purpose: IncomePurpose.savings);
    await ledger.addTransaction(expense(5000));
    await expectLater(
      edit(
        (p) => p.invest(1000000, now, PaymentMethod.cash, '', pot: savingsPot),
      ),
      throwsStateError,
    );
    expect(current().cash, 500000);
  });
  test(
    'removing the last category cannot detach receipts from closed months',
    () async {
      await salary();
      await ledger.addTransaction(expense(600));
      final jan = DateTime(2027);
      await ledger.editPlan(ledger.money(at: jan), (p) {
        p.removeCategory('food', effectiveMonth: jan);
        p.removeCategory('travel', effectiveMonth: jan);
      }, now: jan);
      expect(current().plan.membership, isEmpty);
      expect(current().plan.pastAllocations, hasLength(2));
      expect(await store.canRelabelTo(Currency.usd), isFalse);
      await expectLater(
        store.migrateTransactionMoney(Currency.rs, relabelAs: Currency.usd),
        throwsStateError,
      );
      expect(
        (await store.getAllTransactions()).every(
          (t) => t.currency == Currency.rs,
        ),
        isTrue,
      );
    },
  );
  test('relabel cannot strand another currency’s plan or principal', () async {
    await salary();
    await expectLater(
      store.migrateTransactionMoney(Currency.rs, relabelAs: Currency.usd),
      throwsStateError,
    );
    expect((await store.getAllTransactions()).first.currency, Currency.rs);
  });
  test(
    'last savings draw stays visible across restart and can be muted',
    () async {
      await deposit(10000, purpose: IncomePurpose.savings);
      final row = expense(
        10000,
        cover: const ExpenseCover(CoverSource.savings, 1000000, savingsPot),
      );
      expect(row.copyWith(amount: 1).cover, isNull);
      await ledger.addTransaction(row);
      expect(current().active, isTrue);
      final budgets = BudgetProvider();
      addTearDown(budgets.dispose);
      List<String> alerts() =>
          planningReminders(
                now: now,
                schedules: const [],
                trips: const [],
                goals: const [],
                ledger: ledger,
                budgets: budgets,
              )
              .where((r) => r.key.endsWith('-savings'))
              .map((r) => r.identity)
              .toList();
      final first = alerts().single;
      await ledger.initialize();
      expect(alerts(), [first]);
      await edit((p) => p.warnSavings = false);
      expect(alerts(), isEmpty);
    },
  );
  test('80% and exhaustion have separate identities and switches', () async {
    await salary();
    final budgets = BudgetProvider();
    addTearDown(budgets.dispose);
    List<String> alerts() => planningReminders(
      now: now,
      schedules: const [],
      trips: const [],
      goals: const [],
      ledger: ledger,
      budgets: budgets,
    ).where((r) => r.key.contains('-travel-')).map((r) => r.key).toList();
    await ledger.addTransaction(expense(2400));
    expect(alerts().single, endsWith('-80'));
    await edit((p) => p.warnNear = false);
    expect(alerts(), isEmpty);
    await ledger.addTransaction(expense(600));
    expect(alerts().single, endsWith('-100'));
    await edit((p) => p.warnEmpty = false);
    expect(alerts(), isEmpty);
  });

  test(
    'retired categories keep targets and old transfers stay retired',
    () async {
      await salary();
      await ledger.addTransaction(
        expense(
          3300,
          cover: const ExpenseCover(CoverSource.category, 30000, 'food'),
        ),
      );
      await edit((p) => p.removeCategory('food'));
      final jan = DateTime(2027);
      await ledger.editPlan(ledger.money(at: jan), (p) {
        p.assign('food', 'living', jan);
        p.month(jan).setTarget('food', 100000);
      }, now: jan);
      expect(ledger.money(at: jan).categories['food']!.left, 100000);
      expect(current().month.retired['food'], 1500000);
    },
  );
  test(
    'a supplied category follows the saved expense id and cannot be orphaned',
    () async {
      await deposit(1000);
      await ledger.addCustomCategory('Coffee');
      final id = CategoryRegistry.customByName('Coffee')!.id;
      await edit((p) {
        p.groups['drinks'] = 'Drinks';
        p.assign(id, 'drinks', start);
        p.month(start).setTarget(id, 100000);
        p.presets['Week'] = {id: 100000};
      });
      await ledger.addTransaction(
        Expense(
          amount: 600,
          category: ExpenseCategory.other,
          customCategoryName: 'Coffee',
          customCategoryId: id,
          description: 'Coffee',
          date: now,
        ),
      );
      expect(current().categories[id]!.left, 40000);
      await expectLater(store.deleteCustomCategory('Coffee'), throwsStateError);
      await edit((p) => p.removeCategory(id));
      await store.deleteCustomCategory('Coffee');
      await ledger.initialize();
      expect(current().free, 40000);
      expect(current().plan.presets, isEmpty);
    },
  );
  test('a duplicate bill cannot draw the same protected money twice', () async {
    final today = dayOnly(DateTime.now());
    final plans = ScheduleProvider(store);
    addTearDown(plans.dispose);
    await ledger.addTransaction(
      Income(
        amount: 500,
        description: 'Reserve',
        category: 'salary',
        purpose: IncomePurpose.savings,
        date: today,
      ),
    );
    final bill = Schedule(
      name: 'Bus',
      first: today,
      minor: 30000,
      currency: Currency.rs,
      categoryId: 'travel',
    );
    await plans.add(bill);
    final due = bill.occurrence(0);
    const cover = ExpenseCover(CoverSource.savings, 30000, savingsPot);
    await plans.pay(due, ledger, cover: cover);
    await expectLater(plans.pay(due, ledger, cover: cover), throwsStateError);
    await ledger.initialize();
    expect(ledger.money().protected, 20000);
    expect(ledger.money().savingsUsed, 30000);
    expect(ledger.money().shortfall, 0);
  });
  test(
    'a mid-month preset counts prior spending once and keeps its reserve',
    () async {
      await deposit(1000);
      await ledger.addTransaction(expense(200));
      final before = current();
      const split = {'travel': 30000, 'food': 60000};
      expect(before.free, 80000);
      expect(before.newGroupCost(100000, split), (
        undivided: 10000,
        alreadySpent: 20000,
        requiredCash: 80000,
        overspent: 0,
      ));
      Future<void> create(int amount) => edit((p) {
        p.groups['home'] = 'Home';
        p.changeGroup('home', start, amount);
        for (final e in split.entries) {
          p.fundCategory(e.key, 'home', start, e.value);
        }
      });
      await expectLater(create(100001), throwsStateError);
      expect(current().plan.groups, isEmpty);
      expect(current().free, 80000);
      await create(100000);
      final after = current();
      expect(after.groupFunds['home'], 10000);
      expect(after.groupHeld('home'), 80000);
      expect(after.free, 0);
      expect(after.categories['travel']!.left, 10000);
      expect(after.categories['food']!.left, 60000);
      expect(after.blockedReduction({'travel': 19999}), 'travel');
      expect(after.blockedReduction({'travel': 20000}), isNull);
      await expectLater(
        edit((p) => p.setAllocation('travel', start, 19999)),
        throwsStateError,
      );
      await edit((p) => p.setAllocation('travel', start, 20000));
      expect(current().free, 10000);
    },
  );
  test(
    'a stale split cannot ignore an expense moved between categories',
    () async {
      await deposit(800);
      final row = expense(300);
      await ledger.addTransaction(row);
      final before = current();
      expect(before.unplannedSpent('travel'), 30000);
      await ledger.updateTransaction(
        row.copyWith(category: ExpenseCategory.food),
      );
      expect(current().free, before.free);
      expect(current().unplannedSpent('food'), 30000);
      await expectLater(
        ledger.editPlan(before, (p) {
          p.groups['daily'] = 'Daily';
          p.fundCategory('travel', 'daily', start, 30000);
        }, now: now),
        throwsStateError,
      );
      expect(current().plan.groups, isEmpty);
    },
  );
  test('assigned amounts and deficits stay distinct when a transfer covers an overspend', () async {
    await salary();
    await ledger.addTransaction(expense(3600));
    final before = current();
    expect(before.free, 140000);
    expect(before.categoryDeficit, 60000);
    expect(before.maxCategoryTopUp('travel', 'travel'), 200000);
    expect(before.blockedReduction({'travel': 299999}), 'travel');
    expect(before.blockedReduction({'travel': 300000}), isNull);
    await edit((p) => p.fundCategory('travel', 'travel', start, 60000));
    expect(current().categories['travel']!.left, 0);
    expect(current().categoryDeficit, 0);
    expect(current().free, before.free);
    final limit = current().maxCategoryTopUp('travel', 'travel');
    await expectLater(
      edit((p) => p.fundCategory('travel', 'travel', start, limit + 1)),
      throwsStateError,
    );
    await edit((p) => p.fundCategory('travel', 'travel', start, limit));
    expect(current().free, 0);
    expect(current().categories['travel']!.left, before.free);
    expect(current().everyday, before.everyday);
  });
  test('another traveller’s payment never draws my protected funds', () async {
    await salary();
    final guest = expense(
      250,
      cover: const ExpenseCover(CoverSource.savings, 25000, savingsPot),
    ).copyWith(journeyId: 'trip', paidByParticipantId: 'guest');
    expect(ledger.countsForPlan(guest), isFalse);
    await ledger.addTransaction(guest);
    expect(current().protected, 1000000);
    expect(current().cash, 3000000);
  });
}
