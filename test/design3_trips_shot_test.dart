// Review artifacts for the Trips redesign and the two clarify follow-ups.
// Skipped in the normal suite.
//
//   flutter test test/design3_trips_shot_test.dart --run-skipped \
//     --dart-define=SHOT_DIR=.orchestrator/before-trips/screens
//
// Writes the four states the owner judges: the Trips list, the empty state, the
// Overview caption under "Left", and the Map category chip.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = String.fromEnvironment(
  'SHOT_DIR',
  defaultValue: '.orchestrator/before-trips/screens',
);

/// The wall clock this run describes. The artifacts are a snapshot of the
/// current state, not a golden, so the day itself is allowed to move.
final DateTime _now = DateTime.now();

class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(TileProvider.transparentImage);
}

Location _place({
  required String id,
  required String name,
  required double latitude,
  required double longitude,
  String description = '',
}) => Location(
  id: id,
  name: name,
  latitude: latitude,
  longitude: longitude,
  description: description,
  createdAt: _now,
  updatedAt: _now,
);

Expense _expense({
  required String id,
  required double amount,
  required ExpenseCategory category,
  required String description,
  required DateTime date,
  String? place,
  double? latitude,
  double? longitude,
  String? journeyId,
}) => Expense(
  id: id,
  amount: amount,
  category: category,
  description: description,
  locationId: place,
  latitude: latitude,
  longitude: longitude,
  journeyId: journeyId,
  date: date,
);

Checklist _pack({
  required String id,
  required String name,
  required int total,
  required int packed,
  String? journeyId,
}) => Checklist(
  id: id,
  name: name,
  description: '',
  items: [
    for (var i = 0; i < total; i++)
      ChecklistItem(
        id: '$id-item-$i',
        checklistId: id,
        name: 'Packed thing ${i + 1}',
        isChecked: i < packed,
        createdAt: _now,
      ),
  ],
  journeyId: journeyId,
  createdAt: _now,
  updatedAt: _now,
);

typedef _World = ({
  TransactionProvider transactions,
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider locations,
  SettingsProvider settings,
  JourneyTrackProvider tracks,
});

Future<_World> _seed(WidgetTester tester, {required bool withTrips}) async {
  return (await tester.runAsync(() async {
    return withClock(Clock.fixed(_now), () async {
      // Each capture is its own world; the previous one's journeys must not
      // leak into the empty state through the shared storage box.
      await StorageService().clear();
      final transactions = TransactionProvider();
      await transactions.initialize();
      final journeys = JourneyProvider();
      await journeys.initialize();
      final checklists = ChecklistProvider();
      await checklists.initialize();
      final locations = LocationProvider();
      await locations.initialize();
      final settings = SettingsProvider();
      await settings.load();
      final tracks = JourneyTrackProvider();

      final ostervale = _place(
        id: 'ostervale',
        name: 'Ostervale',
        description: 'By the river',
        latitude: 27.701,
        longitude: 85.301,
      );
      final brindlecombe = _place(
        id: 'brindlecombe',
        name: 'Brindlecombe',
        description: 'The market end',
        latitude: 27.712,
        longitude: 85.315,
      );
      final nellaFord = _place(
        id: 'nella-ford',
        name: 'Nella Ford',
        latitude: 27.693,
        longitude: 85.309,
      );
      final home = _place(
        id: 'home',
        name: 'Home',
        description: 'Where I live',
        latitude: 27.724,
        longitude: 85.294,
      );
      for (final place in [ostervale, brindlecombe, nellaFord, home]) {
        await locations.addLocation(place);
      }

      await transactions.addTransaction(
        Income(
          id: 'pay',
          amount: 24000,
          category: 'salary',
          description: 'Monthly pay',
          date: DateTime(_now.year, _now.month, 1),
        ),
      );
      for (final row in [
        _expense(
          id: 'o-1',
          amount: 1250.50,
          category: ExpenseCategory.food,
          description: 'Market lunch',
          place: 'ostervale',
          latitude: 27.701,
          longitude: 85.301,
          date: DateTime(_now.year, _now.month, 14),
        ),
        _expense(
          id: 'b-1',
          amount: 220,
          category: ExpenseCategory.food,
          description: 'Market snack',
          place: 'brindlecombe',
          latitude: 27.712,
          longitude: 85.315,
          date: DateTime(_now.year, _now.month, 10),
        ),
      ]) {
        await transactions.addTransaction(row);
      }

      if (withTrips) {
        final running = Journey(
          id: 'trip-running',
          origin: 'Ostervale',
          destination: 'Brindlecombe',
          startTime: _now.subtract(const Duration(hours: 3)),
        );
        final upcoming = Journey(
          id: 'trip-upcoming',
          origin: 'Brindlecombe',
          destination: 'Nella Ford',
          startTime: _now.add(const Duration(days: 6)),
          plannedEndTime: _now.add(const Duration(days: 9)),
        );
        final pastOne = Journey(
          id: 'trip-past-one',
          origin: 'Ostervale',
          destination: 'Nella Ford',
          startTime: DateTime(_now.year, _now.month, 18, 7),
          endTime: DateTime(_now.year, _now.month, 19, 18),
          completed: true,
        );
        final pastTwo = Journey(
          id: 'trip-past-two',
          origin: 'Home',
          destination: 'Ostervale',
          startTime: DateTime(_now.year, _now.month, 5, 9),
          endTime: DateTime(_now.year, _now.month, 5, 17),
          completed: true,
        );
        for (final trip in [running, upcoming, pastOne, pastTwo]) {
          await journeys.addJourney(trip);
        }
        await checklists.addChecklist(
          _pack(
            id: 'trip-pack-running',
            name: 'Brindlecombe weekend',
            total: 9,
            packed: 3,
            journeyId: running.id,
          ),
        );
        await checklists.addChecklist(
          _pack(
            id: 'trip-pack-upcoming',
            name: 'Nella Ford pack',
            total: 7,
            packed: 2,
            journeyId: upcoming.id,
          ),
        );
        await checklists.addChecklist(
          _pack(
            id: 'trip-pack-past',
            name: 'Nella Ford list',
            total: 5,
            packed: 5,
            journeyId: pastOne.id,
          ),
        );
        for (final row in [
          _expense(
            id: 'trip-e-1',
            amount: 1850,
            category: ExpenseCategory.travel,
            description: 'Bus and tea',
            date: DateTime(_now.year, _now.month, 18, 9),
            journeyId: pastOne.id,
          ),
          _expense(
            id: 'trip-e-2',
            amount: 420.50,
            category: ExpenseCategory.food,
            description: 'Lunch on the road',
            date: DateTime(_now.year, _now.month, 18, 13),
            journeyId: pastOne.id,
          ),
          _expense(
            id: 'trip-e-3',
            amount: 90,
            category: ExpenseCategory.travel,
            description: 'Local bus',
            date: DateTime(_now.year, _now.month, 5, 10),
            journeyId: pastTwo.id,
          ),
          _expense(
            id: 'trip-e-4',
            amount: 260,
            category: ExpenseCategory.travel,
            description: 'Taxi to the trailhead',
            date: _now.subtract(const Duration(hours: 2)),
            journeyId: running.id,
          ),
        ]) {
          await transactions.addTransaction(row);
        }
      }
      await transactions.loadTransactionsForMonth(_now.year, _now.month);

      return (
        transactions: transactions,
        journeys: journeys,
        checklists: checklists,
        locations: locations,
        settings: settings,
        tracks: tracks,
      );
    });
  }))!;
}

Widget _shell({
  required _World world,
  required Widget home,
  required GlobalKey boundaryKey,
  double textScale = 1.0,
}) {
  final screen = MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: world.transactions,
      ),
      ChangeNotifierProvider<JourneyProvider>.value(value: world.journeys),
      ChangeNotifierProvider<ChecklistProvider>.value(value: world.checklists),
      ChangeNotifierProvider<LocationProvider>.value(value: world.locations),
      ChangeNotifierProvider<SettingsProvider>.value(value: world.settings),
      ChangeNotifierProvider<JourneyTrackProvider>.value(value: world.tracks),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: home,
    ),
  );
  return RepaintBoundary(key: boundaryKey, child: screen);
}

Future<void> _settle(WidgetTester tester, {int frames = 30}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: 1.0);
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
}

Future<GlobalKey> _pump(
  WidgetTester tester, {
  required Widget home,
  required _World world,
  double textScale = 1.0,
}) async {
  usePhoneLayout(tester, const Size(412, 915));
  final boundaryKey = GlobalKey();
  await withClock(Clock.fixed(_now), () async {
    await tester.pumpWidget(
      _shell(
        world: world,
        home: home,
        boundaryKey: boundaryKey,
        textScale: textScale,
      ),
    );
    await _settle(tester);
  });
  return boundaryKey;
}

void main() {
  setUpAll(() async {
    await initTestStorage();
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('write the trips review states', (tester) async {
    final tripsWorld = await _seed(tester, withTrips: true);
    final listKey = await _pump(
      tester,
      home: const JourneysScreen(),
      world: tripsWorld,
    );
    await _capture(tester, listKey, 'trips-list-1x');

    final listKey16 = await _pump(
      tester,
      home: const JourneysScreen(),
      world: tripsWorld,
      textScale: 1.6,
    );
    await _capture(tester, listKey16, 'trips-list-1p6x');

    final emptyWorld = await _seed(tester, withTrips: false);
    final emptyKey = await _pump(
      tester,
      home: const JourneysScreen(),
      world: emptyWorld,
    );
    await _capture(tester, emptyKey, 'trips-empty-1x');

    final overviewKey = await _pump(
      tester,
      home: OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
      world: emptyWorld,
      textScale: 1.6,
    );
    await _capture(tester, overviewKey, 'overview-1p6x');

    final mapWorld = await _seed(tester, withTrips: false);
    final mapKey = await _pump(
      tester,
      home: MapScreen(tileProvider: _FakeTileProvider()),
      world: mapWorld,
      textScale: 1.6,
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('map-category')),
      120,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('map-filter-row')),
        matching: find.byType(Scrollable),
      ),
    );
    await _settle(tester);
    await _capture(tester, mapKey, 'map-1p6x');

    expect(tester.takeException(), isNull);
  }, skip: true);
}
