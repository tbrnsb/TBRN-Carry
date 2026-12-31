import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/widgets/place_autocomplete_field.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  setUpAll(initTestStorage);

  final storage = StorageService();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await storage.clear();
  });

  final home = Location(
    id: 'home',
    name: 'Home',
    latitude: 27.698764,
    longitude: 85.398743,
    description: '',
  );
  final museum = Location(
    id: 'museum',
    name: 'Museum',
    latitude: 27.719481,
    longitude: 85.298634,
    description: '',
  );

  test('only a unique, exact saved name binds typed endpoint text', () {
    expect(exactSavedPlaceMatch([home, museum], 'ho'), isNull);
    expect(exactSavedPlaceMatch([home, museum], ' HOME  '), same(home));
    expect(
      exactSavedPlaceMatch([home, home.copyWith(name: ' home ')], 'Home'),
      isNull,
    );
  });

  test('a trip name round-trips, and clearing it restores the route name', () {
    final original = Journey(origin: 'Home', destination: 'Museum');
    expect(Journey.fromJson(original.toJson()).title, 'Museum');
    final named = original.copyWith(customTitle: '   Sunday walk  ');
    final restored = Journey.fromJson(named.toJson());
    expect(restored.title, 'Sunday walk');
    expect(journeyRouteTitle(restored), 'Sunday walk');
    expect(
      journeyRouteTitle(restored.copyWith(customTitle: '')),
      'Home to Museum',
    );
    expect(
      Journey(isDraft: true, customTitle: 'A later plan').isEmptyDraft,
      isFalse,
    );
  });

  test(
    'endpoint renames preserve points and choosing a place replaces one pair',
    () async {
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await journeys.loadJourneys();
      final draft = await journeys.createDraft(
        originPlace: home,
        destinationPlace: museum,
      );
      expect(draft.sortedStops.first.locationId, home.id);
      expect(draft.sortedStops.last.longitude, museum.longitude);
      final active = (await journeys.startDraft(draft.id))!;
      final originId = active.sortedStops.first.id;
      final destinationId = active.sortedStops.last.id;
      final arrived = DateTime.now().subtract(const Duration(minutes: 1));
      await journeys.markArrived(active.id, destinationId, arrival: arrived);

      expect(
        await journeys.editJourneyIdentity(
          active.id,
          customTitle: 'Sunday walk',
          origin: 'Front door',
          destination: 'Meeting hall',
        ),
        isTrue,
      );
      final renamed = (await storage.getJourney(active.id))!;
      expect(renamed.title, 'Sunday walk');
      expect(renamed.origin, 'Front door');
      expect(renamed.destination, 'Meeting hall');
      expect(renamed.sortedStops.first.id, originId);
      expect(renamed.sortedStops.last.id, destinationId);
      expect(renamed.sortedStops.first.latitude, home.latitude);
      expect(renamed.sortedStops.last.locationId, museum.id);
      expect(renamed.sortedStops.last.arrivedAt, arrived);

      expect(
        await journeys.editJourneyIdentity(
          active.id,
          destination: 'Museum entrance',
          destinationPlace: home,
        ),
        isTrue,
      );
      final changed = (await storage.getJourney(active.id))!;
      expect(changed.destination, 'Museum entrance');
      expect(changed.sortedStops.last.id, destinationId);
      expect(changed.sortedStops.last.locationId, home.id);
      expect(changed.sortedStops.last.latitude, home.latitude);
      expect(changed.sortedStops.last.longitude, home.longitude);
      expect(changed.sortedStops.last.arrivedAt, isNull);
      expect(changed.forgottenEndDestination, isNull);

      await journeys.markArrived(active.id, destinationId);
      expect(
        await journeys.editJourneyIdentity(
          active.id,
          removeDestinationPin: true,
        ),
        isTrue,
      );
      final unpinned = (await storage.getJourney(active.id))!.sortedStops.last;
      expect(unpinned.id, destinationId);
      expect(unpinned.latitude, isNull);
      expect(unpinned.longitude, isNull);
      expect(unpinned.locationId, isNull);
      expect(unpinned.matchSavedPlace, isFalse);
      expect(unpinned.arrivedAt, isNull);
    },
  );

  test(
    'a later start keeps points by default and trims only when requested',
    () async {
      final start = DateTime.now().subtract(const Duration(hours: 1));
      final trip = Journey(
        startTime: start,
        origin: 'Home',
        destination: 'Museum',
        notes: 'Keep this note',
      );
      await storage.addJourney(trip);
      final later = start.add(const Duration(minutes: 5));
      final boundary = start.add(const Duration(minutes: 10));
      final next = start.add(const Duration(minutes: 15));
      TrackPoint point(DateTime at) =>
          TrackPoint(latitude: 27.7, longitude: 85.3, at: at);
      await storage.saveJourneyTrack(
        JourneyTrack(
          journeyId: trip.id,
          points: [point(start), point(later), point(boundary), point(next)],
          gaps: [
            TrackGap(fromAt: start, toAt: later),
            TrackGap(fromAt: later, toAt: next, stopId: 'stop', reason: 'stop'),
          ],
          updatedAt: next,
        ),
      );
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await journeys.loadJourneys();
      expect(await journeys.pointsBeforeStart(trip.id, later), 1);
      expect(await journeys.editJourneyStart(trip.id, later), isTrue);
      expect((await storage.getJourneyTrack(trip.id))!.points, hasLength(4));
      expect(
        await journeys.editJourneyStart(trip.id, boundary, trimEarlier: true),
        isTrue,
      );
      final stored = (await storage.getJourney(trip.id))!;
      final track = (await storage.getJourneyTrack(trip.id))!;
      expect(stored.startTime, boundary);
      expect(stored.notes, 'Keep this note');
      expect(track.points.map((point) => point.at), [boundary, next]);
      expect(track.gaps.single.fromAt, boundary);
      expect(track.gaps.single.toAt, next);
      expect(track.gaps.single.stopId, 'stop');
    },
  );

  test('a corrected start is bounded by the first recorded stop', () async {
    final start = DateTime.now().subtract(const Duration(hours: 1));
    final seeded = Journey(
      startTime: start,
      origin: 'Home',
      destination: 'Museum',
    );
    final trip = seeded.copyWith(
      stops: [
        seeded.stops.first.copyWith(arrivedAt: start, departedAt: start),
        seeded.stops.last,
      ],
    );
    await storage.addJourney(trip);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    await journeys.loadJourneys();
    final arrival = start.add(const Duration(minutes: 10));
    await journeys.addStop(trip.id, 'Junction', arrivedAt: arrival);
    await storage.addTransaction(
      Expense(
        amount: 100,
        category: ExpenseCategory.food,
        description: 'Tea',
        date: start.add(const Duration(minutes: 3)),
        journeyId: trip.id,
      ),
    );
    expect(await journeys.expensesBeforeStart(trip.id, arrival), 1);
    expect(
      await journeys.editJourneyStart(
        trip.id,
        arrival.add(const Duration(minutes: 1)),
      ),
      isFalse,
    );
    expect(
      await journeys.editJourneyStart(
        trip.id,
        arrival.add(const Duration(minutes: 1)),
        trimEarlier: true,
      ),
      isFalse,
    );
    expect((await storage.getJourney(trip.id))!.startTime, start);
    expect(await journeys.editJourneyStart(trip.id, arrival), isTrue);
    final origin = (await storage.getJourney(trip.id))!.sortedStops.first;
    expect(origin.arrivedAt, arrival);
    expect(origin.departedAt, arrival);
    expect(await journeys.expensesBeforeStart(trip.id, arrival), 1);
  });
}
