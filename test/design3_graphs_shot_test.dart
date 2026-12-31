// Review artifacts for the graphs task. Skipped in the normal suite.
//
//   flutter test test/design3_graphs_shot_test.dart --run-skipped \
//     --dart-define=SHOT_DIR=.orchestrator/before-graphs
//
// Writes the three states the owner judged: expenses with seven categories at
// 1.6x, the time-series heatmap, and the ledger filter under its header.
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

const String _outDir = String.fromEnvironment(
  'SHOT_DIR',
  defaultValue: '.orchestrator/before-graphs',
);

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
      // Exactly seven expense categories, the owner's stress case.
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
    return settings;
  }))!;
}

Widget _shell({
  required TransactionProvider transactions,
  required SettingsProvider settings,
  required GlobalKey boundaryKey,
  double textScale = 1.6,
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
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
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
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
}

Future<GlobalKey> _pump(WidgetTester tester) async {
  usePhoneLayout(tester, const Size(412, 915));
  final transactions = await _provider(tester);
  final settings = await _settings(tester);
  final boundaryKey = GlobalKey();
  await tester.pumpWidget(
    _shell(
      transactions: transactions,
      settings: settings,
      boundaryKey: boundaryKey,
    ),
  );
  await _settle(tester);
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

  testWidgets('write the graphs review states', (tester) async {
    final boundaryKey = await _pump(tester);

    // The expenses page: seven ranked rows at 1.6x.
    final area = find.byKey(const ValueKey('transaction-chart-area'));
    await Scrollable.ensureVisible(
      tester.element(area),
      alignment: 0.0,
      duration: Duration.zero,
    );
    await _settle(tester);
    await _capture(tester, boundaryKey, 'expenses-7cat-1p6x');

    // The same frame names the carousel controls: top tabs, sub-tabs and pill.
    await _capture(tester, boundaryKey, 'carousel-where-controls');

    // Heatmap page via the time-series section.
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
    await _capture(tester, boundaryKey, 'when-heatmap-1p6x');

    // The ledger heading and the filter directly under it.
    await Scrollable.ensureVisible(
      tester.element(find.text('Recent transactions')),
      alignment: 0.12,
      duration: Duration.zero,
    );
    await _settle(tester);
    await _capture(tester, boundaryKey, 'ledger-filter-1p6x');

    expect(tester.takeException(), isNull);
  }, skip: true);
}
