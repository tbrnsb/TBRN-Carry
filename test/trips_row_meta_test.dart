import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A trip with [waypoints] named stops between the two ends.
Journey _trip({
  required String id,
  required DateTime start,
  required DateTime end,
  int waypoints = 0,
}) {
  final base = Journey(
    id: id,
    origin: 'Kathmandu',
    destination: 'Pokhara',
    startTime: start,
    endTime: end,
    completed: true,
  );
  final stops = [...base.stops];
  for (var i = 0; i < waypoints; i++) {
    stops.insert(
      stops.length - 1,
      JourneyStop(
        journeyId: id,
        role: JourneyStopRole.waypoint,
        name: 'Stop ${i + 1}',
        order: i + 1,
      ),
    );
  }
  return base.copyWith(
    stops: [for (var i = 0; i < stops.length; i++) stops[i].copyWith(order: i)],
  );
}

typedef _Providers = ({
  JourneyProvider journeys,
  LocationProvider locations,
  ChecklistProvider checklists,
});

Future<_Providers> _providers(WidgetTester tester, List<Journey> trips) async {
  final p = (await tester.runAsync(() async {
    await StorageService().clear();
    for (final trip in trips) {
      await StorageService().addJourney(trip);
    }
    final journeys = JourneyProvider();
    final locations = LocationProvider();
    final checklists = ChecklistProvider();
    await journeys.initialize();
    await locations.initialize();
    await checklists.initialize();
    return (journeys: journeys, locations: locations, checklists: checklists);
  }))!;
  addTearDown(p.journeys.dispose);
  addTearDown(p.locations.dispose);
  addTearDown(p.checklists.dispose);
  return p;
}

Widget _app(_Providers p) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: const JourneysScreen(),
  ),
);

Finder _rowMeta(String id, String text) =>
    find.descendant(of: find.byKey(ValueKey(id)), matching: find.text(text));

void main() {
  setUpAll(() async {
    // The app's face, not the test runner's full-em placeholder: a date range
    // measured in Ahem is wider than any phone ever draws it.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('a row is one title and one comma-joined meta line', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final sameDayStart = DateTime(2026, 11, 3, 6);
    final sameDayEnd = DateTime(2026, 11, 3, 8);
    final overnightStart = DateTime(2026, 11, 10, 22);
    final overnightEnd = DateTime(2026, 11, 11, 6);
    final oneStopStart = DateTime(2026, 11, 17, 6);
    final oneStopEnd = DateTime(2026, 11, 17, 9);
    final twoStopStart = DateTime(2026, 11, 24, 6);
    final twoStopEnd = DateTime(2026, 11, 24, 10);

    final trips = [
      _trip(id: 'same-day', start: sameDayStart, end: sameDayEnd),
      _trip(id: 'overnight', start: overnightStart, end: overnightEnd),
      _trip(id: 'one-stop', start: oneStopStart, end: oneStopEnd, waypoints: 1),
      _trip(
        id: 'two-stops',
        start: twoStopStart,
        end: twoStopEnd,
        waypoints: 2,
      ),
    ];
    final p = await _providers(tester, trips);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    final sameDayRange = journeyRangeLabel(trips[0]);
    final overnightRange = journeyRangeLabel(trips[1]);
    final oneStopRange = journeyRangeLabel(trips[2]);
    final twoStopRange = journeyRangeLabel(trips[3]);

    expect(_rowMeta('same-day', sameDayRange), findsOneWidget);
    expect(_rowMeta('overnight', '$overnightRange, Overnight'), findsOneWidget);
    expect(_rowMeta('one-stop', oneStopRange), findsOneWidget);
    expect(_rowMeta('two-stops', '$twoStopRange, 2 stops'), findsOneWidget);

    // The trailing facts are on the meta line, not a third line of their own.
    expect(find.text('Overnight'), findsNothing);
    expect(find.text('1 stop'), findsNothing);
    expect(find.text('2 stops'), findsNothing);

    // No visible middle dot in any row.
    for (final id in ['same-day', 'overnight', 'one-stop', 'two-stops']) {
      expect(
        find.descendant(
          of: find.byKey(ValueKey(id)),
          matching: find.textContaining('·'),
        ),
        findsNothing,
        reason: '$id must not use a middle-dot meta string',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a multi-day trip states its length, not overnight', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final fiveDayStart = DateTime(2026, 12, 12, 6);
    final fiveDayEnd = DateTime(2026, 12, 16, 20);
    final oneNightStart = DateTime(2026, 12, 20, 22);
    final oneNightEnd = DateTime(2026, 12, 21, 6);
    final fiveDay = _trip(id: 'five-day', start: fiveDayStart, end: fiveDayEnd);
    final oneNight = _trip(
      id: 'one-night',
      start: oneNightStart,
      end: oneNightEnd,
    );
    final p = await _providers(tester, [fiveDay, oneNight]);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    // Two or more nights: the count is the useful fact. "Overnight" for a
    // five-day tour was the bug this replaced.
    expect(
      _rowMeta('five-day', '${journeyRangeLabel(fiveDay)}, 5 days'),
      findsOneWidget,
    );
    // Exactly one night keeps the word.
    expect(
      _rowMeta('one-night', '${journeyRangeLabel(oneNight)}, Overnight'),
      findsOneWidget,
    );
    expect(find.textContaining('5 days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 1.6x the full range wraps, never trimmed', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final trip = _trip(
      id: 'overnight-two-stops',
      start: DateTime(2026, 11, 18, 7),
      end: DateTime(2026, 11, 19, 18),
      waypoints: 2,
    );
    final p = await _providers(tester, [trip]);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    final fullMeta = '${journeyRangeLabel(trip)}, Overnight, 2 stops';
    final meta = _rowMeta('overnight-two-stops', fullMeta);
    expect(meta, findsOneWidget);
    expect(tester.widget<Text>(meta).maxLines, isNull);

    // The renderer must have laid the whole range out, not ellipsised it.
    final paragraph = tester.renderObject<RenderParagraph>(meta);
    expect(
      paragraph.didExceedMaxLines,
      isFalse,
      reason: 'the date range and its facts must all be visible at 1.6x',
    );
    expect(tester.takeException(), isNull);
  });
}
