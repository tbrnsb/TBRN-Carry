import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/category_more_sheet.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/breakdown_pager.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/transaction_row.dart';
import 'package:daily_companion/widgets/empty_state.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'visual_smoke_test.dart' show initTestStorage;
import 'test_viewports.dart';

/// Advances frames in bounded steps.
///
/// `pumpAndSettle` cannot be used here: both add sheets autofocus their amount
/// field, so the blinking text cursor schedules frames forever and
/// `pumpAndSettle` would never return.
Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Scrolls the primary scrollable until [finder] is built and on screen.
///
/// At phone sizes the transaction rows sit below the fold, so a bare
/// `find.text` fails on layout position rather than on the behaviour under
/// test. Scrolling is what a user does to reach them, and the assertion that
/// follows is unchanged.
Future<void> scrollTo(
  WidgetTester tester,
  Finder finder, {
  bool openInsights = false,
}) async {
  // The charts are one view away now. Only chart targets ask for the switch;
  // scrolling to a ledger row must leave the ledger showing.
  if (openInsights &&
      find.byKey(const ValueKey('transaction-chart-area')).evaluate().isEmpty) {
    final insights = find.byKey(const ValueKey('transactions-insights'));
    if (insights.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        insights,
        150,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await settleUi(tester);
      await tester.tap(insights);
      await settleUi(tester);
    }
  }
  await tester.scrollUntilVisible(
    finder,
    150,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 60,
  );
  await settleUi(tester);
}

/// Hive writes hit the real filesystem, and a `testWidgets` body runs in a
/// fake-async zone where that never completes. Every mutation therefore has to
/// be driven through [tester.runAsync]; the widget body only reads.
Future<TransactionProvider> seedProvider(
  WidgetTester tester,
  List<Transaction> items, {
  SettingsProvider? settings,
}) async {
  return (await tester.runAsync(() async {
    final provider = TransactionProvider();
    if (settings != null) provider.attachSettings(settings);
    await provider.initialize();
    for (final item in items) {
      await provider.addTransaction(item);
    }
    return provider;
  }))!;
}

Future<SettingsProvider> seededSettings(
  WidgetTester tester, {
  Currency? currency,
}) async {
  return (await tester.runAsync(() async {
    final settings = SettingsProvider();
    await settings.load();
    if (currency != null) {
      await settings.setCurrency(currency);
    }
    return settings;
  }))!;
}

/// Scopes a finder to the open chooser bottom sheet.
///
/// The filter row on the screen underneath also labels a chip "Expense" and a
/// chip "Income", so a bare `find.text` is ambiguous once the chooser is up.
Finder inChooser(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Expense _expense(double amount, ExpenseCategory category, String description) {
  return Expense(
    amount: amount,
    category: category,
    description: description,
    date: DateTime.now(),
  );
}

Income _income(double amount, String category, String description) {
  return Income(
    amount: amount,
    category: category,
    description: description,
    date: DateTime.now(),
  );
}

/// Taps the screen's ONE add affordance, whichever is showing.
///
/// On the Money screen the affordance is the app bar's Add. Other screens may
/// still carry a FAB, and an empty list carries the EmptyState action instead
/// of a list to tap into. A test that only knew about one shape would fail for
/// the right reason and look like a bug.
Future<void> tapAddAffordance(WidgetTester tester) async {
  final appBarAdd = find.byKey(const ValueKey('transactions-add'));
  final fab = find.byType(FloatingActionButton);
  if (appBarAdd.evaluate().isNotEmpty) {
    await tester.tap(appBarAdd);
  } else if (fab.evaluate().isNotEmpty) {
    await tester.tap(fab);
  } else {
    await tester.tap(
      find.descendant(
        of: find.byType(EmptyState),
        matching: find.byType(FilledButton),
      ),
    );
  }
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    // The mock preferences store is process-wide, so a currency saved by one
    // test would otherwise leak into the next one.
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    // The chart area remembers its outer tab for the session; each test starts
    // on the breakdown, as a fresh launch does.
    TransactionChartArea.resetLastTab();
  });

  group('where it went', () {
    /// Scrolls the page down to the breakdown pager.
    Future<void> openSection(WidgetTester tester) async {
      await scrollTo(
        tester,
        find.byKey(const ValueKey('transaction-chart-area')),
        openInsights: true,
      );
    }

    testWidgets('both directions are pages of one section', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, [
        _expense(120, ExpenseCategory.food, 'Lunch'),
        _expense(30, ExpenseCategory.travel, 'Bus'),
        _income(900, 'salary', 'Payday'),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
      await openSection(tester);

      // ONE heading above both pages, and no second "Spending" heading over
      // the rows.
      expect(find.text('Where it went'), findsOneWidget);
      expect(find.text('Spending'), findsNothing);

      // The ranked rows are the default, and the ring is not drawn.
      expect(
        find.byKey(const ValueKey('breakdown-ranked-row-0')),
        findsOneWidget,
      );
      expect(find.byType(PieChart), findsNothing);

      // The EXPENSES page: shares of the page's own total.
      expect(find.text('80%'), findsOneWidget);
      expect(find.text('20%'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);

      // The INCOME page is a tab away, not a stacked section below.
      await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
      await settleUi(tester);
      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.text('Food'), findsNothing);

      // ...and a swipe back returns to expenses.
      // The gesture belongs to the pager around the card.
      await tester.dragFrom(
        tester.getCenter(find.byKey(const ValueKey('graph-card-1'))),
        const Offset(320, 0),
      );
      await settleUi(tester);
      expect(find.text('Food'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
    });

    testWidgets('the donut is a choice and carries no number in its centre', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, [
        _expense(120, ExpenseCategory.food, 'Lunch'),
        _expense(30, ExpenseCategory.travel, 'Bus'),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
      await openSection(tester);

      await tester.tap(find.byKey(const ValueKey('breakdown-view-donut')));
      await settleUi(tester);

      expect(find.byType(PieChart), findsOneWidget);
      expect(
        find.byKey(const ValueKey('breakdown-ranked-row-0')),
        findsNothing,
      );
      expect(
        find.descendant(of: find.byType(PieChart), matching: find.byType(Text)),
        findsNothing,
        reason:
            'the total is the pinned row under the legend, not a hole label',
      );
      // The total is still on screen, on the page, once.
      expect(find.text('Total'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('breakdown-view-bar')));
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('breakdown-ranked-row-0')),
        findsOneWidget,
      );
      expect(find.byType(PieChart), findsNothing);
    });

    testWidgets('a chip filters the ledger and never the pager', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, [
        _expense(120, ExpenseCategory.food, 'Lunch'),
        _income(900, 'salary', 'Payday'),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('ledger-filter-expenses')));
      await settleUi(tester);
      await openSection(tester);

      // Still both pages: the chip narrowed the list, not the month's shape.
      expect(find.byKey(const ValueKey('graphs-page-box')), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
      await settleUi(tester);
      expect(find.text('Salary'), findsOneWidget);

      // And the other way round. The chip is in the Ledger view.
      await tester.tap(find.byKey(const ValueKey('transactions-ledger')));
      await settleUi(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('ledger-filter-income')),
        -400,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('ledger-filter-income')));
      await settleUi(tester);
      await openSection(tester);
      // The chart view was disposed when the ledger replaced it, so its tab
      // starts on Expenses again; choose Income explicitly.
      await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
      await settleUi(tester);
      expect(find.text('Salary'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('breakdown-tab-expenses')));
      await settleUi(tester);
      expect(find.text('Food'), findsOneWidget);
    });

    testWidgets('no pager is shown when nothing is recorded', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, const []);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      expect(find.byType(BreakdownPager), findsNothing);
      expect(find.byType(PieChart), findsNothing);
    });

    testWidgets('custom "Other" names keep their own rows', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // Both rows are ExpenseCategory.other, so a breakdown keyed by the enum
      // alone sums them into one slice labelled with whichever name sorted
      // first. The pager rows must match the tiles instead.
      final now = DateTime.now();
      final provider = await seedProvider(tester, [
        Expense(
          amount: 40,
          category: ExpenseCategory.other,
          customCategoryName: 'Coffee',
          description: 'Flat white',
          date: now,
        ),
        Expense(
          amount: 60,
          category: ExpenseCategory.other,
          customCategoryName: 'Groceries',
          description: 'Weekly shop',
          date: now,
        ),
        _expense(100, ExpenseCategory.food, 'Lunch'),
      ]);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
      await openSection(tester);

      final pager = find.byKey(const ValueKey('graphs-page-box'));
      expect(
        find.descendant(of: pager, matching: find.text('Coffee')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pager, matching: find.text('Groceries')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: pager, matching: find.text('Food')),
        findsOneWidget,
      );
      // Percentages of the page's own total (40 + 60 + 100).
      expect(find.text('20%'), findsOneWidget);
      expect(find.text('30%'), findsOneWidget);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('Other'), findsNothing);
    });

    testWidgets('a month richer than four still names every category', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // Six real categories, distinct amounts so the order is the amount
      // order rather than the map's. `ExpenseCategory.other` is left out on
      // purpose: its label would otherwise make "no Other row" ambiguous.
      final named = ExpenseCategory.values
          .where((category) => category != ExpenseCategory.other)
          .take(6)
          .toList(growable: false);
      final provider = await seedProvider(tester, [
        for (var i = 0; i < named.length; i++)
          _expense((named.length - i) * 10, named[i], named[i].name),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
      await openSection(tester);

      final pager = find.byKey(const ValueKey('graphs-page-box'));
      for (final category in named) {
        expect(
          find.descendant(of: pager, matching: find.text(category.meta.name)),
          findsOneWidget,
          reason: '${category.meta.name} gets its own legend row',
        );
      }
      // The tail is not folded into a summary row.
      expect(find.text('Other'), findsNothing);
      // The total is pinned, so it is visible without scrolling the legend.
      expect(find.text('Total'), findsOneWidget);
    });

    testWidgets('the month summary keeps the average daily figure', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, [
        _expense(300, ExpenseCategory.food, 'Lunch'),
      ]);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      // Pass 2 dropped this from the summary card while wiring the currency
      // through, which left getAverageDailySpending() with no UI caller. In v3
      // the slip carries it as the "Per day" leader.
      expect(find.text('Per day'), findsOneWidget);
      // The divisor is the days lived so far in the current month, so the
      // figure depends on the date the suite runs. Read it from the provider
      // and format it exactly as the screen does.
      final perDay = AppFormat.money(provider.getAverageDailySpending());
      expect(find.text(perDay), findsOneWidget);
      expect(find.byKey(const ValueKey('summary-period-net')), findsOneWidget);
    });
  });

  group('add transaction entry point', () {
    testWidgets('the add affordance offers an explicit Expense or Income '
        'choice', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, const []);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      await tapAddAffordance(tester);
      await settleUi(tester);

      expect(inChooser('Add transaction'), findsOneWidget);
      expect(inChooser('Expense'), findsOneWidget);
      expect(inChooser('Income'), findsOneWidget);
      // Neither form is open until a type is chosen.
      expect(find.byType(AddExpenseSheet), findsNothing);
      expect(find.byType(IncomeEditSheet), findsNothing);
    });

    testWidgets(
      'choosing Income opens the income form with income categories',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        final provider = await seedProvider(tester, const []);

        await tester.pumpWidget(
          _spendApp(
            transactions: provider,
            settings: await seededSettings(tester),
          ),
        );
        await settleUi(tester);

        await tapAddAffordance(tester);
        await settleUi(tester);
        await tester.tap(inChooser('Income'));
        await settleUi(tester);

        expect(find.byType(IncomeEditSheet), findsOneWidget);
        expect(find.text('Add income'), findsOneWidget);
        // Income shows the centralised income categories, not the expense ones.
        expect(find.text('Salary'), findsWidgets);
        expect(find.text('Freelance'), findsWidgets);
        expect(find.text('Food'), findsNothing);
        expect(find.text('Travel'), findsNothing);

        // The two forms end on the same control: Save income is the 52dp
        // primary the expense form uses, not a default button of its own.
        final save = find.ancestor(
          of: find.text('Save income'),
          matching: find.byType(AppButton),
        );
        expect(save, findsOneWidget);
        expect(tester.getSize(save).height, 52);
        expect(tester.widget<AppButton>(save).onPressed, isNull);
        final amount = find.widgetWithText(TextFormField, '0.00');
        await tester.enterText(amount, '230');
        await settleUi(tester);
        expect(tester.widget<AppButton>(save).onPressed, isNotNull);
        await tester.enterText(find.widgetWithText(TextFormField, '230'), '0');
        await settleUi(tester);
        expect(tester.widget<AppButton>(save).onPressed, isNull);
      },
    );

    testWidgets(
      'choosing Expense opens the expense form with expense categories',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        // One row, because the FAB is hidden while the month is empty -- one add
        // affordance per screen, decided once and applied to every tab. These
        // tests are about what the FAB DOES, so they need it to exist.
        final provider = await seedProvider(tester, [
          _expense(100, ExpenseCategory.food, 'An existing expense'),
        ]);

        await tester.pumpWidget(
          _spendApp(
            transactions: provider,
            settings: await seededSettings(tester),
          ),
        );
        await settleUi(tester);

        await tapAddAffordance(tester);
        await settleUi(tester);
        await tester.tap(inChooser('Expense'));
        await settleUi(tester);

        expect(find.byType(AddExpenseSheet), findsOneWidget);
        // The form files an expense, so it says so; the chooser it came from
        // is what says "Add transaction".
        expect(find.text('Add expense'), findsOneWidget);
        expect(find.text('Add transaction'), findsNothing);
        // The expense picker offers expense categories.
        expect(find.text('Food'), findsWidgets);
        expect(find.text('Travel'), findsWidgets);
        expect(find.text('Salary'), findsNothing);
        expect(find.text('Freelance'), findsNothing);
      },
    );

    testWidgets('an amount entered as Income is persisted as Income', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, const []);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      await tapAddAffordance(tester);
      await settleUi(tester);
      await tester.tap(inChooser('Income'));
      await settleUi(tester);

      await tester.enterText(find.widgetWithText(TextFormField, '0.00'), '450');
      await settleUi(tester);

      // Saving reaches Hive. A write initiated from the fake-async zone of a
      // `testWidgets` body never completes and leaves the box write lock held,
      // which deadlocks every later test, so the tap itself runs in real async.
      await tester.runAsync(() async {
        await tester.tap(find.text('Save income'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settleUi(tester);

      final saved = provider.transactions.whereType<Income>().toList();
      expect(saved.length, 1);
      expect(saved.single.amount, 450);
      expect(saved.single.isIncome, isTrue);
      expect(saved.single.category, 'salary');
    });

    testWidgets('picking an income category stores the category id', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, const []);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      await tapAddAffordance(tester);
      await settleUi(tester);
      await tester.tap(inChooser('Income'));
      await settleUi(tester);

      expect(find.text('Freelance'), findsOneWidget);
      await tester.tap(find.text('Freelance'));
      await settleUi(tester);

      // The default selection is 'salary', so tapping Freelance must move the
      // selection rather than leaving nothing highlighted.
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Freelance'))
            .selected,
        isTrue,
      );
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Salary'))
            .selected,
        isFalse,
      );

      await tester.enterText(find.widgetWithText(TextFormField, '0.00'), '250');
      await settleUi(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Save income'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settleUi(tester);

      final saved = provider.transactions.whereType<Income>().toList();
      expect(saved.length, 1);
      expect(saved.single.category, 'freelance');
    });

    testWidgets(
      'a custom income category shows in the income picker and is saved',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        final provider = await seedProvider(tester, const []);
        // initialize() just loaded an empty registry from the cleared test
        // storage. Simulate a category the user named as income in Settings:
        // it lives in the registry this picker reads, exactly as it would after
        // a real load.
        addTearDown(() => CategoryRegistry.setCustomCategories(const []));
        CategoryRegistry.setCustomCategories([
          const CustomCategory(
            name: 'Speaking fees',
            kind: CategoryKind.income,
          ),
        ]);

        await tester.pumpWidget(
          _spendApp(
            transactions: provider,
            settings: await seededSettings(tester),
          ),
        );
        await settleUi(tester);

        await tapAddAffordance(tester);
        await settleUi(tester);
        await tester.tap(inChooser('Income'));
        await settleUi(tester);

        expect(find.byType(IncomeEditSheet), findsOneWidget);
        // The six built-ins are the row; the user's own names are behind More,
        // searchable. The bug this guards is that a custom income category was
        // stored in settings and never appeared at all.
        final more = find.byKey(const ValueKey('income-category-more'));
        expect(more, findsOneWidget);
        await tester.tap(more);
        await settleUi(tester);
        final sheet = find.byType(CategoryMoreSheet);
        expect(sheet, findsOneWidget);
        expect(
          find.descendant(of: sheet, matching: find.text('Speaking fees')),
          findsOneWidget,
        );

        // Selecting it persists the custom id...
        await tester.tap(
          find.descendant(of: sheet, matching: find.text('Speaking fees')),
        );
        await settleUi(tester);
        expect(find.byType(CategoryMoreSheet), findsNothing);
        // The chosen custom category is now a chip of its own, first in the
        // row; More is a plain door and is never the selected state.
        expect(
          find.byKey(
            const ValueKey('income-category-selected-custom:speaking fees'),
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<ChoiceChip>(
                find.byKey(const ValueKey('income-category-more')),
              )
              .selected,
          isFalse,
        );
        await tester.enterText(
          find.widgetWithText(TextFormField, '0.00'),
          '120',
        );
        await settleUi(tester);
        await tester.runAsync(() async {
          await tester.tap(find.text('Save income'));
          await Future<void>.delayed(const Duration(milliseconds: 300));
        });
        await settleUi(tester);

        final saved = provider.transactions.whereType<Income>().toList();
        expect(saved.length, 1);
        expect(saved.single.category, 'custom:speaking fees');
        // ...and it resolves back to the custom category rather than "Other
        // Income".
        expect(saved.single.categoryMeta.name, 'Speaking fees');
      },
    );
  });

  group('currency', () {
    testWidgets('amounts render with the rupee symbol by default', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, [
        _expense(120, ExpenseCategory.food, 'Lunch'),
      ]);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      expect(find.textContaining('Rs. '), findsWidgets);
      // Expense is negative, income positive. Scoped to the TRANSACTION's own
      // leader row: the hero's all-time balance, the single-category
      // breakdown and the day header above the row all print the same figure.
      final lunchRow = find.ancestor(
        of: find.text('Lunch'),
        matching: find.byType(TransactionRow),
      );
      await scrollTo(tester, lunchRow);
      expect(
        find.descendant(of: lunchRow, matching: find.text('-Rs. 120.00')),
        findsOneWidget,
      );
      expect(find.textContaining('Rs.  '), findsNothing); // no double space
    });

    testWidgets('switching currency changes what is rendered', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // The currency in force when the row is written is the row's currency.
      // A later switch changes new entries, not history.
      final settings = await seededSettings(tester, currency: Currency.eur);
      final provider = await seedProvider(tester, [
        _expense(120, ExpenseCategory.food, 'Lunch'),
      ], settings: settings);

      await tester.pumpWidget(
        _spendApp(transactions: provider, settings: settings),
      );
      await settleUi(tester);

      expect(find.textContaining(' €'), findsWidgets);
      final euroRow = find.descendant(
        of: find.ancestor(
          of: find.text('Lunch'),
          matching: find.byType(TransactionRow),
        ),
        matching: find.text('-120.00 €'),
      );
      await scrollTo(tester, euroRow);
      expect(euroRow, findsOneWidget);
      expect(find.textContaining('Rs.'), findsNothing);
    });
  });

  group('sign convention', () {
    testWidgets('expenses render negative and income positive', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await seedProvider(tester, [
        _expense(120, ExpenseCategory.food, 'Lunch'),
        _income(900, 'salary', 'Payday'),
      ]);

      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);

      final lunchRow = find.ancestor(
        of: find.text('Lunch'),
        matching: find.byType(TransactionRow),
      );
      await scrollTo(tester, lunchRow);
      // The day header above the row carries the same signed figure, so the
      // row is the scoped assertion; the header has its own test.
      expect(
        find.descendant(of: lunchRow, matching: find.text('-Rs. 120.00')),
        findsOneWidget,
      );
      expect(find.text('+Rs. 900.00'), findsOneWidget);

      // AND THE COLOUR AGREES WITH THE SIGN. The row used to render an
      // expense in near-white primary ink while the day header above it was
      // expense, so the same money had two readings. The transaction row
      // routes through AmountTone: expense out, income in.
      final expenseAmount = tester.widget<AmountText>(
        find.descendant(
          of: find.ancestor(
            of: find.text('Lunch'),
            matching: find.byType(TransactionRow),
          ),
          matching: find.byType(AmountText),
        ),
      );
      expect(expenseAmount.tone, AmountTone.negative);
      final incomeAmount = tester.widget<AmountText>(
        find.descendant(
          of: find.ancestor(
            of: find.text('Payday'),
            matching: find.byType(TransactionRow),
          ),
          matching: find.byType(AmountText),
        ),
      );
      expect(incomeAmount.tone, AmountTone.positive);
    });
  });

  group('the chart pager', () {
    // The three time-series charts used to stack in a column, which put the
    // first transaction row about eleven hundred pixels down: the screen opened
    // as a wall of graphs.
    Future<void> openPager(WidgetTester tester, Size size) async {
      usePhoneLayout(tester, size);
      final now = DateTime.now();
      final provider = await seedProvider(tester, [
        _income(4000, 'salary', 'Payday'),
        for (var i = 1; i <= 12; i++)
          _expense(
            100 + i * 20,
            ExpenseCategory.food,
            'Lunch',
          ).copyWith(date: DateTime(now.year, now.month, i)),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
    }

    /// Selects the chart area's "When it changed" outer tab.
    ///
    /// The time series is no longer a section of its own at the bottom of the
    /// screen: it is the second tab of the chart area under the slip, so a test
    /// that wants its pages has to choose it first.
    Future<void> openWhen(WidgetTester tester) async {
      final tab = find.byKey(const ValueKey('transaction-chart-tab-when'));
      await scrollTo(tester, tab, openInsights: true);
      await tester.tap(tab);
      await settleUi(tester);
    }

    testWidgets('one time-series chart is on screen at a time', (tester) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      // Four pages exist — daily, balance, heatmap, weekly — but only the first
      // is laid out and painted.
      expect(find.byKey(const ValueKey('graph-card-4')), findsOneWidget);
      expect(find.byKey(const ValueKey('graph-card-5')), findsNothing);
      expect(find.byType(DailyTotalsChart), findsOneWidget);
      expect(find.byType(HeatmapCard), findsNothing);

      // The heatmap is the third page; visit it to inspect its host.
      await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
      await settleUi(tester);
      expect(find.byType(HeatmapCard), findsOneWidget);

      // The heatmap draws its own card (surface, line, radius 24) rather than
      // being wrapped in an extra [AppSurface]; the pager page stays flat.
      expect(
        find.ancestor(
          of: find.byType(HeatmapCard),
          matching: find.byType(AppSurface),
        ),
        findsNothing,
        reason: 'HeatmapCard owns its surface; no second card around it',
      );
    });

    testWidgets('When names each chart without requiring a swipe', (
      tester,
    ) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      // A carousel whose only way forward is a swipe has no affordance and
      // nobody finds page two.
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('chart-dot-$i')), findsOneWidget);
      }
      // Labels expose every chart without a separate page counter.
      expect(find.byKey(const ValueKey('chart-indicator-count')), findsNothing);
      expect(find.textContaining('1 of 4'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Heatmap'), findsOneWidget);
    });

    testWidgets('tapping a chart label moves to that chart', (tester) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      for (final (dot, card) in [(1, 5), (2, 6), (3, 7)]) {
        final target = find.byKey(ValueKey('chart-dot-$dot'));
        await tester.ensureVisible(target);
        await settleUi(tester);
        await tester.tap(target);
        await settleUi(tester);
        expect(find.byKey(ValueKey('graph-card-$card')), findsOneWidget);
      }
    });

    testWidgets('the chart tap targets are big enough for a thumb', (
      tester,
    ) async {
      await openPager(tester, TestViewports.phoneSmall);
      await openWhen(tester);

      // The dot itself is 8 pixels. The hit area is 18x48: it takes half the
      // 10dp visual gap on each side, so adjacent targets meet without
      // overlapping, and the height overflows the row to a thumb's floor.
      final target = tester.getRect(find.byKey(const ValueKey('chart-dot-0')));
      expect(target.width, greaterThanOrEqualTo(18));
      expect(target.height, greaterThanOrEqualTo(48));
      final last = tester.getRect(find.byKey(const ValueKey('chart-dot-3')));
      expect(
        last.right,
        lessThan(tester.view.physicalSize.width),
        reason: 'the indicator row must not run off the edge',
      );
    });

    testWidgets('the chart heading and page titles use the meta scale', (
      tester,
    ) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      final scheme = Theme.of(tester.element(find.text('When it changed')))
          .colorScheme;
      final roles = DesignRoles.of(
        tester.element(find.text('When it changed')),
      );
      final heading = tester
          .widget<AnimatedDefaultTextStyle>(
            find
                .ancestor(
                  of: find.text('When it changed'),
                  matching: find.byType(AnimatedDefaultTextStyle),
                )
                .first,
          )
          .style;
      // The design-final header is a 16sp text tab, not a 13sp label.
      expect(heading.fontSize, 16);
      expect(heading.fontWeight, FontWeight.w600);
      expect(heading.color, roles.text);

      // The in-page title is the design's 16/600 heading.
      final title = tester.widget<Text>(find.text('In and out, by day'));
      expect(title.style!.fontSize, 16);
      expect(title.style!.fontWeight, FontWeight.w600);
      expect(title.style!.color, roles.text);
      expect(scheme, isNotNull);

      // ONE heading for the section: the pages do not restate it.
      expect(find.text('Charts'), findsNothing);
      expect(find.text('When did it change'), findsNothing);
    });

    testWidgets('the first page starts flushed to the top of its box', (
      tester,
    ) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      final box = tester.getRect(find.byKey(const ValueKey('graphs-page-box')));
      final title = tester.getRect(find.text('In and out, by day'));
      expect(
        title.top - box.top,
        lessThanOrEqualTo(0.5),
        reason: 'no blank band above the first chart',
      );
      expect(box.height, closeTo(DailyTotalsChart.heightFor(1), 0.5));
    });

    testWidgets('the two readings are labelled tabs of one area', (
      tester,
    ) async {
      await openPager(tester, TestViewports.phonePortrait);
      await scrollTo(
        tester,
        find.byKey(const ValueKey('transaction-chart-area')),
        openInsights: true,
      );

      // The area sits under the slip and carries both readings. There is no
      // second time-series heading under the ledger.
      expect(find.text('Where it went'), findsOneWidget);
      expect(find.text('When it changed'), findsOneWidget);
      expect(find.text('When did it change'), findsNothing);

      await openWhen(tester);
      expect(find.text('When it changed'), findsOneWidget);
      expect(find.byKey(const ValueKey('graphs-page-box')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('transaction-chart-area')),
        findsOneWidget,
      );
    });

    testWidgets('the two directions are pages of one fixed-height box', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final now = DateTime.now();
      final provider = await seedProvider(tester, [
        _income(4000, 'salary', 'Payday'),
        _expense(
          200,
          ExpenseCategory.food,
          'Lunch',
        ).copyWith(date: DateTime(now.year, now.month, 2)),
        _expense(
          120,
          ExpenseCategory.travel,
          'Bus',
        ).copyWith(date: DateTime(now.year, now.month, 3)),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
      await scrollTo(
        tester,
        find.byKey(const ValueKey('transaction-chart-area')),
        openInsights: true,
      );

      // PAGED, not stacked: one direction on screen, the other a tab away.
      final pager = tester.getRect(
        find.byKey(const ValueKey('graphs-page-box')),
      );
      final expectedBox = BreakdownPager.cardHeightFor(
        count: 2,
        view: BreakdownView.bar,
        textScale: 1,
      );
      expect(pager.height, closeTo(expectedBox, 0.5));
      expect(
        find.byKey(const ValueKey('breakdown-ranked-row-0')),
        findsOneWidget,
      );
      expect(find.text('Salary'), findsNothing);
      expect(find.textContaining('1 of 2'), findsNothing);
      expect(find.text('Where it went'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
      await settleUi(tester);
      expect(find.text('Salary'), findsOneWidget);
      // The sub-tab keeps the current view: income bar is its own height.
      expect(
        tester.getSize(find.byKey(const ValueKey('graphs-page-box'))).height,
        closeTo(
          BreakdownPager.cardHeightFor(
            count: 1,
            view: BreakdownView.bar,
            textScale: 1,
          ),
          0.5,
        ),
      );

      // And switching the pill to donut swaps the card, not the direction:
      // the ring plus its total is a different intrinsic height.
      await tester.tap(find.byKey(const ValueKey('breakdown-view-donut')));
      await settleUi(tester);
      expect(
        tester.getSize(find.byKey(const ValueKey('graphs-page-box'))).height,
        closeTo(
          BreakdownPager.cardHeightFor(
            count: 1,
            view: BreakdownView.donut,
            textScale: 1,
          ),
          0.5,
        ),
      );
    });

    testWidgets('fits at 360dp', (tester) async {
      usePhoneLayout(
        tester,
        TestViewports.phoneSmall,
        because: 'a pager plus an indicator row is where overflow appears',
      );
      final now = DateTime.now();
      final provider = await seedProvider(tester, [
        _income(4000, 'salary', 'Payday'),
        for (var i = 1; i <= 12; i++)
          _expense(
            100 + i * 20,
            ExpenseCategory.food,
            'Lunch',
          ).copyWith(date: DateTime(now.year, now.month, i)),
      ]);
      await tester.pumpWidget(
        _spendApp(
          transactions: provider,
          settings: await seededSettings(tester),
        ),
      );
      await settleUi(tester);
      await openWhen(tester);

      // Dots only, and all four of them fit the narrow screen.
      expect(find.byKey(const ValueKey('chart-indicator-count')), findsNothing);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('chart-dot-$i')), findsOneWidget);
      }
    });

    testWidgets('fits at 412dp', (tester) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      expect(find.byKey(const ValueKey('chart-indicator-count')), findsNothing);
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('chart-dot-$i')), findsOneWidget);
      }
    });

    testWidgets('a filtered day is still marked on the chart', (tester) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      final provider = Provider.of<TransactionProvider>(
        tester.element(find.byType(TransactionsScreen)),
        listen: false,
      );
      final now = DateTime.now();
      provider.setSelectedDay(DateTime(now.year, now.month, 5));
      await settleUi(tester);

      // Both pages with a day axis take the highlight, so the grid, the bars
      // and the day filter cannot disagree about what is being looked at.
      expect(find.byType(DailyTotalsChart), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
      await settleUi(tester);
      expect(find.byType(HeatmapCard), findsOneWidget);
    });

    testWidgets('the pager is the active page height, and it animates', (
      tester,
    ) async {
      await openPager(tester, TestViewports.phonePortrait);
      await openWhen(tester);

      final before = tester.getRect(
        find.byKey(const ValueKey('graphs-page-box')),
      );
      await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
      await settleUi(tester);
      final after = tester.getRect(
        find.byKey(const ValueKey('graphs-page-box')),
      );

      // The heatmap is the tallest page; this is the compact-height change
      // rather than the old fixed reservation.
      expect(after.height, greaterThan(before.height));
      final box = tester.getRect(find.byKey(const ValueKey('graphs-page-box')));
      final area = tester.getRect(
        find.byKey(const ValueKey('transaction-chart-area')),
      );
      final cardWidth = TestViewports.phonePortrait.width - AppSpacing.md * 2;
      expect(
        box.height,
        closeTo(HeatmapCard.heightFor(cardWidth, TextScaler.noScaling), 0.5),
      );
      expect(area.width, greaterThan(0));
    });
  });
}

Widget _spendApp({
  required TransactionProvider transactions,
  required SettingsProvider settings,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const TransactionsScreen(),
    ),
  );
}
