import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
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

/// A location provider whose one-shot capture never touches the plugin.
class _FixedLocationProvider extends LocationProvider {
  _FixedLocationProvider(this.fix);

  Position? fix;

  @override
  Position? get currentPosition => fix;
  @override
  LocationStatus get status =>
      fix == null ? LocationStatus.noFix : LocationStatus.ready;

  @override
  String? get error => fix == null ? 'Could not get a GPS fix in time.' : null;

  @override
  Future<void> updateCurrentPosition() async {
    notifyListeners();
  }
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

  final arrived = DateTime(2026, 10, 1, 12, 30);
  final departed = arrived.add(const Duration(minutes: 35));
  final logged = DateTime(2026, 10, 1, 13, 10);

  Journey trip() {
    final journey = Journey(
      id: 'trip-details',
      origin: 'Kathmandu',
      destination: 'Pokhara',
      startTime: DateTime(2026, 10, 1, 8),
    );
    return journey.copyWith(
      stops: [
        journey.stops[0].copyWith(arrivedAt: DateTime(2026, 10, 1, 8)),
        JourneyStop(
          id: 'stop-junction',
          journeyId: journey.id,
          role: JourneyStopRole.waypoint,
          name: 'Junction',
          notes: 'Tea and momo',
          order: 1,
          arrivedAt: arrived,
          departedAt: departed,
          loggedAt: logged,
          latitude: 27.7172,
          longitude: 85.324,
        ),
        journey.stops[1].copyWith(arrivedAt: DateTime(2026, 10, 1, 18)),
      ],
    );
  }

  Journey completedTrip({String note = 'Tea and momo'}) {
    final base = trip();
    return base.copyWith(
      completed: true,
      endTime: DateTime(2026, 10, 1, 18),
      stops: [
        for (final stop in base.stops)
          stop.id == 'stop-junction' ? stop.copyWith(notes: note) : stop,
      ],
    );
  }

  Future<JourneyProvider> pumpDetail(
    WidgetTester tester,
    Journey journey, {
    double textScale = 1.0,
    LocationProvider? locations,
  }) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    if (textScale != 1.0) {
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await tester.runAsync(() async {
      await StorageService().addJourney(journey);
    });

    final journeys = JourneyProvider();
    await tester.runAsync(journeys.loadJourneys);
    final transactions = TransactionProvider();
    await tester.runAsync(transactions.initialize);
    final locationProvider = locations ?? LocationProvider();
    if (locations == null) {
      await tester.runAsync(locationProvider.initialize);
    }
    final settings = (await tester.runAsync(() async {
      final provider = SettingsProvider();
      await provider.load();
      return provider;
    }))!;
    addTearDown(() {
      journeys.dispose();
      transactions.dispose();
      locationProvider.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactions,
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
    return journeys;
  }

  Future<void> settle(WidgetTester tester, {int frames = 8}) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openStopMenu(WidgetTester tester, String stopId) async {
    final menu = find.byKey(ValueKey('stop-menu-$stopId'));
    await tester.ensureVisible(menu);
    await settle(tester, frames: 2);
    await tester.tap(menu);
    await settle(tester, frames: 6);
  }

  Future<void> openDetails(WidgetTester tester) async {
    await openStopMenu(tester, 'stop-junction');
    await tester.tap(find.text('Stop details'));
    await settle(tester, frames: 8);
  }

  Finder inDetails(Finder finder) => find.descendant(
    of: find.byKey(const ValueKey('stop-details-sheet')),
    matching: finder,
  );

  JourneyStop savedWaypoint(JourneyProvider provider) => provider
      .getJourneyById('trip-details')!
      .sortedStops
      .firstWhere((stop) => stop.id == 'stop-junction');

  Future<void> settleAfterWrite(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the details sheet shows the full stop record', (tester) async {
    await pumpDetail(tester, trip());
    await openDetails(tester);

    expect(find.byKey(const ValueKey('stop-details-sheet')), findsOneWidget);
    expect(inDetails(find.text('Junction')), findsWidgets);
    expect(inDetails(find.text('Waypoint')), findsOneWidget);
    expect(inDetails(find.text(AppFormat.dateTime(logged))), findsOneWidget);
    expect(inDetails(find.text(AppFormat.dateTime(arrived))), findsOneWidget);
    expect(inDetails(find.text(AppFormat.dateTime(departed))), findsOneWidget);
    expect(inDetails(find.text('35 min')), findsOneWidget);
    expect(inDetails(find.text('27.71720, 85.32400')), findsOneWidget);
    expect(inDetails(find.text('Tea and momo')), findsOneWidget);
    expect(inDetails(find.text('Not recorded')), findsNothing);
    // The sheet is a record, not a delete form.
    expect(inDetails(find.text('Delete stop')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Set location from the sheet updates the stop', (tester) async {
    final journeys = await pumpDetail(tester, trip());
    await openDetails(tester);

    await tester.tap(find.byKey(const ValueKey('stop-details-location')));
    await settle(tester, frames: 6);
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Edit location'),
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.byKey(const ValueKey('stop-location-lat')),
      '27.70000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stop-location-lng')),
      '85.40000',
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('stop-location-save')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await settle(tester, frames: 8);

    expect(find.byType(AlertDialog), findsNothing);
    expect(inDetails(find.text('27.70000, 85.40000')), findsOneWidget);
    final saved = journeys
        .getJourneyById('trip-details')!
        .sortedStops
        .firstWhere((stop) => stop.id == 'stop-junction');
    expect(saved.latitude, 27.7);
    expect(saved.longitude, 85.4);
    // The log is untouched by a location edit.
    expect(saved.arrivedAt, arrived);
    expect(saved.departedAt, departed);
    expect(saved.loggedAt, logged);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Use current location fills both fields from one fix', (
    tester,
  ) async {
    final locations = _FixedLocationProvider(
      Position(
        latitude: 27.71,
        longitude: 85.33,
        timestamp: DateTime(2026, 10, 1, 12, 40),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      ),
    );
    await pumpDetail(tester, trip(), locations: locations);
    await openDetails(tester);

    await tester.tap(find.byKey(const ValueKey('stop-details-location')));
    await settle(tester, frames: 6);
    await tester.tap(find.byKey(const ValueKey('stop-location-use-current')));
    await settle(tester, frames: 4);

    final latitude = tester.widget<TextField>(
      find.byKey(const ValueKey('stop-location-lat')),
    );
    final longitude = tester.widget<TextField>(
      find.byKey(const ValueKey('stop-location-lng')),
    );
    expect(latitude.controller!.text, '27.71000');
    expect(longitude.controller!.text, '85.33000');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed fix keeps the editor open with a clear message', (
    tester,
  ) async {
    await pumpDetail(tester, trip(), locations: _FixedLocationProvider(null));
    await openDetails(tester);

    await tester.tap(find.byKey(const ValueKey('stop-details-location')));
    await settle(tester, frames: 6);
    await tester.tap(find.byKey(const ValueKey('stop-location-use-current')));
    await settle(tester, frames: 4);

    expect(find.byKey(const ValueKey('stop-location-error')), findsOneWidget);
    expect(find.text('Could not get a GPS fix in time.'), findsOneWidget);
    // Still open: the user can type a point or try the fix again.
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-location-save')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a non-finite latitude is refused and the stop is unchanged', (
    tester,
  ) async {
    final journeys = await pumpDetail(tester, trip());
    final before = savedWaypoint(journeys);

    await openDetails(tester);
    await tester.tap(find.byKey(const ValueKey('stop-details-location')));
    await settle(tester, frames: 6);

    await tester.enterText(
      find.byKey(const ValueKey('stop-location-lat')),
      'NaN',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stop-location-lng')),
      '85.3',
    );
    await tester.tap(find.byKey(const ValueKey('stop-location-save')));
    await settle(tester, frames: 4);

    expect(find.byKey(const ValueKey('stop-location-error')), findsOneWidget);
    expect(
      find.text('Latitude must be a number between -90 and 90.'),
      findsOneWidget,
    );
    // Still open so the user can correct it.
    expect(find.byKey(const ValueKey('stop-location-save')), findsOneWidget);

    final after = savedWaypoint(journeys);
    expect(after.latitude, before.latitude);
    expect(after.longitude, before.longitude);
    expect(after.loggedAt, before.loggedAt);
    expect(after.arrivedAt, before.arrivedAt);
    expect(after.departedAt, before.departedAt);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the edit-stop dialog opens the same prefilled editor', (
    tester,
  ) async {
    await pumpDetail(tester, trip());
    await openStopMenu(tester, 'stop-junction');
    await tester.tap(find.text('Edit stop'));
    await settle(tester, frames: 6);

    final locationRow = find.byKey(const ValueKey('edit-stop-location'));
    await tester.ensureVisible(locationRow);
    await settle(tester, frames: 2);
    await tester.tap(locationRow);
    await settle(tester, frames: 6);

    expect(find.text('Edit location'), findsOneWidget);
    final latitude = tester.widget<TextField>(
      find.byKey(const ValueKey('stop-location-lat')),
    );
    final longitude = tester.widget<TextField>(
      find.byKey(const ValueKey('stop-location-lng')),
    );
    expect(latitude.controller!.text, '27.71720');
    expect(longitude.controller!.text, '85.32400');

    await tester.tap(find.byKey(const ValueKey('stop-location-cancel')));
    await settle(tester, frames: 4);
    await tester.tap(find.text('Cancel'));
    await settle(tester, frames: 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a completed trip still opens its stops and metadata menu', (
    tester,
  ) async {
    await pumpDetail(tester, completedTrip());

    await openStopMenu(tester, 'stop-junction');
    expect(find.text('Stop details'), findsOneWidget);
    expect(find.text('Edit location'), findsOneWidget);
    expect(find.text('Edit note'), findsOneWidget);
    // Structural edits are gone on a filed route.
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

    await tester.tap(find.text('Stop details'));
    await settle(tester, frames: 8);

    expect(find.byKey(const ValueKey('stop-details-sheet')), findsOneWidget);
    expect(inDetails(find.text('Waypoint')), findsOneWidget);
    expect(inDetails(find.text('35 min')), findsOneWidget);
    expect(inDetails(find.text('27.71720, 85.32400')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('setting coordinates on a completed trip keeps the record', (
    tester,
  ) async {
    final journeys = await pumpDetail(tester, completedTrip());
    final beforeJourney = journeys.getJourneyById('trip-details')!;
    final before = savedWaypoint(journeys);

    await openStopMenu(tester, 'stop-junction');
    await tester.tap(find.text('Edit location'));
    await settle(tester, frames: 6);

    await tester.enterText(
      find.byKey(const ValueKey('stop-location-lat')),
      '27.69000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('stop-location-lng')),
      '85.31000',
    );
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('stop-location-save')));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await settleAfterWrite(tester);

    final afterJourney = journeys.getJourneyById('trip-details')!;
    final after = savedWaypoint(journeys);
    expect(after.latitude, 27.69);
    expect(after.longitude, 85.31);
    // Metadata only: the log, the route and the completion are untouched.
    expect(after.loggedAt, before.loggedAt);
    expect(after.arrivedAt, before.arrivedAt);
    expect(after.departedAt, before.departedAt);
    expect(after.atStop, before.atStop);
    expect(after.order, before.order);
    expect(
      afterJourney.sortedStops.map((stop) => stop.id).toList(),
      beforeJourney.sortedStops.map((stop) => stop.id).toList(),
    );
    expect(afterJourney.completed, isTrue);
    expect(afterJourney.endTime, beforeJourney.endTime);
    expect(tester.takeException(), isNull);
  });

  testWidgets('adding a note on a completed trip keeps the record', (
    tester,
  ) async {
    final journeys = await pumpDetail(tester, completedTrip(note: ''));
    final beforeJourney = journeys.getJourneyById('trip-details')!;
    final before = savedWaypoint(journeys);

    await openStopMenu(tester, 'stop-junction');
    expect(find.text('Add note'), findsOneWidget);
    await tester.tap(find.text('Add note'));
    await settle(tester, frames: 6);

    await tester.enterText(
      find.byKey(const ValueKey('stop-note-field')),
      'The bus was late',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Save note'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await settleAfterWrite(tester);

    final afterJourney = journeys.getJourneyById('trip-details')!;
    final after = savedWaypoint(journeys);
    expect(after.notes, 'The bus was late');
    expect(after.loggedAt, before.loggedAt);
    expect(after.arrivedAt, before.arrivedAt);
    expect(after.departedAt, before.departedAt);
    expect(after.atStop, before.atStop);
    expect(
      afterJourney.sortedStops.map((stop) => stop.id).toList(),
      beforeJourney.sortedStops.map((stop) => stop.id).toList(),
    );
    expect(afterJourney.completed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the details sheet fits a 412dp phone at 1.6x text', (
    tester,
  ) async {
    final longTrip = trip();
    final longNoteTrip = longTrip.copyWith(
      stops: [
        for (final stop in longTrip.stops)
          stop.id == 'stop-junction'
              ? stop.copyWith(
                  notes:
                      'Tea, momo and a long wait while the road was repaired '
                      'after the landslide; we sat by the window until the '
                      'bus was allowed through.',
                )
              : stop,
      ],
    );

    await pumpDetail(tester, longNoteTrip, textScale: 1.6);
    await openDetails(tester);

    expect(find.byKey(const ValueKey('stop-details-sheet')), findsOneWidget);
    expect(inDetails(find.text('Coordinates')), findsOneWidget);
    expect(find.byKey(const ValueKey('stop-details-close')), findsOneWidget);

    // The sheet scrolls rather than clipping the last action off the screen.
    await tester.drag(
      find.byKey(const ValueKey('stop-details-sheet')),
      const Offset(0, -240),
    );
    await settle(tester, frames: 4);
    expect(tester.takeException(), isNull);
  });
}
