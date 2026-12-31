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
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_sheets.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/leader_row.dart';
import 'package:daily_companion/widgets/route_strip.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// A phone with room for the whole tab, so a test can reach every section
/// without the list's viewport deciding what exists.
const _tallPhone = Size(412, 2200);

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The chooser sheet's own copy of a label, not the page's.
Finder inChooser(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

/// A provider whose reminder timer is cancelled when the test ends.
Future<JourneyProvider> newJourneys(WidgetTester tester) async {
  final journeys = JourneyProvider();
  addTearDown(journeys.dispose);
  await tester.runAsync(journeys.initialize);
  return journeys;
}

Widget appOf(
  JourneyProvider journeys, {
  ChecklistProvider? checklists,
  TransactionProvider? transactions,
  SettingsProvider? settings,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      // A supplied provider belongs to the test. Handing it to `create` makes
      // the scope dispose it on teardown, and the test's own teardown then
      // disposes it a second time.
      if (checklists != null)
        ChangeNotifierProvider<ChecklistProvider>.value(value: checklists)
      else
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      if (transactions != null)
        ChangeNotifierProvider<TransactionProvider>.value(value: transactions)
      else
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
      if (settings != null)
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const JourneysScreen(),
    ),
  );
}

Future<Journey> addTrip(
  WidgetTester tester,
  JourneyProvider journeys, {
  required String destination,
  required JourneyKind kind,
  required DateTime start,
  DateTime? end,
  String origin = 'Kathmandu',
}) async {
  late Journey journey;
  await tester.runAsync(() async {
    journey = await journeys.startJourney(
      origin: origin,
      destination: destination,
      plannedStart: start,
      plannedEnd: end,
      kind: kind,
    );
  });
  return journey;
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('the list has no filter tabs and no kind pills', () {
    testWidgets('every record is listed once, under its month', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final day = DateTime.now().subtract(const Duration(days: 3));

      await addTrip(
        tester,
        journeys,
        destination: 'Bhaktapur',
        kind: JourneyKind.journey,
        start: day,
        end: day.add(const Duration(hours: 4)),
      );
      await addTrip(
        tester,
        journeys,
        destination: 'Mustang',
        kind: JourneyKind.trip,
        start: day,
        end: day.add(const Duration(days: 2)),
      );

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      // Each card leads with its route strip, so the two ends are their own
      // labels rather than one "A to B" title.
      expect(find.text('Bhaktapur'), findsOneWidget);
      expect(find.text('Mustang'), findsOneWidget);
      expect(find.byType(RouteStrip), findsNWidgets(2));

      // No All/Journeys/Trips tabs, and no Trip/Journey pill on a row.
      expect(find.byKey(const ValueKey('journey-filter')), findsNothing);
      expect(find.text('All'), findsNothing);
      for (final pill in ['Journey', 'Trip']) {
        expect(
          find.descendant(of: find.byType(ListView), matching: find.text(pill)),
          findsNothing,
          reason: '"$pill" was a pill that asked the user to classify a row',
        );
      }

      // The month header groups both records.
      expect(find.text(DateFormat('MMMM yyyy').format(day)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each row carries the spent amount', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final trips = await tester.runAsync(() async {
        final transactions = TransactionProvider();
        await transactions.initialize();
        final settings = SettingsProvider();
        addTearDown(transactions.dispose);
        addTearDown(settings.dispose);
        await settings.load();
        return (transactions: transactions, settings: settings);
      });

      final done = await addTrip(
        tester,
        journeys,
        destination: 'Chitwan',
        kind: JourneyKind.journey,
        start: DateTime.now().subtract(const Duration(days: 4)),
        end: DateTime.now().subtract(const Duration(days: 3)),
      );
      await tester.runAsync(
        () => trips!.transactions.addTransaction(
          Expense(
            amount: 300,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
            journeyId: done.id,
          ),
        ),
      );

      await tester.pumpWidget(
        appOf(
          journeys,
          transactions: trips!.transactions,
          settings: trips.settings,
        ),
      );
      await settleUi(tester);

      final row = find.byKey(ValueKey(done.id));
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.byKey(ValueKey('journey-spent-${done.id}')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Rs. 300.00')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the add button is a circular FAB that opens New journey', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      final fab = find.byKey(const ValueKey('journeys-add'));
      expect(fab, findsOneWidget);
      expect(
        tester.widget<FloatingActionButton>(fab).shape,
        isA<CircleBorder>(),
      );
      expect(find.text('Start a new journey'), findsNothing);

      await tester.runAsync(() async {
        await tester.tap(fab);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);

      expect(find.byType(AddJourneyScreen), findsOneWidget);
      expect(journeys.drafts.length, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('drafts appear only while there is a draft', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      await addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: DateTime.now().subtract(const Duration(hours: 2)),
      );

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);
      expect(find.textContaining('Drafts ('), findsNothing);

      final draft = await tester.runAsync(
        () => journeys.createDraft(destination: 'Planned', origin: 'Kathmandu'),
      );
      await settleUi(tester);

      expect(find.text('Drafts (1)'), findsOneWidget);
      // The plans are a collapsed disclosure; open it to see the row.
      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);
      expect(find.byKey(ValueKey('draft-${draft!.id}')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the active card', () {
    testWidgets('is the running trip, above the months, with its spend', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await settings.load();
      });

      final now = DateTime.now();
      final running = await addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: now.subtract(const Duration(hours: 2)),
      );
      final done = await addTrip(
        tester,
        journeys,
        destination: 'Chitwan',
        kind: JourneyKind.journey,
        start: now.subtract(const Duration(days: 10)),
        end: now.subtract(const Duration(days: 8)),
      );
      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 450,
            category: ExpenseCategory.travel,
            description: 'Bus',
            date: now,
            journeyId: running.id,
          ),
        ),
      );

      await tester.pumpWidget(
        appOf(journeys, transactions: transactions, settings: settings),
      );
      await settleUi(tester);

      final hero = find.byKey(const ValueKey('active-journey-hero'));
      expect(hero, findsOneWidget);
      expect(
        find.descendant(of: hero, matching: find.text('On the road')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.byType(RouteStrip)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('Spent so far')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('Rs. 450.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text(running.durationText)),
        findsOneWidget,
      );

      // The finished trip is a month group, and did not take the card.
      final doneCard = find.byKey(ValueKey(done.id));
      expect(doneCard, findsOneWidget);
      expect(
        find.descendant(of: doneCard, matching: find.text('Chitwan')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('Chitwan')),
        findsNothing,
      );
      expect(
        find.text(
          DateFormat('MMMM yyyy')
              .format(DateTime(done.startTime.year, done.startTime.month)),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a row without a cover photo has no leading mark', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final now = DateTime.now();
      final done = await addTrip(
        tester,
        journeys,
        destination: 'Chitwan',
        kind: JourneyKind.journey,
        start: now.subtract(const Duration(days: 10)),
        end: now.subtract(const Duration(days: 8)),
      );

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      final row = find.byKey(ValueKey(done.id));
      expect(row, findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.byKey(ValueKey('journey-cover-thumb-${done.id}')),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.decoration is BoxDecoration &&
                (w.decoration! as BoxDecoration).shape == BoxShape.circle,
          ),
        ),
        findsNothing,
        reason: 'the leading status dot was a decorative mark on an empty slot',
      );

      final route = find.descendant(of: row, matching: find.byType(RouteStrip));
      final destination = find.descendant(
        of: route,
        matching: find.text('Chitwan'),
      );
      final origin = find.descendant(
        of: route,
        matching: find.text('Kathmandu'),
      );
      final from = tester.getRect(origin);
      final to = tester.getRect(destination);
      expect(to.left >= from.right || to.top >= from.bottom, isTrue);

      // The line under the route is the dates, with no "Completed" repeated.
      expect(
        find.descendant(of: row, matching: find.text('Completed')),
        findsNothing,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining(' to ')),
        findsOneWidget,
      );
    });

    testWidgets('overnight and N stops are stated only when they apply', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final now = DateTime.now();
      final base = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 10));
      final plain = await addTrip(
        tester,
        journeys,
        destination: 'Bhaktapur',
        kind: JourneyKind.journey,
        start: base.add(const Duration(hours: 10)),
        end: base.add(const Duration(hours: 13)),
      );
      final trip = await addTrip(
        tester,
        journeys,
        destination: 'Mustang',
        kind: JourneyKind.trip,
        start: base.add(const Duration(hours: 22)),
        end: base.add(const Duration(days: 1, hours: 6)),
      );
      await tester.runAsync(() async {
        await journeys.addStop(trip.id, 'Bandipur');
        await journeys.addStop(trip.id, 'Pokhara');
      });

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      final plainRow = find.byKey(ValueKey(plain.id));
      expect(
        find.descendant(of: plainRow, matching: find.textContaining('stop')),
        findsNothing,
      );
      expect(
        find.descendant(
          of: plainRow,
          matching: find.textContaining('Overnight'),
        ),
        findsNothing,
      );

      final tripRow = find.byKey(ValueKey(trip.id));
      expect(
        find.descendant(of: tripRow, matching: find.textContaining('2 stops')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: tripRow,
          matching: find.textContaining('Overnight'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the running trip\u2019s actions live on its detail screen', () {
    Future<Journey> seedRunning(WidgetTester tester, JourneyProvider journeys) {
      return addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: DateTime.now().subtract(const Duration(hours: 2)),
      );
    }

    /// The money providers the trip screen reads, seeded and owned.
    Future<(TransactionProvider, SettingsProvider)> seedMoney(
      WidgetTester tester,
    ) async {
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await settings.load();
      });
      return (transactions, settings);
    }

    testWidgets('Add stop writes a waypoint on the running trip', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final trip = await seedRunning(tester, journeys);
      final (transactions, settings) = await seedMoney(tester);

      await tester.pumpWidget(
        appOf(journeys, transactions: transactions, settings: settings),
      );
      await settleUi(tester);

      // The card states the trip; its actions are one tap away on the trip's
      // own screen.
      await tester.tap(find.byKey(const ValueKey('open-journey')));
      await settleUi(tester);
      expect(find.byType(JourneyDetailScreen), findsOneWidget);

      await tester.tap(find.text('Add stop').last);
      await settleUi(tester);
      expect(find.widgetWithText(AlertDialog, 'Add stop'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('add-stop-name')),
        'Chitwan',
      );
      await tester.tap(find.byKey(const ValueKey('add-stop-at-no')));
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save stop'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await settleUi(tester);

      final named = journeys
          .getJourneyById(trip.id)!
          .sortedStops
          .map((stop) => stop.name);
      expect(named, contains('Chitwan'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Pack row opens the one pack sheet', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final checklists = ChecklistProvider();
      addTearDown(checklists.dispose);
      final journeys = await newJourneys(tester);
      await tester.runAsync(checklists.initialize);
      final (transactions, settings) = await seedMoney(tester);

      late Journey trip;
      await tester.runAsync(() async {
        trip = await journeys.startJourney(
          origin: 'Kathmandu',
          destination: 'Pokhara',
          items: ['Boots'],
          kind: JourneyKind.trip,
          checklists: checklists,
        );
      });

      await tester.pumpWidget(
        appOf(
          journeys,
          checklists: checklists,
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('open-journey')));
      await settleUi(tester);

      // The old Packing section and its checklist row are gone; the leader
      // states the count and is the trip's only pack door.
      expect(find.text('Pack for Pokhara'), findsNothing);
      expect(find.text('0/1'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('journey-pack-row')));
      await settleUi(tester);

      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Pack'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('link-existing-pack')), findsOneWidget);
      expect(find.byKey(const ValueKey('pack-for-this-trip')), findsOneWidget);
      expect(
        checklists.getChecklistsForJourney(trip.id).single.items.single.name,
        'Boots',
      );
    });

    testWidgets('Add expense opens the form already on this trip', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final (transactions, settings) = await seedMoney(tester);
      await seedRunning(tester, journeys);

      await tester.pumpWidget(
        appOf(journeys, transactions: transactions, settings: settings),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('open-journey')));
      await settleUi(tester);
      // The journey's own circle, not a Quick actions chip.
      await tester.tap(find.byKey(const ValueKey('journey-add-expense')));
      await settleUi(tester);
      // The chooser first; the expense half carries the trip it was opened
      // from.
      await tester.tap(inChooser('Expense'));
      await settleUi(tester);

      expect(find.byType(AddExpenseSheet), findsOneWidget);
    });

    testWidgets('spend is on the card and on the trip screen', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final (transactions, settings) = await seedMoney(tester);
      final trip = await seedRunning(tester, journeys);

      await tester.runAsync(() async {
        await transactions.addTransaction(
          Expense(
            amount: 300,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
            journeyId: trip.id,
          ),
        );
      });

      await tester.pumpWidget(
        appOf(journeys, transactions: transactions, settings: settings),
      );
      await settleUi(tester);

      // The card states the spend so far, right of the elapsed facts.
      final hero = find.byKey(const ValueKey('active-journey-hero'));
      expect(
        find.descendant(of: hero, matching: find.text('Spent so far')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('Rs. 300.00')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('open-journey')));
      await settleUi(tester);

      // The Spent leader carries the money and is the door to the ledger
      // rows that make it up.
      final spendRow = find.byKey(ValueKey('journey-spend-${trip.id}'));
      expect(spendRow, findsOneWidget);
      expect(
        find.descendant(of: spendRow, matching: find.text('Rs. 300.00')),
        findsOneWidget,
      );

      await tester.tap(spendRow);
      await settleUi(tester);

      expect(find.byType(JourneyExpensesScreen), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Rs. 300.00 over 1 expense'), findsOneWidget);
    });
  });

  testWidgets('the editor holds at 320dp and 1.6x text', (tester) async {
    // J8's consistency pass: the page padding is the app's screen padding, the
    // headings are the shared SectionHeader, and the form has to survive the
    // narrow phone at a large system font.
    usePhoneLayout(tester, const Size(320, 900));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final journeys = await newJourneys(tester);
    final draft = await tester.runAsync(
      () => journeys.createDraft(destination: 'Pokhara', origin: 'Kathmandu'),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider(create: (_) => LocationProvider()),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: AddJourneyScreen(draft: draft),
        ),
      ),
    );
    await settleUi(tester);

    // The old kind switch is gone from the form.
    expect(find.text('Short journey'), findsNothing);
    expect(find.text('Long trip'), findsNothing);
    expect(find.byKey(const ValueKey('journey-kind')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('the running trip\u2019s hero states only what says something', () {
    testWidgets('Next: disappears when the next stop is the destination', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final trip = await addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: DateTime.now().subtract(const Duration(hours: 2)),
      );
      // A stop NAMED the destination: the timeline's next hop repeats the
      // route, so the hero says nothing about it.
      await tester.runAsync(() => journeys.addStop(trip.id, 'Pokhara'));

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      expect(find.textContaining('Next:'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Next: names a stop beyond the destination', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      final trip = await addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: DateTime.now().subtract(const Duration(hours: 2)),
      );
      await tester.runAsync(() => journeys.addStop(trip.id, 'Bandipur'));

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      expect(find.text('Next: Bandipur'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pack facts belong to the trip screen, not the hero', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final checklists = ChecklistProvider();
      addTearDown(checklists.dispose);
      final journeys = await newJourneys(tester);
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await settings.load();
      });
      await tester.runAsync(checklists.initialize);
      final trip = await addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: DateTime.now().subtract(const Duration(hours: 2)),
      );
      await tester.runAsync(() async {
        await checklists.addChecklist(
          Checklist(name: 'Pack', description: '', journeyId: trip.id),
        );
        final created = checklists.getChecklistsForJourney(trip.id).single;
        await checklists.addItemByName(created.id, 'Boots');
      });

      await tester.pumpWidget(
        appOf(
          journeys,
          checklists: checklists,
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);

      // The hero states the trip: route, elapsed, spend. Pack progress and
      // place counts are the trip's own facts and live on its screen.
      expect(find.byKey(const ValueKey('hero-pack-progress')), findsNothing);
      expect(find.byKey(const ValueKey('hero-places')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('open-journey')));
      await settleUi(tester);

      // The same pack, stated honestly as a leader: 0/1 packed.
      expect(find.text('0/1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the journey stats live in the app-bar overflow', () {
    testWidgets('an empty ledger has no inline counts', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      expect(find.text('Journey stats'), findsNothing);
      expect(find.byType(LeaderRow), findsNothing);
      expect(find.byKey(const ValueKey('journeys-stats')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Stats is behind the overflow and opens the stat sheet', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);
      final journeys = await newJourneys(tester);
      await addTrip(
        tester,
        journeys,
        destination: 'Pokhara',
        kind: JourneyKind.trip,
        start: DateTime.now().subtract(const Duration(hours: 2)),
      );

      await tester.pumpWidget(appOf(journeys));
      await settleUi(tester);

      for (final label in ['Trips', 'Completed', 'Avg time', 'Packed']) {
        expect(find.widgetWithText(LeaderRow, label), findsNothing);
      }
      expect(find.text('Stats'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('journeys-overflow')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Stats'), findsOneWidget);
      await tester.tap(find.text('Stats'));
      await settleUi(tester);

      expect(find.byType(JourneyStatSheet), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
