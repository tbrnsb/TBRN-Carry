import 'package:flutter/material.dart';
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
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/trip_shared_section.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/app_button.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The journey detail after the redesign.
///
/// The page has a READING ORDER — header, Spent hero, route — and one
/// collapsed Details row for everything else. These tests pin that order, the
/// one behaviour change (the destination offers to complete the trip), and
/// that nothing was deleted on the way: pack, notes, photos, shared, log.

typedef DetailProviders = ({
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider places,
  TransactionProvider transactions,
  SettingsProvider settings,
});

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A running three-stop trip: Home → Junction → Riverside.
Journey runningTrip({
  String id = 'trip',
  String destination = 'Riverside',
  List<JourneyLogNote> logNotes = const [],
  DateTime? plannedEnd,
  List<TripParticipant> participants = const [],
}) {
  final start = DateTime.now().subtract(const Duration(hours: 3));
  final journey = Journey(
    id: id,
    origin: 'Home',
    destination: destination,
    startTime: start,
    plannedEndTime: plannedEnd,
    logNotes: logNotes,
    participants: participants,
  );
  return journey.copyWith(
    stops: [
      journey.stops[0].copyWith(arrivedAt: start),
      JourneyStop(
        journeyId: id,
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
      ),
      journey.stops[1],
    ],
  );
}

Journey completedTrip({String id = 'trip-done'}) {
  final start = DateTime(2026, 11, 16, 11, 2);
  final end = DateTime(2026, 11, 16, 20, 57);
  final journey = Journey(
    id: id,
    origin: 'Home',
    destination: 'Riverside',
    startTime: start,
    endTime: end,
    completed: true,
  );
  return journey.copyWith(
    stops: [
      journey.stops[0].copyWith(arrivedAt: start),
      JourneyStop(
        journeyId: id,
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
        arrivedAt: DateTime(2026, 11, 16, 15),
      ),
      journey.stops[1].copyWith(arrivedAt: end),
    ],
  );
}

Future<DetailProviders> pumpDetail(
  WidgetTester tester,
  Journey journey, {
  List<Checklist> checklists = const [],
  List<ChecklistItem> checklistItems = const [],
  List<Transaction> transactions = const [],
  bool mapEnabled = false,
  bool pushed = false,
}) async {
  await tester.runAsync(() async {
    await StorageService().clear();
    await StorageService().addJourney(journey);
    for (final checklist in checklists) {
      await StorageService().addChecklist(checklist);
    }
    for (final item in checklistItems) {
      await StorageService().addChecklistItem(item);
    }
    for (final transaction in transactions) {
      await StorageService().addTransaction(transaction);
    }
  });

  final p = (await tester.runAsync(() async {
    final journeys = JourneyProvider();
    final packs = ChecklistProvider();
    final places = LocationProvider();
    final money = TransactionProvider();
    final settings = SettingsProvider();
    await journeys.initialize();
    await packs.initialize();
    await places.initialize();
    await money.initialize();
    await settings.load();
    await settings.setEnableMap(mapEnabled);
    return (
      journeys: journeys,
      checklists: packs,
      places: places,
      transactions: money,
      settings: settings,
    );
  }))!;

  addTearDown(p.journeys.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.places.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.settings.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
        ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
        ChangeNotifierProvider<LocationProvider>.value(value: p.places),
        ChangeNotifierProvider<TransactionProvider>.value(
          value: p.transactions,
        ),
        ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        initialRoute: pushed ? '/detail' : null,
        routes: pushed
            ? {'/detail': (_) => JourneyDetailScreen(journey: journey)}
            : const {},
        home: JourneyDetailScreen(journey: journey),
      ),
    ),
  );
  await settle(tester);
  return p;
}

Future<void> openDetails(WidgetTester tester) async {
  final toggle = find.byKey(const ValueKey('journey-details-toggle'));
  await tester.scrollUntilVisible(
    toggle,
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await settle(tester);
  await tester.tap(toggle);
  await settle(tester);
}

/// Taps a Details action after scrolling it clear of the floating trip button.
Future<void> tapInDetails(WidgetTester tester, Key key) async {
  final finder = find.byKey(key);
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await settle(tester);
}

Expense expense(String id, {double amount = 100, DateTime? at}) => Expense(
  id: id,
  amount: amount,
  category: ExpenseCategory.food,
  description: id == 'old' ? 'Old snack' : 'New snack',
  journeyId: 'trip',
  date: at ?? DateTime(2026, 11, 23, 12),
);

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('the Spent hero', () {
    testWidgets('states the trip total at Display 36 in expense ink', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        runningTrip(),
        transactions: [expense('one', amount: 250)],
      );

      final hero = find.byKey(const ValueKey('journey-spent-hero'));
      expect(hero, findsOneWidget);
      expect(find.descendant(of: hero, matching: find.text('Spent')), findsOne);

      final amount = tester.widget<AmountText>(
        find.byKey(const ValueKey('journey-spent-amount')),
      );
      expect(amount.role, AmountRole.card);
      expect(amount.tone, AmountTone.negative);
      final text = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('journey-spent-amount')),
          matching: find.byType(Text),
        ),
      );
      expect(text.style!.color, AppTokens.of(tester.element(hero)).expense);
      expect(text.style!.fontSize, 36);
      expect(
        find.descendant(of: hero, matching: find.text('Rs. 250.00')),
        findsOneWidget,
      );
    });

    testWidgets('a zero stays primary ink, still stated', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(tester, runningTrip());

      final amount = tester.widget<AmountText>(
        find.byKey(const ValueKey('journey-spent-amount')),
      );
      expect(amount.tone, AmountTone.primary);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-spent-hero')),
          matching: find.text('Rs. 0.00'),
        ),
        findsOneWidget,
      );
    });
  });

  group('journey spending', () {
    testWidgets('runs oldest to newest under a header total', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        runningTrip(),
        transactions: [
          expense('old', amount: 100, at: DateTime(2026, 11, 23, 10)),
          expense('new', amount: 200, at: DateTime(2026, 11, 23, 18)),
        ],
      );

      final total = find.byKey(const ValueKey('journey-spending-total'));
      await tester.scrollUntilVisible(
        total,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      expect(
        find.descendant(of: total, matching: find.text('Rs. 300.00')),
        findsOneWidget,
      );

      final oldRow = find.byKey(const ValueKey('journey-expense-old'));
      final newRow = find.byKey(const ValueKey('journey-expense-new'));
      expect(oldRow, findsOneWidget);
      expect(newRow, findsOneWidget);
      expect(
        tester.getRect(oldRow).top,
        lessThan(tester.getRect(newRow).top),
        reason: 'the newest expense is LAST, as a history reads',
      );
    });

    testWidgets('the meta reads the time on the trip day and the date after', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = runningTrip();
      final sameDay = Expense(
        id: 'same-day',
        amount: 250,
        category: ExpenseCategory.food,
        description: 'Chow mein',
        journeyId: 'trip',
        date: trip.startTime,
      );
      final anotherDay = Expense(
        id: 'another-day',
        amount: 100,
        category: ExpenseCategory.travel,
        description: 'Bus',
        journeyId: 'trip',
        date: trip.startTime.subtract(const Duration(days: 2)),
      );
      // Inside a multi-day trip but not the START day. Its clock must not be
      // treated as the trip's clock: only the start day earns the time-only
      // meta, every later day is dated.
      final middleDay = Expense(
        id: 'middle-day',
        amount: 75,
        category: ExpenseCategory.food,
        description: 'Dal bhat',
        journeyId: 'trip',
        date: trip.startTime.add(const Duration(days: 1)),
      );
      final categoryOnly = Expense(
        id: 'category-only',
        amount: 50,
        category: ExpenseCategory.food,
        description: 'Food',
        journeyId: 'trip',
        date: trip.startTime,
      );

      await pumpDetail(
        tester,
        trip,
        transactions: [sameDay, anotherDay, middleDay, categoryOnly],
      );

      final sameRow = find.byKey(const ValueKey('journey-expense-same-day'));
      await tester.scrollUntilVisible(
        sameRow,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);

      // The start day of a multi-day trip: the clock is more useful than a
      // date that repeats the header. It is NOT a per-day clock; the next
      // assertion proves a middle day is dated.
      expect(
        find.descendant(
          of: sameRow,
          matching: find.text('Food, ${AppFormat.time(sameDay.date)}'),
        ),
        findsOneWidget,
      );
      final middleRow = find.byKey(
        const ValueKey('journey-expense-middle-day'),
      );
      await tester.scrollUntilVisible(
        middleRow,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      expect(
        find.descendant(
          of: middleRow,
          matching: find.text('Food, ${AppFormat.shortDate(middleDay.date)}'),
        ),
        findsOneWidget,
        reason: 'only the start day gets the time-only meta',
      );
      final otherRow = find.byKey(
        const ValueKey('journey-expense-another-day'),
      );
      expect(
        find.descendant(
          of: otherRow,
          matching: find.text(
            'Travel, ${AppFormat.shortDate(anotherDay.date)}',
          ),
        ),
        findsOneWidget,
      );

      // A title that is just the category does not repeat it in the meta.
      final categoryRow = find.byKey(
        const ValueKey('journey-expense-category-only'),
      );
      expect(
        find.descendant(
          of: categoryRow,
          matching: find.text(AppFormat.time(categoryOnly.date)),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: categoryRow,
          matching: find.text('Food, ${AppFormat.time(categoryOnly.date)}'),
        ),
        findsNothing,
      );
    });

    testWidgets('the total is the door to the expense list', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        runningTrip(),
        transactions: [expense('one', amount: 250)],
      );

      final door = find.byKey(const ValueKey('journey-spend-trip'));
      await tester.scrollUntilVisible(
        door,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);

      await tester.tap(door);
      await settle(tester);
      expect(find.text('New snack'), findsOneWidget);
      expect(find.byType(AmountText), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('Details', () {
    testWidgets('is collapsed, then counts only the filled items', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = runningTrip(
        plannedEnd: DateTime.now().add(const Duration(hours: 2)),
        logNotes: [
          JourneyLogNote(
            journeyId: 'trip',
            text: 'Tea at the pass',
            createdAt: DateTime.now(),
          ),
        ],
      );
      final pack = Checklist(
        id: 'pack',
        name: 'Pack for Riverside',
        description: '',
        journeyId: 'trip',
      );
      final item = ChecklistItem(
        checklistId: 'pack',
        name: 'Boots',
        isChecked: true,
      );
      await pumpDetail(
        tester,
        trip,
        checklists: [pack],
        checklistItems: [item],
      );

      // Collapsed: none of the doors are on the page yet...
      expect(find.byKey(const ValueKey('journey-detail-notes')), findsNothing);
      expect(find.byKey(const ValueKey('journey-view-log')), findsNothing);

      await openDetails(tester);

      // ...and the count names the three filled items: pack, planned end and
      // the note. Photos and Shared are empty.
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('journey-details-count')))
            .data,
        '3 added',
      );
      expect(
        find.byKey(const ValueKey('journey-detail-notes')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-detail-reminder')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('journey-view-log')), findsOneWidget);
      // A linked pack lives outside the disclosure, so it is not repeated.
      expect(find.byKey(const ValueKey('journey-detail-pack')), findsNothing);
      expect(find.byKey(const ValueKey('journey-pack-row')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('journey-pack-progress')))
            .textAlign,
        TextAlign.right,
        reason: 'a real value stays on the right',
      );
    });

    testWidgets('a note in the trip record is stated on its row', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = runningTrip().copyWith(notes: 'Test note');
      await pumpDetail(tester, trip);
      await openDetails(tester);

      final row = find.byKey(const ValueKey('journey-detail-notes'));
      expect(
        find.descendant(of: row, matching: find.text('Test note')),
        findsOne,
      );
      expect(
        find.descendant(of: row, matching: find.text('Add note')),
        findsNothing,
      );
    });

    testWidgets('a log note present at mount is stated, not Add note', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime.now().subtract(const Duration(hours: 3));
      await pumpDetail(
        tester,
        runningTrip(
          logNotes: [
            JourneyLogNote(
              journeyId: 'trip',
              text: 'Test note',
              createdAt: start.add(const Duration(minutes: 5)),
            ),
          ],
        ),
      );
      await openDetails(tester);

      final row = find.byKey(const ValueKey('journey-detail-notes'));
      expect(find.descendant(of: row, matching: find.text('1 note')), findsOne);
      expect(
        find.descendant(of: row, matching: find.text('Add note')),
        findsNothing,
      );

      await tapInDetails(tester, const ValueKey('journey-view-log'));
      await settle(tester);
      expect(find.text('Test note'), findsOneWidget);
    });

    testWidgets('a log note arriving after mount reaches the Details row', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await pumpDetail(tester, runningTrip());
      await openDetails(tester);
      expect(find.byKey(const ValueKey('journey-note-add')), findsOneWidget);

      await tester.runAsync(() async {
        await p.journeys.addLogNote('trip', 'Test note');
      });
      await settle(tester);

      final row = find.byKey(const ValueKey('journey-detail-notes'));
      expect(find.descendant(of: row, matching: find.text('1 note')), findsOne);
      expect(
        find.descendant(of: row, matching: find.text('Add note')),
        findsNothing,
      );

      await tapInDetails(tester, const ValueKey('journey-view-log'));
      await settle(tester);
      expect(find.text('Test note'), findsOneWidget);
    });

    testWidgets('a note arriving after mount replaces Add note in Details', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await pumpDetail(tester, runningTrip());
      await openDetails(tester);

      final row = find.byKey(const ValueKey('journey-detail-notes'));
      expect(
        find.descendant(of: row, matching: find.text('Add note')),
        findsOneWidget,
      );

      // The provider now holds a NEW Journey with the note; the section was
      // constructed with the earlier, note-less instance.
      await tester.runAsync(() async {
        final stale = p.journeys.getJourneyById('trip')!;
        await p.journeys.updateJourney(stale.copyWith(notes: 'Test note'));
      });
      await settle(tester);

      expect(
        find.descendant(of: row, matching: find.text('Test note')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('Add note')),
        findsNothing,
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('journey-details-count')))
            .data,
        '1 added',
      );
    });

    testWidgets('an empty trip offers one tertiary door per item', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(tester, runningTrip());
      await openDetails(tester);

      // Nothing is filled, so there is no count to state.
      expect(find.byKey(const ValueKey('journey-details-count')), findsNothing);
      for (final key in [
        'journey-link-pack',
        'journey-add-planned-end',
        'journey-note-add',
        'journey-photo-add',
        'journey-share-trip',
        'journey-view-log',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
      }
      expect(
        tester
            .widget<AppButton>(find.byKey(const ValueKey('journey-share-trip')))
            .level,
        AppButtonLevel.tertiary,
      );

      // An EMPTY row is still a row: its action sits on the same right edge
      // as every other value or action on the page.
      final rightEdge =
          tester.getRect(find.byType(Scaffold).first).right - AppSpacing.md;
      for (final key in [
        'journey-link-pack',
        'journey-add-planned-end',
        'journey-note-add',
        'journey-photo-add',
        'journey-share-trip',
        'journey-view-log',
      ]) {
        expect(
          tester.getRect(find.byKey(ValueKey(key))).right,
          closeTo(rightEdge, 1),
          reason: '$key must share the row right edge',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('a filled row keeps its value on the right', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        runningTrip(
          participants: [
            TripParticipant(
              id: 'a',
              name: 'You',
              createdAt: DateTime(2026, 11, 1),
            ),
            TripParticipant(
              id: 'b',
              name: 'Raj',
              createdAt: DateTime(2026, 11, 1),
            ),
          ],
        ),
      );
      await openDetails(tester);

      final row = find.byKey(const ValueKey('journey-detail-shared'));
      final value = find.descendant(of: row, matching: find.text('2 people'));
      expect(value, findsOneWidget);
      expect(tester.widget<Text>(value).textAlign, TextAlign.right);
      expect(
        find.descendant(of: row, matching: find.text('Split expenses')),
        findsNothing,
      );
    });
  });

  group('shared trips', () {
    testWidgets('split expenses opens the roster directly from spending', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(tester, runningTrip());
      final split = find.byKey(const ValueKey('journey-split-expenses'));
      await tester.ensureVisible(split);
      await tester.tap(split);
      await settle(tester);
      expect(find.byKey(const ValueKey('add-person')), findsOneWidget);
      expect(find.byType(TripSharedSection), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-detail-shared')), findsNothing);
    });
    testWidgets('a plain trip hides Shared until it is chosen', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(tester, runningTrip());

      expect(find.byType(TripSharedSection), findsNothing);
      await openDetails(tester);
      expect(find.text('Shared'), findsOneWidget);

      await tapInDetails(tester, const ValueKey('journey-share-trip'));
      await settle(tester);

      expect(find.byType(TripSharedSection), findsOneWidget);
      expect(find.byKey(const ValueKey('add-person')), findsOneWidget);
      expect(find.text('Solo so far'), findsOneWidget);
    });

    testWidgets('an existing shared trip expands from its row, not below', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        runningTrip(
          participants: [
            TripParticipant(
              id: 'a',
              name: 'You',
              createdAt: DateTime(2026, 11, 1),
            ),
            TripParticipant(
              id: 'b',
              name: 'Raj',
              createdAt: DateTime(2026, 11, 1),
            ),
          ],
        ),
      );

      expect(find.byType(TripSharedSection), findsNothing);
      await openDetails(tester);
      expect(find.text('2 people'), findsOneWidget);
      expect(find.byType(TripSharedSection), findsNothing);

      await tapInDetails(tester, const ValueKey('journey-detail-shared'));
      await settle(tester);

      expect(find.byType(TripSharedSection), findsOneWidget);
      expect(find.byKey(const ValueKey('add-person')), findsOneWidget);
      expect(find.byKey(const ValueKey('open-trip-summary')), findsOneWidget);
      expect(find.text('Which one are you?'), findsOneWidget);
    });
  });

  group('the full log', () {
    testWidgets('has its own screen and reads in time order', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime.now().subtract(const Duration(hours: 3));
      await pumpDetail(
        tester,
        runningTrip(
          logNotes: [
            JourneyLogNote(
              journeyId: 'trip',
              text: 'Tea at the pass',
              createdAt: start.add(const Duration(minutes: 30)),
            ),
          ],
        ),
      );

      expect(find.byKey(const ValueKey('journey-log')), findsNothing);
      await openDetails(tester);
      await tapInDetails(tester, const ValueKey('journey-view-log'));
      await settle(tester);

      expect(find.byKey(const ValueKey('journey-log-screen')), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text('Log')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('journey-log')), findsOneWidget);
      expect(find.text('Trip started'), findsOneWidget);
      expect(find.text('Tea at the pass'), findsOneWidget);

      // Ascending: the start row is above the note written half an hour in.
      expect(
        tester.getRect(find.text('Trip started')).top,
        lessThan(tester.getRect(find.text('Tea at the pass')).top),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('arrivals name the act, and expenses carry their amount', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = completedTrip();
      final waypointId = trip.sortedStops[1].id;
      await pumpDetail(
        tester,
        trip,
        transactions: [
          Expense(
            id: 'assigned',
            amount: 50,
            category: ExpenseCategory.food,
            description: 'Momos',
            journeyId: trip.id,
            journeyStopId: waypointId,
            date: DateTime(2026, 11, 16, 13),
          ),
          Expense(
            id: 'unassigned',
            amount: 120,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            journeyId: trip.id,
            date: DateTime(2026, 11, 16, 14),
          ),
        ],
      );
      await openDetails(tester);
      await tapInDetails(tester, const ValueKey('journey-view-log'));
      await settle(tester);

      // An arrival is an event, not just a place name on a line.
      expect(find.text('Arrived at Junction'), findsOneWidget);
      expect(find.text('Arrived at Riverside'), findsOneWidget);

      // An assigned expense names the leg and states the amount in expense
      // ink on the row's right edge.
      expect(find.text('Home to Junction'), findsOneWidget);
      final assigned = find.text('-Rs. 50.00');
      expect(assigned, findsOneWidget);

      // An unassigned one says nothing about a leg — never "Unassigned".
      expect(find.text('Unassigned'), findsNothing);
      final unassigned = find.text('-Rs. 120.00');
      expect(unassigned, findsOneWidget);
      expect(
        tester.getRect(unassigned).right,
        closeTo(tester.getRect(assigned).right, 1),
        reason: 'both amounts are flush with the same right edge',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('arrival and completion', () {
    testWidgets('marking the destination asks, and Not yet leaves it running', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await pumpDetail(tester, runningTrip());
      final journey = p.journeys.getJourneyById('trip')!;
      final waypoint = journey.sortedStops[1];
      final destination = journey.sortedStops.last;
      // Move the route along: the destination's button appears once the
      // waypoint before it has been marked.
      await tester.runAsync(() => p.journeys.markArrived('trip', waypoint.id));
      await settle(tester);

      final arrive = find.byKey(ValueKey('stop-arrive-${destination.id}'));
      await tester.scrollUntilVisible(
        arrive,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);

      await tester.runAsync(() async {
        await tester.tap(arrive);
        await Future<void>.delayed(const Duration(milliseconds: 350));
      });
      await settle(tester);

      expect(find.text('Complete this journey?'), findsOneWidget);
      // The prompt is a question and two actions; the destination is already
      // in the header, so there is no sentence to explain it.
      expect(find.textContaining('You reached'), findsNothing);
      expect(find.textContaining('leave it running'), findsNothing);
      expect(
        find.byKey(const ValueKey('journey-confirm-not-yet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-confirm-complete')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('journey-confirm-not-yet')));
      await settle(tester);

      expect(find.text('Complete this journey?'), findsNothing);
      expect(p.journeys.getJourneyById('trip')!.completed, isFalse);
      expect(p.journeys.activeJourney, isNotNull);
      expect(find.byType(Dialog), findsNothing);
    });

    testWidgets('Complete ends it through the existing path', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await pumpDetail(tester, runningTrip());
      final journey = p.journeys.getJourneyById('trip')!;
      final waypoint = journey.sortedStops[1];
      final destination = journey.sortedStops.last;
      // Move the route along: the destination's button appears once the
      // waypoint before it has been marked.
      await tester.runAsync(() => p.journeys.markArrived('trip', waypoint.id));
      await settle(tester);

      final arrive = find.byKey(ValueKey('stop-arrive-${destination.id}'));
      await tester.scrollUntilVisible(
        arrive,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      await tester.runAsync(() async {
        await tester.tap(arrive);
        await Future<void>.delayed(const Duration(milliseconds: 350));
      });
      await settle(tester);

      await tester.runAsync(() async {
        await tester.tap(
          find.byKey(const ValueKey('journey-confirm-complete')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await settle(tester);

      final stored = p.journeys.getJourneyById('trip')!;
      expect(stored.completed, isTrue);
      expect(stored.endTime, isNotNull);
      expect(p.journeys.activeJourney, isNull);
      // The tick and the circle go with the running trip.
      expect(find.byKey(const ValueKey('journey-complete')), findsNothing);
      expect(find.byKey(const ValueKey('journey-add-expense')), findsNothing);
    });

    testWidgets('marking a waypoint never asks', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await pumpDetail(tester, runningTrip());
      final journey = p.journeys.getJourneyById('trip')!;
      final waypoint = journey.sortedStops[1];

      final arrive = find.byKey(ValueKey('stop-arrive-${waypoint.id}'));
      await tester.scrollUntilVisible(
        arrive,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settle(tester);
      await tester.runAsync(() async {
        await tester.tap(arrive);
        await Future<void>.delayed(const Duration(milliseconds: 350));
      });
      await settle(tester);

      expect(find.text('Complete this journey?'), findsNothing);
      expect(p.journeys.getJourneyById('trip')!.completed, isFalse);
      expect(p.journeys.activeJourney, isNotNull);
    });
  });

  group('a completed trip', () {
    testWidgets('with nothing filled still opens Details', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        completedTrip(),
        transactions: [
          Expense(
            id: 'only',
            amount: 100,
            category: ExpenseCategory.food,
            description: 'Only expense',
            journeyId: 'trip-done',
            date: DateTime(2026, 11, 16, 12),
          ),
        ],
      );
      await openDetails(tester);

      expect(
        find.byKey(const ValueKey('journey-details-count')),
        findsNothing,
        reason: 'a trip with nothing added states no count',
      );
      expect(
        find.byKey(const ValueKey('journey-detail-shared')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('journey-share-trip')), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-view-log')), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-detail-notes')), findsNothing);
      expect(find.byKey(const ValueKey('journey-detail-photos')), findsNothing);
      expect(
        find.byKey(const ValueKey('journey-detail-reminder')),
        findsNothing,
      );
    });

    testWidgets('with a filled note still opens Details and states it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = completedTrip().copyWith(notes: 'Test note');
      await pumpDetail(tester, trip);
      await openDetails(tester);

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('journey-details-count')))
            .data,
        '1 added',
      );
      final row = find.byKey(const ValueKey('journey-detail-notes'));
      expect(
        find.descendant(of: row, matching: find.text('Test note')),
        findsOne,
      );
      expect(
        find.descendant(of: row, matching: find.text('Add note')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('journey-view-log')), findsOneWidget);
    });

    testWidgets('is a record with no trip-edit actions', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = completedTrip();
      await pumpDetail(tester, trip);

      expect(find.byKey(const ValueKey('journey-complete')), findsNothing);
      expect(find.byKey(const ValueKey('journey-add-expense')), findsNothing);
      expect(find.text('Mark arrived'), findsNothing);
      expect(find.byKey(const ValueKey('add-stop')), findsNothing);
      // The menu is still how the user opens the stop record; only structural
      // edits are gone.
      for (final stop in trip.sortedStops) {
        expect(
          find.byKey(ValueKey('stop-menu-${stop.id}')),
          findsOneWidget,
          reason: 'a completed route still lets the stop be inspected',
        );
      }
      final waypoint = trip.sortedStops[1];
      final menu = find.byKey(ValueKey('stop-menu-${waypoint.id}'));
      await tester.ensureVisible(menu);
      await tester.pump();
      await tester.tap(menu);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Stop details'), findsOneWidget);
      expect(find.text('Set location'), findsOneWidget);
      expect(find.text('Add note'), findsOneWidget);
      for (final absent in [
        'Edit stop',
        'Delete stop',
        'Move down',
        'Set arrival time',
        'Add stop after this',
      ]) {
        expect(find.text(absent), findsNothing, reason: absent);
      }
      await tester.tapAt(const Offset(8, 8));
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // Arrival times are still the route's story.
      expect(find.textContaining('Arrived'), findsWidgets);

      await openDetails(tester);
      expect(find.byKey(const ValueKey('journey-note-add')), findsNothing);
      expect(find.byKey(const ValueKey('journey-photo-add')), findsNothing);
      // Sharing is about the record's expenses, not editing the trip, so its
      // one door stays open on a completed trip.
      expect(find.byKey(const ValueKey('journey-share-trip')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('journey-add-planned-end')),
        findsNothing,
      );
      // Empty rows are not part of a record, and Planned end is never.
      expect(find.byKey(const ValueKey('journey-detail-notes')), findsNothing);
      expect(find.byKey(const ValueKey('journey-detail-photos')), findsNothing);
      expect(
        find.byKey(const ValueKey('journey-detail-reminder')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('journey-details-count')), findsNothing);
      // Reading is still open: the log, the pack door, and the Shared fact.
      expect(find.byKey(const ValueKey('journey-view-log')), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-link-pack')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('journey-detail-shared')),
        findsOneWidget,
      );
    });
  });

  group('the removed blocks', () {
    testWidgets('no cover block, no second total, no inline log', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(
        tester,
        runningTrip(),
        transactions: [expense('one', amount: 250)],
      );

      expect(find.byKey(const ValueKey('journey-cover')), findsNothing);
      expect(find.byKey(const ValueKey('journey-cover-add')), findsNothing);
      expect(find.text('Add photo'), findsNothing);
      expect(find.byKey(const ValueKey('journey-log')), findsNothing);
      expect(find.byKey(const ValueKey('total-log')), findsNothing);
      expect(find.text('Total'), findsNothing);
      expect(find.text('Full log'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      // Expense entry is docked below the list so it cannot cover a stop.
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(
        tester.getRect(find.byKey(const ValueKey('journey-add-expense'))).top,
        greaterThanOrEqualTo(
          tester.getRect(find.byType(ListView).first).bottom,
        ),
      );
      expect(find.byKey(const ValueKey('journey-add-expense')), findsOneWidget);
    });
  });

  group('pack, notes and photos stay reachable', () {
    testWidgets('the empty Pack door opens the one Pack sheet', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(tester, runningTrip());
      await openDetails(tester);

      await tapInDetails(tester, const ValueKey('journey-link-pack'));
      await settle(tester);
      expect(find.byKey(const ValueKey('link-existing-pack')), findsOneWidget);
      expect(find.byKey(const ValueKey('pack-for-this-trip')), findsOneWidget);
    });

    testWidgets('Add note opens the note dialog', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpDetail(tester, runningTrip());
      await openDetails(tester);

      await tapInDetails(tester, const ValueKey('journey-note-add'));
      await settle(tester);
      expect(find.byKey(const ValueKey('journey-note-text')), findsOneWidget);
      expect(find.text('Add a note'), findsOneWidget);
    });

    testWidgets('Add photo opens the Photos sheet with the cover and stops', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await pumpDetail(tester, runningTrip());
      final trip = p.journeys.getJourneyById('trip')!;
      await openDetails(tester);

      await tapInDetails(tester, const ValueKey('journey-photo-add'));
      await settle(tester);

      expect(find.byKey(const ValueKey('journey-cover-add')), findsOneWidget);
      for (final stop in trip.sortedStops) {
        expect(
          find.text(stop.name),
          findsWidgets,
          reason: '${stop.name} has no photo row in the sheet',
        );
      }
      expect(
        find.byKey(ValueKey('stop-photo-add-${trip.sortedStops[1].id}')),
        findsOneWidget,
      );
    });
  });

  testWidgets('the header states the local left time, not a UTC clock', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final start = DateTime.now().subtract(const Duration(hours: 2));
    final trip = Journey(
      id: 'trip-time',
      origin: 'Home',
      destination: 'Riverside',
      startTime: start,
    );
    await pumpDetail(tester, trip);

    expect(
      find.text('Left ${DateFormat('MMM d, h:mm a').format(start.toLocal())}'),
      findsOneWidget,
    );
  });
}
