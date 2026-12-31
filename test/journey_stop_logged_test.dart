import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';

JourneyStop _stop({
  DateTime? arrivedAt,
  DateTime? departedAt,
  DateTime? loggedAt,
  bool atStop = false,
}) {
  return JourneyStop(
    journeyId: 'trip',
    role: JourneyStopRole.waypoint,
    name: 'Junction',
    order: 1,
    arrivedAt: arrivedAt,
    departedAt: departedAt,
    loggedAt: loggedAt,
    atStop: atStop,
  );
}

void main() {
  group('a stop records when it was logged', () {
    test('a new stop has no log, no arrival and no dwell', () {
      final stop = _stop();

      expect(stop.loggedAt, isNull);
      expect(stop.departedAt, isNull);
      expect(stop.isAtStop, isFalse);
      expect(stop.dwellTime, isNull);
      expect(stop.dwellMinutes, isNull);
    });

    test('isAtStop needs the live flag, an arrival and no departure', () {
      final arrived = DateTime(2026, 12, 12, 10);
      final stop = _stop(arrivedAt: arrived, atStop: true);

      expect(stop.isAtStop, isTrue);
      expect(stop.dwellTime, isNull);

      final historical = _stop(arrivedAt: arrived);
      expect(
        historical.isAtStop,
        isFalse,
        reason: 'an arrival without the live flag is history, not a pause',
      );

      final left = stop.copyWith(
        departedAt: arrived.add(const Duration(minutes: 25)),
      );
      expect(left.isAtStop, isFalse);
      expect(left.dwellTime, const Duration(minutes: 25));
      expect(left.dwellMinutes, 25);
    });

    test(
      'dwell is clamped at zero when the departure predates the arrival',
      () {
        final arrived = DateTime(2026, 12, 12, 10);
        final stop = _stop(
          arrivedAt: arrived,
          departedAt: arrived.subtract(const Duration(minutes: 5)),
        );

        expect(stop.dwellTime, Duration.zero);
        expect(stop.dwellMinutes, 0);
      },
    );

    test('legacy JSON without the keys falls back loggedAt to arrivedAt', () {
      final arrived = DateTime(2026, 12, 12, 10);
      final stop = JourneyStop.fromJson({
        'id': 's1',
        'journeyId': 'trip',
        'role': 'waypoint',
        'name': 'Junction',
        'order': 1,
        'arrivedAt': arrived.toIso8601String(),
      });

      expect(stop.loggedAt, arrived);
      expect(stop.departedAt, isNull);
      expect(
        stop.atStop,
        isFalse,
        reason: 'an old record never claims a live at-stop state',
      );
      expect(stop.isAtStop, isFalse);
    });

    test('atStop round-trips when true and is absent when false', () {
      final stop = _stop(arrivedAt: DateTime(2026, 12, 12, 10), atStop: true);

      final restored = JourneyStop.fromJson(stop.toJson());
      expect(restored.atStop, isTrue);
      expect(restored.isAtStop, isTrue);
      expect(stop.copyWith(atStop: false).atStop, isFalse);

      final historical = _stop(arrivedAt: DateTime(2026, 12, 12, 10));
      expect(
        historical.toJson().containsKey('atStop'),
        isFalse,
        reason: 'a false flag is not written for old-reader noise',
      );
    });

    test('legacy JSON with no arrival and no log stays null', () {
      final stop = JourneyStop.fromJson({
        'role': 'waypoint',
        'name': 'Junction',
        'order': 1,
      });

      expect(stop.loggedAt, isNull);
      expect(stop.departedAt, isNull);
    });

    test('an unreadable log or departure never fails the record', () {
      final stop = JourneyStop.fromJson({
        'role': 'waypoint',
        'name': 'Junction',
        'order': 1,
        'arrivedAt': 'not a date',
        'loggedAt': 'yesterday-ish',
        'departedAt': 42,
      });

      expect(stop.name, 'Junction');
      expect(stop.arrivedAt, isNull);
      expect(stop.loggedAt, isNull);
      expect(stop.departedAt, isNull);
    });

    test('JSON round-trips both timestamps', () {
      final logged = DateTime(2026, 12, 12, 0, 3);
      final arrived = DateTime(2026, 12, 12, 10);
      final departed = arrived.add(const Duration(minutes: 12));
      final stop = _stop(
        arrivedAt: arrived,
        departedAt: departed,
        loggedAt: logged,
      );

      final restored = JourneyStop.fromJson(stop.toJson());
      expect(restored.loggedAt, logged);
      expect(restored.arrivedAt, arrived);
      expect(restored.departedAt, departed);
      expect(restored.dwellMinutes, 12);
    });

    test('clearDepartedAt puts the stop back in an at-stop state', () {
      final arrived = DateTime(2026, 12, 12, 10);
      final stop = _stop(
        arrivedAt: arrived,
        departedAt: arrived.add(const Duration(minutes: 4)),
        atStop: true,
      );

      expect(stop.copyWith(clearDepartedAt: true).departedAt, isNull);
      expect(stop.copyWith(clearDepartedAt: true).isAtStop, isTrue);
      expect(stop.copyWith(departedAt: arrived).isAtStop, isFalse);
    });
  });
}
