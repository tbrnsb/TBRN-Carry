import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/planning_reminders.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('review reminders are opt-in and disabling survives restart', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    expect(settings.reviewsSince, isNull);
    await settings.setReviewReminder(true);
    final other = SettingsProvider();
    await other.load();
    expect(other.reviewsSince, settings.reviewsSince);
    await other.setReviewReminder(false);
    await settings.load();
    expect(settings.reviewsSince, isNull);
  });
  test('only closed budget periods after opt-in can be due', () {
    final calendar = BudgetCalendar({DateTime(2026, 4): CivilCalendar.bs});
    final now = DateTime(2026, 4, 14, 11);
    List<PlanningReminder> reminders(DateTime? since, {bool data = true}) =>
        reviewReminders(
          now: now,
          enabledAt: since,
          calendar: calendar,
          hasRecords: data,
        ).toList();
    expect(reminders(null), isEmpty);
    expect(reminders(DateTime(2026), data: false), isEmpty);
    expect(reminders(now).where((r) => r.pending(now)), isEmpty);
    final pending = reminders(DateTime(2026, 4, 1))
        .where((r) => r.pending(now))
        .single;
    expect(pending.at, DateTime(2026, 4, 14, 9));
    expect(pending.route, 'dailycompanion://review/2026-04-13');
    expect(
      Uri.parse(pending.payload).queryParameters['reminder'],
      pending.identity,
    );
    expect(reminders(DateTime(2026)).map((r) => r.key).toSet(), hasLength(13));
  });
}
