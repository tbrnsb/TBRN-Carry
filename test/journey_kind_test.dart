import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  group('the kind is stored, not guessed', () {
    test('a new record is a journey and round-trips as one', () {
      final journey = Journey(origin: 'Kathmandu', destination: 'Pokhara');

      expect(
        journey.kind,
        JourneyKind.journey,
        reason: 'the short form is the default the user starts from',
      );
      expect(Journey.fromJson(journey.toJson()).kind, JourneyKind.journey);
      expect(journey.toJson()['kind'], 'journey');
    });

    test('a trip round-trips as a trip', () {
      final trip = Journey(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        kind: JourneyKind.trip,
      );

      expect(Journey.fromJson(trip.toJson()).kind, JourneyKind.trip);
      expect(trip.toJson()['kind'], 'trip');
    });

    test('a record written before kind existed reads back as a trip', () {
      final legacy = Journey(
        origin: 'Kathmandu',
        destination: 'Pokhara',
      ).toJson()..remove('kind');

      // Existing records already carry participants, packing and settlement.
      // Calling them journeys would hide features they have, so the migration
      // is the mirror of the constructor default on purpose.
      expect(Journey.fromJson(legacy).kind, JourneyKind.trip);
    });

    test('an unknown kind reads as a trip rather than failing the load', () {
      final broken = Journey(
        origin: 'Kathmandu',
        destination: 'Pokhara',
      ).toJson()..['kind'] = 'expedition';

      expect(Journey.fromJson(broken).kind, JourneyKind.trip);
    });
  });

  group('the suggestion never forces the switch', () {
    test('two calendar days apart reads as a long trip', () {
      expect(
        looksLikeLongTrip(
          start: DateTime(2026, 3, 1, 9),
          end: DateTime(2026, 3, 3, 18),
        ),
        isTrue,
      );
    });

    test('a same-day outing does not', () {
      expect(
        looksLikeLongTrip(
          start: DateTime(2026, 3, 1, 9),
          end: DateTime(2026, 3, 1, 18),
        ),
        isFalse,
      );
    });

    test('an open-ended plan offers nothing to judge', () {
      expect(looksLikeLongTrip(start: DateTime(2026, 3, 1, 9)), isFalse);
    });

    test('packing something or bringing somebody reads as a trip', () {
      final start = DateTime(2026, 3, 1, 9);
      final end = DateTime(2026, 3, 1, 18);

      expect(looksLikeLongTrip(start: start, end: end, items: 1), isTrue);
      expect(
        looksLikeLongTrip(start: start, end: end, participants: 1),
        isTrue,
      );
    });
  });

  group('the next stop', () {
    test('skips the origin and is the destination on a fresh route', () {
      final journey = Journey(origin: 'Kathmandu', destination: 'Pokhara');

      expect(journey.nextStop?.name, 'Pokhara');
    });

    test('moves to the first unarrived waypoint', () {
      final base = Journey(origin: 'Kathmandu', destination: 'Pokhara');
      final route = base.sortedStops;
      final journey = base.copyWith(
        stops: [
          route[0].copyWith(arrivedAt: DateTime(2026, 3, 1, 9)),
          JourneyStop(
            journeyId: base.id,
            role: JourneyStopRole.waypoint,
            name: 'Chitwan',
            order: 1,
          ),
          route[1].copyWith(order: 2),
        ],
      );

      expect(journey.nextStop?.name, 'Chitwan');
    });

    test('is null once every stop has been reached', () {
      final journey = Journey(origin: 'Kathmandu', destination: 'Pokhara');
      final route = journey.sortedStops;
      final allArrived = journey.copyWith(
        stops: [
          route[0].copyWith(arrivedAt: DateTime(2026, 3, 1, 9)),
          route[1].copyWith(arrivedAt: DateTime(2026, 3, 1, 18)),
        ],
      );

      expect(allArrived.nextStop, isNull);
    });
  });

  group('creation stores the kind the user chose', () {
    test('a draft created as a trip stays a trip after it starts', () async {
      final journeys = JourneyProvider();

      final draft = await journeys.createDraft(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        kind: JourneyKind.trip,
      );
      expect(draft.kind, JourneyKind.trip);

      final started = await journeys.startDraft(draft.id);
      expect(started?.kind, JourneyKind.trip);
      expect(journeys.journeys.single.kind, JourneyKind.trip);
    });

    test('a journey started directly carries the kind it was given', () async {
      final journeys = JourneyProvider();

      await journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Bhaktapur',
        kind: JourneyKind.journey,
      );

      expect(journeys.journeys.single.kind, JourneyKind.journey);
    });
  });
}
