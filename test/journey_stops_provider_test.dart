import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('a legacy journey is migrated on first read', () {
    Future<void> seedLegacyJourney(Map<String, dynamic> journey) async {
      StorageService(); // opens the boxes through initTestStorage paths
      final box = await Hive.openBox<Map>(StorageService.journeysBox);
      await box.put(journey['id'] as String, journey);
    }

    test(
      'endpoint stops are created from the legacy strings and saved',
      () async {
        await seedLegacyJourney({
          'id': 'trip-1',
          'destination': 'Pokhara',
          'origin': 'Kathmandu',
          'notes': 'Weekend',
          'items': <String>[],
          'startTime': DateTime(2026, 10, 1, 8).toIso8601String(),
          'completed': 0,
          'createdAt': DateTime(2026, 10, 1).toIso8601String(),
          'updatedAt': DateTime(2026, 10, 1).toIso8601String(),
        });

        final provider = JourneyProvider();
        await provider.loadJourneys();

        final loaded = provider.getJourneyById('trip-1');
        expect(loaded, isNotNull);
        expect(loaded!.stops.length, 2);
        expect(loaded.stops[0].role, JourneyStopRole.origin);
        expect(loaded.stops[0].name, 'Kathmandu');
        expect(loaded.stops[1].name, 'Pokhara');
        // Old data survived the trip.
        expect(loaded.notes, 'Weekend');

        // AND SAVED, so the stop ids do not churn between loads — an expense
        // assigned to a minted-on-load stop would dangle on the next one.
        final storedNow = await StorageService().getJourney('trip-1');
        expect(storedNow!.stops.length, 2);

        // A second read sees the SAME ids: no re-minting.
        final provider2 = JourneyProvider();
        await provider2.loadJourneys();
        final again = provider2.getJourneyById('trip-1');
        expect(again!.stops[0].id, loaded.stops[0].id);
        expect(again.stops[1].id, loaded.stops[1].id);
      },
    );

    test('a legacy record with blank names still gets its endpoints', () async {
      await seedLegacyJourney({
        'id': 'trip-2',
        'destination': '',
        'origin': '',
        'startTime': DateTime(2026, 10, 1, 8).toIso8601String(),
        'completed': 0,
        'createdAt': DateTime(2026, 10, 1).toIso8601String(),
        'updatedAt': DateTime(2026, 10, 1).toIso8601String(),
      });

      final provider = JourneyProvider();
      await provider.loadJourneys();

      final loaded = provider.getJourneyById('trip-2');
      expect(loaded!.stops.map((s) => s.name), ['Start', 'Destination']);
    });
  });

  group('stop CRUD on the provider', () {
    Future<(JourneyProvider, Journey)> routedTrip() async {
      final provider = JourneyProvider();
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );
      await provider.addJourney(journey);
      return (provider, journey);
    }

    test(
      'a stop is added between any two stops and the route renumbers',
      () async {
        final (provider, journey) = await routedTrip();

        final stop = await provider.addStop(
          journey.id,
          'Junction',
          notes: 'Fuel fetched here',
        );

        final route = provider.getJourneyById(journey.id)!.sortedStops;
        expect(route.length, 3);
        // A waypoint slots in BEFORE the destination by default.
        expect(route[1].name, 'Junction');
        expect(route[1].role, JourneyStopRole.waypoint);
        expect(route[1].notes, 'Fuel fetched here');
        expect(route[1].id, stop!.id);
        expect(route.map((s) => s.order), [0, 1, 2]);
        // Endpoints are still what they were.
        expect(provider.getJourneyById(journey.id)!.origin, 'Kathmandu');
        expect(provider.getJourneyById(journey.id)!.destination, 'Pokhara');
      },
    );

    test('a stop can be pinned right after a given one', () async {
      final (provider, journey) = await routedTrip();
      final junction = await provider.addStop(journey.id, 'Junction');

      final pass = await provider.addStop(
        journey.id,
        'The pass',
        afterStopId: junction!.id,
      );

      final route = provider.getJourneyById(journey.id)!.sortedStops;
      expect(route.map((s) => s.name), [
        'Kathmandu',
        'Junction',
        'The pass',
        'Pokhara',
      ]);
      expect(pass!.order, 2);
    });

    test('a stop can be edited without losing its identity', () async {
      final (provider, journey) = await routedTrip();
      final stop = await provider.addStop(journey.id, 'Junction');

      await provider.updateStop(
        journey.id,
        stop!.id,
        name: 'Junction Bazaar',
        legNote: 'Narrow drift, mind the cliff',
      );

      final route = provider.getJourneyById(journey.id)!.sortedStops;
      final edited = route[1];
      expect(edited.name, 'Junction Bazaar');
      expect(edited.legNote, 'Narrow drift, mind the cliff');
      expect(edited.id, stop.id);
    });

    test('a waypoint deletes, endpoints refuse', () async {
      final (provider, journey) = await routedTrip();
      final stop = await provider.addStop(journey.id, 'Junction');

      // Endpoints first: the refuses are visible.
      await provider.deleteStop(
        journey.id,
        provider.getJourneyById(journey.id)!.stops[0].id,
      );
      expect(provider.getJourneyById(journey.id)!.stops.length, 3);
      await provider.deleteStop(
        journey.id,
        provider.getJourneyById(journey.id)!.sortedStops.last.id,
      );
      expect(provider.getJourneyById(journey.id)!.stops.length, 3);

      await provider.deleteStop(journey.id, stop!.id);
      final route = provider.getJourneyById(journey.id)!.sortedStops;
      expect(route.length, 2);
      expect(route.map((s) => s.order), [0, 1]);
    });

    test('a stop moves up and down, endpoints do not', () async {
      final (provider, journey) = await routedTrip();
      await provider.addStop(journey.id, 'First');
      await provider.addStop(journey.id, 'Second');

      final route1 = provider.getJourneyById(journey.id)!.sortedStops;
      final firstId = route1[1].id;

      // Down first, then back up: the moves cancel.
      await provider.moveStop(journey.id, firstId, down: true);
      expect(
        provider.getJourneyById(journey.id)!.sortedStops.map((s) => s.name),
        ['Kathmandu', 'Second', 'First', 'Pokhara'],
      );

      // Move "First" back up by delivering it to its old slot.
      await provider.moveStop(journey.id, firstId, down: false);
      expect(
        provider.getJourneyById(journey.id)!.sortedStops.map((s) => s.name),
        ['Kathmandu', 'First', 'Second', 'Pokhara'],
      );

      // Origins refuse to move.
      final originId = provider.getJourneyById(journey.id)!.stops[0].id;
      await provider.moveStop(journey.id, originId, down: true);
      expect(
        provider.getJourneyById(journey.id)!.sortedStops.map((s) => s.name),
        ['Kathmandu', 'First', 'Second', 'Pokhara'],
      );
    });

    test('marking arrived stamps the clock on that stop only', () async {
      final (provider, journey) = await routedTrip();
      final stop = await provider.addStop(journey.id, 'Junction');

      await provider.markArrived(journey.id, stop!.id);

      final route = provider.getJourneyById(journey.id)!.sortedStops;
      expect(route[1].arrivedAt, isNotNull);
      expect(route[0].arrivedAt, isNull);
      expect(route[2].arrivedAt, isNull);
    });

    test('a UTC arrival is saved in local time without moving', () async {
      final (provider, journey) = await routedTrip();
      final stop = await provider.addStop(journey.id, 'Junction');
      final utc = DateTime.utc(2026, 11, 29, 4, 15);

      await provider.markArrived(journey.id, stop!.id, arrival: utc);

      final saved = provider
          .getJourneyById(journey.id)!
          .sortedStops[1]
          .arrivedAt!;
      expect(saved.isUtc, isFalse);
      expect(saved, utc.toLocal());
      expect(saved.isAtSameMomentAs(utc), isTrue);
    });
  });

  group('manual notes in the journey log', () {
    test('a note is added and can be deleted', () async {
      final provider = JourneyProvider();
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );
      await provider.addJourney(journey);

      final note = await provider.addLogNote(journey.id, 'Snacks at the pass');
      expect(note, isNotNull);

      final withNote = provider.getJourneyById(journey.id)!;
      expect(withNote.logNotes.length, 1);
      expect(withNote.logNotes[0].text, 'Snacks at the pass');
      expect(withNote.logNotes[0].createdAt, isNotNull);

      await provider.deleteLogNote(journey.id, note!.id);
      expect(provider.getJourneyById(journey.id)!.logNotes, isEmpty);
    });

    test('an empty note is refused rather than secreted', () async {
      final provider = JourneyProvider();
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );
      await provider.addJourney(journey);

      final note = await provider.addLogNote(journey.id, '   ');
      expect(note, isNull);
      expect(provider.getJourneyById(journey.id)!.logNotes, isEmpty);
    });
  });

  group('stop ids ride along everything that already works', () {
    test(
      'a leg-assigned expense survives the trip being saved again',
      () async {
        final provider = JourneyProvider();
        final journey = Journey(
          destination: 'Pokhara',
          origin: 'Kathmandu',
          startTime: DateTime(2026, 10, 1, 8),
        );
        await provider.addJourney(journey);
        final stop = await provider.addStop(journey.id, 'Junction');
        final stopId = stop!.id;

        // The trip is saved (e.g. a participant added) after the expense was
        // assigned: the expense keeps its leg.
        final expense = Expense(
          amount: 120,
          category: ExpenseCategory.food,
          description: 'Lunch on the road',
          journeyId: journey.id,
          journeyStopId: stopId,
          date: DateTime(2026, 10, 1, 10),
        );
        await StorageService().addTransaction(expense);

        final renamed = provider
            .getJourneyById(journey.id)!
            .copyWith(destination: 'Pokhara Lakeside');
        await provider.updateJourney(renamed);
        // The trip edit kept the stop ids.
        final afterEdit = provider.getJourneyById(journey.id)!;
        expect(afterEdit.stops.map((s) => s.id), contains(stopId));

        // The transaction file round-trips the leg too.
        final stored = (await StorageService().getTransactionsByJourney(
          journey.id,
        )).whereType<Expense>().firstWhere((e) => e.id == expense.id);
        expect(stored.journeyStopId, stopId);
      },
    );
  });

  group('stop logging, departure and the current stop', () {
    Future<(JourneyProvider, Journey)> tripWithWaypoint() async {
      final provider = JourneyProvider();
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );
      await provider.addJourney(journey);
      await provider.addStop(journey.id, 'Junction');
      return (provider, journey);
    }

    test('adding a stop stamps when it was logged', () async {
      final before = DateTime.now();
      final (provider, journey) = await tripWithWaypoint();
      final after = DateTime.now();

      final stop = provider.getJourneyById(journey.id)!.sortedStops[1];
      expect(stop.loggedAt, isNotNull);
      expect(stop.loggedAt!.isBefore(before), isFalse);
      expect(stop.loggedAt!.isAfter(after), isFalse);
    });

    test('a caller may supply the log instant instead', () async {
      final (provider, journey) = await tripWithWaypoint();
      final logged = DateTime(2026, 9, 30, 23, 55);

      final added = await provider.addStop(
        journey.id,
        'Layover',
        afterStopId: provider.getJourneyById(journey.id)!.sortedStops[1].id,
        loggedAt: logged,
      );

      final saved = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == added!.id);
      expect(saved.loggedAt, logged);
    });

    test('an ordinary edit never rewrites the log or the departure', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
      await provider.markArrived(
        journey.id,
        waypoint.id,
        arrival: DateTime(2026, 10, 1, 12),
      );
      await provider.markDeparted(
        journey.id,
        waypoint.id,
        at: DateTime(2026, 10, 1, 12, 30),
      );
      final before = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);

      await provider.updateStop(
        journey.id,
        waypoint.id,
        name: 'Junction Bazaar',
        notes: 'Tea and fuel',
        arrivedAt: DateTime(2026, 10, 1, 12, 5),
      );

      final edited = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(edited.name, 'Junction Bazaar');
      expect(edited.loggedAt, before.loggedAt);
      expect(edited.departedAt, before.departedAt);
    });

    test('clearing coordinates keeps the log and the arrival', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
      final arrived = DateTime(2026, 10, 1, 12);
      await provider.markArrived(journey.id, waypoint.id, arrival: arrived);
      await provider.updateStop(
        journey.id,
        waypoint.id,
        latitude: 27.7,
        longitude: 85.3,
      );
      final before = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);

      await provider.updateStop(
        journey.id,
        waypoint.id,
        clearCoordinates: true,
      );

      final cleared = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(cleared.latitude, isNull);
      expect(cleared.longitude, isNull);
      expect(cleared.arrivedAt, arrived);
      expect(cleared.loggedAt, before.loggedAt);
    });

    test('departing is stamped once, clamped to the arrival', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
      final arrived = DateTime(2026, 10, 1, 12);
      await provider.markArrived(journey.id, waypoint.id, arrival: arrived);

      // A correction that predates the arrival lands on the arrival itself.
      await provider.markDeparted(
        journey.id,
        waypoint.id,
        at: DateTime(2026, 10, 1, 11, 45),
      );
      var saved = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(saved.departedAt, arrived);
      expect(saved.dwellMinutes, 0);

      // A second departure is ignored, not moved.
      await provider.markDeparted(
        journey.id,
        waypoint.id,
        at: DateTime(2026, 10, 1, 13),
      );
      saved = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(saved.departedAt, arrived);
    });

    test('overlapping departures write exactly one departure', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
      final arrived = DateTime(2026, 10, 1, 12);
      await provider.markArrived(
        journey.id,
        waypoint.id,
        arrival: arrived,
        atStop: true,
      );

      // Two taps land before the first write finishes. They must not both read
      // `departedAt == null` and race; the first stamp is the only truth.
      final first = arrived.add(const Duration(minutes: 5));
      final second = arrived.add(const Duration(minutes: 9));
      await Future.wait([
        provider.markDeparted(journey.id, waypoint.id, at: first),
        provider.markDeparted(journey.id, waypoint.id, at: second),
      ]);

      final saved = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(saved.departedAt, first);
      expect(saved.atStop, isFalse);
      expect(saved.dwellMinutes, 5);

      final stored = await StorageService().getJourney(journey.id);
      final storedStop = stored!.sortedStops.firstWhere(
        (s) => s.id == waypoint.id,
      );
      expect(storedStop.departedAt, first);
    });

    test('departing an unreached stop does nothing', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];

      await provider.markDeparted(journey.id, waypoint.id);

      final saved = provider.getJourneyById(journey.id)!.sortedStops[1];
      expect(saved.departedAt, isNull);
    });

    test('updateStop can correct a departure explicitly', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
      await provider.markArrived(
        journey.id,
        waypoint.id,
        arrival: DateTime(2026, 10, 1, 12),
      );

      await provider.updateStop(
        journey.id,
        waypoint.id,
        departedAt: DateTime(2026, 10, 1, 12, 45),
      );

      final saved = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(saved.departedAt, DateTime(2026, 10, 1, 12, 45));
      expect(saved.dwellMinutes, 45);
    });

    test('a live arrival sets atStop; an old one does not', () async {
      final now = DateTime(2026, 12, 12, 9);
      await withClock(Clock.fixed(now), () async {
        final (liveProvider, liveJourney) = await tripWithWaypoint();
        final liveStop = liveProvider
            .getJourneyById(liveJourney.id)!
            .sortedStops[1];
        await liveProvider.markArrived(
          liveJourney.id,
          liveStop.id,
          arrival: now.subtract(const Duration(minutes: 2)),
        );
        final live = liveProvider
            .getJourneyById(liveJourney.id)!
            .sortedStops
            .firstWhere((s) => s.id == liveStop.id);
        expect(live.atStop, isTrue);
        expect(liveProvider.currentStopFor(liveJourney.id)!.id, liveStop.id);

        final (oldProvider, oldJourney) = await tripWithWaypoint();
        final oldStop = oldProvider
            .getJourneyById(oldJourney.id)!
            .sortedStops[1];
        await oldProvider.markArrived(
          oldJourney.id,
          oldStop.id,
          arrival: now.subtract(const Duration(days: 3)),
        );
        final old = oldProvider
            .getJourneyById(oldJourney.id)!
            .sortedStops
            .firstWhere((s) => s.id == oldStop.id);
        expect(old.atStop, isFalse);
        expect(oldProvider.currentStopFor(oldJourney.id), isNull);
      });
    });

    test('editing an arrival to a historical time clears atStop', () async {
      final now = DateTime(2026, 12, 12, 9);
      await withClock(Clock.fixed(now), () async {
        final (provider, journey) = await tripWithWaypoint();
        final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
        await provider.markArrived(
          journey.id,
          waypoint.id,
          arrival: now.subtract(const Duration(minutes: 1)),
        );
        expect(provider.currentStopFor(journey.id), isNotNull);

        await provider.updateStop(
          journey.id,
          waypoint.id,
          arrivedAt: now.subtract(const Duration(hours: 8)),
        );

        final saved = provider
            .getJourneyById(journey.id)!
            .sortedStops
            .firstWhere((s) => s.id == waypoint.id);
        expect(saved.arrivedAt, now.subtract(const Duration(hours: 8)));
        expect(saved.atStop, isFalse);
        expect(provider.currentStopFor(journey.id), isNull);
      });
    });

    test('clearing an arrival clears the live at-stop state', () async {
      final (provider, journey) = await tripWithWaypoint();
      final waypoint = provider.getJourneyById(journey.id)!.sortedStops[1];
      await provider.markArrived(
        journey.id,
        waypoint.id,
        arrival: DateTime(2026, 10, 1, 12),
        atStop: true,
      );
      expect(provider.currentStopFor(journey.id), isNotNull);

      await provider.updateStop(journey.id, waypoint.id, clearArrivedAt: true);

      final saved = provider
          .getJourneyById(journey.id)!
          .sortedStops
          .firstWhere((s) => s.id == waypoint.id);
      expect(saved.arrivedAt, isNull);
      expect(saved.atStop, isFalse);
      expect(provider.currentStopFor(journey.id), isNull);
    });

    test(
      'currentStopFor finds the stop being dwelt at, not a destination',
      () async {
        final (provider, journey) = await tripWithWaypoint();
        final route = provider.getJourneyById(journey.id)!.sortedStops;
        await provider.markArrived(
          journey.id,
          route[1].id,
          arrival: DateTime(2026, 10, 1, 12),
          atStop: true,
        );

        expect(provider.currentStopFor(journey.id)!.id, route[1].id);

        await provider.markDeparted(journey.id, route[1].id);
        expect(provider.currentStopFor(journey.id), isNull);

        // The destination arriving ends the trip; it never pauses the user.
        await provider.markArrived(
          journey.id,
          route[2].id,
          arrival: DateTime(2026, 10, 1, 18),
        );
        expect(provider.currentStopFor(journey.id), isNull);
      },
    );

    test('the origin left-stamp is not a dwell', () async {
      final (provider, journey) = await tripWithWaypoint();
      final origin = provider.getJourneyById(journey.id)!.sortedStops.first;
      await provider.markArrived(
        journey.id,
        origin.id,
        arrival: DateTime(2026, 10, 1, 8),
      );

      expect(provider.currentStopFor(journey.id), isNull);
    });

    test('reaching the destination ends the current-stop state', () async {
      final (provider, journey) = await tripWithWaypoint();
      final route = provider.getJourneyById(journey.id)!.sortedStops;
      await provider.markArrived(
        journey.id,
        route[1].id,
        arrival: DateTime(2026, 10, 1, 12),
        atStop: true,
      );
      expect(provider.currentStopFor(journey.id)!.id, route[1].id);

      await provider.markArrived(
        journey.id,
        route[2].id,
        arrival: DateTime(2026, 10, 1, 18),
      );

      expect(provider.currentStopFor(journey.id), isNull);
    });

    test('currentStopFor is null for a completed journey', () async {
      final (provider, journey) = await tripWithWaypoint();
      final route = provider.getJourneyById(journey.id)!.sortedStops;
      await provider.markArrived(
        journey.id,
        route[1].id,
        arrival: DateTime(2026, 10, 1, 12),
        atStop: true,
      );
      await provider.updateJourney(
        provider.getJourneyById(journey.id)!.copyWith(completed: true),
      );

      expect(provider.currentStopFor(journey.id), isNull);
    });
  });
}
