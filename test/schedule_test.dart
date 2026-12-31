import 'dart:io';
import 'dart:convert';

import 'package:daily_companion/services/app_backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:daily_companion/screens/transactions/add_transaction_sheet.dart';
import 'package:daily_companion/screens/schedules_screen.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final store = StorageService();
  setUpAll(initTestStorage);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.clear();
  });
  test('recorded fires once for new money, never for navigation, edits, reloads or duplicate writes', () async {
    final ledger = TransactionProvider();
    addTearDown(ledger.dispose);
    await ledger.initialize();
    final today = DateTime.now();
    final first = Expense(
      id: 'purchase-tent',
      description: 'Tent',
      date: today,
      amount: 500,
      category: ExpenseCategory.other,
    );
    final incoming = Income(
      date: today,
      amount: 3500,
      category: 'salary',
      description: 'Pay',
    );
    ledger.attachSettings(SettingsProvider());
    expect(ledger.recorded.value, 0);
    expect(await ledger.addTransaction(first), isTrue);
    expect(ledger.recorded.value, 1);
    expect(await ledger.addTransaction(first), isFalse);
    expect(await ledger.updateTransaction(first.copyWith(amount: 600)), isTrue);
    await ledger.previousMonth();
    await ledger.goToCurrentMonth();
    await ledger.refreshTransactions();
    expect(ledger.recorded.value, 1);
    expect(await ledger.addTransaction(incoming), isTrue);
    expect(ledger.recorded.value, 2);
    await ledger.addTransactionsInBulk([first, incoming]);
    expect(ledger.recorded.value, 2);
    final plans = ScheduleProvider(store);
    addTearDown(plans.dispose);
    final due = dayOnly(today);
    await plans.add(
      Schedule(
        name: 'Anu',
        first: due,
        end: due,
        minor: 20000,
        currency: Currency.rs,
        debt: true,
      ),
    );
    await plans.pay(plans.pendingDebts.single, ledger);
    expect(ledger.recorded.value, 3);
  });
  testWidgets(
    'the handshake counts only open debts and stays put after settlement',
    (t) async {
      final p = ScheduleProvider(store);
      final today = dayOnly(DateTime.now());
      addTearDown(p.dispose);
      final theme = AppTheme.light();
      await t.pumpWidget(
        ChangeNotifierProvider.value(
          value: p,
          child: MaterialApp(
            theme: theme,
            home: const Scaffold(body: Center(child: DebtShortcut())),
          ),
        ),
      );
      final button = find.byKey(const ValueKey('transactions-debts'));
      final badge = find.byKey(const ValueKey('debt-count'));
      final center = t.getCenter(button);
      expect(badge, findsNothing);
      for (final name in ['Rent', 'Anu', 'Nima']) {
        await t.runAsync(
          () => p.add(
            Schedule(
              name: name,
              first: today,
              end: today,
              minor: 50000,
              currency: Currency.rs,
              debt: name != 'Rent',
              payday: name == 'Nima',
            ),
          ),
        );
        await t.pumpAndSettle();
        if (name == 'Rent') expect(badge, findsNothing);
        if (name == 'Anu') expect(find.text('1'), findsOneWidget);
      }
      expect(t.getCenter(button), center);
      expect(t.widget<Badge>(badge).backgroundColor, theme.colorScheme.primary);
      expect(find.text('2'), findsOneWidget);
      await t.tap(button);
      await t.pumpAndSettle();
      expect(find.text('Add debt'), findsOneWidget);
      expect(find.text('Collect from Nima'), findsOneWidget);
      expect(find.text('Repay Anu'), findsOneWidget);
      expect(find.text('Rent'), findsNothing);
      await t.tap(find.byKey(const ValueKey('debts-collect')));
      await t.pumpAndSettle();
      expect(find.text('Collect from Nima'), findsOneWidget);
      expect(find.text('Repay Anu'), findsNothing);
      await t.tap(find.byKey(const ValueKey('debts-repay')));
      await t.pumpAndSettle();
      expect(find.text('Repay Anu'), findsOneWidget);
      expect(find.text('Collect from Nima'), findsNothing);
      await t.runAsync(
        () => p.change(
          p.pendingDebts.firstWhere((item) => !item.schedule.payday),
          skip: true,
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Collect from Nima'), findsOneWidget);
      await t.runAsync(
        () => p.add(
          Schedule(
            name: 'Leela',
            first: today,
            end: today,
            minor: 50000,
            currency: Currency.rs,
            debt: true,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Repay Leela'), findsOneWidget);
      expect(find.text('Collect from Nima'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      for (final left in [1, 0]) {
        await t.runAsync(() => p.change(p.pendingDebts.first, skip: true));
        await t.pumpAndSettle();
        if (left == 1) expect(find.text('1'), findsOneWidget);
      }
      expect(badge, findsNothing);
      expect(t.getCenter(button), center);
    },
  );

  testWidgets('Pending expands inside the chooser above both signs', (t) async {
    final p = ScheduleProvider(store);
    addTearDown(p.dispose);
    await t.runAsync(() async {
      for (final day in [3, 1, 2]) {
        final due = shiftDay(dayOnly(DateTime.now()), day);
        await p.add(
          Schedule(
            name: 'Friend $day',
            first: due,
            end: due,
            minor: 50000,
            currency: Currency.rs,
            debt: true,
          ),
        );
      }
    });
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: p,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => AddTransactionSheet.show(context),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    expect(find.text('I owe'), findsNothing);
    expect(find.text('Owed to me'), findsNothing);
    expect(find.byIcon(Icons.call_made), findsNothing);
    expect(find.byIcon(Icons.call_received), findsNothing);
    expect(find.text('Friend 1'), findsOneWidget);
    expect(find.text('Friend 2'), findsOneWidget);
    expect(find.text('Friend 3'), findsNothing);
    await t.tap(find.text('View all 3'));
    await t.pumpAndSettle();
    final last = t.getBottomLeft(find.text('Friend 3')).dy;
    for (final key in ['add-transaction-in', 'add-transaction-out']) {
      expect(t.getTopLeft(find.byKey(ValueKey(key))).dy, greaterThan(last));
    }
    await t.tap(find.text('Show fewer'));
    await t.pumpAndSettle();
    expect(find.text('Friend 3'), findsNothing);
  });

  testWidgets('Bills & paydays still opens both kinds of debt', (t) async {
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => ScheduleProvider(store)),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const SchedulesScreen(),
        ),
      ),
    );
    for (final label in ['I owe', 'Owed to me']) {
      await t.tap(find.text('Add debt'));
      await t.pumpAndSettle();
      await t.tap(find.text(label));
      await t.pumpAndSettle();
      expect(find.widgetWithText(AppBar, label), findsOneWidget);
      expect(find.text('Person or lender'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
    }
  });

  test(
    'A debt is one pending item, and only confirmed settlement moves money',
    () async {
      final ledger = TransactionProvider();
      await ledger.initialize();
      final p = ScheduleProvider(store);
      final due = shiftDay(dayOnly(DateTime.now()), 4);
      for (final collect in [true, false]) {
        final debt = Schedule(
          name: 'Sam',
          first: due,
          end: due,
          minor: 50000,
          currency: Currency.rs,
          debt: true,
          payday: collect,
          leadDays: 1,
        );
        await p.add(debt);
        final item = p.pendingDebts.single;
        expect(item.remindAt, DateTime(due.year, due.month, due.day - 1, 9));
        expect(item.schedule.through(shiftDay(due, 400)).length, 1);
        expect(ledger.actualBalance, collect ? 0 : 500);
        expect(ScheduleProvider(store).pendingDebts.single.key, item.key);
        await p.pay(item, ledger);
        expect(p.pendingDebts, isEmpty);
        expect(ScheduleProvider(store).pendingDebts, isEmpty);
        expect(ledger.actualBalance, collect ? 500 : 0);
        await expectLater(p.pay(item, ledger), throwsStateError);
      }
      expect(await store.getAllTransactions(), hasLength(2));
      expect(
        () => Schedule(
          name: 'Invalid',
          first: due,
          minor: 50000,
          currency: Currency.rs,
          debt: true,
        ),
        throwsFormatException,
      );
    },
  );

  Schedule bill({
    DateTime? date,
    bool payday = false,
    Currency currency = Currency.rs,
  }) => Schedule(
    name: 'Internet',
    first: date ?? dayOnly(DateTime.now()),
    minor: 150000,
    currency: currency,
    leadDays: 2,
    payday: payday,
  );
  test(
    'full JSON restore keeps calendars and schedules, ignores device alarms',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final plan = BudgetCalendar().plan(DateTime(2026, 8), CivilCalendar.bs);
      await prefs.setString('display_calendar', 'bs');
      await prefs.setStringList('budget_calendar', plan.encode());
      await prefs.setStringList('planning_alarm_keys', ['schedule-foreign']);
      await store.saveSchedule(bill());
      final data = jsonDecode(
        jsonEncode(await AppBackupService.create()),
      ) as Map<String, dynamic>;
      expect(data['preferences'], isNot(contains('planning_alarm_keys')));
      await prefs.clear();
      await store.clear();
      await prefs.setStringList('planning_alarm_keys', ['schedule-local']);
      final dir = await Directory.systemTemp.createTemp('schedule_restore');
      addTearDown(() => dir.delete(recursive: true));
      await AppBackupService.restore(data, supportDirectory: () async => dir);
      expect(store.schedules.single.name, 'Internet');
      expect(prefs.getString('display_calendar'), 'bs');
      expect(prefs.getStringList('budget_calendar'), plan.encode());
      expect(prefs.getStringList('planning_alarm_keys'), ['schedule-local']);
    },
  );
  test(
    'BS month counts both Gregorian months and excludes both outside days',
    () async {
      final ledger = TransactionProvider();
      await ledger.initialize();
      final anchor = DateTime(2026, 5, 1);
      BudgetCalendar.current = BudgetCalendar().plan(
        DateTime(2026, 1),
        CivilCalendar.bs,
      );
      addTearDown(() => BudgetCalendar.current = BudgetCalendar());
      final w = BudgetPeriod.month.window(anchor);
      for (final date in [
        shiftDay(w.start, -1),
        w.start,
        shiftDay(w.end, -1),
        w.end,
      ]) {
        await ledger.addTransaction(
          Expense(
            amount: 10,
            description: 'Meal',
            category: ExpenseCategory.food,
            date: date,
          ),
        );
      }
      expect(w.start.month, 4);
      expect(w.end.month, 5);
      expect(
        ledger.spendIndex(period: BudgetPeriod.month, anchor: anchor).total,
        20,
      );
    },
  );
  test(
    'every other week and invalid changes preserve the original bill',
    () async {
      final s = Schedule(
        name: 'Class',
        first: DateTime(2026, 1, 30),
        minor: 100,
        currency: Currency.rs,
        unit: RepeatUnit.week,
        every: 2,
      );
      final p = ScheduleProvider(store);
      await p.add(s);
      expect(s.original(1), DateTime(2026, 2, 13));
      await expectLater(
        p.change(s.occurrence(0), minor: maxMoneyMinorUnits + 1),
        throwsFormatException,
      );
      await expectLater(
        p.change(s.occurrence(0), postpone: DateTime(2026, 1, 29)),
        throwsStateError,
      );
      expect(store.schedules.single.changes, isEmpty);
    },
  );
  test('Cairo embassy 2083 BS public holidays round trip', () {
    for (final row in [
      (1, 1, 4, 14),
      (2, 12, 5, 26),
      (3, 3, 6, 17),
      (4, 7, 7, 23),
      (5, 29, 9, 14),
      (6, 25, 10, 11),
      (7, 4, 10, 21),
      (7, 29, 11, 15),
      (11, 26, 3, 10),
      (12, 7, 3, 21),
    ]) {
      final ad = DateTime(row.$3 < 4 ? 2027 : 2026, row.$3, row.$4);
      expect(CivilCalendar.bs.date(2083, row.$1, row.$2), ad);
      expect(CivilCalendar.bs.parts(ad), (
        year: 2083,
        month: row.$1,
        day: row.$2,
      ));
    }
  });
  test('monthly bills retain day 31 and yearly bills recover leap day', () {
    final b = bill(date: DateTime(2027, 1, 31));
    expect(b.original(1), DateTime(2027, 2, 28));
    expect(b.original(2), DateTime(2027, 3, 31));
    final leap = Schedule(
      name: 'Annual',
      first: DateTime(2024, 2, 29),
      minor: 1,
      currency: Currency.usd,
      unit: RepeatUnit.year,
    );
    expect(leap.original(1), DateTime(2025, 2, 28));
    expect(leap.original(4), DateTime(2028, 2, 29));
  });
  test('BS due dates survive display changes, shorter months and end date', () {
    final bs = CivilCalendar.bs;
    final s = Schedule(
      name: 'Rent',
      first: bs.date(2083, 3, 32),
      minor: 125,
      currency: Currency.rs,
      calendar: bs,
      end: bs.date(2083, 5, 31),
    );
    CivilCalendar.display = bs;
    addTearDown(() => CivilCalendar.display = CivilCalendar.ad);
    expect(s.original(1), bs.date(2083, 4, 31));
    CivilCalendar.display = CivilCalendar.ad;
    expect(Schedule.fromJson(s.toJson()).through(DateTime(2028)).length, 3);
  });
  test('budget transitions cover each day once in either direction', () {
    final plan = BudgetCalendar()
        .plan(DateTime(2026, 12, 19), CivilCalendar.bs)
        .plan(DateTime(2027, 2, 16), CivilCalendar.ad);
    final saved = BudgetCalendar.decode(plan.encode());
    expect(saved.window(DateTime(2026, 12, 31)).end, DateTime(2027, 1));
    for (
      var day = DateTime(2026, 12);
      day.isBefore(DateTime(2027, 5));
      day = shiftDay(day, 1)
    ) {
      final w = saved.window(day);
      expect(w.start.isAfter(day), false);
      expect(w.end.isAfter(day), true);
      expect(saved.window(w.end).start, w.end);
      expect(saved.window(shiftDay(w.start, -1)).end, w.start);
    }
  });
  test(
    'upcoming bills have no balance effect, double tap and restart record once',
    () async {
      final p = ScheduleProvider(store);
      final ledger = TransactionProvider();
      await ledger.initialize();
      final s = bill(date: shiftDay(DateTime.now(), 10));
      await p.add(s);
      expect(ledger.actualBalance, 0);
      final item = s.occurrence(0);
      final payment = p.pay(item, ledger);
      await expectLater(p.pay(item, ledger), throwsStateError);
      await payment;
      expect(ledger.actualBalance, -1500);
      expect(
        (await store.getAllTransactions()).single.date.isAfter(DateTime.now()),
        false,
      );
      final reloaded = ScheduleProvider(store);
      final paid = reloaded.schedules.single.occurrence(0);
      expect(paid.handled, true);
      await expectLater(reloaded.pay(paid, ledger), throwsStateError);
      expect(await store.getAllTransactions(), hasLength(1));
    },
  );
  test('retry after interrupted payment finds existing row', () async {
    final s = bill(date: shiftDay(DateTime.now(), 30));
    await store.saveSchedule(s);
    await store.addTransaction(s.occurrence(0).transaction(DateTime.now()));
    expect(
      ScheduleProvider(store).schedules.single.occurrence(0).handled,
      true,
    );
    await store.recoverSchedulePayments();
    expect(store.schedules.single.occurrence(0).handled, true);
  });
  test(
    'postponing, changing and skipping one date leave later slots alone',
    () async {
      final p = ScheduleProvider(store);
      final s = bill(date: DateTime(2026, 1, 31));
      await p.add(s);
      await p.change(
        s.occurrence(0),
        postpone: DateTime(2026, 2, 3),
        minor: 300,
      );
      final delayed = p.schedules.single.occurrence(0);
      expect(delayed.remindAt, DateTime(2026, 2, 1, 9));
      expect(delayed.minor, 300);
      await p.change(delayed, skip: true);
      expect(p.schedules.single.occurrence(0).remindAt, isNull);
      expect(p.schedules.single.occurrence(1).minor, 150000);
      await p.pause(p.schedules.single, true, now: DateTime(2026, 3));
      expect(p.schedules.single.through(DateTime(2027)).length, 2);
      await p.pause(p.schedules.single, false, now: DateTime(2026, 5));
      expect(p.schedules.single.occurrence(2).change.skipped, true);
      expect(p.schedules.single.occurrence(3).change.skipped, true);
      expect(p.schedules.single.occurrence(4).handled, false);
      await p.cancel(p.schedules.single, now: DateTime(2026, 5));
      expect(
        p.schedules.single
            .through(DateTime(2027))
            .where((e) => !e.handled)
            .single
            .slot,
        1,
      );
    },
  );
  test(
    'linking respects currency, direction, prior use, backup and wipe',
    () async {
      final s = bill();
      final p = ScheduleProvider(store);
      await p.add(s);
      final ledger = TransactionProvider();
      await ledger.initialize();
      await ledger.addTransaction(
        Expense(
          amount: 1500,
          category: ExpenseCategory.utilities,
          description: 'Old',
          currency: s.currency,
        ),
      );
      await ledger.addTransaction(
        Expense(
          amount: 1500,
          category: ExpenseCategory.utilities,
          description: 'Old',
          currency: Currency.usd,
        ),
      );
      await ledger.addTransaction(
        Income(amount: 1500, category: 'salary', description: 'Work'),
      );
      final id = p.matches(s.occurrence(0), ledger).single.id;
      await p.pay(s.occurrence(0), ledger, link: id);
      expect(p.matches(p.schedules.single.occurrence(1), ledger), isEmpty);
      expect(await store.getAllTransactions(), hasLength(3));
      final backup = await store.exportBackup();
      await store.clear();
      expect(store.schedules, isEmpty);
      await store.importBackup(backup);
      expect(store.schedules.single.changes[0]!.payment, id);
      final boxes = backup['boxes'] as Map;
      boxes['schedules'] = {
        s.id: {...s.toJson(), 'every': 0},
      };
      await expectLater(store.importBackup(backup), throwsFormatException);
      expect(store.schedules.single.changes[0]!.payment, id);
      boxes.remove('schedules');
      await store.importBackup(backup);
      expect(store.schedules, isEmpty);
    },
  );
}
