import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';

void main() {
  group('a journey carries its stops', () {
    test('the constructor seeds an origin and a destination stop', () {
      final journey = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 1, 8),
      );

      expect(journey.stops.length, 2);
      expect(journey.stops[0].role, JourneyStopRole.origin);
      expect(journey.stops[0].name, 'Kathmandu');
      expect(journey.stops[0].order, 0);
      expect(journey.stops[1].role, JourneyStopRole.destination);
      expect(journey.stops[1].name, 'Pokhara');
      expect(journey.stops[1].order, 1);
      // Two DIFFERENT ids: a leg points at its END stop by id, so sharing one
      // id between the endpoints would make leg one and leg two the same leg.
      expect(journey.stops[0].id, isNot(journey.stops[1].id));
    });

    test('a blank name falls back to Start / Destination', () {
      final journey = Journey(
        destination: '',
        origin: '',
        startTime: DateTime(2026, 10, 1, 8),
      );

      expect(journey.stops[0].name, 'Start');
      expect(journey.stops[1].name, 'Destination');
    });

    test('origin and destination are READ from the endpoint stops', () {
      final journey = Journey(destination: 'Pokhara', origin: 'Kathmandu');
      final withWaypoint = Journey(
        destination: 'x-unused',
        origin: 'x-unused',
        stops: [
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.origin,
            name: 'Bukavu',
            order: 0,
          ),
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            order: 1,
          ),
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.destination,
            name: 'Goma',
            order: 2,
          ),
        ],
      );

      // The strings are derived, not stored: one source of truth or two.
      expect(withWaypoint.origin, 'Bukavu');
      expect(withWaypoint.destination, 'Goma');
      // And the legacy-shaped constructor still reads through it.
      expect(journey.origin, 'Kathmandu');
    });

    test(
      'renaming the origin stop changes the derived string and the file',
      () {
        final journey = Journey(destination: 'Pokhara', origin: 'Kathmandu');
        final renamed = journey.copyWith(origin: 'Patan');

        expect(renamed.origin, 'Patan');
        // The endpoint STOP was edited, not appended to.
        expect(renamed.stops.length, journey.stops.length);
        expect(renamed.stops[0].name, 'Patan');
        // A 1.2.0 reader of the same record still gets the new name.
        expect(renamed.toJson()['origin'], 'Patan');
        expect(renamed.toJson()['destination'], 'Pokhara');
        // Identity: the untouched pieces (id, notes) came along.
        expect(renamed.id, journey.id);
      },
    );
  });

  group('stops travel through the file and back', () {
    test('a stop round-trips with every field it owns', () {
      final stop = JourneyStop(
        id: 'stop-1',
        journeyId: 'trip-1',
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        notes: 'Fuel and tea',
        legNote: 'Long climb, take water',
        arrivedAt: DateTime(2026, 10, 2, 12, 30),
        order: 2,
        latitude: 28.2,
        longitude: 83.9,
        locationId: 'loc-9',
      );

      final restored = JourneyStop.fromJson(stop.toJson());

      expect(restored.id, 'stop-1');
      expect(restored.journeyId, 'trip-1');
      expect(restored.role, JourneyStopRole.waypoint);
      expect(restored.name, 'Junction');
      expect(restored.notes, 'Fuel and tea');
      expect(restored.legNote, 'Long climb, take water');
      expect(restored.arrivedAt, DateTime(2026, 10, 2, 12, 30));
      expect(restored.order, 2);
      expect(restored.latitude, 28.2);
      expect(restored.longitude, 83.9);
      expect(restored.locationId, 'loc-9');
    });

    test('fromJson prefers stored stops over the legacy strings', () {
      final journey = Journey(destination: 'Pokhara', origin: 'Kathmandu');
      final legacyJson = journey.toJson()..remove('stops');

      final seeded = Journey.fromJson(legacyJson);
      // A legacy record comes back WITH endpoints, minted fresh.
      expect(seeded.stops.length, 2);
      expect(seeded.stops[0].name, 'Kathmandu');
      expect(seeded.stops[1].name, 'Pokhara');

      // A record that CARRIES stops wins: the stored names, not the legacy
      // strings, are what the user edited last.
      final renamed = journey.copyWith(origin: 'Patan');
      final restored = Journey.fromJson(renamed.toJson());
      expect(restored.stops[0].name, 'Patan');
      expect(restored.origin, 'Patan');
    });

    test('a manual log note round-trips with the journey', () {
      final journey = Journey(destination: 'Pokhara', origin: 'Kathmandu');
      final journeyWithNote = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        logNotes: [
          JourneyLogNote(
            id: 'note-1',
            journeyId: journey.id,
            text: 'Bought snacks at the pass',
            createdAt: DateTime(2026, 10, 2, 13),
          ),
        ],
      );

      final restored = Journey.fromJson(journeyWithNote.toJson());

      expect(restored.logNotes.length, 1);
      expect(restored.logNotes[0].id, 'note-1');
      expect(restored.logNotes[0].text, 'Bought snacks at the pass');
      expect(restored.logNotes[0].createdAt, DateTime(2026, 10, 2, 13));
    });
  });

  group('an expense can be assigned to one leg', () {
    test('journeyStopId travels through the file and back', () {
      final expense = Expense(
        amount: 250,
        category: ExpenseCategory.food,
        description: 'Lunch in Pokhara',
        journeyId: 'trip-1',
        journeyStopId: 'stop-1',
        date: DateTime(2026, 10, 2, 12),
      );

      final restored = Expense.fromJson(expense.toJson());

      expect(restored.journeyStopId, 'stop-1');
      expect(restored.journeyId, 'trip-1');
    });

    test('copyWith can drop the leg without touching the journey', () {
      final expense = Expense(
        amount: 250,
        category: ExpenseCategory.food,
        description: 'Lunch',
        journeyId: 'trip-1',
        journeyStopId: 'stop-1',
      );

      final unassigned = expense.copyWith(clearJourneyStop: true);

      expect(unassigned.journeyStopId, isNull);
      expect(unassigned.journeyId, 'trip-1');
    });

    test('an expense written before the field existed parses legless', () {
      final restored = Expense.fromJson({
        'id': 'legacy',
        'amount': 250.0,
        'category': 'food',
        'description': 'Old row',
        'journeyId': 'trip-1',
        'date': DateTime(2026, 10, 2, 12).toIso8601String(),
      });

      expect(restored.journeyStopId, isNull);
    });
  });

  group('the ledger suggests a leg by arrival window', () {
    test('an expense after arriving at a stop suggests that stop', () {
      final journey = Journey(destination: 'Goma', origin: 'Bukavu');
      final waypointed = journey.copyWith(
        stops: [
          journey.stops[0].copyWith(arrivedAt: DateTime(2026, 10, 1, 9)),
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            arrivedAt: DateTime(2026, 10, 1, 12),
            order: 1,
          ),
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.destination,
            name: 'Goma',
            arrivedAt: DateTime(2026, 10, 1, 18),
            order: 2,
          ),
        ],
      );

      expect(
        waypointed.suggestedStopFor(DateTime(2026, 10, 1, 10))!.name,
        'Bukavu',
      );
      expect(
        waypointed.suggestedStopFor(DateTime(2026, 10, 1, 13))!.name,
        'Junction',
      );
      expect(
        waypointed.suggestedStopFor(DateTime(2026, 10, 1, 19))!.name,
        'Goma',
      );
    });

    test('an expense before any arrival stays unassigned', () {
      final journey = Journey(destination: 'Goma', origin: 'Bukavu');
      final waypointed = journey.copyWith(
        stops: [
          journey.stops[0].copyWith(arrivedAt: DateTime(2026, 10, 1, 9)),
          journey.stops[1].copyWith(arrivedAt: DateTime(2026, 10, 1, 18)),
        ],
      );

      expect(waypointed.suggestedStopFor(DateTime(2026, 10, 1, 7)), isNull);
    });

    test('a trip with no arrivals suggests nothing', () {
      final journey = Journey(destination: 'Goma', origin: 'Bukavu');
      expect(
        journey.suggestedStopFor(DateTime(2026, 10, 1, 10)),
        isNull,
        reason: 'no marked arrival, no claim about where money happened',
      );
    });
  });

  group('per-leg buckets', () {
    final journey = Journey(destination: 'Goma', origin: 'Bukavu');
    Journey withStops() => journey.copyWith(
      stops: [
        journey.stops[0].copyWith(arrivedAt: DateTime(2026, 10, 1, 9)),
        journey.stops[1].copyWith(
          arrivedAt: DateTime(2026, 10, 1, 18),
          legNote: 'Two went down the wrong road',
        ),
      ],
    );

    Expense expense(String id, double amount, String? stopId) {
      return Expense(
        id: id,
        amount: amount,
        category: ExpenseCategory.food,
        description: 'Row $id',
        journeyId: journey.id,
        journeyStopId: stopId,
        date: DateTime(2026, 10, 1, 12),
      );
    }

    test('a leg label is prose, and the route glyph stays on the line', () {
      final stops = withStops();
      final route = stops.sortedStops;
      // The origin's own leg is its name; the leg INTO a stop reads "A to B".
      // The arrow glyph belongs to the route line, not to a sentence.
      expect(journeyLegLabel(stops, route[0].id), 'Bukavu');
      expect(journeyLegLabel(stops, route[1].id), 'Bukavu to Goma');
      expect(journeyLegLabel(stops, null), 'Unassigned');
    });

    test('three expenses across two legs plus one unassigned', () {
      final stops = withStops();
      final expenses = [
        expense('e1', 100, stops.stops[0].id),
        expense('e2', 50, stops.stops[0].id),
        expense('e3', 200, stops.stops[1].id),
        Expense(
          id: 'e4',
          amount: 25,
          category: ExpenseCategory.food,
          description: 'Dropped somewhere',
          journeyId: journey.id,
          date: DateTime(2026, 10, 1, 12),
        ),
      ];

      final buckets = journeyLegBuckets(stops, expenses);

      // Two legs, plus the unassigned bucket.
      expect(buckets.length, 3);
      expect(buckets[0].amountInPaise, 15000);
      expect(buckets[0].count, 2);
      expect(buckets[1].amountInPaise, 20000);
      expect(buckets[1].count, 1);
      expect(buckets[2].stopId, isNull);
      expect(buckets[2].amountInPaise, 2500);
      expect(buckets[2].count, 1);

      // The buckets PARTITION the trip spend — paise so no drift.
      final sum = buckets.fold<int>(0, (s, b) => s + b.amountInPaise);
      expect(sum, 37500);
    });

    test('the unassigned bucket is visible even when the legs claim all', () {
      final stops = withStops();
      final expenses = [expense('e1', 100, stops.stops[0].id)];

      final buckets = journeyLegBuckets(stops, expenses);

      expect(buckets.length, 3);
      expect(buckets.last.stopId, isNull);
      expect(buckets.last.amountInPaise, 0);
      expect(buckets.last.count, 0);
    });

    test('trashed expenses are not trip money any more', () {
      final stops = withStops();
      final expenses = [
        expense('e1', 100, stops.stops[0].id),
        Expense(
          id: 'e2',
          amount: 500,
          category: ExpenseCategory.food,
          description: 'Deleted row',
          journeyId: journey.id,
          date: DateTime(2026, 10, 1, 12),
          deletedAt: DateTime(2026, 10, 1, 13),
        ),
      ];

      final buckets = journeyLegBuckets(stops, expenses);

      expect(buckets.first.amountInPaise, 10000);
      final sum = buckets.fold<int>(0, (s, b) => s + b.amountInPaise);
      expect(sum, 10000);
      expect(buckets.first.count, 1);
    });

    test('income never lands in the spending buckets', () {
      final stops = withStops();
      final mixed = [
        expense('e1', 100, stops.stops[0].id),
        Income(
          id: 'i1',
          amount: 900,
          category: 'refund',
          description: 'Got money back',
          date: DateTime(2026, 10, 1, 12),
        ),
      ];

      final buckets = journeyLegBuckets(stops, mixed);

      expect(buckets.first.amountInPaise, 10000);
      expect(buckets.first.count, 1);
    });
  });

  group('the display fold reaches the labels and the buckets', () {
    // THE OWNER'S REAL SHAPE: Home → "Reached Riverside" → Riverside, the waypoint
    // carrying no arrival at all. The fold is DISPLAY ONLY — both stored ids
    // still exist — but every summary the reader sees must speak in the one
    // visible leg, or the route says one thing and the money another.
    Journey realShape() {
      final journey = Journey(
        id: 'trip-riverside-money',
        destination: 'Riverside',
        origin: 'Home',
        startTime: DateTime(2026, 11, 16, 11, 2),
      );
      return journey.copyWith(
        stops: [
          journey.stops[0].copyWith(order: 0),
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.waypoint,
            name: 'Reached Riverside',
            order: 1,
          ),
          journey.stops[1].copyWith(order: 2),
        ],
      );
    }

    Expense spend(String id, double amount, String? stopId) => Expense(
      id: id,
      amount: amount,
      category: ExpenseCategory.food,
      description: 'Row $id',
      journeyId: 'trip-riverside-money',
      journeyStopId: stopId,
      date: DateTime(2026, 11, 16, 12),
    );

    test('the fold map names exactly the waypoint the timeline omits', () {
      final journey = realShape();
      final waypoint = journey.sortedStops[1];
      final destination = journey.sortedStops[2];

      final display = journey.displayRoute;

      expect(display.stops.map((s) => s.id), [
        journey.sortedStops[0].id,
        destination.id,
      ]);
      expect(display.foldedIds, {waypoint.id: destination.id});
      // Display only: the stored route is not rewritten.
      expect(journey.sortedStops, hasLength(3));
      expect(journey.sortedStops[1].name, 'Reached Riverside');
    });

    test('an expense on the waypoint reads the matched stop\'s leg', () {
      final journey = realShape();
      final waypoint = journey.sortedStops[1];
      final destination = journey.sortedStops[2];

      expect(journeyLegLabel(journey, waypoint.id), 'Home to Riverside');
      expect(journeyLegLabel(journey, destination.id), 'Home to Riverside');
      expect(journeyLegLabel(journey, journey.sortedStops[0].id), 'Home');
      expect(journeyLegLabel(journey, 'deleted-stop'), 'Unassigned');
      expect(journeyLegLabel(journey, null), 'Unassigned');
    });

    test('both ids merge into ONE leg bucket, no "Reached" bucket', () {
      final journey = realShape();
      final waypoint = journey.sortedStops[1];
      final destination = journey.sortedStops[2];

      final buckets = journeyLegBuckets(journey, [
        spend('e1', 100, waypoint.id),
        spend('e2', 50, destination.id),
        spend('e3', 25, 'deleted-stop'),
      ]);

      // Home, the one real leg, and the always-present remainder.
      expect(buckets, hasLength(3));
      expect(buckets[1].stopId, destination.id);
      expect(buckets[1].label, 'Home to Riverside');
      expect(buckets[1].amountInPaise, 15000);
      expect(buckets[1].count, 2);
      expect(buckets.last.stopId, isNull);
      expect(buckets.last.amountInPaise, 2500);
      expect(buckets.last.count, 1);
      expect(
        buckets.map((b) => b.label).where((l) => l.contains('Reached')),
        isEmpty,
        reason: 'the omitted waypoint must not survive as a duplicate leg',
      );
      // The buckets still partition the trip spend.
      expect(buckets.fold<int>(0, (sum, b) => sum + b.amountInPaise), 17500);
    });

    test('the log expense detail follows the same fold', () {
      final journey = realShape();
      final waypoint = journey.sortedStops[1];

      final log = buildJourneyLog(journey, [spend('e1', 100, waypoint.id)]);

      final expenseRow = log.singleWhere(
        (e) => e.kind == JourneyLogKind.expense,
      );
      expect(expenseRow.detail, 'Home to Riverside');
      expect(
        log.map((e) => e.detail).where((d) => d.contains('Reached')),
        isEmpty,
      );
    });
  });

  group('the journey log builds itself from the data', () {
    test('start, arrivals, expenses, a note and the end, in order', () {
      final journey = Journey(
        destination: 'Goma',
        origin: 'Bukavu',
        startTime: DateTime(2026, 10, 1, 8),
        endTime: DateTime(2026, 10, 1, 19),
        completed: true,
      );
      final started = journey.copyWith(
        stops: [
          journey.stops[0].copyWith(arrivedAt: DateTime(2026, 10, 1, 9)),
          JourneyStop(
            journeyId: journey.id,
            role: JourneyStopRole.waypoint,
            name: 'Junction',
            arrivedAt: DateTime(2026, 10, 1, 12),
            order: 1,
          ),
          journey.stops[1].copyWith(arrivedAt: DateTime(2026, 10, 1, 18)),
        ],
        logNotes: [
          JourneyLogNote(
            id: 'note-1',
            journeyId: journey.id,
            text: 'Bought snacks at the pass',
            createdAt: DateTime(2026, 10, 1, 13),
          ),
        ],
      );

      final transactions = [
        Expense(
          id: 'e1',
          amount: 250,
          category: ExpenseCategory.food,
          description: 'Lunch in Junction',
          journeyId: journey.id,
          journeyStopId: 'junction',
          date: DateTime(2026, 10, 1, 10),
        ),
        Expense(
          id: 'e2',
          amount: 40,
          category: ExpenseCategory.travel,
          description: 'Bike taxi after the pass',
          journeyId: journey.id,
          date: DateTime(2026, 10, 1, 15),
        ),
      ];

      final log = buildJourneyLog(started, transactions);

      // Ascending by moment — that is the whole contract.
      final times = log.map((e) => e.at).toList();
      expect(
        times,
        times.isEmpty ? [] : [...times]
          ..sort(),
      );

      final kinds = log.map((e) => e.kind).toList();
      expect(kinds, [
        JourneyLogKind.start, // 08:00
        JourneyLogKind.arrival, // 09:00 Bukavu
        JourneyLogKind.expense, // 10:00 lunch
        JourneyLogKind.arrival, // 12:00 Junction
        JourneyLogKind.note, // 13:00 snacks
        JourneyLogKind.expense, // 15:00 bike taxi
        JourneyLogKind.arrival, // 18:00 Goma
        JourneyLogKind.completed, // 19:00
      ]);
      expect(log[1].title, 'Arrived at Bukavu');
      expect(log[2].title, 'Lunch in Junction');
      expect(log[5].title, 'Bike taxi after the pass');
      expect(log[5].expenseId, 'e2');
      expect(log[4].title, 'Bought snacks at the pass');
      // Ascending: the completion (19:00) sits after the last arrival (18:00).
      expect(log[6].title, 'Arrived at Goma');
      expect(log.last.title, 'Trip completed');
    });

    test(
      'a running trip logs no completion row yet, and carries no stored copy',
      () {
        final journey = Journey(
          destination: 'Goma',
          origin: 'Bukavu',
          startTime: DateTime(2026, 10, 1, 8),
        );

        final log = buildJourneyLog(journey, const []);

        expect(log.map((e) => e.kind), [JourneyLogKind.start]);
        // Derived, never stored: nothing was written anywhere by building it.
        expect(journey.toJson().containsKey('logEntries'), isFalse);
      },
    );
  });
}
