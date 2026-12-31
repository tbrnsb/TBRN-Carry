// Tapping a heatmap day narrows the ledger through the same day-filter path as
// the calendar: five different days each replace the filter, and tapping the
// selected day again clears it.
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
import 'package:daily_companion/widgets/slide_segmented.dart';
import 'package:daily_companion/widgets/sliding_underline_tabs.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<TransactionProvider> _seed(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final provider = TransactionProvider();
    await provider.initialize();
    await provider.loadTransactionsForMonth(2026, 11);
    for (final day in [3, 5, 7, 11, 13]) {
      await provider.addTransaction(
        Expense(
          amount: 100.0 + day,
          category: ExpenseCategory.food,
          description: 'Lunch $day',
          date: DateTime(2026, 11, day),
        ),
      );
    }
    await provider.loadTransactionsForMonth(2026, 11);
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
}) => MultiProvider(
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
    home: const TransactionsScreen(),
  ),
);

Future<void> _openHeatmap(WidgetTester tester) async {
  // The charts are the Insights view; the ledger is the default.
  await tester.tap(find.byKey(const ValueKey('transactions-insights')));
  await settleUi(tester);
  await tester.tap(find.byKey(const ValueKey('transaction-chart-tab-when')));
  await settleUi(tester);
  final dot = find.byKey(const ValueKey('chart-dot-2'));
  await tester.ensureVisible(dot);
  await settleUi(tester);
  await tester.tap(dot);
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('five different days each move the selected-day filter', (
    tester,
  ) async {
    // Tall enough that the whole chart area can be laid out and tapped without
    // the list scrolling the target under the finger.
    usePhoneLayout(tester, const Size(412, 1600));
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);

    expect(provider.currentMonth, DateTime(2026, 11));
    await _openHeatmap(tester);

    for (final day in [3, 5, 7, 11, 13]) {
      await tester.tap(find.byKey(ValueKey('heatmap-day-$day')));
      await settleUi(tester);
      expect(
        provider.selectedDay,
        DateTime(2026, 11, day),
        reason: 'tapping day $day must move the selected-day filter',
      );
      expect(
        find.byKey(ValueKey('heatmap-selected-$day')),
        findsOneWidget,
        reason: 'the tapped day is ringed',
      );
    }

    // Tapping the selected day again clears the filter.
    await tester.tap(find.byKey(const ValueKey('heatmap-day-13')));
    await settleUi(tester);
    expect(provider.selectedDay, isNull);
    expect(find.byKey(const ValueKey('heatmap-selected-13')), findsNothing);

    // And another day still moves it after a clear.
    await tester.tap(find.byKey(const ValueKey('heatmap-day-5')));
    await settleUi(tester);
    expect(provider.selectedDay, DateTime(2026, 11, 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a neighbouring-month day does not change the filter', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1600));
    final provider = await _seed(tester);
    final settings = await _settings(tester);
    await tester.pumpWidget(_app(transactions: provider, settings: settings));
    await settleUi(tester);
    await _openHeatmap(tester);

    // November 2026 starts on Sunday, so the first six slots are October.
    await tester.tap(
      find.byKey(const ValueKey('heatmap-neighbour-0-0')),
      warnIfMissed: false,
    );
    await settleUi(tester);
    expect(provider.selectedDay, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320dp at 1.6x: tabs and the filter do not overflow', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(320, 600));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                SlidingUnderlineTabs(
                  labels: const ['Where it went', 'When it changed'],
                  selectedIndex: 1,
                  onChanged: (_) {},
                ),
                const SizedBox(height: 16),
                SlideSegmented(
                  labels: const ['All', 'Expenses', 'Income'],
                  selectedIndex: 0,
                  height: 48,
                  labelSize: 14,
                  outerRadius: 16,
                  indicatorRadius: 12,
                  onChanged: (_) {},
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await settleUi(tester);

    expect(find.text('Where it went'), findsOneWidget);
    expect(find.text('When it changed'), findsOneWidget);
    expect(find.text('Expenses'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
