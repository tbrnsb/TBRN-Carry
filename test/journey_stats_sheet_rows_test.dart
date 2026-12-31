// B11: "All trips" is a list of routes, not destinations. Each row names both
// ends, the dates use the app's day style, the spent amount replaces the status
// icon, and the "recorded, newest first" count line is gone.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_sheets.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('All trips names the route, the day and the spend', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);

    final journeys = JourneyProvider();
    final transactions = TransactionProvider();
    final settings = SettingsProvider();

    await tester.runAsync(() async {
      await settings.load();
      await transactions.loadTransactionsForMonth(2026, 11);

      await journeys.addJourney(
        Journey(
          id: 'trip-home',
          origin: 'Home',
          destination: 'Riverside',
          startTime: DateTime(2026, 11, 16, 8),
          endTime: DateTime(2026, 11, 16, 18),
          completed: true,
        ),
      );
      await journeys.addJourney(
        Journey(
          id: 'trip-pokhara',
          origin: 'Kathmandu',
          destination: 'Pokhara',
          startTime: DateTime(2026, 11, 3, 8),
          endTime: DateTime(2026, 11, 4, 18),
          completed: true,
        ),
      );

      await transactions.addTransaction(
        Expense(
          amount: 300,
          category: ExpenseCategory.travel,
          description: 'Bus',
          date: DateTime(2026, 11, 16, 9),
          journeyId: 'trip-home',
        ),
      );
      await transactions.addTransaction(
        Expense(
          amount: 50,
          category: ExpenseCategory.food,
          description: 'Tea',
          date: DateTime(2026, 11, 3, 10),
          journeyId: 'trip-pokhara',
        ),
      );
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactions,
          ),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: JourneyStatSheet(stat: JourneyStat.trips)),
        ),
      ),
    );
    await settleUi(tester);

    // Both ends of the trip, not just the destination.
    expect(find.text('Home to Riverside'), findsOneWidget);
    expect(find.text('Kathmandu to Pokhara'), findsOneWidget);
    expect(find.text('Riverside'), findsNothing);
    expect(find.text('Pokhara'), findsNothing);

    // The app's day style, collapsed when the trip is one day.
    expect(find.text('Nov 16'), findsOneWidget);
    expect(find.text('Nov 3 to Nov 4'), findsOneWidget);
    expect(find.textContaining('Started'), findsNothing);

    // The spent amount is the right-hand fact.
    final spend = find.text(AppFormat.money(300));
    expect(spend, findsOneWidget);
    expect(find.text(AppFormat.money(50)), findsOneWidget);
    expect(
      tester.getRect(spend).right,
      greaterThan(tester.getRect(find.text('Home to Riverside')).right),
    );

    // No status icon in a spent column, and no count/order subtitle.
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    expect(find.byIcon(Icons.navigation_rounded), findsNothing);
    expect(find.textContaining('recorded, newest first'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('All trips lists completed journeys only', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);

    final journeys = JourneyProvider();
    final transactions = TransactionProvider();
    final settings = SettingsProvider();

    await tester.runAsync(() async {
      await settings.load();
      await transactions.loadTransactionsForMonth(2026, 11);

      await journeys.addJourney(
        Journey(
          id: 'trip-done',
          origin: 'Home',
          destination: 'Office',
          startTime: DateTime(2026, 11, 2, 8),
          endTime: DateTime(2026, 11, 2, 18),
          completed: true,
        ),
      );
      await journeys.addJourney(
        Journey(
          id: 'trip-upcoming',
          origin: 'Home',
          destination: 'Pokhara',
          startTime: DateTime(2026, 12, 20, 8),
          plannedEndTime: DateTime(2026, 12, 22, 18),
        ),
      );
      await journeys.addJourney(
        Journey(
          id: 'trip-draft',
          origin: 'Home',
          destination: 'Sauraha',
          startTime: DateTime(2026, 12, 24, 8),
          isDraft: true,
        ),
      );
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactions,
          ),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: JourneyStatSheet(stat: JourneyStat.trips)),
        ),
      ),
    );
    await settleUi(tester);

    // Only the finished trip is a completed journey. The upcoming one is a
    // real journey but not done, and the draft was never started.
    expect(find.text('Home to Office'), findsOneWidget);
    expect(find.text('Home to Pokhara'), findsNothing);
    expect(find.text('Home to Sauraha'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
