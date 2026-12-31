import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

enum JourneyLocationCadence { moving, stationary, parked, usual, nearby }

/// Android cadence changes keep the same foreground location session alive.
class JourneyLocationFeed {
  static const _events = EventChannel(
    'com.tbrnsb.daily_companion/journey_positions',
  );
  static const _control = MethodChannel(
    'com.tbrnsb.daily_companion/journey_positions/control',
  );

  static Stream<Position> positions(JourneyLocationCadence cadence) => _events
      .receiveBroadcastStream(cadence.name)
      .map(
        (event) => Position.fromMap(Map<String, dynamic>.from(event as Map)),
      );

  static Future<void> changeCadence(JourneyLocationCadence cadence) =>
      _control.invokeMethod<void>('changeCadence', cadence.name);
}
