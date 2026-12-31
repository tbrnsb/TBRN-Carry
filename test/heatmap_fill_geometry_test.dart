// Geometry guards for the design-final Heatmap card (the third page of the
// "When it changed" pager in TransactionChartArea).
//
// The card is always six rows of 42 square cells, seven equal columns, with
// neighbouring-month days drawn as dashed outlines. It is full chart width up
// to 412dp and centred beyond that; the pager reserves its width-derived
// height so switching outer tabs cannot move the ledger.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/category_bar.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart' show DayTotal;
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'test_viewports.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<DayTotal> _november2026() {
  const expenses = <int, double>{
    2: 640,
    4: 1250,
    6: 180,
    7: 3200,
    11: 90,
    13: 760,
    15: 415,
    18: 2200,
    21: 128,
    23: 540,
    26: 980,
    29: 1500,
    30: 75,
  };
  return [
    for (var day = 1; day <= 30; day++)
      DayTotal(
        date: DateTime(2026, 11, day),
        income: day == 1 ? 18000 : (day == 15 ? 4000 : 0),
        expenses: expenses[day] ?? 0,
      ),
  ];
}

CategoryBarSegment _segment(String name, double amount, int index) =>
    CategoryBarSegment(
      meta: CategoryMeta(
        id: 'geometry-$index',
        name: name,
        icon: Icons.shopping_basket_outlined,
        color: const Color(0xFF6B7F6B),
        popularity: 1,
      ),
      amount: amount,
    );

List<CategoryBarSegment> get _expenses => [
  _segment('Groceries', 2400, 0),
  _segment('Commute', 1320, 1),
  _segment('Household', 860, 2),
];

List<CategoryBarSegment> get _income => [
  _segment('Salary', 18000, 3),
  _segment('Side work', 4000, 4),
];

Widget _host({double? width}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.darkFor(AppPalette.solitude),
  home: Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: SizedBox(
          width: width,
          child: TransactionChartArea(
            expenseSegments: _expenses,
            incomeSegments: _income,
            currencySymbol: 'Rs. ',
            dailyTotals: _november2026(),
          ),
        ),
      ),
    ),
  ),
);

Future<void> _openHeatmap(
  WidgetTester tester, {
  Size size = const Size(412, 915),
  double scale = 1.0,
  double? width,
}) async {
  usePhoneLayout(tester, size);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  TransactionChartArea.resetLastTab();

  await tester.pumpWidget(_host(width: width));
  await _settle(tester);

  // The pager opens on Daily; the Heatmap is dot 2 after the When tab.
  await tester.tap(find.text('When it changed'));
  await _settle(tester);
  await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
  await _settle(tester);
}

void main() {
  testWidgets('the card is six rows of seven square cells, 42 in all', (
    tester,
  ) async {
    await _openHeatmap(tester);

    expect(find.byType(HeatmapCard), findsOneWidget);
    expect(find.byKey(const ValueKey('heatmap-grid')), findsOneWidget);

    final tops = <int, double>{};
    for (var row = 0; row < 6; row++) {
      var previousLeft = double.negativeInfinity;
      for (var column = 0; column < 7; column++) {
        final rect = tester.getRect(
          find.byKey(ValueKey('heatmap-cell-$row-$column')),
        );
        expect(
          rect.width,
          closeTo(rect.height, 0.01),
          reason: 'cell $row-$column is not square',
        );
        if (column == 0) tops[row] = rect.top;
        if (column > 0) {
          expect(
            rect.top,
            closeTo(tops[row]!, 0.01),
            reason: 'row $row is not one line',
          );
        }
        expect(rect.left, greaterThan(previousLeft));
        previousLeft = rect.left;
      }
    }
    // Six distinct rows, each one line high.
    expect(tops.values.toSet(), hasLength(6));
    expect(tester.takeException(), isNull);
  });

  testWidgets('neighbouring-month days are dashed and not tappable', (
    tester,
  ) async {
    await _openHeatmap(tester);

    // November 2026 starts on a Sunday, so row 0 columns 0..5 are October.
    final neighbour = find.byKey(const ValueKey('heatmap-neighbour-0-0'));
    expect(neighbour, findsOneWidget);
    expect(
      find.descendant(of: neighbour, matching: find.byType(CustomPaint)),
      findsOneWidget,
      reason: 'the neighbour cell is a dashed CustomPaint outline',
    );
    expect(
      find.descendant(of: neighbour, matching: find.byType(GestureDetector)),
      findsNothing,
      reason: 'a neighbouring-month day must not be tappable',
    );

    // Every one of the 42 slots exists, and only the 30 November days are
    // tappable.
    for (var row = 0; row < 6; row++) {
      for (var column = 0; column < 7; column++) {
        expect(
          find.byKey(ValueKey('heatmap-cell-$row-$column')),
          findsOneWidget,
        );
      }
    }
    for (var day = 1; day <= 30; day++) {
      expect(find.byKey(ValueKey('heatmap-day-$day')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('heatmap-day-31')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the card is 412 wide at most and centred on a wide surface', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(1052, 2200));
    TransactionChartArea.resetLastTab();
    await tester.pumpWidget(_host());
    await _settle(tester);
    await tester.tap(find.text('When it changed'));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
    await _settle(tester);

    final area = tester.getRect(
      find.byKey(const ValueKey('transaction-chart-area')),
    );
    final page = tester.getRect(find.byKey(const ValueKey('graph-card-6')));
    final card = tester.getRect(find.byKey(const ValueKey('heatmap-card')));

    expect(area.width, lessThanOrEqualTo(TransactionChartArea.maxWidth));
    expect(card.width, closeTo(HeatmapCard.maxWidth, 0.5));
    expect(card.center.dx, closeTo(area.center.dx, 1.0));
    expect(card.center.dx, closeTo(page.center.dx, 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('no overflow or clipping at 320dp and 1.6x text', (tester) async {
    await _openHeatmap(tester, size: const Size(320, 900), scale: 1.6);

    expect(tester.takeException(), isNull);

    final box = tester.getRect(find.byKey(const ValueKey('graphs-page-box')));
    final card = tester.getRect(find.byKey(const ValueKey('heatmap-card')));
    final grid = tester.getRect(find.byKey(const ValueKey('heatmap-grid')));

    expect(card.width, lessThanOrEqualTo(320 - AppSpacing.md * 2));
    expect(grid.bottom, lessThanOrEqualTo(card.bottom + 0.5));
    expect(card.bottom, lessThanOrEqualTo(box.bottom + 0.5));
    expect(card.height, greaterThan(0));
  });

  testWidgets('the chart height grows with the text scale', (tester) async {
    await _openHeatmap(tester);
    final one = tester
        .getSize(find.byKey(const ValueKey('transaction-chart-content')))
        .height;

    await _openHeatmap(tester, scale: 1.6);
    final scaled = tester
        .getSize(find.byKey(const ValueKey('transaction-chart-content')))
        .height;

    expect(scaled, greaterThan(one));
  });
}
