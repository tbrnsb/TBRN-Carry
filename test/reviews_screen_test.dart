import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/reviews/reviews_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_viewports.dart';

class _Ledger extends TransactionProvider {
  _Ledger(this.entries);
  final List<Transaction> entries;

  @override
  List<Transaction> allLiveMyLedgerTransactions() => entries;

  @override
  MoneyPlan planFor(Currency currency) => MoneyPlan(currency);
}

void main() {
  testWidgets(
    'annual chart compares active, empty and loss months and opens exact receipts',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final ledger = _Ledger([
        Income(
          amount: 1000,
          category: 'salary',
          description: 'January salary',
          date: DateTime(2025, 1, 5),
        ),
        Expense(
          amount: 110,
          category: ExpenseCategory.food,
          description: 'March groceries',
          date: DateTime(2025, 3, 1),
        ),
      ]);
      addTearDown(ledger.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider<TransactionProvider>.value(
          value: ledger,
          child: MaterialApp(
            theme: AppTheme.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: ReviewsScreen(
              annual: true,
              initialDate: DateTime(2025),
              annualCalendar: CivilCalendar.ad,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final name in ['February', 'March']) {
        final mark = find.byKey(ValueKey('review-month-$name 2025'));
        await tester.scrollUntilVisible(mark, 160);
        await tester.pumpAndSettle();
        await tester.tap(mark);
        await tester.pumpAndSettle();
        if (name == 'February') {
          expect(find.text('No entries this month'), findsOneWidget);
        }
      }
      final amount = find.text('Spending').last;
      await tester.ensureVisible(amount);
      await tester.pumpAndSettle();
      await tester.tap(amount);
      await tester.pumpAndSettle();
      expect(find.text('March groceries'), findsOneWidget);
      expect(find.text('January salary'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('review totals open their exact receipts on a narrow screen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    usePhoneLayout(tester, TestViewports.phoneSmall);
    final date = DateTime(2026, 3, 30);
    final ledger = _Ledger([
      Income(
        amount: 1000,
        category: 'salary',
        description: 'Ostervale salary',
        date: date,
      ),
      Expense(
        amount: 80,
        category: ExpenseCategory.food,
        description: 'Brindlecombe grocery',
        date: date,
      ),
      Expense(
        amount: 50,
        category: ExpenseCategory.food,
        description: 'Outside reporting period',
        date: DateTime(2026, 4, 1),
      ),
    ]);
    addTearDown(ledger.dispose);
    addTearDown(() {
      CivilCalendar.display = CivilCalendar.ad;
      BudgetCalendar.current = BudgetCalendar();
    });
    await tester.pumpWidget(
      ChangeNotifierProvider<TransactionProvider>.value(
        value: ledger,
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.6),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: ReviewsScreen(initialDate: date),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('March 2026'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('Spending').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spending').first);
    await tester.pumpAndSettle();
    expect(find.text('Supporting records'), findsOneWidget);
    expect(find.text('Brindlecombe grocery'), findsOneWidget);
    expect(find.text('Ostervale salary'), findsNothing);
    expect(find.text('Outside reporting period'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Export PDF'));
    await tester.pumpAndSettle();
    expect(find.text('Export PDF'), findsOneWidget);
    expect(find.text('Save PDF'), findsOneWidget);
    expect(find.text('Share PDF'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
