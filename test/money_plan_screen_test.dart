import 'dart:async';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart'
    show investmentPot, MoneyPlan, MoneySnapshot;
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/money_plan_screen.dart';
import 'package:daily_companion/screens/transactions/purchase_plan.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

// The Hive file lock must complete outside a widget test’s simulated clock.
// Capture the real test zone in setUp, before Flutter installs FakeAsync.
class _DiskLedger extends TransactionProvider {
  final _disk = Zone.current;
  @override
  Future<CategoryMeta?> createTransactionCategory(CustomCategory category) =>
      _disk.run(() => super.createTransactionCategory(category));

  @override
  Future<void> editPlan(
    MoneySnapshot expected,
    void Function(MoneyPlan) edit, {
    DateTime? now,
    bool planningOnly = false,
  }) => _disk.run(
    () => super.editPlan(expected, edit, now: now, planningOnly: planningOnly),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(initTestStorage);
  late TransactionProvider ledger;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    ledger = _DiskLedger();
    await ledger.initialize();
  });
  tearDown(() => ledger.dispose());
  Future<void> seed({
    double salary = 20000,
    bool preset = false,
    DateTime? at,
  }) async {
    final date = at ?? DateTime.now();
    for (final row in [
      Income(
        amount: salary,
        description: 'Salary',
        category: 'salary',
        date: date,
      ),
      Income(
        amount: 10000,
        description: 'Earnings',
        category: 'investment',
        date: date,
        purpose: IncomePurpose.savings,
      ),
    ]) {
      expect(await ledger.addTransaction(row), isTrue);
    }
    final s = ledger.money(at: date);
    await ledger.editPlan(s, (p) {
      p.groups['home'] = 'Living';
      p.groups['trips'] = 'Transport';
      p.assign('food', 'home', s.window.start);
      p.assign('travel', 'trips', s.window.start);
      if (preset) {
        p.presets['College'] = {'food': 1500000, 'travel': 500000};
      } else {
        p.apply(s.window.start, {
          'food': salary >= 20000 ? 1500000 : 0,
          'travel': salary >= 20000 ? 300000 : 20000,
        });
      }
    }, now: date);
  }

  Future<void> mount(
    WidgetTester tester,
    Widget home, {
    bool dark = false,
    double scale = 1.6,
  }) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: ledger,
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
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String label) async {
    if (label == 'Organise categories' || label == 'Edit this month’s plan') {
      await t.tap(find.byTooltip('Plan tools'));
      await t.pumpAndSettle();
    }
    final f = find.text(label).last;
    if (find.text(label).evaluate().isEmpty) {
      await t.scrollUntilVisible(
        find.text(label),
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 22,
      );
    }
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  // Hive updates its in-memory view before its write future completes.
  // Wait for the provider's acknowledgement, pumping both real I/O and frames.
  Future<void> saveAndWait(WidgetTester t, String label) async {
    var saved = false;
    void onSaved() => saved = true;
    ledger.addListener(onSaved);
    try {
      final button = find.text(label).last;
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pump();
      for (var i = 0; i < 100 && !saved; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      expect(saved, isTrue);
      await t.pumpAndSettle();
    } finally {
      ledger.removeListener(onSaved);
    }
  }

  testWidgets(
    'negative cash without allocations is a shortfall, including on payday',
    (t) async {
      await t.runAsync(
        () => ledger.addTransaction(
          Expense(
            amount: 1940,
            description: 'Bus fare',
            category: ExpenseCategory.travel,
          ),
        ),
      );
      await mount(t, const MoneyPlanScreen(), scale: 1);
      expect(find.textContaining('Shortfall · Rs. 1,940.00'), findsOneWidget);
      expect(find.textContaining('Overallocated'), findsNothing);
      expect(find.textContaining('missing income'), findsOneWidget);
      await tap(t, 'Payday options');
      expect(find.textContaining('Shortfall · Rs. 1,940.00\n'), findsOneWidget);
      expect(find.textContaining('Unallocated · -'), findsNothing);
      expect(find.text('Plan this money'), findsOneWidget);
    },
  );

  testWidgets(
    'start with two categories and group them without a second allocation',
    (t) async {
      await t.runAsync(
        () => ledger.addTransaction(
          Income(amount: 20000, category: 'salary', description: 'Salary'),
        ),
      );
      await mount(t, const MoneyPlanScreen(), scale: 1);
      for (final name in ['Food', 'Travel']) {
        await tap(t, 'Add category');
        await tap(t, name);
        await t.enterText(find.byType(TextFormField).last, '1300.50');
        await saveAndWait(t, 'Save');
      }
      final start = ledger.money();
      expect(start.free, 1739900);
      await tap(t, 'Group categories');
      await tap(t, 'Food');
      await tap(t, 'Travel');
      await tap(t, 'New group');
      await t.enterText(find.byType(TextFormField).last, 'Day trips');
      await saveAndWait(t, 'Save');
      final end = ledger.money();
      expect(end.free, start.free);
      expect(end.everyday, start.everyday);
      final id = end.plan.membership['food']!;
      expect(end.plan.groups[id], 'Day trips');
      expect(end.plan.membership['travel'], id);
      expect(end.groupHeld(id), 260100);
      expect(
        t.getCenter(find.text('Savings')).dy,
        greaterThan(t.getSize(find.byType(Scaffold).first).height * .8),
      );
    },
  );

  testWidgets('a group opens the real expense editor and uses its stored ID', (
    t,
  ) async {
    await t.runAsync(() async {
      await ledger.addTransaction(
        Income(amount: 10000, category: 'salary', description: 'Salary'),
      );
      await ledger.editPlan(ledger.money(), (p) => p.groups['home'] = 'Home');
    });
    await mount(t, const MoneyPlanScreen(), scale: 1.0);
    await tap(t, 'Add category to Home');
    await tap(t, 'Add a custom category');
    expect(find.text('New category'), findsOneWidget);
    expect(find.text('Add place'), findsNothing);
    await t.enterText(
      find.byKey(const ValueKey('category-name-field')),
      'Kitchen',
    );
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('category-save')).hitTestable(),
      findsOneWidget,
    );
    await t.tap(find.byKey(const ValueKey('category-save')));
    for (
      var i = 0;
      i < 80 && find.text('Plan for Kitchen').evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.pumpAndSettle();
    expect(find.text('Plan for Kitchen'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).last, '5000');
    await saveAndWait(t, 'Save');
    final kitchen = CategoryRegistry.customByName('Kitchen')!;
    expect(ledger.recentCustomCategories, contains('Kitchen'));
    expect(ledger.money().categories[kitchen.id]!.left, 500000);
    expect(ledger.money().plan.membership[kitchen.id], 'home');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'fund a custom group, pick Food and type into a genuine empty amount',
    (t) async {
      await t.runAsync(
        () => ledger.addTransaction(
          Income(
            amount: 80000,
            category: 'salary',
            description: 'Salary',
            purpose: IncomePurpose.savings,
            savedMinor: 1000000,
          ),
        ),
      );
      await mount(t, const MoneyPlanScreen(), scale: 1);
      await tap(t, 'Add group');
      await t.enterText(find.byKey(const ValueKey('group-name-')), 'Household');
      await t.enterText(find.byKey(const ValueKey('group-amount')), '12000');
      await saveAndWait(t, 'Save group');
      expect(ledger.money().free, 5800000);
      await tap(t, 'Add category to Household');
      expect(
        find.byKey(const ValueKey('category-search-field')),
        findsOneWidget,
      );
      await tap(t, 'Food');
      final amount = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(EditableText),
      );
      final controller = t.widget<EditableText>(amount).controller;
      expect(controller.text, isEmpty);
      expect(find.text('0.00'), findsOneWidget);
      await t.showKeyboard(amount);
      for (final digit in ['5', '0']) {
        t.testTextInput.enterText(controller.text + digit);
        await t.pump();
      }
      expect(controller.text, '50');
      await saveAndWait(t, 'Save');
      final after = ledger.money();
      expect(after.categories['food']!.target, 5000);
      expect(after.groupFunds.values.single, 1195000);
      expect(after.free, 5800000);
      final breakdown = find.byKey(const ValueKey('plan-breakdown'));
      await t.scrollUntilVisible(
        breakdown,
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.tap(breakdown);
      await t.pumpAndSettle();
      expect(find.text('Left to divide in groups'), findsOneWidget);
      expect(find.text('Held in categories'), findsOneWidget);
      expect(find.textContaining('11,950.00'), findsWidgets);
      expect(find.text('Available for spending'), findsOneWidget);
      Navigator.pop(t.element(find.text('Balance breakdown')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('move money both ways within a group without editing targets', (
    t,
  ) async {
    await t.runAsync(() => seed());
    await mount(t, const MoneyPlanScreen(), scale: 1);
    final before = ledger.money();
    await tap(t, 'Food');
    await tap(t, 'Move money');
    await tap(t, 'Return to group · Living');
    await t.enterText(find.byType(TextFormField).first, '100.50');
    await saveAndWait(t, 'Save');
    final held = ledger.money();
    expect(held.free, before.free);
    expect(held.categories['food']!.target, 1500000);
    expect(held.categories['food']!.left, 1489950);
    expect(held.groupFunds['home'], 10050);
    await tap(t, 'Food');
    await tap(t, 'Move money');
    final source = find.textContaining('From group · Living');
    await t.ensureVisible(source);
    await t.pumpAndSettle();
    await t.tap(source);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, '100.51');
    await tap(t, 'Save');
    expect(find.text('Choose a smaller amount'), findsOneWidget);
    await t.enterText(find.byType(TextFormField).first, '100.50');
    await saveAndWait(t, 'Save');
    final after = ledger.money();
    expect(after.free, before.free);
    expect(after.categories['food']!.left, 1500000);
    expect(after.groupFunds['home'] ?? 0, 0);
    expect(after.everyday, before.everyday);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'choose a group preset on a narrow screen and stop over-allocation',
    (t) async {
      await t.runAsync(
        () => ledger.addTransaction(
          Income(amount: 1200, category: 'salary', description: 'Salary'),
        ),
      );
      await mount(t, const MoneyPlanScreen(), dark: true);
      await tap(t, 'Add group');
      await tap(t, 'Home');
      await t.enterText(find.byKey(const ValueKey('group-amount')), '1201');
      await tap(t, 'Save group');
      expect(find.text('Use less or add income first'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('group-amount')), '1200');
      await saveAndWait(t, 'Save group');
      expect(ledger.money().free, 0);
      expect(ledger.money().categories['food']!.left, 40000);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'an uneven preset can leave cash in the group and a transfer can be undone',
    (t) async {
      await t.runAsync(
        () => ledger.addTransaction(
          Income(amount: 10000, category: 'salary', description: 'Salary'),
        ),
      );
      await mount(t, const MoneyPlanScreen(), scale: 1);
      await tap(t, 'Add group');
      await tap(t, 'Home');
      await t.enterText(find.byKey(const ValueKey('group-amount')), '9000');
      await t.pumpAndSettle();
      await tap(t, 'Change split');
      final food = find.byKey(const ValueKey('split-food'));
      await t.enterText(food, '4250');
      await t.pumpAndSettle();
      await tap(t, 'Save group');
      expect(find.textContaining('Reduce the split'), findsOneWidget);
      expect(ledger.money().free, 1000000);
      await t.enterText(food, '2450.75');
      await t.pumpAndSettle();
      await saveAndWait(t, 'Save group');
      final split = ledger.money();
      expect(split.groupFunds.values.single, 54925);
      expect(split.categories['food']!.left, 245075);
      expect(split.free, 100000);
      await tap(t, 'Food');
      await tap(t, 'Move money');
      await tap(t, 'Return to group · Home');
      await t.enterText(find.byType(TextFormField).first, '100.50');
      await saveAndWait(t, 'Save');
      expect(ledger.money().groupFunds.values.single, 64975);
      await saveAndWait(t, 'Undo');
      final after = ledger.money();
      expect(after.groupFunds.values.single, 54925);
      expect(after.categories['food']!.left, 245075);
      expect(after.free, split.free);
      expect(after.everyday, split.everyday);
      expect(t.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets('List, tree and savings on a small phone, dark=$dark', (
      t,
    ) async {
      await t.runAsync(() => seed());
      await mount(t, const MoneyPlanScreen(), dark: dark);
      expect(find.textContaining('Unallocated ·'), findsOneWidget);
      await tap(t, 'Organise categories');
      await t.scrollUntilVisible(
        find.textContaining('Left in categories ·'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Left in categories ·'), findsOneWidget);
      await tap(t, 'Living');
      expect(find.text('Food'), findsNothing);
      await tap(t, 'Living');
      await tap(t, 'Food');
      expect(find.text('Move to group'), findsOneWidget);
      await tap(t, 'Move to group');
      Navigator.pop(t.element(find.text('Move to group').last));
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView).first, const Offset(0, 1500));
      await t.pumpAndSettle();
      await tap(t, 'Savings');
      await tap(t, 'Add savings pot');
      await tap(t, 'Save');
      expect(find.text('Enter a name'), findsOneWidget);
      await tap(t, 'Cancel');
      await t.drag(find.byType(ListView).first, const Offset(0, 1500));
      await t.pumpAndSettle();
      expect(find.text('Investments'), findsNothing);
      await tap(t, 'Add money');
      await t.enterText(find.byType(TextFormField).first, '2001');
      await tap(t, 'Save');
      expect(find.text('Choose a smaller amount'), findsOneWidget);
      await tap(t, 'Cancel');
    });
  }
  testWidgets(
    'reopening an applied plan replaces targets without allocating the payday twice',
    (t) async {
      await t.runAsync(() => seed());
      await mount(t, const MoneyPlanScreen(), scale: 1.0);
      final before = ledger.money();
      await tap(t, 'Edit this month’s plan');
      final field = find.byKey(const ValueKey('food'));
      await t.enterText(field, '12500');
      await t.pumpAndSettle();
      await saveAndWait(t, 'Save');
      final after = ledger.money();
      expect(after.categories['food']!.target, 1250000);
      expect(after.free, before.free + 250000);
      expect(after.month.applied, isTrue);
      await tap(t, 'Edit this month’s plan');
      expect(
        t
            .widget<TextField>(
              find.descendant(of: field, matching: find.byType(TextField)),
            )
            .controller!
            .text,
        startsWith('12500'),
      );
      await tap(t, 'Cancel');
    },
  );
  testWidgets(
    'an old reserve can still be released without creating new investments',
    (t) async {
      await t.runAsync(() async {
        await seed();
        await ledger.addTransaction(
          Income(
            amount: 1200,
            description: 'Reserve',
            category: 'salary',
            purpose: IncomePurpose.investing,
          ),
        );
      });
      await mount(t, const MoneyPlanScreen(tab: 2), scale: 1.2);
      expect(ledger.money().pots[investmentPot], 120000);
      expect(ledger.money().principal, 0);
      await tap(t, 'Earlier investments');
      final release = find.textContaining('Release reserve ·');
      await t.ensureVisible(release);
      await t.pumpAndSettle();
      await t.tap(release);
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextFormField).first, '300');
      await saveAndWait(t, 'Save');
      expect(ledger.money().pots[investmentPot], 90000);
      expect(ledger.money().principal, 0);
    },
  );
  testWidgets(
    'top up applies only the difference and leaves the saved preset unchanged',
    (t) async {
      await t.runAsync(() async {
        final today = ledger.money().window.start;
        final previous = today.subtract(const Duration(days: 1));
        await seed(at: previous);
        await ledger.editPlan(ledger.money(), (p) {
          p.presets['Home split'] = {'food': 1500000, 'travel': 300000};
        });
        await ledger.addTransaction(
          Expense(
            amount: 500,
            category: ExpenseCategory.food,
            description: 'Rice',
            date: previous,
          ),
        );
      });
      final before = ledger.money();
      expect(before.categories['food']!.carried, 1450000);
      await mount(t, const MoneyPlanScreen(payday: true), scale: 1.2);
      await tap(t, 'Choose a saved preset');
      await tap(t, 'Home split');
      await tap(t, 'Top up to targets');
      expect(find.text('Amounts to add after carryover'), findsOneWidget);
      expect(ledger.money().month.applied, isFalse);
      await tap(t, 'Top up to targets');
      expect(find.text('Amounts to add after carryover'), findsNothing);
      await tap(t, 'Top up to targets');
      await saveAndWait(t, 'Apply plan');
      final after = ledger.money();
      expect(after.categories['food']!.left, 1500000);
      expect(after.categories['travel']!.left, 300000);
      expect(after.free, before.free - 50000);
      expect(after.plan.presets['Home split']!['food'], 1500000);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('fixed preset previews a shortage before accepting edits', (
    t,
  ) async {
    await t.runAsync(() => seed(salary: 18000, preset: true));
    await mount(t, const MoneyPlanScreen(payday: true), scale: 1.2);
    await tap(t, 'Choose a saved preset');
    await tap(t, 'College');
    expect(find.textContaining('Short by'), findsOneWidget);
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Apply plan'))
          .onPressed,
      isNull,
    );
    await tap(t, 'Edit amounts');
    await t.enterText(find.byType(TextFormField).first, '12000');
    await t.pumpAndSettle();
    expect(find.textContaining('Left over'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(ledger.money().month.applied, isFalse);
  });
  Expense purchase(double amount, {DateTime? date}) => Expense(
    amount: amount,
    category: ExpenseCategory.travel,
    description: 'Bus',
    date: date,
  );
  Future<PurchaseDecision?> prompt(WidgetTester t, Expense expense) =>
      chooseFunding(t.element(find.byType(Scaffold).first), ledger, expense);
  testWidgets('only the confirmed Rs. 300 may leave savings', (t) async {
    await t.runAsync(() => seed(salary: 200));
    await mount(t, const Scaffold(), dark: true);
    final row = purchase(500);
    final first = prompt(t, row);
    await t.pumpAndSettle();
    final option = find.textContaining('from Savings');
    await t.tap(option);
    await t.pumpAndSettle();
    expect(find.textContaining('9,700'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(await first, isNull);
    expect(ledger.money().protected, 1000000);
    final second = prompt(t, row);
    await t.pumpAndSettle();
    await t.tap(option);
    await t.pumpAndSettle();
    await tap(t, 'Use savings');
    final decision = await second;
    expect(decision!.cover!.draw, 30000);
    await t.runAsync(
      () => ledger.addTransaction(row.copyWith(cover: decision.cover)),
    );
    expect(ledger.money().protected, 970000);
    expect(ledger.money().shortfall, 0);
  });
  testWidgets('all funding options appear in order, including unresolved', (
    t,
  ) async {
    await t.runAsync(() => seed());
    await mount(t, const Scaffold(), scale: 1);
    final result = prompt(t, purchase(3500));
    await t.pumpAndSettle();
    final positions = [
      'Use unallocated',
      'from Food',
      'from Savings',
      'Record and resolve',
    ].map((s) => t.getTopLeft(find.textContaining(s)).dy).toList();
    expect(positions, orderedEquals([...positions]..sort()));
    await tap(t, 'Record and resolve later');
    expect((await result)!.cover, isNull);
  });
  testWidgets('backdating cannot spend the same carry twice', (t) async {
    final prior = ledger.money().window.start.subtract(const Duration(days: 2));
    await t.runAsync(() async {
      await seed(salary: 200, at: prior);
      await ledger.addTransaction(purchase(200));
    });
    await mount(t, const Scaffold());
    final result = prompt(t, purchase(200, date: prior));
    await t.pumpAndSettle();
    expect(
      find.textContaining('is ${planMoney(Currency.rs, 20000)} short'),
      findsOneWidget,
    );
    await tap(t, 'Cancel');
    expect(await result, isNull);
  });
}
