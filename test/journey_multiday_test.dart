// Multi-day journeys: one range rule for the model, the provider, the
// calendar, the day sheet and the labels.
//
// The bug these tests pin: a 5-day tour used to exist only on its start and
// end days. Day 2 of the trip was a day with "nothing recorded", the month's
// calendar had no bar on it, and the trip card said "overnight" for a week.
//
// The rule is deliberately split:
//   * monthly TOTALS count a trip once, in its START month (no double spend);
//   * calendar/day LISTS are range-aware through `Journey.coversDay`.
//
// All dates here are local calendar days. `today` is injected wherever the
// result depends on the wall clock.

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/journey_start_reminder.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/services/trip_snapshot.dart';

import 'visual_smoke_test.dart' show initTestStorage;

class _FakeScheduler implements JourneyStartReminderScheduler {
  @override
  Future<bool> schedule({
    required String id,
    required DateTime scheduledTime,
    String title = journeyStartReminderTitle,
    String body = journeyStartReminderBody,
  }) async => true;

  @override
  Future<void> cancel(String id) async {}
}

Journey _trip({
  String id = 'trip',
  required DateTime start,
  DateTime? plannedEnd,
  DateTime? end,
  bool completed = false,
  bool draft = false,
}) {
  return Journey(
    id: id,
    origin: 'Kathmandu',
    destination: 'Pokhara',
    startTime: start,
    plannedEndTime: plannedEnd,
    endTime: end,
    completed: completed,
    isDraft: draft,
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('coversDay', () {
    final today = DateTime(2026, 12, 14, 9, 30);

    test('a five-day upcoming trip covers its planned range only', () {
      final trip = _trip(
        start: DateTime(2026, 12, 20, 8),
        plannedEnd: DateTime(2026, 12, 24, 20),
      );

      expect(trip.coversDay(DateTime(2026, 12, 19), today: today), isFalse);
      for (var day = 20; day <= 24; day++) {
        expect(
          trip.coversDay(DateTime(2026, 12, day, 23, 59), today: today),
          isTrue,
          reason: 'planned day $day must be covered',
        );
      }
      expect(trip.coversDay(DateTime(2026, 12, 25), today: today), isFalse);
    });

    test('a running trip covers start through its planned end', () {
      final trip = _trip(
        start: DateTime(2026, 12, 10, 6),
        plannedEnd: DateTime(2026, 12, 16, 20),
      );

      expect(trip.status, JourneyStatus.active);
      expect(trip.coversDay(DateTime(2026, 12, 9), today: today), isFalse);
      for (var day = 10; day <= 16; day++) {
        expect(trip.coversDay(DateTime(2026, 12, day), today: today), isTrue);
      }
      expect(trip.coversDay(DateTime(2026, 12, 17), today: today), isFalse);
    });

    test('a completed trip uses its actual end, not the plan', () {
      final trip = _trip(
        start: DateTime(2026, 12, 10, 6),
        plannedEnd: DateTime(2026, 12, 16, 20),
        end: DateTime(2026, 12, 13, 11),
        completed: true,
      );

      expect(trip.coversDay(DateTime(2026, 12, 10), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 13), today: today), isTrue);
      expect(
        trip.coversDay(DateTime(2026, 12, 14), today: today),
        isFalse,
        reason: 'the trip finished on the 13th; the plan is not a record',
      );
    });

    test('an open-ended running trip extends to today, never tomorrow', () {
      final trip = _trip(start: DateTime(2026, 12, 10, 6));

      expect(trip.coversDay(DateTime(2026, 12, 9), today: today), isFalse);
      expect(trip.coversDay(DateTime(2026, 12, 10), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 14), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 15), today: today), isFalse);
    });

    test('a running trip that overran its plan still covers today', () {
      final trip = _trip(
        start: DateTime(2026, 12, 10, 6),
        plannedEnd: DateTime(2026, 12, 12, 20),
      );

      expect(trip.coversDay(DateTime(2026, 12, 12), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 14), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 15), today: today), isFalse);
    });

    test('a same-day trip covers exactly one day', () {
      final trip = _trip(
        start: DateTime(2026, 12, 14, 9),
        end: DateTime(2026, 12, 14, 17),
        completed: true,
      );

      expect(trip.coversDay(DateTime(2026, 12, 13), today: today), isFalse);
      expect(trip.coversDay(DateTime(2026, 12, 14), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 15), today: today), isFalse);
      expect(trip.calendarDaySpan(today: today), 1);
    });

    test('month and week boundaries are covered on both sides', () {
      final trip = _trip(
        start: DateTime(2026, 11, 29, 22),
        end: DateTime(2026, 12, 2, 8),
        completed: true,
      );

      expect(trip.coversDay(DateTime(2026, 11, 29), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 11, 30), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 1), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 12, 2), today: today), isTrue);
      expect(trip.coversDay(DateTime(2026, 11, 28), today: today), isFalse);
      expect(trip.coversDay(DateTime(2026, 12, 3), today: today), isFalse);
      expect(trip.calendarDaySpan(today: today), 4);
    });

    test('a draft is not on the calendar', () {
      final trip = _trip(
        start: DateTime(2026, 12, 14),
        plannedEnd: DateTime(2026, 12, 18),
        draft: true,
      );

      expect(trip.coversDay(DateTime(2026, 12, 14), today: today), isFalse);
    });
  });

  group('day index and day count', () {
    test('a running five-day trip reports Day 3 of 5', () {
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day - 2, 8);
      final trip = _trip(
        start: start,
        plannedEnd: start.add(const Duration(days: 4)),
      );
      final today = DateTime(now.year, now.month, now.day, 12);

      expect(trip.coversDay(today), isTrue);
      expect(trip.dayIndex, 3);
      expect(trip.dayCount, 5);
    });

    test('a same-day trip has no Day N', () {
      final now = DateTime.now();
      final trip = _trip(
        start: DateTime(now.year, now.month, now.day, 8),
        end: DateTime(now.year, now.month, now.day, 18),
        completed: true,
      );

      expect(trip.dayIndex, isNull);
      expect(trip.dayCount, isNull);
    });

    test('upcoming and completed trips have no Day N', () {
      final upcoming = _trip(
        start: DateTime.now().add(const Duration(days: 10)),
      );
      final completed = _trip(
        start: DateTime.now().subtract(const Duration(days: 3)),
        end: DateTime.now(),
        completed: true,
      );

      expect(upcoming.dayIndex, isNull);
      expect(completed.dayIndex, isNull);
    });
  });

  group('durationMinutes across days', () {
    test('a multi-day actual span is the whole trip', () {
      final trip = _trip(
        start: DateTime(2026, 12, 12, 6),
        end: DateTime(2026, 12, 16, 20),
        completed: true,
      );

      expect(trip.durationMinutes, 6600);
      expect(trip.durationText, '4d 14h');
    });

    test('a multi-day planned span is the plan before the trip starts', () {
      final start = DateTime.now().add(const Duration(days: 5));
      final plannedEnd = start.add(const Duration(days: 4, hours: 14));
      final trip = _trip(start: start, plannedEnd: plannedEnd);

      expect(trip.durationMinutes, plannedEnd.difference(start).inMinutes);
    });
  });

  group('journeyRangeLabel', () {
    test('a cross-day range keeps both times', () {
      final trip = _trip(
        start: DateTime(2026, 12, 12, 6),
        end: DateTime(2026, 12, 16, 20),
        completed: true,
      );

      expect(journeyRangeLabel(trip), '12 Dec, 6:00 AM to 16 Dec, 8:00 PM');
    });

    test('a cross-year range names both years', () {
      final trip = _trip(
        start: DateTime(2026, 12, 30, 18),
        end: DateTime(2027, 1, 2, 20),
        completed: true,
      );

      expect(
        journeyRangeLabel(trip),
        '30 Dec 2026, 6:00 PM to 2 Jan 2027, 8:00 PM',
      );
    });

    test('the same-day format is unchanged', () {
      final trip = _trip(
        start: DateTime(2026, 11, 30, 5, 55),
        end: DateTime(2026, 11, 30, 6),
        completed: true,
      );

      expect(journeyRangeLabel(trip), 'Nov 30, 5:55 AM to 6:00 AM');
    });

    test('a zero-length trip still states one clock reading', () {
      final start = DateTime(2026, 11, 30, 6, 9);
      final trip = _trip(start: start, end: start, completed: true);

      expect(journeyRangeLabel(trip), 'Nov 30, 6:09 AM');
    });
  });

  group('the provider is range-aware', () {
    test(
      'journeysOn and hasActivityOn include day 2 of a multi-day trip',
      () async {
        final journeys = JourneyProvider(
          startReminderScheduler: _FakeScheduler(),
        );
        addTearDown(journeys.dispose);

        final trip = _trip(
          id: 'five-day',
          start: DateTime(2026, 3, 10, 8),
          end: DateTime(2026, 3, 14, 18),
          completed: true,
        );
        final other = _trip(
          id: 'elsewhere',
          start: DateTime(2026, 3, 20, 8),
          end: DateTime(2026, 3, 20, 12),
          completed: true,
        );
        await journeys.addJourney(trip);
        await journeys.addJourney(other);

        expect(journeys.journeysOn(DateTime(2026, 3, 12)).map((j) => j.id), [
          'five-day',
        ]);
        expect(journeys.hasActivityOn(DateTime(2026, 3, 12)), isTrue);
        expect(journeys.hasActivityOn(DateTime(2026, 3, 9)), isFalse);
        expect(journeys.hasActivityOn(DateTime(2026, 3, 15)), isFalse);

        // The exact-day methods still mean exactly that.
        expect(
          journeys.journeysStartingOn(DateTime(2026, 3, 10)).single.id,
          'five-day',
        );
        expect(journeys.journeysStartingOn(DateTime(2026, 3, 12)), isEmpty);
        expect(
          journeys.journeysEndingOn(DateTime(2026, 3, 14)).single.id,
          'five-day',
        );
      },
    );

    test('a cross-month trip counts ONCE, in its start month', () async {
      // Documented rule, not an accident: monthly totals answer "what did
      // November cost", and a Nov 30–Dec 2 trip was lived (and paid for) from
      // its start. Counting it again in December would double the trip count
      // and the duration total without adding a second trip.
      final journeys = JourneyProvider(
        startReminderScheduler: _FakeScheduler(),
      );
      addTearDown(journeys.dispose);

      await journeys.addJourney(
        _trip(
          id: 'cross-month',
          start: DateTime(2026, 11, 30, 22),
          end: DateTime(2026, 12, 2, 8),
          completed: true,
        ),
      );

      expect(journeys.getJourneysForMonth(DateTime(2026, 11)), hasLength(1));
      expect(journeys.getJourneysForMonth(DateTime(2026, 12)), isEmpty);
      expect(journeys.getMonthlySummary(DateTime(2026, 12))['totalTrips'], 0);
      // The calendar/day list is the range-aware half of the rule.
      expect(journeys.journeysOn(DateTime(2026, 12, 1)), hasLength(1));
    });
  });

  group('shared-trip snapshot', () {
    test('preserves both the planned and the actual dates', () {
      final trip = _trip(
        id: 'shared',
        start: DateTime(2026, 12, 12, 6),
        plannedEnd: DateTime(2026, 12, 16, 20),
        end: DateTime(2026, 12, 17, 9),
        completed: true,
      );

      final encoded = TripSnapshot.fromJourney(
        journey: trip,
        expenses: const [],
        exportedBy: 'Sulav',
      ).encode();
      final decoded = TripSnapshot.decode(encoded);

      expect(decoded.isValid, isTrue, reason: decoded.message);
      final restored = decoded.snapshot!.journey;
      expect(restored.startTime, trip.startTime);
      expect(restored.plannedEndTime, trip.plannedEndTime);
      expect(restored.endTime, trip.endTime);
      expect(restored.coversDay(DateTime(2026, 12, 14)), isTrue);
    });
  });
}
