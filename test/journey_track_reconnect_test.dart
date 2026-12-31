import 'dart:async';

import 'package:clock/clock.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

final _start = DateTime(2025, 12, 12, 9);
DateTime _at(int seconds) => _start.add(Duration(seconds: seconds));

class _TrackStorage implements StorageService {
  final tracks = <String, JourneyTrack>{};

  @override
  Future<List<JourneyTrack>> getAllJourneyTracks() async =>
      tracks.values.toList();

  @override
  Future<void> saveJourneyTrack(JourneyTrack track) async {
    tracks[track.journeyId] = track;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Harness {
  final storage = _TrackStorage();
  final feeds = <StreamController<Position>>[];
  final journey = Journey(
    id: 'route',
    origin: 'Brindlecombe',
    destination: 'Nella Ford',
    startTime: _start,
  );
  bool locationEnabled = true;
  LocationPermission permission = LocationPermission.always;
  int permissionChecks = 0;

  late final provider = JourneyTrackProvider(
    storage: storage,
    positionStreamFactory: (_) {
      final feed = StreamController<Position>.broadcast(sync: true);
      feeds.add(feed);
      return feed.stream;
    },
    serviceEnabledCheck: () async => locationEnabled,
    permissionCheck: () async {
      permissionChecks++;
      return permission;
    },
  );

  void fix(int seconds, {double accuracy = 5}) {
    feeds.last.add(
      Position(
        latitude: 27.7 + seconds / 100000,
        longitude: 85.3,
        timestamp: _at(seconds),
        accuracy: accuracy,
        altitude: 0,
        altitudeAccuracy: 10,
        heading: 0,
        headingAccuracy: 0,
        speed: 1,
        speedAccuracy: 1,
      ),
    );
  }

  Future<void> sync({bool resumed = false, bool enabled = true}) =>
      provider.sync(activeJourney: journey, enabled: enabled, resumed: resumed);

  Future<void> dispose() async {
    provider.dispose();
    for (final feed in feeds) {
      if (!feed.isClosed) await feed.close();
    }
  }
}

void main() {
  testWidgets('a closed stream reconnects once and keeps the break', (
    tester,
  ) async {
    final h = _Harness();
    try {
      await h.sync();
      h.fix(0);
      h.fix(5);
      await h.feeds.single.close();
      await h.provider.flush();

      expect(h.provider.status, TrackStatus.error);
      expect(h.storage.tracks['route']!.gaps.single.isOpen, isTrue);
      await tester.pump(const Duration(seconds: 4));
      expect(h.feeds, hasLength(1));
      await tester.pump(const Duration(seconds: 1));
      expect(h.feeds, hasLength(2));
      expect(h.feeds.where((feed) => feed.hasListener), hasLength(1));

      h.fix(15);
      h.fix(20);
      await h.provider.flush();
      final track = h.storage.tracks['route']!;
      expect(track.gaps.single.reason, 'interrupted');
      expect(track.gaps.single.fromAt, _at(5));
      expect(track.gaps.single.toAt, _at(15));
      expect(track.segments().map((leg) => leg.length), [2, 2]);
      expect(h.provider.status, TrackStatus.tracking);
    } finally {
      await h.dispose();
    }
  });

  testWidgets('resume detects a quiet stream before its delayed timer', (
    tester,
  ) async {
    final h = _Harness();
    var now = _start;
    await withClock(Clock(() => now), () async {
      try {
        await h.sync();
        h.fix(0);
        h.fix(50, accuracy: 150);
        await h.provider.flush();

        // Wall time advanced while the app's event loop was suspended.
        now = _at(80);
        await h.sync(resumed: true);
        await h.provider.flush();
        expect(h.feeds.single.hasListener, isFalse);
        expect(
          h.storage.tracks['route']!.gaps.single.reason,
          'signal unavailable',
        );

        await tester.pump(const Duration(seconds: 5));
        expect(h.feeds, hasLength(2));
        h.fix(85);
        await h.provider.flush();
        final track = h.storage.tracks['route']!;
        expect(track.gaps.single.toAt, _at(85));
        expect(track.distanceMeters, 0);
      } finally {
        await h.dispose();
      }
    });
  });

  testWidgets(
    'a manual stop cancels a pending retry and rejects cached fixes',
    (tester) async {
      final h = _Harness();
      try {
        await h.sync();
        await h.feeds.single.close();
        await h.provider.pauseForStop(
          journeyId: h.journey.id,
          stopId: 'manual-stop',
          at: _at(5),
        );
        await tester.pump(const Duration(minutes: 2));
        expect(h.feeds, hasLength(1));
        expect(h.provider.isTracking, isFalse);

        await h.provider.resumeFromStop(at: _at(125));
        h.fix(100);
        h.fix(130);
        await h.provider.flush();
        expect(h.storage.tracks['route']!.points.single.at, _at(130));

        await h.feeds.last.close();
        await h.sync(enabled: false);
        await tester.pump(const Duration(minutes: 2));
        expect(h.feeds, hasLength(2));
        expect(h.provider.isTracking, isFalse);
      } finally {
        await h.dispose();
      }
    },
  );

  testWidgets('a denied retry waits for permission to change on resume', (
    tester,
  ) async {
    final h = _Harness();
    try {
      await h.sync();
      h.permission = LocationPermission.denied;
      await h.feeds.single.close();
      await tester.pump(const Duration(seconds: 5));
      expect(h.provider.status, TrackStatus.permissionDenied);
      expect(h.permissionChecks, 2);

      await tester.pump(const Duration(minutes: 2));
      expect(h.permissionChecks, 2);
      expect(h.feeds, hasLength(1));

      h.permission = LocationPermission.always;
      await h.sync(resumed: true);
      expect(h.provider.isTracking, isTrue);
      expect(h.feeds, hasLength(2));
    } finally {
      await h.dispose();
    }
  });

  testWidgets('an automatic stop retries only its departure feed', (
    tester,
  ) async {
    final h = _Harness();
    final fixes = <DateTime>[];
    final listener = h.provider.positions.listen(
      (fix) => fixes.add(fix.timestamp),
    );
    try {
      await h.sync();
      h.fix(0);
      await h.provider.pauseForStop(
        journeyId: h.journey.id,
        stopId: 'automatic-stop',
        at: _at(5),
        watchDeparture: true,
      );
      h.locationEnabled = false;
      h.feeds.single.addError(StateError('Location unavailable'));
      await tester.pump(const Duration(seconds: 5));
      expect(h.provider.status, TrackStatus.serviceDisabled);
      expect(h.feeds, hasLength(1));

      h.locationEnabled = true;
      await tester.pump(const Duration(seconds: 10));
      expect(h.provider.status, TrackStatus.paused);
      expect(h.feeds, hasLength(2));
      h.fix(25);
      await tester.pump();

      final track = h.storage.tracks['route']!;
      expect(track.points.single.at, _at(0));
      expect(track.gaps.single.isOpen, isTrue);
      expect(fixes, [_at(0), _at(25)]);
    } finally {
      await Future<void>.value(listener.cancel());
      await h.dispose();
    }
  });
}
