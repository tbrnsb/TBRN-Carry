// The design-final screens that are not covered by their own harness:
// Overview, Pack list, Settings, Place detail and Map.
//
// Each screen is pinned at 412x915 in the four approved baselines (Solitude and
// Dot, light and dark) plus one 1.6x text shot, following the pattern in
// `design_final_transactions_golden_test.dart`. Overview also carries the
// approved Catppuccin and Gruvbox spot checks. The world is invented on
// purpose — Ostervale, Brindlecombe, Nella Ford and Home, with invented
// amounts — so a baseline protects the layout without carrying anyone's real
// ledger. The clock is fixed, motion is disabled and the map is drawn with a
// transparent tile provider, so nothing here touches the network.
//
// Gruvbox is dark-only in this app: `AppPaletteX.variants` omits Light and
// `AppPalettes.lightFor` returns null, so there is no Gruvbox light screen to
// pin. The design table's Gruvbox light roles exist in `DesignRoles`, but
// AppTheme cannot select them.
//
// Regenerate deliberately:
//   flutter test --update-goldens test/design_final_screens_golden_test.dart
import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

final DateTime _fixedNow = DateTime(2026, 11, 30, 12);

/// Every tile resolves to the transparent pixel, so the map contributes its
/// markers, frame, chips and sheet but never a network request or a
/// server-dependent colour.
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
  String? icon,
}) => Location(
  id: id,
  name: name,
  latitude: latitude,
  longitude: longitude,
  description: description,
  icon: icon,
  createdAt: _fixedNow,
  updatedAt: _fixedNow,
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

Income _income({
  required String id,
  required double amount,
  required String description,
  required DateTime date,
  String? place,
}) => Income(
  id: id,
  amount: amount,
  category: 'salary',
  description: description,
  locationId: place,
  date: date,
);

Checklist _pack({
  required String id,
  required String name,
  required int total,
  required int packed,
  bool preset = false,
  String? journeyId,
  String? place,
}) {
  final items = [
    for (var i = 0; i < total; i++)
      ChecklistItem(
        id: '$id-item-$i',
        checklistId: id,
        name: 'Packed thing ${i + 1}',
        isChecked: i < packed,
        createdAt: _fixedNow,
      ),
  ];
  return Checklist(
    id: id,
    name: name,
    description: '',
    items: items,
    isPreset: preset,
    journeyId: journeyId,
    linkedLocationId: place,
    createdAt: _fixedNow,
    updatedAt: _fixedNow,
  );
}

/// The one invented world every screen draws.
class _World {
  _World({
    required this.transactions,
    required this.journeys,
    required this.checklists,
    required this.locations,
    required this.settings,
    required this.tracks,
    required this.budgets,
    required this.savings,
    required this.ostervale,
  });

  final TransactionProvider transactions;
  final JourneyProvider journeys;
  final ChecklistProvider checklists;
  final LocationProvider locations;
  final SettingsProvider settings;
  final JourneyTrackProvider tracks;
  final BudgetProvider budgets;
  final SavingsProvider savings;
  final Location ostervale;
}

/// The palette a variant name belongs to.
AppPalette _paletteFor(String variant) => switch (variant) {
  _ when variant.startsWith('dot_') => AppPalette.dot,
  _ when variant.startsWith('catppuccin_') => AppPalette.catppuccin,
  _ when variant.startsWith('gruvbox_') => AppPalette.gruvbox,
  _ => AppPalette.solitude,
};

/// The brightness a variant name asks for. Catppuccin's light is Latte.
ThemeVariant _variantFor(String variant) =>
    variant.endsWith('_light') || variant.endsWith('_latte')
    ? ThemeVariant.light
    : ThemeVariant.dark;

Future<_World> _seed(
  WidgetTester tester,
  String variant, {
  bool withTrips = false,
}) async {
  return (await tester.runAsync(() async {
    return withClock(Clock.fixed(_fixedNow), () async {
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
      // The Settings screen prints the stored choices. Point them at the same
      // family and brightness the harness draws with, so a Dot golden does not
      // claim its Theme row is Solitude.
      await settings.setPalette(_paletteFor(variant));
      await settings.setVariant(_variantFor(variant));

      final budgets = BudgetProvider();
      await budgets.load();

      final ostervale = _place(
        id: 'ostervale',
        name: 'Ostervale',
        description: 'By the river',
        icon: 'market',
        latitude: 27.701,
        longitude: 85.301,
      );
      final brindlecombe = _place(
        id: 'brindlecombe',
        name: 'Brindlecombe',
        description: 'The market end',
        icon: 'cafe',
        latitude: 27.712,
        longitude: 85.315,
      );
      final nellaFord = _place(
        id: 'nella-ford',
        name: 'Nella Ford',
        icon: 'park',
        latitude: 27.693,
        longitude: 85.309,
      );
      final home = _place(
        id: 'home',
        name: 'Home',
        description: 'Where I live',
        icon: 'home',
        latitude: 27.724,
        longitude: 85.294,
      );
      await locations.addLocation(ostervale);
      await locations.addLocation(brindlecombe);
      await locations.addLocation(nellaFord);
      await locations.addLocation(home);

      // A month with both directions. Ostervale carries most of the history so
      // Place detail has a breakdown and a ledger; the rest gives Overview a
      // mixed recent list and the map three separate clusters.
      final rows = <Transaction>[
        _income(
          id: 'pay',
          amount: 24000,
          description: 'Monthly pay',
          date: DateTime(2026, 11, 1),
        ),
        _expense(
          id: 'o-1',
          amount: 1250.50,
          category: ExpenseCategory.food,
          description: 'Market lunch',
          place: 'ostervale',
          latitude: 27.701,
          longitude: 85.301,
          date: DateTime(2026, 11, 14),
        ),
        _expense(
          id: 'o-2',
          amount: 480,
          category: ExpenseCategory.travel,
          description: 'Bus fare',
          place: 'ostervale',
          latitude: 27.7012,
          longitude: 85.3008,
          date: DateTime(2026, 11, 11),
        ),
        _expense(
          id: 'o-3',
          amount: 320,
          category: ExpenseCategory.food,
          description: 'Coffee',
          place: 'ostervale',
          latitude: 27.7009,
          longitude: 85.3013,
          date: DateTime(2026, 11, 7),
        ),
        _expense(
          id: 'o-4',
          amount: 950,
          category: ExpenseCategory.utilities,
          description: 'Gas refill',
          place: 'ostervale',
          latitude: 27.7011,
          longitude: 85.3007,
          date: DateTime(2026, 11, 5),
        ),
        _income(
          id: 'o-in',
          amount: 2000,
          description: 'Refund',
          place: 'ostervale',
          date: DateTime(2026, 11, 8),
        ),
        _expense(
          id: 'b-1',
          amount: 220,
          category: ExpenseCategory.food,
          description: 'Market snack',
          place: 'brindlecombe',
          latitude: 27.712,
          longitude: 85.315,
          date: DateTime(2026, 11, 10),
        ),
        _expense(
          id: 'b-2',
          amount: 90.50,
          category: ExpenseCategory.travel,
          description: 'Taxi',
          place: 'brindlecombe',
          latitude: 27.7122,
          longitude: 85.3152,
          date: DateTime(2026, 11, 8),
        ),
        _expense(
          id: 'n-1',
          amount: 75,
          category: ExpenseCategory.food,
          description: 'Tea',
          place: 'nella-ford',
          latitude: 27.693,
          longitude: 85.309,
          date: DateTime(2026, 11, 19),
        ),
        _expense(
          id: 'h-1',
          amount: 1800,
          category: ExpenseCategory.shopping,
          description: 'Weekly groceries',
          place: 'home',
          latitude: 27.724,
          longitude: 85.294,
          date: DateTime(2026, 11, 12),
        ),
        _expense(
          id: 'h-2',
          amount: 60,
          category: ExpenseCategory.food,
          description: 'Tea at home',
          place: 'home',
          latitude: 27.7241,
          longitude: 85.2941,
          date: DateTime(2026, 11, 22),
        ),
      ];
      for (final row in rows) {
        await transactions.addTransaction(row);
      }
      await transactions.loadTransactionsForMonth(2026, 11);

      // Three unfinished packs, six finished ones and two presets. The counts
      // are invented; the first card says 3/9 packed like the board.
      await checklists.addChecklist(
        _pack(
          id: 'pack-brindlecombe',
          name: 'Brindlecombe weekend',
          total: 9,
          packed: 3,
        ),
      );
      await checklists.addChecklist(
        _pack(
          id: 'pack-ostervale',
          name: 'Ostervale market',
          total: 12,
          packed: 5,
        ),
      );
      await checklists.addChecklist(
        _pack(id: 'pack-nella', name: 'Nella Ford picnic', total: 6, packed: 1),
      );
      for (var i = 0; i < 6; i++) {
        await checklists.addChecklist(
          _pack(
            id: 'pack-done-$i',
            name: 'Finished pack ${i + 1}',
            total: 2,
            packed: 2,
          ),
        );
      }
      await checklists.addChecklist(
        _pack(
          id: 'preset-camp',
          name: 'Camping',
          total: 7,
          packed: 0,
          preset: true,
        ),
      );
      await checklists.addChecklist(
        _pack(
          id: 'preset-city',
          name: 'City break',
          total: 4,
          packed: 0,
          preset: true,
        ),
      );

      if (withTrips) {
        // The Trips screen's own world: one plan, two past trips in the same
        // month and one older. No RUNNING trip here on purpose: its elapsed
        // sentence reads the wall clock (`Journey.durationText`), so a golden
        // that pinned one would change every day. The running card is covered
        // by the widget tests instead.
        final upcoming = Journey(
          id: 'trip-upcoming',
          origin: 'Brindlecombe',
          destination: 'Nella Ford',
          startTime: DateTime(2031, 3, 12, 7),
          plannedEndTime: DateTime(2031, 3, 15, 18),
        );
        final pastOne = Journey(
          id: 'trip-past-one',
          origin: 'Ostervale',
          destination: 'Nella Ford',
          startTime: DateTime(2026, 11, 18, 7),
          endTime: DateTime(2026, 11, 19, 18),
          completed: true,
        );
        final pastTwo = Journey(
          id: 'trip-past-two',
          origin: 'Home',
          destination: 'Ostervale',
          startTime: DateTime(2026, 11, 5, 9),
          endTime: DateTime(2026, 11, 5, 17),
          completed: true,
        );
        final older = Journey(
          id: 'trip-older',
          origin: 'Brindlecombe',
          destination: 'Ostervale',
          startTime: DateTime(2026, 10, 12, 8),
          endTime: DateTime(2026, 10, 13, 19),
          completed: true,
        );
        for (final trip in [upcoming, pastOne, pastTwo, older]) {
          await journeys.addJourney(trip);
        }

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
            date: DateTime(2026, 11, 18, 9),
            journeyId: pastOne.id,
          ),
          _expense(
            id: 'trip-e-2',
            amount: 420.50,
            category: ExpenseCategory.food,
            description: 'Lunch on the road',
            date: DateTime(2026, 11, 18, 13),
            journeyId: pastOne.id,
          ),
          _expense(
            id: 'trip-e-3',
            amount: 90,
            category: ExpenseCategory.travel,
            description: 'Local bus',
            date: DateTime(2026, 11, 5, 10),
            journeyId: pastTwo.id,
          ),
          _expense(
            id: 'trip-e-4',
            amount: 640,
            category: ExpenseCategory.food,
            description: 'Market snacks',
            date: DateTime(2026, 10, 12, 12),
            journeyId: older.id,
          ),
        ]) {
          await transactions.addTransaction(row);
        }
        await transactions.loadTransactionsForMonth(2026, 11);
      }

      return _World(
        transactions: transactions,
        journeys: journeys,
        checklists: checklists,
        locations: locations,
        settings: settings,
        tracks: JourneyTrackProvider(),
        budgets: budgets,
        savings: SavingsProvider(),
        ostervale: ostervale,
      );
    });
  }))!;
}

ThemeData _theme(String name) =>
    AppTheme.forVariant(_paletteFor(name), _variantFor(name));

Widget _shell({
  required String themeName,
  required double textScale,
  required _World world,
  required Widget home,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: world.transactions,
      ),
      ChangeNotifierProvider<JourneyProvider>.value(value: world.journeys),
      ChangeNotifierProvider<ChecklistProvider>.value(value: world.checklists),
      ChangeNotifierProvider<LocationProvider>.value(value: world.locations),
      ChangeNotifierProvider<SettingsProvider>.value(value: world.settings),
      ChangeNotifierProvider<JourneyTrackProvider>.value(value: world.tracks),
      ChangeNotifierProvider<BudgetProvider>.value(value: world.budgets),
      ChangeNotifierProvider<SavingsProvider>.value(value: world.savings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme(themeName),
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
}

Future<void> _settle(WidgetTester tester, {int frames = 20}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _screen(String screen, _World world) => switch (screen) {
  'packs' => const ChecklistsScreen(),
  'settings' => const SettingsScreen(),
  'place_detail' => LocationDetailScreen(location: world.ostervale),
  'map' => MapScreen(tileProvider: _FakeTileProvider()),
  'trips' => const JourneysScreen(),
  _ => OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
};

Future<void> _capture(
  WidgetTester tester,
  String screen,
  String variant,
) async {
  usePhoneLayout(tester, const Size(412, 915));
  final textScale = variant.endsWith('1p6x') ? 1.6 : 1.0;
  final world = await _seed(tester, variant, withTrips: screen == 'trips');
  // The permission read resolves its implementation from the target platform,
  // and this runner reports linux. Android is forced just for the build so the
  // mocked channel answers, then handed back before the test ends — the
  // framework treats a leaked platform override as a failure.
  debugDefaultTargetPlatformOverride = TargetPlatform.android;
  try {
    // The clock must also be fixed while the tree BUILDS, not only while the
    // records are seeded: Overview reads clock.now() for its month card.
    await withClock(Clock.fixed(_fixedNow), () async {
      await tester.pumpWidget(
        _shell(
          themeName: variant,
          textScale: textScale,
          world: world,
          home: _screen(screen, world),
        ),
      );
      // Six seconds is longer than Settings' four-second notification read, so
      // the row settles on its final state instead of a "Checking..." frame.
      await _settle(tester, frames: 60);

      if (screen == 'settings') {
        // The 24dp App icon row preview is a real PNG. Asset decoding is async
        // and pump() does not advance it, so without this the golden records
        // an empty ring instead of the artwork a user sees.
        await tester.runAsync(() async {
          final context = tester.element(find.byType(SettingsScreen));
          final palette = world.settings.palette.hasLauncherIcon
              ? world.settings.palette
              : world.settings.iconLastAppliedPalette;
          await precacheImage(
            AssetImage(
              'assets/icons/${palette.name}_'
              '${world.settings.iconMono ? 'mono' : 'colour'}.png',
            ),
            context,
          );
        });
        await _settle(tester, frames: 2);
      }

      if (screen == 'map') {
        // Open the record sheet, the state the board draws.
        final handle = find.byKey(const ValueKey('map-sheet-handle'));
        if (handle.evaluate().isNotEmpty) {
          // Drag, not tap: the sheet's own scroll view owns the vertical
          // gesture, and the post-drag snap lands on the expanded stop.
          await tester.drag(handle, const Offset(0, -400));
          await _settle(tester);
          expect(
            tester
                .getSize(find.byKey(const ValueKey('map-sheet-surface')))
                .height,
            greaterThan(150),
            reason: 'the golden should show the open record sheet',
          );
        }
      }
    });
  } finally {
    debugDefaultTargetPlatformOverride = null;
  }

  expect(tester.takeException(), isNull);
}

void main() {
  // Means "the phone will show alerts", so the Settings golden does not change
  // with whichever plugin implementation a host happens to register.
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  setUpAll(() async {
    // No plugin is registered in a test, so install the Android implementation
    // by hand; otherwise the Settings row's permission read throws and paints
    // whichever state the host happens to produce.
    FlutterLocalNotificationsPlatform.instance =
        AndroidFlutterLocalNotificationsPlugin();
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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, (call) async {
          if (call.method == 'areNotificationsEnabled') return true;
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, null);
  });

  const variants = [
    'solitude_dark',
    'solitude_light',
    'dot_dark',
    'dot_light',
    'solitude_dark_1p6x',
  ];

  for (final screen in [
    'overview',
    'packs',
    'settings',
    'place_detail',
    'map',
    'trips',
  ]) {
    for (final variant in variants) {
      testWidgets('$screen $variant', (tester) async {
        await _capture(tester, screen, variant);
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/design_final/${screen}_$variant.png'),
        );
      });
    }
  }

  // Spot checks for the approved Design 3 palette table. Overview is the
  // representative screen: a month card, a primary button and a recent list.
  for (final variant in [
    'catppuccin_mocha',
    'catppuccin_latte',
    'gruvbox_dark',
  ]) {
    testWidgets('overview $variant', (tester) async {
      await _capture(tester, 'overview', variant);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/design_final/overview_$variant.png'),
      );
    });
  }
}
