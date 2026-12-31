import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/services/journey_start_reminder.dart';

/// The pure lead arithmetic and the notification identity for the per-journey
/// start reminder. No plugins: the OS is never involved here.
void main() {
  group('journeyReminderTime', () {
    test('a normal lead lands before the start', () {
      final reminder = journeyReminderTime(
        start: DateTime(2026, 12, 12, 10, 0),
        leadMinutes: 10,
        now: DateTime(2026, 12, 12, 9, 0),
      );

      expect(reminder, DateTime(2026, 12, 12, 9, 50));
    });

    test('a lead longer than the wait cannot be honoured', () {
      final reminder = journeyReminderTime(
        start: DateTime(2026, 12, 12, 10, 0),
        leadMinutes: 30,
        now: DateTime(2026, 12, 12, 9, 45),
      );

      expect(
        reminder,
        isNull,
        reason: 'start - 30m is already in the past, so there is no alert',
      );
    });

    test('the exact boundary is not in the future', () {
      final reminder = journeyReminderTime(
        start: DateTime(2026, 12, 12, 10, 0),
        leadMinutes: 10,
        now: DateTime(2026, 12, 12, 9, 50),
      );

      expect(
        reminder,
        isNull,
        reason: 'a reminder equal to now is not a reminder that can fire',
      );
    });

    test('one minute before the boundary is still usable', () {
      final reminder = journeyReminderTime(
        start: DateTime(2026, 12, 12, 10, 0),
        leadMinutes: 10,
        now: DateTime(2026, 12, 12, 9, 49),
      );

      expect(reminder, DateTime(2026, 12, 12, 9, 50));
    });

    test('a zero or negative lead is refused', () {
      expect(
        journeyReminderTime(
          start: DateTime(2026, 12, 12, 10, 0),
          leadMinutes: 0,
          now: DateTime(2026, 12, 12, 9, 0),
        ),
        isNull,
      );
      expect(
        journeyReminderTime(
          start: DateTime(2026, 12, 12, 10, 0),
          leadMinutes: -5,
          now: DateTime(2026, 12, 12, 9, 0),
        ),
        isNull,
      );
    });
  });

  group('notification identity', () {
    test('two journeys get two different ids', () {
      expect(
        journeyStartReminderId('alpha'),
        isNot(journeyStartReminderId('beta')),
      );
      expect(
        journeyStartReminderId('alpha'),
        isNot(legacyJourneyStartReminderId),
      );
    });

    test('the id is stable for the same journey', () {
      expect(journeyStartReminderId('alpha'), journeyStartReminderId('alpha'));
    });

    test('the stored id names the journey', () {
      expect(journeyStartReminderId('alpha'), 'journey_start_alpha');
    });

    test('the copy is fixed', () {
      expect(journeyStartReminderTitle, 'Journey reminder');
      expect(
        journeyStartReminderBody,
        'Your journey is about to start. Are you ready?',
      );
    });
  });
}
