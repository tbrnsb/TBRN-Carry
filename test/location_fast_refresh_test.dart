// The "opens a screen without ever prompting" promise lives in exactly one
// method: [LocationProvider.fastRefresh]. Every widget test that touches it
// spies it out of the way, so until this test nothing exercised the method
// itself, and deleting its permission guard — the whole never-prompt
// guarantee — left the suite green.
//
// This test mocks the geolocator platform channel and runs the real method,
// recording what it asks for.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:daily_companion/providers/location_provider.dart';

const _geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');

Map<String, dynamic> _fixtureFix() => <String, dynamic>{
  'latitude': 0.0,
  'longitude': 0.0,
  'timestamp': DateTime.now().millisecondsSinceEpoch,
  'accuracy': 5.0,
  'altitude': 0.0,
  'altitude_accuracy': 10.0,
  'heading': 0.0,
  'heading_accuracy': 0.0,
  'speed': 0.0,
  'speed_accuracy': 0.0,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_geolocatorChannel, null),
  );

  test(
    'fastRefresh checks the permission, never asks, and caches first',
    () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(_geolocatorChannel, (call) async {
            calls.add(call.method);
            switch (call.method) {
              case 'isLocationServiceEnabled':
                return true;
              // LocationPermission.whileInUse — a granted answer, so anything
              // that could still ask for the permission is a prompt the user
              // never asked for.
              case 'checkPermission':
                return 3;
              case 'getLastKnownPosition':
                return _fixtureFix();
              case 'getCurrentPosition':
                return _fixtureFix();
              default:
                return null;
            }
          });

      final provider = LocationProvider();
      await provider.fastRefresh();

      expect(
        calls,
        contains('checkPermission'),
        reason:
            'the read that stays silent must still find out what the '
            'permission state is',
      );
      expect(
        calls,
        isNot(contains('requestPermission')),
        reason:
            'opening a screen and pulling to refresh are not questions, and '
            'the method that answers them must never dip into the prompt',
      );

      // The permission is read BEFORE anything touches location: applying a
      // cached fix on a phone that has said no would be reading a location
      // the phone never gave this app. The ordering is the guard.
      expect(
        calls.indexOf('checkPermission'),
        lessThan(calls.indexOf('getLastKnownPosition')),
        reason: 'the permission must be checked before any location reads',
      );

      // The cached answer is applied BEFORE the live read, so the distances
      // have a number to show while the live read is in flight.
      expect(
        calls.indexOf('getLastKnownPosition'),
        lessThan(calls.indexOf('getCurrentPosition')),
        reason:
            'the cached fix must land on screen before the live read '
            'finishes',
      );
    },
  );
}
