import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// A fix [accuracy] metres out, taken [age] ago.
///
/// Ages are relative to the moment the test runs, so "fresh" and "stale" mean
/// the same thing on any machine and on any date.
Position _fix({double accuracy = 5, Duration age = Duration.zero}) => Position(
  latitude: 0,
  longitude: 0,
  timestamp: DateTime.now().subtract(age),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app({required LocationProvider provider, required Widget home}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocationProvider>.value(value: provider),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(theme: AppTheme.dark(), home: home),
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  group('a position stream moves the fix, but only real movement does', () {
    test(
      'an update at least 50 m away replaces the fix and notifies',
      () async {
        final provider = LocationProvider();
        provider.debugSetCurrentPosition(_fix());
        final controller = StreamController<Position>.broadcast();
        provider.debugPositionStreamOverride = () => controller.stream;
        var notified = 0;
        provider.addListener(() => notified++);
        addTearDown(controller.close);

        await provider.startWatchingPosition();
        expect(provider.isWatchingPosition, isTrue);

        // 0.001° of longitude on the equator: ~111 m.
        controller.add(_fix());
        controller.add(
          Position(
            latitude: 0,
            longitude: 0.001,
            timestamp: DateTime.now(),
            accuracy: 5,
            altitude: 0,
            altitudeAccuracy: 10,
            heading: 0,
            headingAccuracy: 0,
            speed: 0,
            speedAccuracy: 0,
          ),
        );
        await pumpEventQueue();

        expect(provider.currentPosition!.longitude, 0.001);
        expect(notified, greaterThan(0));
        expect(provider.status, LocationStatus.ready);

        await provider.stopWatchingPosition();
      },
    );

    test('a move under 50 m leaves the fix where it was', () async {
      final provider = LocationProvider();
      provider.debugSetCurrentPosition(_fix());
      final controller = StreamController<Position>.broadcast();
      provider.debugPositionStreamOverride = () => controller.stream;
      var notified = 0;
      provider.addListener(() => notified++);
      addTearDown(controller.close);

      await provider.startWatchingPosition();

      // 0.0001° of longitude on the equator: ~11 m.
      controller.add(
        Position(
          latitude: 0,
          longitude: 0.0001,
          timestamp: DateTime.now(),
          accuracy: 5,
          altitude: 0,
          altitudeAccuracy: 10,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        ),
      );
      await pumpEventQueue();

      expect(
        provider.currentPosition!.longitude,
        0,
        reason: 'a fidget must not re-measure every distance on the screen',
      );
      expect(notified, 0);

      await provider.stopWatchingPosition();
    });

    test(
      'a stop during the start wait leaves no subscription behind',
      () async {
        final provider = LocationProvider();
        final controller = StreamController<Position>.broadcast();
        provider.debugPositionStreamOverride = () => controller.stream;
        addTearDown(controller.close);

        // The production race: startWatchingPosition yields while it reads the
        // permission, and the screen that asked for the stream can be disposed
        // inside that window. The barrier stands in for that await in tests —
        // the stream seam cannot reproduce it, because an overridden stream
        // skips the permission read entirely.
        final barrier = Completer<void>();
        provider.debugWatchStartBarrier = barrier.future;

        final start = provider.startWatchingPosition();
        expect(provider.isWatchingPosition, isFalse);

        // The screen is gone before the wait resolves.
        await provider.stopWatchingPosition();
        barrier.complete();
        await start;

        expect(
          provider.isWatchingPosition,
          isFalse,
          reason:
              'the subscription was installed after its owner was disposed — '
              'a GPS would listen for the rest of the session while the UI '
              'claims refreshes only run while the screen is open',
        );
        expect(controller.hasListener, isFalse);
      },
    );

    test('starting twice leaves no subscription behind', () async {
      final provider = LocationProvider();
      final controller = StreamController<Position>.broadcast();
      provider.debugPositionStreamOverride = () => controller.stream;
      addTearDown(controller.close);

      // The guard is the point: two subscriptions would each apply their own
      // copy of every update, and cancelling one would leak the other for the
      // rest of the session.
      await provider.startWatchingPosition();
      await provider.startWatchingPosition();
      expect(provider.isWatchingPosition, isTrue);

      await provider.stopWatchingPosition();

      expect(
        controller.hasListener,
        isFalse,
        reason:
            'a second subscription survived the stop and is still listening',
      );
    });

    test('a denial from the stream is reported, not thrown', () async {
      final provider = LocationProvider();
      final controller = StreamController<Position>.broadcast();
      provider.debugPositionStreamOverride = () => controller.stream;
      addTearDown(controller.close);

      await provider.startWatchingPosition();
      controller.addError(PermissionDeniedException('denied'));
      await pumpEventQueue();

      expect(provider.status, LocationStatus.permissionDenied);
      expect(provider.isWatchingPosition, isTrue);

      await provider.stopWatchingPosition();
    });
  });

  group('the stream lives exactly as long as the Places screen does', () {
    testWidgets('disposing the screen cancels the subscription', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = LocationProvider();
      final controller = StreamController<Position>.broadcast();
      provider.debugPositionStreamOverride = () => controller.stream;
      addTearDown(controller.close);

      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      expect(
        controller.hasListener,
        isTrue,
        reason: 'the screen follows movement while it is open',
      );

      // The screen leaves — another tab, a back press — and the subscription
      // must go with it: a leaked one keeps a GPS running for a screen nobody
      // is looking at, and any update it delivers lands on a disposed State.
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await _settle(tester);

      expect(
        controller.hasListener,
        isFalse,
        reason: 'the subscription outlived the screen that asked for it',
      );

      // Delivered into the void: nobody is listening, and nothing may throw.
      controller.add(_fix());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('returning to the app refreshes the fix', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = _OpenSpy();
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      provider.fastRefreshCalls = 0;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      expect(
        provider.fastRefreshCalls,
        greaterThan(0),
        reason:
            'a phone that was locked and comes back must not keep showing the '
            'distance from before it was put away',
      );
    });
  });
}

/// Counts the open-screen refresh the screen performs, without taking a fix.
///
/// The real one asks the platform for a position, and a platform that answers
/// inside a fake-async widget test would be a platform the tests could not
/// control. What is under test is that the screen REACHES for it.
class _OpenSpy extends LocationProvider {
  int fastRefreshCalls = 0;

  @override
  Future<void> fastRefresh() async {
    fastRefreshCalls++;
  }
}
