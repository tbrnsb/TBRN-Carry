// Review captures for the nine-theme v2 round. Skipped in the normal suite:
//
//   flutter test --run-skipped test/v3_setup_shots_test.dart
//
// Writes screenshots/v3/ at DPR 3:
//   setup-9.png                     412x2000 > 1236x6000 (all nine + icon)
//   setup-9-1.5x.png                360x800, text 1.5x, scrolled to the tail
//   theme-sheet-9.png               412x1500 > 1236x4500 (nine rows + Preview)
//   preview-nord.png                412x915  > 1236x2745
//   preview-rosepine.png            412x915  > 1236x2745
//   settings-appicon-preview.png    412x915  > 1236x2745
//
// Empty providers, invented state: no real ledger is loaded. Generic is the
// staged theme and the launcher pack is Gruvbox, exactly the fresh-install
// Generic -> Gruvbox fallback the owner asked to see.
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
import 'package:daily_companion/widgets/app_icon_controls.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';

import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = 'screenshots/v3';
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
    // Gruvbox first so it becomes the last applied pack, then Generic: the
    // fresh-install state where Generic has no artwork and the icon stays on
    // Gruvbox.
    await settings.setPalette(AppPalette.gruvbox);
    await settings.setPalette(AppPalette.generic);
    await settings.setVariant(ThemeVariant.dark);
    await settings.setThemeMode(ThemeMode.dark);
    await settings.setIconFollowsTheme(true);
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

  testWidgets('setup 9 at 1x', (tester) async {
    // Tall surface so all nine families, their Preview actions and the App
    // icon section land in one artifact instead of below the fold.
    _phone(tester, const Size(412, 2000));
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
    // advance; precache the launcher artwork or the icon preview captures as
    // an empty ring.
    await tester.runAsync(() async {
      final context = tester.element(find.byType(AppearanceSetupScreen));
      for (final palette in AppPalette.values) {
        if (!palette.hasLauncherIcon) continue;
        await precacheImage(
          AssetImage('assets/icons/${palette.name}_colour.png'),
          context,
        );
      }
    });
    await _settle(tester);

    expect(find.text('Make it yours'), findsOneWidget);
    // All nine cards are built by the Wrap, in the shared order.
    for (final palette in themeGridOrder) {
      expect(
        find.byKey(ValueKey('theme-card-${palette.name}')),
        findsOneWidget,
        reason: '${palette.label} is missing from the grid',
      );
      expect(
        find.byKey(ValueKey('theme-preview-action-${palette.name}')),
        findsOneWidget,
        reason: '${palette.label} Preview action is missing',
      );
    }
    // Generic carries the Default tag.
    expect(find.text('Default'), findsOneWidget);
    // The icon section is on the page and shows the Gruvbox pack while
    // Generic is staged.
    final iconRow = find.byType(AppIconCurrentRow);
    expect(iconRow, findsOneWidget);
    final preview = find.descendant(
      of: iconRow,
      matching: find.byType(AppIconPreview),
    );
    expect(tester.widget<AppIconPreview>(preview).palette, AppPalette.gruvbox);
    expect(
      tester.getRect(iconRow).bottom,
      lessThanOrEqualTo(2000),
      reason: 'the App icon section is below the captured page',
    );
    await _capture(tester, key, 'setup-9', width: 1236, height: 6000);
  }, skip: true);

  testWidgets('setup 9 at 1.5x, tail of the list', (tester) async {
    _phone(tester, const Size(360, 800));
    final world = await _world(tester);
    final key = GlobalKey();
    await tester.pumpWidget(
      _appShell(
        settings: world.settings,
        boundaryKey: key,
        textScale: 1.5,
        home: AppearanceSetupScreen(settings: world.settings),
      ),
    );
    await _settle(tester);
    // Single column at 1.5x. Scroll to the last family, the newest one, and
    // prove it is reachable on the small text-scaled surface.
    final rose = find.byKey(const ValueKey('theme-card-rosepine'));
    expect(rose, findsOneWidget);
    await Scrollable.ensureVisible(
      tester.element(rose),
      alignment: 0.5,
      duration: Duration.zero,
    );
    await _settle(tester);
    expect(
      tester.getRect(rose).bottom,
      lessThanOrEqualTo(800),
      reason: 'Rosé Pine is not reachable on the 1.5x surface',
    );
    expect(find.byKey(const ValueKey('theme-card-nord')), findsOneWidget);
    await _capture(tester, key, 'setup-9-1.5x', width: 1080, height: 2400);
  }, skip: true);

  testWidgets('theme sheet, nine rows', (tester) async {
    // Taller than a phone so all nine rows and their Preview actions fit in
    // the 0.7-screen sheet without scrolling.
    _phone(tester, const Size(412, 1500));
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

    final edges = <double>[];
    for (final palette in [
      AppPalette.generic,
      for (final p in AppPalette.values)
        if (p != AppPalette.generic) p,
    ]) {
      final title = palette.label;
      final row = find.byKey(ValueKey('settings-option-$title'));
      expect(row, findsOneWidget, reason: '$title row is missing');
      final tile = tester.widget<ListTile>(row);
      expect(
        tile.selected,
        palette == AppPalette.generic,
        reason: 'only Generic is checked',
      );
      final preview = find.byKey(ValueKey('settings-option-preview-$title'));
      expect(preview, findsOneWidget, reason: '$title Preview is missing');
      final rect = tester.getRect(preview);
      expect(rect.bottom, lessThanOrEqualTo(1500), reason: '$title on screen');
      edges.add(rect.right);
    }
    final spread =
        edges.reduce((a, b) => a > b ? a : b) -
        edges.reduce((a, b) => a < b ? a : b);
    expect(spread, lessThanOrEqualTo(0.5), reason: 'edges were $edges');
    // ignore: avoid_print
    print('nine preview right edges at DPR 3: $edges, spread $spread');
    await _capture(tester, key, 'theme-sheet-9', width: 1236, height: 4500);
  }, skip: true);

  for (final palette in [AppPalette.nord, AppPalette.rosepine]) {
    testWidgets('preview ${palette.label}', (tester) async {
      _phone(tester, const Size(412, 915));
      final world = await _world(tester);
      final key = GlobalKey();
      await tester.pumpWidget(
        _appShell(
          settings: world.settings,
          boundaryKey: key,
          home: ThemePreviewScreen(settings: world.settings, palette: palette),
        ),
      );
      await _settle(tester);
      final panel = find.byKey(const ValueKey('theme-preview-panel'));
      expect(panel, findsOneWidget);
      expect(tester.getSize(panel).height, greaterThan(0));
      expect(find.text('Use this theme'), findsOneWidget);
      final name = palette == AppPalette.rosepine ? 'rosepine' : 'nord';
      await _capture(tester, key, 'preview-$name', width: 1236, height: 2745);
    }, skip: true);
  }

  testWidgets('settings app icon preview', (tester) async {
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
    // Decode the real 24dp Gruvbox PNG before the capture, or the row paints
    // an empty ring under pump().
    await tester.runAsync(() async {
      final context = tester.element(find.byType(SettingsScreen));
      await precacheImage(
        const AssetImage('assets/icons/gruvbox_colour.png'),
        context,
      );
    });
    await _settle(tester);

    final appRow = find.byKey(const ValueKey('settings-row-app-icon'));
    expect(appRow, findsOneWidget);
    final preview = find.descendant(
      of: appRow,
      matching: find.byType(AppIconPreview),
    );
    expect(preview, findsOneWidget);
    expect(tester.widget<AppIconPreview>(preview).size, 24);
    expect(tester.widget<AppIconPreview>(preview).palette, AppPalette.gruvbox);
    // The label row's 24dp preview cannot push the value off the shared edge.
    final appValue = find.text('Stays as is');
    final numberValue = find.text('Auto');
    expect(appValue, findsOneWidget);
    expect(numberValue, findsOneWidget);
    expect(
      tester.getRect(appValue).right,
      closeTo(tester.getRect(numberValue).right, 0.5),
      reason: 'the App icon value does not end where Number format does',
    );
    await _capture(
      tester,
      key,
      'settings-appicon-preview',
      width: 1236,
      height: 2745,
    );
  }, skip: true);
}
