// Review artifacts for critique round 3 (G1, G5, G6).
//
//   flutter test test/design3_critique3_screens_shot_test.dart --run-skipped \
//     --dart-define=SHOT_DIR=.orchestrator/before-critique3/screens
//
// The same generator writes the before and after sides: it only reads screens
// that exist in both revisions, so the evidence is produced by one tool.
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
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = String.fromEnvironment(
  'SHOT_DIR',
  defaultValue: '.orchestrator/before-critique3/screens',
);

final DateTime _fixedNow = DateTime(2026, 11, 30, 12);

const MethodChannel notifications = MethodChannel(
  'dexterous.com/flutter/local_notifications',
);

typedef _World = ({
  TransactionProvider transactions,
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider locations,
  SettingsProvider settings,
  BudgetProvider budgets,
  SavingsProvider savings,
});

Future<_World> _seed(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    return withClock(Clock.fixed(_fixedNow), () async {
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
      final budgets = BudgetProvider();
      await budgets.load();
      final savings = SavingsProvider();
      await savings.load();

      // The gallery reads the real wall-clock month, so its ledger rows use
      // today's month; the trips use the fixed month the list arranges by.
      final today = DateTime.now();
      await transactions.addTransaction(
        Income(
          id: 'pay',
          amount: 24000,
          category: 'salary',
          description: 'Monthly pay',
          date: DateTime(today.year, today.month, 1),
        ),
      );
      for (final row in [
        Expense(
          id: 'food',
          amount: 1720,
          category: ExpenseCategory.food,
          description: 'Market lunch',
          date: DateTime(today.year, today.month, 2, 12),
        ),
        Expense(
          id: 'travel',
          amount: 980,
          category: ExpenseCategory.travel,
          description: 'Bus and tea',
          date: DateTime(today.year, today.month, 5, 9),
        ),
        Expense(
          id: 'snacks',
          amount: 240,
          category: ExpenseCategory.food,
          description: 'Roadside snacks',
          date: DateTime(today.year, today.month, 7, 15),
        ),
      ]) {
        await transactions.addTransaction(row);
      }

      Journey trip({
        required String id,
        required String origin,
        required String destination,
        required DateTime start,
        DateTime? end,
        bool completed = false,
      }) => Journey(
        id: id,
        origin: origin,
        destination: destination,
        startTime: start,
        endTime: end,
        completed: completed,
      );

      final active = trip(
        id: 'trip-active',
        origin: 'Ostervale',
        destination: 'Brindlecombe',
        start: _fixedNow.subtract(const Duration(hours: 3)),
      );
      final upcoming = trip(
        id: 'trip-upcoming',
        origin: 'Brindlecombe',
        destination: 'Nella Ford',
        start: DateTime(2026, 12, 6, 7, 30),
        end: DateTime(2026, 12, 9, 18),
      );
      final longOvernight = trip(
        id: 'trip-long',
        origin: 'Ostervale',
        destination: 'Nella Ford',
        start: DateTime(2026, 11, 18, 7),
        end: DateTime(2026, 11, 19, 18),
        completed: true,
      );
      final stops = [...longOvernight.stops];
      for (var i = 0; i < 2; i++) {
        stops.insert(
          stops.length - 1,
          JourneyStop(
            journeyId: longOvernight.id,
            role: JourneyStopRole.waypoint,
            name: 'Stop ${i + 1}',
            order: i + 1,
          ),
        );
      }
      final withStops = longOvernight.copyWith(
        stops: [
          for (var i = 0; i < stops.length; i++) stops[i].copyWith(order: i),
        ],
      );
      for (final row in [active, upcoming, withStops]) {
        await journeys.addJourney(row);
      }
      await checklists.addChecklist(
        Checklist(
          id: 'pack-active',
          name: 'Brindlecombe weekend',
          description: '',
          items: [
            for (var i = 0; i < 9; i++)
              ChecklistItem(
                id: 'pack-active-$i',
                checklistId: 'pack-active',
                name: 'Packed thing ${i + 1}',
                isChecked: i < 3,
                createdAt: _fixedNow,
              ),
          ],
          journeyId: active.id,
          createdAt: _fixedNow,
          updatedAt: _fixedNow,
        ),
      );
      await transactions.loadTransactionsForMonth(today.year, today.month);

      return (
        transactions: transactions,
        journeys: journeys,
        checklists: checklists,
        locations: locations,
        settings: settings,
        budgets: budgets,
        savings: savings,
      );
    });
  }))!;
}

Widget _shell(_World world, Widget home, GlobalKey boundaryKey, double scale) {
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
        ChangeNotifierProvider<BudgetProvider>.value(value: world.budgets),
        ChangeNotifierProvider<SavingsProvider>.value(value: world.savings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: home,
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester, {int frames = 20}) async {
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
  WidgetTester tester,
  _World world,
  Widget home, {
  required Size size,
  required double scale,
}) async {
  usePhoneLayout(tester, size);
  final boundaryKey = GlobalKey();
  await withClock(Clock.fixed(_fixedNow), () async {
    await tester.pumpWidget(_shell(world, home, boundaryKey, scale));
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

  testWidgets('write the trips meta states', (tester) async {
    final world = await _seed(tester);
    for (final (name, scale) in [('trips-1x', 1.0), ('trips-1p6x', 1.6)]) {
      final key = await _pump(
        tester,
        world,
        const JourneysScreen(),
        size: const Size(412, 915),
        scale: scale,
      );
      await _capture(tester, key, name);
      expect(tester.takeException(), isNull);
    }
  }, skip: true);

  testWidgets('write the widgets gallery states', (tester) async {
    final world = await _seed(tester);
    for (final (name, scale) in [('gallery-1x', 1.0), ('gallery-1p6x', 1.6)]) {
      final key = await _pump(
        tester,
        world,
        const WidgetsScreen(),
        size: const Size(412, 1700),
        scale: scale,
      );
      await _capture(tester, key, name);
      expect(tester.takeException(), isNull);
    }
  }, skip: true);

  testWidgets('write the settings search states', (tester) async {
    final world = await _seed(tester);
    for (final (name, scale) in [
      ('settings-search-1x', 1.0),
      ('settings-search-1p6x', 1.6),
    ]) {
      final key = await _pump(
        tester,
        world,
        const SettingsScreen(),
        size: const Size(412, 915),
        scale: scale,
      );
      await tester.enterText(
        find.byKey(const ValueKey('settings-search')),
        'nudge voice',
      );
      await _settle(tester);
      await _capture(tester, key, name);
      expect(tester.takeException(), isNull);
    }
  }, skip: true);
}
