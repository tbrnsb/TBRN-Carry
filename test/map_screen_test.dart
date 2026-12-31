import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

import 'test_viewports.dart';

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(TileProvider.transparentImage);
}

/// A tile server that cannot be reached.
///
/// Every tile resolves to an error, which is what `errorTileCallback` reports.
/// [healthy] flips it back on, so the Retry action can be exercised without a
/// second test screen.
class _OfflineTileProvider extends TileProvider {
  int calls = 0;
  bool healthy = false;

  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) {
    calls++;
    if (healthy) return MemoryImage(TileProvider.transparentImage);
    return _BrokenTileImage();
  }
}

class _BrokenTileImage extends ImageProvider<_BrokenTileImage> {
  @override
  Future<_BrokenTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_BrokenTileImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _BrokenTileImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    Future<ImageInfo>.error(StateError('tile server unreachable')),
  );
}

/// A transaction provider with a fixed month, no Hive and no writes.
///
/// The map is a read-only screen; using the real provider here would put a Hive
/// write in a widget test's fake clock, which is the one thing the savings
/// harness taught us never to do.
class _FakeTransactions extends TransactionProvider {
  _FakeTransactions(this.rows);

  final List<Transaction> rows;

  @override
  DateTime? get currentMonth => DateTime(2026, 10);

  @override
  Future<List<Transaction>> peekTransactionsForMonth(
    int year,
    int month,
  ) async {
    return rows
        .where((t) => t.date.year == year && t.date.month == month)
        .toList();
  }

  @override
  Future<List<Transaction>> getLiveTransactionsForJourney(
    String journeyId,
  ) async => rows;

  @override
  List<Transaction> allLiveMyLedgerTransactions() => rows;
}

class _FakeJourneys extends JourneyProvider {
  _FakeJourneys(this.journey);

  final Journey journey;

  @override
  Journey? get activeJourney => journey;

  @override
  List<Journey> get journeys => [journey];
}

class _FakeLocations extends LocationProvider {
  _FakeLocations(this.places, {this.position});

  final List<Location> places;
  final Position? position;

  @override
  List<Location> get locations => places;

  @override
  Position? get currentPosition => position;
}

class _FakeTracks extends JourneyTrackProvider {
  _FakeTracks(this.track);

  final JourneyTrack? track;

  @override
  JourneyTrack? trackFor(String journeyId) => track;
}

Widget _app({
  required TransactionProvider transactions,
  required JourneyProvider journeys,
  required SettingsProvider settings,
  LocationProvider? locations,
  JourneyTrackProvider? tracks,
  ThemeData? theme,
  TileProvider? tileProvider,
  Widget? home,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider<JourneyTrackProvider>.value(
        value: tracks ?? JourneyTrackProvider(),
      ),
      ChangeNotifierProvider<LocationProvider>.value(
        value: locations ?? LocationProvider(),
      ),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.light(),
      home:
          home ?? MapScreen(tileProvider: tileProvider ?? _FakeTileProvider()),
    ),
  );
}

Future<void> showJourneyLayer(WidgetTester tester) async {
  expect(find.byKey(const ValueKey('map-stop-marker-0')), findsNothing);
  await tester.tap(find.byKey(const ValueKey('map-layers')));
  await tester.pumpAndSettle();
  final layer = find.byKey(const ValueKey('map-layer-journey'));
  expect(tester.widget<SwitchListTile>(layer).value, isFalse);
  await tester.tap(layer);
  await tester.pumpAndSettle();
  await tester.tapAt(const Offset(10, 10));
  await tester.pumpAndSettle();
}

Position _position(DateTime at) => Position(
  latitude: 27.71,
  longitude: 85.31,
  timestamp: at,
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Journey _journeyWithStops(DateTime at) => Journey(
  origin: 'Kathmandu',
  destination: 'Pokhara',
  startTime: at,
  stops: [
    JourneyStop(
      journeyId: 'trip',
      role: JourneyStopRole.origin,
      name: 'Kathmandu',
      order: 0,
      latitude: 27.7,
      longitude: 85.3,
    ),
    JourneyStop(
      journeyId: 'trip',
      role: JourneyStopRole.destination,
      name: 'Pokhara',
      order: 1,
      latitude: 28.2,
      longitude: 83.9,
    ),
  ],
);

/// The filter row is a horizontal [ListView]; at a phone width the category
/// chip starts beyond the built window, so a plain finder cannot see it yet.
/// Scroll the row until the chip is built, then let the popup settle.
Future<void> _revealCategoryChip(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('map-category')),
    120,
    scrollable: find.descendant(
      of: find.byKey(const ValueKey('map-filter-row')),
      matching: find.byType(Scrollable),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  Future<SettingsProvider> settings() async {
    final provider = SettingsProvider();
    await provider.load();
    await provider.setThemeMode(ThemeMode.light);
    return provider;
  }

  testWidgets(
    'a journey opens on its recording, switches to GPS and keeps record layers',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final now = DateTime.now().subtract(const Duration(minutes: 4));
      final trip = _journeyWithStops(now);
      final fixes = [
        for (var i = 0; i < 4; i++)
          TrackPoint(
            latitude: 20 + i * .001,
            longitude: 70,
            at: now.add(Duration(seconds: i * 6)),
          ),
      ];
      final track = JourneyTrack(
        journeyId: trip.id,
        updatedAt: fixes.last.at,
        points: fixes,
      );
      await tester.pumpWidget(
        _app(
          transactions: _FakeTransactions(const []),
          journeys: _FakeJourneys(trip),
          tracks: _FakeTracks(track),
          settings: await settings(),
          home: MapScreen(
            tileProvider: _FakeTileProvider(),
            journeyId: trip.id,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(track.distanceText), findsOneWidget);
      expect(find.byKey(const ValueKey('map-filter-row')), findsNothing);
      expect(find.byTooltip('Follow latest GPS fix'), findsOneWidget);
      await tester.tap(find.byTooltip('Follow latest GPS fix'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop following'), findsOneWidget);
      await tester.drag(find.byType(FlutterMap), const Offset(45, 80));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Follow latest GPS fix'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('route-method')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Recorded GPS'));
      await tester.tap(find.text('Recorded GPS'));
      await tester.pumpAndSettle();
      expect(
        (await SharedPreferences.getInstance()).getString(
          'road_method_${trip.id}',
        ),
        'gps',
      );
      await tester.tap(find.byTooltip('Show map records'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('map-filter-row')), findsOneWidget);
      await tester.tap(find.byTooltip('Focus on route'));
      await tester.pumpAndSettle();
      expect(find.text('Recorded GPS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('renders numbered stops, spending and attribution without GPS', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.95,
            longitude: 84.6,
          ),
        ]),
        journeys: _FakeJourneys(_journeyWithStops(now)),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await showJourneyLayer(tester);

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(PolylineLayer), findsNothing);
    final layer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    final destination = layer.markers.singleWhere(
      (marker) => marker.point == const LatLng(28.2, 83.9),
    );
    final hitTarget = destination.child as GestureDetector;
    expect((hitTarget.child! as Tooltip).message, 'Stop 2. Pokhara');
    expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-tiles-unavailable')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a spending marker carries a count and opens its rows', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // The amount is a sheet fact, not marker text. The marker shows its count.
    expect(find.byKey(const ValueKey('map-spend-marker-0')), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    // The collapsed sheet already states the total.
    expect(find.text('Rs. 150.00'), findsOneWidget);
    // The rows are below the collapsed sheet's fold until it is opened.
    expect(find.text('Taxi'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('map-spend-marker-0')));
    await tester.pumpAndSettle();

    expect(find.text('Taxi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a recorded path draws through its sampled fixes', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);
    final journey = _journeyWithStops(now);
    final track = JourneyTrack(
      journeyId: journey.id,
      points: [
        TrackPoint(latitude: 27.7, longitude: 85.3, at: now),
        TrackPoint(
          latitude: 27.71,
          longitude: 85.3,
          at: now.add(const Duration(minutes: 5)),
        ),
        TrackPoint(
          latitude: 27.72,
          longitude: 85.31,
          at: now.add(const Duration(minutes: 10)),
        ),
      ],
      updatedAt: now,
    );

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(journey),
        settings: await settings(),
        tracks: _FakeTracks(track),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(PolylineLayer), findsNothing);
    await showJourneyLayer(tester);

    final line = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(line.polylines, hasLength(1));
    expect(line.polylines.single.points, hasLength(3));
    expect(line.polylines.single.strokeWidth, 4.5);
    expect(line.polylines.single.borderStrokeWidth, 1.5);
    final scheme = Theme.of(tester.element(find.byType(FlutterMap)))
        .colorScheme;
    expect(line.polylines.single.color, scheme.primary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a recorded path with a stop gap is two lines, not one', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3, 9);
    final journey = _journeyWithStops(now);
    final track = JourneyTrack(
      journeyId: journey.id,
      points: [
        TrackPoint(latitude: 27.70, longitude: 85.30, at: now),
        TrackPoint(
          latitude: 27.71,
          longitude: 85.30,
          at: now.add(const Duration(minutes: 5)),
        ),
        // The user was parked between 09:05 and 09:40; these two points must
        // never be joined into one line across the dwell.
        TrackPoint(
          latitude: 27.80,
          longitude: 85.30,
          at: now.add(const Duration(minutes: 40)),
        ),
        TrackPoint(
          latitude: 27.81,
          longitude: 85.30,
          at: now.add(const Duration(minutes: 45)),
        ),
      ],
      updatedAt: now.add(const Duration(minutes: 45)),
      gaps: [
        TrackGap(
          fromAt: now.add(const Duration(minutes: 5)),
          toAt: now.add(const Duration(minutes: 40)),
          stopId: 'stop-1',
        ),
      ],
    );

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(journey),
        settings: await settings(),
        tracks: _FakeTracks(track),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(PolylineLayer), findsNothing);
    await showJourneyLayer(tester);

    final layer = tester.widget<PolylineLayer>(find.byType(PolylineLayer));
    expect(layer.polylines, hasLength(2));
    expect(layer.polylines[0].points, hasLength(2));
    expect(layer.polylines[1].points, hasLength(2));
    expect(
      layer.polylines[0].points.last,
      isNot(layer.polylines[1].points.first),
      reason: 'the dwell jump is not a drawn segment',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('saved places live behind the Layers sheet', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
        locations: _FakeLocations([
          Location(
            id: 'home',
            name: 'Home',
            latitude: 27.6900,
            longitude: 85.3400,
            description: '',
          ),
        ]),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byTooltip('Home'), findsOneWidget);
    expect(find.text('Places'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('map-layers')));
    await tester.pumpAndSettle();

    expect(find.text('Layers'), findsWidgets);
    expect(find.text('Places'), findsOneWidget);
    for (final id in const [
      'map-layer-journey',
      'map-layer-spending',
      'map-layer-photos',
      'map-layer-places',
    ]) {
      expect(find.byKey(ValueKey(id)), findsOneWidget);
    }

    // The switch really controls the layer, not just its own label.
    await tester.tap(find.byKey(const ValueKey('map-layer-places')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    expect(find.byTooltip('Home'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a removed pin stays off the map despite its saved name', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final trip = Journey(
      origin: 'Home',
      destination: 'College',
      startTime: DateTime(2026, 10, 3),
      stops: [
        JourneyStop(
          role: JourneyStopRole.origin,
          name: 'Home',
          order: 0,
          latitude: 27.69,
          longitude: 85.34,
        ),
        JourneyStop(
          role: JourneyStopRole.destination,
          name: 'College',
          order: 1,
          matchSavedPlace: false,
        ),
      ],
    );
    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(trip),
        settings: await settings(),
        locations: _FakeLocations([
          Location(
            name: 'College',
            latitude: 27.6746,
            longitude: 85.3527,
            description: '',
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    await showJourneyLayer(tester);
    // A saved place remains visible independently of a removed trip pin.
    // Isolate the Journey layer so a name-based relink would fail this test.
    await tester.tap(find.byKey(const ValueKey('map-layers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('map-layer-places')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MarkerLayer>(find.byType(MarkerLayer))
          .markers
          .map((m) => m.point),
      [const LatLng(27.69, 85.34)],
    );
  });

  testWidgets('a stop linked to a saved place gets that place coordinates', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);
    // THE BUG. Stops created from the saved-place list carry only the place's
    // name (older trips kept no id) and no coordinates of their own. Reading
    // only the stop's fields drew an empty Journey layer on a phone full of
    // trips.
    final journey = Journey(
      origin: 'Home',
      destination: 'Riverside',
      startTime: now,
      stops: [
        JourneyStop(
          journeyId: 'trip',
          role: JourneyStopRole.origin,
          // The trips already on the phone kept the NAME only — no id.
          name: 'Home',
          order: 0,
        ),
        JourneyStop(
          journeyId: 'trip',
          role: JourneyStopRole.destination,
          name: 'Riverside',
          order: 1,
        ),
      ],
    );

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(journey),
        settings: await settings(),
        locations: _FakeLocations([
          Location(
            id: 'home',
            name: 'Home',
            latitude: 27.6900,
            longitude: 85.3400,
            description: '',
          ),
          Location(
            id: 'riverside',
            name: 'Riverside',
            latitude: 27.6746,
            longitude: 85.3527,
            description: '',
          ),
        ]),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await showJourneyLayer(tester);

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byType(PolylineLayer), findsNothing);
    final layer = tester.widget<MarkerLayer>(find.byType(MarkerLayer));
    expect(
      layer.markers.map((marker) => marker.point),
      unorderedEquals([
        const LatLng(27.6900, 85.3400),
        const LatLng(27.6746, 85.3527),
      ]),
    );
    expect(
      layer.markers.map(
        (marker) =>
            ((marker.child as GestureDetector).child! as Tooltip).message,
      ),
      unorderedEquals([
        'Stop 1. Home. 2 records here',
        'Stop 2. Riverside. 2 records here',
      ]),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('says what is missing when nothing has coordinates', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara'),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.textContaining('Nothing with coordinates yet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('holds at 320dp and 1.6x text', (tester) async {
    usePhoneLayout(tester, const Size(320, 900));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the filter row is one scrolling row inside 64dp', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final row = tester.getSize(find.byKey(const ValueKey('map-filter-row')));
    expect(row.height, lessThanOrEqualTo(64));
    expect(find.text('Oct 2026'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-month-prev')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-month-next')), findsOneWidget);
    await _revealCategoryChip(tester);
    expect(find.byKey(const ValueKey('map-category')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the category chip filters the spending markers', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byKey(const ValueKey('map-spend-marker-0')), findsOneWidget);

    await _revealCategoryChip(tester);
    await tester.tap(find.byKey(const ValueKey('map-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-spend-marker-0')), findsNothing);
    expect(find.byKey(const ValueKey('map-sheet')), findsNothing);
    expect(find.text('Food'), findsOneWidget);

    await _revealCategoryChip(tester);
    await tester.tap(find.byKey(const ValueKey('map-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All categories').last);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('map-spend-marker-0')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the unselected category chip says All and fits at 1.6x', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await _revealCategoryChip(tester);
    // The chip names the filter ("All"); the menu keeps the full words.
    expect(find.text('All'), findsOneWidget);
    expect(find.byTooltip('Category filter'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('map-category'))).height,
      greaterThanOrEqualTo(48),
    );

    await tester.tap(find.byKey(const ValueKey('map-category')));
    await tester.pumpAndSettle();
    expect(find.text('All categories'), findsOneWidget);

    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('All'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the 360dp viewport holds at 1.3x text', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(_journeyWithStops(now)),
        settings: await settings(),
        locations: _FakeLocations([
          Location(
            id: 'home',
            name: 'Home',
            latitude: 27.6900,
            longitude: 85.3400,
            description: '',
          ),
        ], position: _position(now)),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.byKey(const ValueKey('map-sheet-header')), findsOneWidget);

    final locate = tester.getSize(find.byKey(const ValueKey('map-locate')));
    expect(locate, const Size(48, 48));
    final credit = tester.getRect(find.text('© OpenStreetMap contributors'));
    final button = tester.getRect(find.byKey(const ValueKey('map-locate')));
    expect(credit.overlaps(button), isFalse);

    await tester.tap(find.byKey(const ValueKey('map-layers')));
    await tester.pumpAndSettle();
    expect(find.text('Places'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dot draws the filter chips as pills', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
        theme: AppTheme.darkFor(AppPalette.dot),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    final tokens = AppTokens.of(tester.element(find.byType(MapScreen)));
    expect(tokens.isDot, isTrue);
    for (final key in const ['map-layers', 'map-month-chip']) {
      final shape =
          tester
                  .widget<Material>(
                    find
                        .descendant(
                          of: find.byKey(ValueKey(key)),
                          matching: find.byType(Material),
                        )
                        .first,
                  )
                  .shape
              as RoundedRectangleBorder;
      expect(
        shape.borderRadius,
        BorderRadius.circular(tokens.controlRadius),
        reason: '$key is a Dot pill, not a rounded rectangle',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('dark themes filter the tiles and light themes do not', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
        theme: AppTheme.lightFor(AppPalette.solitude),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('map-tile-filter')), findsNothing);
    expect(
      find.descendant(
        of: find.byType(TileLayer),
        matching: find.byType(ColorFiltered),
      ),
      findsNothing,
      reason: 'light tiles are the real map, unfiltered',
    );

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
        theme: AppTheme.darkFor(AppPalette.solitude),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const ValueKey('map-tile-filter')), findsOneWidget);
    // The key sits on the TileLayer once; the filter is applied per tile, and
    // the per-tile widgets carry no key of their own to collide with.
    final tileFilters = find.descendant(
      of: find.byType(TileLayer),
      matching: find.byType(ColorFiltered),
    );
    expect(tileFilters, findsWidgets);
    for (final element in tileFilters.evaluate()) {
      expect((element.widget as ColorFiltered).key, isNull);
    }
    // The flat map background is the page ink, not the light surface.
    final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
    expect(map.options.backgroundColor, const Color(0xFF15181B));
    expect(tester.takeException(), isNull);
  });

  testWidgets('markers share one size language', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            // Away from the journey stops, so this test measures the three
            // marker sizes rather than the overlap grouping.
            latitude: 28.0,
            longitude: 85.65,
          ),
        ]),
        journeys: _FakeJourneys(_journeyWithStops(now)),
        settings: await settings(),
        locations: _FakeLocations([
          Location(
            id: 'home',
            name: 'Home',
            // Clear of both stops and the expense: this test measures the
            // three typed marker sizes, not their overlap grouping.
            latitude: 27.5,
            longitude: 84.5,
            description: '',
          ),
        ]),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    await showJourneyLayer(tester);

    final spend = tester.getSize(
      find.byKey(const ValueKey('map-spend-marker-0')),
    );
    final place = tester.getSize(
      find.byKey(const ValueKey('map-place-marker-0')),
    );
    final stop = tester.getSize(
      find.byKey(const ValueKey('map-stop-marker-0')),
    );
    // The hit boxes share the 48dp target floor...
    expect(spend, const Size(48, 48));
    expect(place, const Size(48, 48));
    expect(stop, const Size(48, 48));
    // ...and the drawn markers keep the sizes the design gives them.
    expect(
      tester.getSize(
        find
            .descendant(
              of: find.byKey(const ValueKey('map-spend-marker-0')),
              matching: find.byType(Container),
            )
            .first,
      ),
      const Size(44, 44),
    );
    expect(
      tester.getSize(
        find
            .descendant(
              of: find.byKey(const ValueKey('map-place-marker-0')),
              matching: find.byType(Container),
            )
            .first,
      ),
      const Size(34, 34),
    );
    expect(
      tester.getSize(
        find
            .descendant(
              of: find.byKey(const ValueKey('map-stop-marker-0')),
              matching: find.byType(Container),
            )
            .first,
      ),
      const Size(28, 28),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a place and a photo on the same spot draw one group marker', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: now,
            coverPhoto: LocalPhoto(
              path: '/nonexistent/cover.jpg',
              latitude: 27.7000,
              longitude: 85.3000,
              capturedAt: now,
            ),
          ),
        ),
        settings: await settings(),
        locations: _FakeLocations([
          Location(
            id: 'home',
            name: 'Home',
            latitude: 27.7000,
            longitude: 85.3000,
            description: '',
          ),
          Location(
            id: 'far',
            name: 'Far',
            latitude: 28.0,
            longitude: 85.65,
            description: '',
          ),
        ]),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    // The overlapping place and photo are ONE record marker with the total
    // count, not three circles on top of each other.
    expect(find.byKey(const ValueKey('map-group-marker-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('map-place-marker-0')), findsNothing);
    expect(find.byKey(const ValueKey('map-photo-marker-0')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('map-group-marker-0')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
    // The group marker is 48dp of hit area around the drawn 44dp bubble.
    expect(
      tester.getSize(find.byKey(const ValueKey('map-group-marker-0'))),
      const Size(48, 48),
    );
    expect(
      tester.getSize(
        find
            .descendant(
              of: find.byKey(const ValueKey('map-group-marker-0')),
              matching: find.byType(Container),
            )
            .first,
      ),
      const Size(44, 44),
    );

    // A singleton keeps its typed marker and its tap.
    expect(find.byKey(const ValueKey('map-place-marker-1')), findsOneWidget);
    final groupCentre = tester.getCenter(
      find.byKey(const ValueKey('map-group-marker-0')),
    );
    final farCentre = tester.getCenter(
      find.byKey(const ValueKey('map-place-marker-1')),
    );
    expect(
      (groupCentre - farCentre).distance,
      greaterThanOrEqualTo(48),
      reason: 'no two rendered record markers are closer than 48dp',
    );

    await tester.tap(find.byKey(const ValueKey('map-place-marker-1')));
    await tester.pumpAndSettle();
    expect(
      find.byType(LocationDetailScreen),
      findsOneWidget,
      reason: 'a singleton place marker still opens its detail',
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // The group marker is not a dead tap: it lists every entry, typed.
    await tester.tap(find.byKey(const ValueKey('map-group-marker-0')));
    await tester.pumpAndSettle();
    expect(find.text('2 records here'), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Pokhara'), findsOneWidget);
    expect(find.text('Saved place'), findsOneWidget);
    expect(find.text('Photo'), findsOneWidget);

    // A row performs the record's existing action.
    await tester.tap(find.byKey(const ValueKey('map-group-entry-0')));
    await tester.pumpAndSettle();
    expect(find.byType(LocationDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the summary sheet is 72dp collapsed and expands to 400dp on marker tap',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime(2026, 10, 3);

      await tester.pumpWidget(
        _app(
          transactions: _FakeTransactions([
            Expense(
              amount: 150,
              category: ExpenseCategory.travel,
              description: 'Taxi',
              date: now,
              latitude: 27.7,
              longitude: 85.3,
            ),
          ]),
          journeys: _FakeJourneys(
            Journey(
              origin: 'Kathmandu',
              destination: 'Pokhara',
              startTime: now,
            ),
          ),
          settings: await settings(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byKey(const ValueKey('map-sheet')), findsOneWidget);
      final header = tester.getSize(
        find.byKey(const ValueKey('map-sheet-header')),
      );
      expect(header.height, 72);
      expect(find.text('1 record'), findsOneWidget);
      expect(find.text('Rs. 150.00'), findsOneWidget);
      expect(find.text('Taxi'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('map-spend-marker-0')));
      await tester.pumpAndSettle();

      expect(find.text('Taxi'), findsOneWidget);
      expect(find.text('1 record'), findsOneWidget);

      // The expanded sheet is 400dp, so the map it describes stays visible.
      final map = tester.getRect(find.byType(FlutterMap));
      final sheet = tester.widget<DraggableScrollableSheet>(
        find.byKey(const ValueKey('map-sheet')),
      );
      expect(sheet.maxChildSize, closeTo(400 / map.height, 0.001));
      final surface = tester.getRect(
        find.byKey(const ValueKey('map-sheet-surface')),
      );
      expect(surface.height, closeTo(400, 1));
      expect(
        map.top + map.height - surface.top,
        greaterThan(0),
        reason: 'the map area remains visible above the expanded sheet',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('the sheet handle expands to the records too', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            latitude: 27.7,
            longitude: 85.3,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // Collapsed: the summary is a fact, the rows are below the fold.
    expect(find.text('Taxi'), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('map-sheet-header'))).height,
      72,
    );

    await tester.tap(find.byKey(const ValueKey('map-sheet-handle')));
    await tester.pumpAndSettle();

    expect(
      find.text('Taxi'),
      findsOneWidget,
      reason: 'tapping the handle opens the record list',
    );
    // The summary stays as the sheet's first row, not a separate panel.
    expect(find.text('1 record'), findsOneWidget);

    final map = tester.getRect(find.byType(FlutterMap));
    final sheet = tester.widget<DraggableScrollableSheet>(
      find.byKey(const ValueKey('map-sheet')),
    );
    expect(sheet.maxChildSize, closeTo(400 / map.height, 0.001));
    final surface = tester.getRect(
      find.byKey(const ValueKey('map-sheet-surface')),
    );
    expect(surface.height, closeTo(400, 1));
    expect(
      map.top + map.height - surface.top,
      greaterThan(0),
      reason: 'the map area remains visible above the expanded sheet',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the camera fits every marker with 48dp of air', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 100,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: now,
            latitude: 27.40,
            longitude: 84.90,
          ),
          Expense(
            amount: 200,
            category: ExpenseCategory.travel,
            description: 'Bus',
            date: now,
            latitude: 28.00,
            longitude: 85.70,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final map = tester.getRect(find.byType(FlutterMap));
    final inner = map.deflate(47);
    for (var i = 0; i < 2; i++) {
      final marker = find.byKey(ValueKey('map-spend-marker-$i'));
      expect(marker, findsOneWidget);
      expect(
        inner.contains(tester.getCenter(marker)),
        isTrue,
        reason:
            'marker $i is $marker at ${tester.getCenter(marker)}, '
            'outside the 48dp inset $inner',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the camera refits when the category filter changes', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 100,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: now,
            latitude: 27.60,
            longitude: 85.15,
          ),
          Expense(
            amount: 200,
            category: ExpenseCategory.travel,
            description: 'Bus',
            date: now,
            latitude: 27.85,
            longitude: 85.55,
          ),
        ]),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    final map = tester.getRect(find.byType(FlutterMap));
    final inner = map.deflate(47);

    await _revealCategoryChip(tester);
    await tester.tap(find.byKey(const ValueKey('map-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Food').last);
    await tester.pumpAndSettle();

    // One marker left: the camera must have moved onto it, not stayed where
    // two points used to fit.
    final single = find.byKey(const ValueKey('map-spend-marker-0'));
    expect(single, findsOneWidget);
    final centre = tester.getCenter(single);
    expect(centre.dx, closeTo(map.center.dx, 2));
    expect(centre.dy, closeTo(map.center.dy, 2));

    // Back to everything: both markers are inside the inset again.
    await _revealCategoryChip(tester);
    await tester.tap(find.byKey(const ValueKey('map-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All categories').last);
    await tester.pumpAndSettle();

    for (var i = 0; i < 2; i++) {
      final marker = find.byKey(ValueKey('map-spend-marker-$i'));
      expect(
        inner.contains(tester.getCenter(marker)),
        isTrue,
        reason: 'the refit put marker $i back inside the 48dp inset',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('hiding a layer refits the camera to what is left', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions([
          Expense(
            amount: 100,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: now,
            // Clear of every stop, so hiding the Journey layer leaves ONE
            // typed spending marker to refit the camera onto.
            latitude: 27.20,
            longitude: 84.40,
          ),
        ]),
        journeys: _FakeJourneys(_journeyWithStops(now)),
        settings: await settings(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await showJourneyLayer(tester);

    final map = tester.getRect(find.byType(FlutterMap));
    final marker = find.byKey(const ValueKey('map-spend-marker-0'));
    final beforeCentre = tester.getCenter(marker);

    await tester.tap(find.byKey(const ValueKey('map-layers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('map-layer-journey')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Only the expense is left, so the camera centres on it: it must have
    // moved from where the two-point fit put it, and sit in the middle of the
    // map rather than against an edge.
    final afterCentre = tester.getCenter(marker);
    expect(afterCentre.dx, closeTo(map.center.dx, 2));
    expect(afterCentre.dy, closeTo(map.center.dy, 2));
    expect(
      (afterCentre - beforeCentre).distance,
      greaterThan(1),
      reason: 'hiding a layer refits the camera instead of leaving it put',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a dead tile server is explained, and retry brings the tiles back',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final now = DateTime(2026, 10, 3);
      final offline = _OfflineTileProvider();

      await tester.pumpWidget(
        _app(
          transactions: _FakeTransactions([
            Expense(
              amount: 150,
              category: ExpenseCategory.travel,
              description: 'Taxi',
              date: now,
              // Clear of the stops, so the tile test still checks that typed
              // markers survive a flat map.
              latitude: 28.0,
              longitude: 85.65,
            ),
          ]),
          journeys: _FakeJourneys(_journeyWithStops(now)),
          settings: await settings(),
          tileProvider: offline,
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      await showJourneyLayer(tester);

      expect(offline.calls, greaterThan(0));
      expect(
        find.byKey(const ValueKey('map-tiles-unavailable')),
        findsOneWidget,
        reason: 'a failed tile load is explained, not left blank',
      );
      expect(find.text('Map tiles unavailable'), findsOneWidget);
      final chip = tester.getRect(
        find.byKey(const ValueKey('map-tiles-unavailable')),
      );
      expect(chip.width, lessThanOrEqualTo(360));
      expect(chip.left, greaterThanOrEqualTo(0));
      expect(chip.right, lessThanOrEqualTo(360));
      // The rest of the map survives the flat tiles.
      expect(find.byKey(const ValueKey('map-spend-marker-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('map-stop-marker-0')), findsOneWidget);
      expect(find.text('© OpenStreetMap contributors'), findsOneWidget);
      expect(find.byKey(const ValueKey('map-sheet')), findsOneWidget);

      // The server comes back; one tap clears the verdict and reloads.
      offline.healthy = true;
      await tester.tap(find.byKey(const ValueKey('map-tiles-retry')));
      await tester.pump();
      expect(find.byKey(const ValueKey('map-tiles-unavailable')), findsNothing);
      expect(offline.calls, greaterThan(1), reason: 'retry reloads the tiles');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pushed from a host route, the map shows the default back button',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime(2026, 10, 3);

      await tester.pumpWidget(
        _app(
          transactions: _FakeTransactions(const []),
          journeys: _FakeJourneys(
            Journey(
              origin: 'Kathmandu',
              destination: 'Pokhara',
              startTime: now,
            ),
          ),
          settings: await settings(),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        MapScreen(tileProvider: _FakeTileProvider()),
                  ),
                ),
                child: const Text('open map'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open map'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.byType(MapScreen), findsOneWidget);
      expect(
        find.byType(BackButton),
        findsOneWidget,
        reason: 'a pushed MapScreen gets the AppBar back affordance for free',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a focused map opens on the place and takes its name', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    await tester.pumpWidget(
      _app(
        transactions: _FakeTransactions(const []),
        journeys: _FakeJourneys(
          Journey(origin: 'Kathmandu', destination: 'Pokhara', startTime: now),
        ),
        settings: await settings(),
        home: MapScreen(
          tileProvider: _FakeTileProvider(),
          focus: const LatLng(27.69, 85.34),
          focusName: 'Momo House',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // The app bar names the focused place, and the focus pin is on the map.
    expect(find.text('Momo House'), findsOneWidget);
    expect(find.byKey(const ValueKey('map-focus-marker')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
