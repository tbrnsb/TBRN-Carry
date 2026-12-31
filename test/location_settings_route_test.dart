// The "Enable location" action on the Places screen routes the user to
// wherever their problem can actually be fixed. There are two problems and
// two destinations: the phone's location SERVICES toggle lives on the
// system's location page, the app's permissions live on the app's own
// Settings page. B3's util opened the app's page for both — for a
// `serviceDisabled` phone that meant a Settings page with no location
// toggle on it, next to a CTA that promised the toggle was there.
//
// These tests mock the geolocator platform channel, open the screen in each
// state, and record which Settings page the CTA actually goes to.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/location.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

const _geolocatorChannel = MethodChannel('flutter.baseflow.com/geolocator');

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_geolocatorChannel, null),
  );

  Future<List<String>> pumpPlaces(
    WidgetTester tester,
    LocationStatus status,
  ) async {
    final methods = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_geolocatorChannel, (call) async {
          methods.add(call.method);
          return true;
        });

    final provider = (await tester.runAsync(() async {
      final p = LocationProvider();
      await p.initialize();
      for (final existing in [...p.locations]) {
        await p.deleteLocation(existing.id);
      }
      await p.addLocation(
        Location(
          name: 'North Point',
          latitude: 0.4435,
          longitude: 0,
          description: 'Test place',
        ),
      );
      return p;
    }))!;
    // The state the phone reports, which no test machine can produce for
    // itself: service toggles and forever-denials are device answers.
    provider.debugSetStatus(status);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<LocationProvider>.value(value: provider),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ChangeNotifierProvider(create: (_) => SettingsProvider()),
        ],
        child: const MaterialApp(home: LocationsScreen()),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return methods;
  }

  testWidgets('a service-disabled phone goes to the system location page', (
    tester,
  ) async {
    final methods = await pumpPlaces(tester, LocationStatus.serviceDisabled);
    // One word, one action: the row is `Location off` + `Enable`. The first
    // tap in a session explains location before the phone is asked, so the
    // route runs from Continue.
    await tester.tap(find.byKey(const ValueKey('location-enable')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('location-primer-continue')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(
      methods,
      contains('openLocationSettings'),
      reason:
          'the app page has no location toggle on it, so the CTA cannot '
          'fix the stated problem from there',
    );
    expect(
      methods,
      isNot(contains('openAppSettings')),
      reason: 'the app page is the WRONG page for a service toggle',
    );
  });

  testWidgets('a forever-denied permission still goes to the app page', (
    tester,
  ) async {
    final methods = await pumpPlaces(
      tester,
      LocationStatus.permissionDeniedForever,
    );
    // One word, one action: the row is `Location off` + `Enable`. The first
    // tap in a session explains location before the phone is asked, so the
    // route runs from Continue.
    await tester.tap(find.byKey(const ValueKey('location-enable')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('location-primer-continue')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(methods, contains('openAppSettings'));
  });
}
