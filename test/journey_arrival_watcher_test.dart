import 'dart:async';

import 'package:daily_companion/services/notification_service.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/widgets/journey_arrival_watcher.dart';

class _TestJourneys extends JourneyProvider {
  _TestJourneys(this.journey);

  Journey journey;
  JourneyStop? savedStop;

  void replaceDestination(Location place) {
    journey = journey.copyWith(
      stops: [
        for (final stop in journey.stops)
          if (stop.role == JourneyStopRole.destination)
            stop.withSavedPlace(place)
          else
            stop,
      ],
    );
    notifyListeners();
  }

  void saveDetour(DateTime arrival) {
    journey = journey.copyWith(
      stops: [
        ...journey.stops,
        JourneyStop(
          journeyId: journey.id,
          role: JourneyStopRole.waypoint,
          name: 'Detour',
          order: 1,
          arrivedAt: arrival,
          atStop: true,
        ),
      ],
    );
    notifyListeners();
  }

  @override
  Journey get activeJourney => journey;

  @override
  Journey? getJourneyById(String id) => id == journey.id ? journey : null;

  @override
  Future<JourneyStop?> addStop(
    String journeyId,
    String name, {
    String notes = '',
    String? afterStopId,
    double? latitude,
    double? longitude,
    String? locationId,
    DateTime? arrivedAt,
    DateTime? loggedAt,
    DateTime? departedAt,
    bool atStop = false,
    bool detectDeparture = false,
  }) async {
    savedStop = JourneyStop(
      journeyId: journeyId,
      role: JourneyStopRole.waypoint,
      name: name,
      notes: notes,
      order: 1,
      latitude: latitude,
      longitude: longitude,
      locationId: locationId,
      arrivedAt: arrivedAt,
      departedAt: departedAt,
      loggedAt: loggedAt,
      atStop: atStop,
      detectDeparture: detectDeparture,
    );
    return savedStop;
  }
}

class _TestRecorder extends JourneyTrackProvider {
  _TestRecorder(this.journeyId);

  final String journeyId;
  final stream = StreamController<Position>.broadcast(sync: true);
  int pauses = 0;

  @override
  Stream<Position> get positions => stream.stream;

  @override
  String get trackingJourneyId => journeyId;

  @override
  Future<void> pauseForStop({
    required String journeyId,
    required String stopId,
    DateTime? at,
    bool watchDeparture = false,
  }) async {
    pauses++;
  }

  @override
  void dispose() {
    unawaited(stream.close());
    super.dispose();
  }
}

Position _fix(DateTime at, {double latitude = 27.7, double speed = 0}) =>
    Position(
      latitude: latitude,
      longitude: 85.3,
      timestamp: at.toUtc(),
      accuracy: 8,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: speed,
      speedAccuracy: 0.2,
    );

class _Destinations extends LocationProvider {
  @override
  final List<Location> locations = [
    Location(
      id: 'house',
      name: 'Home',
      latitude: 27.69,
      longitude: 85.3,
      description: '',
    ),
    Location(
      id: 'class',
      name: 'College',
      latitude: 27.70,
      longitude: 85.3,
      description: '',
    ),
  ];
}

void main() {
  test(
    'custom coordinates and explicit links take precedence over place labels',
    () {
      final places = _Destinations().locations;
      final endpoint = JourneyStop(
        role: JourneyStopRole.destination,
        name: 'College',
        order: 1,
      );
      expect(arrivalPlace(endpoint, places)?.id, 'class');
      expect(
        arrivalPlace(endpoint.copyWith(locationId: 'house'), places)?.id,
        'house',
      );
      expect(
        arrivalPlace(
          endpoint.copyWith(latitude: 27.4, longitude: 85.3),
          places,
        ),
        isNull,
      );
      expect(arrivalPlace(endpoint, [...places, places.last]), isNull);
      expect(
        arrivalPlace(endpoint.copyWith(matchSavedPlace: false), places),
        isNull,
      );
    },
  );

  testWidgets(
    'only the active destination alerts, once, even with automatic stops off',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final at = DateTime.now().subtract(const Duration(minutes: 4));
      final trip = Journey(
        origin: 'Home',
        destination: 'College',
        startTime: at.subtract(const Duration(minutes: 4)),
      );
      final journeys = _TestJourneys(trip);
      final tracks = _TestRecorder(trip.id);
      final settings = SettingsProvider();
      await settings.setAutoSaveStops(false);
      final places = _Destinations();
      final events = <String>[];
      NotificationService.inApp = (title, body, route, key) async {
        events.add(title);
        return true;
      };
      addTearDown(() => NotificationService.inApp = null);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<JourneyTrackProvider>.value(value: tracks),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<LocationProvider>.value(value: places),
          ],
          child: const JourneyArrivalWatcher(
            child: MaterialApp(home: SizedBox()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final seconds in [0, 30, 60]) {
        tracks.stream.add(
          _fix(at.add(Duration(seconds: seconds)), latitude: 27.69),
        );
      }
      expect(events, isEmpty);
      for (final seconds in [90, 120, 150, 180]) {
        tracks.stream.add(_fix(at.add(Duration(seconds: seconds))));
      }
      expect(events, ['You’ve reached College']);
      expect(tracks.pauses, 0);
      journeys.replaceDestination(places.locations.first);
      await tester.pump();
      tracks.stream.add(
        _fix(at.add(const Duration(seconds: 190)), latitude: 27.69),
      );
      expect(events, hasLength(1));
      tracks.stream.add(
        _fix(at.add(const Duration(seconds: 220)), latitude: 27.69),
      );
      expect(events, ['You’ve reached College', 'You’ve reached College']);
      await tester.pumpWidget(const SizedBox());
      tracks.dispose();
      settings.dispose();
      journeys.dispose();
      places.dispose();
    },
  );

  testWidgets(
    'a later stop dismisses a forgotten-end prompt and keeps it dismissed',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final reached = DateTime.now().subtract(const Duration(minutes: 40));
      final trip = Journey(
        origin: 'Home',
        destination: 'College',
        startTime: reached.subtract(const Duration(hours: 1)),
      );
      final journeys = _TestJourneys(
        trip.copyWith(
          stops: [
            trip.stops.first,
            trip.stops.last.copyWith(arrivedAt: reached),
          ],
        ),
      );
      final tracks = _TestRecorder(trip.id);
      final settings = SettingsProvider();
      final locations = _Destinations();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<JourneyTrackProvider>.value(value: tracks),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
          ],
          child: JourneyArrivalWatcher(
            navigatorKey: navigator,
            child: MaterialApp(navigatorKey: navigator, home: const Scaffold()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final prompt = find.text('Did you forget to end this journey?');
      expect(prompt, findsOneWidget);
      journeys.saveDetour(reached.add(const Duration(minutes: 10)));
      await tester.pumpAndSettle();
      expect(prompt, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(prompt, findsNothing);
      await tester.pumpWidget(const SizedBox());
      tracks.dispose();
      settings.dispose();
      journeys.dispose();
      locations.dispose();
    },
  );

  testWidgets(
    'defers an automatic stop while a form is open and saves it late',
    (tester) async {
      Future<void> settle() async {
        // The live journey screen has an ongoing status animation.
        for (var frame = 0; frame < 8; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      SharedPreferences.setMockInitialValues({});
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final arrival = DateTime.now().subtract(const Duration(minutes: 8));
      final journeys = _TestJourneys(
        Journey(
          origin: 'Hill',
          destination: 'Lake',
          startTime: arrival.subtract(const Duration(minutes: 4)),
        ),
      );
      final tracks = _TestRecorder(journeys.journey.id);
      final settings = SettingsProvider();
      final locations = LocationProvider();
      final navigator = GlobalKey<NavigatorState>();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<JourneyTrackProvider>.value(value: tracks),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
          ],
          child: JourneyArrivalWatcher(
            navigatorKey: navigator,
            child: MaterialApp(
              navigatorKey: navigator,
              home: const Scaffold(body: Text('Journeys')),
            ),
          ),
        ),
      );
      await settle();

      // Keep the pushed detail page visible beneath the editor. The user
      // should not need to leave the journey to see the deferred suggestion.
      unawaited(
        navigator.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => JourneyDetailScreen(journey: journeys.journey),
          ),
        ),
      );
      await settle();
      expect(find.byType(JourneyDetailScreen), findsOneWidget);
      unawaited(
        navigator.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: TextField()),
          ),
        ),
      );
      await settle();
      await tester.enterText(find.byType(TextField), 'Receipt note');

      for (var elapsed = 0; elapsed <= 300; elapsed += 25) {
        tracks.stream.add(_fix(arrival.add(Duration(seconds: elapsed))));
      }
      await tester.pump();
      expect(find.text('Add this as a stop?'), findsNothing);
      expect(find.text('Receipt note'), findsOneWidget);

      final departure = arrival.add(const Duration(minutes: 6));
      tracks.stream.add(_fix(departure, latitude: 27.701, speed: 3));
      tracks.stream.add(
        _fix(
          departure.add(const Duration(seconds: 25)),
          latitude: 27.702,
          speed: 3,
        ),
      );
      navigator.currentState!.pop();
      await settle();
      await tester.pump(const Duration(seconds: 4));
      await settle();

      expect(find.text('Add this as a stop?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Add stop'));
      await settle();
      await tester.tap(find.text('Save temporary stop'));
      await settle();

      expect(journeys.savedStop?.arrivedAt, arrival);
      expect(journeys.savedStop?.departedAt, departure);
      expect(journeys.savedStop?.isAtStop, isFalse);
      expect(tracks.pauses, 0);

      await tester.pumpWidget(const SizedBox.shrink());
      tracks.dispose();
      journeys.dispose();
      settings.dispose();
      locations.dispose();
    },
  );
}
