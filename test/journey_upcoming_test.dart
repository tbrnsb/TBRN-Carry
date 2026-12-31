import 'package:flutter/material.dart';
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
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Writes from the real async zone, as every Hive-touching tap here must.
Future<void> tapWriting(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  });
  await settleUi(tester);
}

typedef _Providers = ({
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider locations,
  TransactionProvider transactions,
  SettingsProvider settings,
});

Future<_Providers> _providers(WidgetTester tester) async {
  final p = (await tester.runAsync(() async {
    await StorageService().clear();
    final journeys = JourneyProvider();
    final checklists = ChecklistProvider();
    final locations = LocationProvider();
    final transactions = TransactionProvider();
    final settings = SettingsProvider();
    await journeys.initialize();
    await checklists.initialize();
    await locations.initialize();
    await transactions.initialize();
    await settings.load();
    return (
      journeys: journeys,
      checklists: checklists,
      locations: locations,
      transactions: transactions,
      settings: settings,
    );
  }))!;
  addTearDown(p.journeys.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.locations.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.settings.dispose);
  return p;
}

Widget _app(_Providers p, Widget home) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
    ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
    ChangeNotifierProvider<TransactionProvider>.value(value: p.transactions),
    ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: home,
  ),
);

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('starting an upcoming trip early', () {
    test('moves the start to now and keeps the planned end', () async {
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await journeys.loadJourneys();

      final start = DateTime.now().add(const Duration(days: 1));
      final end = DateTime.now().add(const Duration(days: 3));
      final planned = await journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        plannedStart: start,
        plannedEnd: end,
      );
      expect(planned.status, JourneyStatus.upcoming);

      final before = DateTime.now();
      final started = await journeys.startUpcomingJourney(planned.id);

      expect(started, isNotNull);
      expect(started!.id, planned.id, reason: 'no second record is created');
      expect(started.status, JourneyStatus.active);
      expect(
        started.startTime.isBefore(before.subtract(const Duration(seconds: 2))),
        isFalse,
      );
      expect(started.plannedEndTime, end);

      final reloaded = JourneyProvider();
      addTearDown(reloaded.dispose);
      await reloaded.loadJourneys();
      expect(reloaded.getJourneyById(planned.id)?.status, JourneyStatus.active);
    });

    test('refuses while another trip is running', () async {
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await journeys.loadJourneys();

      await journeys.startJourney(origin: 'Home', destination: 'Office');
      final planned = await journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        plannedStart: DateTime.now().add(const Duration(days: 1)),
      );

      expect(await journeys.startUpcomingJourney(planned.id), isNull);
      expect(
        journeys.getJourneyById(planned.id)?.status,
        JourneyStatus.upcoming,
      );
    });
  });

  group('the trip screen for an upcoming trip', () {
    testWidgets('says Starts, offers no arrival, and Start now activates it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _providers(tester);
      final start = DateTime(
        DateTime.now().year,
        DateTime.now().month,
        DateTime.now().day + 1,
        7,
      );
      final journey = (await tester.runAsync(
        () => p.journeys.startJourney(
          origin: 'Kathmandu',
          destination: 'Pokhara',
          plannedStart: start,
        ),
      ))!;

      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: journey)));
      await settleUi(tester);

      // Tomorrow's start carries its date; a bare clock time would read as
      // this morning.
      final startsLabel = 'Starts ${DateFormat('d MMM, h:mm a').format(start)}';
      final leftLabel = 'Left ${AppFormat.time(start)}';
      expect(find.text(startsLabel), findsOneWidget);
      expect(find.text(leftLabel), findsNothing);
      expect(find.text('Mark arrived'), findsNothing);
      expect(find.byKey(const ValueKey('journey-start-now')), findsOneWidget);

      // The stop menu offers no arrival action either, until the trip begins.
      final destinationStop = journey.sortedStops.last;
      final menu = find.byKey(ValueKey('stop-menu-${destinationStop.id}'));
      await tester.scrollUntilVisible(
        menu,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      await tester.tap(menu);
      await settleUi(tester);
      expect(find.text('Mark arrived'), findsNothing);
      expect(find.text('Set arrival time'), findsNothing);
      await tester.tapAt(const Offset(8, 8));
      await settleUi(tester);

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('journey-start-now')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      await tapWriting(tester, find.byKey(const ValueKey('journey-start-now')));

      expect(find.text('Active'), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-start-now')), findsNothing);
      expect(
        find.byKey(const ValueKey('journey-add-expense')),
        findsOneWidget,
        reason: 'the normal active-trip action appears after Start now',
      );
      final updated = p.journeys.getJourneyById(journey.id)!;
      expect(updated.status, JourneyStatus.active);
      expect(find.text(leftLabel), findsNothing);
      expect(find.textContaining('Left '), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('Trips lists upcoming trips above the months', () {
    testWidgets('one Upcoming group, and no duplicate in a month', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _providers(tester);

      final pastStart = DateTime.now().subtract(const Duration(days: 20));
      final upcomingStart = DateTime.now().add(const Duration(days: 40));
      await tester.runAsync(() async {
        await StorageService().addJourney(
          Journey(
            id: 'past',
            origin: 'Kathmandu',
            destination: 'Chitwan',
            startTime: pastStart,
            endTime: pastStart.add(const Duration(days: 2)),
            completed: true,
          ),
        );
        await StorageService().addJourney(
          Journey(
            id: 'upcoming',
            origin: 'Pokhara',
            destination: 'Mustang',
            startTime: upcomingStart,
            plannedEndTime: upcomingStart.add(const Duration(days: 3)),
          ),
        );
        await p.journeys.loadJourneys();
      });

      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final section = find.byKey(const ValueKey('journey-upcoming'));
      final pastMonth = find.byKey(
        ValueKey('journey-month-${pastStart.year}-${pastStart.month}'),
      );
      expect(section, findsOneWidget);
      expect(
        tester.getRect(section).top,
        lessThan(tester.getRect(pastMonth).top),
      );
      expect(
        find.descendant(
          of: section,
          matching: find.byKey(const ValueKey('upcoming')),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(
          ValueKey(
            'journey-month-${upcomingStart.year}-${upcomingStart.month}',
          ),
        ),
        findsNothing,
        reason: 'the upcoming month group must not exist as well',
      );
      expect(tester.takeException(), isNull);
    });
  });
}
