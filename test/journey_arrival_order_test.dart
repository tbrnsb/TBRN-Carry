// A5: a stop's arrival cannot fall outside the stops around it.
//
// The bug: the arrival editor accepted any date and time, so Market could be
// stamped 6:10 AM while the stop that follows it was reached at 5:57 AM. The
// route then read backwards. The fix bounds the picker by the DISPLAY route
// (the same order the timeline draws), allows the bounds themselves, and
// refuses a save without marking the stop arrived.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const _tripId = 'trip-order';

/// Home, then [middle] and [last] in that route order.
Journey _trip({
  required String middleName,
  required DateTime middleAt,
  required String lastName,
  required DateTime? lastAt,
  bool originArrived = true,
}) {
  return Journey(
    id: _tripId,
    origin: 'Home',
    destination: lastName,
    startTime: DateTime(2026, 10, 1, 5),
  ).copyWith(
    stops: [
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.origin,
        name: 'Home',
        order: 0,
        arrivedAt: originArrived ? DateTime(2026, 10, 1, 5) : null,
      ),
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.waypoint,
        name: middleName,
        order: 1,
        arrivedAt: middleAt,
      ),
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.destination,
        name: lastName,
        order: 2,
        arrivedAt: lastAt,
      ),
    ],
  );
}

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

  Future<void> pumpDetail(WidgetTester tester, Journey journey) async {
    await tester.runAsync(() async {
      await StorageService().addJourney(journey);
    });

    final journeyProvider = JourneyProvider();
    await tester.runAsync(journeyProvider.loadJourneys);
    final transactionProvider = TransactionProvider();
    await tester.runAsync(transactionProvider.initialize);
    final locationProvider = LocationProvider();
    await tester.runAsync(locationProvider.initialize);
    final settings = (await tester.runAsync(() async {
      final s = SettingsProvider();
      await s.load();
      return s;
    }))!;
    addTearDown(() {
      journeyProvider.dispose();
      transactionProvider.dispose();
      locationProvider.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeyProvider),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactionProvider,
          ),
          ChangeNotifierProvider<LocationProvider>.value(
            value: locationProvider,
          ),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: JourneyDetailScreen(journey: journey),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openEditStop(WidgetTester tester, JourneyStop stop) async {
    final menu = find.byKey(ValueKey('stop-menu-${stop.id}'));
    await tester.ensureVisible(menu);
    await tester.pump();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit stop').last);
    await tester.pumpAndSettle();
  }

  /// Opens the arrival picker and confirms the value it was seeded with.
  ///
  /// The edit dialog seeds the picker from the stop's current arrival, so
  /// OK/OK is "keep this time" — no clock-dial arithmetic in the test.
  Future<void> confirmSeededArrival(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('edit-stop-arrival')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Market 6:10 after College 5:57 is rejected with the exact string '
    'and no write',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Route order is Home, Market, College. College is the NEXT stop, reached
      // at 5:57; Market's 6:10 arrives after it.
      final trip = _trip(
        middleName: 'Market',
        middleAt: DateTime(2026, 10, 1, 6, 10),
        lastName: 'College',
        lastAt: DateTime(2026, 10, 1, 5, 57),
      );
      final market = trip.sortedStops[1];
      await pumpDetail(tester, trip);

      await openEditStop(tester, market);
      expect(find.byKey(const ValueKey('edit-stop-arrival')), findsOneWidget);

      // A rename proves whether the refused save wrote anything at all.
      await tester.enterText(
        find.byKey(const ValueKey('edit-stop-name')),
        'Market edited',
      );
      await confirmSeededArrival(tester);
      await tester.tap(find.text('Save stop'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Must be before ${AppFormat.time(DateTime(2026, 10, 1, 5, 57))}',
        ),
        findsOneWidget,
      );
      // The dialog stays open: the reader can fix the time rather than losing
      // the edit.
      expect(find.text('Edit stop'), findsOneWidget);

      final stored = (await tester.runAsync(
        () => StorageService().getJourney(_tripId),
      ))!;
      final storedMarket = stored.sortedStops[1];
      expect(storedMarket.name, 'Market');
      expect(storedMarket.arrivedAt, DateTime(2026, 10, 1, 6, 10));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an arrival before the previous stop is refused', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    // Home 5:00, College 5:57, Market 5:30: Market is before College by the
    // route but after it by the clock.
    final trip = _trip(
      middleName: 'College',
      middleAt: DateTime(2026, 10, 1, 5, 57),
      lastName: 'Market',
      lastAt: DateTime(2026, 10, 1, 5, 30),
    );
    final market = trip.sortedStops[2];
    await pumpDetail(tester, trip);

    await openEditStop(tester, market);
    await confirmSeededArrival(tester);
    await tester.tap(find.text('Save stop'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Must be after ${AppFormat.time(DateTime(2026, 10, 1, 5, 57))}',
      ),
      findsOneWidget,
    );

    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(stored.sortedStops[2].arrivedAt, DateTime(2026, 10, 1, 5, 30));
  });

  testWidgets('a first waypoint cannot arrive before the trip start when the '
      'origin was never stamped', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    // The origin is not arrived, which used to leave `earliest` null and let
    // the first waypoint be stamped before the trip had begun.
    final trip = _trip(
      middleName: 'Market',
      middleAt: DateTime(2026, 9, 1, 6),
      lastName: 'College',
      lastAt: DateTime(2026, 10, 1, 9),
      originArrived: false,
    );
    final market = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    await openEditStop(tester, market);
    await tester.enterText(
      find.byKey(const ValueKey('edit-stop-name')),
      'Market edited',
    );
    await confirmSeededArrival(tester);
    await tester.tap(find.text('Save stop'));
    await tester.pumpAndSettle();

    expect(
      find.text('Must be after ${AppFormat.time(DateTime(2026, 10, 1, 5))}'),
      findsOneWidget,
    );

    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(stored.sortedStops[1].name, 'Market');
    expect(stored.sortedStops[1].arrivedAt, DateTime(2026, 9, 1, 6));
  });

  testWidgets('a first waypoint may arrive exactly at the trip start', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final trip = _trip(
      middleName: 'Market',
      middleAt: DateTime(2026, 10, 1, 5),
      lastName: 'College',
      lastAt: DateTime(2026, 10, 1, 9),
      originArrived: false,
    );
    final market = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    await openEditStop(tester, market);
    await tester.enterText(
      find.byKey(const ValueKey('edit-stop-name')),
      'Market gate',
    );
    await confirmSeededArrival(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.textContaining('Must be after'), findsNothing);
    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(stored.sortedStops[1].name, 'Market gate');
    expect(stored.sortedStops[1].arrivedAt, DateTime(2026, 10, 1, 5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stop before an unarrived next stop cannot arrive in the '
      'future', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime.now();
    // The next stop has no arrival and the trip has no end, so the upper bound
    // is now. Capture the clock immediately before the save so the expected
    // minute is read from the same moment the screen reads it. The stop's stored arrival is set a day ahead to stand in for the
    // value an import or an older build could have left behind.
    final trip = _trip(
      middleName: 'College',
      middleAt: now.add(const Duration(days: 1)),
      lastName: 'Market',
      lastAt: null,
    );
    final college = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    await openEditStop(tester, college);
    await tester.enterText(
      find.byKey(const ValueKey('edit-stop-name')),
      'College edited',
    );
    await confirmSeededArrival(tester);
    final before = DateTime.now();
    await tester.tap(find.text('Save stop'));
    await tester.pumpAndSettle();
    final after = DateTime.now();

    // The screen reads DateTime.now() while it validates, a moment after
    // `before` and before `after`. Accept either wall-clock minute so a minute
    // rollover during the pump cannot turn this into a flake; the message is
    // still pinned to the real upper bound.
    final errors = tester
        .widgetList<Text>(find.textContaining('Must be before'))
        .map((text) => text.data)
        .toList();
    expect(errors, hasLength(1));
    expect(
      errors.single,
      anyOf(
        'Must be before ${AppFormat.time(before)}',
        'Must be before ${AppFormat.time(after)}',
      ),
    );

    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(stored.sortedStops[1].name, 'College');
    expect(
      AppFormat.time(stored.sortedStops[1].arrivedAt!),
      AppFormat.time(now.add(const Duration(days: 1))),
    );
  });

  testWidgets('a stop before an unarrived next stop may arrive in range', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime.now();
    final minuteAligned = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    );
    final middleAt = minuteAligned.subtract(const Duration(hours: 1));
    final trip = _trip(
      middleName: 'College',
      middleAt: middleAt,
      lastName: 'Market',
      lastAt: null,
    );
    final college = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    await openEditStop(tester, college);
    await tester.enterText(
      find.byKey(const ValueKey('edit-stop-name')),
      'College gate',
    );
    await confirmSeededArrival(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.textContaining('Must be before'), findsNothing);
    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(stored.sortedStops[1].name, 'College gate');
    expect(stored.sortedStops[1].arrivedAt, middleAt);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an arrival equal to its next stop is allowed', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    // College and Market both at 6:10. The rule is "not after", not "before".
    final trip = _trip(
      middleName: 'College',
      middleAt: DateTime(2026, 10, 1, 6, 10),
      lastName: 'Market',
      lastAt: DateTime(2026, 10, 1, 6, 10),
    );
    final college = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    await openEditStop(tester, college);
    await confirmSeededArrival(tester);
    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      find.text(
        'Must be before ${AppFormat.time(DateTime(2026, 10, 1, 6, 10))}',
      ),
      findsNothing,
    );
    expect(find.text('Edit stop'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a valid edit persists and the route and log use it', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final trip = _trip(
      middleName: 'College',
      middleAt: DateTime(2026, 10, 1, 5, 57),
      lastName: 'Market',
      lastAt: DateTime(2026, 10, 1, 6, 30),
    );
    final college = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    await openEditStop(tester, college);
    await tester.enterText(
      find.byKey(const ValueKey('edit-stop-name')),
      'College Gate',
    );
    await confirmSeededArrival(tester);

    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 800));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    final storedCollege = stored.sortedStops[1];
    expect(storedCollege.name, 'College Gate');
    expect(storedCollege.arrivedAt, DateTime(2026, 10, 1, 5, 57));
    expect(find.text('College Gate'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the stop menu also refuses an out-of-order arrival time', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final trip = _trip(
      middleName: 'Market',
      middleAt: DateTime(2026, 10, 1, 6, 10),
      lastName: 'College',
      lastAt: DateTime(2026, 10, 1, 5, 57),
    );
    final market = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    final menu = find.byKey(ValueKey('stop-menu-${market.id}'));
    await tester.ensureVisible(menu);
    await tester.pump();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit arrival time'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Must be before ${AppFormat.time(DateTime(2026, 10, 1, 5, 57))}',
      ),
      findsOneWidget,
    );
    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(stored.sortedStops[1].arrivedAt, DateTime(2026, 10, 1, 6, 10));
  });

  testWidgets('an add-stop arrival after the next stop is refused', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final trip = _trip(
      middleName: 'College',
      middleAt: DateTime(2026, 10, 1, 5, 57),
      lastName: 'Market',
      lastAt: DateTime(2026, 10, 1, 6, 30),
    );
    final college = trip.sortedStops[1];
    await pumpDetail(tester, trip);

    final menu = find.byKey(ValueKey('stop-menu-${college.id}'));
    await tester.ensureVisible(menu);
    await tester.pump();
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add stop after this'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('add-stop-name')),
      'Detour',
    );
    await tester.tap(find.byKey(const ValueKey('add-stop-at-no')));
    await tester.pump();
    // The add dialog seeds "now"; today is after the trip's 6:30 AM end.
    await tester.tap(find.byKey(const ValueKey('add-stop-arrival')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save stop'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Must be before ${AppFormat.time(DateTime(2026, 10, 1, 6, 30))}',
      ),
      findsOneWidget,
    );
    final stored = (await tester.runAsync(
      () => StorageService().getJourney(_tripId),
    ))!;
    expect(
      stored.sortedStops.map((stop) => stop.name),
      isNot(contains('Detour')),
    );
  });
}
