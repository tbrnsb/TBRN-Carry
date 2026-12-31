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
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/route_strip.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// J5's two visible promises: a retroactive journey says when it ended, and the
/// expense form knows which dates the selected trip spans.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    PracticeMode.active = false;
  });

  tearDown(() {
    PracticeMode.active = false;
  });

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// A month that has wholly happened, so "the past" is true on any day the
  /// suite runs — including the 1st of a month.
  DateTime pastMonth() {
    final now = DateTime.now();
    return DateTime(now.year, now.month - 1);
  }

  Journey completedTrip() {
    final month = pastMonth();
    final start = DateTime(month.year, month.month, 10, 8);
    final end = DateTime(month.year, month.month, 12, 18);
    return Journey(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      startTime: start,
      plannedEndTime: end,
      endTime: end,
      completed: true,
    );
  }

  Journey upcomingTrip() {
    final start = DateTime.now().add(const Duration(days: 2));
    return Journey(
      destination: 'Mustang',
      origin: 'Pokhara',
      startTime: start,
      plannedEndTime: start.add(const Duration(days: 3)),
    );
  }

  Journey activeTrip() {
    final now = DateTime.now();
    return Journey(
      destination: 'Chitwan',
      origin: 'Kathmandu',
      startTime: now.subtract(const Duration(hours: 2)),
      plannedEndTime: now.add(const Duration(days: 1)),
    );
  }

  Future<JourneyProvider> journeyProvider(
    WidgetTester tester,
    List<Journey> trips,
  ) async {
    final provider = JourneyProvider();
    addTearDown(provider.dispose);
    await tester.runAsync(() async {
      await provider.initialize();
      for (final trip in trips) {
        await provider.addJourney(trip);
      }
    });
    return provider;
  }

  Future<TransactionProvider> transactionProvider(WidgetTester tester) async {
    final provider = TransactionProvider();
    addTearDown(provider.dispose);
    await tester.runAsync(() => provider.initialize());
    return provider;
  }

  Future<SettingsProvider> settingsProvider(WidgetTester tester) async {
    final provider = SettingsProvider();
    addTearDown(provider.dispose);
    await tester.runAsync(() => provider.load());
    return provider;
  }

  Widget journeysApp(JourneyProvider journeys) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const JourneysScreen(),
      ),
    );
  }

  Widget sheetApp({
    required JourneyProvider journeys,
    required TransactionProvider transactions,
    required SettingsProvider settings,
    String? initialJourneyId,
    Expense? existing,
  }) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => AddExpenseSheet.show(
                  context,
                  initialJourneyId: initialJourneyId,
                  existing: existing,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('the journeys list reports a trip that already happened', () {
    testWidgets('completed and upcoming trips name both dates', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final completed = completedTrip();
      final upcoming = upcomingTrip();
      final journeys = await journeyProvider(tester, [upcoming, completed]);

      await tester.pumpWidget(journeysApp(journeys));
      await settleUi(tester);

      final completedTile = find.byKey(ValueKey(completed.id));
      await tester.scrollUntilVisible(
        completedTile,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      // A row is its route, its dates and its amount; the month header above
      // it says which month it belongs to, and no status word repeats.
      expect(
        find.descendant(of: completedTile, matching: find.text('Completed')),
        findsNothing,
      );
      // One date line, cross-day form.
      final endedRange = journeyRangeLabel(completed);
      expect(
        find.descendant(
          of: completedTile,
          matching: find.textContaining(endedRange),
        ),
        findsOneWidget,
        reason: 'a finished trip must say which days it spanned',
      );

      final upcomingTile = find.byKey(ValueKey(upcoming.id));
      await tester.scrollUntilVisible(
        upcomingTile,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      final plannedRange = journeyRangeLabel(upcoming);
      expect(
        find.descendant(of: upcomingTile, matching: find.text('Upcoming')),
        findsNothing,
        reason: 'the month group is the only classification on the list',
      );
      expect(
        find.descendant(
          of: upcomingTile,
          matching: find.textContaining(plannedRange),
        ),
        findsOneWidget,
        reason: 'a trip still to come shows its plan, not a fake end',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a same-day trip is one line: 11:02 AM to 8:57 PM', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = Journey(
        destination: 'Bhaktapur',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 11, 16, 11, 2),
        endTime: DateTime(2026, 11, 16, 20, 57),
        completed: true,
      );
      final journeys = await journeyProvider(tester, [trip]);

      await tester.pumpWidget(journeysApp(journeys));
      await settleUi(tester);

      final row = find.byKey(ValueKey(trip.id));
      await tester.scrollUntilVisible(
        row,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.text('Nov 16, 11:02 AM to 8:57 PM'),
        ),
        findsOneWidget,
      );
      // The card is at least a 48dp target and grows with its route strip;
      // there is no fixed height to clip a scaled line.
      expect(tester.getSize(row).height, greaterThanOrEqualTo(64));
      expect(
        find.descendant(of: row, matching: find.byType(RouteStrip)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the composer offers a planned end', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await journeyProvider(tester, []);

      await tester.pumpWidget(journeysApp(journeys));
      await settleUi(tester);

      // Opening the editor writes its draft: real IO, so runAsync.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('journeys-add')));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);
      // The end chip is a detail behind More options.
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);
      // The list is built eagerly, so scrollUntilVisible would be a no-op;
      // ensureVisible jumps, and the pump applies the new layout.
      await tester.ensureVisible(find.byKey(const ValueKey('journey-end')));
      await tester.pump();

      expect(find.byKey(const ValueKey('journey-end')), findsOneWidget);
      expect(find.text('Not set'), findsOneWidget);
      // The date cells are labelled in sentence case, like the rest of the
      // form's labels.
      expect(find.text('Start'), findsOneWidget);
      expect(find.text('End'), findsOneWidget);
      expect(find.text('START'), findsNothing);
      expect(find.text('END'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the expense form reads the trip it is attached to', () {
    testWidgets('the picker groups Active, Upcoming and Recent', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await journeyProvider(tester, [
        activeTrip(),
        upcomingTrip(),
        completedTrip(),
      ]);
      final transactions = await transactionProvider(tester);
      final settings = await settingsProvider(tester);

      await tester.pumpWidget(
        sheetApp(
          journeys: journeys,
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('assign-journey-picker')),
      );
      await tester.tap(find.byKey(const ValueKey('assign-journey-picker')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Three groups: the live trip, the plan, and the 10 newest completed
      // trips. `Completed` is not a group any more: history is called Recent.
      expect(find.text('Active'), findsWidgets);
      expect(find.text('Upcoming'), findsWidgets);
      expect(find.text('Recent'), findsWidgets);
      expect(find.text('Completed'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a completed trip shows its range and opens on its start', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final completed = completedTrip();
      final journeys = await journeyProvider(tester, [activeTrip(), completed]);
      final transactions = await transactionProvider(tester);
      final settings = await settingsProvider(tester);

      await tester.pumpWidget(
        sheetApp(
          journeys: journeys,
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('assign-journey-picker')),
      );
      await tester.tap(find.byKey(const ValueKey('assign-journey-picker')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The hit-testable copy is the open menu's row; the other is the
      // invisible sizing copy inside the field, and tapping that one hits the
      // field instead of the row.
      await tester.tap(
        find.text(journeyRouteTitle(completed)).hitTestable().last,
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final range = find.byKey(const ValueKey('journey-date-range'));
      expect(range, findsOneWidget);
      // The key sits on the Text itself, so read it rather than searching
      // beneath it: `find.descendant` excludes its root.
      final rangeText = tester.widget<Text>(range).data!;
      expect(rangeText, contains(AppFormat.shortDate(completed.startTime)));
      expect(rangeText, contains(AppFormat.shortDate(completed.endTime!)));

      // Today is months outside the trip, so the form opens on the day the
      // trip started rather than on a date the badge would immediately flag.
      final dateChip = find.byKey(const ValueKey('expense-date-chip'));
      // N2 added the clock to the chip; J1/J5 found the year was being
      // dropped. The merged label is the full date PLUS the clock.
      expect(
        find.descendant(
          of: dateChip,
          matching: find.text(AppFormat.chipDateTime(completed.startTime)),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('outside-journey-dates')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an expense outside the trip is flagged, not blocked', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final completed = completedTrip();
      final journeys = await journeyProvider(tester, [completed]);
      final transactions = await transactionProvider(tester);
      final settings = await settingsProvider(tester);
      final now = DateTime.now();

      await tester.pumpWidget(
        sheetApp(
          journeys: journeys,
          transactions: transactions,
          settings: settings,
          existing: Expense(
            amount: 300,
            category: ExpenseCategory.food,
            description: 'Late dinner',
            date: now,
            journeyId: completed.id,
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      expect(find.byKey(const ValueKey('journey-date-range')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('outside-journey-dates')),
        findsOneWidget,
        reason: 'a date outside the trip must be visible before saving',
      );
      // It says so and still lets the user save: money spent outside a trip is
      // still money, and refusing the save would lose the record.
      expect(find.text('Outside journey dates'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('practice mode does not accuse the seeded expense', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final completed = completedTrip();
      final journeys = await journeyProvider(tester, [completed]);
      final transactions = await transactionProvider(tester);
      final settings = await settingsProvider(tester);
      final now = DateTime.now();

      // The tour seeds an expense whose date is deliberately outside the
      // practice trip. Its warning would flag a mistake the tour created, and
      // the scrim makes it unreadable anyway.
      PracticeMode.active = true;

      await tester.pumpWidget(
        sheetApp(
          journeys: journeys,
          transactions: transactions,
          settings: settings,
          existing: Expense(
            amount: 300,
            category: ExpenseCategory.food,
            description: 'Practice coffee',
            date: now,
            journeyId: completed.id,
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      expect(find.byKey(const ValueKey('journey-date-range')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('outside-journey-dates')),
        findsNothing,
        reason: 'practice data must not raise a real-data warning',
      );
      expect(find.text('Outside journey dates'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a chosen trip names both ends, not just the destination', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final active = activeTrip(); // Kathmandu to Chitwan
      final journeys = await journeyProvider(tester, [active]);
      final transactions = await transactionProvider(tester);
      final settings = await settingsProvider(tester);

      await tester.pumpWidget(
        sheetApp(
          journeys: journeys,
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);
      await tester.ensureVisible(
        find.byKey(const ValueKey('assign-journey-picker')),
      );
      await tester.tap(find.byKey(const ValueKey('assign-journey-picker')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The menu entry names the ROUTE: two trips to Pokhara are not two
      // entries that read "Pokhara".
      expect(find.text('Kathmandu to Chitwan'), findsWidgets);

      await tester.tap(find.text('Kathmandu to Chitwan').hitTestable().last);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(
        find.text('Journey: Kathmandu to Chitwan'),
        findsOneWidget,
        reason: 'the selected row states the route, not the destination alone',
      );
      expect(tester.takeException(), isNull);
    });
  });
}
