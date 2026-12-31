import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';

TrackPoint _point(double lat, DateTime at) =>
    TrackPoint(latitude: lat, longitude: 85.30, at: at);

void main() {
  group('track gaps in the stored path', () {
    test('a closed and an open gap survive a JSON round trip', () {
      final start = DateTime(2026, 12, 12, 9);
      final closed = DateTime(2026, 12, 12, 9, 20);
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [_point(27.70, start), _point(27.71, closed)],
        updatedAt: closed,
        gaps: [
          TrackGap(fromAt: start, toAt: closed, stopId: 'stop-1'),
          TrackGap(
            fromAt: DateTime(2026, 12, 12, 10),
            stopId: 'stop-2',
            reason: 'stop',
          ),
        ],
      );

      final restored = JourneyTrack.fromJson('trip', track.toJson())!;

      expect(restored.gaps, hasLength(2));
      expect(restored.gaps.first.fromAt, start);
      expect(restored.gaps.first.toAt, closed);
      expect(restored.gaps.first.stopId, 'stop-1');
      expect(restored.gaps.first.isOpen, isFalse);
      expect(restored.gaps.last.toAt, isNull);
      expect(restored.gaps.last.isOpen, isTrue);
      expect(restored.gaps.last.stopId, 'stop-2');
      expect(restored.gaps.last.reason, 'stop');
    });

    test('an old track with no gaps key loads with an empty list', () {
      final track = JourneyTrack.fromJson('trip', {
        'points': [
          {
            'latitude': 27.7,
            'longitude': 85.3,
            'at': '2026-12-12T09:00:00.000',
          },
        ],
        'updatedAt': '2026-12-12T09:00:00.000',
      });

      expect(track, isNotNull);
      expect(track!.gaps, isEmpty);
      expect(track.points, hasLength(1));
    });

    test('a malformed gap is dropped rather than failing the track', () {
      final track = JourneyTrack.fromJson('trip', {
        'points': const [],
        'gaps': [
          {'fromAt': 'not a date', 'stopId': 'stop-1'},
          {'fromAt': '2026-12-12T09:00:00.000', 'toAt': 'bad'},
        ],
      });

      expect(track!.gaps, hasLength(1));
      expect(track.gaps.single.toAt, isNull);
    });

    test('segments split exactly at a gap', () {
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [
          _point(27.700, DateTime(2026, 12, 12, 9)),
          _point(27.701, DateTime(2026, 12, 12, 9, 10)),
          _point(27.702, DateTime(2026, 12, 12, 9, 30)),
          _point(27.703, DateTime(2026, 12, 12, 9, 40)),
          _point(27.704, DateTime(2026, 12, 12, 10)),
        ],
        updatedAt: DateTime(2026, 12, 12, 10),
        gaps: [
          TrackGap(
            fromAt: DateTime(2026, 12, 12, 9, 10),
            toAt: DateTime(2026, 12, 12, 9, 30),
            stopId: 'stop-1',
          ),
          TrackGap(fromAt: DateTime(2026, 12, 12, 9, 40), stopId: 'stop-2'),
        ],
      );

      final segments = track.segments();

      expect(segments, hasLength(3));
      expect(segments[0], hasLength(2));
      expect(segments[1], hasLength(2));
      expect(segments[2], hasLength(1));
      expect(segments[0].last.at, DateTime(2026, 12, 12, 9, 10));
      expect(segments[1].first.at, DateTime(2026, 12, 12, 9, 30));
    });

    test('simplification never merges points across a gap', () {
      final gapFrom = DateTime(2026, 12, 12, 9, 5);
      final gapTo = DateTime(2026, 12, 12, 10);
      final points = <TrackPoint>[
        for (var i = 0; i < 40; i++)
          _point(27.700 + i * 0.0001, DateTime(2026, 12, 12, 9, i)),
        for (var i = 0; i < 40; i++)
          _point(27.800 + i * 0.0001, DateTime(2026, 12, 12, 10, i)),
      ];
      final track = JourneyTrack(
        journeyId: 'trip',
        points: points,
        updatedAt: DateTime(2026, 12, 12, 10, 40),
        gaps: [TrackGap(fromAt: gapFrom, toAt: gapTo, stopId: 'stop-1')],
      );

      final simplified = track.simplified(limit: 10);

      for (var i = 1; i < simplified.length; i++) {
        final previous = simplified[i - 1].at;
        final current = simplified[i].at;
        final straddles =
            previous.isBefore(gapFrom) && !current.isBefore(gapTo);
        expect(
          straddles,
          isFalse,
          reason:
              'simplification drew a straight line across the dwell from '
              '$previous to $current',
        );
      }
      // Both stretches survive the reduction, not just the first one.
      expect(simplified.any((p) => p.at.isBefore(gapFrom)), isTrue);
      expect(simplified.any((p) => !p.at.isBefore(gapTo)), isTrue);
    });

    test('distance inside an interval ignores points outside it and gaps', () {
      final points = [
        _point(27.7000, DateTime(2026, 12, 12, 9)),
        _point(27.7010, DateTime(2026, 12, 12, 9, 10)),
        _point(27.8000, DateTime(2026, 12, 12, 10)),
        _point(27.8010, DateTime(2026, 12, 12, 10, 10)),
      ];
      final track = JourneyTrack(
        journeyId: 'trip',
        points: points,
        updatedAt: DateTime(2026, 12, 12, 10, 10),
        gaps: [
          TrackGap(
            fromAt: DateTime(2026, 12, 12, 9, 10),
            toAt: DateTime(2026, 12, 12, 10),
            stopId: 'stop-1',
          ),
        ],
      );

      final expectedOneLeg = JourneyTrack(
        journeyId: 'expected',
        points: [points[0], points[1]],
        updatedAt: points[1].at,
      ).distanceMeters;

      expect(
        track.distanceMetersBetween(
          DateTime(2026, 12, 12, 9),
          DateTime(2026, 12, 12, 9, 10),
        ),
        closeTo(expectedOneLeg, 0.001),
      );
      // The dwell jump between 09:10 and 10:00 is not road.
      expect(
        track.distanceMetersBetween(
          DateTime(2026, 12, 12, 9),
          DateTime(2026, 12, 12, 10, 10),
        ),
        closeTo(expectedOneLeg * 2, 0.001),
      );
      expect(
        track.distanceMetersBetween(
          DateTime(2026, 12, 12, 9, 15),
          DateTime(2026, 12, 12, 9, 45),
        ),
        isNull,
      );
    });

    test('distance needs a continuous pair of fixes inside the interval', () {
      final start = DateTime(2025, 12, 12, 9);
      final resumed = start.add(const Duration(minutes: 20));
      final next = resumed.add(const Duration(seconds: 5));
      final track = JourneyTrack(
        journeyId: 'trip',
        points: [_point(27.7, start), _point(27.71, resumed)],
        gaps: [TrackGap(fromAt: start, toAt: resumed)],
        updatedAt: resumed,
      );

      expect(track.distanceMetersBetween(start, resumed), isNull);
      final stationary = track.withPoint(_point(27.71, next));
      expect(stationary.distanceMetersBetween(start, next), 0);
      expect(stationary.distanceMetersBetween(next, resumed), 0);
    });
  });
}
