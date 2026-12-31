import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/money_plan_screen.dart';
import 'package:daily_companion/screens/journeys/journey_spending.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/transaction_search_view.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

// Drive the real Hive write outside the widget binding's fake timer zone.
class _PlanningProbe extends TransactionProvider {
  Future<void> Function()? pending;
  @override
  Future<void> editPlan(
    MoneySnapshot expected,
    void Function(MoneyPlan) edit, {
    DateTime? now,
    bool planningOnly = false,
  }) async {
    expect(pending, isNull);
    pending = () =>
        super.editPlan(expected, edit, now: now, planningOnly: planningOnly);
  }

  Future<void> commit() async {
    final run = pending!;
    pending = null;
    await run();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestStorage);
  final store = StorageService();
  final now = DateTime.now();
  late TransactionProvider ledger;
  late JourneyProvider journeys;
  late BudgetProvider budgets;
  late ScheduleProvider schedules;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await store.clear();
    ledger = _PlanningProbe();
    await ledger.initialize();
    journeys = JourneyProvider();
    budgets = BudgetProvider();
    schedules = ScheduleProvider(store);
    await ledger.addTransaction(
      Income(amount: 6200, description: 'Salary', category: 'salary'),
    );
    await ledger.addTransaction(
      Income(
        amount: 10000,
        description: 'Savings',
        category: 'investment',
        purpose: IncomePurpose.savings,
      ),
    );
    await schedules.add(
      Schedule(
        name: 'Rent',
        first: dayOnly(now),
        minor: 200000,
        currency: Currency.rs,
      ),
    );
  });
  tearDown(() {
    ledger.dispose();
    journeys.dispose();
    budgets.dispose();
    schedules.dispose();
  });
  Future<void> mount(
    WidgetTester t,
    Widget home, {
    bool dark = false,
    double scale = 1.6,
  }) async {
    usePhoneLayout(t, TestViewports.phoneSmall);
    await t.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: ledger),
          ChangeNotifierProvider.value(value: journeys),
          ChangeNotifierProvider.value(value: budgets),
          ChangeNotifierProvider.value(value: schedules),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
          ChangeNotifierProvider(create: (_) => LocationProvider()),
        ],
        child: MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: home,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester t, Finder f) async {
    if (f.evaluate().isEmpty) {
      await t.scrollUntilVisible(
        f,
        180,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 18,
      );
    }
    await t.ensureVisible(f);
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label);
    await reveal(t, f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  for (final dark in [true, false]) {
    testWidgets(
      'preview, cancel conversion and leave balance untouched, dark=$dark',
      (t) async {
        await mount(t, const PurchasePlanner(), dark: dark);
        await t.enterText(find.byType(TextField).first, 'Headphones');
        await t.enterText(find.byType(TextField).last, '4500');
        await t.pumpAndSettle();
        expect(find.textContaining('300.00 more needed'), findsOneWidget);
        await reveal(t, find.textContaining('1,700.00'));
        expect(find.textContaining('1,700.00'), findsOneWidget);
        await tap(t, 'Review expense');
        expect(find.byType(AddExpenseSheet), findsOneWidget);
        expect(
          t.widget<AddExpenseSheet>(find.byType(AddExpenseSheet)).draft!.amount,
          4500,
        );
        Navigator.pop(t.element(find.byType(AddExpenseSheet)));
        await t.pumpAndSettle();
        expect(ledger.actualBalance, 16200);
        expect(ledger.allLiveTransactions(), hasLength(2));
        await tap(t, 'Make a savings goal');
        await tap(t, 'Cancel');
        expect(ledger.money().plan.pots, hasLength(2));
      },
    );
  }
  testWidgets(
    'bill warning can cancel a reviewed purchase before the first write',
    (t) async {
      await mount(t, const PurchasePlanner(), scale: 1);
      await t.enterText(find.byType(TextField).first, 'Headphones');
      await t.enterText(find.byType(TextField).last, '4500');
      await t.pumpAndSettle();
      await tap(t, 'Review expense');
      await tap(t, 'Save expense');
      expect(find.text('Use money set aside for bills?'), findsOneWidget);
      expect(find.textContaining('300.00 set aside'), findsOneWidget);
      await tap(t, 'Go back');
      expect(find.byType(AddExpenseSheet), findsOneWidget);
      expect(ledger.allLiveTransactions(), hasLength(2));
    },
  );
  testWidgets(
    'confirming a saved idea writes one built-in Other expense and removes the idea',
    (t) async {
      await mount(t, const PurchasePlanner(), scale: 1);
      await t.enterText(find.byType(TextField).first, 'Book');
      await t.enterText(find.byType(TextField).last, '125');
      await t.pumpAndSettle();
      await tap(t, 'Save idea');
      await t.runAsync((ledger as _PlanningProbe).commit);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      final idea = ledger.money().plan.ideas.values.single;
      await t.tap(find.widgetWithText(ListTile, 'Book'));
      await t.pumpAndSettle();
      await tap(t, 'Review expense');
      await t.runAsync(() async {
        await t.tap(find.text('Save expense'));
        for (
          var i = 0;
          i < 100 && ledger.allLiveTransactions().length == 2;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await t.pumpAndSettle();
      final row = ledger.allLiveTransactions().whereType<Expense>().single;
      expect(row.id, idea.receiptId);
      expect(row.categoryMeta.id, 'other');
      expect(row.customCategoryName, isNull);
      expect(ledger.money().plan.ideas, isEmpty);
      expect(ledger.actualBalance, 16075);
    },
  );
  testWidgets(
    'a hidden side filter can be cleared locally without changing the ledger',
    (t) async {
      ledger.filter = TransactionFilter.expenses;
      await mount(t, const TransactionSearchView(), scale: 1.3);
      expect(find.text('Expenses only'), findsOneWidget);
      await tap(t, 'Clear all');
      expect(find.textContaining('2 results'), findsOneWidget);
      expect(ledger.filter, TransactionFilter.expenses);
    },
  );
  testWidgets(
    'a quote keeps its planned source without spending until review',
    (t) async {
      await ledger.editPlan(ledger.money(), (p) {
        p.groups['home'] = 'Home';
        p.fundCategory('food', 'home', ledger.money().window.start, 100000);
      });
      await t.runAsync((ledger as _PlanningProbe).commit);
      await mount(t, const PurchasePlanner(), scale: 1);
      await t.enterText(find.byType(TextField).first, 'Lunch');
      await t.enterText(find.byType(TextField).last, '500');
      await t.pumpAndSettle();
      await tap(t, 'Food');
      await tap(t, 'Save idea');
      await t.runAsync((ledger as _PlanningProbe).commit);
      await t.pumpAndSettle();
      expect(ledger.money().plan.ideas.values.single.categoryId, 'food');
      expect(ledger.money().categories['food']!.left, 100000);
      await tap(t, 'Lunch');
      await tap(t, 'Review expense');
      expect(
        t.widget<AddExpenseSheet>(find.byType(AddExpenseSheet)).draft!.category,
        ExpenseCategory.food,
      );
      expect(ledger.money().categories['food']!.left, 100000);
    },
  );
  testWidgets('a pay correction is not described as a bill', (t) async {
    final start = ledger.money().window.start;
    await ledger.editPlan(ledger.money(), (p) {
      p.groups['home'] = 'Home';
      p.fundCategory('food', 'home', start, 500000);
    });
    await t.runAsync((ledger as _PlanningProbe).commit);
    await t.runAsync(() async {
      await schedules.cancel(schedules.schedules.single);
      final salary = ledger
          .allLiveTransactions()
          .whereType<Income>()
          .singleWhere((row) => row.category == 'salary');
      expect(
        await ledger.updateTransaction(salary.copyWith(amount: 3000)),
        isTrue,
      );
    });
    await mount(t, const PurchasePlanner(), scale: 1);
    await t.enterText(find.byType(TextField).first, 'Lunch');
    await t.enterText(find.byType(TextField).last, '500');
    await t.pumpAndSettle();
    await tap(t, 'Food');
    final limit = find.textContaining('2,500.00 available');
    await t.scrollUntilVisible(
      limit,
      -150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(limit, findsOneWidget);
    expect(find.textContaining('allocation exceeds'), findsOneWidget);
    expect(find.textContaining('of that for bills'), findsNothing);
    expect(ledger.money().categories['food']!.left, 500000);
  });

  testWidgets(
    'review a Kitchen purchase after bills and charge the saved category once',
    (t) async {
      await t.runAsync(() => ledger.addCustomCategory('Kitchen'));
      final id = CategoryRegistry.customByName('Kitchen')!.id;
      final start = ledger.money().window.start;
      await ledger.editPlan(ledger.money(), (p) {
        p.groups[MoneyPlan.standaloneGroup] = 'Ungrouped';
        p.fundCategory(id, MoneyPlan.standaloneGroup, start, 500000);
      });
      await t.runAsync((ledger as _PlanningProbe).commit);
      await mount(t, const PurchasePlanner(), scale: 1);
      await t.enterText(find.byType(TextField).first, 'Rice and dal');
      await t.enterText(find.byType(TextField).last, '500');
      await t.pumpAndSettle();
      await tap(t, 'Kitchen');
      expect(t.testTextInput.isVisible, isFalse);
      final safe = find.textContaining('3,700.00 safe after bills');
      await t.scrollUntilVisible(
        safe,
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(safe, findsOneWidget);
      expect(find.textContaining('4,500.00 left in Kitchen'), findsOneWidget);
      expect(find.textContaining('800.00 of that for bills'), findsOneWidget);
      await tap(t, 'Save idea');
      await t.runAsync((ledger as _PlanningProbe).commit);
      await t.pumpAndSettle();
      final idea = ledger.money().plan.ideas.values.single;
      expect(idea.categoryId, id);
      expect(ledger.money().categories[id]!.left, 500000);
      await tap(t, 'Rice and dal');
      await tap(t, 'Review expense');
      final sheet = t.widget<AddExpenseSheet>(find.byType(AddExpenseSheet));
      expect(sheet.draft!.customCategoryId, id);
      expect(sheet.draft!.description, 'Rice and dal');
      expect(ledger.money().categories[id]!.spent, 0);
      await t.runAsync(() async {
        await t.tap(find.text('Save expense'));
        for (
          var i = 0;
          i < 100 && ledger.allLiveTransactions().length == 2;
          i++
        ) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await t.pumpAndSettle();
      // The real Hive save replaced the still-visible "Idea saved" bar.
      // Let its dismissal callback finish on the zone that started the write.
      await t.runAsync(() => Future<void>.delayed(Duration.zero));
      await t.pumpAndSettle();
      expect(find.text('Expense saved'), findsOneWidget);
      final row = ledger.allLiveTransactions().whereType<Expense>().single;
      expect(row.id, idea.receiptId);
      expect(row.categoryMeta.id, id);
      expect(row.description, 'Rice and dal');
      final after = ledger.money();
      expect(after.categories[id]!.left, 450000);
      expect(after.categories[id]!.spent, 50000);
      expect(after.everyday, 570000);
      expect(after.protected, 1000000);
      expect(after.plan.ideas, isEmpty);
    },
  );
  testWidgets('save, reopen and convert a purchase idea into a savings pot', (
    t,
  ) async {
    await mount(t, const PurchasePlanner(), scale: 1);
    await t.enterText(find.byType(TextField).first, 'Headphones');
    await t.enterText(find.byType(TextField).last, '4500');
    await t.pumpAndSettle();
    await reveal(t, find.text('Save idea'));
    await tap(t, 'Save idea');
    await t.runAsync((ledger as _PlanningProbe).commit);
    await t.pumpAndSettle();
    expect(ledger.money().plan.ideas.values.single.minor, 450000);
    await t.tap(find.widgetWithText(ListTile, 'Headphones'));
    await t.pumpAndSettle();
    await tap(t, 'Make a savings goal');
    await tap(t, 'Create goal');
    await t.runAsync((ledger as _PlanningProbe).commit);
    await t.pumpAndSettle();
    final p = ledger.money().plan;
    expect(p.ideas, isEmpty);
    expect(p.pots.values.last.target, 450000);
    expect(ledger.actualBalance, 16200);
  });
  testWidgets(
    'expense reuse opens a new foreign draft even during an active trip',
    (t) async {
      final old = Expense(
        amount: 500,
        currency: Currency.usd,
        category: ExpenseCategory.travel,
        description: 'Taxi',
        date: DateTime(2024),
        latitude: 10,
        longitude: 20,
        locationId: 'archived',
        journeyId: 'old',
        paidByParticipantId: 'guest',
      );
      await t.runAsync(() async {
        await journeys.addJourney(
          Journey(
            origin: 'A',
            destination: 'B',
            startTime: now.subtract(const Duration(hours: 1)),
          ),
        );
        await ledger.addTransaction(old);
      });
      expect(journeys.activeJourney, isNotNull);
      await mount(t, ExpenseDetailScreen(expense: old), scale: 1.3);
      await tap(t, 'Use again');
      final sheet = t.widget<AddExpenseSheet>(find.byType(AddExpenseSheet));
      expect(sheet.existing, isNull);
      expect(sheet.draft!.currency, Currency.usd);
      expect(sheet.draft!.journeyId, isNull);
      expect(sheet.draft!.hasCoordinates, isFalse);
      expect(sheet.draft!.locationId, isNull);
      expect(old.locationId, 'archived');
      expect(find.text('Taxi'), findsWidgets);
      expect(ledger.allLiveTransactions(), hasLength(3));
      Navigator.pop(t.element(find.byType(AddExpenseSheet)));
      await t.pumpAndSettle();
      expect(ledger.allLiveTransactions(), hasLength(3));
    },
  );
  testWidgets('income use again stays a draft until save', (t) async {
    final income = ledger.allLiveTransactions().whereType<Income>().first;
    await mount(t, IncomeDetailScreen(income: income), dark: true);
    await tap(t, 'Use again');
    expect(find.text('Add income'), findsOneWidget);
    expect(
      t.widget<IncomeEditSheet>(find.byType(IncomeEditSheet)).draft!.id,
      isNot(income.id),
    );
    expect(ledger.allLiveTransactions(), hasLength(2));
  });
  testWidgets('trip pace uses its saved currency and only my payments', (
    t,
  ) async {
    final trip = Journey(
      origin: 'Home',
      destination: 'Lake',
      startTime: now,
      plannedEndTime: shiftDay(now, 3),
    );
    await t.runAsync(() async {
      await budgets.setLimit(
        scope: trip.id,
        label: trip.id,
        amount: 1000,
        currency: Currency.usd,
        period: BudgetPeriod.year,
      );
      await budgets.load();
      for (final unit in [Currency.rs, Currency.usd]) {
        await ledger.addTransaction(
          Expense(
            amount: 200,
            description: 'Fuel',
            category: ExpenseCategory.travel,
            journeyId: trip.id,
            currency: unit,
          ),
        );
      }
      await ledger.addTransaction(
        Expense(
          amount: 500,
          description: 'Guest',
          category: ExpenseCategory.travel,
          journeyId: trip.id,
          currency: Currency.usd,
          paidByParticipantId: 'other',
        ),
      );
    });
    await mount(t, Scaffold(body: JourneyBudgetPace(journey: trip)));
    expect(find.textContaining('Year · USD'), findsOneWidget);
    // On 31 December the full balance is also the daily allowance.
    expect(find.text(r'800.00 $ left'), findsOneWidget);
    expect(find.textContaining('per day through'), findsOneWidget);
  });
  testWidgets('expanded search filters stay usable with larger text', (
    t,
  ) async {
    await mount(t, const TransactionSearchView(), dark: true);
    await t.tap(find.byKey(const ValueKey('search-view-filters')));
    await t.pumpAndSettle();
    await tap(t, 'Dates, currency, place and trip');
    expect(find.text('From date'), findsOneWidget);
    expect(find.text('Through date'), findsOneWidget);
    await reveal(t, find.byKey(const ValueKey('search-Currency-null')));
    await t.tap(find.byKey(const ValueKey('search-Currency-null')));
    await t.pumpAndSettle();
    await tap(t, 'USD · US Dollar');
    await tap(t, 'Apply');
    expect(find.text('USD'), findsOneWidget);
    await tap(t, 'Clear all');
    expect(find.textContaining('All months'), findsOneWidget);
  });
}
