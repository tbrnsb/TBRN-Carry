// Run explicitly with flutter test --no-pub test/capture_refresh.dart.
// Renders actual screens using a temporary Hive database and invented data.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/money_plan.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/models/payment_purpose.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/money_plan_screen.dart';
import 'package:daily_companion/screens/journeys/journey_summary_sheet.dart';
import 'package:daily_companion/screens/locations/add_location_screen.dart';
import 'package:daily_companion/screens/locations/place_timeline_screen.dart';
import 'package:daily_companion/screens/overview/daily_check_in_share.dart';
import 'package:daily_companion/screens/map/map_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/settings/island_studio.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/place_timeline.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
    for (final font in [
      ('Bricolage', 'assets/fonts/BricolageGrotesque.ttf'),
      ('Doto', 'assets/fonts/Doto.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(font.$1)..addFont(rootBundle.load(font.$2))).load();
    }
    final mono = Platform.environment['COMPANION_MONO'];
    if (mono != null) {
      await (FontLoader('monospace')..addFont(
            File(mono)
                .readAsBytes()
                .then((bytes) => ByteData.sublistView(bytes)),
          ))
          .load();
    }
  });
  final directory = Directory(
    Platform.environment['COMPANION_SHOTS'] ?? 'build/refresh',
  );
  Future<void> saveFrame(WidgetTester t, GlobalKey key, String name) async {
    await t.runAsync(() async {
      final frame =
          await (key.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary)
              .toImage(pixelRatio: 2);
      try {
        final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
        await File('${directory.path}/$name.png')
            .writeAsBytes(Uint8List.sublistView(bytes!));
      } finally {
        frame.dispose();
      }
    });
  }

  testWidgets('Inspect the release screens with a populated ledger', (t) async {
    final settings = SettingsProvider(),
        ledger = TransactionProvider(),
        locations = LocationProvider(),
        budgets = BudgetProvider();
    final trips = JourneyProvider(),
        tracks = JourneyTrackProvider(),
        packs = ChecklistProvider(),
        savings = SavingsProvider();
    final timeline = PlaceTimeline(locations);
    final now = DateTime.now();
    await t.runAsync(() async {
      directory.createSync(recursive: true);
      await settings.load();
      await ledger.initialize();
      await locations.initialize();
      for (final (name, icon, pattern, colour, lat, lng) in [
        ('Kupondole', 'home', 'orbit', '#165A50', 27.686, 85.316),
        ('Courtyard café', 'cafe', 'street', '#843C47', 27.679, 85.321),
        ('Mangal Bazaar', 'market', 'folds', '#EDCA78', 27.673, 85.325),
        ('Library', 'school', 'canopy', '#29446B', 27.681, 85.329),
      ]) {
        await locations.addLocation(
          Location(
            id: icon,
            name: name,
            icon: icon,
            artwork: pattern,
            color: colour,
            latitude: lat,
            longitude: lng,
            description: '',
          ),
        );
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(PlaceTimeline.historyKey, [
        for (final (id, hour, minutes) in [
          ('market', 10, 19),
          ('cafe', 9, 23),
          ('home', 8, 14),
        ])
          jsonEncode([
            id,
            DateTime(2026, 12, 20, hour).millisecondsSinceEpoch,
            DateTime(2026, 12, 20, hour, minutes).millisecondsSinceEpoch,
          ]),
      ]);
      await timeline.initialize();
      await budgets.load();
      await trips.initialize();
      await packs.initialize();
      expect(
        await ledger.addTransaction(
          Income(
            amount: 80000,
            description: 'Salary',
            category: 'salary',
            date: now,
            purpose: IncomePurpose.savings,
            savedMinor: 1000000,
          ),
        ),
        isTrue,
      );
      final kitchen = (await ledger.createTransactionCategory(
        const CustomCategory(
          name: 'Kitchen',
          iconKey: 'restaurant',
          colorValue: 0xffa66026,
        ),
      ))!;
      final s = ledger.money(at: now);
      await ledger.editPlan(s, (plan) {
        plan.showDaily = true;
        plan.groups['home'] = 'Home';
        plan.changeGroup('home', s.window.start, 1200000);
        plan.fundCategory(kitchen.id, 'home', s.window.start, 500000);
      }, now: now);
      expect(
        await ledger.addTransaction(
          Expense(
            amount: 500,
            description: 'Rice and spices',
            category: ExpenseCategory.other,
            customCategoryId: kitchen.id,
            customCategoryName: 'Kitchen',
            date: now,
          ),
        ),
        isTrue,
      );
      final after = ledger.money(at: now);
      expect(after.everyday, 6950000);
      expect(after.free, 5800000);
      expect(after.categories[kitchen.id]!.left, 450000);
    });
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 2;
    final key = GlobalKey();
    Future<void> settle() async {
      for (var i = 0; i < 9; i++) {
        await t.pump(const Duration(milliseconds: 110));
      }
      expect(t.takeException(), isNull);
    }

    Future<void> open(
      Widget screen, {
      bool dark = false,
      double scale = 1,
      double width = 390,
    }) async {
      t.view.physicalSize = Size(width * 2, 1688);
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: settings),
              ChangeNotifierProvider.value(value: ledger),
              ChangeNotifierProvider.value(value: locations),
              ChangeNotifierProvider.value(value: timeline),
              ChangeNotifierProvider.value(value: trips),
              ChangeNotifierProvider.value(value: tracks),
              ChangeNotifierProvider.value(value: budgets),
              ChangeNotifierProvider.value(value: packs),
              ChangeNotifierProvider.value(value: savings),
            ],
            child: MaterialApp(
              key: UniqueKey(),
              debugShowCheckedModeBanner: false,
              theme: dark
                  ? AppTheme.darkFor(settings.palette)
                  : AppTheme.lightFor(settings.palette),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(scale),
                ),
                child: child!,
              ),
              home: screen,
            ),
          ),
        ),
      );
      await settle();
    }

    Future<void> shot(String name) async {
      await settle();
      await saveFrame(t, key, name);
    }

    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await settle();
      await t.tap(f);
      await settle();
    }

    await open(const MoneyPlanScreen());
    await shot('01-spending');
    await tap(find.text('Add category to Home'));
    await shot('01-picker');
    Navigator.pop(t.element(find.text('Add a custom category')));
    await settle();
    await tap(find.text('Kitchen'));
    await shot('01-kitchen');
    await tap(find.text('View purchases'));
    expect(find.textContaining('Rice and spices ·'), findsOneWidget);
    await shot('01-purchases');
    await open(
      Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => AddExpenseSheet.show(context),
              child: const Text('Expense'),
            ),
          ),
        ),
      ),
    );
    await tap(find.text('Expense'));
    expect(find.text('From Money plan'), findsOneWidget);
    await tap(find.text('Kitchen').first);
    FocusManager.instance.primaryFocus?.unfocus();
    await shot('01-add-expense');
    await open(const MoneyPlanScreen());
    await tap(find.byKey(const ValueKey('plan-breakdown')));
    await shot('02-balance');
    await open(const MoneyPlanScreen(tab: 1));
    await shot('03-savings');
    await open(const MoneyPlanScreen(), dark: true, width: 360, scale: 1.4);
    await shot('04-dark-large-type');
    await open(const MoneyPlanScreen());
    await tap(find.text('Add group'));
    await tap(find.text('Home').last);
    await t.enterText(find.byKey(const ValueKey('group-amount')), '9000');
    await settle();
    await tap(find.text('Change split'));
    await t.enterText(find.byKey(const ValueKey('split-food')), '2450.75');
    t.testTextInput.hide();
    FocusManager.instance.primaryFocus?.unfocus();
    await shot('05-split');
    await open(const IslandStudio());
    await shot('06-scenery');
    for (final scene in ['mountains-cycle', 'valley', 'harbour', 'mill']) {
      await open(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                for (final hour in [9, 21])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: OverviewMonthCard(
                      today: DateTime(2026, 12, 29, hour, 48),
                      income: 80000,
                      expenses: 500,
                      net: 69500,
                      also: '',
                      currency: 'Rs.',
                      onCalendar: () {},
                      checkIn: const SizedBox.shrink(),
                      occasion: null,
                      scenery: scene,
                      afterSavings: true,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await shot('07-$scene');
    }
    await open(
      const Scaffold(
        body: DailyCheckInShare(
          summary: (totalDays: 41, bestStreak: 18, milestone: 7),
        ),
      ),
    );
    await shot('08-streak');
    final start = DateTime(2026, 12, 20, 8);
    final end = start.add(const Duration(hours: 1, minutes: 24));
    final route = Journey(
      customTitle: 'A morning in Patan',
      origin: 'Kupondole',
      destination: 'Mangal Bazaar',
      startTime: start,
      endTime: end,
      completed: true,
    );
    final trip = route.copyWith(
      stops: [
        route.stops.first.copyWith(arrivedAt: start),
        JourneyStop(
          journeyId: route.id,
          role: JourneyStopRole.waypoint,
          name: 'Courtyard café',
          arrivedAt: start.add(const Duration(minutes: 24)),
          departedAt: start.add(const Duration(minutes: 47)),
          order: 1,
        ),
        route.stops.last.copyWith(order: 2, arrivedAt: end),
      ],
    );
    const coords = [
      (0, 0),
      (3, 1),
      (5, 3),
      (8, 4),
      (11, 3),
      (16, 2),
      (17, 3),
      (19, 4),
      (21, 8),
      (27, 8),
      (27, 13),
      (30, 16),
      (34, 15),
      (36, 14),
      (36, 12),
      (44, 13),
      (48, 17),
      (52, 14),
      (57, 14),
      (57, 19),
      (61, 22),
    ];
    final track = JourneyTrack(
      journeyId: route.id,
      points: [
        for (final (i, v) in coords.indexed)
          TrackPoint(
            latitude: 27.683 - v.$2 * .00045,
            longitude: 85.312 + v.$1 * .00023,
            at: start.add(
              Duration(minutes: i == coords.length - 1 ? 84 : 4 * i),
            ),
          ),
      ],
      updatedAt: end,
    );
    await open(
      Scaffold(
        body: Builder(
          builder: (c) => TextButton(
            onPressed: () =>
                showJourneySummarySheet(c, journey: trip, track: track),
            child: const Text('Share'),
          ),
        ),
      ),
    );
    await tap(find.text('Share'));
    await tap(find.text('Include journey name'));
    await tap(find.text('Show full route'));
    await tap(find.text('Show stop names'));
    await tap(find.text('Journey book'));
    await shot('09-journey-book');
    final page = find.byKey(const ValueKey('journey-summary-image'));
    await t.runAsync(() async {
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: page, matching: find.byType(RepaintBoundary)).first,
      );
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('${directory.path}/09-export.png')
            .writeAsBytes(Uint8List.sublistView(data!));
      } finally {
        image.dispose();
      }
    });
    await tap(find.text('Road').first);
    await shot('10-journey-road');
    await open(const PlaceTimelineScreen());
    await shot('11-timeline');
    await open(
      const AddLocationScreen(
        initialName: 'Courtyard café',
        initialLatitude: 27.67,
        initialLongitude: 85.32,
      ),
    );
    final card = find.byKey(const ValueKey('place-card-choose'));
    await t.scrollUntilVisible(
      card,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(t.element(card), alignment: .54);
    await shot('12-add-place');
    await tap(card);
    await tap(find.text('Distance rings'));
    await shot('13-customise-place');
    await tap(find.text('Save design'));
    expect(find.text('Distance rings'), findsOneWidget);
    expect(locations.locations.length, 4);
    await open(const SettingsScreen());
    await shot('14-settings');
    await tap(find.byKey(const ValueKey('settings-appearance-ticket')));
    final selector = find.byKey(const ValueKey('receipt-style'));
    await t.scrollUntilVisible(
      selector,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(t.element(selector), alignment: .5);
    await shot('receipt-option');
    await t.tap(find.text('Classic').first);
    await settle();
    expect(settings.matchReceipt, isFalse);
    await shot('receipt-option-classic');
    await t.tap(find.text('Match theme').first);
    await settle();
    expect(settings.matchReceipt, isTrue);
    await t.runAsync(() => settings.setPalette(AppPalette.fieldbook));
    await open(const TransactionsScreen());
    await shot('15-receipt');
    await open(const MapScreen());
    for (var i = 0; i < 16; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const ValueKey('map-stop-marker-0')), findsNothing);
    await shot('16-places-map');
    await t.runAsync(() => settings.setPalette(AppPalette.generic));
    await open(const PurchasePlanner());
    await t.enterText(find.byType(TextField).first, 'Headphones');
    await t.enterText(find.byType(TextField).last, '4500');
    FocusManager.instance.primaryFocus?.unfocus();
    await shot('purchase');
    await open(OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}));
    await shot('today');
    await open(
      OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
      dark: true,
      width: 360,
      scale: 1.4,
    );
    await Scrollable.ensureVisible(
      t.element(find.text('Safe to spend today')),
      alignment: .52,
    );
    await shot('today-large');
    await open(
      OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
      width: 411,
    );
    await shot('today-cmf-width');
    await t.runAsync(() => settings.setMatchReceipt(true));
    for (final palette in AppPalette.values) {
      await t.runAsync(() => settings.setPalette(palette));
      for (final dark in [false, true]) {
        await open(const TransactionsScreen(), dark: dark);
        await shot('paper-${palette.name}-${dark ? "dark" : "light"}');
        if (dark &&
            (palette == AppPalette.tokyonight ||
                palette == AppPalette.catppuccin)) {
          await open(
            const TransactionsScreen(),
            width: 320,
            scale: 1.5,
            dark: true,
          );
          await shot('narrow-${palette.name}');
        }
      }
    }

    await t.runAsync(() => settings.setPalette(AppPalette.generic));
    await t.runAsync(() => settings.setMatchReceipt(false));
    for (final dark in [false, true]) {
      await open(const TransactionsScreen(), dark: dark);
      await shot('paper-classic-${dark ? "dark" : "light"}');
    }
    await t.runAsync(() => settings.setMatchReceipt(true));
    // Show regrouping without removing the existing budget or posting another payment.
    await t.runAsync(() async {
      final s = ledger.money();
      final kitchen = s.categories.keys.single;
      await ledger.editPlan(s, (p) {
        p.groups[MoneyPlan.standaloneGroup] = 'Ungrouped';
        p.reorder(kitchen, MoneyPlan.standaloneGroup, 0);
        p.fundCategory(
          'travel',
          MoneyPlan.standaloneGroup,
          s.window.start,
          200000,
        );
      });
    });
    await open(const MoneyPlanScreen());
    await shot('no-group');
    await tap(find.text('Group categories'));
    await tap(find.text('Kitchen').last);
    await tap(find.text('Travel').last);
    await shot('combine');
    await t.pumpWidget(const SizedBox.shrink());
    for (final provider in [
      timeline,
      settings,
      ledger,
      locations,
      trips,
      tracks,
      budgets,
      packs,
      savings,
    ]) {
      provider.dispose();
    }
  });
  testWidgets('Check a Kitchen purchase against rent', (t) async {
    final ledger = TransactionProvider();
    final storage = StorageService();
    late ScheduleProvider bills;
    await t.runAsync(() async {
      directory.createSync(recursive: true);
      await storage.clear(); // Temporary Hive database from initTestStorage.
      await ledger.initialize();
      bills = ScheduleProvider(storage);
      final now = DateTime.now();
      await bills.add(
        Schedule(
          name: 'Rent',
          first: dayOnly(now),
          minor: 200000,
          currency: Currency.rs,
          categoryId: 'housing',
        ),
      );
      await ledger.addTransaction(
        Income(amount: 6200, description: 'Pay', category: 'salary'),
      );
      await ledger.addCustomCategory('Kitchen');
      final id = CategoryRegistry.customByName('Kitchen')!.id;
      final s = ledger.money();
      await ledger.editPlan(s, (p) {
        p.groups[MoneyPlan.standaloneGroup] = 'Ungrouped';
        p.fundCategory(id, MoneyPlan.standaloneGroup, s.window.start, 500000);
      });
    });
    addTearDown(ledger.dispose);
    addTearDown(bills.dispose);
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 2;
    t.view.physicalSize = const Size(780, 1688);
    final key = GlobalKey();
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: ledger),
            ChangeNotifierProvider.value(value: bills),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightFor(AppPalette.generic),
            home: const PurchasePlanner(),
          ),
        ),
      ),
    );
    await t.enterText(find.byType(TextField).first, 'Rice and dal');
    await t.enterText(find.byType(TextField).last, '500');
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Kitchen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kitchen'));
    await t.pumpAndSettle();
    final scroll = t.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(0);
    await t.pumpAndSettle();
    expect(find.textContaining('3,700.00 safe after bills'), findsOneWidget);
    await saveFrame(t, key, 'kitchen-after-bills');
    expect(t.takeException(), isNull);
  });
}
