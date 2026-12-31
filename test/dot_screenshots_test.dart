import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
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
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

final DateTime _now = DateTime(2026, 5, 15, 18, 25);

void main() {
  setUpAll(() async {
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
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<
    ({
      TransactionProvider money,
      JourneyProvider trips,
      ChecklistProvider packs,
      LocationProvider places,
      SettingsProvider settings,
      Journey trip,
    })
  >
  seed(WidgetTester tester, {required ThemeVariant variant}) async {
    return (await tester.runAsync(() async {
      final money = TransactionProvider();
      await money.initialize();
      final trips = JourneyProvider();
      await trips.initialize();
      final packs = ChecklistProvider();
      await packs.initialize();
      final places = LocationProvider();
      await places.initialize();
      final settings = SettingsProvider();
      await settings.load();
      await settings.setPalette(AppPalette.dot);
      await settings.setVariant(variant);

      Future<void> add(Transaction t) => money.addTransaction(t);

      await add(
        Income(
          amount: 85000,
          category: 'salary',
          description: 'Salary',
          date: DateTime(2026, 5, 1),
        ),
      );
      await add(
        Expense(
          amount: 1250.50,
          category: ExpenseCategory.food,
          description: 'Lakeside dinner',
          journeyId: 'dot-trip',
          date: DateTime(2026, 5, 4, 19, 20),
        ),
      );
      await add(
        Expense(
          amount: 480,
          category: ExpenseCategory.travel,
          description: 'Bus to Pokhara',
          journeyId: 'dot-trip',
          date: DateTime(2026, 5, 12, 6, 40),
          destinationLabel: 'Pokhara',
        ),
      );
      await add(
        Expense(
          amount: 2300,
          category: ExpenseCategory.shopping,
          description: 'Weekly groceries',
          date: DateTime(2026, 5, 12, 17, 5),
        ),
      );
      await add(
        Expense(
          amount: 320,
          category: ExpenseCategory.food,
          description: 'Momos',
          date: DateTime(2026, 5, 3, 12, 15),
        ),
      );

      final trip = Journey(
        id: 'dot-trip',
        origin: 'Home',
        destination: 'Pokhara',
        items: const ['Boots', 'Waterproof jacket'],
        startTime: DateTime(2026, 5, 1, 6, 44),
        endTime: DateTime(2026, 5, 12, 18, 25),
        completed: true,
        createdAt: DateTime(2026, 4, 28),
        updatedAt: DateTime(2026, 5, 3),
      );
      await trips.addJourney(trip);
      await trips.addJourney(
        Journey(
          id: 'dot-completed',
          origin: 'Home',
          destination: 'Sauraha',
          startTime: DateTime(2026, 4, 10, 8),
          endTime: DateTime(2026, 4, 12, 17),
          completed: true,
          createdAt: DateTime(2026, 4, 1),
          updatedAt: DateTime(2026, 4, 12),
        ),
      );

      final pack = Checklist(
        id: 'dot-pack',
        name: 'Pack for Pokhara',
        description: 'The route pack.',
        journeyId: trip.id,
        items: [
          ChecklistItem(
            id: 'dot-pack-boots',
            checklistId: 'dot-pack',
            name: 'Boots',
            isChecked: true,
          ),
          ChecklistItem(
            id: 'dot-pack-jacket',
            checklistId: 'dot-pack',
            name: 'Waterproof jacket',
          ),
        ],
      );
      await packs.addChecklist(pack);

      await money.loadTransactionsForMonth(2026, 5);

      return (
        money: money,
        trips: trips,
        packs: packs,
        places: places,
        settings: settings,
        trip: trip,
      );
    }))!;
  }

  Widget shell({
    required Widget home,
    required ThemeData theme,
    required ({
      TransactionProvider money,
      JourneyProvider trips,
      ChecklistProvider packs,
      LocationProvider places,
      SettingsProvider settings,
      Journey trip,
    })
    data,
  }) => MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: data.money),
      ChangeNotifierProvider<JourneyProvider>.value(value: data.trips),
      ChangeNotifierProvider<ChecklistProvider>.value(value: data.packs),
      ChangeNotifierProvider<LocationProvider>.value(value: data.places),
      ChangeNotifierProvider<SettingsProvider>.value(value: data.settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: home,
    ),
  );

  Future<void> capture(
    WidgetTester tester, {
    required String name,
    required ThemeVariant variant,
    required double scale,
    required Widget Function(
      ({
        TransactionProvider money,
        JourneyProvider trips,
        ChecklistProvider packs,
        LocationProvider places,
        SettingsProvider settings,
        Journey trip,
      })
      data,
    )
    screen,
  }) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final data = await seed(tester, variant: variant);
    final theme = variant == ThemeVariant.dark
        ? AppTheme.darkFor(AppPalette.dot)
        : AppTheme.lightFor(AppPalette.dot);
    await withClock(Clock.fixed(_now), () async {
      await tester.pumpWidget(
        shell(home: screen(data), theme: theme, data: data),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expectNoOverflow(tester);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'goldens/dot/${name}_${variant.name}_${scale == 1 ? '1x' : '1.6x'}.png',
        ),
      );
    });
  }

  for (final variant in [ThemeVariant.dark, ThemeVariant.light]) {
    for (final scale in [1.0, 1.6]) {
      testWidgets('transactions ${variant.name} at $scale', (tester) async {
        await capture(
          tester,
          name: 'transactions',
          variant: variant,
          scale: scale,
          screen: (_) => const TransactionsScreen(),
        );
      });

      testWidgets('trips ${variant.name} at $scale', (tester) async {
        await capture(
          tester,
          name: 'trips',
          variant: variant,
          scale: scale,
          screen: (_) => const JourneysScreen(),
        );
      });

      testWidgets('journey detail ${variant.name} at $scale', (tester) async {
        await capture(
          tester,
          name: 'journey-detail',
          variant: variant,
          scale: scale,
          screen: (data) => JourneyDetailScreen(journey: data.trip),
        );
      });
    }
  }
}
