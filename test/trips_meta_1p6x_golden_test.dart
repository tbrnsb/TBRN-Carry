// G1: a history card at 1.6x must show the whole date range plus its facts.
//
// A single overnight trip with two waypoints is the worst case: the meta reads
// "Nov 18 to Nov 19, overnight, 2 stops" beside the amount. Before the fix the
// line was one ellipsised row; this pins the two-line card.
//
//   flutter test --update-goldens test/trips_meta_1p6x_golden_test.dart
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

final DateTime _fixedNow = DateTime(2026, 11, 30, 12);

typedef _Providers = ({
  JourneyProvider journeys,
  LocationProvider locations,
  ChecklistProvider checklists,
});

Future<_Providers> _providers(WidgetTester tester, Journey trip) async {
  return (await tester.runAsync(() async {
    await StorageService().clear();
    await StorageService().addJourney(trip);
    final journeys = JourneyProvider();
    final locations = LocationProvider();
    final checklists = ChecklistProvider();
    await journeys.initialize();
    await locations.initialize();
    await checklists.initialize();
    return (journeys: journeys, locations: locations, checklists: checklists);
  }))!;
}

Widget _app(_Providers p) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
    home: const JourneysScreen(),
  ),
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('an overnight two-stop range is whole at 1.6x', (tester) async {
    usePhoneLayout(tester, const Size(412, 915));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final base = Journey(
      id: 'trip-long',
      origin: 'Ostervale',
      destination: 'Nella Ford',
      startTime: DateTime(2026, 11, 18, 7),
      endTime: DateTime(2026, 11, 19, 18),
      completed: true,
    );
    final stops = [...base.stops];
    for (var i = 0; i < 2; i++) {
      stops.insert(
        stops.length - 1,
        JourneyStop(
          journeyId: base.id,
          role: JourneyStopRole.waypoint,
          name: 'Stop ${i + 1}',
          order: i + 1,
        ),
      );
    }
    final trip = base.copyWith(
      stops: [
        for (var i = 0; i < stops.length; i++) stops[i].copyWith(order: i),
      ],
    );

    final providers = await _providers(tester, trip);
    addTearDown(providers.journeys.dispose);
    addTearDown(providers.locations.dispose);
    addTearDown(providers.checklists.dispose);

    await withClock(Clock.fixed(_fixedNow), () async {
      await tester.pumpWidget(_app(providers));
      await _settle(tester);
    });

    expect(
      find.text('${journeyRangeLabel(trip)}, Overnight, 2 stops'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/design_final/trips_meta_1p6x.png'),
    );
  });
}
