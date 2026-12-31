// The design-final Transactions chart area, pinned at 412x915.
//
// Five variants cover both halves of the families the mock was drawn for, plus
// the 1.6x case: Solitude dark/light, Dot dark/light and Solitude dark at 1.6x.
// The month is fixed (November 2026) and every expense is invented, so the
// baseline does not carry anyone's real ledger.
//
// Regenerate deliberately:
//   flutter test --update-goldens test/design_final_transactions_golden_test.dart
//
// Optional review copies go under build/tbrn-polish.
//   flutter test test/design_final_transactions_golden_test.dart --run-skipped
import 'dart:io';
import 'dart:ui' as ui;

import 'package:clock/clock.dart';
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
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

final DateTime _fixedNow = DateTime(2026, 11, 30, 12);

/// The invented month: income on the 1st, and a spread of spending so the
/// heatmap shows all five levels and the quartiles have something to rank.
Future<TransactionProvider> _provider(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    return withClock(Clock.fixed(_fixedNow), () async {
      final provider = TransactionProvider();
      await provider.initialize();
      await provider.loadTransactionsForMonth(2026, 11);
      await provider.addTransaction(
        Income(
          amount: 24000,
          category: 'salary',
          description: 'Monthly pay',
          date: DateTime(2026, 11, 1),
        ),
      );
      const spends = <int, (double, ExpenseCategory, String)>{
        2: (480, ExpenseCategory.food, 'Market'),
        3: (120, ExpenseCategory.travel, 'Bus fare'),
        5: (960, ExpenseCategory.utilities, 'Electricity'),
        6: (75, ExpenseCategory.food, 'Coffee'),
        8: (1450, ExpenseCategory.shopping, 'Winter coat'),
        9: (220, ExpenseCategory.food, 'Lunch'),
        11: (3100, ExpenseCategory.health, 'Dentist'),
        13: (140, ExpenseCategory.travel, 'Taxi'),
        15: (640, ExpenseCategory.food, 'Groceries'),
        18: (2750, ExpenseCategory.shopping, 'Desk chair'),
        20: (95, ExpenseCategory.food, 'Snacks'),
        21: (540, ExpenseCategory.utilities, 'Internet'),
        23: (1800, ExpenseCategory.travel, 'Train ticket'),
        25: (60, ExpenseCategory.food, 'Tea'),
        26: (1250, ExpenseCategory.shopping, 'Boots'),
        28: (380, ExpenseCategory.travel, 'Fuel'),
        29: (890, ExpenseCategory.food, 'Dinner'),
      };
      for (final entry in spends.entries) {
        final (amount, category, description) = entry.value;
        await provider.addTransaction(
          Expense(
            amount: amount,
            category: category,
            description: description,
            date: DateTime(2026, 11, entry.key),
          ),
        );
      }
      await provider.loadTransactionsForMonth(2026, 11);
      return provider;
    });
  }))!;
}

Future<SettingsProvider> _settings(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final settings = SettingsProvider();
    await settings.load();
    return settings;
  }))!;
}

ThemeData _theme(String name) => switch (name) {
  'solitude_light' => AppTheme.forVariant(
    AppPalette.solitude,
    ThemeVariant.light,
  ),
  'dot_dark' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.dark),
  'dot_light' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.light),
  _ => AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
};

Widget _shell({
  required String themeName,
  required double textScale,
  required TransactionProvider transactions,
  required SettingsProvider settings,
  Key? boundaryKey,
}) {
  final screen = MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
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
      home: const TransactionsScreen(),
    ),
  );
  return boundaryKey == null
      ? screen
      : RepaintBoundary(key: boundaryKey, child: screen);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Scrolls the chart area to the top of the viewport, then opens the Heatmap
/// page so the golden shows the card this change is about.
Future<void> _openChartArea(WidgetTester tester) async {
  // The chart area is the Insights view; the ledger is the default.
  final insights = find.byKey(const ValueKey('transactions-insights'));
  await Scrollable.ensureVisible(
    tester.element(insights),
    alignment: 0.0,
    duration: Duration.zero,
  );
  await _settle(tester);
  await tester.tap(insights);
  await _settle(tester);

  final area = find.byKey(const ValueKey('transaction-chart-area'));
  await Scrollable.ensureVisible(
    tester.element(area),
    alignment: 0.0,
    duration: Duration.zero,
  );
  await _settle(tester);

  await tester.tap(find.byKey(const ValueKey('transaction-chart-tab-when')));
  await _settle(tester);
  await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
  await _settle(tester);

  await Scrollable.ensureVisible(
    tester.element(area),
    alignment: 0.0,
    duration: Duration.zero,
  );
  await _settle(tester);
}

Future<void> _pump(
  WidgetTester tester,
  String name, {
  Key? boundaryKey,
  Size size = const Size(412, 915),
}) async {
  usePhoneLayout(tester, size);
  final textScale = name.endsWith('1p6x') ? 1.6 : 1.0;
  final transactions = await _provider(tester);
  final settings = await _settings(tester);
  await settings.setPalette(AppPalette.values.byName(name.split('_').first));
  await tester.pumpWidget(
    _shell(
      themeName: name,
      textScale: textScale,
      transactions: transactions,
      settings: settings,
      boundaryKey: boundaryKey,
    ),
  );
  await _settle(tester);
  await _openChartArea(tester);
  expect(tester.takeException(), isNull);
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
    await loadReceiptTestFont();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  const variants = [
    'solitude_dark',
    'solitude_light',
    'dot_dark',
    'dot_light',
    'solitude_dark_1p6x',
  ];

  for (final name in variants) {
    testWidgets('transactions $name', (tester) async {
      await _pump(tester, name);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/design_final/transactions_$name.png'),
      );
    });
  }

  // Only an explicit capture run should replace the review images.
  testWidgets(
    'writes the Transactions PNGs for review',
    (tester) async {
      const outDir = 'build/tbrn-polish/design-final/transactions';
      Directory(outDir).createSync(recursive: true);

      Future<void> capture(String name) async {
        final boundaryKey = GlobalKey();
        await _pump(tester, name, boundaryKey: boundaryKey);
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        late ui.Image image;
        late ByteData? bytes;
        await tester.runAsync(() async {
          image = await boundary.toImage(pixelRatio: 1.0);
          bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        });
        expect(image.width, 412);
        expect(image.height, 915);
        final file = File('$outDir/transactions_$name.png');
        file.writeAsBytesSync(bytes!.buffer.asUint8List());
        expect(file.existsSync(), isTrue);
        // ignore: avoid_print
        print('wrote ${file.path}');
        image.dispose();
      }

      for (final name in variants) {
        await capture(name);
      }
    },
    // Review artifact generator; run with --run-skipped.
    skip: true,
  );
}
