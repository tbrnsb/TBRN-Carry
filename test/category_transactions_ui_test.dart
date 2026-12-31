import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/category_transactions_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

typedef Seeded = ({
  TransactionProvider transactions,
  SettingsProvider settings,
});

/// Loads the current month (which also fills the all-transactions cache) and
/// writes [rows]. Every Hive write runs in real async, as it must in a widget
/// test; the screen below only reads.
Future<Seeded> seed(WidgetTester tester, List<Transaction> rows) async {
  final now = DateTime.now();
  late TransactionProvider transactions;
  late SettingsProvider settings;

  await tester.runAsync(() async {
    transactions = TransactionProvider();
    await transactions.loadTransactionsForMonth(now.year, now.month);
    for (final row in rows) {
      await transactions.addTransaction(row);
    }
    settings = SettingsProvider();
    await settings.load();
  });

  addTearDown(transactions.dispose);
  addTearDown(settings.dispose);
  return (transactions: transactions, settings: settings);
}

Widget appOf(Seeded seeded, Widget home) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: seeded.transactions,
      ),
      ChangeNotifierProvider<SettingsProvider>.value(value: seeded.settings),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home,
    ),
  );
}

Expense food(
  double amount,
  String description,
  DateTime date, {
  String? custom,
}) {
  return Expense(
    amount: amount,
    category: custom == null ? ExpenseCategory.food : ExpenseCategory.other,
    customCategoryName: custom,
    description: description,
    date: date,
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    CategoryRegistry.setCustomCategories(const []);
  });

  tearDown(() {
    CategoryRegistry.setCustomCategories(const []);
  });

  testWidgets('the category row lists this month, then the whole history', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime.now();
    final lunch = food(300, 'Lunch', DateTime(now.year, now.month, 10, 13));
    final dinner = food(200, 'Dinner', DateTime(now.year, now.month, 10, 20));
    final oldLunch = food(
      100,
      'Old lunch',
      DateTime(now.year, now.month - 1, 15),
    );
    final taxi = Expense(
      amount: 50,
      category: ExpenseCategory.travel,
      description: 'Taxi',
      date: DateTime(now.year, now.month, 11),
    );

    final seeded = await seed(tester, [lunch, dinner, oldLunch, taxi]);
    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: lunch)));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('transaction-category-tile')));
    await settleUi(tester);

    expect(find.byType(CategoryTransactionsScreen), findsOneWidget);
    expect(find.text('Lunch'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget);
    expect(
      find.text('Old lunch'),
      findsNothing,
      reason: 'the default month is the month the row came from',
    );
    expect(find.text('Taxi'), findsNothing, reason: 'a different category');

    // Header: total, count and average over the rows shown.
    expect(find.text('Rs. 500.00'), findsOneWidget);
    expect(find.text('2 transactions, Rs. 250.00 average'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('category-period-all')));
    await settleUi(tester);

    expect(find.text('Old lunch'), findsOneWidget);
    expect(find.text('Rs. 600.00'), findsOneWidget);
    expect(find.text('3 transactions, Rs. 200.00 average'), findsOneWidget);

    await tester.pageBack();
    await settleUi(tester);

    expect(find.byType(ExpenseDetailScreen), findsOneWidget);
    expect(find.byType(CategoryTransactionsScreen), findsNothing);
  });

  testWidgets('a custom category is listed under the name it shows', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    CategoryRegistry.setCustomCategories([
      const CustomCategory(name: 'Coffee'),
    ]);
    final now = DateTime.now();
    final latte = food(
      120,
      'Latte',
      DateTime(now.year, now.month, 10),
      custom: 'Coffee',
    );
    final chai = food(
      80,
      'Chai',
      DateTime(now.year, now.month, 10),
      custom: 'Tea',
    );

    final seeded = await seed(tester, [latte, chai]);
    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: latte)));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('transaction-category-tile')));
    await settleUi(tester);

    expect(find.byType(CategoryTransactionsScreen), findsOneWidget);
    expect(find.text('Latte'), findsOneWidget);
    expect(find.text('Chai'), findsNothing);
    expect(find.text('Coffee'), findsWidgets);
    expect(find.text('No transactions in Coffee yet'), findsNothing);
  });

  testWidgets('an empty category says so instead of showing a blank list', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime.now();
    final taxi = Expense(
      amount: 50,
      category: ExpenseCategory.travel,
      description: 'Taxi',
      date: DateTime(now.year, now.month, 11),
    );
    final seeded = await seed(tester, [taxi]);

    await tester.pumpWidget(
      appOf(
        seeded,
        CategoryTransactionsScreen(
          meta: CategoryRegistry.metaFor(ExpenseCategory.food),
          isIncome: false,
          initialMonth: now,
        ),
      ),
    );
    await settleUi(tester);

    expect(find.text('No transactions in Food yet'), findsOneWidget);
  });

  testWidgets('income opens its own category history', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime.now();
    final pay = Income(
      amount: 2000,
      category: 'salary',
      description: 'Pay',
      date: DateTime(now.year, now.month, 5),
    );
    final lunch = food(100, 'Lunch', DateTime(now.year, now.month, 6));

    final seeded = await seed(tester, [pay, lunch]);
    await tester.pumpWidget(appOf(seeded, IncomeDetailScreen(income: pay)));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('transaction-category-tile')));
    await settleUi(tester);

    expect(find.byType(CategoryTransactionsScreen), findsOneWidget);
    expect(find.text('Pay'), findsOneWidget);
    expect(find.text('Lunch'), findsNothing);
    expect(find.text('+Rs. 2,000.00'), findsOneWidget);
  });

  testWidgets('the category row says what the tap will show', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final semantics = tester.ensureSemantics();
    final now = DateTime.now();
    final lunch = food(300, 'Lunch', DateTime(now.year, now.month, 10));
    final seeded = await seed(tester, [lunch]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: lunch)));
    await settleUi(tester);

    // The row's own node, not a descendant's: `bySemanticsLabel` searches
    // widgets, and the label is merged onto the row's button node.
    expect(
      tester
          .getSemantics(find.byKey(const ValueKey('transaction-category-tile')))
          .label,
      'Show all Food transactions',
    );

    semantics.dispose();
  });
}
