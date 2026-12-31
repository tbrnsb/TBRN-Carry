import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:daily_companion/services/journey_stop_detection.dart';

final _arrived = DateTime(2026, 10, 3, 7, 30);
const _minimum = Duration(minutes: 5);

Position _fix(
  int seconds, {
  double latitude = 27.70,
  double accuracy = 6,
  double speed = 0,
}) => Position(
  latitude: latitude,
  longitude: 85.3,
  timestamp: _arrived.add(Duration(seconds: seconds)).toUtc(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: speed,
  speedAccuracy: 0.2,
);

StationaryVisit _dwell(JourneyStopDetection detector) {
  for (var seconds = 0; seconds < 300; seconds += 25) {
    expect(detector.observe(_fix(seconds), _minimum), isNull);
  }
  return detector.observe(_fix(300), _minimum)!;
}

void main() {
  test('uses the first reliable stationary fix as the estimated arrival', () {
    final visit = _dwell(JourneyStopDetection());
    expect(visit.arrivedAt, _arrived);
    expect(visit.fixes, 13);
    expect(visit.departedAt, isNull);

    final restored = StationaryVisit.fromJson(visit.toJson());
    expect(restored.arrivedAt, visit.arrivedAt);
    expect(restored.lastInsideAt, visit.lastInsideAt);
  });

  test(
    'keeps both times available when confirmation happens after leaving',
    () {
      final detector = JourneyStopDetection();
      final visit = _dwell(detector);
      for (var seconds = 325; seconds < 3600; seconds += 25) {
        detector.observe(_fix(seconds), _minimum);
      }

      detector.observe(_fix(3600, latitude: 27.701, speed: 2), _minimum);
      expect(visit.departedAt, isNull, reason: 'one outside fix may be drift');
      detector.observe(_fix(3625, latitude: 27.702, speed: 2), _minimum);

      expect(visit.departedAt, _arrived.add(const Duration(hours: 1)));
      expect(
        visit.departedAt!.difference(visit.arrivedAt),
        const Duration(hours: 1),
      );
      expect(detector.current, isNull);
    },
  );

  test('poor fixes and long signal loss cannot manufacture time at a stop', () {
    final detector = JourneyStopDetection();
    detector.observe(_fix(0), _minimum);
    for (var seconds = 25; seconds < 300; seconds += 25) {
      expect(detector.observe(_fix(seconds, accuracy: 70), _minimum), isNull);
    }
    expect(detector.observe(_fix(300), _minimum), isNull);
    expect(detector.current?.arrivedAt, _arrived.add(_minimum));
  });

  test('ignoring suppresses prompts for this visit until departure', () {
    final detector = JourneyStopDetection();
    final ignored = _dwell(detector)..handled = true;
    expect(detector.observe(_fix(325), _minimum), isNull);
    detector.observe(_fix(350, latitude: 27.701, speed: 2), _minimum);
    detector.observe(_fix(375, latitude: 27.702, speed: 2), _minimum);
    expect(ignored.departedAt, _arrived.add(const Duration(seconds: 350)));

    for (var seconds = 400; seconds < 700; seconds += 25) {
      expect(detector.observe(_fix(seconds), _minimum), isNull);
    }
    final next = detector.observe(_fix(700), _minimum);
    expect(next?.arrivedAt, _arrived.add(const Duration(seconds: 400)));
    expect(next, isNot(same(ignored)));
  });

  test('brief stationary windows in moving traffic never accumulate', () {
    final detector = JourneyStopDetection();
    for (var start = 0; start < 600; start += 50) {
      final latitude = 27.7 + start / 100000;
      expect(
        detector.observe(_fix(start, latitude: latitude), _minimum),
        isNull,
      );
      expect(
        detector.observe(
          _fix(start + 25, latitude: latitude, speed: 3),
          _minimum,
        ),
        isNull,
      );
    }
  });

  test('a suspect departure inside the radius resets the outside clock', () {
    final departure = DepartureEvidence(27.7, 85.3);
    expect(departure.observe(_fix(0, latitude: 27.701)), isNull);
    expect(departure.hasOutsideEvidence, isTrue);
    expect(departure.observe(_fix(25)), isNull);
    expect(departure.hasOutsideEvidence, isFalse);
    expect(departure.observe(_fix(50, latitude: 27.701)), isNull);
    expect(
      departure.observe(_fix(75, latitude: 27.702)),
      _arrived.add(const Duration(seconds: 50)),
    );
  });
}
