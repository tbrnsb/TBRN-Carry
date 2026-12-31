import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/notification_service.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/services/nudge_service.dart';

/// Keeps the daily reminders in step with the settings.
///
/// The notifications are scheduled by the OS; this only decides which ones
/// should exist and when. Called on launch, after any reminder change in
/// Settings, and after a ledger or journey change so the Nudge copy and its
/// gates stay current.
class ReminderService {
  ReminderService._();

  static const String _transactionType = 'transaction';
  static const String _journeyType = 'journey';
  static const String _sundayRecapId = 'nudge_sunday_recap';

  static const weekly = {
    'Midweek plan': DateTime.wednesday,
    'Weekend review': DateTime.friday,
  };
  static Future<void> syncWeekly(SettingsProvider settings) async {
    for (final entry in weekly.entries) {
      final id = 'weekly_check_${entry.value}';
      if (!settings.weeklyEnabled(entry.key)) {
        await NotificationService.cancelScheduled(id);
        continue;
      }
      final (title, body, route) = NotificationService.samples[entry.key]!;
      await NotificationService.scheduleWeekly(
        id: id,
        title: title,
        body: body,
        weekday: entry.value,
        minutesSinceMidnight: 18 * 60,
        icon: NotificationService.moneyIcon,
        destination: route,
      );
    }
  }

  static Future<void> sync(
    SettingsProvider settings, {
    TransactionProvider? transactions,
    JourneyProvider? journeys,
    DateTime? now,
  }) async {
    if (transactions == null) await syncWeekly(settings);
    final at = now ?? DateTime.now();
    final journeyActive = journeys?.activeJourney != null;
    final hasLedger =
        transactions?.allLiveMyLedgerTransactions().isNotEmpty ?? true;
    final daysQuiet = transactions == null
        ? null
        : NudgeService.daysQuietFor(transactions, at);
    final lastEntry = transactions == null
        ? null
        : NudgeService.lastEntryFor(transactions);

    final message = await NudgeService.resolve(
      settings: settings,
      daysQuiet: daysQuiet,
      lastEntry: lastEntry,
      hasLedger: hasLedger,
      now: at,
    );
    final allowed = NudgeCopy.canNotify(
      voice: settings.nudgeVoice,
      now: at,
      journeyActive: journeyActive,
      sentToday: 0,
    );
    // At most two nudge times a day, and never inside quiet hours. The OS
    // repeats the schedule; a time inside 22:00-07:00 is simply not created.
    final nudgeTimes = settings.transactionReminderTimes
        .where((minutes) => !NudgeCopy.isQuietMinute(minutes))
        .take(2)
        .toList(growable: false);

    await _syncType(
      type: _transactionType,
      enabled: settings.transactionReminderEnabled && allowed,
      times: nudgeTimes,
      title: message.title,
      body: message.body,
      icon: NotificationService.moneyIcon,
    );
    await _syncType(
      type: _journeyType,
      enabled: settings.journeyReminderEnabled,
      times: settings.journeyReminderTimes,
      title: 'Start your journey',
      body: 'Heading out? Start the trip so its path is recorded.',
      icon: NotificationService.journeyIcon,
    );
    await _syncSundayRecap(
      settings: settings,
      enabled:
          settings.transactionReminderEnabled &&
          allowed &&
          nudgeTimes.isNotEmpty &&
          nudgeTimes.length < 2,
      minutes: _recapMinute(nudgeTimes),
    );
  }

  /// The free second slot for the Sunday recap. 18:00 unless the user already
  /// uses it or the quiet rule would swallow it.
  static int? _recapMinute(List<int> nudgeTimes) {
    if (nudgeTimes.isEmpty || nudgeTimes.length >= 2) return null;
    const candidate = 18 * 60;
    if (nudgeTimes.contains(candidate)) return null;
    if (NudgeCopy.isQuietMinute(candidate)) return null;
    return candidate;
  }

  static Future<void> _syncSundayRecap({
    required SettingsProvider settings,
    required bool enabled,
    required int? minutes,
  }) async {
    if (!enabled || minutes == null) {
      await NotificationService.cancelScheduled(_sundayRecapId);
      return;
    }
    await NotificationService.scheduleWeekly(
      id: _sundayRecapId,
      title: NudgeCopy.sundayRecap(settings.nudgeVoice),
      body: 'Review this week’s income and spending in Transactions.',
      weekday: DateTime.sunday,
      minutesSinceMidnight: minutes,
      icon: NotificationService.moneyIcon,
    );
  }

  static Future<void> _syncType({
    required String type,
    required bool enabled,
    required List<int> times,
    required String title,
    required String body,
    required String icon,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'reminder_scheduled_$type';
    final previous = prefs.getStringList(key) ?? const <String>[];

    final desired = <String>[];
    for (final minutes in times) {
      if (!enabled) break;
      final id = 'daily_${type}_$minutes';
      desired.add(id);
      await NotificationService.scheduleDaily(
        id: id,
        title: title,
        body: body,
        minutesSinceMidnight: minutes,
        icon: icon,
      );
    }

    // Cancel times the user removed, and the old one-time id from the first
    // version of this feature.
    for (final id in previous) {
      if (!desired.contains(id)) {
        await NotificationService.cancelScheduled(id);
      }
    }
    await NotificationService.cancelScheduled('daily_${type}_reminder');

    await prefs.setStringList(key, desired);
  }
}
