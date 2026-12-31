// The Money screen’s charts, headings, and toolbar at phone sizes and text scales.

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/widgets/swipe_pages.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/utils/number_style.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/empty_state.dart';
import 'package:daily_companion/widgets/transaction_row.dart';
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A month with a bar on most days, in both directions.
///
/// A seeded month was ten records on one day, and the September month has a
/// few. Between them they cover the case that matters: a plot whose TALLEST bar
/// reaches the top of its own box, which is when an overlap is visible at all.
Future<void> seedAMonth() async {
  final now = DateTime.now();
  final storage = StorageService();
  for (var d = 1; d <= 28; d++) {
    await storage.addTransaction(
      Expense(
        id: 'exp-$d',
        amount: 100.0 + (d * 137) % 900,
        category: ExpenseCategory.values[d % ExpenseCategory.values.length],
        description: 'Spend $d',
        date: DateTime(now.year, now.month, d),
      ),
    );
    if (d % 5 == 0) {
      await storage.addTransaction(
        Income(
          id: 'inc-$d',
          amount: 900.0,
          category: 'freelance',
          description: 'In $d',
          date: DateTime(now.year, now.month, d),
        ),
      );
    }
  }
}

Widget _app(TransactionProvider transactions, JourneyProvider journeys) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const TransactionsScreen(),
    ),
  );
}

Future<(TransactionProvider, JourneyProvider)> _providers(
  WidgetTester tester,
) async {
  final transactions = (await tester.runAsync(() async {
    final p = TransactionProvider();
    await p.initialize();
    return p;
  }))!;
  final journeys = (await tester.runAsync(() async {
    final p = JourneyProvider();
    await p.initialize();
    return p;
  }))!;
  return (transactions, journeys);
}

void main() {
  setUpAll(() async {
    // The app's face, not Ahem. Under the test font a short label such as
    // "Nov 18" measures wider than the row's real layout allows, so the
    // 1.3x clipping question would be answered by the test font.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() {
    // The chart area's remembered outer tab is session state; a test that
    // selected the time series must not leave the next one there.
    TransactionChartArea.resetLastTab();
  });

  group('on the real screen, no chart plot reaches its own heading', () {
    // The widget-level version of this test pumps ChartPager inside a
    // SingleChildScrollView and is green at every text scale, at both viewports.
    // The device drew bars through "In and out, by day" anyway. The difference
    // is the screen around it, so this pumps TransactionsScreen itself.
    for (final scale in [1.0, 1.15, 1.3]) {
      testWidgets('no overlap at text scale $scale', (tester) async {
        tester.view.physicalSize = const Size(1080, 5200);
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.reset);

        await tester.runAsync(seedAMonth);
        final (transactions, journeys) = await _providers(tester);

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: _app(transactions, journeys),
          ),
        );
        await settleUi(tester);

        // The ledger is the default view. The charts are one switch away, and
        // the no-overlap question is about the chart view.
        final insights = find.byKey(const ValueKey('transactions-insights'));
        await tester.scrollUntilVisible(
          insights,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(insights);
        await settleUi(tester);

        // Page 1 of 4, the trend the user listed first: "In and out, by day".
        //
        // The time series lives in the chart area now, one outer tab away
        // from the breakdown, so the When tab is selected before the page dot
        // can be reached. scrollUntilVisible both scrolls and waits; a tap
        // that misses changes nothing, so the page never moves and the
        // assertion below then measures the wrong chart.
        final whenTab = find.byKey(
          const ValueKey('transaction-chart-tab-when'),
        );
        await tester.scrollUntilVisible(
          whenTab,
          400,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(whenTab);
        await settleUi(tester);

        final dot = find.byKey(const ValueKey('chart-dot-0'));
        await tester.scrollUntilVisible(
          dot,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(dot);
        await settleUi(tester);

        final title = find.text('In and out, by day');
        final plot = find.byType(BarChart);
        expect(title, findsOneWidget);
        expect(plot, findsOneWidget);

        final titleRect = tester.getRect(title);
        final plotRect = tester.getRect(plot);
        expect(
          plotRect.top,
          greaterThanOrEqualTo(titleRect.bottom),
          reason:
              'the plot starts at ${plotRect.top} and the heading ends at '
              '${titleRect.bottom} at text scale $scale -- they overlap',
        );
      });
    }
  });

  testWidgets('the period net and all-time balance are distinct amounts', (
    tester,
  ) async {
    // The expected string is format-dependent, and an earlier test in the same
    // suite may have changed the global number style.
    AppFormat.setNumberStyle(NumberStyle.commaDot);
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    // The file shares one Hive directory; earlier tests leave rows in it. This
    // test's figures are exact, so start from an empty ledger.
    await tester.runAsync(() => StorageService().clear());

    final transactions = (await tester.runAsync(() async {
      final p = TransactionProvider();
      await p.initialize();
      final now = DateTime.now();
      await p.addTransaction(
        Income(
          amount: 7400,
          category: 'salary',
          description: 'October salary',
          date: DateTime(now.year, now.month - 1, 15),
        ),
      );
      await p.addTransaction(
        Expense(
          amount: 1210,
          category: ExpenseCategory.food,
          description: 'November spending',
          date: DateTime(now.year, now.month, 3),
        ),
      );
      return p;
    }))!;
    final journeys = (await tester.runAsync(() async {
      final p = JourneyProvider();
      await p.initialize();
      return p;
    }))!;

    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    final period = find.byKey(const ValueKey('summary-period'));
    final balance = find.byKey(const ValueKey('summary-actual-balance'));
    final net = find.byKey(const ValueKey('summary-period-net'));

    expect(find.text('All-time balance'), findsOneWidget);
    expect(tester.widget<AmountText>(balance).value, 6190);
    expect(
      tester.getBottomLeft(period).dy,
      lessThan(tester.getTopLeft(balance).dy),
    );
    expect(find.descendant(of: period, matching: net), findsOneWidget);
    expect(
      find.descendant(of: net, matching: find.text('This month’s net')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<AmountText>(
            find.descendant(of: net, matching: find.byType(AmountText)),
          )
          .value,
      -1210,
    );
    for (final label in ['Income', 'Spent', 'Per day']) {
      expect(
        find.descendant(of: period, matching: find.text(label)),
        findsOneWidget,
      );
    }

    await tester.tap(find.byKey(const ValueKey('month-previous')));
    await settleUi(tester);
    expect(
      tester
          .widget<AmountText>(
            find.descendant(of: net, matching: find.byType(AmountText)),
          )
          .value,
      7400,
    );
    expect(tester.widget<AmountText>(balance).value, 6190);
  });

  testWidgets("a day header states the day's expense total", (tester) async {
    AppFormat.setNumberStyle(NumberStyle.commaDot);
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final storage = StorageService();
    await tester.runAsync(storage.clear);
    final now = DateTime.now();
    await tester.runAsync(() async {
      await storage.addTransaction(
        Expense(
          id: 'day-header-100',
          amount: 100,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: now,
        ),
      );
      await storage.addTransaction(
        Expense(
          id: 'day-header-20',
          amount: 20,
          category: ExpenseCategory.travel,
          description: 'Bus',
          date: now,
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    final day = DateTime(now.year, now.month, now.day);
    final header = find.byKey(ValueKey('day-${day.toIso8601String()}'));
    expect(header, findsOneWidget);

    // The total belongs to the HEADER, not to one of the rows below it: two
    // expenses on one day read as one 120, and each row keeps its own signed
    // amount. The header is SIGNED and stated as an outflow, so it reads
    // `-Rs. 120.00` — a day total that dropped its sign read as money in.
    final total = AppFormat.signedMoney(120, isExpense: true, symbol: 'Rs. ');
    expect(
      find.descendant(of: header, matching: find.text(total)),
      findsOneWidget,
    );

    // The v3 leader geometry: date left, day total right.
    final labelRect = tester.getRect(
      find.descendant(of: header, matching: find.text('Today')),
    );
    final totalRect = tester.getRect(
      find.descendant(of: header, matching: find.text(total)),
    );
    expect(labelRect.right, lessThan(totalRect.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets("a Yesterday header reads as an outflow: -Rs. 1,250.50", (
    tester,
  ) async {
    AppFormat.setNumberStyle(NumberStyle.commaDot);
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final now = DateTime.now();
    final yesterday = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 1));

    final storage = StorageService();
    await tester.runAsync(storage.clear);
    await tester.runAsync(() async {
      await storage.addTransaction(
        Expense(
          id: 'yesterday-1',
          amount: 1250.50,
          category: ExpenseCategory.food,
          description: 'Lakeside dinner',
          date: yesterday,
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    // A month boundary is not what this test is about: if yesterday belongs
    // to the previous month, open that month first.
    if (yesterday.year != now.year || yesterday.month != now.month) {
      await tester.tap(find.byKey(const ValueKey('month-previous')));
      await settleUi(tester);
    }

    final header = find.byKey(ValueKey('day-${yesterday.toIso8601String()}'));
    expect(header, findsOneWidget);
    expect(
      find.descendant(of: header, matching: find.text('Yesterday')),
      findsOneWidget,
    );

    // The header's total is SIGNED and stated as an expense: the ledger
    // records the outflow without a minus, so the header says it.
    final total = AppFormat.signedMoney(
      1250.50,
      isExpense: true,
      symbol: 'Rs. ',
    );
    expect(total, '-Rs. 1,250.50');
    expect(
      find.descendant(of: header, matching: find.text(total)),
      findsOneWidget,
    );

    final amount = tester.widget<AmountText>(
      find.descendant(of: header, matching: find.byType(AmountText)),
    );
    expect(amount.sign, AmountSign.signed);
    expect(amount.isExpense, isTrue);

    // Label in the quiet ink, value at the row's right edge: the design's day
    // header is 13/500 on the secondary tone over a 16/700 total.
    final roles = DesignRoles.of(tester.element(header));
    final label = tester.widget<Text>(
      find.descendant(of: header, matching: find.text('Yesterday')),
    );
    expect(label.style!.color, roles.sub);
    expect(label.style!.fontSize, 13);
    expect(label.style!.fontWeight, FontWeight.w500);
    final totalText = tester.widget<Text>(
      find.descendant(of: header, matching: find.text(total)),
    );
    expect(totalText.style!.fontSize, 16);
    expect(totalText.style!.fontWeight, FontWeight.w700);
    final labelRect = tester.getRect(
      find.descendant(of: header, matching: find.text('Yesterday')),
    );
    final totalRect = tester.getRect(
      find.descendant(of: header, matching: find.text(total)),
    );
    final headerRect = tester.getRect(header);
    expect(labelRect.left, closeTo(headerRect.left, 1.0));
    expect(
      totalRect.right,
      closeTo(headerRect.right, 1.0),
      reason: 'the day total ends at the row content edge',
    );
    expect(labelRect.right, lessThan(totalRect.left));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a past day header is MMMd and unclipped at 1.3x on 360dp', (
    tester,
  ) async {
    // The audit read this header as "Nov 18, 2..." — the year was the part
    // that did not fit. MMMd names the day inside the month already on screen.
    AppFormat.setNumberStyle(NumberStyle.commaDot);
    usePhoneLayout(tester, const Size(360, 1200));

    final storage = StorageService();
    await tester.runAsync(storage.clear);
    final now = DateTime.now();
    final day = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(const Duration(days: 5));

    await tester.runAsync(() async {
      await storage.addTransaction(
        Expense(
          id: 'past-day-header',
          amount: 1250.50,
          category: ExpenseCategory.food,
          description: 'Lakeside dinner',
          date: day,
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: _app(transactions, journeys),
      ),
    );
    await settleUi(tester);

    // Five days back can cross a month boundary; open that month the way a
    // reader would.
    if (day.year != now.year || day.month != now.month) {
      await tester.tap(find.byKey(const ValueKey('month-previous')));
      await settleUi(tester);
    }

    final header = find.byKey(ValueKey('day-${day.toIso8601String()}'));
    expect(header, findsOneWidget);
    final label = DateFormat.MMMd().format(day);
    final labelFinder = find.descendant(of: header, matching: find.text(label));
    expect(labelFinder, findsOneWidget);
    expect(
      find.descendant(
        of: header,
        matching: find.text(DateFormat.yMMMd().format(day)),
      ),
      findsNothing,
      reason: 'the year is what used to clip the label',
    );
    expect(
      tester.renderObject<RenderParagraph>(labelFinder).didExceedMaxLines,
      isFalse,
    );

    // The day total still ends the row.
    final headerRect = tester.getRect(header);
    final totalRect = tester.getRect(
      find.descendant(of: header, matching: find.byType(AmountText)),
    );
    expect(totalRect.right, closeTo(headerRect.right, 1.0));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the summary precedes the section tabs and the ledger', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 5400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await StorageService().clear();
      await StorageService().addTransaction(
        Expense(
          amount: 100,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: DateTime.now(),
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    double topOf(Finder finder) => tester.getRect(finder).top;
    final month = topOf(find.byKey(const ValueKey('month-label')));
    final summary = topOf(find.byKey(const ValueKey('summary-period-net')));
    final insights = find.byKey(const ValueKey('transactions-insights'));
    final insightsAction = topOf(insights);
    final recent = topOf(find.text('Recent entries'));
    final chips = topOf(find.byKey(const ValueKey('ledger-filter-expenses')));

    expect(month, lessThan(summary));
    expect(summary, lessThan(insightsAction));
    expect(insightsAction, lessThan(recent));
    expect(recent, lessThan(chips));
    expect(find.byKey(const ValueKey('transaction-chart-area')), findsNothing);

    final ledger = find.byKey(const ValueKey('transactions-ledger'));
    expect(ledger, findsOne);
    expect(find.text('Ledger'), findsOne);
    expect(find.text('View insights'), findsOneWidget);
    await tester.tap(insights);
    await settleUi(tester);
    expect(
      find.byKey(const ValueKey('transaction-chart-area')),
      findsOneWidget,
    );
    expect(find.text('Recent entries'), findsNothing);
    expect(ledger, findsOne);
    expect(insights, findsOne);
    await tester.tap(ledger);
    await settleUi(tester);
    expect(find.text('Recent entries'), findsOne);
    expect(find.byKey(const ValueKey('transaction-chart-area')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the printed amounts align and count both entries', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 5400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(() async {
      await StorageService().clear();
      await StorageService().addTransaction(
        Income(
          amount: 400,
          category: 'salary',
          description: 'Pay',
          date: DateTime.now(),
        ),
      );
      await StorageService().addTransaction(
        Expense(
          amount: 100,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: DateTime.now(),
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    final period = find.byKey(const ValueKey('summary-period'));
    final paper = find.byKey(const ValueKey('summary-balance-band'));
    Finder printed(String text) =>
        find.descendant(of: paper, matching: find.textContaining(text));
    expect(find.descendant(of: period, matching: paper), findsOneWidget);
    expect(printed('2 entries'), findsOneWidget);
    expect(printed('− '), findsOneWidget);
    expect(
      tester.getTopRight(printed('400.00')).dx,
      closeTo(tester.getTopRight(printed('100.00')).dx, .1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the ledger has no bottom fade over its last rows', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.runAsync(() => StorageService().clear());
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    expect(
      find.byKey(const ValueKey('transactions-bottom-fade')),
      findsNothing,
      reason: 'the owner called the 110dp fade a blur and asked for it gone',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the payment split follows the all-time balance', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime.now();
    final storage = StorageService();
    await tester.runAsync(() async {
      await storage.clear();
      await storage.addTransaction(
        Income(
          amount: 300,
          category: 'salary',
          description: 'Cash in',
          paymentMethod: PaymentMethod.cash,
          date: DateTime(now.year, now.month, 1),
        ),
      );
      await storage.addTransaction(
        Expense(
          amount: 50,
          category: ExpenseCategory.food,
          description: 'Online out',
          paymentMethod: PaymentMethod.online,
          date: DateTime(now.year, now.month, 2),
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    final band = tester.getRect(
      find.byKey(const ValueKey('summary-balance-band')),
    );
    final period = tester.getRect(find.byKey(const ValueKey('summary-period')));
    final split = find.byKey(const ValueKey('summary-payment-split'));
    final splitRect = tester.getRect(split);
    final balance = tester.getRect(
      find.byKey(const ValueKey('summary-actual-balance')),
    );
    expect(
      band.width,
      tester.view.physicalSize.width / tester.view.devicePixelRatio - 70,
    );
    expect(splitRect.top, greaterThan(balance.bottom));
    expect(period.bottom, lessThan(balance.top));
    expect(splitRect.left, closeTo(band.left - 19, 1));
    expect(splitRect.right, closeTo(band.right + 19, 1));

    // Cash keeps the wider first column on a tie.
    final cash = tester.getRect(find.byKey(const ValueKey('summary-cash')));
    final online = tester.getRect(find.byKey(const ValueKey('summary-online')));
    final available = splitRect.width - AppSpacing.xs;
    expect(cash.width, closeTo(available * 0.7, 1));
    expect(online.width, closeTo(available * 0.3, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a chip narrows the ledger and leaves the charts alone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 5200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.runAsync(seedAMonth);
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    // The chips are a LEDGER filter. The month's chart area is a separate
    // view, so the chip must not remove the chart's data.
    await tester.tap(find.byKey(const ValueKey('ledger-filter-expenses')));
    await settleUi(tester);
    expect(find.byKey(const ValueKey('transaction-chart-area')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('transactions-insights')));
    await settleUi(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('transaction-chart-area')),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await settleUi(tester);
    expect(find.byKey(const ValueKey('graphs-page-box')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('transaction-chart-tab-when')));
    await settleUi(tester);
    expect(find.byKey(const ValueKey('graph-card-4')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('transaction-chart-tab-where')));
    await settleUi(tester);
    expect(find.byKey(const ValueKey('graph-card-0')), findsOneWidget);
  });

  group('a filter change cannot strand the breakdown', () {
    // THE REPORTED CRASH ON THE REAL SCREEN: the breakdown used to be a pager
    // whose page LIST shrank with the chips while its index did not, so the
    // index outlived a page ("RangeError (length): Only valid value is 0: 1").
    // The pager now always has both pages — the chips filter only the ledger —
    // and this pumps the actual screen through the filter path that used to
    // crash it.
    testWidgets('tap the Income filter with both types showing', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 5200);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      await tester.runAsync(seedAMonth);
      final (transactions, journeys) = await _providers(tester);

      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);

      // The chip narrows the rows; the chart view still has both pages.
      await tester.tap(find.byKey(const ValueKey('ledger-filter-income')));
      await settleUi(tester);
      expect(
        tester.takeException(),
        isNull,
        reason: 'no RangeError: the pager always has both pages now',
      );

      await tester.tap(find.byKey(const ValueKey('transactions-insights')));
      await settleUi(tester);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('transaction-chart-area')),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('graphs-page-box')), findsOneWidget);
      // No dot furniture: the pager's two pages are named tabs.
      expect(find.byType(SwipePages), findsNothing);
      expect(find.textContaining('1 of 2'), findsNothing);
    });
  });

  group('the Add action floats by the bottom edge', () {
    const addKey = ValueKey('transactions-add');

    testWidgets('Add has a 48dp target at 1.3x on a short phone', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(360, 640));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.runAsync(() => StorageService().clear());
      final (transactions, journeys) = await _providers(tester);
      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);

      final appBar = find.byType(AppBar);
      final add = find.byKey(addKey);
      final button = tester.widget<FloatingActionButton>(add);
      final addRect = tester.getRect(add);
      expect(tester.widget<AppBar>(appBar).toolbarHeight, 72);
      expect(button.tooltip, 'Add transaction');
      expect(addRect.width, greaterThanOrEqualTo(48));
      expect(addRect.height, greaterThanOrEqualTo(48));
      final viewport = tester.getRect(find.byType(ListView));
      expect(viewport.contains(addRect.center), isTrue);
      expect(viewport.bottom, greaterThan(addRect.bottom));
      expect(addRect.center.dx, greaterThan(viewport.width * .75));
      expect(
        tester
            .widget<Scaffold>(
              find.ancestor(of: add, matching: find.byType(Scaffold)).first,
            )
            .bottomNavigationBar,
        isNull,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('holding a ledger row opens its actions', (tester) async {
      usePhoneLayout(tester, const Size(412, 750));
      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addTransaction(
          Expense(
            id: 'coffee',
            amount: 125.50,
            category: ExpenseCategory.food,
            description: 'Coffee',
            date: DateTime.now(),
          ),
        );
      });
      final (transactions, journeys) = await _providers(tester);
      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);
      final title = find.text('Coffee');
      expect(find.byIcon(Icons.more_vert_rounded), findsNothing);
      await tester.longPress(title);
      await settleUi(tester);
      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('Add opens the chooser even after scrolling', (tester) async {
      usePhoneLayout(tester, const Size(360, 640));

      final now = DateTime.now();
      final storage = StorageService();
      await tester.runAsync(() async {
        await storage.clear();
        for (var d = 1; d <= 24; d++) {
          await storage.addTransaction(
            Expense(
              id: 'toolbar-exp-$d',
              amount: 100.0 + d * 10,
              category: ExpenseCategory.food,
              description: 'Spend $d',
              date: DateTime(now.year, now.month, d),
            ),
          );
        }
      });
      final (transactions, journeys) = await _providers(tester);
      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);

      final add = find.byKey(addKey);
      final beforeScroll = tester.getRect(add);
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await settleUi(tester);
      expect(
        tester
            .state<ScrollableState>(find.byType(Scrollable).first)
            .position
            .pixels,
        greaterThan(0),
      );
      expect(tester.getRect(add), beforeScroll);
      await tester.drag(find.byType(ListView), const Offset(0, -5000));
      await settleUi(tester);
      final last = find.text('Spend 1');
      expect(tester.getBottomLeft(last).dy, lessThan(beforeScroll.top));
      expect(tester.getRect(add), beforeScroll);
      await tester.tap(add);
      await settleUi(tester);
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Add transaction'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty month keeps one Add action', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.runAsync(() => StorageService().clear());
      final (transactions, journeys) = await _providers(tester);
      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);

      expect(find.byKey(addKey), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(EmptyState),
          matching: find.text('Add transaction'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('a row without a description names its category once', () {
    Future<(TransactionProvider, JourneyProvider)> seedOneTile(
      WidgetTester tester, {
      required String description,
      DateTime? when,
    }) async {
      final storage = StorageService();
      await tester.runAsync(storage.clear);
      final now = when ?? DateTime.now();
      await tester.runAsync(
        () => storage.addTransaction(
          Expense(
            id: 'tile-exp',
            amount: 120,
            category: ExpenseCategory.food,
            description: description,
            date: now,
          ),
        ),
      );
      return await _providers(tester);
    }

    testWidgets('an empty description falls back to the category, and the '
        'meta is the time alone', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // The exact instant the row is dated with, so the expected subtitle is
      // not a second `DateTime.now()` that could land on the other side of a
      // minute boundary.
      final now = DateTime.now();
      final (transactions, journeys) = await seedOneTile(
        tester,
        description: '',
        when: now,
      );
      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);

      // The row: title Food, meta without a second Food.
      final rowFinder = find.byKey(const ValueKey('tile-exp'));
      await tester.scrollUntilVisible(
        rowFinder,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(rowFinder, findsOneWidget);
      final row = tester.widget<TransactionRow>(rowFinder);
      expect(row.title, 'Food');
      final meta = row.meta;
      expect(meta, isNot(contains('Food')));
      // TIME-ONLY, not EMPTY. "The category is absent" is only half the
      // contract: a meta of nothing would lose the one fact the meta is
      // still for — when the row happened. It reads exactly the clock time,
      // and nothing else.
      expect(
        meta,
        AppFormat.time(now),
        reason: 'the meta is the time alone, not an empty line',
      );
      expect(meta, matches(RegExp(r'\d{1,2}:\d{2}')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a real description keeps the category in the meta', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final (transactions, journeys) = await seedOneTile(
        tester,
        description: 'Lunch',
      );
      await tester.pumpWidget(_app(transactions, journeys));
      await settleUi(tester);

      final rowFinder = find.byKey(const ValueKey('tile-exp'));
      await tester.scrollUntilVisible(
        rowFinder,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(rowFinder, findsOneWidget);
      final row = tester.widget<TransactionRow>(rowFinder);
      expect(row.title, 'Lunch');
      expect(row.meta, contains('Food'));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a mixed day header is the signed net of its visible rows', (
    tester,
  ) async {
    AppFormat.setNumberStyle(NumberStyle.commaDot);
    usePhoneLayout(tester, const Size(412, 1600));

    final storage = StorageService();
    await tester.runAsync(storage.clear);
    final now = DateTime.now();
    await tester.runAsync(() async {
      await storage.addTransaction(
        Expense(
          id: 'mixed-out',
          amount: 100,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: now,
        ),
      );
      await storage.addTransaction(
        Income(
          id: 'mixed-in',
          amount: 250,
          category: 'freelance',
          description: 'Gig',
          date: now,
        ),
      );
    });
    final (transactions, journeys) = await _providers(tester);
    await tester.pumpWidget(_app(transactions, journeys));
    await settleUi(tester);

    final day = DateTime(now.year, now.month, now.day);
    final header = find.byKey(ValueKey('day-${day.toIso8601String()}'));

    // ALL is the NET, not the spend: 250 in and 100 out is +150.
    expect(
      find.descendant(of: header, matching: find.text('+Rs. 150.00')),
      findsOneWidget,
    );

    // The header adds up the rows the filter leaves visible, so Expenses
    // alone is the outflow it used to show.
    await tester.tap(find.byKey(const ValueKey('ledger-filter-expenses')));
    await settleUi(tester);
    expect(
      find.descendant(of: header, matching: find.text('-Rs. 100.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('+Rs. 150.00')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  group('the ledger filter is a fixed three-column segmented row', () {
    for (final width in [360.0, 412.0]) {
      for (final scale in [1.0, 1.3]) {
        testWidgets('equal 48dp segments keep their width when selected at '
            '${scale}x on ${width.toInt()}dp', (tester) async {
          usePhoneLayout(tester, Size(width, 1600));
          await tester.runAsync(() => StorageService().clear());
          final (transactions, journeys) = await _providers(tester);
          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: _app(transactions, journeys),
            ),
          );
          await settleUi(tester);

          Finder cell(String key) => find.byKey(ValueKey(key));
          final all = cell('ledger-filter-all');
          final expenses = cell('ledger-filter-expenses');
          final income = cell('ledger-filter-income');
          for (final finder in [all, expenses, income]) {
            expect(finder, findsOneWidget);
            expect(tester.getSize(finder).height, closeTo(48, 0.5));
          }

          final before = [
            tester.getSize(all).width,
            tester.getSize(expenses).width,
            tester.getSize(income).width,
          ];
          expect(before[0], closeTo(before[1], 0.5));
          expect(before[1], closeTo(before[2], 0.5));
          expect(
            before[0] * 3,
            closeTo(width - AppSpacing.md * 2 - 8, 1.0),
            reason: 'the three segments fill the control inside its 4dp pad',
          );

          final roles = DesignRoles.of(tester.element(expenses));
          final segmentWidth = before[0];

          await tester.tap(expenses);
          await settleUi(tester);

          final after = [
            tester.getSize(all).width,
            tester.getSize(expenses).width,
            tester.getSize(income).width,
          ];
          expect(after, orderedEquals(before));

          TextStyle styleOf(Finder finder) => tester
              .widget<AnimatedDefaultTextStyle>(
                find.descendant(
                  of: finder,
                  matching: find.byType(AnimatedDefaultTextStyle),
                ),
              )
              .style;

          // The selected label is onPrimary/600; the others are sub/500.
          expect(styleOf(expenses).color, roles.onPrimary);
          expect(styleOf(expenses).fontWeight, FontWeight.w600);
          expect(styleOf(all).color, roles.sub);
          expect(styleOf(all).fontWeight, FontWeight.w500);

          // One moving pill, roles.primary, one segment wide.
          final indicator = tester.widget<DecoratedBox>(
            find.byKey(const ValueKey('ledger-filter-indicator')),
          );
          final decoration = indicator.decoration as BoxDecoration;
          expect(decoration.color, roles.primary);
          expect(
            (decoration.borderRadius! as BorderRadius).topLeft.x,
            closeTo(12, 0.5),
          );
          final indicatorRect = tester.getRect(
            find.byKey(const ValueKey('ledger-filter-indicator')),
          );
          final controlRect = tester.getRect(
            find.byKey(const ValueKey('ledger-filters')),
          );
          expect(
            indicatorRect.left - controlRect.left,
            closeTo(4 + segmentWidth, 1.0),
            reason: 'the pill sits under Expenses after the tap',
          );
          expect(indicatorRect.width, closeTo(segmentWidth, 0.5));

          // No check mark: the fill states the selection on its own.
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('ledger-filters')),
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
