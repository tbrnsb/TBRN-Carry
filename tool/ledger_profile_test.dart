import 'dart:io';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

String milliseconds(List<int> microseconds) {
  final ordered = [...microseconds]..sort();
  String ms(int value) => (value / 1000).toStringAsFixed(2);
  return 'median ${ms(ordered[ordered.length ~/ 2])} ms, '
      'max ${ms(ordered.last)} ms (n=${ordered.length})';
}

void main() {
  testWidgets('profile a four-year ledger and scroll one dense month', (
    tester,
  ) async {
    final directory = Directory.systemTemp.createTempSync('tbrn-profile-');
    final now = DateTime.now();
    final storage = StorageService();
    // This manual widget benchmark lives outside the automatic test suite.
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    final transactions = TransactionProvider(settings: settings);
    final journeys = JourneyProvider();
    final locations = LocationProvider();
    final checklists = ChecklistProvider();

    await tester.runAsync(() async {
      await storage.initialize(hivePath: directory.path);
      await settings.load();
      final entries = <String, Map>{};
      for (var month = 0; month < 48; month++) {
        for (var index = 0; index < 400; index++) {
          final id = 'entry-$month-$index';
          entries[id] = Expense(
            id: id,
            amount: 10 + index.toDouble(),
            category: ExpenseCategory.food,
            description: 'Fixture coffee ${index % 10}',
            date: DateTime(now.year, now.month - month, 1 + index % 28, 12),
          ).toJson();
        }
      }
      await Hive.box<Map>(StorageService.transactionsBox).putAll(entries);
      await transactions.initialize();

      final monthSwitch = <int>[];
      final search = <int>[];
      for (var index = 0; index < 16; index++) {
        final month = DateTime(now.year, now.month - (index % 6));
        final timer = Stopwatch()..start();
        await transactions.loadTransactionsForMonth(month.year, month.month);
        monthSwitch.add(timer.elapsedMicroseconds);
        timer.reset();
        final results = transactions.searchResultsFor(
          const TransactionSearchQuery(text: 'coffee 1'),
        );
        search.add(timer.elapsedMicroseconds);
        expect(results, hasLength(40));
      }
      await transactions.goToCurrentMonth();
      expect(transactions.allLiveMyLedgerTransactions(), hasLength(19200));
      debugPrint('Month switch: ${milliseconds(monthSwitch)}');
      debugPrint('Search, current month: ${milliseconds(search)}');
    });

    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final firstFrame = Stopwatch()..start();
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: transactions),
          ChangeNotifierProvider.value(value: journeys),
          ChangeNotifierProvider.value(value: locations),
          ChangeNotifierProvider.value(value: checklists),
          ChangeNotifierProvider.value(value: settings),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const TransactionsScreen(),
        ),
      ),
    );
    final firstFrameUs = firstFrame.elapsedMicroseconds;
    await tester.pumpAndSettle();
    final ledger = find.byType(Scrollable).first;
    final scroll = <int>[];
    for (var i = 0; i < 12; i++) {
      final timer = Stopwatch()..start();
      await tester.drag(ledger, const Offset(0, -520));
      await tester.pumpAndSettle();
      scroll.add(timer.elapsedMicroseconds);
    }
    expect(
      tester.state<ScrollableState>(ledger).position.pixels,
      greaterThan(5000),
    );
    expect(tester.takeException(), isNull);
    debugPrint(
      'First ledger frame: ${(firstFrameUs / 1000).toStringAsFixed(2)} ms',
    );
    debugPrint('Scroll drag and settle: ${milliseconds(scroll)}');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      transactions.dispose();
      journeys.dispose();
      locations.dispose();
      checklists.dispose();
      settings.dispose();
      await Hive.close();
      await directory.delete(recursive: true);
    });
  });
}
