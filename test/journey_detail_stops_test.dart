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
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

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

  /// Kathmandu to Junction → Pokhara, all arrivals marked.
  Journey routedTrip({List<JourneyLogNote>? logNotes}) {
    final journey = Journey(
      id: 'trip-1',
      destination: 'Pokhara',
      origin: 'Kathmandu',
      startTime: DateTime(2026, 10, 1, 8),
      endTime: DateTime(2026, 10, 1, 19),
      completed: false,
      logNotes: logNotes,
    );
    return journey.copyWith(
      stops: [
        journey.stops[0].copyWith(arrivedAt: DateTime(2026, 10, 1, 9)),
        JourneyStop(
          journeyId: journey.id,
          role: JourneyStopRole.waypoint,
          name: 'Junction',
          notes: 'Fuel here',
          legNote: 'Long climb',
          arrivedAt: DateTime(2026, 10, 1, 12, 30),
          order: 1,
        ),
        journey.stops[1].copyWith(arrivedAt: DateTime(2026, 10, 1, 18)),
      ],
    );
  }

  Expense expenseFor(Journey journey, {double amount = 400, String? stopId}) {
    return Expense(
      id: 'leg-expense',
      amount: amount,
      category: ExpenseCategory.food,
      description: 'Roadside thali',
      journeyId: journey.id,
      journeyStopId: stopId ?? journey.sortedStops[1].id,
      date: DateTime(2026, 10, 1, 11),
    );
  }

  Future<void> pumpDetail(
    WidgetTester tester,
    Journey journey, {
    List<Transaction> transactions = const [],
    bool pushed = false,
  }) async {
    await tester.runAsync(() async {
      await StorageService().addJourney(journey);
      for (final transaction in transactions) {
        await StorageService().addTransaction(transaction);
      }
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
          // `pushed` puts the detail on top of a route, so the AppBar draws a
          // back arrow exactly as the app does. The arrow takes 56dp from the
          // title, and a title measured without it would "fit" in a bar the
          // user never sees.
          initialRoute: pushed ? '/detail' : null,
          routes: pushed
              ? {'/detail': (_) => JourneyDetailScreen(journey: journey)}
              : const {},
          home: JourneyDetailScreen(journey: journey),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Drags the list [target] lives in until [target] is ON SCREEN.
  ///
  /// `ensureVisible` alone was not enough for the total-log leg row: it left
  /// the row at y=1413 on a 915px screen, and a tap in that state computes
  /// its hit point from the pre-scroll layout and misses. `scrollUntilVisible`
  /// only waits for the row to EXIST (a lazy list builds children as they
  /// come into range), so this also drags by MEASURED distance until the
  /// row's own rect is inside the viewport, pumping after every move so the
  /// next read sees the new layout.
  Future<void> dragOnScreen(WidgetTester tester, Finder target) async {
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: scrollable,
      maxScrolls: 40,
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final viewport =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    for (var i = 0; i < 30; i++) {
      final center = tester.getCenter(target);
      if (center.dy >= 0 && center.dy <= viewport) return;
      await tester.drag(
        scrollable,
        Offset(0, viewport / 2 - center.dy),
        touchSlopX: 0,
        touchSlopY: 0,
      );
      for (var j = 0; j < 6; j++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }
    fail('$target never came on screen; the list would not drag to it');
  }

  /// Opens the Details disclosure. Everything that is not the route or the
  /// money lives behind it now.
  Future<void> openDetails(WidgetTester tester) async {
    final toggle = find.byKey(const ValueKey('journey-details-toggle'));
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Opens the full log, which now has its own screen.
  Future<void> openLog(WidgetTester tester) async {
    if (find.byKey(const ValueKey('journey-view-log')).evaluate().isEmpty) {
      await openDetails(tester);
    }
    final viewLog = find.byKey(const ValueKey('journey-view-log'));
    await tester.ensureVisible(viewLog);
    await tester.pump();
    await tester.tap(viewLog);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('the route timeline', () {
    testWidgets('the timeline names every stop and what happened there', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await pumpDetail(tester, trip);

      expect(find.text('Junction'), findsWidgets);
      // The stop's note is on the route AND retold in the log beneath it;
      // the route is the surface this asserts.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('route-timeline')),
          matching: find.text('Fuel here'),
        ),
        findsOneWidget,
      );
      expect(find.text('On the way: Long climb'), findsOneWidget);
      // Arrivals are readable from the timeline itself.
      expect(find.textContaining('Arrived'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Reached X waypoint folds into the X stop it duplicates', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final reachedAt = DateTime(2026, 10, 1, 18, 57);
      final trip =
          Journey(
            id: 'trip-merge',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime(2026, 10, 1, 8),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-merge',
                role: JourneyStopRole.origin,
                name: 'Kathmandu',
                order: 0,
                arrivedAt: DateTime(2026, 10, 1, 8),
              ),
              JourneyStop(
                journeyId: 'trip-merge',
                role: JourneyStopRole.waypoint,
                name: 'Reached Pokhara',
                order: 1,
                arrivedAt: reachedAt,
              ),
              JourneyStop(
                journeyId: 'trip-merge',
                role: JourneyStopRole.destination,
                name: 'Pokhara',
                order: 2,
              ),
            ],
          );
      final reached = trip.stops[1];
      final destination = trip.stops[2];

      await pumpDetail(tester, trip);

      // The made-up arrival row is gone from BOTH the route and the log, and
      // the real stop carries the arrival instead.
      expect(find.text('Reached Pokhara'), findsNothing);
      expect(find.byKey(ValueKey('route-node-${reached.id}')), findsNothing);
      expect(
        find.byKey(ValueKey('route-node-${destination.id}')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('route-timeline')),
          matching: find.text(
            'Arrived ${DateFormat('d MMM, h:mm a').format(reachedAt)} · '
            '657 min from Kathmandu',
          ),
        ),
        findsOneWidget,
      );

      // The destination node is FILLED because it inherited the arrival.
      final node = tester.widget<Container>(
        find.byKey(ValueKey('route-node-${destination.id}')),
      );
      final decoration = node.decoration! as BoxDecoration;
      expect(decoration.color, isNot(Colors.transparent));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stop that already arrived shows the later waypoint time', (
      tester,
    ) async {
      // THE SCREENSHOT. Same shape as the row above, but the destination was
      // already stamped 11:49 AM before the "Reached Riverside" waypoint arrived
      // at 8:57 PM. The merged row must carry the LATER time as meta and stay
      // filled — without the waypoint returning as its own log row.
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final storedAt = DateTime(2026, 11, 16, 11, 49);
      final reachedAt = DateTime(2026, 11, 16, 18, 57);
      final trip =
          Journey(
            id: 'trip-riverside',
            origin: 'Home',
            destination: 'Riverside',
            startTime: DateTime(2026, 11, 16, 8),
            endTime: DateTime(2026, 11, 16, 18, 57),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-riverside',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
                arrivedAt: DateTime(2026, 11, 16, 8),
              ),
              JourneyStop(
                journeyId: 'trip-riverside',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
                arrivedAt: reachedAt,
              ),
              JourneyStop(
                journeyId: 'trip-riverside',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
                arrivedAt: storedAt,
              ),
            ],
          );
      final destination = trip.stops[2];

      await pumpDetail(tester, trip);

      expect(find.text('Reached Riverside'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('route-timeline')),
          matching: find.text(
            'Arrived ${DateFormat('d MMM, h:mm a').format(reachedAt)} · '
            '657 min from Home',
          ),
        ),
        findsOneWidget,
        reason: 'the later arrival is the one the reader was actually there',
      );

      // Filled, because the folded waypoint is an arrival.
      final node = tester.widget<Container>(
        find.byKey(ValueKey('route-node-${destination.id}')),
      );
      final decoration = node.decoration! as BoxDecoration;
      expect(decoration.color, isNot(Colors.transparent));

      // ONE arrival row for Riverside in the log, at the display time.
      await openLog(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.text('Arrived at Riverside'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a finished trip shows its end time as the reached '
        'destination, once', (tester) async {
      // THE OWNER'S REAL RECORD: Home → "Reached Riverside" → Riverside, none of
      // them carrying an arrival, trip finished 8:57 PM. The reader was at
      // Riverside when the trip ended, so that is what the node must say.
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final trip =
          Journey(
            id: 'trip-riverside-real',
            origin: 'Home',
            destination: 'Riverside',
            startTime: DateTime(2026, 11, 16, 11, 2),
            endTime: DateTime(2026, 11, 16, 20, 57),
            completed: true,
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-riverside-real',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'trip-riverside-real',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
              ),
              JourneyStop(
                journeyId: 'trip-riverside-real',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
              ),
            ],
          );
      final destination = trip.stops[2];
      final home = trip.stops[0];

      await pumpDetail(tester, trip);

      // Built through DateFormat so the expectation is the app's own clock and
      // date shape rather than a hand-written string that could disagree
      // about the spaces.
      final endedAt = DateTime(2026, 11, 16, 20, 57);
      final arrivedLabel =
          'Arrived ${DateFormat('d MMM, h:mm a').format(endedAt)}';
      expect(arrivedLabel, contains('8:57'));
      expect(find.text('Reached Riverside'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('route-timeline')),
          matching: find.text(arrivedLabel),
        ),
        findsOneWidget,
        reason: 'the end of a finished trip is when the last stop was reached',
      );

      // Filled, because it now has an arrival to show.
      final node = tester.widget<Container>(
        find.byKey(ValueKey('route-node-${destination.id}')),
      );
      final decoration = node.decoration! as BoxDecoration;
      expect(decoration.color, isNot(Colors.transparent));

      // HOME IS A HOLLOW RING. It was never stamped and it is not the next
      // stop: the old fallback picked the origin once every other stop had an
      // arrival, which filled the departure of a trip that had already
      // finished. The ring is backed by the page so the rail cannot read
      // through it.
      final homeDecoration =
          tester
                  .widget<Container>(
                    find.byKey(ValueKey('route-node-${home.id}')),
                  )
                  .decoration!
              as BoxDecoration;
      expect(
        (homeDecoration.border! as Border).top.color,
        AppTokens.of(
          tester.element(find.byKey(const ValueKey('route-timeline'))),
        ).outline,
      );

      // Nothing on this route carries the next treatment — no emphasised node
      // and no "Mark arrived" action, because there is nothing left to reach.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('route-timeline')),
          matching: find.byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> &&
                key.value.startsWith('stop-arrive-');
          }),
        ),
        findsNothing,
      );

      // The log retells it once — no waypoint echo, no second arrival.
      await openLog(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.text('Arrived at Riverside'),
        ),
        findsOneWidget,
      );
      // No row NAMED "Reached Riverside": the waypoint's arrival and its log
      // row are both folded into the real stop. The SPENDING surfaces follow
      // the same fold now (see the money test below), so no leg label can
      // reintroduce the duplicate here either.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.text('Reached Riverside'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the real fold reaches the spend summary and the log', (
      tester,
    ) async {
      // Money filed on the omitted waypoint — the shape that used to print
      // "Home to Reached Riverside" beside the real leg in the total log and on
      // the log's expense row.
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final trip =
          Journey(
            id: 'trip-riverside-spend',
            origin: 'Home',
            destination: 'Riverside',
            startTime: DateTime(2026, 11, 16, 11, 2),
            endTime: DateTime(2026, 11, 16, 20, 57),
            completed: true,
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-riverside-spend',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'trip-riverside-spend',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
              ),
              JourneyStop(
                journeyId: 'trip-riverside-spend',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
              ),
            ],
          );
      final waypoint = trip.stops[1];
      final destination = trip.stops[2];

      await pumpDetail(
        tester,
        trip,
        transactions: [
          Expense(
            id: 'wp-spend',
            amount: 100,
            category: ExpenseCategory.food,
            description: 'Snack at Riverside',
            journeyId: trip.id,
            journeyStopId: waypoint.id,
            date: DateTime(2026, 11, 16, 12),
          ),
          Expense(
            id: 'dest-spend',
            amount: 50,
            category: ExpenseCategory.travel,
            description: 'Cab home',
            journeyId: trip.id,
            journeyStopId: destination.id,
            date: DateTime(2026, 11, 16, 21),
          ),
        ],
      );

      // ONE visible leg, carrying both amounts: the waypoint's money merged
      // into the destination's leg instead of opening a duplicate "Reached"
      // bucket beside it. The log's expense rows open with the same leg
      // wording, beside the start entry ("Home to Riverside"). The money list
      // is not a second surface: it prints each expense once, not the leg
      // total again.
      await openLog(tester);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.text('Home to Riverside'),
        ),
        findsNWidgets(3),
        reason: 'the start entry and two expense details read one leg',
      );
      expect(find.textContaining('Reached'), findsNothing);
      expect(
        find.text('2 expenses'),
        findsNothing,
        reason: 'the leg-count block was a duplicate of the spending list',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a Reached name with no matching stop stays a waypoint', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip =
          Journey(
            id: 'trip-keep',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime(2026, 10, 1, 8),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-keep',
                role: JourneyStopRole.origin,
                name: 'Kathmandu',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'trip-keep',
                role: JourneyStopRole.waypoint,
                name: 'Reached Chitwan',
                order: 1,
              ),
              JourneyStop(
                journeyId: 'trip-keep',
                role: JourneyStopRole.destination,
                name: 'Pokhara',
                order: 2,
              ),
            ],
          );

      await pumpDetail(tester, trip);

      expect(find.text('Reached Chitwan'), findsWidgets);
      expect(
        find.byKey(ValueKey('route-node-${trip.stops[1].id}')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the route sits a full section gap below the Pack line', (
      tester,
    ) async {
      // THE GAP IS THE SECTION. Without it the route followed the Pack fact
      // line at a hairline and read as part of the same list of facts. With
      // no expenses on the trip, the Pack leader is what sits directly
      // above the header, so the two rects measure exactly that gap.
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await pumpDetail(tester, trip);

      final spent = find.byKey(const ValueKey('journey-spent-hero'));
      final firstStop = find
          .descendant(
            of: find.byKey(const ValueKey('route-timeline')),
            matching: find.text('Kathmandu'),
          )
          .first;
      expect(spent, findsOneWidget, reason: 'the Spent hero is above it');
      expect(firstStop, findsOneWidget);

      final gap = tester.getRect(firstStop).top - tester.getRect(spent).bottom;
      expect(
        gap,
        greaterThanOrEqualTo(20),
        reason:
            'the gap directly above the route is ${gap}px at 412x915; '
            'a hairline here makes the route read as another fact row',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the trip money is printed once, never as a second total', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await pumpDetail(tester, trip, transactions: [expenseFor(trip)]);

      // THE ONE MONEY SURFACE: the Spent hero at the top and the expense
      // row in the spending list, whose header carries the same total.
      expect(find.byKey(const ValueKey('journey-spent-hero')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('journey-spending-total')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-expense-leg-expense')),
        findsOneWidget,
      );
      // The bottom "Total / leg / count / bar" block was a second copy of the
      // same money. It is gone, together with its count lines and bar.
      expect(find.byKey(const ValueKey('total-log')), findsNothing);
      expect(find.text('Total'), findsNothing);
      expect(find.text('1 expense'), findsNothing);
      expect(find.text('2 expenses'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('Grand total'), findsNothing);
      // And the route itself never prints the leg's money either.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('route-timeline')),
          matching: find.text('Rs. 400.00'),
        ),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Add stop from the screen plants the stop into the route', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // An ACTIVE trip: a finished route offers no add (see the completed
      // journey's own test), so this fixture carries no end stamp.
      final routed = routedTrip();
      final trip = Journey(
        id: routed.id,
        origin: routed.origin,
        destination: routed.destination,
        startTime: routed.startTime,
        stops: routed.sortedStops,
      );

      await pumpDetail(tester, trip);

      // The route is below the header and the Spent hero, so on a phone the
      // action can start below the fold. ensureVisible jumps the list; the
      // pump applies the new layout, without which the tap would use the
      // pre-scroll position.
      await tester.ensureVisible(find.byKey(const ValueKey('add-stop')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('add-stop')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      await tester.enterText(
        find.byKey(const ValueKey('add-stop-name')),
        'Layover',
      );
      // A running trip asks whether the user is there now; this stop is a
      // backfill, so answer No and keep the optional arrival empty.
      await tester.tap(find.byKey(const ValueKey('add-stop-at-no')));
      await tester.pump();
      // Writing runs inside runAsync: Hive does real file IO, which cannot
      // complete in the fake-async zone (see shared_trip_ui_test.dart).
      await tester.runAsync(() async {
        await tester.tap(find.text('Save stop'));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.ensureVisible(find.text('Layover'));

      // The new stop shows in the route, stored through the provider — not an
      // in-memory list the test filled by hand.
      expect(find.text('Layover'), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a completed journey offers no arriving or adding', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Finished, with one waypoint that was never stamped: the trip is over,
      // so there is nothing left to mark and no stop left to add.
      final trip = Journey(
        id: 'trip-done',
        origin: 'Kathmandu',
        destination: 'Pokhara',
        startTime: DateTime(2026, 10, 1, 8),
        endTime: DateTime(2026, 10, 1, 19),
        completed: true,
        stops: [
          JourneyStop(
            journeyId: 'trip-done',
            role: JourneyStopRole.origin,
            name: 'Kathmandu',
            order: 0,
            arrivedAt: DateTime(2026, 10, 1, 8),
          ),
          JourneyStop(
            journeyId: 'trip-done',
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            order: 1,
          ),
          JourneyStop(
            journeyId: 'trip-done',
            role: JourneyStopRole.destination,
            name: 'Pokhara',
            order: 2,
          ),
        ],
      );

      await pumpDetail(tester, trip);

      // The route is still drawn, stop by stop: the DATA is untouched.
      expect(find.byKey(const ValueKey('route-timeline')), findsOneWidget);
      expect(find.text('Junction'), findsWidgets);
      expect(
        find.byKey(ValueKey('route-below-${trip.sortedStops.first.id}')),
        findsOneWidget,
      );

      expect(
        find.byKey(const ValueKey('add-stop')),
        findsNothing,
        reason: 'a finished route cannot be grown',
      );
      expect(find.text('Mark arrived'), findsNothing);
      // The MENU stays for the metadata a filed record still accepts: open the
      // stop later, correct its point, add or edit its note.
      for (final stop in trip.sortedStops) {
        expect(
          find.byKey(ValueKey('stop-menu-${stop.id}')),
          findsOneWidget,
          reason: 'a completed route still opens a stop menu',
        );
      }
      final junction = trip.sortedStops[1];
      final junctionMenu = find.byKey(ValueKey('stop-menu-${junction.id}'));
      await tester.ensureVisible(junctionMenu);
      await tester.pump();
      await tester.tap(junctionMenu);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Stop details'), findsOneWidget);
      expect(find.text('Set location'), findsOneWidget);
      expect(find.text('Add note'), findsOneWidget);
      // Structural edits stay absent — not greyed out.
      for (final absent in [
        'Mark arrived',
        'Add stop after this',
        'Set arrival time',
        'Edit arrival time',
        'Move down',
        'Edit stop',
        'Delete stop',
      ]) {
        expect(find.text(absent), findsNothing, reason: absent);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Mark arrived stamps an arrival onto the stop', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final destination = Journey(
        id: 'trip-2',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );
      final destinationStop = destination.stops[1];
      // A flat trip: endpoints only, no arrivals yet. The key drawn on the
      // destination stop row is keyed off that stop's id.
      await pumpDetail(tester, destination);
      expect(destinationStop.role, JourneyStopRole.destination);

      await tester.ensureVisible(
        find.byKey(ValueKey('stop-arrive-${destinationStop.id}')),
      );
      // The write happens in runAsync: Hive's file IO cannot complete in the
      // fake-async zone, and the provider notifies only after it lands.
      await tester.runAsync(() async {
        await tester.tap(
          find.byKey(ValueKey('stop-arrive-${destinationStop.id}')),
        );
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The arrival landed, and the destination is where the app offers to
      // finish. The prompt is the question and the two actions, with no
      // explanatory sentence beside it.
      expect(find.text('Complete this journey?'), findsOneWidget);
      expect(find.textContaining('You reached'), findsNothing);
      expect(
        find.byKey(const ValueKey('journey-confirm-not-yet')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-confirm-complete')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('journey-confirm-not-yet')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.textContaining('Arrived'), findsWidgets);
      expect(find.byType(Dialog), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Mark arrived belongs to the next stop, and to it alone', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Kathmandu to Junction → Pokhara: the origin arrived, the junction did
      // not, so the junction is NEXT. Pokhara is behind it in the queue and
      // gets no button until its turn comes.
      final trip2 = Journey(
        id: 'trip-3',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
        stops: [
          JourneyStop(
            journeyId: 'trip-3',
            role: JourneyStopRole.origin,
            name: 'Kathmandu',
            order: 0,
            arrivedAt: DateTime(2026, 10, 1, 9),
          ),
          JourneyStop(
            journeyId: 'trip-3',
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            order: 1,
          ),
          JourneyStop(
            journeyId: 'trip-3',
            role: JourneyStopRole.destination,
            name: 'Pokhara',
            order: 2,
          ),
        ],
      );

      await pumpDetail(tester, trip2);

      final junctionStop = trip2.sortedStops[1];
      final destinationStop = trip2.sortedStops[2];

      // The inline action sits ONLY on the next stop.
      expect(
        find.byKey(ValueKey('stop-arrive-${junctionStop.id}')),
        findsOneWidget,
      );
      expect(
        find.byKey(ValueKey('stop-arrive-${destinationStop.id}')),
        findsNothing,
        reason: 'Pokhara is not next; its turn comes after the junction',
      );
      // The next stop's name is emphasised in PRIMARY INK. It is a waypoint,
      // so it keeps the waypoint's 15/500 — only the route's endpoints carry
      // the destination's weight. "Next" must never read as a second
      // destination.
      final junctionStyle = tester
          .widget<Text>(find.text('Junction').first)
          .style!;
      final destinationStyle = tester
          .widget<Text>(find.text('Pokhara').first)
          .style!;
      expect(junctionStyle.fontWeight, FontWeight.w500);
      expect(junctionStyle.fontSize, 15);
      expect(destinationStyle.fontWeight, FontWeight.w600);
      expect(destinationStyle.fontSize, 16);

      final tokens = AppTokens.of(tester.element(find.text('Junction').first));
      expect(junctionStyle.color, tokens.primary);
      expect(destinationStyle.color, tokens.textPrimary);

      // The button is SECONDARY, not a loud primary, and it sits UNDER the
      // current stop's name rather than beside it.
      final arrive = find.byKey(ValueKey('stop-arrive-${junctionStop.id}'));
      expect(tester.widget<AppButton>(arrive).level, AppButtonLevel.secondary);
      expect(
        tester.getRect(arrive).top,
        greaterThanOrEqualTo(
          tester.getRect(find.text('Junction').first).bottom,
        ),
      );

      // Adjacent segments meet at the next stop, with progress shown in color.
      final reached = tester.widget<ColoredBox>(
        find.byKey(ValueKey('route-below-${trip2.sortedStops.first.id}')),
      );
      final ahead = tester.widget<ColoredBox>(
        find.byKey(ValueKey('route-below-${junctionStop.id}')),
      );
      expect(reached.color, tokens.primary);
      expect(ahead.color, isNot(tokens.primary));

      BoxDecoration nodeOf(JourneyStop stop) =>
          tester
                  .widget<Container>(
                    find.byKey(ValueKey('route-node-${stop.id}')),
                  )
                  .decoration!
              as BoxDecoration;
      expect(nodeOf(junctionStop).color, tokens.primary);
      expect(
        tester.getSize(find.byKey(ValueKey('route-node-${junctionStop.id}'))),
        const Size(8, 8),
      );
      expect(nodeOf(destinationStop).color, tokens.primary);
      expect(
        tester.getSize(
          find.byKey(ValueKey('route-node-${destinationStop.id}')),
        ),
        const Size(12, 12),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the rail draws ONE node per stop, on that stop\'s own line', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = Journey(
        id: 'trip-nodes',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
        stops: [
          JourneyStop(
            journeyId: 'trip-nodes',
            role: JourneyStopRole.origin,
            name: 'Kathmandu',
            order: 0,
            arrivedAt: DateTime(2026, 10, 1, 9),
          ),
          JourneyStop(
            journeyId: 'trip-nodes',
            role: JourneyStopRole.destination,
            name: 'Pokhara',
            order: 1,
          ),
        ],
      );

      await pumpDetail(tester, trip);

      final route = find.byKey(const ValueKey('route-timeline'));
      final nodes = find.descendant(
        of: route,
        matching: find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith('route-node-');
        }),
      );
      // EXACTLY ONE NODE PER STOP. The detached filled dot below Mark arrived
      // was the row's node vertically centred in a row stretched by the
      // button, so it read as a third, unattached stop.
      expect(nodes, findsNWidgets(trip.sortedStops.length));

      for (final stop in trip.sortedStops) {
        final node = find.byKey(ValueKey('route-node-${stop.id}'));
        expect(node, findsOneWidget);
        final nodeRect = tester.getRect(node);

        // The node is on the stop's OWN line: its centre matches the centre of
        // the stop's name in the route, not the centre of the whole row.
        final routeNameRects =
            find
                .descendant(of: route, matching: find.text(stop.name))
                .evaluate()
                .map((element) {
                  final render = element.renderObject! as RenderBox;
                  final offset = render.localToGlobal(Offset.zero);
                  return Rect.fromLTWH(
                    offset.dx,
                    offset.dy,
                    render.size.width,
                    render.size.height,
                  );
                })
                .where((rect) => rect.center.dx > nodeRect.center.dx)
                .toList()
              ..sort((a, b) => a.top.compareTo(b.top));
        expect(
          routeNameRects,
          isNotEmpty,
          reason: '${stop.name} has no rendered name on the route',
        );
        expect(
          (routeNameRects.first.center.dy - nodeRect.center.dy).abs(),
          lessThanOrEqualTo(3),
          reason:
              'the ${stop.name} node must sit on that stop\'s line, not drift '
              'down the row',
        );
      }

      // The current stop's node is ABOVE its button: Mark arrived belongs
      // under the row, not between two nodes.
      final destination = trip.sortedStops.last;
      final arrive = find.byKey(ValueKey('stop-arrive-${destination.id}'));
      expect(arrive, findsOneWidget);
      expect(
        tester
            .getRect(find.byKey(ValueKey('route-node-${destination.id}')))
            .bottom,
        lessThanOrEqualTo(tester.getRect(arrive).top),
        reason: 'the node is detached below the button',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the line starts at the origin, ends at the destination, and '
        'rows are 56dp tall', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await pumpDetail(tester, trip);

      final route = find.byKey(const ValueKey('route-timeline'));
      final stops = trip.sortedStops;
      for (var i = 0; i < stops.length; i++) {
        final above = find.byKey(ValueKey('route-above-${stops[i].id}'));
        final below = find.byKey(ValueKey('route-below-${stops[i].id}'));
        expect(above, i == 0 ? findsNothing : findsOneWidget);
        expect(below, i == stops.length - 1 ? findsNothing : findsOneWidget);
        if (i > 0) {
          final prior = find.byKey(ValueKey('route-below-${stops[i - 1].id}'));
          expect(tester.getBottomLeft(prior), tester.getTopLeft(above));
          expect(tester.getSize(above).width, 2);
        }
      }

      // Every row clears the 56dp minimum, and the node sits on the first
      // text line rather than the row's centre.
      for (final stop in trip.sortedStops) {
        final node = find.byKey(ValueKey('route-node-${stop.id}'));
        final row = tester.getSize(
          find.ancestor(of: node, matching: find.byType(IntrinsicHeight)).first,
        );
        expect(row.height, greaterThanOrEqualTo(56));
        final name = tester.getRect(
          find.descendant(of: route, matching: find.text(stop.name)).first,
        );
        final nodeRect = tester.getRect(node);
        expect(
          nodeRect.center.dy,
          inInclusiveRange(name.top, name.bottom),
          reason: '${stop.name} node is not on its first text line',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 360 with 1.3x text every node stays on its own line', (
      tester,
    ) async {
      // The state the shipped capture shows: a fresh two-stop trip, nothing
      // arrived, so the destination carries Mark arrived. The rail must still
      // draw exactly one node per stop — the node on the name row, never a
      // second one under the button. Text scaling is the axis that grew the
      // rows enough for a centred node to drift into the button's band.
      usePhoneLayout(tester, const Size(360, 800));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final trip = Journey(
        id: 'trip-nodes-360',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 11, 18, 6, 44),
      );
      await pumpDetail(tester, trip);

      final route = find.byKey(const ValueKey('route-timeline'));
      final stops = trip.sortedStops;
      expect(stops, hasLength(2), reason: 'two stops, no empty third stop');

      final nodes = find.descendant(
        of: route,
        matching: find.byWidgetPredicate((widget) {
          final key = widget.key;
          return key is ValueKey<String> && key.value.startsWith('route-node-');
        }),
      );
      expect(
        nodes,
        findsNWidgets(stops.length),
        reason: 'one node per stop, and no node without a stop',
      );

      final destination = stops.last;
      final arrive = find.byKey(ValueKey('stop-arrive-${destination.id}'));
      expect(arrive, findsOneWidget);
      final arriveTop = tester.getRect(arrive).top;

      for (final stop in stops) {
        final node = find.byKey(ValueKey('route-node-${stop.id}'));
        final nodeRect = tester.getRect(node);
        final nameRect = tester.getRect(
          find.descendant(of: route, matching: find.text(stop.name)).first,
        );
        expect(
          nodeRect.center.dy,
          inInclusiveRange(nameRect.top, nameRect.bottom),
          reason:
              'the ${stop.name} node centre is at ${nodeRect.center.dy}, '
              'outside its name band ${nameRect.top}-${nameRect.bottom}',
        );
        expect(
          nodeRect.bottom,
          lessThanOrEqualTo(arriveTop),
          reason: 'no node may sit under Mark arrived; ${stop.name} does',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty Pack is one line in Details with one offer', (
      tester,
    ) async {
      // The Pack used to be a fact line above the route with a leader and a
      // button. It is a Details row now, and its one action opens the same
      // sheet the linked pack's row does.
      usePhoneLayout(tester, const Size(360, 800));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final trip = Journey(
        id: 'trip-pack',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 11, 18, 6, 44),
      );
      await pumpDetail(tester, trip);
      await openDetails(tester);

      final label = find.text('Pack');
      final action = find.byKey(const ValueKey('journey-link-pack'));
      expect(label, findsOneWidget, reason: 'the row must name itself');
      expect(action, findsOneWidget);

      final labelRect = tester.getRect(label);
      final actionRect = tester.getRect(action);
      expect(
        labelRect.right,
        lessThan(actionRect.left),
        reason: 'the label comes first',
      );
      final pageRect = tester.getRect(find.byType(Scaffold).first);
      expect(
        actionRect.right,
        closeTo(pageRect.right - AppSpacing.md, 1),
        reason: 'an empty row puts its action on the shared right edge',
      );
      final actionLabel = tester.renderObject<RenderParagraph>(
        find.descendant(of: action, matching: find.text('Link a pack')),
      );
      expect(actionLabel.didExceedMaxLines, isFalse);

      // The FAB floats over the lower page; scroll the row clear before tapping.
      await tester.ensureVisible(action);
      await tester.pump();

      // The one door: the Pack sheet, with both choices.
      await tester.tap(action);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('link-existing-pack')), findsOneWidget);
      expect(find.byKey(const ValueKey('pack-for-this-trip')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the journey log', () {
    testWidgets('the feed is the trip, retold', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip(
        logNotes: [
          JourneyLogNote(
            journeyId: 'trip-1',
            text: 'Bought snacks',
            createdAt: DateTime(2026, 10, 1, 13),
          ),
        ],
      );

      await pumpDetail(tester, trip, transactions: [expenseFor(trip)]);
      await openLog(tester);

      expect(find.text('Trip started'), findsOneWidget);
      expect(find.text('Arrived at Junction'), findsWidgets);
      expect(find.text('Bought snacks'), findsOneWidget);
      // Scoped to the log: the pre-existing "Journey spending" list above it
      // also names the expense, and that list is a different surface.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.text('Roadside thali'),
        ),
        findsOneWidget,
      );
      // The log's meta reads in words; the arrow belongs to the route glyph.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.textContaining('→'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-log')),
          matching: find.text('Kathmandu to Pokhara'),
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a note can be added from the screen', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final routed = routedTrip();
      // Running, not finished: a completed trip is a record and offers no
      // "Add note".
      final trip = Journey(
        id: routed.id,
        origin: routed.origin,
        destination: routed.destination,
        startTime: routed.startTime,
        stops: routed.sortedStops,
      );

      await pumpDetail(tester, trip);
      await openDetails(tester);

      await tester.ensureVisible(
        find.byKey(const ValueKey('journey-note-add')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('journey-note-add')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(
        find.byKey(const ValueKey('journey-note-text')),
        'Poured tea at the pass',
      );
      // Hive write behind the button: runAsync, then settle (see
      // shared_trip_ui_test.dart).
      // The row's own action also reads "Add note": the dialog's button is
      // the FilledButton, and that is the one that writes.
      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(FilledButton, 'Add note'));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The note is a log entry; the log is its screen. Details only counts
      // it, so the assertion follows the note to where it now lives.
      expect(find.text('Poured tea at the pass'), findsNothing);
      await openLog(tester);
      expect(find.text('Poured tea at the pass'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the journey spending rows', () {
    testWidgets('a recent expense row signs itself minus, never plus', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await pumpDetail(tester, trip, transactions: [expenseFor(trip)]);

      // THE ROW ON THIS SCREEN — the "Journey spending" list on the trip —
      // not the total log's figure and not the dashboard's Spent tile, which
      // both print the same money unsigned.
      final row = find.byKey(const ValueKey('journey-expense-leg-expense'));
      expect(
        row,
        findsOneWidget,
        reason: "the trip's expense is not listed on the trip",
      );
      // The shared row, not a one-off: the 34dp category tile and the
      // title/meta column are the same ones Transactions and Overview draw.
      expect(row.evaluate().single.widget, isA<TransactionRow>());
      final tile = find
          .ancestor(
            of: find.descendant(
              of: row,
              matching: find.byIcon(Icons.restaurant_rounded),
            ),
            matching: find.byType(Container),
          )
          .first;
      expect(tester.getSize(tile), const Size(34, 34));
      expect(
        find.descendant(of: row, matching: find.text('Roadside thali')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('-Rs. 400.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.text('+Rs. 400.00')),
        findsNothing,
        reason: 'an expense is an outflow; the row may not sign it plus',
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('+Rs.')),
        findsNothing,
        reason: 'no plus-signed amount anywhere in the expense row',
      );
      // And the COLOUR says the same thing: expenses are expense through
      // AmountTone.negative, not the near-white primary ink.
      final amount = tester.widget<AmountText>(
        find.descendant(of: row, matching: find.byType(AmountText)),
      );
      expect(amount.tone, AmountTone.negative);
      final text = tester.widget<Text>(
        find.descendant(of: row, matching: find.text('-Rs. 400.00')),
      );
      expect(text.style!.color, AppTokens.of(tester.element(row)).expense);
      expect(tester.takeException(), isNull);
    });
  });

  group('assigning an expense to a leg', () {
    testWidgets('the picker offers legs and the total log moves', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final routed = routedTrip();
      // The circle is on a RUNNING journey; a finished trip is a record.
      final trip = Journey(
        id: routed.id,
        origin: routed.origin,
        destination: routed.destination,
        startTime: routed.startTime,
        stops: routed.sortedStops,
      );

      await pumpDetail(tester, trip);

      // The journey's circle is the way in; it opens the same form the rest
      // of the app does, already on this trip.
      await tester.tap(find.byKey(const ValueKey('journey-add-expense')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // The sheet opens on the Expense / Income chooser first.
      await tester.tap(find.text('Expense'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Amount + a description, so the row is real.
      await tester.enterText(find.byType(TextFormField).first, '300');
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Description (optional)').first,
        'Local bus',
      );

      // A journey is already attached (from the trip's chips), so the leg
      // picker is on the form. The list of legs is readable and the user
      // CHOOSES — nothing writes until they do.
      await tester.ensureVisible(
        find.byKey(const ValueKey('assign-leg-picker')),
      );
      await tester.tap(find.byKey(const ValueKey('assign-leg-picker')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // The menu overlay writes its entry last, after the labels already on
      // the screen behind the sheet.
      await tester.tap(find.text('Kathmandu to Junction').last);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Tap INSIDE runAsync for this save: the write goes through Hive, and a
      // write started in the fake zone parks its background flush where the
      // NEXT test's read waits on it forever. Starting it in the real zone is
      // what lets the box settle before this test ends.
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Back on the detail screen, the leg picked up its expense — in the
      // ONE money list, as the trip's spending row. The total-log block that
      // printed the same figure a second time at the bottom is gone.
      expect(find.widgetWithText(TransactionRow, 'Local bus'), findsOneWidget);
      expect(find.byKey(const ValueKey('total-log')), findsNothing);
      expect(find.text('1 expense'), findsNothing);
      expect(tester.takeException(), isNull);

      // Let Hive finish the background flush before the next test reads the
      // same box. A widget test's fake clock does not move that work; without
      // this, the NEXT test's read waits on a write this one started.
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(seconds: 2));
      });
    });

    testWidgets('the spending row opens its expense', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await pumpDetail(tester, trip, transactions: [expenseFor(trip)]);

      // THE SPENDING LIST is now the trip's one money surface, so its row is
      // the door into an expense. DRAGGED on screen first: a tap only lands
      // on what the hit test can see, and the row sits below the route.
      final row = find.byKey(const ValueKey('journey-expense-leg-expense'));
      await dragOnScreen(tester, row);

      final rect = tester.getRect(row);
      final viewport =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(
        rect.bottom,
        lessThanOrEqualTo(viewport),
        reason: 'the spending row must be on screen for the tap to land',
      );

      await tester.tap(row);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // THE DESTINATION, not the detail screen behind it.
      expect(
        find.byType(ExpenseDetailScreen),
        findsOneWidget,
        reason: 'tapping the spending row did not open the expense',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the expense says which leg it rode', () {
    testWidgets('an expense on a leg carries its leg row', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final trip = routedTrip();

      await tester.runAsync(() async {
        await StorageService().addJourney(trip);
      });
      final journeyProvider = JourneyProvider();
      await tester.runAsync(journeyProvider.loadJourneys);
      addTearDown(journeyProvider.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(
              value: journeyProvider,
            ),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => SettingsProvider()),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            home: ExpenseDetailScreen(expense: expenseFor(trip)),
          ),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Journey'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      // The trip value names both ends; the stop value stays the leg.
      expect(find.text('Kathmandu to Pokhara'), findsWidgets);
      expect(find.text('Kathmandu to Junction'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });
}
