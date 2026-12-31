// Fresh owner-feedback evidence shots, DPR 3.
//
// Skipped in the normal suite; run with:
//   flutter test test/feedback_shots_test.dart --run-skipped
//
// Writes PNGs into `screenshots/feedback/`.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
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
import 'package:daily_companion/screens/app_icon_screen.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = 'screenshots/feedback';
const int _dpr = 3;

void _useHiResPhone(WidgetTester tester, Size logical) {
  tester.view.devicePixelRatio = _dpr.toDouble();
  tester.view.physicalSize = Size(logical.width * _dpr, logical.height * _dpr);
  addTearDown(tester.view.reset);
}

Widget _shell({
  required SettingsProvider settings,
  required Widget home,
  required GlobalKey boundaryKey,
  double textScale = 1.0,
  TransactionProvider? transactions,
  LocationProvider? locations,
}) {
  return RepaintBoundary(
    key: boundaryKey,
    child: MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ChangeNotifierProvider(create: (_) => JourneyTrackProvider()),
        locations != null
            ? ChangeNotifierProvider<LocationProvider>.value(value: locations)
            : ChangeNotifierProvider(create: (_) => LocationProvider()),
        transactions != null
            ? ChangeNotifierProvider<TransactionProvider>.value(
                value: transactions,
              )
            : ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ChangeNotifierProvider(create: (_) => BudgetProvider()),
        ChangeNotifierProvider(create: (_) => SavingsProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkFor(settings.palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child ?? const SizedBox.shrink(),
        ),
        home: home,
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester, {int frames = 20}) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<SettingsProvider> _freshSettings(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final settings = SettingsProvider();
  await tester.runAsync(() => settings.load());
  return settings;
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String fileName,
  Size logical,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: _dpr.toDouble());
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });

  expect(
    image.width,
    (logical.width * _dpr).round(),
    reason: '$fileName width',
  );
  expect(
    image.height,
    (logical.height * _dpr).round(),
    reason: '$fileName height',
  );

  final file = File('$_outDir/$fileName');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  expect(file.lengthSync(), greaterThan(20000), reason: '$fileName blank');
  // ignore: avoid_print
  print('wrote ${file.path} (${image.width}x${image.height})');
  image.dispose();
}

Expense _expense(String id, String description, double amount) => Expense(
  id: id,
  amount: amount,
  category: ExpenseCategory.food,
  description: description,
  date: DateTime.now(),
);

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

  testWidgets(
    'writes the owner-feedback screenshots',
    (tester) async {
      final key = GlobalKey();

      // 1 — setup at 412x915, 1x, Solitude.
      _useHiResPhone(tester, const Size(412, 915));
      var settings = await _freshSettings(tester);
      await tester.pumpWidget(
        _shell(
          settings: settings,
          home: AppearanceSetupScreen(settings: settings),
          boundaryKey: key,
        ),
      );
      await _settle(tester);
      expect(find.text('Solitude · Colour'), findsOneWidget);
      await _capture(tester, key, 'setup-1x.png', const Size(412, 915));

      // 2 — 360x800 at 1.5x, follow = No, mono ON, picker visible.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(360, 800));
      settings = await _freshSettings(tester);
      await tester.pumpWidget(
        _shell(
          settings: settings,
          home: AppearanceSetupScreen(settings: settings),
          boundaryKey: key,
          textScale: 1.5,
        ),
      );
      await _settle(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('icon-follow-no')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('icon-follow-no')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('icon-mono-switch')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('icon-mono-switch')));
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const ValueKey('appearance-setup-scroll')),
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
      await _settle(tester, frames: 24);

      // Every fixed label must be whole: the longest one is Catppuccin.
      final catChip = find.byKey(const ValueKey('fixed-icon-catppuccin'));
      expect(catChip, findsOneWidget);
      final cat = find.descendant(
        of: catChip,
        matching: find.text('Catppuccin'),
      );
      expect(cat, findsOneWidget);
      expect(
        tester.renderObject<RenderParagraph>(cat).didExceedMaxLines,
        isFalse,
        reason: 'Catppuccin must not be ellipsized',
      );
      for (final name in ['solitude', 'catppuccin', 'gruvbox', 'dot']) {
        final chip = find.byKey(ValueKey('fixed-icon-$name'));
        if (chip.evaluate().isEmpty) continue;
        for (final text
            in find
                .descendant(of: chip, matching: find.byType(Text))
                .evaluate()) {
          expect(
            (text.renderObject! as RenderParagraph).didExceedMaxLines,
            isFalse,
            reason: 'fixed-icon $name label must not be ellipsized',
          );
        }
      }
      expect(tester.takeException(), isNull);
      await _capture(tester, key, 'setup-1.5x.png', const Size(360, 800));

      // 3 — App icon screen, follow ON, mono OFF.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(412, 915));
      settings = await _freshSettings(tester);
      expect(settings.iconFollowsTheme, isTrue);
      expect(settings.iconMono, isFalse);
      await tester.pumpWidget(
        _shell(
          settings: settings,
          home: const AppIconScreen(),
          boundaryKey: key,
        ),
      );
      await _settle(tester);
      expect(find.text('Solitude · Colour'), findsOneWidget);
      await _capture(
        tester,
        key,
        'app-icon-screen-1x.png',
        const Size(412, 915),
      );

      // 4 — Settings scrolled to Appearance.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(412, 915));
      settings = await _freshSettings(tester);
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(
          _shell(
            settings: settings,
            home: const SettingsScreen(),
            boundaryKey: key,
          ),
        );
        await _settle(tester, frames: 60);
        await tester.pump(const Duration(seconds: 5));
        final scrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('settings-row-app-icon')),
          200,
          scrollable: scrollable,
          maxScrolls: 60,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('settings-row-app-icon'))),
          alignment: 0.55,
          duration: Duration.zero,
        );
        await _settle(tester, frames: 30);
        expect(
          find.byKey(const ValueKey('settings-row-app-icon')),
          findsOneWidget,
        );
        await _capture(
          tester,
          key,
          'settings-appearance.png',
          const Size(412, 915),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      // 5 — Settings at 360x800/1.5x with fixed Catppuccin + mono, so the
      // App icon row value is at its longest.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(360, 800));
      settings = await _freshSettings(tester);
      await settings.setIconFollowsTheme(false);
      await settings.setIconFixedPalette(AppPalette.catppuccin);
      await settings.setIconMono(true);
      expect(
        find.text('Catppuccin · Monochrome'),
        findsNothing,
        reason: 'screen not built yet',
      );
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(
          _shell(
            settings: settings,
            home: const SettingsScreen(),
            boundaryKey: key,
            textScale: 1.5,
          ),
        );
        await _settle(tester, frames: 60);
        await tester.pump(const Duration(seconds: 5));
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('settings-row-app-icon')),
          200,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 80,
        );
        await Scrollable.ensureVisible(
          tester.element(find.byKey(const ValueKey('settings-row-app-icon'))),
          alignment: 0.55,
          duration: Duration.zero,
        );
        await _settle(tester, frames: 30);
        expect(find.text('Catppuccin · Monochrome'), findsOneWidget);
        // The value may wrap to two lines but must never clip or ellipsize.
        for (final text
            in find
                .descendant(
                  of: find.byKey(const ValueKey('settings-row-app-icon')),
                  matching: find.text('Catppuccin · Monochrome'),
                )
                .evaluate()) {
          final paragraph = text.renderObject! as RenderParagraph;
          expect(paragraph.didExceedMaxLines, isFalse);
          final fontSize = paragraph.text.style?.fontSize;
          expect(fontSize, isNotNull);
          expect(fontSize, greaterThanOrEqualTo(13));
          // ignore: avoid_print
          print('app icon row value fontSize: $fontSize');
        }
        expect(tester.takeException(), isNull);
        await _capture(
          tester,
          key,
          'settings-app-icon-row-1.5x.png',
          const Size(360, 800),
        );
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      // 6 — the real Transactions screen, one row dragged open.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(412, 915));
      final transactions = (await tester.runAsync(() async {
        await StorageService().addTransaction(
          _expense('row-a', 'Lakeside dinner', 1250.50),
        );
        await StorageService().addTransaction(
          _expense('row-b', 'Morning coffee', 40),
        );
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;
      final locations = (await tester.runAsync(() async {
        final p = LocationProvider();
        await p.initialize();
        return p;
      }))!;
      settings = await _freshSettings(tester);
      await tester.pumpWidget(
        _shell(
          settings: settings,
          home: const TransactionsScreen(),
          boundaryKey: key,
          transactions: transactions,
          locations: locations,
        ),
      );
      await _settle(tester);
      final row = find.byKey(const ValueKey('swipe-row-row-a'));
      expect(row, findsOneWidget);
      await tester.ensureVisible(row);
      await tester.pump();
      await tester.drag(row, const Offset(-140, 0));
      await tester.pumpAndSettle();
      expect(find.text('Detail'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await _capture(
        tester,
        key,
        'transactions-swipe.png',
        const Size(412, 915),
      );

      // 6 — archived banner on the real Transactions screen.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(412, 915));
      final archived = (await tester.runAsync(() async {
        await StorageService().addTransaction(
          _expense('row-c', 'Old dinner', 300),
        );
        final p = TransactionProvider();
        await p.initialize();
        await p.archiveTransaction('row-c');
        return p;
      }))!;
      settings = await _freshSettings(tester);
      await tester.pumpWidget(
        _shell(
          settings: settings,
          home: const TransactionsScreen(),
          boundaryKey: key,
          transactions: archived,
        ),
      );
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('transactions-archived-entry')),
        findsOneWidget,
      );
      expect(find.text('1 archived item'), findsOneWidget);
      await _capture(
        tester,
        key,
        'transactions-archived-banner.png',
        const Size(412, 915),
      );

      // 7 — the Places directory rows.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      _useHiResPhone(tester, const Size(412, 915));
      final places = (await tester.runAsync(() async {
        final p = LocationProvider();
        await p.initialize();
        for (final existing in [...p.locations]) {
          await p.deleteLocation(existing.id);
        }
        await p.addLocation(
          Location(
            id: 'place-north',
            name: 'North Point',
            latitude: 27.7172,
            longitude: 85.324,
            description: 'By the river',
          ),
        );
        await p.addLocation(
          Location(
            id: 'place-market',
            name: 'Old Market',
            latitude: 27.671,
            longitude: 85.429,
            description: 'Sunday market',
          ),
        );
        await p.addLocation(
          Location(
            id: 'place-hill',
            name: 'Quiet Hill',
            latitude: 27.8,
            longitude: 85.2,
            description: 'Viewpoint',
          ),
        );
        return p;
      }))!;
      final placeLedger = (await tester.runAsync(() async {
        await StorageService().addTransaction(
          Expense(
            id: 'place-tx-1',
            amount: 420,
            category: ExpenseCategory.food,
            description: 'Riverside lunch',
            date: DateTime(2026, 12, 1, 9, 30),
            locationId: 'place-north',
          ),
        );
        await StorageService().addTransaction(
          Expense(
            id: 'place-tx-2',
            amount: 180,
            category: ExpenseCategory.food,
            description: 'Market snacks',
            date: DateTime(2026, 11, 24, 17, 10),
            locationId: 'place-market',
          ),
        );
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;
      settings = await _freshSettings(tester);
      await tester.pumpWidget(
        _shell(
          settings: settings,
          home: const LocationsScreen(),
          boundaryKey: key,
          locations: places,
          transactions: placeLedger,
        ),
      );
      await _settle(tester, frames: 24);
      expect(find.text('North Point'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _capture(tester, key, 'places-rows.png', const Size(412, 915));
    },
    skip: true,
    timeout: const Timeout(Duration(minutes: 8)),
  );
}
