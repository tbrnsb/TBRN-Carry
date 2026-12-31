import 'package:flutter_test/flutter_test.dart';
import 'package:daily_companion/models/journey.dart';

void main() {
  group('duration', () {
    // The duration used to return 0 unless endTime was set, so an ACTIVE trip
    // read as "0m" -- a precise-looking wrong answer. It also meant the running
    // total across journeys under-reported by however long the user was away.
    test('a running trip counts up rather than reading zero', () {
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime.now().subtract(
          const Duration(hours: 6, minutes: 15),
        ),
      );

      expect(journey.isRunning, isTrue);
      expect(journey.durationMinutes, greaterThanOrEqualTo(375));
      expect(journey.durationText, isNot('0m'));
    });

    test('a trip that has just started says so', () {
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime.now(),
      );

      expect(journey.durationText, 'Just started');
    });

    test('a finished trip is no longer running', () {
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 8, 15, 8, 0),
        endTime: DateTime(2026, 8, 16, 18, 30),
        completed: true,
      );

      expect(journey.isRunning, isFalse);
      expect(journey.durationMinutes, 34 * 60 + 30);
      expect(journey.durationText, '1d 10h 30m');
    });

    test('days are used, so a week does not read as 168h', () {
      final journey = Journey(
        destination: 'Somewhere',
        origin: 'Here',
        startTime: DateTime(2026, 8, 1, 9, 0),
        endTime: DateTime(2026, 8, 8, 11, 0),
        completed: true,
      );

      expect(journey.durationText, '7d 2h');
    });

    test('a whole number of hours carries no trailing 0m', () {
      final journey = Journey(
        destination: 'Somewhere',
        origin: 'Here',
        startTime: DateTime(2026, 8, 1, 9, 0),
        endTime: DateTime(2026, 8, 1, 15, 0),
        completed: true,
      );

      expect(journey.durationText, '6h');
    });

    test('minutes are printed when nothing larger carries information', () {
      final journey = Journey(
        destination: 'Somewhere',
        origin: 'Here',
        startTime: DateTime(2026, 8, 1, 9, 0),
        endTime: DateTime(2026, 8, 1, 9, 45),
        completed: true,
      );

      expect(journey.durationText, '45m');
    });
  });

  group('Journey', () {
    test('serializes and restores a completed journey correctly', () {
      final journey = Journey(
        destination: 'Paris',
        origin: 'Kathmandu',
        notes: 'Weekend trip',
        items: const ['Passport', 'Charger'],
        startTime: DateTime(2026, 8, 15, 8, 0),
        endTime: DateTime(2026, 8, 16, 18, 30),
        completed: true,
      );

      final map = journey.toJson();
      final restored = Journey.fromJson(map);

      expect(restored.destination, 'Paris');
      expect(restored.origin, 'Kathmandu');
      expect(restored.notes, 'Weekend trip');
      expect(restored.items, ['Passport', 'Charger']);
      expect(restored.completed, isTrue);
      expect(restored.durationMinutes, 2070);
    });

    test('the route title names both ends, and falls back to title', () {
      final trip = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );
      expect(journeyRouteTitle(trip), 'Kathmandu to Pokhara');
      expect(trip.title, 'Pokhara', reason: 'the stored title is unchanged');

      // A record that lost both endpoint stops has only its title to offer.
      final untitled = Journey(
        startTime: DateTime(2026, 10, 1, 8),
        stops: [
          JourneyStop(
            journeyId: 'no-endpoints',
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            order: 0,
          ),
        ],
      );
      expect(untitled.origin, isEmpty);
      expect(untitled.destination, isEmpty);
      expect(journeyRouteTitle(untitled), untitled.title);
    });

    test('displayRouteStops folds a Reached X waypoint into the X stop', () {
      final at = DateTime(2026, 10, 1, 18, 57);
      final journey =
          Journey(
            id: 'merge',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime(2026, 10, 1, 8),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'merge',
                role: JourneyStopRole.origin,
                name: 'Kathmandu',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'merge',
                role: JourneyStopRole.waypoint,
                name: 'Reached  Pokhara',
                order: 1,
                arrivedAt: at,
              ),
              JourneyStop(
                journeyId: 'merge',
                role: JourneyStopRole.destination,
                name: 'Pokhara',
                order: 2,
              ),
            ],
          );

      final shown = journey.displayRouteStops;
      expect(shown.map((s) => s.name), ['Kathmandu', 'Pokhara']);
      expect(shown.last.arrivedAt, at);
      // The stored route is untouched: display never rewrites data.
      expect(journey.sortedStops, hasLength(3));
      expect(journey.sortedStops[1].arrivedAt, at);
    });

    test('the later of an own arrival and a folded waypoint is what shows', () {
      // THE SCREENSHOT. "Riverside" already had an 11:49 AM arrival; the auto
      // "Reached Riverside" waypoint that folds into it was stamped 8:57 PM at
      // the trip's end. The old rule only handed the waypoint time to a stop
      // with NO arrival, so the merged row showed nothing new at all.
      final storedAt = DateTime(2026, 11, 16, 11, 49);
      final reachedAt = DateTime(2026, 11, 16, 18, 57);
      final journey =
          Journey(
            id: 'merge-late',
            origin: 'Home',
            destination: 'Riverside',
            startTime: DateTime(2026, 11, 16, 8),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'merge-late',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
                arrivedAt: DateTime(2026, 11, 16, 8),
              ),
              JourneyStop(
                journeyId: 'merge-late',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
                arrivedAt: reachedAt,
              ),
              JourneyStop(
                journeyId: 'merge-late',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
                arrivedAt: storedAt,
              ),
            ],
          );

      final shown = journey.displayRouteStops;
      expect(shown.map((s) => s.name), ['Home', 'Riverside']);
      expect(shown.last.arrivedAt, reachedAt);
      // Display never rewrites data: the record still says 11:49 AM.
      expect(journey.sortedStops.last.arrivedAt, storedAt);

      // ONE arrival in the log for Riverside, at the time it shows.
      final arrivals = buildJourneyLog(
        journey,
        const [],
      ).where((e) => e.kind == JourneyLogKind.arrival).toList();
      expect(arrivals, hasLength(2));
      expect(arrivals.last.title, 'Arrived at Riverside');
      expect(arrivals.last.at, reachedAt);
    });

    test('a finished trip stamps its destination at the end when the '
        'Reached waypoint has no time of its own', () {
      // THE OWNER'S REAL RECORD. Home → "Reached Riverside" (never stamped) →
      // Riverside (never stamped), trip finished at 8:57 PM. The data has no
      // arrival for the place at all; the trip's end IS when it was reached.
      final startedAt = DateTime(2026, 11, 16, 11, 2);
      final endedAt = DateTime(2026, 11, 16, 20, 57);
      final journey =
          Journey(
            id: 'trip-real',
            origin: 'Home',
            destination: 'Riverside',
            startTime: startedAt,
            endTime: endedAt,
            completed: true,
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-real',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'trip-real',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
              ),
              JourneyStop(
                journeyId: 'trip-real',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
              ),
            ],
          );

      final shown = journey.displayRouteStops;
      expect(shown.map((s) => s.name), ['Home', 'Riverside']);
      expect(shown.last.arrivedAt, endedAt);

      // Display never rewrites data: the record still has no arrival on the
      // destination, and the duplicate waypoint is still stored.
      expect(journey.sortedStops, hasLength(3));
      expect(journey.sortedStops.last.arrivedAt, isNull);

      // ONE Riverside arrival in the log, at the end time, and no duplicate.
      final entries = buildJourneyLog(journey, const []);
      final arrivals = entries
          .where((e) => e.kind == JourneyLogKind.arrival)
          .toList();
      expect(arrivals, hasLength(1));
      expect(arrivals.single.title, 'Arrived at Riverside');
      expect(arrivals.single.at, endedAt);
      expect(entries.any((e) => e.title == 'Reached Riverside'), isFalse);
    });

    test('a running trip invents no arrival for a time-less Reached '
        'waypoint', () {
      // Same shape, still going: there is no end to borrow, and a guessed
      // arrival would tell the reader they were somewhere they have not said
      // they reached.
      final journey =
          Journey(
            id: 'trip-running',
            origin: 'Home',
            destination: 'Riverside',
            startTime: DateTime(2026, 11, 16, 11, 2),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'trip-running',
                role: JourneyStopRole.origin,
                name: 'Home',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'trip-running',
                role: JourneyStopRole.waypoint,
                name: 'Reached Riverside',
                order: 1,
              ),
              JourneyStop(
                journeyId: 'trip-running',
                role: JourneyStopRole.destination,
                name: 'Riverside',
                order: 2,
              ),
            ],
          );

      final shown = journey.displayRouteStops;
      expect(shown.map((s) => s.name), ['Home', 'Riverside']);
      expect(shown.last.arrivedAt, isNull);
      expect(
        buildJourneyLog(
          journey,
          const [],
        ).where((e) => e.kind == JourneyLogKind.arrival),
        isEmpty,
      );
    });

    test('the journey log carries one arrival, not the duplicate', () {
      final at = DateTime(2026, 10, 1, 18, 57);
      final journey =
          Journey(
            id: 'merge',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime(2026, 10, 1, 8),
          ).copyWith(
            stops: [
              JourneyStop(
                journeyId: 'merge',
                role: JourneyStopRole.origin,
                name: 'Kathmandu',
                order: 0,
              ),
              JourneyStop(
                journeyId: 'merge',
                role: JourneyStopRole.waypoint,
                name: 'Reached Pokhara',
                order: 1,
                arrivedAt: at,
              ),
              JourneyStop(
                journeyId: 'merge',
                role: JourneyStopRole.destination,
                name: 'Pokhara',
                order: 2,
              ),
            ],
          );

      final entries = buildJourneyLog(journey, const []);
      expect(entries.where((e) => e.kind == JourneyLogKind.arrival).length, 1);
      expect(
        entries.singleWhere((e) => e.kind == JourneyLogKind.arrival).title,
        'Arrived at Pokhara',
      );
    });
  });

  group('start reminder fields', () {
    test('default off with no lead', () {
      final journey = Journey(destination: 'Pokhara', origin: 'Kathmandu');

      expect(journey.startReminderEnabled, isFalse);
      expect(journey.startReminderLeadMinutes, isNull);
    });

    test('round-trip keeps enabled and lead', () {
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startReminderEnabled: true,
        startReminderLeadMinutes: 15,
      );

      final back = Journey.fromJson(journey.toJson());

      expect(back.startReminderEnabled, isTrue);
      expect(back.startReminderLeadMinutes, 15);
    });

    test('an old record without the keys loads off/null', () {
      final json = Journey(destination: 'Pokhara', origin: 'Kathmandu').toJson()
        ..remove('startReminderEnabled')
        ..remove('startReminderLeadMinutes');

      final back = Journey.fromJson(json);

      expect(
        back.startReminderEnabled,
        isFalse,
        reason: 'an absent key is off, never a surprise alarm',
      );
      expect(back.startReminderLeadMinutes, isNull);
    });

    test('copyWith writes both fields and can clear the lead', () {
      final journey = Journey(destination: 'Pokhara', origin: 'Kathmandu');

      final on = journey.copyWith(
        startReminderEnabled: true,
        startReminderLeadMinutes: 30,
      );
      expect(on.startReminderEnabled, isTrue);
      expect(on.startReminderLeadMinutes, 30);

      final off = on.copyWith(
        startReminderEnabled: false,
        clearStartReminderLead: true,
      );
      expect(off.startReminderEnabled, isFalse);
      expect(off.startReminderLeadMinutes, isNull);
    });
  });
}
