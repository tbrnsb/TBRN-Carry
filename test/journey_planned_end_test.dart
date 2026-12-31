import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';

/// J5: a journey can be recorded after it happened, with a planned end that is
/// distinct from the actual end.
void main() {
  Journey trip({
    DateTime? start,
    DateTime? end,
    DateTime? plannedEnd,
    bool completed = false,
  }) {
    return Journey(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      startTime: start ?? DateTime(2026, 10, 18, 8),
      endTime: end,
      plannedEndTime: plannedEnd,
      completed: completed,
    );
  }

  group('plannedEndTime', () {
    test('round-trips through JSON', () {
      final plannedEnd = DateTime(2026, 10, 20, 18, 30);
      final original = trip(plannedEnd: plannedEnd);

      final restored = Journey.fromJson(original.toJson());

      expect(restored.plannedEndTime, plannedEnd);
      expect(restored.startTime, original.startTime);
    });

    test('a 1.2.0 record reads back with no planned end', () {
      final legacy = {
        'id': 'legacy-1',
        'destination': 'Pokhara',
        'origin': 'Kathmandu',
        'notes': '',
        'items': <String>[],
        'startTime': DateTime(2026, 10, 1, 8).toIso8601String(),
        'endTime': DateTime(2026, 10, 2, 8).toIso8601String(),
        'completed': 1,
        'createdAt': DateTime(2026, 10, 1).toIso8601String(),
        'updatedAt': DateTime(2026, 10, 2).toIso8601String(),
      };

      final journey = Journey.fromJson(legacy);

      expect(journey.plannedEndTime, isNull);
      expect(journey.completed, isTrue);
    });
  });

  group('status', () {
    test('a journey that starts tomorrow reads upcoming, not active', () {
      final now = DateTime.now();
      final journey = trip(
        start: now.add(const Duration(days: 1)),
        plannedEnd: now.add(const Duration(days: 4)),
      );

      expect(journey.status, JourneyStatus.upcoming);
      expect(journey.isRunning, isFalse);
    });

    test('a journey between its start and planned end reads active', () {
      final now = DateTime.now();
      final journey = trip(
        start: now.subtract(const Duration(days: 1)),
        plannedEnd: now.add(const Duration(days: 1)),
      );

      expect(journey.status, JourneyStatus.active);
      expect(journey.isRunning, isTrue);
    });

    test('a past start with no end reads active', () {
      final now = DateTime.now();
      final journey = trip(start: now.subtract(const Duration(hours: 2)));

      expect(journey.status, JourneyStatus.active);
    });

    test('an end time on the record reads completed even without the flag', () {
      // The migration rewrites this flag, but the model must not claim a
      // journey with an actual end is still running if it ever reads one.
      final journey = trip(
        start: DateTime(2026, 10, 18, 8),
        end: DateTime(2026, 10, 20, 18),
      );

      expect(journey.status, JourneyStatus.completed);
      expect(journey.isRunning, isFalse);
    });

    test('a planned end that has passed does not silently complete a trip', () {
      // The user ends a trip; a plan that overran is still the running trip.
      // Auto-completing here would also silence the "Heading home?" reminder.
      final now = DateTime.now();
      final journey = trip(
        start: now.subtract(const Duration(days: 3)),
        plannedEnd: now.subtract(const Duration(days: 1)),
      );

      expect(journey.status, JourneyStatus.active);
    });

    test('a completed record with no end time is not running', () {
      // A 1.2.0 record can say completed without an end. "So far" would be
      // claiming a finished trip is still under way.
      final journey = trip(
        start: DateTime.now().subtract(const Duration(hours: 3)),
        completed: true,
      );

      expect(journey.status, JourneyStatus.completed);
      expect(journey.isRunning, isFalse);
    });
  });

  group('duration', () {
    test('an upcoming trip shows its planned span', () {
      final start = DateTime.now().add(const Duration(days: 1));
      final journey = trip(
        start: start,
        plannedEnd: start.add(const Duration(days: 3)),
      );

      expect(journey.durationMinutes, 3 * 24 * 60);
      expect(journey.durationText, '3d');
    });

    test('a completed trip uses the actual end, not the plan', () {
      final journey = trip(
        start: DateTime(2026, 10, 18, 8),
        end: DateTime(2026, 10, 20, 18),
        plannedEnd: DateTime(2026, 10, 21, 8),
        completed: true,
      );

      expect(journey.durationMinutes, 58 * 60);
      expect(journey.durationText, '2d 10h');
    });

    test('an upcoming trip with no plan has no duration to show', () {
      final journey = trip(start: DateTime.now().add(const Duration(days: 2)));

      expect(journey.durationMinutes, 0);
      expect(journey.durationText, '0m');
      expect(journey.isRunning, isFalse);
    });

    test('an active trip measures from its start to now', () {
      final journey = trip(
        start: DateTime.now().subtract(const Duration(minutes: 90)),
        plannedEnd: DateTime.now().add(const Duration(days: 1)),
      );

      expect(journey.durationText, '1h 30m');
    });
  });

  group('containsDate', () {
    test('the closed range includes its edges and nothing beyond', () {
      final journey = trip(
        start: DateTime(2026, 10, 18, 8),
        end: DateTime(2026, 10, 20, 18),
      );

      expect(journey.containsDate(DateTime(2026, 10, 19, 12)), isTrue);
      expect(journey.containsDate(DateTime(2026, 10, 18, 8)), isTrue);
      expect(journey.containsDate(DateTime(2026, 10, 20, 18)), isTrue);
      expect(journey.containsDate(DateTime(2026, 10, 18, 7, 59)), isFalse);
      expect(journey.containsDate(DateTime(2026, 10, 20, 18, 1)), isFalse);
    });

    test('an open-ended range runs from its start onward', () {
      final journey = trip(start: DateTime(2026, 10, 18, 8));

      expect(journey.containsDate(DateTime(2026, 10, 25)), isTrue);
      expect(journey.containsDate(DateTime(2026, 10, 1)), isFalse);
    });
  });
}
