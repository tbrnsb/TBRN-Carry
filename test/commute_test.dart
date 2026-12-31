import 'dart:convert';

import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/commute_analysis.dart';
import 'package:daily_companion/services/commute_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

final _home = Location(
  id: 'home',
  name: 'Brindlecombe',
  latitude: 27.70,
  longitude: 85.30,
  description: '',
);
final _college = Location(
  id: 'college',
  name: 'Nella Ford',
  latitude: 27.72,
  longitude: 85.30,
  description: '',
);
CommuteRoute _route({
  String id = 'westbound',
  CommuteMethod method = CommuteMethod.walk,
}) => CommuteRoute(
  id: id,
  originId: _home.id,
  destinationId: _college.id,
  originName: _home.name,
  destinationName: _college.name,
  method: method,
);

Journey _past(
  DateTime start,
  int minutes, {
  String route = 'westbound',
  CommuteRecordingMode mode = CommuteRecordingMode.full,
}) => Journey(
  startTime: start,
  endTime: start.add(Duration(minutes: minutes)),
  completed: true,
  commute: CommuteJourney(routeId: route, mode: mode),
);

TrackPoint _point(double lat, DateTime at) =>
    TrackPoint(latitude: lat, longitude: 85.30, at: at);

const _channel = MethodChannel('com.tbrnsb.daily_companion/commutes');

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 21, 8);

  test('comparison requires three comparable journeys and keeps only the ten most recent', () {
    final series = [
      for (var i = 1; i <= 12; i++) _past(now.subtract(Duration(days: i)), i),
    ];
    final noisy = [
      ...series.take(2),
      _past(now, 60, route: 'reverse'),
      _past(now, 90, mode: CommuteRecordingMode.estimated),
      _past(now, 80, mode: CommuteRecordingMode.switched),
    ];
    expect(predictCommute(noisy, 'westbound', now), isNull);
    final prediction = predictCommute(series, 'westbound', now)!;
    expect(prediction.count, 10);
    expect(prediction.typical, const Duration(minutes: 5, seconds: 30));
    expect(prediction.fastest, const Duration(minutes: 1));
    expect(prediction.previous, const Duration(minutes: 1));
    expect(
      prediction.arrival(now, now.add(const Duration(minutes: 6))),
      now.add(const Duration(minutes: 8)),
    );
    expect(
      prediction.arrival(now, now, stopped: const Duration(minutes: 5)),
      now.add(const Duration(minutes: 10, seconds: 30)),
    );
  });

  test(
    'weekday and hour comparison prefers a matching cohort when available',
    () {
      final history = [
        for (var week = 1; week <= 3; week++)
          _past(now.subtract(Duration(days: week * 7)), 10 + week),
        _past(now.subtract(const Duration(days: 1)), 45),
        _past(now.subtract(const Duration(days: 7, hours: 1)), 90),
      ];
      final prediction = predictCommute(history, 'westbound', now)!;
      expect(prediction.typical, const Duration(minutes: 12));
      expect(prediction.previous, const Duration(minutes: 45));
    },
  );

  test(
    'departure reminders compare the departure hour across an hour boundary',
    () {
      final history = [
        for (var week = 1; week <= 3; week++) ...[
          _past(now.subtract(Duration(days: week * 7)), 9 + week),
          _past(
            now
                .subtract(Duration(days: week * 7))
                .add(const Duration(hours: 1)),
            17 + week,
          ),
        ],
      ];
      final desiredArrival = now.add(const Duration(hours: 1, minutes: 5));
      expect(
        suggestCommuteDeparture(history, 'westbound', desiredArrival),
        now.add(const Duration(minutes: 54)),
      );
    },
  );

  test('forgotten trips pair selected endpoints once, expire and skip recorded overlap', () {
    final left = CommuteVisit(
      _home.id,
      now.subtract(const Duration(minutes: 40)),
      entered: false,
    );
    final arrived = CommuteVisit(
      _college.id,
      now.subtract(const Duration(minutes: 15)),
      entered: true,
    );
    final visits = [arrived, left];
    final routes = [
      _route(),
      _route(id: 'cycling', method: CommuteMethod.bicycle),
    ];
    final suggested = findForgottenCommutes(
      visits: visits,
      routes: routes,
      journeys: [],
      now: now,
    ).single;
    expect(suggested.routes.length, 2);
    expect(
      suggested.arrivedAt.difference(suggested.leftAt),
      const Duration(minutes: 25),
    );
    expect(
      findForgottenCommutes(
        visits: visits,
        routes: routes,
        journeys: [_past(left.at, 20)],
        now: now,
      ),
      isEmpty,
    );
    expect(
      findForgottenCommutes(
        visits: visits,
        routes: routes,
        journeys: [],
        now: now,
        dismissed: {suggested.key},
      ),
      isEmpty,
    );
    expect(
      findForgottenCommutes(
        visits: visits,
        routes: routes,
        journeys: [],
        now: now.add(const Duration(days: 7)),
      ),
      isEmpty,
    );
  });

  test(
    'selected saved places can suggest an estimated trip without a favourite',
    () {
      final suggestion = findForgottenCommutes(
        visits: [
          CommuteVisit(
            _home.id,
            now.subtract(const Duration(minutes: 20)),
            entered: false,
          ),
          CommuteVisit(_college.id, now, entered: true),
        ],
        routes: [],
        journeys: [],
        places: {_home.id: _home, _college.id: _college},
        now: now,
      ).single;
      expect(suggestion.routes.single.name, '${_home.name} → ${_college.name}');
    },
  );

  test('private area clipping also splits a line crossing without an inside sample', () {
    final before = [_point(27.692, now), _point(27.696, now)];
    final after = [_point(27.704, now), _point(27.708, now)];
    expect(
      hideCommuteEndpoints(
        [
          [...before, ...after],
        ],
        [_home],
      ),
      [before, after],
    );
    expect(
      hideCommuteEndpoints(
        [
          [_point(27.700, now), _point(27.701, now)],
        ],
        [_home],
      ),
      isEmpty,
    );
    expect(
      distanceFromCommutePath(27.7, 85.30, [before, after]),
      greaterThan(400),
    );
    expect(
      distanceFromCommutePath(27.7, 85.30, [
        [...before, ...after],
      ]),
      lessThan(1),
    );
  });

  test('journeys persist recording provenance without copying reference coordinates', () {
    final record = Journey(
      commute: const CommuteJourney(
        routeId: 'westbound',
        mode: CommuteRecordingMode.usual,
        referenceJourneyId: 'source',
      ),
    );
    final restored = Journey.fromJson(record.toJson());
    expect(restored.commute?.mode, CommuteRecordingMode.usual);
    expect(restored.commute?.referenceJourneyId, 'source');
    expect(restored.copyWith(notes: 'note').commute?.routeId, 'westbound');
    expect(Journey.fromJson(Journey().toJson()).commute, isNull);
  });

  group('saved commute workflow', () {
    setUpAll(() async => initTestStorage());
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().clear();
      await StorageService().addLocation(_home);
      await StorageService().addLocation(_college);
    });

    (CommuteProvider, JourneyProvider, JourneyTrackProvider) makeProviders() {
      final journeys = JourneyProvider();
      final places = LocationProvider();
      final tracks = JourneyTrackProvider();
      final provider = CommuteProvider(
        journeys: journeys,
        locations: places,
        tracks: tracks,
      );
      addTearDown(() {
        provider.dispose();
        tracks.dispose();
        places.dispose();
        journeys.dispose();
      });
      return (provider, journeys, tracks);
    }

    test(
      'legacy Home alerts never register a fence or replay an arrival',
      () async {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(
          CommuteProvider.preferenceKey,
          jsonEncode({'homeId': _home.id, 'homeAlert': true}),
        );
        final (provider, _, _) = makeProviders();
        Map<String, dynamic>? settings;
        final calls = <String>[];
        binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
          call,
        ) async {
          calls.add(call.method);
          if (call.method == 'configure') {
            settings =
                jsonDecode(call.arguments as String) as Map<String, dynamic>;
            return (settings!['places'] as List).isEmpty ? 'off' : 'active';
          }
          if (call.method == 'visits') return '[]';
          return null;
        });
        addTearDown(
          () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
            _channel,
            null,
          ),
        );
        await provider.initialize();
        await provider.refreshBackground();
        expect(provider.detectForgotten, isFalse);
        expect(provider.hideSharedEndpoints, isTrue);
        expect(settings?['active'], false);
        expect(settings?['places'], isEmpty);
        expect(settings?['home'], isNull);
        expect(calls, isNot(contains('homeArrival')));
        await provider.setDetectForgotten(true);
        await provider.setPlaceDetection(_college.id, true);
        expect((settings?['places'] as List).single['id'], _college.id);
        await provider.suspendForDataReplacement();
        expect(settings?['places'], isEmpty);
        await provider.reloadAfterDataChange(cleared: true);
        expect(provider.detectForgotten, isFalse);
        expect(provider.routes, isEmpty);
        expect(prefs.containsKey(CommuteProvider.preferenceKey), isFalse);
      },
    );

    test('backup keeps routes and sharing preference while omitting detector opt-ins', () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        CommuteProvider.preferenceKey,
        jsonEncode({
          'routes': [_route().toJson()],
          'detect': true,
          'homeAlert': true,
          'homeId': _home.id,
          'places': [_home.id, _college.id],
          'hideEndpoints': true,
        }),
      );
      final backup = await AppBackupService.create();
      final settings = backup['preferences'] as Map;
      final commutes =
          jsonDecode(settings[CommuteProvider.preferenceKey] as String) as Map;
      expect(commutes.keys, unorderedEquals(['routes', 'hideEndpoints']));
      expect(
        CommuteRoute.fromJson((commutes['routes'] as List).single)?.id,
        'westbound',
      );
      expect(commutes['hideEndpoints'], true);
      expect(
        jsonDecode(
          prefs.getString(CommuteProvider.preferenceKey)!,
        )['homeAlert'],
        true,
      );
    });

    test('a commute starts once, reuses the latest recording and clears its reminder', () async {
      final at = DateTime.now();
      final (provider, journeys, tracks) = makeProviders();
      await provider.initialize();
      final route = await provider.addRoute(
        origin: _home,
        destination: _college,
        method: CommuteMethod.walk,
      );
      expect(
        await provider.start(route.id, mode: CommuteRecordingMode.usual),
        isNull,
      );
      final history = [
        for (var days = 1; days <= 3; days++)
          _past(at.subtract(Duration(days: days)), 12, route: route.id),
      ];
      for (final trip in history) {
        await journeys.addJourney(trip);
      }
      final ref = history.first;
      tracks.replaceSavedTrack(
        ref.id,
        JourneyTrack(
          journeyId: ref.id,
          points: [_point(27.70, ref.startTime), _point(27.72, ref.endTime!)],
          updatedAt: ref.endTime!,
        ),
      );
      expect(
        await provider.setDesiredArrival(
          route.id,
          at.add(const Duration(hours: 1)),
        ),
        isTrue,
      );
      expect(provider.departureReminders, hasLength(1));
      final results = await Future.wait([
        provider.start(route.id, mode: CommuteRecordingMode.usual),
        provider.start(route.id, mode: CommuteRecordingMode.usual),
      ]);
      final running = results.whereType<Journey>().single;
      expect(running.commute?.mode, CommuteRecordingMode.usual);
      expect(running.commute?.referenceJourneyId, ref.id);
      expect(tracks.trackFor(running.id), isNull);
      expect(provider.departureReminders, isEmpty);
      await provider.switchToFull(running);
      expect(
        journeys.getJourneyById(running.id)?.commute?.mode,
        CommuteRecordingMode.switched,
      );
    });
  });
}
