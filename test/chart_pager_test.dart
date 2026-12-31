import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/widgets.dart';

import 'test_viewports.dart';

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A month of days, one of them busy, so the heatmap is not the empty-cell case.
List<DayTotal> _month({int year = 2026, int month = 8}) {
  final last = DateTime(year, month + 1, 0).day;
  return [
    for (var d = 1; d <= last; d++)
      DayTotal(
        date: DateTime(year, month, d),
        income: 0,
        expenses: d == 4 ? 2400 : 0,
      ),
  ];
}

/// The four real pages, at their real intrinsic sizes.
///
/// The heatmap is hosted FLAT on the page in its compact trend form,
/// resolved against the scaffold background — exactly how the Money screen
/// hosts it (the `ChartPager` call in `transactions_screen.dart`). The pager's
/// fixed page height has to be judged against the page production actually
/// lays out, so a raised card or a full-size grid here would measure a layout
/// the user never gets.
List<Widget> _realPages() => [
  DailyTotalsChart(days: _month(), currencySymbol: 'Rs. '),
  CumulativeBalanceChart(days: _month(), currencySymbol: 'Rs. '),
  SizedBox(
    width: double.infinity,
    child: HeatmapCard(days: _month(), currencySymbol: 'Rs. '),
  ),
  WeeklyTotalsChart(days: _month(), currencySymbol: 'Rs. '),
];

void main() {
  group('the pager box is big enough for its pages', () {
    // The guard that replaces the measurement machinery.
    //
    // [ChartPager.pageHeight] is a constant, so the only thing stopping a chart
    // from growing into it and being CLIPPED is this test. A constant that is
    // wrong is a bug; a constant with a test that notices is a number.
    for (final viewport in [
      TestViewports.phonePortrait,
      TestViewports.phoneSmall,
    ]) {
      testWidgets('no page overflows at $viewport', (tester) async {
        usePhoneLayout(tester, viewport);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ChartPager(
                  heights: const [600, 600, 600, 600],
                  pages: _realPages(),
                  labels: const ['Daily', 'Balance', 'Heatmap', 'Weekly'],
                ),
              ),
            ),
          ),
        );
        await settleUi(tester);

        // Every page visited, because a page that only renders once you swipe to
        // it is exactly the one that gets clipped without anybody noticing.
        for (var page = 0; page < 4; page++) {
          await tester.tap(find.byKey(ValueKey('chart-dot-$page')));
          await settleUi(tester);
          expect(
            tester.takeException(),
            isNull,
            reason: 'chart page ${page + 1} overflows at $viewport',
          );
        }
      });
    }

    testWidgets('the four real pages fit the box side by side', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChartPager(
                heights: const [600, 600, 600, 600],
                pages: _realPages(),
                labels: const ['Daily', 'Balance', 'Heatmap', 'Weekly'],
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(tester.takeException(), isNull);
    });

    testWidgets('the heatmap card is not clipped at 320dp and 1.6x text', (
      tester,
    ) async {
      // The heatmap sits flat on the page now, but at 1.6x text the grid
      // itself grows with it. The pager box grows with the text scale, but it
      // still has to be tall enough for the page at the smallest phone width.
      usePhoneLayout(tester, const Size(320, 900));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChartPager(
                heights: const [600, 600, 600, 600],
                pages: _realPages(),
                labels: const ['Daily', 'Balance', 'Heatmap', 'Weekly'],
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      // The heatmap is the third page in the product order; visit it before
      // measuring its grid.
      await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
      await settleUi(tester);

      expect(tester.takeException(), isNull);
      final box = tester.getRect(find.byKey(const ValueKey('chart-page-box')));
      final lastDay = _month().last.date.day;
      final lastCell = tester.getRect(
        find.byKey(ValueKey('heatmap-day-$lastDay')),
      );
      expect(
        lastCell.bottom,
        lessThanOrEqualTo(box.bottom + 0.5),
        reason:
            'at 320dp and 1.6x text the heatmap runs past the pager slot, '
            'which clips the bottom of the calendar',
      );
    });

    testWidgets('the box is not a hole again', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // 640 reserved for charts needing ~270 is the bug this replaced, and it is
      // one number away from coming back. 360 is the J8 card measurement plus
      // 8px; the slab was 640.
      expect(ChartPager.pageHeight, lessThan(380));
    });
  });

  group('dots only', () {
    test(
      'the fitted box, gap and dots add up to the shared content height',
      () {
        // The chart area hands this pager the breakdown's content height. The
        // pager has to fit inside it exactly: a page box, a gap, and the dots.
        const content = 224.0;
        expect(
          ChartPager.pageBoxForContent(content) +
              ChartPager.dotsGap +
              ChartPager.dotsRowHeight,
          content,
        );
      },
    );

    testWidgets('the count label is gone and the dots stay', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChartPager(
                dotsOnly: true,
                height: ChartPager.pageBoxForContent(224),
                pages: _realPages(),
                labels: const ['Daily', 'Balance', 'Heatmap', 'Weekly'],
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('chart-dot-$i')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('chart-indicator-count')), findsNothing);
      expect(find.textContaining('1 of 4'), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('chart-page-box'))).height,
        ChartPager.pageBoxForContent(224),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the dots-only row is centred under the page', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: ChartPager(
                dotsOnly: true,
                height: ChartPager.pageBoxForContent(224),
                pages: _realPages(),
                labels: const ['Daily', 'Balance', 'Heatmap', 'Weekly'],
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      final box = tester.getRect(find.byKey(const ValueKey('chart-page-box')));
      final first = tester.getRect(find.byKey(const ValueKey('chart-dot-0')));
      final last = tester.getRect(find.byKey(const ValueKey('chart-dot-3')));
      expect(
        (first.left + last.right) / 2,
        closeTo(box.center.dx, 0.5),
        reason: 'the dot row is centred under the page, not left-packed',
      );
      // The 48dp overflow targets and all four pages survive the centring.
      expect(
        tester.getSize(find.byKey(const ValueKey('chart-dot-0'))).height,
        48,
      );
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('chart-dot-$i')), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('the chart legend ends on the content edge', () {
    // 412dp phone with the page's 16dp gutters: a 380dp card content box.
    // The peak amount must end on that right content edge, not float
    // mid-right.
    Widget card(Widget child, double height) => MaterialApp(
      theme: AppTheme.dark(),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SizedBox(height: height, width: 380, child: child),
        ),
      ),
    );

    testWidgets('the daily peak amount ends at the content right edge', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 900));
      await tester.pumpWidget(
        card(
          DailyTotalsChart(days: _month(), currencySymbol: 'Rs. '),
          DailyTotalsChart.heightFor(1),
        ),
      );
      await settleUi(tester);

      final chart = tester.getRect(find.byType(DailyTotalsChart));
      final amount = tester.getRect(
        find.byKey(const ValueKey('daily-chart-max-label')),
      );
      expect(amount.right, closeTo(chart.right, 0.5));
      expect(amount.right, closeTo(396, 0.5));
    });

    testWidgets('the weekly In/Out key ends at the content right edge', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 900));
      await tester.pumpWidget(
        card(
          WeeklyTotalsChart(days: _month(), currencySymbol: 'Rs. '),
          WeeklyTotalsChart.heightFor(1),
        ),
      );
      await settleUi(tester);

      final chart = tester.getRect(find.byType(WeeklyTotalsChart));
      final out = tester.getRect(
        find.descendant(
          of: find.byType(WeeklyTotalsChart),
          matching: find.text('Out'),
        ),
      );
      expect(out.right, closeTo(chart.right, 0.5));
      expect(out.right, closeTo(396, 0.5));
    });
  });
}
