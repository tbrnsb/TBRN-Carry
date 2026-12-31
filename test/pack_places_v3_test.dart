import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/widgets.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// P3B: Pack and Places, as the v3 shapes rather than the old rows.
///
/// The assertions are about the RENDERED result: a pack is an object card with
/// a count, a progress bar and the trip it belongs to; a place is a flat row
/// with its icon in its own colour, its radius on the right and the honest
/// distance under the name. The empty states are skeletons, not centred icons.

const _tall = Size(412, 2600);

/// A tile source that answers with a transparent pixel, so a pumped map never
/// opens a socket. Same seam `map_screen_test.dart` uses.
class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(TileProvider.transparentImage);
}

/// A fix at 0°, 0°; [_place] is 0.4435° north, so the distance is ~49.3 km.
Position _fix({double accuracy = 5}) => Position(
  latitude: 0,
  longitude: 0,
  timestamp: DateTime.now(),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Location _place({
  String id = 'home',
  String name = 'Home',
  String description = 'Where I live',
  String icon = 'home',
  double radiusMeters = 80,
}) => Location(
  id: id,
  name: name,
  latitude: 0.4435,
  longitude: 0,
  description: description,
  icon: icon,
  radiusMeters: radiusMeters,
);

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(
  Widget home, {
  JourneyProvider? journeys,
  ChecklistProvider? checklists,
  LocationProvider? locations,
  ThemeData? theme,
}) {
  return MultiProvider(
    providers: [
      if (journeys != null)
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      if (checklists != null)
        ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
      if (locations != null)
        ChangeNotifierProvider<LocationProvider>.value(value: locations),
      // Places rows read the live ledger and the currency prefix, as the app's
      // root providers supply them.
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.darkFor(AppPalette.solitude),
      home: home,
    ),
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('Pack: a pack is an object card', () {
    testWidgets(
      'a linked pack shows its trip date and opens unpacked items directly',
      (tester) async {
        usePhoneLayout(tester, _tall);

        final p = (await tester.runAsync(() async {
          await StorageService().addJourney(
            Journey(
              id: 'trip-1',
              origin: 'Kathmandu',
              destination: 'Pokhara',
              startTime: DateTime.now().subtract(const Duration(days: 1)),
            ),
          );
          final journeys = JourneyProvider();
          final checklists = ChecklistProvider();
          final locations = LocationProvider();
          await journeys.initialize();
          await checklists.initialize();
          await locations.initialize();

          final pack = Checklist(
            id: 'pack-1',
            name: 'Pack for Pokhara',
            description: 'Three days of walking',
            journeyId: 'trip-1',
          );
          await checklists.addChecklist(pack);
          await checklists.addItemByName('pack-1', 'Boots');
          await checklists.addItemByName('pack-1', 'Jacket');
          final boots = checklists.regularChecklists
              .firstWhere((c) => c.id == 'pack-1')
              .items
              .firstWhere((i) => i.name == 'Boots');
          await checklists.toggleItem(boots.id);
          return (
            journeys: journeys,
            checklists: checklists,
            locations: locations,
          );
        }))!;
        addTearDown(p.journeys.dispose);
        addTearDown(p.checklists.dispose);
        addTearDown(p.locations.dispose);

        await tester.pumpWidget(
          _app(
            const ChecklistsScreen(),
            journeys: p.journeys,
            checklists: p.checklists,
            locations: p.locations,
          ),
        );
        await settleUi(tester);

        expect(find.text('1/2 packed'), findsOneWidget);
        final bar = tester.widget<AppProgressBar>(
          find.byKey(const ValueKey('pack-progress-pack-1')),
        );
        expect(bar.value, 0.5);
        final trip = p.journeys.getJourneyById('trip-1')!;
        expect(find.text(AppFormat.dayMonth(trip.startTime)), findsOneWidget);
        expect(find.text('For Pokhara'), findsNothing);

        // The name opens the full pack, and the remaining count opens its filter.
        await tester.tap(find.text('Pack for Pokhara'));
        await settleUi(tester);
        expect(find.byType(ChecklistDetailScreen), findsOneWidget);
        expect(find.text('Boots'), findsOneWidget);
        expect(find.text('Jacket'), findsOneWidget);
        await tester.pageBack();
        await settleUi(tester);

        final unpacked = find.widgetWithText(TextButton, '1 left to pack');
        expect(tester.getSize(unpacked).height, greaterThanOrEqualTo(48));
        await tester.tap(unpacked);
        await settleUi(tester);
        expect(find.text('Boots'), findsNothing);
        expect(find.text('Jacket'), findsOneWidget);
        await tester.tap(find.text('Show all items'));
        await settleUi(tester);
        expect(find.text('Boots'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the overflow still offers Edit, Delete and Save as preset', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);

      final p = (await tester.runAsync(() async {
        final journeys = JourneyProvider();
        final checklists = ChecklistProvider();
        final locations = LocationProvider();
        await journeys.initialize();
        await checklists.initialize();
        await locations.initialize();
        await checklists.addChecklist(
          Checklist(id: 'pack-1', name: 'Day bag', description: ''),
        );
        return (
          journeys: journeys,
          checklists: checklists,
          locations: locations,
        );
      }))!;
      addTearDown(p.journeys.dispose);
      addTearDown(p.checklists.dispose);
      addTearDown(p.locations.dispose);

      await tester.pumpWidget(
        _app(
          const ChecklistsScreen(),
          journeys: p.journeys,
          checklists: p.checklists,
          locations: p.locations,
        ),
      );
      await settleUi(tester);

      await tester.tap(
        find.descendant(
          of: find.byType(AppCard),
          matching: find.byType(PopupMenuButton<String>),
        ),
      );
      await settleUi(tester);

      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Save as preset'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a populated Pack screen floats the one Add, primary filled', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);

      final p = (await tester.runAsync(() async {
        final journeys = JourneyProvider();
        final checklists = ChecklistProvider();
        final locations = LocationProvider();
        await journeys.initialize();
        await checklists.initialize();
        await locations.initialize();
        await checklists.addChecklist(
          Checklist(id: 'pack-1', name: 'Day bag', description: ''),
        );
        return (
          journeys: journeys,
          checklists: checklists,
          locations: locations,
        );
      }))!;
      addTearDown(p.journeys.dispose);
      addTearDown(p.checklists.dispose);
      addTearDown(p.locations.dispose);

      await tester.pumpWidget(
        _app(
          const ChecklistsScreen(),
          journeys: p.journeys,
          checklists: p.checklists,
          locations: p.locations,
        ),
      );
      await settleUi(tester);

      // The empty state's full-width Primary becomes the FAB once there is a
      // row: one action, one level, the same primary fill.
      expect(find.byType(AppEmptyState), findsNothing);
      expect(
        find.descendant(
          of: find.byType(FloatingActionButton),
          matching: find.text('New pack'),
        ),
        findsOneWidget,
      );
      final roles = DesignRoles.of(
        tester.element(find.byType(FloatingActionButton)),
      );
      final fabMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FloatingActionButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(fabMaterial.color, roles.primary);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the empty state is three dimmed ghost rows, not an icon', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);

      final p = (await tester.runAsync(() async {
        final journeys = JourneyProvider();
        final checklists = ChecklistProvider();
        final locations = LocationProvider();
        await journeys.initialize();
        await checklists.initialize();
        await locations.initialize();
        return (
          journeys: journeys,
          checklists: checklists,
          locations: locations,
        );
      }))!;
      addTearDown(p.journeys.dispose);
      addTearDown(p.checklists.dispose);
      addTearDown(p.locations.dispose);

      await tester.pumpWidget(
        _app(
          const ChecklistsScreen(),
          journeys: p.journeys,
          checklists: p.checklists,
          locations: p.locations,
        ),
      );
      await settleUi(tester);

      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(find.text('Make a list for your next trip.'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppEmptyState),
          matching: find.byIcon(Icons.check_box_outline_blank_rounded),
        ),
        findsNWidgets(3),
      );

      // Dimmed: a ghost row is a shape to be filled, never a record.
      final ghostOpacity = tester.widget<Opacity>(
        find
            .ancestor(of: find.text('Boots'), matching: find.byType(Opacity))
            .first,
      );
      expect(ghostOpacity.opacity, lessThan(0.5));

      // And the one action is a Primary, not a floating duplicate.
      final emptyAction = find.widgetWithText(AppButton, 'New pack');
      expect(
        find.descendant(of: find.byType(AppEmptyState), matching: emptyAction),
        findsOneWidget,
      );
      // FULL WIDTH: on an empty screen the action IS the screen, so it spans
      // the content measure instead of shrinking to its label.
      expect(
        tester.widget<AppButton>(emptyAction).level,
        AppButtonLevel.primary,
      );
      expect(
        tester.getRect(emptyAction).width,
        closeTo(tester.getSize(find.byType(AppEmptyState)).width, 1.0),
      );
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a full pack fits 360dp at 1.3x text', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final p = (await tester.runAsync(() async {
        await StorageService().addJourney(
          Journey(
            id: 'trip-1',
            origin: 'Kathmandu',
            destination: 'Pokhara Lakeside and back again',
            startTime: DateTime.now(),
          ),
        );
        final journeys = JourneyProvider();
        final checklists = ChecklistProvider();
        final locations = LocationProvider();
        await journeys.initialize();
        await checklists.initialize();
        await locations.initialize();
        await checklists.addChecklist(
          Checklist(
            id: 'pack-1',
            name: 'Pack for the long weekend',
            description: 'Rain jacket and the good boots',
            journeyId: 'trip-1',
          ),
        );
        for (final item in ['Boots', 'Jacket', 'Passport', 'Charger']) {
          await checklists.addItemByName('pack-1', item);
        }
        return (
          journeys: journeys,
          checklists: checklists,
          locations: locations,
        );
      }))!;
      addTearDown(p.journeys.dispose);
      addTearDown(p.checklists.dispose);
      addTearDown(p.locations.dispose);

      await tester.pumpWidget(
        _app(
          const ChecklistsScreen(),
          journeys: p.journeys,
          checklists: p.checklists,
          locations: p.locations,
        ),
      );
      await settleUi(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Pack for the long weekend'), findsOneWidget);
      expect(find.text('0/4 packed'), findsOneWidget);
    });
  });

  group('Places: a flat row with the place’s own facts', () {
    testWidgets('icon, name, ledger line and radius, with no distance', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(_place());
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      locations.debugSetCurrentPosition(_fix());
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(const LocationsScreen(), locations: locations),
      );
      await settleUi(tester);

      // The old ListTile/CircleAvatar look is gone.
      expect(find.byType(ListTile), findsNothing);
      expect(find.byType(CircleAvatar), findsNothing);

      final row = find.byKey(const ValueKey('place-row-home'));
      expect(row, findsOneWidget);

      // The icon on its quiet surface2 tile, in the page ink.
      final icon = tester.widget<Icon>(
        find.descendant(of: row, matching: find.byIcon(Icons.home_rounded)),
      );
      final roles = DesignRoles.of(tester.element(row));
      expect(icon.color, roles.text);
      final tint = tester.widget<Container>(
        find.descendant(of: row, matching: find.byType(Container)).first,
      );
      final decoration = tint.decoration! as BoxDecoration;
      expect(decoration.color, roles.surface2);

      // The name, then the radius as a quiet fact under it.
      expect(find.text('Home'), findsOneWidget);
      final radius = find.byKey(const ValueKey('place-radius-home'));
      expect(tester.widget<Text>(radius).data, '80 m radius');
      expect(
        tester.getTopLeft(radius).dy,
        greaterThan(tester.getBottomLeft(find.text('Home')).dy),
        reason: 'the radius is a detail under the name, not the name line',
      );

      // The distance used to be printed here; the row is a directory now.
      expect(find.textContaining('49.3 km'), findsNothing);
      // The four-decimal coordinates live in the detail screen, not the list.
      expect(find.textContaining('0.4435, 0.0000'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Home is a normal row, not the faded empty-state example', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(_place());
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(const LocationsScreen(), locations: locations),
      );
      await settleUi(tester);

      // The empty-state EXAMPLE is dimmed; a real saved place must not be.
      expect(
        find.ancestor(of: find.text('Home'), matching: find.byType(Opacity)),
        findsNothing,
        reason: 'a real place row is rendered at full strength',
      );
      expect(find.byType(AppEmptyState), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('holding a place offers its map, edit and archive actions', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(_place());
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(const LocationsScreen(), locations: locations),
      );
      await settleUi(tester);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('place-row-home')),
          matching: find.byType(PopupMenuButton<String>),
        ),
        findsNothing,
      );
      await tester.longPress(find.text('Home'));
      await settleUi(tester);

      expect(find.text('Open in maps'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await settleUi(tester);
      expect(find.text('Delete location?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the map strip is edge-to-edge in its section, radius 20', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(_place());
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(
          LocationsScreen(showMap: true, mapTileProvider: _FakeTileProvider()),
          locations: locations,
        ),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('places-map-strip')), findsOneWidget);
      final clip = tester.widget<ClipRRect>(
        find
            .descendant(
              of: find.byKey(const ValueKey('places-map-strip')),
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(clip.borderRadius, BorderRadius.circular(20));

      // The list's own content width on a 360dp phone: screen minus 16 a side.
      final width = tester
          .getSize(find.byKey(const ValueKey('places-map-strip')))
          .width;
      expect(width, 360 - AppSpacing.md * 2);

      // A live strip is not the empty preview, so it is not dimmed.
      expect(find.byKey(const ValueKey('places-map-dimmed')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the map strip gets the dark tile tone only in a dark theme', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(_place());
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      Future<void> pumpWith(ThemeData theme) async {
        await tester.pumpWidget(
          _app(
            LocationsScreen(
              showMap: true,
              mapTileProvider: _FakeTileProvider(),
            ),
            locations: locations,
            theme: theme,
          ),
        );
        await settleUi(tester);
      }

      // Dark: the filtered tile layer is marked and wraps each tile.
      await pumpWith(AppTheme.darkFor(AppPalette.solitude));
      final filtered = find.byKey(const ValueKey('places-map-tile-filter'));
      expect(filtered, findsOneWidget);
      expect(tester.widget<TileLayer>(filtered).tileBuilder, isNotNull);

      // Light: no filter key and no tile wrapper; the real map stays.
      await pumpWith(AppTheme.lightFor(AppPalette.solitude));
      expect(
        find.byKey(const ValueKey('places-map-tile-filter')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the FAB is the one standing Add place action', (tester) async {
      usePhoneLayout(tester, _tall);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(_place());
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(const LocationsScreen(), locations: locations),
      );
      await settleUi(tester);

      expect(
        find.descendant(
          of: find.byType(FloatingActionButton),
          matching: find.text('Add place'),
        ),
        findsOneWidget,
      );

      // primary fill with the fill's own ink: the FAB is the screen's one
      // primary, the same level as the empty state's button it replaces.
      final roles = DesignRoles.of(
        tester.element(find.byType(FloatingActionButton)),
      );
      final fabMaterial = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(FloatingActionButton),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(fabMaterial.color, roles.primary);
      expect(
        tester
            .widget<Icon>(
              find.descendant(
                of: find.byType(FloatingActionButton),
                matching: find.byIcon(Icons.place_outlined),
              ),
            )
            .color,
        roles.onPrimary,
      );
      expect(find.byType(AppEmptyState), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty Places screen offers copy, Add place and a dim map', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final locations = (await tester.runAsync(() async {
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(
          LocationsScreen(showMap: true, mapTileProvider: _FakeTileProvider()),
          locations: locations,
        ),
      );
      await settleUi(tester);

      expect(find.byType(AppEmptyState), findsOneWidget);
      expect(
        find.text('Save a place to see its spending and use it on a trip.'),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppEmptyState),
          matching: find.widgetWithText(AppButton, 'Add place'),
        ),
        findsOneWidget,
      );

      // One action, full width, Primary: the empty Places screen has nothing
      // else to press.
      final addPlace = find.widgetWithText(AppButton, 'Add place');
      expect(tester.widget<AppButton>(addPlace).level, AppButtonLevel.primary);
      expect(
        tester.getRect(addPlace).width,
        closeTo(tester.getSize(find.byType(AppEmptyState)).width, 1.0),
      );

      // The map preview is there, and dimmed: a shape to be filled.
      expect(find.byKey(const ValueKey('places-empty-map')), findsOneWidget);
      expect(find.byKey(const ValueKey('places-map-dimmed')), findsOneWidget);

      // The empty state carries the action, so there is no floating duplicate.
      expect(find.byType(FloatingActionButton), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with no map enabled the empty state has no map at all', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final locations = (await tester.runAsync(() async {
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(const LocationsScreen(), locations: locations),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('places-empty-map')), findsNothing);
      expect(
        find.text('Save a place to see its spending and use it on a trip.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a long place fits 360dp at 1.3x text', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(
          _place(
            description:
                'The flat by the lake with the blue door and the long path',
            radiusMeters: 200,
          ),
        );
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      locations.debugSetCurrentPosition(_fix(accuracy: 150));
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _app(const LocationsScreen(), locations: locations),
      );
      await settleUi(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('200 m radius'), findsOneWidget);
      // The distance subtext is gone from the row; the poor fix is still
      // stated by the GPS status card.
      expect(find.textContaining('±150 m'), findsOneWidget);
    });
  });
}
