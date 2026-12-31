import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the next daily reminder', () {
    test('later today is today', () {
      final next = NotificationService.nextDailyInstance(
        DateTime(2026, 11, 16, 8, 0),
        20 * 60,
      );
      expect(next, DateTime(2026, 11, 16, 20, 0));
    });

    test('a time that has passed is tomorrow', () {
      final next = NotificationService.nextDailyInstance(
        DateTime(2026, 11, 16, 21, 0),
        20 * 60,
      );
      expect(next, DateTime(2026, 11, 17, 20, 0));
    });

    test('the exact minute is tomorrow, not a duplicate today', () {
      final next = NotificationService.nextDailyInstance(
        DateTime(2026, 11, 16, 20, 0, 30),
        20 * 60,
      );
      expect(next, DateTime(2026, 11, 17, 20, 0));
    });
  });

  group('the next weekly recap', () {
    test('the next Sunday after a Monday', () {
      final next = NotificationService.nextWeeklyInstance(
        DateTime(2026, 12, 7, 12), // Monday
        DateTime.sunday,
        20 * 60,
      );
      expect(next, DateTime(2026, 12, 13, 20));
    });

    test('Sunday after the slot has passed is a week away', () {
      final next = NotificationService.nextWeeklyInstance(
        DateTime(2026, 12, 13, 21),
        DateTime.sunday,
        20 * 60,
      );
      expect(next, DateTime(2026, 12, 20, 20));
    });
  });

  group('reminder settings persist', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test(
      'daily money reminder defaults to 20:00 and journey stays optional',
      () async {
        final settings = SettingsProvider();
        await settings.load();

        expect(settings.recordTripPath, isTrue);
        expect(settings.transactionReminderEnabled, isTrue);
        expect(settings.enableMap, isTrue);
        expect(settings.transactionReminderMinutes, 20 * 60);
        expect(settings.journeyReminderEnabled, isFalse);
        expect(settings.journeyReminderMinutes, 8 * 60);
      },
    );

    test('changing a time and enabling survives a reload', () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.setTransactionReminder(
        enabled: true,
        minutes: 7 * 60 + 15,
      );
      await settings.setJourneyReminder(enabled: true, minutes: 21 * 60);
      await settings.setRecordTripPath(false);

      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.transactionReminderEnabled, isTrue);
      expect(reloaded.transactionReminderMinutes, 435);
      expect(reloaded.journeyReminderEnabled, isTrue);
      expect(reloaded.journeyReminderMinutes, 21 * 60);
      expect(reloaded.recordTripPath, isFalse);
    });

    test('several times survive, sorted and unique', () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.setTransactionReminder(
        enabled: true,
        times: [20 * 60, 8 * 60, 20 * 60, 13 * 60 + 30],
      );

      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.transactionReminderTimes, [
        8 * 60,
        13 * 60 + 30,
        20 * 60,
      ]);
    });

    test('adding and removing a time keeps the others', () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.setJourneyReminder(times: [8 * 60]);
      await settings.addJourneyReminderTime(18 * 60);
      expect(settings.journeyReminderTimes, [8 * 60, 18 * 60]);
      await settings.removeJourneyReminderTime(8 * 60);
      expect(settings.journeyReminderTimes, [18 * 60]);
    });

    test('a stored time outside the day is clamped', () async {
      SharedPreferences.setMockInitialValues({
        'flutter.reminder_transaction_minutes': 5000,
      });
      final settings = SettingsProvider();
      await settings.load();
      expect(settings.transactionReminderMinutes, 1439);
    });
  });
}
