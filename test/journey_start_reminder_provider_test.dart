import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/services/journey_start_reminder.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

class _FakeScheduler implements JourneyStartReminderScheduler {
  final scheduled = <({String id, DateTime at})>[];
  final cancelled = <String>[];

  @override
  Future<bool> schedule({
    required String id,
    required DateTime scheduledTime,
    String title = journeyStartReminderTitle,
    String body = journeyStartReminderBody,
  }) async {
    scheduled.add((id: id, at: scheduledTime));
    return true;
  }

  @override
  Future<void> cancel(String id) async {
    cancelled.add(id);
  }
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Journey upcoming({
    required String id,
    required DateTime start,
    bool enabled = true,
    int lead = 10,
  }) {
    return Journey(
      id: id,
      origin: 'Kathmandu',
      destination: 'Pokhara',
      startTime: start,
      startReminderEnabled: enabled,
      startReminderLeadMinutes: lead,
    );
  }

  test('enabling a future start schedules one reminder', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);

    await journeys.addJourney(journey);

    expect(notifications.scheduled, hasLength(1));
    expect(notifications.scheduled.single.id, journeyStartReminderId('j1'));
    expect(
      notifications.scheduled.single.at,
      start.subtract(const Duration(minutes: 10)),
    );
  });

  test('a journey saved with the reminder off schedules nothing', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    await journeys.addJourney(
      upcoming(id: 'j1', start: start, enabled: false, lead: 10),
    );

    expect(notifications.scheduled, isEmpty);
    expect(notifications.cancelled, contains(journeyStartReminderId('j1')));
  });

  test('editing the start reschedules the same id', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);
    await journeys.addJourney(journey);

    final moved = start.add(const Duration(hours: 1));
    await journeys.updateJourney(journey.copyWith(startTime: moved));

    expect(notifications.scheduled, hasLength(2));
    expect(notifications.scheduled.first.id, journeyStartReminderId('j1'));
    expect(notifications.scheduled.last.id, journeyStartReminderId('j1'));
    expect(
      notifications.scheduled.last.at,
      moved.subtract(const Duration(minutes: 10)),
    );
    expect(
      notifications.cancelled,
      isNot(contains(journeyStartReminderId('j1'))),
      reason: 'a reschedule replaces in place; it must not cancel the id',
    );
  });

  test('editing the lead reschedules', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);
    await journeys.addJourney(journey);

    await journeys.updateJourney(
      journey.copyWith(startReminderLeadMinutes: 30),
    );

    expect(notifications.scheduled, hasLength(2));
    expect(
      notifications.scheduled.last.at,
      start.subtract(const Duration(minutes: 30)),
    );
  });

  test('turning the reminder off cancels the journey id', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);
    await journeys.addJourney(journey);

    await journeys.updateJourney(journey.copyWith(startReminderEnabled: false));

    expect(notifications.cancelled, contains(journeyStartReminderId('j1')));
  });

  test('a start that moved into the past cancels the reminder', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);
    await journeys.addJourney(journey);

    await journeys.updateJourney(
      journey.copyWith(
        startTime: DateTime.now().subtract(const Duration(minutes: 1)),
      ),
    );

    expect(notifications.cancelled, contains(journeyStartReminderId('j1')));
  });

  test('a completed trip cancels the reminder', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);
    await journeys.addJourney(journey);

    await journeys.updateJourney(
      journey.copyWith(completed: true, endTime: DateTime.now()),
    );

    expect(notifications.cancelled, contains(journeyStartReminderId('j1')));
  });

  test('deleting the journey cancels the reminder', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    await journeys.addJourney(upcoming(id: 'j1', start: start));

    await journeys.deleteJourney('j1');

    expect(notifications.cancelled, contains(journeyStartReminderId('j1')));
  });

  test('an edit that does not touch the reminder leaves it alone', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    final start = DateTime.now().add(const Duration(hours: 2));
    final journey = upcoming(id: 'j1', start: start);
    await journeys.addJourney(journey);

    await journeys.updateJourney(journey.copyWith(notes: 'Pack light'));

    expect(
      notifications.scheduled,
      hasLength(1),
      reason: 'a stop or note edit must not re-arm the alarm',
    );
    expect(notifications.cancelled, isEmpty);
  });

  test('initialize clears the legacy fixed id once', () async {
    final notifications = _FakeScheduler();
    final journeys = JourneyProvider(startReminderScheduler: notifications);
    addTearDown(journeys.dispose);

    await journeys.initialize();

    expect(
      notifications.cancelled.where((id) => id == legacyJourneyStartReminderId),
      hasLength(1),
    );
  });
}
