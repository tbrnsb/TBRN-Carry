import 'package:geolocator/geolocator.dart';

/// A visit remains valid after departure so its times can be confirmed later.
class StationaryVisit {
  StationaryVisit(this.anchor)
    : lastInsideAt = anchor.timestamp,
      departure = DepartureEvidence(anchor.latitude, anchor.longitude);

  final Position anchor;
  final DepartureEvidence departure;
  DateTime get arrivedAt => anchor.timestamp.toLocal();
  DateTime lastInsideAt;
  DateTime? departedAt;
  DateTime? remindAt;
  bool handled = false;
  int fixes = 1;

  Map<String, Object?> toJson() => {
    'anchor': {
      'latitude': anchor.latitude,
      'longitude': anchor.longitude,
      'accuracy': anchor.accuracy,
      'timestamp': anchor.timestamp.millisecondsSinceEpoch,
    },
    'lastInsideAt': lastInsideAt.toIso8601String(),
    'departedAt': departedAt?.toIso8601String(),
    'remindAt': remindAt?.toIso8601String(),
    'handled': handled,
    'fixes': fixes,
  };

  static StationaryVisit fromJson(Map raw) =>
      StationaryVisit(Position.fromMap(raw['anchor']))
        ..lastInsideAt = DateTime.parse(raw['lastInsideAt'] as String)
        ..departedAt = DateTime.tryParse(raw['departedAt']?.toString() ?? '')
        ..remindAt = DateTime.tryParse(raw['remindAt']?.toString() ?? '')
        ..handled = raw['handled'] == true
        ..fixes = raw['fixes'] as int? ?? 1;
}

/// Uses only timestamped, accurate positions. A timer alone never proves time
/// spent at a place, and one outside fix never proves departure.
class JourneyStopDetection {
  static const _radius = 30.0;
  static const _maximumGap = Duration(seconds: 75);

  StationaryVisit? current;

  StationaryVisit? observe(Position fix, Duration minimumStay) {
    if (!reliable(fix)) return null;
    final existing = current;
    if (existing != null) {
      final at = fix.timestamp;
      if (!at.isAfter(existing.lastInsideAt)) return null;
      final leftAt = existing.departure.observe(fix);
      if (leftAt != null) {
        existing.departedAt = leftAt;
        current = null;
      } else {
        final drift = Geolocator.distanceBetween(
          fix.latitude,
          fix.longitude,
          existing.anchor.latitude,
          existing.anchor.longitude,
        );
        if (drift <= _radius && _slow(fix)) {
          if (at.difference(existing.lastInsideAt) > _maximumGap &&
              existing.lastInsideAt.difference(existing.anchor.timestamp) <
                  minimumStay) {
            current = StationaryVisit(fix);
            return null;
          }
          existing.lastInsideAt = at;
          existing.fixes++;
          if (!existing.handled &&
              existing.fixes >= 4 &&
              at.difference(existing.anchor.timestamp) >= minimumStay) {
            return existing;
          }
        } else if (!existing.handled &&
            drift <= DepartureEvidence.minimumDistance &&
            at.difference(existing.anchor.timestamp) < minimumStay) {
          // Rolling traffic and brief starts reset an unconfirmed dwell.
          current = null;
        }
        return null;
      }
    }
    if (_slow(fix)) current = StationaryVisit(fix);
    return null;
  }

  static bool reliable(Position fix, {double maxAccuracy = 25}) =>
      fix.accuracy.isFinite && fix.accuracy > 0 && fix.accuracy <= maxAccuracy;

  static bool _slow(Position fix) => !fix.speed.isFinite || fix.speed < 1.3;
}

class DepartureEvidence {
  DepartureEvidence(this.latitude, this.longitude);

  static const minimumDistance = 55.0;
  final double latitude;
  final double longitude;
  DateTime? _firstOutside;
  DateTime? _lastOutside;

  bool get hasOutsideEvidence => _firstOutside != null;

  DateTime? observe(Position fix) {
    if (!JourneyStopDetection.reliable(fix, maxAccuracy: 45)) return null;
    final away = Geolocator.distanceBetween(
      latitude,
      longitude,
      fix.latitude,
      fix.longitude,
    );
    if (away < minimumDistance + fix.accuracy / 2) {
      _firstOutside = null;
      _lastOutside = null;
      return null;
    }
    final at = fix.timestamp;
    final last = _lastOutside;
    if (last != null && !at.isAfter(last)) return null;
    if (last == null || at.difference(last) > const Duration(seconds: 85)) {
      _firstOutside = at;
    }
    _lastOutside = at;
    final first = _firstOutside;
    if (first == null || at.difference(first) < const Duration(seconds: 8)) {
      return null;
    }
    return first.toLocal();
  }
}
