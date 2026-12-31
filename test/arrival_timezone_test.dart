// Arrival timestamps identify an instant. The device's time zone determines
// the date and time displayed in the journey log.

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

import 'package:daily_companion/models/journey.dart';
import 'package:daily_companion/utils/format.dart';

void main() {
  // 04:00 UTC is 09:45 in Nepal. CI also runs this file in Kathmandu
  // to exercise a non-zero offset on runners whose default zone is UTC.
  final storedUtc = DateTime.utc(2026, 11, 29, 4, 0);

  group('a UTC arrival read from storage', () {
    test('is converted to local without changing the instant', () {
      final json = <String, dynamic>{
        'id': 'stop-1',
        'journeyId': 'trip-1',
        'role': 'destination',
        'name': 'Pokhara',
        'order': 1,
        'arrivedAt': storedUtc.toIso8601String(),
      };

      final stop = JourneyStop.fromJson(json);

      expect(stop.arrivedAt, isNotNull);
      expect(stop.arrivedAt!.isUtc, isFalse);
      expect(stop.arrivedAt!.isAtSameMomentAs(storedUtc), isTrue);
      final local = storedUtc.toLocal();
      expect(stop.arrivedAt!.timeZoneOffset, local.timeZoneOffset);
      expect(stop.arrivedAt!.hour, local.hour);
      expect(stop.arrivedAt!.minute, local.minute);

      // READING NEVER REWRITES THE RECORD. The raw JSON still carries the Z
      // the watcher stored; the conversion is in memory only.
      expect(json['arrivedAt'], '2026-11-29T04:00:00.000Z');
    });

    test('a local arrival stays local', () {
      final local = DateTime(2026, 11, 29, 9, 45);
      final stop = JourneyStop.fromJson({
        'id': 'stop-2',
        'journeyId': 'trip-1',
        'role': 'waypoint',
        'name': 'Lunch',
        'order': 1,
        'arrivedAt': local.toIso8601String(),
      });

      expect(stop.arrivedAt!.isUtc, isFalse);
      expect(stop.arrivedAt, local);
    });
  });

  group('display', () {
    test('formats a UTC instant in the watcher\'s local zone', () {
      expect(storedUtc.isUtc, isTrue);
      final local = storedUtc.toLocal();

      expect(AppFormat.time(storedUtc), DateFormat.jm().format(local));
      if (local.timeZoneOffset != Duration.zero) {
        expect(
          AppFormat.time(storedUtc),
          isNot(DateFormat.jm().format(storedUtc)),
          reason: 'The display must use the local clock.',
        );
      }
      expect(AppFormat.shortDate(storedUtc), DateFormat.yMMMd().format(local));
      expect(
        AppFormat.dateTime(storedUtc),
        DateFormat.yMMMd().add_jm().format(local),
      );
    });
  });

  group('the journey log', () {
    test('sorts a converted arrival after the local trip start', () {
      final localArrival = storedUtc.toLocal();
      final start = localArrival.subtract(const Duration(minutes: 45));
      if (localArrival.timeZoneOffset ==
          const Duration(hours: 5, minutes: 45)) {
        expect(start.hour, 9);
        expect(start.minute, 0);
        expect(localArrival.hour, 9);
        expect(localArrival.minute, 45);
      }
      final journey = Journey(
        id: 'trip-1',
        startTime: start,
        stops: [
          JourneyStop(
            journeyId: 'trip-1',
            role: JourneyStopRole.origin,
            name: 'Kathmandu',
            order: 0,
          ),
          JourneyStop(
            journeyId: 'trip-1',
            role: JourneyStopRole.destination,
            name: 'Pokhara',
            order: 1,
            arrivedAt: localArrival,
          ),
        ],
      );

      final entries = buildJourneyLog(journey, const []);

      expect(entries.map((entry) => entry.title), [
        'Trip started',
        'Arrived at Pokhara',
      ]);
      expect(entries.first.at.isBefore(entries.last.at), isTrue);
      expect(entries.last.at.isAtSameMomentAs(storedUtc), isTrue);
      expect(
        AppFormat.time(entries.last.at),
        DateFormat.jm().format(localArrival),
      );
    });
  });
}
