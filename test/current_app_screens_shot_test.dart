// The current app's Transactions states for the 5x3 screen matrix.
//
// Review artifact, skipped in the normal suite:
//
//   flutter test test/current_app_screens_shot_test.dart --run-skipped
//
// Writes the seven raw captures that `tool/current-app-matrix.sh` composes into
// `all_screens_now-current.png`, at 412x915 each, Solitude dark, motion off.
//
// The world is the chart-review seed from `design3_graphs_shot_test.dart`: one
// salary and exactly seven expense categories, fixed at 30 November 2026, so
// every state is the same invented month the charts were judged on and no real
// ledger appears anywhere.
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
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = 'screenshots/current-app';
const Size _phone = Size(412, 915);

final DateTime _fixedNow = DateTime(2026, 11, 30, 12);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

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
      // Exactly seven expense categories, the same stress case the graph
      // review states were generated from.
      const spends = <(int, double, ExpenseCategory, String)>[
        (2, 4200, ExpenseCategory.housing, 'Rent'),
        (4, 3100, ExpenseCategory.utilities, 'Electricity'),
        (6, 2100, ExpenseCategory.food, 'Groceries'),
        (8, 1450, ExpenseCategory.shopping, 'Winter coat'),
        (11, 980, ExpenseCategory.travel, 'Train ticket'),
        (14, 760, ExpenseCategory.health, 'Dentist'),
        (18, 640, ExpenseCategory.gear, 'Headphones'),
      ];
      for (final (day, amount, category, description) in spends) {
        await provider.addTransaction(
          Expense(
            amount: amount,
            category: category,
            description: description,
            date: DateTime(2026, 11, day),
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
    await settings.setPalette(AppPalette.solitude);
    await settings.setVariant(ThemeVariant.dark);
    return settings;
  }))!;
}

Widget _shell({
  required TransactionProvider transactions,
  required SettingsProvider settings,
  required GlobalKey boundaryKey,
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
      theme: AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(1), disableAnimations: true),
        child: child!,
      ),
      home: const TransactionsScreen(),
    ),
  );
  return RepaintBoundary(key: boundaryKey, child: screen);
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
  expect(image.width, 412, reason: '$name must be a 412px phone shot');
  expect(image.height, 915, reason: '$name must be a 915px phone shot');
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  expect(
    file.lengthSync(),
    greaterThan(5000),
    reason: '$name must not be a blank capture',
  );
  // ignore: avoid_print
  print('wrote ${file.path} (${image.width}x${image.height})');
  image.dispose();
}

/// Scrolls the chart area to the top of the viewport so the tile shows the
/// card, not whatever the ledger left above it.
Future<void> _showChart(WidgetTester tester) async {
  final area = find.byKey(const ValueKey('transaction-chart-area'));
  await Scrollable.ensureVisible(
    tester.element(area),
    alignment: 0.0,
    duration: Duration.zero,
  );
  await _settle(tester);
}

Future<void> _openWhenCard(WidgetTester tester, int dot) async {
  await tester.tap(find.byKey(const ValueKey('transaction-chart-tab-when')));
  await _settle(tester);
  await tester.tap(find.byKey(ValueKey('chart-dot-$dot')));
  await _settle(tester);
  await _showChart(tester);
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
    TransactionChartArea.resetLastTab();
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('writes the seven current Transactions states', (tester) async {
    usePhoneLayout(tester, _phone);
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      _shell(
        transactions: await _provider(tester),
        settings: await _settings(tester),
        boundaryKey: boundaryKey,
      ),
    );
    await _settle(tester);

    // Card 0 — Where it went / Expenses, the seven ranked bars.
    await _showChart(tester);
    await _capture(tester, boundaryKey, '01-expenses-bar');

    // Card 3 — Where it went / Income donut, the state the matrix wants.
    await tester.tap(find.byKey(const ValueKey('chart-dot-3')));
    await _settle(tester);
    await _showChart(tester);
    await _capture(tester, boundaryKey, '02-income-donut');

    // Card 4 — When it changed / In and out, by day.
    await _openWhenCard(tester, 0);
    await _capture(tester, boundaryKey, '03-in-out-by-day');

    // Card 5 — When it changed / Running balance.
    await tester.tap(find.byKey(const ValueKey('chart-dot-1')));
    await _settle(tester);
    await _showChart(tester);
    await _capture(tester, boundaryKey, '04-running-balance');

    // Card 6 — When it changed / Heatmap.
    await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
    await _settle(tester);
    await _showChart(tester);
    await _capture(tester, boundaryKey, '05-heatmap');

    // Card 7 — When it changed / By week.
    await tester.tap(find.byKey(const ValueKey('chart-dot-3')));
    await _settle(tester);
    await _showChart(tester);
    await _capture(tester, boundaryKey, '06-by-week');

    // The ledger/list state: the heading and its filter at the top, rows under.
    await Scrollable.ensureVisible(
      tester.element(find.text('Recent transactions')),
      alignment: 0.0,
      duration: Duration.zero,
    );
    await _settle(tester);
    await _capture(tester, boundaryKey, '07-ledger');

    expect(tester.takeException(), isNull);
  }, skip: true);
}
