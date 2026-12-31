import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/commute_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Position _fix() => Position(
  latitude: 27.7172,
  longitude: 85.3240,
  timestamp: DateTime(2026, 12, 12, 8, 58),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// A location provider whose one-shot capture never touches the plugin.
class _FixedLocationProvider extends LocationProvider {
  _FixedLocationProvider(this.fix);

  Position? fix;
  int requests = 0;
  bool failed = false;
  Completer<void>? pending;

  @override
  Position? get currentPosition => fix;

  @override
  LocationStatus get status =>
      fix == null || failed ? LocationStatus.noFix : LocationStatus.ready;

  @override
  String? get error => fix == null ? 'Could not get a GPS fix in time.' : null;

  @override
  Future<void> updateCurrentPosition() async {
    requests++;
    await pending?.future;
    notifyListeners();
  }
}

/// A track provider driven by one fake broadcast feed.
class _FakeTracks {
  _FakeTracks() {
    provider = JourneyTrackProvider(
      positionStreamFactory: (_) => controller.stream,
      serviceEnabledCheck: () async => true,
      permissionCheck: () async => LocationPermission.always,
    );
  }

  final StreamController<Position> controller =
      StreamController<Position>.broadcast();
  late final JourneyTrackProvider provider;

  Future<void> dispose() async {
    provider.dispose();
    await controller.close();
  }
}

const _tripId = 'trip-dwell';

Journey _trip({
  DateTime? waypointArrived,
  DateTime? waypointDeparted,
  DateTime? destinationArrived,
  DateTime? loggedAt,
  bool atStop = false,
}) {
  final journey = Journey(
    id: _tripId,
    origin: 'Home',
    destination: 'Pokhara',
    startTime: DateTime(2026, 12, 11, 8),
  );
  return journey.copyWith(
    stops: [
      journey.stops[0].copyWith(arrivedAt: DateTime(2026, 12, 11, 8)),
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
        arrivedAt: waypointArrived,
        departedAt: waypointDeparted,
        loggedAt: loggedAt,
        atStop: atStop,
      ),
      journey.stops[1].copyWith(arrivedAt: destinationArrived),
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

  Future<({JourneyProvider journeys, JourneyTrackProvider tracks})> pumpDetail(
    WidgetTester tester,
    Journey journey, {
    LocationProvider? locations,
    _FakeTracks? fakeTracks,
    List<Journey> history = const [],
    bool largeText = false,
  }) async {
    usePhoneLayout(
      tester,
      largeText ? TestViewports.phoneSmall : TestViewports.phonePortrait,
    );
    if (largeText) {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    }
    await tester.runAsync(() async {
      await StorageService().addJourney(journey);
      for (final entry in history) {
        await StorageService().addJourney(entry);
      }
    });

    final journeys = JourneyProvider();
    await tester.runAsync(journeys.loadJourneys);
    final transactionProvider = TransactionProvider();
    await tester.runAsync(transactionProvider.initialize);
    final locationProvider = locations ?? LocationProvider();
    if (locations == null) {
      await tester.runAsync(locationProvider.initialize);
    }
    final settings = (await tester.runAsync(() async {
      final s = SettingsProvider();
      await s.load();
      if (journey.commute != null) await s.setRecordTripPath(true);
      return s;
    }))!;
    final tracks = fakeTracks?.provider ?? JourneyTrackProvider();
    final commutes = journey.commute == null
        ? null
        : CommuteProvider(
            journeys: journeys,
            locations: locationProvider,
            tracks: tracks,
          );
    addTearDown(() {
      commutes?.dispose();
      journeys.dispose();
      transactionProvider.dispose();
      locationProvider.dispose();
      tracks.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactionProvider,
          ),
          ChangeNotifierProvider<LocationProvider>.value(
            value: locationProvider,
          ),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<JourneyTrackProvider>.value(value: tracks),
          if (commutes != null)
            ChangeNotifierProvider<CommuteProvider>.value(value: commutes),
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
    return (journeys: journeys, tracks: tracks);
  }

  Future<void> openAddStop(WidgetTester tester) async {
    await tester.ensureVisible(find.byKey(const ValueKey('add-stop')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('add-stop')));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets(
    'a restored pause with no saved waypoint can be resumed from the trip',
    (tester) async {
      final fake = _FakeTracks();
      addTearDown(fake.controller.close);
      final journey = _trip();
      final result = await pumpDetail(tester, journey, fakeTracks: fake);
      await tester.runAsync(() async {
        await result.tracks.sync(activeJourney: journey, enabled: true);
        await result.tracks.pauseForStop(
          journeyId: journey.id,
          stopId: 'legacy',
          at: journey.startTime.add(const Duration(minutes: 10)),
        );
      });
      await tester.pumpAndSettle();
      final action = find.byKey(const ValueKey('resume-legacy-stop'));
      await tester.ensureVisible(action);
      await tester.runAsync(() async {
        await tester.tap(action);
        await Future<void>.delayed(const Duration(milliseconds: 150));
      });
      await tester.pumpAndSettle();
      expect(result.tracks.isPaused, isFalse);
      expect(find.byKey(const ValueKey('resume-legacy-stop')), findsNothing);
    },
  );

  testWidgets('adding a stop while present captures one fix and pauses GPS', (
    tester,
  ) async {
    final fakeTracks = _FakeTracks();
    final locations = _FixedLocationProvider(_fix());
    final result = await pumpDetail(
      tester,
      _trip(),
      locations: locations,
      fakeTracks: fakeTracks,
    );

    await openAddStop(tester);
    expect(find.text('Are you here now?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('add-stop-at-yes')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('add-stop-name')),
      'Layover',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(locations.requests, 1);
    final saved = result.journeys
        .getJourneyById(_tripId)!
        .sortedStops
        .firstWhere((s) => s.name == 'Layover');
    expect(saved.arrivedAt, isNotNull);
    expect(saved.loggedAt, isNotNull);
    expect(saved.latitude, 27.7172);
    expect(saved.longitude, 85.3240);
    expect(result.tracks.isPaused, isTrue);
    expect(result.tracks.pausedStopId, saved.id);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'an active journey accepts a live stop after a destination stamp',
    (tester) async {
      final alreadyReached = DateTime(2026, 12, 11, 8, 30);
      final fakeTracks = _FakeTracks();
      final result = await pumpDetail(
        tester,
        _trip(destinationArrived: alreadyReached),
        locations: _FixedLocationProvider(_fix()),
        fakeTracks: fakeTracks,
      );
      await tester.runAsync(
        () => result.tracks.sync(
          activeJourney: result.journeys.activeJourney,
          enabled: true,
        ),
      );

      await openAddStop(tester);
      await tester.tap(find.byKey(const ValueKey('add-stop-at-yes')));
      await tester.pump();
      await tester.enterText(
        find.byKey(const ValueKey('add-stop-name')),
        'Detour',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Save stop'));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final journey = result.journeys.getJourneyById(_tripId)!;
      final detour = journey.sortedStops.firstWhere(
        (stop) => stop.name == 'Detour',
      );
      expect(journey.status, JourneyStatus.active);
      expect(journey.sortedStops.last.arrivedAt, alreadyReached);
      expect(detour.arrivedAt!.isAfter(alreadyReached), isTrue);
      expect(result.journeys.currentStopFor(_tripId)?.id, detour.id);
      expect(result.tracks.pausedStopId, detour.id);
      expect(journey.forgottenEndDestination, isNull);
      expect(
        find.byKey(const ValueKey('add-stop-arrival-error')),
        findsNothing,
      );
      final leave = find.byKey(const ValueKey('stop-start-moving'));
      await tester.ensureVisible(leave);
      await tester.runAsync(() async {
        await tester.tap(leave);
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(result.journeys.currentStopFor(_tripId), isNull);
      expect(result.tracks.isRecordingPath, isTrue);
      final departed = result.journeys.getJourneyById(_tripId)!;
      expect(
        departed.sortedStops
            .firstWhere((stop) => stop.id == detour.id)
            .departedAt,
        isNotNull,
      );
      expect(departed.forgottenEndDestination, isNull);
    },
  );

  testWidgets('adding a stop while not present saves no coordinates and '
      'does not pause', (tester) async {
    final fakeTracks = _FakeTracks();
    final locations = _FixedLocationProvider(_fix());
    final result = await pumpDetail(
      tester,
      _trip(),
      locations: locations,
      fakeTracks: fakeTracks,
    );

    await openAddStop(tester);
    await tester.tap(find.byKey(const ValueKey('add-stop-at-no')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('add-stop-name')),
      'Later',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final saved = result.journeys
        .getJourneyById(_tripId)!
        .sortedStops
        .firstWhere((s) => s.name == 'Later');
    expect(saved.arrivedAt, isNull);
    expect(saved.latitude, isNull);
    expect(saved.loggedAt, isNotNull);
    expect(saved.atStop, isFalse);
    expect(locations.requests, 0);
    expect(result.tracks.isPaused, isFalse);
  });

  testWidgets('cancel while finding a stop ignores the late fix', (
    tester,
  ) async {
    final locations = _FixedLocationProvider(_fix())
      ..pending = Completer<void>();
    final result = await pumpDetail(
      tester,
      _trip(),
      locations: locations,
      fakeTracks: _FakeTracks(),
    );
    await openAddStop(tester);
    await tester.tap(find.byKey(const ValueKey('add-stop-at-yes')));
    await tester.pump();
    await tester.tap(find.text('Save stop'));
    await tester.pump();
    expect(find.text('Enter a stop name.'), findsOneWidget);
    expect(locations.requests, 0);
    await tester.enterText(
      find.byKey(const ValueKey('add-stop-name')),
      'Late fix',
    );
    await tester.tap(find.text('Save stop'));
    await tester.pump();
    expect(find.text('Finding location…'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    locations.pending!.complete();
    await tester.pump(const Duration(milliseconds: 500));
    expect(
      result.journeys
          .getJourneyById(_tripId)!
          .stops
          .any((s) => s.name == 'Late fix'),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed fix is reported and can be saved without coordinates', (
    tester,
  ) async {
    final fakeTracks = _FakeTracks();
    // A map can retain its previous fix even when this request failed.
    final locations = _FixedLocationProvider(_fix())..failed = true;
    final result = await pumpDetail(
      tester,
      _trip(),
      locations: locations,
      fakeTracks: fakeTracks,
    );

    await openAddStop(tester);
    await tester.tap(find.byKey(const ValueKey('add-stop-at-yes')));
    await tester.pump();
    await tester.enterText(
      find.byKey(const ValueKey('add-stop-name')),
      'No fix stop',
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('Save stop'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Could not get your location'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Save without location'));
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final saved = result.journeys
        .getJourneyById(_tripId)!
        .sortedStops
        .firstWhere((s) => s.name == 'No fix stop');
    expect(saved.arrivedAt, isNotNull);
    expect(saved.latitude, isNull);
    expect(saved.loggedAt, isNotNull);
    expect(
      saved.atStop,
      isTrue,
      reason: '"I am here" without a fix is still a live arrival',
    );
    expect(result.tracks.isPaused, isTrue);
    expect(result.tracks.pausedStopId, saved.id);
  });

  testWidgets('manual Mark arrived pauses coordinate capture', (tester) async {
    final fakeTracks = _FakeTracks();
    final result = await pumpDetail(tester, _trip(), fakeTracks: fakeTracks);
    await tester.runAsync(() async {
      await result.tracks.sync(
        activeJourney: result.journeys.activeJourney,
        enabled: true,
      );
    });
    expect(result.tracks.isRecordingPath, isTrue);

    final next = find.text('Mark arrived');
    expect(next, findsOneWidget);
    await tester.ensureVisible(next);
    await tester.pump();
    await tester.runAsync(() async {
      await tester.tap(next);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final saved = result.journeys
        .getJourneyById(_tripId)!
        .sortedStops
        .firstWhere((s) => s.role == JourneyStopRole.waypoint);
    expect(saved.arrivedAt, isNotNull);
    expect(result.journeys.currentStopFor(_tripId)?.id, saved.id);
    expect(
      find.byKey(const ValueKey('journey-at-stop-banner')),
      findsOneWidget,
    );
    expect(result.tracks.isPaused, isTrue);
    expect(result.tracks.pausedStopId, saved.id);
    expect(result.tracks.isRecordingPath, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the active commute prioritizes live actions and keeps expenses reachable at large text',
    (tester) async {
      const commute = CommuteJourney(
        routeId: 'route',
        mode: CommuteRecordingMode.full,
      );
      final base = _trip();
      final trip = base.copyWith(commute: commute);
      final history = [
        for (var day = 1; day <= 3; day++)
          Journey(
            origin: 'Home',
            destination: 'Pokhara',
            startTime: base.startTime.subtract(Duration(days: day)),
            endTime: base.startTime
                .subtract(Duration(days: day))
                .add(const Duration(minutes: 24)),
            completed: true,
            commute: commute,
          ),
      ];
      final result = await pumpDetail(
        tester,
        trip,
        fakeTracks: _FakeTracks(),
        history: history,
        largeText: true,
      );
      await tester.runAsync(
        () => result.tracks.sync(
          activeJourney: result.journeys.activeJourney,
          enabled: true,
        ),
      );
      await tester.pump();

      final arrival = find.text('Mark arrived at Junction');
      final eta = find.text('Expected arrival');
      final gps = find.text('Waiting for a GPS fix');
      final expense = find.byKey(const ValueKey('journey-add-expense'));
      expect(
        tester.getTopLeft(arrival).dy,
        lessThan(tester.getTopLeft(eta).dy),
      );
      expect(
        tester.getBottomLeft(eta).dy,
        lessThan(tester.getTopLeft(expense).dy),
      );
      expect(tester.getTopLeft(eta).dy, lessThan(tester.getTopLeft(gps).dy));
      expect(find.text('Usual duration'), findsNothing);

      final facts = find.text('Past commutes');
      await tester.ensureVisible(facts);
      await tester.pump();
      expect(facts.hitTestable(), findsOneWidget);
      await tester.tap(facts);
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.text('Usual duration'), findsOneWidget);

      final split = find.byKey(const ValueKey('journey-split-expenses'));
      await tester.ensureVisible(split);
      await tester.pump();
      expect(
        tester.getBottomLeft(split).dy,
        lessThan(tester.getTopLeft(expense).dy),
      );
      expect(expense.hitTestable(), findsOneWidget);
      final waypoint = trip.sortedStops.firstWhere(
        (stop) => stop.role == JourneyStopRole.waypoint,
      );
      expect(find.byKey(ValueKey('stop-arrive-${waypoint.id}')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a historical arrival shows no banner and does not pause', (
    tester,
  ) async {
    final fakeTracks = _FakeTracks();
    final result = await pumpDetail(
      tester,
      _trip(waypointArrived: DateTime(2026, 12, 9, 15)),
      fakeTracks: fakeTracks,
    );

    expect(find.byKey(const ValueKey('journey-at-stop-banner')), findsNothing);
    expect(result.journeys.currentStopFor(_tripId), isNull);
    expect(result.tracks.isPaused, isFalse);
    expect(result.tracks.isRecordingPath, isFalse);
  });

  testWidgets('the at-stop banner shows a live dwell clock', (tester) async {
    var now = DateTime(2026, 12, 12, 9, 0);
    final arrived = now.subtract(const Duration(minutes: 2));
    await withClock(Clock(() => now), () async {
      await pumpDetail(tester, _trip(waypointArrived: arrived, atStop: true));

      expect(
        find.byKey(const ValueKey('journey-at-stop-banner')),
        findsOneWidget,
      );
      expect(find.text('Junction'), findsWidgets);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('journey-at-stop-banner')),
          matching: find.text('Arrived ${AppFormat.time(arrived)}'),
        ),
        findsOneWidget,
      );
      expect(find.text('02m 00s'), findsOneWidget);

      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('03m 00s'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the banner note is saved onto the stop', (tester) async {
    final now = DateTime(2026, 12, 12, 9, 0);
    final arrived = now.subtract(const Duration(minutes: 2));
    await withClock(Clock.fixed(now), () async {
      final result = await pumpDetail(
        tester,
        _trip(waypointArrived: arrived, atStop: true),
      );

      await tester.tap(find.byKey(const ValueKey('stop-add-note')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.enterText(
        find.byKey(const ValueKey('stop-note-field')),
        'Tea and momo',
      );
      await tester.runAsync(() async {
        await tester.tap(find.text('Save note'));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final saved = result.journeys
          .getJourneyById(_tripId)!
          .sortedStops
          .firstWhere((s) => s.role == JourneyStopRole.waypoint);
      expect(saved.notes, 'Tea and momo');
      // A note edit never rewrites the log; the legacy fixture reads back with
      // its arrival as the log fallback, exactly as it loaded.
      expect(saved.loggedAt, arrived);
    });
  });

  testWidgets('Started moving records one departure and resumes the path', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 9, 0);
    final arrived = now.subtract(const Duration(minutes: 10));
    final fakeTracks = _FakeTracks();
    await withClock(Clock.fixed(now), () async {
      final result = await pumpDetail(
        tester,
        _trip(waypointArrived: arrived, atStop: true),
        fakeTracks: fakeTracks,
      );
      final waypoint = result.journeys
          .getJourneyById(_tripId)!
          .sortedStops
          .firstWhere((s) => s.role == JourneyStopRole.waypoint);
      await tester.runAsync(() async {
        await result.tracks.sync(
          activeJourney: result.journeys.activeJourney,
          enabled: true,
        );
        await result.tracks.pauseForStop(
          journeyId: _tripId,
          stopId: waypoint.id,
          at: arrived,
        );
      });

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('stop-start-moving')));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final saved = result.journeys
          .getJourneyById(_tripId)!
          .sortedStops
          .firstWhere((s) => s.role == JourneyStopRole.waypoint);
      expect(saved.departedAt, now);
      expect(result.journeys.currentStopFor(_tripId), isNull);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(
        find.byKey(const ValueKey('journey-at-stop-banner')),
        findsNothing,
      );
      expect(result.tracks.isPaused, isFalse);
      expect(result.tracks.status, TrackStatus.tracking);

      // A second departure cannot move the first one.
      await tester.runAsync(() async {
        await result.journeys.markDeparted(
          _tripId,
          saved.id,
          at: now.add(const Duration(minutes: 5)),
        );
      });
      final again = result.journeys
          .getJourneyById(_tripId)!
          .sortedStops
          .firstWhere((s) => s.role == JourneyStopRole.waypoint);
      expect(again.departedAt, now);
    });
  });

  testWidgets('a stop row shows its dwell and the day it was logged', (
    tester,
  ) async {
    final arrived = DateTime(2026, 12, 12, 9, 0);
    final departed = arrived.add(const Duration(minutes: 35));
    // Logged the next day, after the fact.
    final logged = DateTime(2026, 12, 13, 0, 3);
    final trip = _trip(
      waypointArrived: arrived,
      waypointDeparted: departed,
      loggedAt: logged,
    );

    await withClock(Clock.fixed(departed), () => pumpDetail(tester, trip));

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('route-timeline')),
        matching: find.text(
          'Arrived ${AppFormat.time(arrived)} · 1500 min from Home · '
          '35 min here',
        ),
      ),
      findsOneWidget,
    );
    final loggedLabel = DateFormat('d MMM, h:mm a').format(logged);
    expect(find.text('Logged $loggedLabel'), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-at-stop-banner')), findsNothing);
  });
}
