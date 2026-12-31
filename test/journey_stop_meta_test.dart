import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/utils/format.dart';

void main() {
  final today = DateTime(2026, 10, 1, 20);

  Journey tripWithStops(List<JourneyStop> stops, {DateTime? endTime}) {
    final journey = Journey(
      id: 'trip-meta',
      origin: 'Kathmandu',
      destination: 'Pokhara',
      startTime: DateTime(2026, 10, 1, 8),
      endTime: endTime,
    );
    return journey.copyWith(
      stops: [
        for (var i = 0; i < stops.length; i++) stops[i].copyWith(order: i),
      ],
    );
  }

  test('a non-origin stop names the leg from the previous display stop', () {
    final folded = JourneyStop(
      journeyId: 'trip-meta',
      role: JourneyStopRole.waypoint,
      name: 'Reached Pokhara',
      order: 1,
      arrivedAt: DateTime(2026, 10, 1, 10, 30),
    );
    final destination = JourneyStop(
      journeyId: 'trip-meta',
      role: JourneyStopRole.destination,
      name: 'Pokhara',
      order: 2,
      arrivedAt: DateTime(2026, 10, 1, 12),
    );
    final journey = tripWithStops([
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.origin,
        name: 'Kathmandu',
        order: 0,
        arrivedAt: DateTime(2026, 10, 1, 8),
      ),
      folded,
      destination,
    ]);

    // The display route folds the duplicate away; the leg is measured from the
    // previous stop that is actually SHOWN.
    final route = journey.displayRouteStops;
    expect(route.map((stop) => stop.name), ['Kathmandu', 'Pokhara']);
    final meta = stopMetaLabel(
      journey,
      route[1],
      previous: route[0],
      now: today,
    );
    expect(meta, contains('240 min from Kathmandu'));
    expect(meta, contains('Arrived ${AppFormat.time(destination.arrivedAt!)}'));
    expect(meta, isNot(contains('Reached Pokhara')));
  });

  test('a stop from another day carries its date', () {
    final journey = tripWithStops([
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.origin,
        name: 'Kathmandu',
        order: 0,
        arrivedAt: DateTime(2026, 10, 1, 8),
      ),
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
        arrivedAt: DateTime(2026, 10, 2, 9, 5),
      ),
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.destination,
        name: 'Pokhara',
        order: 2,
      ),
    ]);
    final route = journey.displayRouteStops;

    final meta = stopMetaLabel(
      journey,
      route[1],
      previous: route[0],
      now: today,
    );
    expect(meta, contains('2 Oct'));
    expect(meta, contains('9:05 AM'));
    // And the same-day origin stays time-only.
    expect(
      stopMetaLabel(journey, route[0], now: today),
      'Left ${AppFormat.time(route[0].arrivedAt!)}',
    );
  });

  test('a leg and a dwell are both stated', () {
    final arrived = DateTime(2026, 10, 1, 10, 15);
    final departed = arrived.add(const Duration(minutes: 45));
    final journey = tripWithStops([
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.origin,
        name: 'Kathmandu',
        order: 0,
        arrivedAt: DateTime(2026, 10, 1, 8),
      ),
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
        arrivedAt: DateTime(2026, 10, 1, 9, 5),
        departedAt: DateTime(2026, 10, 1, 9, 5),
      ),
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.waypoint,
        name: 'Tea stop',
        order: 2,
        arrivedAt: arrived,
        departedAt: departed,
      ),
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.destination,
        name: 'Pokhara',
        order: 3,
      ),
    ]);
    final route = journey.displayRouteStops;

    final meta = stopMetaLabel(
      journey,
      route[2],
      previous: route[1],
      now: today,
    );
    expect(
      meta,
      'Arrived ${AppFormat.time(arrived)} · '
      '70 min from Junction · 45 min here',
    );
  });

  test('the origin never claims a leg into itself', () {
    final journey = tripWithStops([
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.origin,
        name: 'Kathmandu',
        order: 0,
        arrivedAt: DateTime(2026, 10, 1, 8),
      ),
      JourneyStop(
        journeyId: 'trip-meta',
        role: JourneyStopRole.destination,
        name: 'Pokhara',
        order: 1,
      ),
    ]);
    final route = journey.displayRouteStops;
    expect(
      stopMetaLabel(journey, route[0], now: today),
      'Left ${AppFormat.time(DateTime(2026, 10, 1, 8))}',
    );
  });
}
