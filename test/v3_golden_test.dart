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
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// P6's first golden harness: three screens, three themes, one fixed world.
///
/// DETERMINISM comes from four things and nothing else:
///
/// 1. **A fixed clock.** `withClock` pins `clock.now()`, which is the seam the
///    three screens read for their month and day labels. The seeded records are
///    absolute dates in that same month, so the baseline does not move when the
///    wall clock does.
/// 2. **The bundled face.** Bricolage is loaded from `assets/fonts`, not the
///    test runner's Ahem placeholder: a golden of the wrong font protects
///    nothing.
/// 3. **No motion.** `disableAnimations` is on, so the balance prints, the
///    chips are at rest and the only pulsing dot would be static — a golden
///    never catches a transition mid-frame.
/// 4. **One viewport.** 412×915, the same logical size the layout tests use.
///
/// The records avoid the shapes that still read `DateTime.now()`: the running
/// trip's duration sentence, for one. The screen tests own those; a golden
/// cannot own them without a clock seam in the model.
///
/// Regenerate deliberately, never automatically:
///   flutter test --update-goldens test/v3_golden_test.dart
final DateTime _fixedNow = DateTime(2026, 5, 15, 18, 25);

const List<String> _themes = [
  'solitude_dark',
  'solitude_light',
  'generic_light',
  'generic_dark',
  'fieldbook_light',
  'fieldbook_dark',
];

ThemeData _theme(String name) => switch (name) {
  'generic_light' => AppTheme.lightFor(AppPalette.generic),
  'generic_dark' => AppTheme.darkFor(AppPalette.generic),
  'fieldbook_light' => AppTheme.lightFor(AppPalette.fieldbook),
  'fieldbook_dark' => AppTheme.darkFor(AppPalette.fieldbook),
  'solitude_light' => AppTheme.lightFor(AppPalette.solitude),
  _ => AppTheme.darkFor(AppPalette.solitude),
};

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    // Icons are a FONT. Without this every Icon paints a placeholder box, and
    // a golden of boxes says nothing about the screen.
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
    })
  >
  seed(WidgetTester tester) async {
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
          date: DateTime(2026, 5, 4, 19, 20),
        ),
      );
      await add(
        Expense(
          amount: 480,
          category: ExpenseCategory.travel,
          description: 'Bus to Pokhara',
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

      await trips.addJourney(
        Journey(
          id: 'golden-trip',
          origin: 'Kathmandu',
          destination: 'Pokhara',
          items: const ['Boots', 'Waterproof jacket'],
          startTime: DateTime(2026, 5, 1, 6, 44),
          endTime: DateTime(2026, 5, 3, 18, 25),
          completed: true,
          createdAt: DateTime(2026, 4, 28),
          updatedAt: DateTime(2026, 5, 3),
        ),
      );
      await trips.addJourney(
        Journey(
          id: 'golden-draft',
          origin: 'Kathmandu',
          destination: 'Sauraha',
          notes: 'Chitwan for the long weekend.',
          startTime: DateTime(2026, 5, 20, 7),
          isDraft: true,
          createdAt: DateTime(2026, 5, 10),
          updatedAt: DateTime(2026, 5, 12),
        ),
      );

      // The month the ledger browses is explicit, not "whichever month the
      // wall clock is in".
      await money.loadTransactionsForMonth(2026, 5);

      return (
        money: money,
        trips: trips,
        packs: packs,
        places: places,
        settings: settings,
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
      // The harness's whole motion story: nothing animates, so no frame is
      // captured mid-transition.
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: home,
    ),
  );

  Future<void> capture(
    WidgetTester tester, {
    required String screenName,
    required String themeName,
    required Widget Function() screen,
  }) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final data = await seed(tester);
    if (screenName == 'money') {
      // Receipt layouts follow the preference, not just ThemeData.
      await data.settings.setPalette(
        AppPalette.values.byName(themeName.split('_').first),
      );
    }
    await withClock(Clock.fixed(_fixedNow), () async {
      await tester.pumpWidget(
        shell(home: screen(), theme: _theme(themeName), data: data),
      );
      // Fixed pumps, not pumpAndSettle: with no motion the tree is settled after
      // one frame, and a fixed pump cannot hang on a future animation.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/${screenName}_$themeName.png'),
      );
    });
  }

  group('Money', () {
    for (final theme in _themes) {
      testWidgets(theme, (tester) async {
        await capture(
          tester,
          screenName: 'money',
          themeName: theme,
          screen: () => const TransactionsScreen(),
        );
      });
    }
  });

  group('Overview', () {
    for (final theme in _themes) {
      testWidgets(theme, (tester) async {
        await capture(
          tester,
          screenName: 'overview',
          themeName: theme,
          screen: () =>
              OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
        );
      });
    }
  });

  group('Trips', () {
    for (final theme in _themes) {
      testWidgets(theme, (tester) async {
        await capture(
          tester,
          screenName: 'trips',
          themeName: theme,
          screen: () => const JourneysScreen(),
        );
      });
    }
  });
}
