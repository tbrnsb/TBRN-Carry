import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/location.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// A fix at 0°, 0° — so the test place at 0.4435°N is ~49.3 km straight
/// north, which is the distance the user reported (49314 m) rounded.
Position _here() => Position(
  latitude: 0,
  longitude: 0,
  timestamp: DateTime.utc(2026, 10, 24),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// A fix whose age and accuracy the test chooses, rather than inherits from
/// whatever the machine's clock was doing when the fixture was written.
///
/// [age] is subtracted from "now", so a zero age is fresh on any machine and a
/// ten-minute age is stale on any machine — neither depends on the date the
/// suite happens to run.
Position _fix({double accuracy = 5, Duration age = Duration.zero}) => Position(
  latitude: 0,
  longitude: 0,
  // The app clock, not the wall clock: inside a test the app clock starts
  // when the zone does, and a wall-clock stamp would mix two clocks a
  // sub-second apart — enough to turn "2 min ago" into "1 min ago".
  timestamp: clock.now().subtract(age),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Location _place() => Location(
  // A fixed id, so the detail screen's lookup lands on the SAME record the
  // provider holds — a random UUID would miss and report a distance of zero.
  id: 'test-place-north',
  name: 'North Point',
  latitude: 0.4435,
  longitude: 0,
  description: 'Test place',
);

/// The place's own coordinates, exactly as the tile prints them.
const _placeCoords = '0.4435, 0.0000';

/// Matches the old raw-metres output (`49314 m away`, `49314 m`) and nothing
/// else — in particular NOT "Triggers within 150 m", which is a radius under a
/// kilometre and correctly written in metres.
final _rawMetres = RegExp(r'\d{4,} m(\s|$)');

/// A provider holding exactly [_place], with leftovers from earlier tests in
/// this file wiped first (Hive boxes persist across tests in one file).
Future<LocationProvider> _placeProvider(
  WidgetTester tester, {
  bool withFix = true,
  double radiusMeters = Location.defaultRadiusMeters,
}) async {
  final provider = (await tester.runAsync(() async {
    final p = LocationProvider();
    await p.initialize();
    for (final existing in [...p.locations]) {
      await p.deleteLocation(existing.id);
    }
    await p.addLocation(_place().copyWith(radiusMeters: radiusMeters));
    return p;
  }))!;
  if (withFix) provider.debugSetCurrentPosition(_fix());
  return provider;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app({
  required LocationProvider provider,
  required Widget home,
  ThemeData? theme,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocationProvider>.value(value: provider),
      // The Places list folds these two into the ledger line under each
      // place, so the harness has to carry what the app carries.
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(theme: theme ?? AppTheme.dark(), home: home),
  );
}

/// A provider that counts the one call the primer guards and does not touch a
/// Hive box or the phone.
class _PrimerProvider extends LocationProvider {
  int positionRequests = 0;

  @override
  List<Location> get locations => [_place()];

  @override
  Future<void> fastRefresh() async {}

  @override
  Future<void> startWatchingPosition() async {}

  @override
  Future<void> stopWatchingPosition() async {}

  @override
  Future<void> updateCurrentPosition() async => positionRequests++;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  group('the Places list is a directory, not a distance readout', () {
    testWidgets('no place row prints a distance or raw metres', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Disposed in this test's `finally`: flutter's end-of-test verification
      // runs BEFORE package:test teardown callbacks, so addTearDown is too late.
      final handle = tester.ensureSemantics();

      final provider = await _placeProvider(tester);
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);
      try {
        // The owner removed the per-row distance: a directory lists places,
        // its detail and map carry the measurement.
        expect(find.textContaining('49.3 km'), findsNothing);
        expect(find.bySemanticsLabel('49.3 kilometres away'), findsNothing);

        // No Text anywhere on the screen carries raw metres — this is the
        // assertion that fails on the old code ("49314 m away").
        expect(
          find.byWidgetPredicate(
            (w) => w is Text && _rawMetres.hasMatch(w.data ?? ''),
          ),
          findsNothing,
          reason: 'the list is still printing raw metres',
        );

        // The row still states its name and its ledger line.
        expect(find.text('North Point'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('place-ledger-none-test-place-north')),
          findsOneWidget,
        );
        // The list is a directory: coordinates belong to the detail, not here.
        expect(find.textContaining(_placeCoords), findsNothing);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('no fix shows the same directory row, never 0 m', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester, withFix: false);
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      expect(find.textContaining('49.3 km'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && _rawMetres.hasMatch(w.data ?? ''),
        ),
        findsNothing,
      );
      // No coordinates either: they were the grey second line this list no
      // longer prints. The name identifies the place; the DEFAULT radius is
      // not repeated on every row.
      expect(find.textContaining(_placeCoords), findsNothing);
      expect(
        find.byKey(const ValueKey('place-radius-test-place-north')),
        findsNothing,
      );
    });

    testWidgets(
      'search matches words in either order and closes without changing places',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final provider = await _placeProvider(tester);
        await tester.pumpWidget(
          _app(provider: provider, home: const LocationsScreen()),
        );
        await _settle(tester);
        final search = find.byKey(const ValueKey('places-search'));
        expect(search, findsOneWidget);
        await tester.tap(search);
        await _settle(tester);
        await tester.enterText(search, ' point   NORTH ');
        await _settle(tester);
        expect(find.text('North Point'), findsOneWidget);
        await tester.enterText(search, 'South');
        await _settle(tester);
        expect(find.text('No saved places match your search.'), findsOneWidget);
        expect(find.text('North Point'), findsNothing);
        await tester.tap(find.byTooltip('Close place search'));
        await _settle(tester);
        expect(find.text('North Point'), findsOneWidget);
        expect(provider.locations, hasLength(1));
      },
    );

    testWidgets('the directory can sort by name while keeping search active', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await _placeProvider(tester);
      await tester.runAsync(
        () => provider.addLocation(
          Location(
            id: 'test-place-east',
            name: 'East Point',
            latitude: 0,
            longitude: 0.5,
            description: '',
          ),
        ),
      );

      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);
      final search = find.byKey(const ValueKey('places-search'));
      await tester.enterText(search, 'Point');
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('places-sort')));
      await _settle(tester);
      await tester.tap(find.text('Name A–Z'));
      await _settle(tester);

      expect(find.text('Point'), findsOneWidget);
      expect(find.text('Search results'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('East Point')).dy,
        lessThan(tester.getTopLeft(find.text('North Point')).dy),
      );
    });

    testWidgets(
      'the saved place count stays beside the heading above device status',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        final provider = await _placeProvider(tester);
        await tester.pumpWidget(
          _app(provider: provider, home: const LocationsScreen()),
        );
        await _settle(tester);

        final summary = find.byKey(const ValueKey('places-summary'));
        expect(summary, findsOneWidget);
        expect(find.text('Saved places'), findsOneWidget);
        expect(find.text('1'), findsOneWidget);
        expect(
          tester.getRect(summary).top,
          greaterThanOrEqualTo(
            tester.getRect(find.text('Saved places')).bottom,
          ),
        );
        expect(
          tester.getCenter(find.text('1')).dy,
          closeTo(tester.getCenter(find.text('Saved places')).dy, 1),
        );
      },
    );
  });

  group('the place detail shows the same distance', () {
    testWidgets('distance line reads 49.3 km away, spelled for a reader', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final handle = tester.ensureSemantics();

      final locations = await _placeProvider(tester);
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;
      final transactions = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: LocationDetailScreen(location: _place()),
          ),
        ),
      );
      await _settle(tester);
      try {
        expect(find.text('49.3 km away'), findsOneWidget);
        expect(find.bySemanticsLabel('49.3 kilometres away'), findsOneWidget);
        // The DEFAULT radius is still stated here, where it is the rule this
        // place applies; only the directory row omits it.
        expect(find.text('50 m radius'), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) => w is Text && _rawMetres.hasMatch(w.data ?? ''),
          ),
          findsNothing,
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets('the detail states the distance without a prose explainer', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final locations = await _placeProvider(tester);
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;
      final transactions = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: LocationDetailScreen(location: _place()),
          ),
        ),
      );
      await _settle(tester);

      // The number is a fact about the place; the sentence explaining what
      // kind of number it is lives in Help, not under every saved place.
      expect(find.textContaining('49.3 km away'), findsOneWidget);
      expect(find.textContaining('straight-line from you'), findsNothing);
      expect(find.textContaining('not a travel route'), findsNothing);
    });

    testWidgets('with no fix the detail shows no distance line at all', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // The screen was opened with no fix at all — e.g. location never
      // granted. There is no distance to state, so the header states the
      // facts it does have (coordinates, radius) and says nothing about a
      // measurement it cannot make.
      final locations = await _placeProvider(tester, withFix: false);
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;
      final transactions = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: LocationDetailScreen(location: _place()),
          ),
        ),
      );
      await _settle(tester);

      expect(
        find.byKey(const ValueKey('fix-line')),
        findsNothing,
        reason: 'no fix is an absent line, not a dash with an explainer',
      );
      expect(find.text('—'), findsNothing);
      expect(find.textContaining('away'), findsNothing);
      expect(find.textContaining('straight-line from you'), findsNothing);
      // The facts the header does have are still on screen.
      expect(find.text(_placeCoords), findsOneWidget);
      expect(find.text('50 m radius'), findsOneWidget);
    });

    testWidgets('a stale fix says so under the distance', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final locations = await _placeProvider(tester);
      locations.debugSetCurrentPosition(
        _fix(accuracy: 3, age: const Duration(days: 2)),
      );
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;
      final transactions = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ],
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: LocationDetailScreen(location: _place()),
          ),
        ),
      );
      await _settle(tester);

      // The distance is still shown — it is the best number there is — but
      // it can no longer claim to be current: the Places list one screen
      // away says "Stale — refresh" and this screen staying quiet about it
      // would read as agreement.
      expect(find.textContaining('49.3 km away'), findsOneWidget);
      expect(
        find.textContaining('stale fix'),
        findsOneWidget,
        reason: 'the detail must not print a number as if it were current',
      );
      expect(
        find.bySemanticsLabel('49.3 kilometres away, stale fix'),
        findsOneWidget,
      );
    });
  });

  group('the Places screen says how good and how old its fix is', () {
    testWidgets('no fix is one row: Location off, plus Enable, never 0 m', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester, withFix: false);
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      // THE WHOLE NO-FIX MESSAGE is one muted state word and one action. The
      // dash, the satellite icon and the paragraph that explained the cause
      // are gone; a directory does not narrate.
      expect(find.byKey(const ValueKey('location-off')), findsOneWidget);
      expect(find.text('Location off'), findsOneWidget);
      expect(find.byKey(const ValueKey('location-enable')), findsOneWidget);
      expect(find.text('Enable'), findsOneWidget);
      expect(find.text('—'), findsNothing);
      expect(find.byIcon(Icons.satellite_alt_rounded), findsNothing);
      expect(
        find.textContaining('Location services are turned off'),
        findsNothing,
        reason: 'the explanation belongs in Help, not over the list',
      );

      // The place's RADIUS is a number of its own ("50 m") and is legitimately
      // shown with no fix; a zero DISTANCE is not. So the guard names the
      // distance instead of banning every string that ends in "0 m".
      expect(
        find.text('0 m'),
        findsNothing,
        reason: 'there is no fix, so no zero distance may be shown',
      );
      expect(
        find.textContaining(', 0 m'),
        findsNothing,
        reason: 'and the distance line must not append one either',
      );
      // 50 m is the default every place starts with, so the row does not say
      // it; the place detail still does.
      expect(find.text('50 m radius'), findsNothing);
    });

    testWidgets(
      'the first Enable explains location, and Not now asks nothing',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        final provider = _PrimerProvider();
        await tester.pumpWidget(
          _app(provider: provider, home: const LocationsScreen()),
        );
        await _settle(tester);

        await tester.tap(find.byKey(const ValueKey('location-enable')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('location-primer')), findsOneWidget);
        expect(find.text('Use your location?'), findsOneWidget);
        expect(
          find.textContaining(
            'TBRN uses your location on this phone to show distances',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('OpenStreetMap'), findsOneWidget);
        expect(find.text('Not now'), findsOneWidget);
        expect(find.text('Continue'), findsOneWidget);

        // Not now closes the explanation and runs nothing.
        await tester.tap(find.text('Not now'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('location-primer')), findsNothing);
        expect(provider.positionRequests, 0);
        expect(provider.locationPrimerShown, isTrue);

        // Once per session: the next tap goes straight to the action.
        await tester.tap(find.byKey(const ValueKey('location-enable')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('location-primer')), findsNothing);
        expect(provider.positionRequests, 1);
      },
    );

    testWidgets('a changed radius is shown, the default is not', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(
        tester,
        withFix: false,
        radiusMeters: 120,
      );
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      expect(find.text('120 m radius'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('place-radius-test-place-north')),
        findsOneWidget,
      );
      expect(find.text('50 m radius'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a stale fix is called stale, in exactly those words', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester);
      // _here() is dated two days back: an old fix presented as current is the
      // bug this screen is fixing.
      provider.debugSetCurrentPosition(_here());
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      expect(
        find.text('Stale — refresh'),
        findsOneWidget,
        reason: 'a fix older than the staleness window must say so',
      );
    });

    testWidgets('a standing user fix line ages to stale while nothing moves', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester);
      provider.debugSetCurrentPosition(_fix(age: const Duration(minutes: 2)));
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);
      expect(find.text('Stale — refresh'), findsNothing);

      // The screen stays open, the user is standing still, and nothing
      // notifies the Consumer: the stream only fires after 50 m of movement.
      // The only thing that keeps an old fix honest is the fix line itself
      // re-reading the clock.
      await tester.pump(const Duration(minutes: 4));
      await tester.pump(const Duration(seconds: 1));

      expect(
        find.text('Stale — refresh'),
        findsOneWidget,
        reason:
            'six fix-minutes have passed with no rebuild — the fix line must '
            'have ticked on its own, or a standing user reads "just now" for '
            'hours',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fresh fix states its age and its accuracy', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester);
      provider.debugSetCurrentPosition(_fix(accuracy: 12.4));
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      expect(find.textContaining('Updated just now'), findsOneWidget);
      expect(find.textContaining('±12 m'), findsOneWidget);
      expect(find.text('Stale — refresh'), findsNothing);
    });

    testWidgets('an old-but-recent fix counts its minutes, not its seconds', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester);
      provider.debugSetCurrentPosition(_fix(age: const Duration(minutes: 2)));
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      expect(find.textContaining('Updated 2 min ago'), findsOneWidget);
      expect(find.text('Stale — refresh'), findsNothing);
    });

    testWidgets(
      'a fix worse than 100 m keeps its accuracy in the status card',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        final provider = await _placeProvider(tester);
        provider.debugSetCurrentPosition(_fix(accuracy: 150));
        await tester.pumpWidget(
          _app(provider: provider, home: const LocationsScreen()),
        );
        await _settle(tester);

        // The status card still states the poor fix, while the row no longer
        // prints a distance at all.
        expect(find.textContaining('±150 m'), findsOneWidget);
        expect(find.textContaining('49.3 km'), findsNothing);
      },
    );
  });

  group('the Places screen carries no explanatory prose', () {
    testWidgets('the distance explanation now lives in Help only', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _placeProvider(tester);
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      // The row no longer states a distance; the paragraph under it was never
      // there either.
      expect(find.textContaining('49.3 km'), findsNothing);
      expect(find.byKey(const ValueKey('distance-explainer')), findsNothing);
      expect(find.textContaining('straight-line from you'), findsNothing);
      expect(find.textContaining('not a travel route'), findsNothing);
      expect(
        find.textContaining('only while this screen is open'),
        findsNothing,
        reason: 'a directory states facts; Help explains what they measure',
      );
      // With a fix the row reports the fix, not a location-off state.
      expect(find.byKey(const ValueKey('location-off')), findsNothing);
    });
  });

  group('pull-to-refresh refreshes both halves of the screen', () {
    testWidgets('it reloads the places and takes a position, not just one', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = await _spyProvider(tester);
      await tester.pumpWidget(
        _app(provider: provider, home: const LocationsScreen()),
      );
      await _settle(tester);

      final indicator = tester.widget<RefreshIndicator>(
        find.byType(RefreshIndicator),
      );
      await indicator.onRefresh();
      await _settle(tester);

      expect(
        provider.placesReloaded,
        isTrue,
        reason: 'the saved places are still reloaded on pull',
      );
      expect(
        provider.positionRefreshed,
        isTrue,
        reason:
            'and the distance must be re-measured — reloading the places '
            'alone leaves the number on screen where it was',
      );
    });
  });
  testWidgets('Dot draws the Add place FAB as a pill', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _placeProvider(tester);

    await tester.pumpWidget(
      _app(
        provider: provider,
        home: const LocationsScreen(showMap: false),
        theme: AppTheme.darkFor(AppPalette.dot),
      ),
    );
    await _settle(tester);

    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    final tokens = AppTokens.of(tester.element(find.byType(LocationsScreen)));
    expect(tokens.isDot, isTrue);
    expect(
      fab.shape,
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(tokens.controlRadius),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the map entry is offered only when the app has it enabled', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await _placeProvider(tester);

    await tester.pumpWidget(
      _app(provider: provider, home: const LocationsScreen(showMap: true)),
    );
    await _settle(tester);

    expect(find.byTooltip('Open map'), findsOneWidget);
  });
}

/// Records the two calls a pull-to-refresh has to make, and does neither.
///
/// Both are overridden rather than spied on afterwards because the real ones
/// talk to Hive and to the GPS, and neither answers inside a fake-async widget
/// test. What is under test is which of them the screen REACHES for.
class _RefreshSpy extends LocationProvider {
  bool placesReloaded = false;
  bool positionRefreshed = false;

  @override
  Future<void> initialize() async {
    placesReloaded = true;
  }

  @override
  Future<void> updateCurrentPosition() async {
    positionRefreshed = true;
  }
}

/// [_RefreshSpy] holding exactly [_place], with leftovers from earlier tests
/// in this file wiped first. Seeding goes through `loadLocations` + the
/// non-overridden `addLocation`, so the real storage path is used once, inside
/// [WidgetTester.runAsync] where it can actually complete.
Future<_RefreshSpy> _spyProvider(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final p = _RefreshSpy();
    await p.loadLocations();
    for (final existing in [...p.locations]) {
      await p.deleteLocation(existing.id);
    }
    await p.addLocation(_place());
    return p;
  }))!;
}
