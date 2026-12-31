// One graphs carousel under the month slip: eight cards, top tabs and the
// Expenses/Income + bar/donut controls that follow the card, and four page dots
// per section.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/breakdown_pager.dart';
import 'package:daily_companion/widgets/category_bar.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';
import 'package:daily_companion/widgets/page_indicator.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart';
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<TransactionProvider> _seed(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final provider = TransactionProvider();
    await provider.initialize();
    final now = DateTime.now();
    await provider.addTransaction(
      Income(
        amount: 4000,
        category: 'salary',
        description: 'Payday',
        date: DateTime(now.year, now.month, 1),
      ),
    );
    for (var day = 1; day <= 12; day++) {
      await provider.addTransaction(
        Expense(
          amount: 100.0 + day * 20,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: DateTime(now.year, now.month, day),
        ),
      );
    }
    await provider.loadTransactionsForMonth(now.year, now.month);
    return provider;
  }))!;
}

Future<TransactionProvider> _seedMany(
  WidgetTester tester, {
  int count = 16,
}) async {
  return (await tester.runAsync(() async {
    final provider = TransactionProvider();
    await provider.initialize();
    final now = DateTime.now();
    for (var i = 0; i < count; i++) {
      await provider.addTransaction(
        Expense(
          amount: 1000.0 - i * 10,
          category: ExpenseCategory.other,
          customCategoryName: 'Category ${i + 1}',
          description: 'Entry ${i + 1}',
          date: DateTime(now.year, now.month, (i % 20) + 1),
        ),
      );
    }
    await provider.loadTransactionsForMonth(now.year, now.month);
    return provider;
  }))!;
}

/// Exactly seven expense categories, the owner's overflow stress case.
Future<TransactionProvider> _seedSeven(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final provider = TransactionProvider();
    await provider.initialize();
    final now = DateTime.now();
    final categories = CategoryRegistry.expenseCategories().take(7).toList();
    for (var i = 0; i < categories.length; i++) {
      final category = ExpenseCategory.values.firstWhere(
        (candidate) => candidate.name == categories[i].id,
      );
      await provider.addTransaction(
        Expense(
          amount: 1200.0 - i * 100,
          category: category,
          description: 'Row ${i + 1}',
          date: DateTime(now.year, now.month, i + 1),
        ),
      );
    }
    await provider.loadTransactionsForMonth(now.year, now.month);
    return provider;
  }))!;
}

Future<SettingsProvider> _settings(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final settings = SettingsProvider();
    await settings.load();
    return settings;
  }))!;
}

Widget _app({
  required TransactionProvider transactions,
  required SettingsProvider settings,
  Widget? home,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: home ?? const TransactionsScreen(),
    ),
  );
}

Finder _tab(String id) => find.byKey(ValueKey('transaction-chart-tab-$id'));
Finder _card(int index) => find.byKey(ValueKey('graph-card-$index'));

void expectSection(WidgetTester tester, String active) {
  expect(
    tester.getTopLeft(_tab('where')).dx,
    lessThan(tester.getTopLeft(_tab('when')).dx),
  );
  for (final id in ['where', 'when']) {
    final fill = tester
        .widget<TextButton>(_tab(id))
        .style!
        .backgroundColor!
        .resolve({});
    expect(
      fill,
      id == active ? isNot(Colors.transparent) : equals(Colors.transparent),
    );
  }
}

/// Page dots + gap, the chrome under every card.
double get _dotsChrome => AppSpacing.xs + PageDot.rowHeight;

Future<void> _openArea(WidgetTester tester) async {
  // The chart area is the Insights view now; the ledger is the default.
  final insights = find.byKey(const ValueKey('transactions-insights'));
  await tester.scrollUntilVisible(
    insights,
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await settleUi(tester);
  await tester.tap(insights);
  await settleUi(tester);
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('transaction-chart-area')),
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await settleUi(tester);
}

double _expectedCardHeight(
  int index,
  TransactionProvider provider,
  double areaWidth, {
  double textScale = 1.0,
}) {
  final expenseCount = BreakdownCard.drawableOf(
    provider
        .getSpendingBreakdownSlices()
        .map(
          (slice) => CategoryBarSegment(meta: slice.meta, amount: slice.amount),
        )
        .toList(),
  ).length;
  final incomeCount = BreakdownCard.drawableOf(
    provider.getIncomeBreakdown().map((entry) {
      return CategoryBarSegment(
        meta: CategoryRegistry.metaForIncome(entry.key),
        amount: entry.value,
      );
    }).toList(),
  ).length;
  return switch (index) {
    0 => BreakdownPager.cardHeightFor(
      count: expenseCount,
      view: BreakdownView.bar,
      textScale: textScale,
    ),
    1 => BreakdownPager.cardHeightFor(
      count: incomeCount,
      view: BreakdownView.bar,
      textScale: textScale,
    ),
    2 => BreakdownPager.cardHeightFor(
      count: expenseCount,
      view: BreakdownView.donut,
      textScale: textScale,
    ),
    3 => BreakdownPager.cardHeightFor(
      count: incomeCount,
      view: BreakdownView.donut,
      textScale: textScale,
    ),
    4 => DailyTotalsChart.heightFor(textScale),
    5 => 230 * textScale.clamp(1.0, 1.6),
    6 => HeatmapCard.heightFor(
      math.min(areaWidth, HeatmapCard.maxWidth),
      TextScaler.linear(textScale),
    ),
    _ => WeeklyTotalsChart.heightFor(textScale),
  };
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    TransactionChartArea.resetLastTab();
  });

  testWidgets('the header is two 48dp text tabs, and Where opens on Expenses', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    expect(find.text('Where it went'), findsOneWidget);
    expect(find.text('When it changed'), findsOneWidget);

    for (final id in ['where', 'when']) {
      expect(
        tester.getSize(_tab(id)).height,
        greaterThanOrEqualTo(48),
        reason: 'the outer tabs answer taps across the 48dp floor',
      );
    }

    expectSection(tester, 'where');

    // TWO EQUAL HALVES across the chart width, not two left-packed labels.
    final area = tester.getRect(
      find.byKey(const ValueKey('transaction-chart-area')),
    );
    final whereRect = tester.getRect(_tab('where'));
    final whenRect = tester.getRect(_tab('when'));
    expect(whereRect.left, closeTo(area.left, 0.5));
    expect(whereRect.width, closeTo(area.width / 2, 0.5));
    expect(whenRect.left, closeTo(area.left + area.width / 2, 0.5));
    expect(whenRect.width, closeTo(area.width / 2, 0.5));
    expect(whenRect.right, closeTo(area.right, 0.5));

    // Where opens on card 0: Expenses as the ranked list.
    expect(_card(0), findsOneWidget);
    expect(
      find.byKey(const ValueKey('breakdown-body-expenses')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('breakdown-ranked-track-0')),
      findsOneWidget,
    );

    final cardHeight = BreakdownPager.cardHeightFor(
      count: 1,
      view: BreakdownView.bar,
      textScale: 1,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('graphs-page-box'))).height,
      closeTo(cardHeight, 0.5),
    );
    final content = find.byKey(const ValueKey('transaction-chart-content'));
    expect(
      tester.getSize(content).height,
      closeTo(BreakdownPager.controlHeight + cardHeight + _dotsChrome, 0.5),
    );
    expect(
      area.height,
      closeTo(
        TransactionChartArea.headerHeight +
            BreakdownPager.controlHeight +
            cardHeight +
            _dotsChrome,
        0.5,
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the controls follow the card and tapping one jumps to it', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    // Expenses opens as the ranked list, pill on bar.
    expect(
      find.byKey(const ValueKey('breakdown-view-bar-fill')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('breakdown-sub-underline')),
      findsOneWidget,
    );

    // Income sub-tab -> the income bar card.
    await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
    await settleUi(tester);
    expect(_card(1), findsOneWidget);
    expect(find.byKey(const ValueKey('breakdown-body-income')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('breakdown-view-bar-fill')),
      findsOneWidget,
    );

    // Bar -> donut keeps the income direction: card 3.
    await tester.tap(find.byKey(const ValueKey('breakdown-view-donut')));
    await settleUi(tester);
    expect(_card(3), findsOneWidget);
    expect(
      find.byKey(const ValueKey('breakdown-view-donut-fill')),
      findsOneWidget,
    );

    // Expenses sub-tab keeps the donut view: card 2.
    await tester.tap(find.byKey(const ValueKey('breakdown-tab-expenses')));
    await settleUi(tester);
    expect(_card(2), findsOneWidget);
    expect(
      find.byKey(const ValueKey('breakdown-view-donut-fill')),
      findsOneWidget,
    );

    // Donut -> bar keeps the expenses direction: card 0.
    await tester.tap(find.byKey(const ValueKey('breakdown-view-bar')));
    await settleUi(tester);
    expect(_card(0), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('one swipe crosses the type boundary and moves both controls', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    // Income donut is card 3, the last Where card.
    await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('breakdown-view-donut')));
    await settleUi(tester);
    expect(_card(3), findsOneWidget);
    final incomeDonutHeight = tester
        .getSize(find.byKey(const ValueKey('graphs-page-box')))
        .height;

    await tester.drag(_card(3), const Offset(-360, 0));
    await settleUi(tester);

    expect(_card(4), findsOneWidget);
    expect(find.byType(DailyTotalsChart), findsOneWidget);
    // Both Where controls leave in the same swipe.
    expect(find.byKey(const ValueKey('breakdown-view-bar')), findsNothing);
    expect(find.byKey(const ValueKey('breakdown-tab-income')), findsNothing);
    expectSection(tester, 'when');
    expect(
      tester.getSize(find.byKey(const ValueKey('graphs-page-box'))).height,
      isNot(closeTo(incomeDonutHeight, 0.5)),
    );

    // ...and the swipe back restores the income donut and its controls.
    await tester.drag(_card(4), const Offset(360, 0));
    await settleUi(tester);
    expect(_card(3), findsOneWidget);
    expect(
      find.byKey(const ValueKey('breakdown-view-donut-fill')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('breakdown-tab-income')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each card is its own intrinsic height', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    final areaWidth = tester
        .getSize(find.byKey(const ValueKey('transaction-chart-area')))
        .width;
    final box = find.byKey(const ValueKey('graphs-page-box'));

    Future<void> expectCard(int index, {double textScale = 1.0}) async {
      expect(
        tester.getSize(box).height,
        closeTo(
          _expectedCardHeight(index, provider, areaWidth, textScale: textScale),
          0.5,
        ),
        reason: 'card $index should be its own content height',
      );
    }

    await expectCard(0);
    await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
    await settleUi(tester);
    await expectCard(1);
    await tester.tap(find.byKey(const ValueKey('breakdown-view-donut')));
    await settleUi(tester);
    await expectCard(3);
    await tester.tap(find.byKey(const ValueKey('breakdown-tab-expenses')));
    await settleUi(tester);
    await expectCard(2);

    await tester.tap(_tab('when'));
    await settleUi(tester);
    await expectCard(4);
    for (final (dot, index) in [(1, 5), (2, 6), (3, 7)]) {
      final target = find.byKey(ValueKey('chart-dot-$dot'));
      await tester.ensureVisible(target);
      await settleUi(tester);
      await tester.tap(target);
      await settleUi(tester);
      await expectCard(index);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Where uses page dots and When has four named chart controls', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    for (var i = 0; i < 4; i++) {
      expect(find.byKey(ValueKey('chart-dot-$i')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('chart-dot-4')), findsNothing);

    List<PageDot> dots() => tester
        .widgetList<PageDot>(
          find.descendant(
            of: find.byKey(const ValueKey('transaction-chart-area')),
            matching: find.byType(PageDot),
          ),
        )
        .toList();

    expect(dots(), hasLength(4));
    expect(dots()[0].selected, isTrue);

    await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
    await settleUi(tester);
    expect(_card(2), findsOneWidget);
    expect(dots()[2].selected, isTrue);

    await tester.tap(_tab('when'));
    await settleUi(tester);
    ChoiceChip chip(int i) =>
        tester.widget<ChoiceChip>(find.byKey(ValueKey('chart-dot-$i')));
    expect(dots(), isEmpty);
    expect(
      [for (var i = 0; i < 4; i++) (chip(i).label as Text).data],
      ['Daily', 'Balance', 'Heatmap', 'Weekly'],
    );
    expect(chip(0).selected, isTrue);
    await tester.tap(find.byKey(const ValueKey('chart-dot-3')));
    await settleUi(tester);
    expect(_card(7), findsOneWidget);
    expect(chip(0).selected, isFalse);
    expect(chip(3).selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the heatmap card names itself "Spending by day"', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);
    await tester.tap(_tab('when'));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
    await settleUi(tester);

    final title = find.byKey(const ValueKey('heatmap-title'));
    expect(title, findsOneWidget);
    final text = tester.widget<Text>(title);
    expect(text.data, 'Spending by day');
    expect(text.style!.fontSize, 16);
    expect(text.style!.fontWeight, FontWeight.w600);
    final titleRect = tester.getRect(title);
    final gridRect = tester.getRect(find.byKey(const ValueKey('heatmap-grid')));
    expect(titleRect.bottom, lessThanOrEqualTo(gridRect.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('seven expense categories at 1.6x stay reachable, with no '
      'overflow on 412x915', (tester) async {
    usePhoneLayout(tester, const Size(412, 915));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final provider = await _seedSeven(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    final names = CategoryRegistry.expenseCategories()
        .take(7)
        .map((meta) => meta.name)
        .toList();
    for (var i = 0; i < 7; i++) {
      expect(
        find.byKey(ValueKey('breakdown-ranked-row-$i')),
        findsOneWidget,
        reason: 'row ${i + 1} is laid out, not clipped away',
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('breakdown-body-expenses')),
          matching: find.text(names[i]),
        ),
        findsOneWidget,
      );
    }

    // The pinned total stays on screen after the last row, and every row can
    // be reached without a RenderFlex overflow.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('breakdown-total-expenses')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await settleUi(tester);
    expect(
      find.byKey(const ValueKey('breakdown-total-expenses')),
      findsOneWidget,
    );
    final totalRect = tester.getRect(
      find.byKey(const ValueKey('breakdown-total-expenses')),
    );
    final lastRow = tester.getRect(
      find.byKey(const ValueKey('breakdown-ranked-row-6')),
    );
    expect(totalRect.top, greaterThanOrEqualTo(lastRow.bottom - 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the last selected tab survives a rebuild for the session', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    await tester.tap(_tab('when'));
    await settleUi(tester);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    expectSection(tester, 'when');
    expect(find.byType(DailyTotalsChart), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the chart area is capped at 720dp and centred on a wide '
      'surface', (tester) async {
    useViewport(tester, const Size(1052, 1400));
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    final area = tester.getRect(
      find.byKey(const ValueKey('transaction-chart-area')),
    );
    expect(area.width, lessThanOrEqualTo(720));
    expect(area.center.dx, closeTo(1052 / 2, 1.0));

    for (final key in [
      'transaction-chart-tab-where',
      'transaction-chart-tab-when',
      'transaction-chart-content',
      'breakdown-body-expenses',
    ]) {
      final rect = tester.getRect(find.byKey(ValueKey(key)));
      expect(rect.left, greaterThanOrEqualTo(area.left - 0.5));
      expect(rect.right, lessThanOrEqualTo(area.right + 0.5));
    }

    // The inner sub-tabs are intrinsic, not halves.
    final expenses = tester.getRect(
      find.byKey(const ValueKey('breakdown-tab-expenses')),
    );
    final income = tester.getRect(
      find.byKey(const ValueKey('breakdown-tab-income')),
    );
    expect(expenses.left, closeTo(area.left, 0.5));
    expect(income.left, greaterThanOrEqualTo(expenses.right - 0.5));
    expect(expenses.width + income.width, lessThan(area.width / 2));

    await tester.tap(_tab('when'));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
    await settleUi(tester);

    // The heatmap is flat on the page: full width up to 412, centred.
    final page = tester.getRect(_card(6));
    final card = tester.getRect(find.byKey(const ValueKey('heatmap-card')));
    final grid = tester.getRect(find.byKey(const ValueKey('heatmap-grid')));
    expect(card.width, closeTo(HeatmapCard.maxWidth, 0.5));
    expect(card.center.dx, closeTo(page.center.dx, 1.0));
    expect(grid.width, closeTo(card.width, 1.0));
    expect(grid.bottom, lessThanOrEqualTo(page.bottom + 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('16 categories grow the Where card and list every row', (
    tester,
  ) async {
    useViewport(tester, const Size(1052, 2400));
    final provider = await _seedMany(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openArea(tester);

    final cardHeight = BreakdownPager.cardHeightFor(
      count: 16,
      view: BreakdownView.bar,
      textScale: 1,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('graphs-page-box'))).height,
      closeTo(cardHeight, 0.5),
    );
    expect(cardHeight, greaterThan(400));

    for (var i = 0; i < 16; i++) {
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('breakdown-body-expenses')),
          matching: find.text('Category ${i + 1}'),
        ),
        findsOneWidget,
        reason: 'Category ${i + 1} is listed',
      );
    }

    await tester.tap(_tab('when'));
    await settleUi(tester);
    expect(
      tester.getSize(find.byKey(const ValueKey('graphs-page-box'))).height,
      closeTo(DailyTotalsChart.heightFor(1), 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the old bottom section is gone and the chart view is separate', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);

    expect(find.text('When did it change'), findsNothing);
    expect(find.text('Recent entries'), findsOneWidget);
    expect(find.text('When it changed'), findsNothing);

    await _openArea(tester);
    expect(find.text('When it changed'), findsOneWidget);
    expect(find.text('Where it went'), findsOneWidget);
    expect(find.text('Recent entries'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
