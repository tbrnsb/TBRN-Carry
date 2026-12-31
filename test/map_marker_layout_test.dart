import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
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
import 'package:daily_companion/screens/map/map_marker_layout.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/services/map_aggregation.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

MapCluster _cluster(double lat, double lng, {double total = 100}) => MapCluster(
  latitude: lat,
  longitude: lng,
  total: total,
  count: 1,
  points: [MapPoint(latitude: lat, longitude: lng, weight: total)],
);

double _distance(MapCluster a, MapCluster b) {
  final dLat = a.latitude - b.latitude;
  final dLng =
      (a.longitude - b.longitude) * math.cos(a.latitude * math.pi / 180);
  return math.sqrt(dLat * dLat + dLng * dLng);
}

void main() {
  test('two cells a thumb cannot separate merge at low zoom', () {
    final clusters = [_cluster(27.70, 85.30), _cluster(27.71, 85.30)];

    final grouped = MapMarkerLayout.groupForZoom(clusters, 11);

    expect(grouped, hasLength(1));
    expect(grouped.single.count, 2);
    expect(grouped.single.total, 200);
    expect(grouped.single.points, hasLength(2));
  });

  test('the same cells separate at high zoom', () {
    final clusters = [_cluster(27.70, 85.30), _cluster(27.71, 85.30)];

    final grouped = MapMarkerLayout.groupForZoom(clusters, 15);

    expect(grouped, hasLength(2));
  });

  test('every returned group is at least one marker apart', () {
    final clusters = [
      _cluster(27.700, 85.300),
      _cluster(27.704, 85.300),
      _cluster(27.708, 85.304),
      _cluster(27.760, 85.360),
    ];

    for (final zoom in [10.0, 12.0, 13.0, 14.0, 16.0]) {
      final grouped = MapMarkerLayout.groupForZoom(clusters, zoom);
      final threshold = MapMarkerLayout.separationDegrees(zoom);
      for (var i = 0; i < grouped.length; i++) {
        for (var j = i + 1; j < grouped.length; j++) {
          expect(
            _distance(grouped[i], grouped[j]),
            greaterThanOrEqualTo(threshold),
            reason: 'zoom $zoom drew overlapping markers',
          );
        }
      }
    }
  });

  test('one cluster needs no grouping', () {
    final clusters = [_cluster(27.7, 85.3)];

    expect(MapMarkerLayout.groupForZoom(clusters, 11), hasLength(1));
  });

  test('an empty list stays empty', () {
    expect(MapMarkerLayout.groupForZoom(const [], 11), isEmpty);
  });

  MapRecord record(
    MapRecordKind kind,
    double lat,
    double lng, {
    int count = 1,
    int keyIndex = 0,
  }) => MapRecord(
    kind: kind,
    latitude: lat,
    longitude: lng,
    count: count,
    payload: const Object(),
    keyIndex: keyIndex,
  );

  double groupDistance(MapRecordGroup a, MapRecordGroup b) {
    final dLat = a.latitude - b.latitude;
    final dLng =
        (a.longitude - b.longitude) * math.cos(a.latitude * math.pi / 180);
    return math.sqrt(dLat * dLat + dLng * dLng);
  }

  test('a place and a photo on the same doorstep become one group of two', () {
    final grouped = MapMarkerLayout.groupRecords([
      record(MapRecordKind.place, 27.7001, 85.3001, keyIndex: 0),
      record(MapRecordKind.photo, 27.7000, 85.3000, keyIndex: 0),
    ], 11);

    expect(grouped, hasLength(1));
    expect(grouped.single.isSingle, isFalse);
    expect(grouped.single.count, 2);
    expect(grouped.single.entries.map((entry) => entry.kind), [
      MapRecordKind.place,
      MapRecordKind.photo,
    ]);
  });

  test('records far apart keep their own groups and keys', () {
    final grouped = MapMarkerLayout.groupRecords([
      record(MapRecordKind.place, 27.70, 85.30, keyIndex: 3),
      record(MapRecordKind.photo, 28.20, 83.90, keyIndex: 7),
    ], 11);

    expect(grouped, hasLength(2));
    expect(grouped.every((group) => group.isSingle), isTrue);
    expect(
      grouped.map((group) => group.single.keyIndex),
      containsAll(<int>[3, 7]),
    );
  });

  test('every mixed group is at least one marker apart at any zoom', () {
    final records = [
      record(MapRecordKind.spending, 27.700, 85.300, count: 3),
      record(MapRecordKind.place, 27.7004, 85.3004),
      record(MapRecordKind.stop, 27.7010, 85.3010),
      record(MapRecordKind.photo, 27.7008, 85.2996),
      record(MapRecordKind.place, 27.760, 85.360),
    ];

    for (final zoom in [10.0, 12.0, 13.0, 14.0, 16.0]) {
      final grouped = MapMarkerLayout.groupRecords(records, zoom);
      final threshold = MapMarkerLayout.separationDegrees(zoom);
      for (var i = 0; i < grouped.length; i++) {
        for (var j = i + 1; j < grouped.length; j++) {
          expect(
            groupDistance(grouped[i], grouped[j]),
            greaterThanOrEqualTo(threshold),
            reason: 'zoom $zoom drew overlapping record markers',
          );
        }
      }
      final total = grouped.fold<int>(0, (sum, group) => sum + group.count);
      expect(
        total,
        records.fold<int>(0, (sum, entry) => sum + entry.count),
        reason: 'grouping must never drop a record',
      );
    }
  });

  test('a single record needs no grouping', () {
    final grouped = MapMarkerLayout.groupRecords([
      record(MapRecordKind.stop, 27.7, 85.3, keyIndex: 2),
    ], 11);

    expect(grouped, hasLength(1));
    expect(grouped.single.isSingle, isTrue);
    expect(grouped.single.single.keyIndex, 2);
    expect(grouped.single.count, 1);
  });

  testWidgets('each marker answers a 48dp hit box around its drawn size', (
    tester,
  ) async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final now = DateTime(2026, 10, 3);

    final settings = SettingsProvider();
    await settings.load();
    await settings.setThemeMode(ThemeMode.light);

    await tester.pumpWidget(
      _markerApp(
        transactions: _MarkerTransactions([
          Expense(
            amount: 150,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            date: now,
            // Clear of the stops and the saved place, so all three typed
            // markers are drawn instead of being grouped into one.
            latitude: 28.0,
            longitude: 85.65,
          ),
        ]),
        journeys: _MarkerJourneys(_markerJourney(now)),
        settings: settings,
        locations: _MarkerLocations([
          Location(
            id: 'home',
            name: 'Home',
            latitude: 27.5,
            longitude: 84.5,
            description: '',
          ),
        ]),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();

    // The general map opens without a journey. Include it for this hit test.
    expect(find.byKey(const ValueKey('map-stop-marker-0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('map-layers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('map-layer-journey')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Every typed marker's hit box is the owner's 48dp floor...
    for (final key in [
      'map-spend-marker-0',
      'map-place-marker-0',
      'map-stop-marker-0',
    ]) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))),
        const Size(48, 48),
        reason: '$key must answer taps across 48dp',
      );
    }

    // ...while the painted marker keeps the size the map already drew.
    Size painted(String marker) => tester.getSize(
      find
          .descendant(
            of: find.byKey(ValueKey(marker)),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(painted('map-spend-marker-0'), const Size(44, 44));
    expect(painted('map-place-marker-0'), const Size(34, 34));
    expect(painted('map-stop-marker-0'), const Size(28, 28));
    expect(tester.takeException(), isNull);
  });
}

/// A tile server that never reaches the network, so widget tests are offline
/// and deterministic.
class _MarkerTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(TileProvider.transparentImage);
}

class _MarkerTransactions extends TransactionProvider {
  _MarkerTransactions(this.rows);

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
  List<Transaction> allLiveMyLedgerTransactions() => rows;
}

class _MarkerJourneys extends JourneyProvider {
  _MarkerJourneys(this.journey);

  final Journey journey;

  @override
  Journey? get activeJourney => journey;

  @override
  List<Journey> get journeys => [journey];
}

class _MarkerLocations extends LocationProvider {
  _MarkerLocations(this.places);

  final List<Location> places;

  @override
  List<Location> get locations => places;
}

Journey _markerJourney(DateTime at) => Journey(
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

Widget _markerApp({
  required TransactionProvider transactions,
  required JourneyProvider journeys,
  required SettingsProvider settings,
  required LocationProvider locations,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyTrackProvider()),
      ChangeNotifierProvider<LocationProvider>.value(value: locations),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: MapScreen(tileProvider: _MarkerTileProvider()),
    ),
  );
}
