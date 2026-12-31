import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/settings/category_management_screen.dart';
import 'package:daily_companion/screens/transactions/category_transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/edition.dart';
import 'package:daily_companion/utils/civil_calendar.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The Categories screen: Expenses / Income, a "Yours" list and a read-only
/// "Built in" group, with matching category icons in both groups.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    CategoryRegistry.setCustomCategories(const []);
  });

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<TransactionProvider> seedAndPump(
    WidgetTester tester, {
    bool seedIncome = false,
  }) async {
    final provider = (await tester.runAsync(() async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'How-tf', kind: CategoryKind.expense),
      );
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee', kind: CategoryKind.expense),
      );
      if (seedIncome) {
        await StorageService().addCustomCategory(
          const CustomCategory(name: 'Side gig', kind: CategoryKind.income),
        );
      }
      final transactions = TransactionProvider();
      await transactions.initialize();
      return transactions;
    }))!;
    addTearDown(provider.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider<TransactionProvider>.value(
        value: provider,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkFor(AppPalette.solitude),
          home: const CategoryManagementScreen(),
        ),
      ),
    );
    await settleUi(tester);
    return provider;
  }

  testWidgets(
    'eight papers per page, last page wraps and View all searches off-page rows',
    (tester) async {
      usePhoneLayout(tester, const Size(390, 844));
      await tester.runAsync(() async {
        for (int i = 1; i <= 15; i++) {
          await StorageService().addCustomCategory(
            CustomCategory(name: 'Day trip $i'),
          );
        }
      });
      await seedAndPump(tester);
      expect(find.text('1 / 3'), findsOneWidget);
      expect(find.text('0%'), findsNWidgets(8));
      await tester.tap(find.byTooltip('Previous fan'));
      await settleUi(tester);
      expect(find.text('3 / 3'), findsOneWidget);
      expect(find.text('0%'), findsOneWidget);
      await tester.tap(find.textContaining('View all 17'));
      await settleUi(tester);
      await tester.enterText(find.byType(TextField).last, 'Day trip 11');
      await settleUi(tester);
      expect(find.text('Day trip 11'), findsNWidgets(2));
      expect(find.text('Day trip 12'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the row overflow is a quiet 20dp three-dot menu', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await seedAndPump(tester);

    final id = const CustomCategory(name: 'How-tf').id;
    final button = find.byKey(ValueKey('delete-$id'));
    expect(button, findsOneWidget);

    final icon = find.descendant(
      of: button,
      matching: find.byIcon(Icons.more_vert_rounded),
    );
    expect(icon, findsOneWidget);
    expect(tester.getSize(icon), const Size(20, 20));
    expect(tester.takeException(), isNull);
  });

  testWidgets('category groups align to the page and keep a consistent inset', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));
    await seedAndPump(tester);

    expect(tester.getRect(find.text('Yours')).left, closeTo(16, 0.01));
    expect(tester.getRect(find.text('Built in')).left, closeTo(16, 0.01));

    final id = const CustomCategory(name: 'How-tf').id;
    final customRow = find.byKey(ValueKey('custom-category-$id'));
    final customTile = find.byKey(ValueKey('category-tile-$id'));
    final builtInRow = find.byKey(const ValueKey('built-in-row-food'));
    final builtInTile = find.byKey(const ValueKey('built-in-tile-food'));
    const inset = 0;
    final custom = tester.getRect(customRow);
    final builtIn = tester.getRect(builtInRow);

    expect(builtIn.left, closeTo(16, .01));
    expect(builtIn.width, closeTo(380, .01));
    expect(custom.width, closeTo(builtIn.width, .01));
    expect(tester.getRect(customTile).left, closeTo(custom.left + inset, .01));
    expect(
      tester.getRect(builtInTile).left,
      closeTo(builtIn.left + inset, .01),
    );
    expect(
      tester.getRect(find.byKey(ValueKey('delete-$id'))).right,
      closeTo(custom.right, .01),
    );

    for (final divider in tester.widgetList<Divider>(find.byType(Divider))) {
      expect(divider.indent ?? 0, 0);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('both groups use the same minimum touch area and 36dp icon tile', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));
    await seedAndPump(tester);

    final id = const CustomCategory(name: 'How-tf').id;
    final customRow = find.byKey(ValueKey('custom-category-$id'));
    final customTile = find.byKey(ValueKey('category-tile-$id'));
    final builtInTile = find.byKey(const ValueKey('built-in-tile-food'));

    expect(tester.getSize(customRow).height, isDaypass ? greaterThan(56) : 56);
    expect(tester.getSize(customTile), const Size(36, 36));
    expect(tester.getSize(builtInTile), const Size(36, 36));

    for (final tile in [customTile, builtInTile]) {
      final icon = find.descendant(of: tile, matching: find.byType(Icon));
      expect(icon, findsOneWidget);
      expect(tester.getSize(icon), const Size(18, 18));
    }

    // Same reference hue for the built-in as the category meta, so the tile is
    // the category's colour rather than a generic grey.
    final meta = CategoryRegistry.expenseCategories().firstWhere(
      (category) => category.id == 'food',
    );
    final theme = Theme.of(
      tester.element(find.byType(CategoryManagementScreen)),
    );
    final expected = AppCategorySurfaces.on(
      meta,
      theme.colorScheme,
      page: theme.scaffoldBackgroundColor,
    );
    final icon = tester.widget<Icon>(
      find.descendant(of: builtInTile, matching: find.byType(Icon)),
    );
    expect(icon.color, expected);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Expenses / Income control filters both sections', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));
    await seedAndPump(tester, seedIncome: true);

    // Expenses is the opening direction.
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text('Side gig'), findsNothing);
    expect(find.byKey(const ValueKey('built-in-tile-food')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('built-in-tile-salary')),
      findsNothing,
      reason: 'the income built-ins must not show on the Expenses tab',
    );

    await tester.tap(find.byKey(const ValueKey('category-kind-income')));
    await settleUi(tester);

    expect(find.text('Coffee'), findsNothing);
    expect(find.text('Side gig'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('built-in-tile-food')),
      findsNothing,
      reason: 'the expense built-ins must not show on the Income tab',
    );
    expect(find.byKey(const ValueKey('built-in-tile-salary')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row counts live transactions in the CURRENT month', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2400));

    final now = DateTime.now();
    // Use the displayed BS period. The Gregorian first can belong to either
    // of two different BS months depending on when the test runs.
    final monthStart = CivilCalendar.bs.window(now).start;
    final previousMonth = shiftDay(monthStart, -1);

    final provider = (await tester.runAsync(() async {
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Coffee', kind: CategoryKind.expense),
      );
      await StorageService().addCustomCategory(
        const CustomCategory(name: 'Unused', kind: CategoryKind.expense),
      );
      final transactions = TransactionProvider();
      await transactions.initialize();

      Future<void> addAt(String name, DateTime date) =>
          transactions.addTransaction(
            Expense(
              amount: 10,
              category: ExpenseCategory.other,
              description: 'cup',
              customCategoryName: name,
              date: date,
            ),
          );

      await addAt('Coffee', monthStart);
      await addAt('Coffee', now);
      await addAt('Coffee', previousMonth);

      return transactions;
    }))!;
    addTearDown(provider.dispose);

    final calendar = CivilCalendar.display;
    addTearDown(() => CivilCalendar.display = calendar);
    CivilCalendar.display = CivilCalendar.bs;
    await tester.pumpWidget(
      ChangeNotifierProvider<TransactionProvider>.value(
        value: provider,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkFor(AppPalette.solitude),
          home: const CategoryManagementScreen(),
        ),
      ),
    );
    await settleUi(tester);
    expect(find.text(CivilCalendar.bs.range(now)), findsOneWidget);

    expect(
      find.descendant(
        of: find.byKey(
          ValueKey(
            'custom-category-${const CustomCategory(name: 'Coffee').id}',
          ),
        ),
        matching: find.text('2 entries'),
      ),
      findsOneWidget,
      reason: 'the previous month row must not be counted',
    );
    expect(
      find.descendant(
        of: find.byKey(
          ValueKey(
            'custom-category-${const CustomCategory(name: 'Unused').id}',
          ),
        ),
        matching: find.text('No entries'),
      ),
      findsOneWidget,
    );

    final customCount = find.descendant(
      of: find.byKey(
        ValueKey('custom-category-${const CustomCategory(name: 'Coffee').id}'),
      ),
      matching: find.text('2 entries'),
    );
    final builtInCount = find.descendant(
      of: find.byKey(const ValueKey('built-in-row-food')),
      matching: find.text('No entries'),
    );
    final coffeeRow = find.byKey(
      ValueKey('custom-category-${const CustomCategory(name: 'Coffee').id}'),
    );
    final foodRow = find.byKey(const ValueKey('built-in-row-food'));
    expect(
      tester.getRect(customCount).left - tester.getRect(coffeeRow).left,
      closeTo(
        tester.getRect(builtInCount).left - tester.getRect(foodRow).left,
        1,
      ),
    );
    expect(
      find.descendant(of: coffeeRow, matching: find.text('Rs. 20.00')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('search and category limits work with enlarged text', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final budgets = BudgetProvider();
    addTearDown(budgets.dispose);
    final now = DateTime.now();
    final ledger = (await tester.runAsync(() async {
      final transactions = TransactionProvider();
      await transactions.initialize();
      await transactions.addTransaction(
        Expense(
          amount: 14.25,
          currency: Currency.rs,
          category: ExpenseCategory.food,
          description: 'Brindlecombe grocery',
          date: now,
        ),
      );
      await transactions.addTransaction(
        Expense(
          amount: 2.50,
          currency: Currency.usd,
          category: ExpenseCategory.food,
          description: 'Visitor lunch',
          date: now,
        ),
      );
      await budgets.setLimit(label: 'food', amount: 25.75);
      return transactions;
    }))!;
    addTearDown(ledger.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(value: ledger),
          ChangeNotifierProvider<BudgetProvider>.value(value: budgets),
        ],
        child: MaterialApp(
          theme: AppTheme.darkFor(AppPalette.dot),
          home: const CategoryManagementScreen(),
        ),
      ),
    );
    await settleUi(tester);

    await tester.tap(find.byTooltip('Search categories'));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('category-search'));
    await tester.enterText(search, 'cereal');
    await tester.pumpAndSettle();
    expect(find.text('No matching categories'), findsOneWidget);
    await tester.enterText(search, 'FOOD');
    await tester.pumpAndSettle();
    expect(find.text('Travel'), findsNothing);
    expect(find.text('2 entries'), findsOneWidget);
    expect(find.text('Rs. 14.25'), findsOneWidget);
    final foodRow = find.byKey(const ValueKey('built-in-row-food'));
    await tester.ensureVisible(foodRow);
    await tester.pumpAndSettle();
    await tester.tap(foodRow);
    await tester.pumpAndSettle();
    expect(find.byType(CategoryTransactionsScreen), findsOneWidget);
    expect(find.text('2 transactions'), findsOneWidget);
    expect(find.text('Rs. 14.25'), findsOneWidget);

    await tester.tap(find.byTooltip('Monthly limit'));
    await tester.pumpAndSettle();
    expect(find.text('25.75'), findsOneWidget);
    expect(find.textContaining('Spent Rs. 14.25'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the name is not clipped: How-tf renders whole, 4dp of air', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await seedAndPump(tester);

    final id = const CustomCategory(name: 'How-tf').id;
    final label = find.text('How-tf');
    expect(label, findsOneWidget);

    final labelRect = tester.getRect(label);
    final menuRect = tester.getRect(find.byKey(ValueKey('delete-$id')));
    expect(
      menuRect.left - labelRect.right,
      greaterThanOrEqualTo(4),
      reason: 'the last glyph keeps 4dp from the overflow target',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the New category button never covers the last row', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await seedAndPump(tester);

    expect(find.text('New category'), findsOneWidget);

    final actionFinder = find.byKey(const ValueKey('category-create'));
    final rowFinder = find.byKey(const ValueKey('built-in-row-other'));
    final viewport = find.byType(ListView).first;
    expect(tester.getSize(actionFinder).height, greaterThanOrEqualTo(48));

    await tester.scrollUntilVisible(
      rowFinder,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final lastRow = tester.getRect(rowFinder);
    final listBounds = tester.getRect(viewport);
    expect(lastRow.top, greaterThanOrEqualTo(listBounds.top));
    expect(lastRow.bottom, lessThanOrEqualTo(listBounds.bottom));
    expect(rowFinder.hitTestable(), findsOneWidget);
    if (actionFinder.evaluate().isNotEmpty) {
      expect(lastRow.overlaps(tester.getRect(actionFinder)), isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom category opens history and keeps edit in its menu', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await seedAndPump(tester);

    await tester.tap(find.text('Coffee'));
    await tester.pumpAndSettle();
    expect(find.byType(CategoryTransactionsScreen), findsOneWidget);
    expect(find.text('No transactions in Coffee yet'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final id = const CustomCategory(name: 'Coffee').id;
    await tester.tap(find.byKey(ValueKey('delete-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit category'), findsOneWidget);
  });

  testWidgets('the delete dialog says what actually happens', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await seedAndPump(tester);

    final id = const CustomCategory(name: 'Coffee').id;
    await tester.tap(find.byKey(ValueKey('delete-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Delete Coffee?'), findsOneWidget);
    expect(
      find.textContaining('move to Other'),
      findsOneWidget,
      reason: 'the row is rewritten, not left pointing at a removed category',
    );
    expect(
      find.textContaining('budget for it is removed'),
      findsOneWidget,
      reason: 'budgets are removed, so the dialog must not imply otherwise',
    );

    // Keep is non-destructive and closes without a storage write.
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    expect(find.text('Delete Coffee?'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('built-in rows have no overflow affordance', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await seedAndPump(tester);

    // Two seeded custom categories, and therefore exactly two menus.
    expect(find.byIcon(Icons.more_vert_rounded), findsNWidgets(2));
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
    for (final category in CategoryRegistry.expenseCategories()) {
      expect(
        find.byKey(ValueKey('delete-${category.id}')),
        findsNothing,
        reason: '${category.name} is built in and cannot be deleted',
      );
    }
    expect(tester.takeException(), isNull);
  });

  group('the editor', () {
    Future<void> openEditor(WidgetTester tester) async {
      await tester.tap(find.text('New category'));
      await tester.pumpAndSettle();
    }

    testWidgets('unselected swatches have no outline, the selected one does', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await seedAndPump(tester);
      await openEditor(tester);
      await tester.tap(find.byKey(const ValueKey('choose-colour')));
      await tester.pumpAndSettle();

      final expense = CategoryColours.availableFor(kind: CategoryKind.expense);
      final selected = expense.first;
      final unselected = expense[1];

      BoxDecoration decorationFor(int value) {
        final container = find.descendant(
          of: find.byKey(ValueKey('swatch-$value')),
          matching: find.byType(Container),
        );
        expect(container, findsOneWidget);
        return tester.widget<Container>(container).decoration! as BoxDecoration;
      }

      expect(
        decorationFor(selected).border,
        isNotNull,
        reason: 'the selected colour is identified by a ring',
      );
      expect(decorationFor(selected).border!.top.width, 2.5);
      expect(
        decorationFor(unselected).border,
        isNull,
        reason: 'an unselected swatch is a filled colour, not an empty slot',
      );

      // The default swatch stays struck through.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('swatch-default')),
          matching: find.byIcon(Icons.block_rounded),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the icon group headings are sentence case, not tracked caps', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await seedAndPump(tester);
      await openEditor(tester);
      await tester.ensureVisible(find.text('More icons'));
      await tester.tap(find.text('More icons'));
      await tester.pumpAndSettle();

      final heading = find.byKey(
        const ValueKey('category-icon-group-Food and drink'),
      );
      expect(heading, findsOneWidget);
      expect(
        find.text('FOOD AND DRINK'),
        findsNothing,
        reason: 'the group key is authored, not shouted',
      );
      final text = tester.widget<Text>(heading);
      expect(text.data, 'Food and drink');
      expect(text.style?.fontSize, 12);
      expect(text.style?.fontWeight, FontWeight.w600);
      expect(text.style?.letterSpacing, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the icon grid is six across and keeps 44dp-plus tiles', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await seedAndPump(tester);
      await openEditor(tester);
      await tester.ensureVisible(find.text('More icons'));
      await tester.tap(find.text('More icons'));
      await tester.pumpAndSettle();

      final grid = tester.widget<GridView>(
        find.byKey(const ValueKey('category-icon-grid-Food and drink')),
      );
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      expect(delegate.crossAxisCount, 6);

      final group = CategoryIcons.groups['Food and drink']!;
      final rects = [
        for (final key in group.take(6))
          tester.getRect(find.byKey(ValueKey('category-icon-$key'))),
      ];
      for (final rect in rects) {
        expect(rect.width, greaterThanOrEqualTo(44));
        expect(rect.width, lessThanOrEqualTo(56));
      }
      for (final rect in rects.skip(1)) {
        expect(rect.top, rects.first.top);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
