// "Where it went": Expenses as a ranked list of 4dp tracks, Income as the ring
// and its legend, one intrinsic height and one 48dp control row.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/breakdown_pager.dart';
import 'package:daily_companion/widgets/category_bar.dart';

import 'test_viewports.dart';

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<CategoryBarSegment> _expenseSegments(int n) {
  final all = CategoryRegistry.expenseCategories();
  return [
    for (var i = 0; i < n && i < all.length; i++)
      CategoryBarSegment(meta: all[i], amount: 1000.0 - i * 100),
  ];
}

List<CategoryBarSegment> _incomeSegments(int n) {
  final all = CategoryRegistry.incomeCategories();
  return [
    for (var i = 0; i < n && i < all.length; i++)
      CategoryBarSegment(meta: all[i], amount: 4000.0 - i * 500),
  ];
}

Widget _host(
  List<CategoryBarSegment> expenses, {
  List<CategoryBarSegment>? income,
  String symbol = 'Rs. ',
}) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: ListView(
        padding: AppSpacing.screenPadding,
        children: [
          BreakdownPager(
            showTitle: false,
            expenseSegments: expenses,
            incomeSegments: income ?? _incomeSegments(2),
            currencySymbol: symbol,
          ),
        ],
      ),
    ),
  );
}

Widget _hostAtWidth(double width, List<CategoryBarSegment> expenses) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Center(
          child: SizedBox(
            width: width,
            child: BreakdownPager(
              showTitle: false,
              expenseSegments: expenses,
              incomeSegments: const [],
              currencySymbol: 'Rs. ',
            ),
          ),
        ),
      ),
    ),
  );
}

List<CategoryBarSegment> _customSegments(int n) {
  return [
    for (var i = 0; i < n; i++)
      CategoryBarSegment(
        meta: CategoryMeta(
          id: 'custom:$i',
          name: 'Category ${i + 1}',
          icon: Icons.circle,
          color: Color(0xFF000000 + i * 0x101010),
          popularity: 0,
        ),
        amount: 1000.0 - i * 10,
      ),
  ];
}

Finder _tab(String id) => find.byKey(ValueKey('breakdown-tab-$id'));
Finder _toggle(String view) => find.byKey(ValueKey('breakdown-view-$view'));
Finder _fill(String view) => find.byKey(ValueKey('breakdown-view-$view-fill'));

void main() {
  test('legend percentages sum to exactly 100 in the 99% and 101% cases', () {
    final ninetyNine = legendPercentShares([333, 333, 334], 1000);
    expect(ninetyNine, hasLength(3));
    expect(ninetyNine.fold<int>(0, (sum, share) => sum + share), 100);
    expect(ninetyNine, [33, 33, 34]);

    final oneOhOne = legendPercentShares([336, 336, 328], 1000);
    expect(oneOhOne, hasLength(3));
    expect(oneOhOne.fold<int>(0, (sum, share) => sum + share), 100);
    expect(oneOhOne, [34, 33, 33]);
  });

  test('the page height is intrinsic to its rows or ring', () {
    // Bar: the control row, the ranked rows and the pinned total.
    expect(
      BreakdownPager.heightForPage(
        count: 3,
        view: BreakdownView.bar,
        textScale: 1,
      ),
      BreakdownPager.controlHeight +
          3 * BreakdownPager.rankedRowHeight +
          BreakdownPager.totalRowHeight,
    );
    // Ring: the control row, the taller of the ring and its legend, the total.
    expect(
      BreakdownPager.heightForPage(
        count: 2,
        view: BreakdownView.donut,
        textScale: 1,
      ),
      BreakdownPager.controlHeight +
          BreakdownPager.donutDiameter +
          BreakdownPager.totalRowHeight,
    );
    expect(
      BreakdownPager.heightForPage(
        count: 6,
        view: BreakdownView.bar,
        textScale: 1.6,
      ),
      greaterThan(
        BreakdownPager.heightForPage(
          count: 6,
          view: BreakdownView.bar,
          textScale: 1,
        ),
      ),
    );
  });

  testWidgets('Expenses opens as the ranked list and pins the total', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final segments = _expenseSegments(3);
    await tester.pumpWidget(_host(segments));
    await settleUi(tester);

    final pager = find.byKey(const ValueKey('breakdown-pager'));
    expect(
      tester.getSize(pager).height,
      closeTo(
        BreakdownPager.heightForPage(
          count: 3,
          view: BreakdownView.bar,
          textScale: 1,
        ),
        0.5,
      ),
    );

    // Every category is a row with its own 4dp track.
    for (var i = 0; i < segments.length; i++) {
      expect(
        find.descendant(of: pager, matching: find.text(segments[i].meta.name)),
        findsOneWidget,
      );
      final track = tester.getSize(
        find.byKey(ValueKey('breakdown-ranked-track-$i')),
      );
      expect(track.height, BreakdownPager.barHeight);
      expect(track.height, 4);
    }
    expect(find.text('Total'), findsOneWidget);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('breakdown-total-expenses')))
          .height,
      BreakdownPager.totalRowHeight,
    );

    // The ring is not drawn until Income is chosen.
    expect(find.byType(PieChart), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only the selected direction is in the tree', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host(_expenseSegments(3)));
    await settleUi(tester);

    expect(find.byKey(const ValueKey('breakdown-page-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('breakdown-page-1')), findsNothing);
  });

  testWidgets('the sub-tabs move the page and keep a 48dp target', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host(_expenseSegments(3)));
    await settleUi(tester);

    for (final id in ['expenses', 'income']) {
      expect(
        tester.getSize(_tab(id)).height,
        greaterThanOrEqualTo(48),
        reason: 'the sub-tab answers taps across the owner 48dp floor',
      );
    }

    await tester.tap(_tab('income'));
    await settleUi(tester);
    expect(find.byType(PieChart), findsOneWidget);
    expect(find.byKey(const ValueKey('breakdown-page-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('breakdown-page-0')), findsNothing);

    await tester.tap(_tab('expenses'));
    await settleUi(tester);
    expect(find.byType(PieChart), findsNothing);
  });

  testWidgets('a swipe moves to income and back', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host(_expenseSegments(3)));
    await settleUi(tester);

    await tester.drag(
      find.byKey(const ValueKey('breakdown-body-expenses')),
      const Offset(-320, 0),
    );
    await settleUi(tester);
    expect(find.byType(PieChart), findsOneWidget);

    await tester.drag(find.byType(PieChart), const Offset(320, 0));
    await settleUi(tester);
    expect(find.byType(PieChart), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar/donut pill is a 48dp target around a 40x32 fill', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host(_expenseSegments(3)));
    await settleUi(tester);

    for (final view in ['bar', 'donut']) {
      final size = tester.getSize(_toggle(view));
      expect(size.width, greaterThanOrEqualTo(48));
      expect(size.height, greaterThanOrEqualTo(48));
    }
    expect(tester.getSize(_fill('bar')), const Size(40, 32));

    await tester.tap(_toggle('donut'));
    await settleUi(tester);
    expect(find.byType(PieChart), findsOneWidget);
    expect(_fill('donut'), findsOneWidget);
    expect(_fill('bar'), findsNothing);
    expect(tester.getSize(_fill('donut')), const Size(40, 32));
  });

  testWidgets('the ring is 150 across and 20 thick with no centre text', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host(_expenseSegments(3)));
    await settleUi(tester);

    await tester.tap(_tab('income'));
    await settleUi(tester);

    final chart = tester.widget<PieChart>(find.byType(PieChart));
    expect(chart.data.centerSpaceRadius, BreakdownPager.ringHoleRadius);
    expect(
      chart.data.centerSpaceRadius + chart.data.sections.first.radius,
      BreakdownPager.donutDiameter / 2,
    );
    expect(chart.data.sections.first.radius, BreakdownPager.donutThickness);
    expect(
      tester.getSize(find.byType(PieChart)).width,
      BreakdownPager.donutDiameter,
    );
    expect(
      find.descendant(of: find.byType(PieChart), matching: find.byType(Text)),
      findsNothing,
      reason: 'the total lives in the pinned row, not inside the ring',
    );
  });

  testWidgets('income lists every category beside the ring with its share', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final segments = _incomeSegments(6);
    final total = segments.fold<double>(0, (sum, s) => sum + s.amount);
    final shares = legendPercentShares([
      for (final segment in segments) segment.amount,
    ], total);
    await tester.pumpWidget(_host(_expenseSegments(3), income: segments));
    await settleUi(tester);
    await tester.tap(_tab('income'));
    await settleUi(tester);

    for (var i = 0; i < segments.length; i++) {
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('breakdown-pager')),
          matching: find.text(segments[i].meta.name),
        ),
        findsOneWidget,
      );
      expect(find.text('${shares[i]}%'), findsOneWidget);
    }
    expect(find.text('Other'), findsNothing);
    expect(find.text(AppFormat.money(total, symbol: 'Rs. ')), findsOneWidget);
  });

  testWidgets('an empty income page says so and draws the outline', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_host(_expenseSegments(3), income: const []));
    await settleUi(tester);

    await tester.tap(_tab('income'));
    await settleUi(tester);

    expect(find.text('No income this month.'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('breakdown-empty-outline-income')),
      findsOneWidget,
    );
    expect(find.text('Total'), findsNothing);
  });

  testWidgets('fits 360dp at 1.3x text in both views and both directions', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      _host(_expenseSegments(6), income: _incomeSegments(6)),
    );
    await settleUi(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(_toggle('donut'));
    await settleUi(tester);
    expect(tester.takeException(), isNull);

    await tester.tap(_tab('income'));
    await settleUi(tester);
    expect(tester.takeException(), isNull);

    final pager = tester.getSize(find.byKey(const ValueKey('breakdown-pager')));
    expect(
      pager.height,
      closeTo(
        BreakdownPager.heightForPage(
          count: 6,
          view: BreakdownView.donut,
          textScale: 1.3,
        ),
        0.5,
      ),
    );
  });

  for (final width in [360.0, 412.0]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets('pins the total below the last row at '
          '${width.toInt()}dp and ${scale}x', (tester) async {
        usePhoneLayout(tester, Size(width, 915));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        final segments = _expenseSegments(6);
        await tester.pumpWidget(_host(segments));
        await settleUi(tester);

        final pager = tester.getRect(
          find.byKey(const ValueKey('breakdown-pager')),
        );
        final total = tester.getRect(
          find.byKey(const ValueKey('breakdown-total-expenses')),
        );
        final lastRow = tester.getRect(
          find.byKey(ValueKey('breakdown-ranked-row-${segments.length - 1}')),
        );
        expect(total.top, greaterThanOrEqualTo(lastRow.bottom - 0.5));
        expect(total.bottom, lessThanOrEqualTo(pager.bottom + 0.5));
        for (var i = 0; i < segments.length; i++) {
          expect(
            find.byKey(ValueKey('breakdown-ranked-row-$i')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  group('the pinned total lines up with the ranked amounts', () {
    testWidgets('the total amount shares the last row amount right edge', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Small amounts keep the total narrower than half the free row, which is
      // exactly the case the old Spacer + Flexible split left mid-row.
      final segments = [
        for (var i = 0; i < 6; i++)
          CategoryBarSegment(
            meta: CategoryMeta(
              id: 'custom:$i',
              name: 'Category ${i + 1}',
              icon: Icons.circle,
              color: Color(0xFF000000 + i * 0x101010),
              popularity: 0,
            ),
            amount: 6.0 - i,
          ),
      ];
      final total = segments.fold<double>(0, (sum, s) => sum + s.amount);
      await tester.pumpWidget(_host(segments));
      await settleUi(tester);

      final totalAmount = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('breakdown-total-expenses')),
          matching: find.text(AppFormat.money(total, symbol: 'Rs. ')),
        ),
      );
      final lastAmount = tester.getRect(
        find.descendant(
          of: find.byKey(
            ValueKey('breakdown-ranked-row-${segments.length - 1}'),
          ),
          matching: find.text(
            AppFormat.money(segments.last.amount, symbol: 'Rs. '),
          ),
        ),
      );

      expect(
        totalAmount.right,
        closeTo(lastAmount.right, 1.5),
        reason: 'the total is the bottom line of the same money column',
      );
      expect(totalAmount.left, lessThan(totalAmount.right));
    });

    testWidgets('a very large total scales down without overflow at 1.5x', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(360, 915));
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final segments = [
        for (var i = 0; i < 5; i++)
          CategoryBarSegment(
            meta: CategoryMeta(
              id: 'custom:$i',
              name: 'Category ${i + 1}',
              icon: Icons.circle,
              color: Color(0xFF000000 + i * 0x101010),
              popularity: 0,
            ),
            amount: 987654321.98 - i * 111111.11,
          ),
      ];
      final total = segments.fold<double>(0, (sum, s) => sum + s.amount);
      await tester.pumpWidget(_hostAtWidth(360, segments));
      await settleUi(tester);

      expect(tester.takeException(), isNull);
      final totalRow = tester.getRect(
        find.byKey(const ValueKey('breakdown-total-expenses')),
      );
      final amount = tester.getRect(
        find.descendant(
          of: find.byKey(const ValueKey('breakdown-total-expenses')),
          matching: find.text(AppFormat.money(total, symbol: 'Rs. ')),
        ),
      );
      expect(amount.right, lessThanOrEqualTo(totalRow.right + 0.5));
      expect(amount.left, greaterThanOrEqualTo(totalRow.left - 0.5));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the intrinsic height grows for a long list', (tester) async {
    usePhoneLayout(tester, const Size(412, 2000));
    final segments = _customSegments(16);
    await tester.pumpWidget(_hostAtWidth(380, segments));
    await settleUi(tester);

    final expected = BreakdownPager.heightForPage(
      count: 16,
      view: BreakdownView.bar,
      textScale: 1,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('breakdown-pager'))).height,
      closeTo(expected, 0.5),
    );
    for (var i = 0; i < segments.length; i++) {
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('breakdown-pager')),
          matching: find.text(segments[i].meta.name),
        ),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('16 categories fit without scrolling and every name is drawn', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(760, 1400));
    final segments = _customSegments(16);
    await tester.pumpWidget(_hostAtWidth(720, segments));
    await settleUi(tester);

    final scroll = find.byKey(const ValueKey('breakdown-scroll-expenses'));
    expect(scroll, findsOneWidget);
    final scrollable = tester.state<ScrollableState>(
      find.descendant(of: scroll, matching: find.byType(Scrollable)),
    );
    expect(
      scrollable.position.maxScrollExtent,
      0,
      reason: 'the rows fit the measured card, so the body does not scroll',
    );
    expect(find.text('Total'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
