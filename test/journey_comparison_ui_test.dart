import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const _tripId = 'trip-compare-ui';

Journey _trip({bool completed = false}) {
  final journey = Journey(
    id: _tripId,
    origin: 'Home',
    destination: 'Lake',
    startTime: DateTime(2026, 12, 12, 8),
    completed: completed,
    endTime: completed ? DateTime(2026, 12, 12, 11) : null,
  );
  return journey.copyWith(
    stops: [
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.origin,
        name: 'Home',
        order: 0,
        arrivedAt: DateTime(2026, 12, 12, 8),
        departedAt: DateTime(2026, 12, 12, 8, 5),
      ),
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.waypoint,
        name: 'Junction',
        order: 1,
        arrivedAt: DateTime(2026, 12, 12, 9),
        departedAt: DateTime(2026, 12, 12, 9, 20),
      ),
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.waypoint,
        name: 'Riverside',
        order: 2,
        arrivedAt: DateTime(2026, 12, 12, 10),
        departedAt: DateTime(2026, 12, 12, 10, 10),
      ),
      JourneyStop(
        journeyId: _tripId,
        role: JourneyStopRole.destination,
        name: 'Lake',
        order: 3,
        arrivedAt: DateTime(2026, 12, 12, 11),
      ),
    ],
  );
}

TrackPoint _point(double lat, DateTime at) =>
    TrackPoint(latitude: lat, longitude: 85.30, at: at);

List<TrackPoint> _insidePoints() => [
  _point(27.700, DateTime(2026, 12, 12, 8, 30)),
  _point(27.701, DateTime(2026, 12, 12, 9, 30)),
  _point(27.702, DateTime(2026, 12, 12, 10, 30)),
  _point(27.703, DateTime(2026, 12, 12, 11)),
];

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<void> pumpDetail(
    WidgetTester tester,
    Journey journey, {
    JourneyTrack? track,
  }) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.runAsync(() async {
      await StorageService().addJourney(journey);
      if (track != null) await StorageService().saveJourneyTrack(track);
    });

    final journeys = JourneyProvider();
    await tester.runAsync(journeys.loadJourneys);
    final transactions = TransactionProvider();
    await tester.runAsync(transactions.initialize);
    final locations = LocationProvider();
    await tester.runAsync(locations.initialize);
    final settings = (await tester.runAsync(() async {
      final s = SettingsProvider();
      await s.load();
      return s;
    }))!;
    final tracks = JourneyTrackProvider();
    await tester.runAsync(tracks.load);
    addTearDown(() {
      journeys.dispose();
      transactions.dispose();
      locations.dispose();
      tracks.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactions,
          ),
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<JourneyTrackProvider>.value(value: tracks),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: JourneyDetailScreen(journey: journey),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openCompare(WidgetTester tester) async {
    final button = find.byKey(const ValueKey('compare-stops'));
    await tester.ensureVisible(button);
    await tester.pump();
    await tester.tap(button);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder rowText(String key, String text) =>
      find.descendant(of: find.byKey(ValueKey(key)), matching: find.text(text));

  testWidgets('the sheet compares the endpoints and shows the distance', (
    tester,
  ) async {
    final trip = _trip();
    final track = JourneyTrack(
      journeyId: _tripId,
      points: _insidePoints(),
      updatedAt: DateTime(2026, 12, 12, 11),
    );
    final expectedDistance = JourneyTrack(
      journeyId: 'expected',
      points: _insidePoints(),
      updatedAt: track.updatedAt,
    ).distanceMeters;

    await pumpDetail(tester, trip, track: track);
    await openCompare(tester);

    expect(find.text('Compare stops'), findsWidgets);
    expect(rowText('compare-total', '2h 55m'), findsOneWidget);
    expect(
      rowText('compare-stops-row', '2 · Junction, Riverside'),
      findsOneWidget,
    );
    expect(rowText('compare-dwell', '30m'), findsOneWidget);
    expect(rowText('compare-moving', '2h 25m'), findsOneWidget);
    expect(
      rowText('compare-distance', AppFormat.distance(expectedDistance)),
      findsOneWidget,
    );
    expect(find.text('No path recorded'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no recorded track says so instead of showing zero metres', (
    tester,
  ) async {
    await pumpDetail(tester, _trip());
    await openCompare(tester);

    expect(rowText('compare-distance', 'No path recorded'), findsOneWidget);
    expect(rowText('compare-total', '2h 55m'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a completed trip compares read-only', (tester) async {
    await pumpDetail(tester, _trip(completed: true));
    await openCompare(tester);

    expect(find.byKey(const ValueKey('compare-from')), findsOneWidget);
    expect(find.byKey(const ValueKey('compare-to')), findsOneWidget);
    expect(rowText('compare-total', '2h 55m'), findsOneWidget);
    // No edit affordance is part of the sheet.
    expect(find.text('Mark arrived'), findsNothing);
    expect(find.text('Add stop'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheet fits 412dp at 1.6x text without overflowing', (
    tester,
  ) async {
    final watch = OverflowWatch.install();
    usePhoneLayout(tester, TestViewports.phonePortrait);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpDetail(tester, _trip());
    await openCompare(tester);

    // The results are taller than the sheet at 1.6x; they must be reachable by
    // scrolling rather than clipped or squeezed.
    await tester.ensureVisible(find.byKey(const ValueKey('compare-distance')));
    await tester.pump();

    expect(find.byKey(const ValueKey('compare-distance')), findsOneWidget);
    expect(find.byKey(const ValueKey('compare-error')), findsNothing);
    expect(watch.messages, isEmpty, reason: watch.messages.join('\n'));
    expect(tester.takeException(), isNull);
  });
}
