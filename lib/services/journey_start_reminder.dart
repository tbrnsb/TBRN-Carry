import 'package:daily_companion/services/notification_service.dart';

/// The one-shot reminder that a planned journey is about to begin.
///
/// The arithmetic lives here, not in the form or the provider, so the same rule
/// decides what the screen displays and what the alarm does. Nothing in this
/// file touches a plugin except the default scheduler, which the provider can
/// replace in tests.

/// Fixed copy, kept in one place so the form and the scheduled alert cannot
/// drift apart.
const String journeyStartReminderTitle = 'Journey reminder';
const String journeyStartReminderBody =
    'Your journey is about to start. Are you ready?';

/// The pre-per-journey id. Older builds scheduled this one id for every trip,
/// which meant a second trip overwrote the first. It is cancelled once on
/// startup so an upgraded install does not keep firing a stale alarm.
const String legacyJourneyStartReminderId = 'journey_start_reminder';

/// The stable notification key for one journey's start reminder.
///
/// One id per journey is what lets two upcoming trips keep two alarms instead
/// of silently replacing each other.
String journeyStartReminderId(String journeyId) => 'journey_start_$journeyId';

/// The instant the reminder should fire, or null when it cannot be honoured.
///
/// Null when the lead is not positive and when `start - lead` is not strictly
/// after [now]: a reminder at or before the current instant is not a future
/// alert, and a lead longer than the wait must be reported honestly rather than
/// scheduled in the past.
DateTime? journeyReminderTime({
  required DateTime start,
  required int leadMinutes,
  required DateTime now,
}) {
  if (leadMinutes <= 0) return null;
  final reminder = start.subtract(Duration(minutes: leadMinutes));
  return reminder.isAfter(now) ? reminder : null;
}

/// How the provider talks to the notification layer.
///
/// The provider owns scheduling, but a unit test must be able to observe it
/// without an OS. The default implementation delegates to
/// [NotificationService]; tests inject a recording fake.
abstract class JourneyStartReminderScheduler {
  Future<bool> schedule({
    required String id,
    required DateTime scheduledTime,
    String title = journeyStartReminderTitle,
    String body = journeyStartReminderBody,
  });

  Future<void> cancel(String id);
}

/// The production scheduler: exact alarms through [NotificationService].
class NotificationJourneyStartReminderScheduler
    implements JourneyStartReminderScheduler {
  const NotificationJourneyStartReminderScheduler();

  @override
  Future<bool> schedule({
    required String id,
    required DateTime scheduledTime,
    String title = journeyStartReminderTitle,
    String body = journeyStartReminderBody,
  }) {
    return NotificationService.scheduleAt(
      id: id,
      title: title,
      body: body,
      scheduledTime: scheduledTime,
      icon: NotificationService.journeyIcon,
    );
  }

  @override
  Future<void> cancel(String id) => NotificationService.cancelScheduled(id);
}
