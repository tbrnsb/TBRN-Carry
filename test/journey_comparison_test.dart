import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/journey_comparison.dart';

Journey _trip() {
  final journey = Journey(
    id: 'trip-compare',
    origin: 'Home',
    destination: 'Lake',
    startTime: DateTime(2026, 12, 12, 8),
  );
  return journey.copyWith(
    stops: [
      JourneyStop(
        journeyId: journey.id,
        role: JourneyStopRole.origin,
        name: 'Home',
        order: 0,
        arrivedAt: DateTime(2026, 12, 12, 8),
        departedAt: DateTime(2026, 12, 12, 8, 5),
      ),
      JourneyStop(
        journeyId: journey.id,
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
        arrivedAt: DateTime(2026, 12, 12, 9),
        departedAt: DateTime(2026, 12, 12, 9, 20),
      ),
      JourneyStop(
        journeyId: journey.id,
        role: JourneyStopRole.waypoint,
        name: 'Riverside',
        order: 2,
        arrivedAt: DateTime(2026, 12, 12, 10),
        departedAt: DateTime(2026, 12, 12, 10, 10),
      ),
      JourneyStop(
        journeyId: journey.id,
        role: JourneyStopRole.destination,
        name: 'Lake',
        order: 3,
        arrivedAt: DateTime(2026, 12, 12, 11),
      ),
    ],
  );
}

TrackPoint _point(double lat, DateTime at) =>
    TrackPoint(latitude: lat, longitude: 85.30, at: at);

void main() {
  group('comparing any two stops', () {
    test('a normal trip reports elapsed, intermediates, dwell and moving', () {
      final journey = _trip();
      final home = journey.displayRouteStops[0];
      final lake = journey.displayRouteStops[3];
      final track = JourneyTrack(
        journeyId: journey.id,
        points: [
          // Before the interval: excluded.
          _point(27.690, DateTime(2026, 12, 12, 8)),
          _point(27.700, DateTime(2026, 12, 12, 8, 30)),
          _point(27.701, DateTime(2026, 12, 12, 9, 30)),
          _point(27.702, DateTime(2026, 12, 12, 10, 30)),
          _point(27.703, DateTime(2026, 12, 12, 11)),
          // After the interval: excluded.
          _point(27.900, DateTime(2026, 12, 12, 12)),
        ],
        updatedAt: DateTime(2026, 12, 12, 12),
      );
      final expectedDistance = JourneyTrack(
        journeyId: 'expected',
        points: track.points.sublist(1, 5),
        updatedAt: track.updatedAt,
      ).distanceMeters;

      final result = compareJourneyStops(
        journey,
        track,
        fromStopId: home.id,
        toStopId: lake.id,
      );

      expect(result.hasError, isFalse);
      expect(result.fromLabel, 'Home');
      expect(result.toLabel, 'Lake');
      expect(result.start, DateTime(2026, 12, 12, 8, 5));
      expect(result.end, DateTime(2026, 12, 12, 11));
      expect(result.elapsed, const Duration(hours: 2, minutes: 55));
      expect(result.intermediateStops.map((s) => s.name), [
        'Junction',
        'Riverside',
      ]);
      expect(result.dwell, const Duration(minutes: 30));
      expect(result.moving, const Duration(hours: 2, minutes: 25));
      expect(result.distanceMeters, closeTo(expectedDistance, 0.001));
    });

    test('a folded Reached waypoint is not selectable and is not counted', () {
      final journey =
          Journey(
            id: 'trip-folded',
            origin: 'Home',
            destination: 'Riverside',
            startTime: DateTime(2026, 12, 12, 8),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-folded',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
                arrivedAt: DateTime(2026, 12, 12, 8),
              ),
              JourneyStop(
                journeyId: 'trip-folded',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
                arrivedAt: DateTime(2026, 12, 12, 10),
              ),
              JourneyStop(
                journeyId: 'trip-folded',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
                arrivedAt: DateTime(2026, 12, 12, 11),
              ),
            ],
          );

      final route = journey.displayRouteStops;
      expect(route.map((s) => s.name), ['Home', 'Riverside']);

      final ok = compareJourneyStops(
        journey,
        null,
        fromStopId: route[0].id,
        toStopId: route[1].id,
      );
      expect(ok.hasError, isFalse);
      expect(ok.intermediateStops, isEmpty);
      expect(ok.distanceMeters, isNull);

      final foldedId = journey.stops[1].id;
      final hidden = compareJourneyStops(
        journey,
        null,
        fromStopId: foldedId,
        toStopId: route[1].id,
      );
      expect(hidden.hasError, isTrue);
      expect(hidden.error, contains('on this trip'));
    });

    test('no recorded track never invents a distance', () {
      final journey = _trip();
      final route = journey.displayRouteStops;

      final result = compareJourneyStops(
        journey,
        JourneyTrack(
          journeyId: journey.id,
          points: const [],
          updatedAt: DateTime(2026, 12, 12, 11),
        ),
        fromStopId: route[0].id,
        toStopId: route[3].id,
      );

      expect(result.hasError, isFalse);
      expect(result.distanceMeters, isNull);
    });

    test('a single point in the interval is still no path', () {
      final journey = _trip();
      final route = journey.displayRouteStops;

      final result = compareJourneyStops(
        journey,
        JourneyTrack(
          journeyId: journey.id,
          points: [_point(27.7, DateTime(2026, 12, 12, 9, 30))],
          updatedAt: DateTime(2026, 12, 12, 9, 30),
        ),
        fromStopId: route[0].id,
        toStopId: route[3].id,
      );

      expect(result.distanceMeters, isNull);
    });

    test('same, unknown and reversed choices are rejected clearly', () {
      final journey = _trip();
      final route = journey.displayRouteStops;
      final home = route[0];
      final lake = route[3];

      final same = compareJourneyStops(
        journey,
        null,
        fromStopId: home.id,
        toStopId: home.id,
      );
      expect(same.hasError, isTrue);
      expect(same.error, contains('different'));

      final unknown = compareJourneyStops(
        journey,
        null,
        fromStopId: home.id,
        toStopId: 'not-a-stop',
      );
      expect(unknown.hasError, isTrue);
      expect(unknown.error, contains('on this trip'));

      final reversed = compareJourneyStops(
        journey,
        null,
        fromStopId: lake.id,
        toStopId: home.id,
      );
      expect(reversed.hasError, isTrue);
      expect(reversed.error, contains('earlier'));
    });

    test('a trip with fewer than two stops refuses to compare', () {
      final journey = Journey(
        id: 'trip-one',
        startTime: DateTime(2026, 12, 12, 8),
        stops: [
          JourneyStop(
            journeyId: 'trip-one',
            role: JourneyStopRole.origin,
            name: 'Only',
            order: 0,
          ),
        ],
      );

      final result = compareJourneyStops(
        journey,
        null,
        fromStopId: journey.stops.single.id,
        toStopId: journey.stops.single.id,
      );

      expect(result.hasError, isTrue);
      expect(result.error, contains('at least two'));
    });

    test('an open intermediate dwell runs to the supplied now', () {
      final journey = _trip().copyWith(
        stops: [
          JourneyStop(
            journeyId: 'trip-compare',
            role: JourneyStopRole.origin,
            name: 'Home',
            order: 0,
            arrivedAt: DateTime(2026, 12, 12, 8),
            departedAt: DateTime(2026, 12, 12, 8, 5),
          ),
          JourneyStop(
            journeyId: 'trip-compare',
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            order: 1,
            arrivedAt: DateTime(2026, 12, 12, 9),
            atStop: true,
          ),
          JourneyStop(
            journeyId: 'trip-compare',
            role: JourneyStopRole.destination,
            name: 'Lake',
            order: 2,
            arrivedAt: DateTime(2026, 12, 12, 10),
          ),
        ],
      );

      final result = compareJourneyStops(
        journey,
        null,
        fromStopId: journey.displayRouteStops[0].id,
        toStopId: journey.displayRouteStops[2].id,
        now: DateTime(2026, 12, 12, 9, 45),
      );

      expect(result.dwell, const Duration(minutes: 45));
      expect(result.moving, const Duration(minutes: 70));
    });
  });
}
