import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

Position _fix(
  double lat, {
  int minute = 0,
  int second = 0,
  double accuracy = 5,
}) => Position(
  latitude: lat,
  longitude: 85.30,
  timestamp: DateTime(2026, 12, 12, 9, minute, second),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 1,
  speedAccuracy: 1,
);

Journey _trip() => Journey(
  id: 'trip-track',
  origin: 'Kathmandu',
  destination: 'Pokhara',
  startTime: DateTime(2026, 12, 11, 8),
);

/// Counts every `listen` call so a test can prove only one upstream
/// subscription exists. `StreamTransformer.fromBind` is not enough: a broadcast
/// source invokes its bind once for any number of listeners.
class _CountingStream<T> extends Stream<T> {
  _CountingStream(this._inner);

  final Stream<T> _inner;

  int listens = 0;

  @override
  bool get isBroadcast => _inner.isBroadcast;

  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    listens++;
    return _inner.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }
}

/// Drives the provider without the location plugin: one fake broadcast feed,
/// and service/permission checks that always succeed.
class _Harness {
  _Harness() {
    provider = JourneyTrackProvider(
      positionStreamFactory: (_) => controller.stream,
      serviceEnabledCheck: () async => true,
      permissionCheck: () async => LocationPermission.always,
    );
  }

  final StreamController<Position> controller =
      StreamController<Position>.broadcast();
  late final JourneyTrackProvider provider;

  Future<void> emit(Position position) async {
    controller.add(position);
    await Future<void>.delayed(Duration.zero);
    await provider.flush();
  }

  Future<void> dispose() async {
    provider.dispose();
    await controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  test('iOS keeps an active journey visible and stops on pause', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final feed = StreamController<Position>.broadcast();
    addTearDown(feed.close);
    late LocationSettings settings;
    final provider = JourneyTrackProvider(
      positionStreamFactory: (value) {
        settings = value;
        return feed.stream;
      },
      serviceEnabledCheck: () async => true,
      permissionCheck: () async => LocationPermission.whileInUse,
    );
    addTearDown(provider.dispose);
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    expect(feed.hasListener, isTrue);
    final apple = settings as AppleSettings;
    expect(apple.allowBackgroundLocationUpdates, isTrue);
    expect(apple.showBackgroundLocationIndicator, isTrue);
    await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');
    expect(feed.hasListener, isFalse);
  });

  test('recording starts on sync and pause cancels the stream', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();

    await provider.sync(activeJourney: journey, enabled: true);
    expect(provider.status, TrackStatus.tracking);
    expect(provider.isRecordingPath, isTrue);

    await harness.emit(_fix(27.70));
    expect(provider.trackFor(journey.id)!.points, hasLength(1));

    await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');

    expect(provider.status, TrackStatus.paused);
    expect(provider.isPaused, isTrue);
    expect(provider.pausedStopId, 'stop-1');
    expect(provider.isTracking, isFalse);
    expect(provider.isRecordingPath, isFalse);

    // The subscription is gone: a fix cannot reach the recorder OR the
    // arrival feed while the user asked coordinate capture to stop.
    await harness.emit(_fix(27.79, minute: 5));
    expect(provider.trackFor(journey.id)!.points, hasLength(1));
  });

  test('the shared position feed stays silent while paused', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    var seen = 0;
    final sub = provider.positions.listen((_) => seen++);

    await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');
    await harness.emit(_fix(27.79, minute: 5));

    expect(seen, 0);
    await sub.cancel();
  });

  test('sync while paused never restarts recording', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');

    // A settings notify or a rebuild asks for recording again; the pause
    // wins until the user says they are moving.
    await provider.sync(activeJourney: journey, enabled: true);
    await provider.sync(
      activeJourney: journey,
      enabled: false,
      watchArrivals: true,
    );

    expect(provider.status, TrackStatus.paused);
    expect(provider.isPaused, isTrue);
    expect(provider.isTracking, isFalse);
    expect(provider.isRecordingPath, isFalse);

    await harness.emit(_fix(27.79, minute: 5));
    expect(provider.trackFor(journey.id), isNull);
  });

  test(
    'resume restarts the normal stream and appends the first fix once',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      final provider = harness.provider;
      final journey = _trip();
      await provider.sync(activeJourney: journey, enabled: true);
      await harness.emit(_fix(27.70));
      await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');

      await provider.resumeFromStop(at: DateTime(2026, 12, 12, 9, 19));

      expect(provider.isPaused, isFalse);
      expect(provider.status, TrackStatus.tracking);
      expect(provider.isTracking, isTrue);
      expect(provider.isRecordingPath, isTrue);

      await harness.emit(_fix(27.71, minute: 20));
      expect(provider.trackFor(journey.id)!.points, hasLength(2));
    },
  );

  test('a failed resume reports it rather than claiming a track', () async {
    final controller = StreamController<Position>.broadcast();
    final provider = JourneyTrackProvider(
      positionStreamFactory: (_) => controller.stream,
      serviceEnabledCheck: () async => true,
      permissionCheck: () async => LocationPermission.denied,
    );
    addTearDown(() async {
      provider.dispose();
      await controller.close();
    });
    final journey = _trip();
    await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');

    await provider.resumeFromStop();

    expect(provider.status, TrackStatus.permissionDenied);
    expect(provider.isRecordingPath, isFalse);
    expect(provider.isTracking, isFalse);
  });

  test(
    'a pause that lands during the in-flight start prevents the stream',
    () async {
      final controller = StreamController<Position>.broadcast();
      final serviceGate = Completer<bool>();
      var serviceRequested = false;
      final provider = JourneyTrackProvider(
        positionStreamFactory: (_) => controller.stream,
        serviceEnabledCheck: () {
          serviceRequested = true;
          return serviceGate.future;
        },
        permissionCheck: () async => LocationPermission.always,
      );
      addTearDown(() async {
        provider.dispose();
        await controller.close();
      });
      final journey = _trip();
      await provider.load();

      // The user reaches the stop while the service/permission checks are still
      // awaiting. The start must not subscribe after the pause.
      final starting = provider.sync(activeJourney: journey, enabled: true);
      while (!serviceRequested) {
        await Future<void>.delayed(Duration.zero);
      }
      await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');
      serviceGate.complete(true);
      await starting;

      expect(provider.isPaused, isTrue);
      expect(provider.status, TrackStatus.paused);
      expect(provider.isRecordingPath, isFalse);
      expect(provider.isTracking, isFalse);
      expect(
        controller.hasListener,
        isFalse,
        reason: 'a paused journey must not hold a live position subscription',
      );
    },
  );

  test(
    'a resume racing a lifecycle sync leaves exactly one live subscription',
    () async {
      final controller = StreamController<Position>.broadcast();
      // Count how many subscriptions the provider creates. The initial
      // subscription is canceled by the pause, so the count is reset before the
      // race; anything but one afterwards is a leaked start.
      final countedStream = _CountingStream<Position>(controller.stream);
      var serviceChecks = 0;
      final resumeGate = Completer<bool>();
      final provider = JourneyTrackProvider(
        positionStreamFactory: (_) => countedStream,
        serviceEnabledCheck: () {
          serviceChecks++;
          // Hold only the resume's start in flight, so the lifecycle sync
          // lands while it awaits the plugin, exactly like the app resume.
          if (serviceChecks == 2) return resumeGate.future;
          return Future<bool>.value(true);
        },
        permissionCheck: () async => LocationPermission.always,
      );
      addTearDown(() async {
        provider.dispose();
        await controller.close();
      });
      final journey = _trip();
      await provider.load();

      await provider.sync(activeJourney: journey, enabled: true);
      await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');
      expect(provider.isTracking, isFalse);
      countedStream.listens = 0;

      final resuming = provider.resumeFromStop(at: _fix(27.71).timestamp);
      while (serviceChecks < 2) {
        await Future<void>.delayed(Duration.zero);
      }
      final syncing = provider.sync(activeJourney: journey, enabled: true);
      // Let the sync get through stop() and reach the in-flight start.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      resumeGate.complete(true);
      await Future.wait<void>([resuming, syncing]);

      expect(
        countedStream.listens,
        1,
        reason: 'resume and a racing sync must share one subscription',
      );
      expect(provider.isPaused, isFalse);
      expect(provider.status, TrackStatus.tracking);
      expect(provider.isRecordingPath, isTrue);
      expect(provider.isTracking, isTrue);
      expect(
        controller.hasListener,
        isTrue,
        reason: 'the surviving subscription must still be live',
      );

      // A single fix reaches the shared feed once. Two upstream subscriptions
      // would deliver it twice, which is the leak this guards against.
      var seen = 0;
      final feed = provider.positions.listen((_) => seen++);
      controller.add(_fix(27.71));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(seen, 1);
      await feed.cancel();
    },
  );

  test('stopping a journey clears a pause', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    await provider.pauseForStop(journeyId: journey.id, stopId: 'stop-1');

    await provider.stop();

    expect(provider.isPaused, isFalse);
    expect(provider.status, TrackStatus.idle);
  });

  test(
    'a detour after the destination restores its pause and departure',
    () async {
      final storage = StorageService();
      final trip = _trip();
      await storage.addJourney(trip);
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await journeys.loadJourneys();
      final capturing = _Harness();
      await capturing.provider.sync(activeJourney: trip, enabled: true);
      await capturing.emit(_fix(27.70));

      final destinationId = trip.sortedStops.last.id;
      final reached = DateTime(2026, 12, 12, 9, 1);
      final parked = DateTime(2026, 12, 12, 9, 12);
      final departed = DateTime(2026, 12, 12, 9, 18);
      await journeys.markArrived(trip.id, destinationId, arrival: reached);
      final detour = (await journeys.addStop(
        trip.id,
        'Detour',
        afterStopId: destinationId,
        arrivedAt: parked,
        atStop: true,
      ))!;
      await capturing.provider.pauseForStop(
        journeyId: trip.id,
        stopId: detour.id,
        at: parked,
      );
      await capturing.dispose();

      final reopened = JourneyProvider();
      addTearDown(reopened.dispose);
      await reopened.loadJourneys();
      final restored = reopened.getJourneyById(trip.id)!;
      expect(restored.sortedStops.last.id, destinationId);
      expect(restored.sortedStops.last.arrivedAt, reached);
      expect(restored.forgottenEndDestination, isNull);
      expect(reopened.currentStopFor(trip.id)?.id, detour.id);

      final paused = _Harness();
      await paused.provider.sync(activeJourney: restored, enabled: true);
      expect(paused.provider.pausedStopId, detour.id);
      expect(paused.provider.isRecordingPath, isFalse);
      await reopened.markDeparted(trip.id, detour.id, at: departed);
      await paused.dispose();

      final resumed = _Harness();
      addTearDown(resumed.dispose);
      await resumed.provider.sync(
        activeJourney: reopened.activeJourney,
        enabled: true,
      );
      expect(reopened.currentStopFor(trip.id), isNull);
      expect(reopened.activeJourney?.forgottenEndDestination, isNull);
      expect(resumed.provider.isRecordingPath, isTrue);
      await resumed.emit(_fix(27.7002, minute: 19));
      final track = resumed.provider.trackFor(trip.id)!;
      expect(track.gaps.single.fromAt, parked);
      expect(track.gaps.single.toAt, departed);
      expect(track.points, hasLength(2));
    },
  );

  test('a pause opens one gap and adds no parked point', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    await harness.emit(_fix(27.70));
    final pausedAt = DateTime(2026, 12, 12, 9, 10);

    await provider.pauseForStop(
      journeyId: journey.id,
      stopId: 'stop-1',
      at: pausedAt,
    );

    final track = provider.trackFor(journey.id)!;
    expect(track.points, hasLength(1), reason: 'parking records no position');
    expect(track.gaps, hasLength(1));
    expect(track.gaps.single.fromAt, pausedAt);
    expect(track.gaps.single.toAt, isNull);
    expect(track.gaps.single.stopId, 'stop-1');
  });

  test('resume closes the open gap before the first moving fix', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    await harness.emit(_fix(27.70));
    final pausedAt = DateTime(2026, 12, 12, 9, 10);
    final resumedAt = DateTime(2026, 12, 12, 9, 40);

    await provider.pauseForStop(
      journeyId: journey.id,
      stopId: 'stop-1',
      at: pausedAt,
    );
    await provider.resumeFromStop(at: resumedAt);

    final track = provider.trackFor(journey.id)!;
    expect(track.points, hasLength(1), reason: 'resume adds no parked point');
    expect(track.gaps, hasLength(1));
    expect(track.gaps.single.fromAt, pausedAt);
    expect(track.gaps.single.toAt, resumedAt);

    await harness.emit(_fix(27.71, minute: 41));
    expect(provider.trackFor(journey.id)!.points, hasLength(2));

    // Both halves of the gap are on disk, not just in memory.
    final saved = await StorageService().getJourneyTrack(journey.id);
    expect(saved, isNotNull);
    expect(saved!.gaps.single.fromAt, pausedAt);
    expect(saved.gaps.single.toAt, resumedAt);
  });

  for (final restore in [false, true]) {
    test(
      'records silence after a stop ${restore ? 'after restart' : 'in one session'}',
      () async {
        final journey = _trip();
        final capturing = _Harness();
        await capturing.provider.sync(activeJourney: journey, enabled: true);
        await capturing.emit(_fix(27.70));
        await capturing.provider.pauseForStop(
          journeyId: journey.id,
          stopId: 'stop-1',
          at: _fix(27.70).timestamp,
        );
        final departedAt = _fix(27.70, minute: 20).timestamp;
        await capturing.provider.resumeFromStop(at: departedAt);

        final harness = restore ? _Harness() : capturing;
        addTearDown(harness.dispose);
        if (restore) {
          await capturing.dispose();
          await harness.provider.sync(activeJourney: journey, enabled: true);
        }
        final firstFix = _fix(27.71, minute: 40);
        await harness.emit(firstFix);
        await harness.emit(_fix(27.7101, minute: 40, second: 10));

        final saved = (await StorageService().getJourneyTrack(journey.id))!;
        expect(saved.gaps, hasLength(2));
        expect(saved.gaps.first.stopId, 'stop-1');
        expect(saved.gaps.first.toAt, departedAt);
        expect(saved.gaps.last.reason, 'signal unavailable');
        expect(saved.gaps.last.fromAt, departedAt);
        expect(saved.gaps.last.toAt, firstFix.timestamp);
        expect(saved.segments().map((segment) => segment.length), [1, 2]);
      },
    );
  }

  test('pausing again after a resume opens a separate gap', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    await harness.emit(_fix(27.70));

    await provider.pauseForStop(
      journeyId: journey.id,
      stopId: 'stop-1',
      at: DateTime(2026, 12, 12, 9, 10),
    );
    await provider.resumeFromStop(at: DateTime(2026, 12, 12, 9, 20));
    await provider.pauseForStop(
      journeyId: journey.id,
      stopId: 'stop-2',
      at: DateTime(2026, 12, 12, 9, 40),
    );

    final track = provider.trackFor(journey.id)!;
    expect(track.gaps, hasLength(2));
    expect(track.gaps[0].stopId, 'stop-1');
    expect(track.gaps[0].toAt, DateTime(2026, 12, 12, 9, 20));
    expect(track.gaps[1].stopId, 'stop-2');
    expect(track.gaps[1].fromAt, DateTime(2026, 12, 12, 9, 40));
    expect(track.gaps[1].toAt, isNull);
  });

  test('a repeated pause for the same stop does not stack gaps', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip();
    await provider.sync(activeJourney: journey, enabled: true);
    await harness.emit(_fix(27.70));

    await provider.pauseForStop(
      journeyId: journey.id,
      stopId: 'stop-1',
      at: DateTime(2026, 12, 12, 9, 10),
    );
    await provider.pauseForStop(
      journeyId: journey.id,
      stopId: 'stop-1',
      at: DateTime(2026, 12, 12, 9, 15),
    );

    expect(provider.trackFor(journey.id)!.gaps, hasLength(1));
  });

  test(
    'automatic pauses keep one departure feed and persist no parked fixes',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      final provider = harness.provider;
      final journey = _trip();
      await provider.sync(activeJourney: journey, enabled: true);
      await harness.emit(_fix(27.70));

      await provider.pauseForStop(
        journeyId: journey.id,
        stopId: 'detected',
        watchDeparture: true,
      );
      final fixes = <Position>[];
      final subscription = provider.positions.listen(fixes.add);
      addTearDown(subscription.cancel);

      await harness.emit(_fix(27.70, second: 25));
      expect(provider.isPaused, isTrue);
      expect(provider.isTracking, isTrue);
      expect(fixes, hasLength(1));
      expect(provider.trackFor(journey.id)!.points, hasLength(1));

      final departedAt = DateTime(2026, 12, 12, 9, 1);
      await provider.resumeFromStop(at: departedAt);
      await harness.emit(_fix(27.7004, minute: 1, second: 5));
      final saved = (await StorageService().getJourneyTrack(journey.id))!;
      expect(saved.gaps.single.toAt, departedAt);
      expect(saved.segments().map((segment) => segment.length), [1, 1]);
      expect(provider.isRecordingPath, isTrue);
    },
  );

  test(
    'rejects poor fixes and jumps and draws no segment over lost signal',
    () async {
      final harness = _Harness();
      addTearDown(harness.dispose);
      final provider = harness.provider;
      final journey = _trip();
      await provider.sync(activeJourney: journey, enabled: true);

      await harness.emit(_fix(27.70));
      await harness.emit(_fix(27.75, second: 5));
      await harness.emit(_fix(27.7001, second: 10));
      await harness.emit(_fix(27.70015, second: 15, accuracy: 170));
      await harness.emit(_fix(27.704, minute: 3));
      await harness.emit(_fix(27.7041, minute: 3, second: 5));

      final track = provider.trackFor(journey.id)!;
      expect(track.points.map((point) => point.latitude), [
        27.70,
        27.7001,
        27.704,
        27.7041,
      ]);
      expect(track.gaps.single.reason, 'signal unavailable');
      expect(track.segments().map((segment) => segment.length), [2, 2]);
    },
  );

  test('usual mode records no path until switched to full GPS', () async {
    final harness = _Harness();
    addTearDown(harness.dispose);
    final provider = harness.provider;
    final journey = _trip().copyWith(
      commute: const CommuteJourney(
        routeId: 'favourite',
        mode: CommuteRecordingMode.usual,
      ),
    );
    await provider.sync(activeJourney: journey, enabled: true);
    await harness.emit(_fix(27.7));
    expect(provider.isUsualRoute, isTrue);
    expect(provider.trackFor(journey.id), isNull);
    final full = journey.copyWith(
      commute: const CommuteJourney(
        routeId: 'favourite',
        mode: CommuteRecordingMode.switched,
      ),
    );
    await provider.sync(activeJourney: full, enabled: false);
    await harness.emit(_fix(27.7002, second: 5));
    expect(provider.isUsualRoute, isFalse);
    expect(provider.trackFor(journey.id), isNull);

    await provider.sync(activeJourney: full, enabled: true);
    await harness.emit(_fix(27.7003, second: 10));
    expect(provider.trackFor(journey.id)!.points, hasLength(1));
    await provider.sync(
      activeJourney: full,
      enabled: false,
      watchArrivals: true,
    );
    await harness.emit(_fix(27.7004, second: 15));
    expect(provider.isRecordingPath, isFalse);
    expect(provider.trackFor(journey.id)!.points, hasLength(1));
  });
}
