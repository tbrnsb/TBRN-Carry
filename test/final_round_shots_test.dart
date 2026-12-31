// Review captures for the final design round. Skipped in the normal suite:
//
//   flutter test --run-skipped test/final_round_shots_test.dart
//
// Writes screenshots/final-round/ at DPR 3:
//   setup-1x.png            412x915  > 1236x2745
//   preview-generic.png     412x915
//   preview-try-another.png 412x915
//   settings-1x.png         412x915
//   settings-1.5x.png       360x800, text 1.5x  > 1080x2400
//   preview-1.5x.png        360x800, text 1.5x
//
// Empty providers, invented ledger: no real data is loaded.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/theme_preview_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = 'screenshots/final-round';
const double _dpr = 3;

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
  });

  final TransactionProvider transactions;
  final JourneyProvider journeys;
  final ChecklistProvider checklists;
  final LocationProvider locations;
  final SettingsProvider settings;
  final JourneyTrackProvider tracks;
  final BudgetProvider budgets;
  final SavingsProvider savings;
}

Future<_World> _world(WidgetTester tester) async {
  return (await tester.runAsync(() async {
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
    await settings.setPalette(AppPalette.solitude);
    await settings.setVariant(ThemeVariant.dark);
    await settings.setThemeMode(ThemeMode.dark);
    final budgets = BudgetProvider();
    await budgets.load();
    return _World(
      transactions: transactions,
      journeys: journeys,
      checklists: checklists,
      locations: locations,
      settings: settings,
      tracks: JourneyTrackProvider(),
      budgets: budgets,
      savings: SavingsProvider(),
    );
  }))!;
}

Widget _appShell({
  required SettingsProvider settings,
  required Widget home,
  double textScale = 1,
  GlobalKey? boundaryKey,
}) {
  return RepaintBoundary(
    key: boundaryKey,
    child: MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkFor(settings.palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
}

Widget _settingsShell({
  required _World world,
  required GlobalKey boundaryKey,
  double textScale = 1,
}) {
  return RepaintBoundary(
    key: boundaryKey,
    child: MultiProvider(
      providers: [
        ChangeNotifierProvider<TransactionProvider>.value(
          value: world.transactions,
        ),
        ChangeNotifierProvider<JourneyProvider>.value(value: world.journeys),
        ChangeNotifierProvider<ChecklistProvider>.value(
          value: world.checklists,
        ),
        ChangeNotifierProvider<LocationProvider>.value(value: world.locations),
        ChangeNotifierProvider<SettingsProvider>.value(value: world.settings),
        ChangeNotifierProvider<JourneyTrackProvider>.value(value: world.tracks),
        ChangeNotifierProvider<BudgetProvider>.value(value: world.budgets),
        ChangeNotifierProvider<SavingsProvider>.value(value: world.savings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkFor(world.settings.palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: const SettingsScreen(),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester, {int frames = 40}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name, {
  required int width,
  required int height,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: _dpr);
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  expect(image.width, width, reason: '$name width');
  expect(image.height, height, reason: '$name height');
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  expect(file.lengthSync(), greaterThan(5000), reason: '$name not blank');
  // ignore: avoid_print
  print('wrote ${file.path} (${image.width}x${image.height})');
  image.dispose();
}

void _phone(WidgetTester tester, Size logical) {
  tester.view.physicalSize = Size(logical.width * _dpr, logical.height * _dpr);
  tester.view.devicePixelRatio = _dpr;
  addTearDown(tester.view.reset);
}

void main() {
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );

  setUpAll(() async {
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

  testWidgets('setup 1x', (tester) async {
    // Tall surface so all five families and their Preview actions, plus the
    // icon section, are in one review artifact instead of below the fold.
    _phone(tester, const Size(412, 1500));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      _appShell(
        settings: world.settings,
        boundaryKey: key,
        home: AppearanceSetupScreen(settings: world.settings),
      ),
    );
    await _settle(tester);
    // AssetImage resolves through real async I/O, which pump() does not
    // advance; precache the actual launcher artwork or the icon preview
    // captures as an empty ring.
    await tester.runAsync(() async {
      final context = tester.element(find.byType(AppearanceSetupScreen));
      for (final palette in [
        AppPalette.solitude,
        AppPalette.catppuccin,
        AppPalette.gruvbox,
        AppPalette.dot,
      ]) {
        await precacheImage(
          AssetImage('assets/icons/${palette.name}_colour.png'),
          context,
        );
      }
    });
    await _settle(tester);
    // Every family and its Preview action must be reachable in the capture.
    expect(find.byKey(const ValueKey('theme-card-generic')), findsOneWidget);
    expect(find.text('Make it yours'), findsOneWidget);
    await _capture(tester, key, 'setup-1x', width: 1236, height: 4500);
  }, skip: true);

  testWidgets('preview generic', (tester) async {
    _phone(tester, const Size(412, 915));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      _appShell(
        settings: world.settings,
        boundaryKey: key,
        home: ThemePreviewScreen(
          settings: world.settings,
          palette: AppPalette.generic,
        ),
      ),
    );
    await _settle(tester);
    expect(find.byKey(const ValueKey('theme-preview-panel')), findsOneWidget);
    expect(find.text('Use this theme'), findsOneWidget);
    await _capture(tester, key, 'preview-generic', width: 1236, height: 2745);
  }, skip: true);

  testWidgets('preview try another', (tester) async {
    _phone(tester, const Size(412, 915));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      _appShell(
        settings: world.settings,
        boundaryKey: key,
        home: ThemePreviewScreen(
          settings: world.settings,
          palette: AppPalette.generic,
        ),
      ),
    );
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('theme-preview-try-another')));
    await _settle(tester);
    final context = tester.element(
      find.byKey(const ValueKey('theme-preview-demo')),
    );
    expect(
      Theme.of(context).colorScheme.primary,
      AppTheme.darkFor(AppPalette.solitude).colorScheme.primary,
      reason: 'Try another must re-theme the candidate',
    );
    await _capture(
      tester,
      key,
      'preview-try-another',
      width: 1236,
      height: 2745,
    );
  }, skip: true);

  testWidgets('settings 1x', (tester) async {
    _phone(tester, const Size(412, 915));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(_settingsShell(world: world, boundaryKey: key));
    await _settle(tester, frames: 60);
    await Scrollable.ensureVisible(
      tester.element(find.text('Appearance').first),
      alignment: 0.0,
      duration: Duration.zero,
    );
    await _settle(tester);
    expect(find.byKey(const ValueKey('settings-row-app-icon')), findsOneWidget);
    await _capture(tester, key, 'settings-1x', width: 1236, height: 2745);
  }, skip: true);

  testWidgets('settings 1.5x', (tester) async {
    _phone(tester, const Size(360, 800));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      _settingsShell(world: world, boundaryKey: key, textScale: 1.5),
    );
    await _settle(tester, frames: 60);
    await Scrollable.ensureVisible(
      tester.element(find.text('Appearance').first),
      alignment: 0.0,
      duration: Duration.zero,
    );
    await _settle(tester);
    expect(find.byKey(const ValueKey('settings-row-app-icon')), findsOneWidget);
    await _capture(tester, key, 'settings-1.5x', width: 1080, height: 2400);
  }, skip: true);

  testWidgets('preview 1.5x', (tester) async {
    _phone(tester, const Size(360, 800));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      _appShell(
        settings: world.settings,
        boundaryKey: key,
        textScale: 1.5,
        home: ThemePreviewScreen(
          settings: world.settings,
          palette: AppPalette.solitude,
        ),
      ),
    );
    await _settle(tester);
    final use = find.byKey(const ValueKey('theme-preview-use'));
    expect(use, findsOneWidget);
    final panel = find.byKey(const ValueKey('theme-preview-panel'));
    expect(
      tester.getBottomLeft(use).dy,
      lessThanOrEqualTo(800),
      reason: 'Use this theme must be on screen without scrolling',
    );
    expect(tester.getSize(panel).height, greaterThan(0));
    await _capture(tester, key, 'preview-1.5x', width: 1080, height: 2400);
  }, skip: true);

  testWidgets('theme sheet', (tester) async {
    _phone(tester, const Size(412, 915));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(_settingsShell(world: world, boundaryKey: key));
    await _settle(tester, frames: 60);
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const ValueKey('settings-row-theme'))),
      alignment: 0.0,
      duration: Duration.zero,
    );
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('settings-option-Generic')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('settings-row-theme')));
    await _settle(tester);

    final previews = [
      for (final title in [
        'Solitude',
        'Catppuccin',
        'Gruvbox',
        'Dot',
        'Generic',
      ])
        find.byKey(ValueKey('settings-option-preview-$title')),
    ];
    final edges = <double>[];
    for (final preview in previews) {
      expect(preview, findsOneWidget);
      final rect = tester.getRect(preview);
      expect(rect.bottom, lessThanOrEqualTo(915), reason: 'on screen');
      edges.add(rect.right);
    }
    final spread =
        edges.reduce((a, b) => a > b ? a : b) -
        edges.reduce((a, b) => a < b ? a : b);
    expect(spread, lessThanOrEqualTo(0.5), reason: 'edges were $edges');
    // ignore: avoid_print
    print('preview right edges at DPR 3: $edges, spread $spread');
    await _capture(tester, key, 'theme-sheet', width: 1236, height: 2745);
  }, skip: true);
}
