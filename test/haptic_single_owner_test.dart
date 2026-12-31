import 'package:flutter/material.dart';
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
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/screens/calendar_screen.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_replay_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/category_bar.dart';
import 'package:daily_companion/widgets/chart_pager.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart' show DayTotal;
import 'package:daily_companion/widgets/swipe_pages.dart';
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const _tap = 'HapticFeedbackType.lightImpact';
const _select = 'HapticFeedbackType.selectionClick';
const _error = 'HapticFeedbackType.errorNotification';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 16; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _SilentJourneyProvider extends JourneyProvider {
  @override
  Future<bool> saveDraft(Journey draft, {bool insertIfMissing = false}) async =>
      true;
}

class _MemorySavingsStore implements SavingsGoalStore {
  final Map<String, SavingsGoal> _goals = {};

  @override
  Future<List<SavingsGoal>> getAllSavingsGoals() async =>
      _goals.values.toList();

  @override
  Future<void> updateSavingsGoal(SavingsGoal goal) async {
    _goals[goal.id] = goal;
  }

  @override
  Future<void> deleteSavingsGoal(String id) async {
    _goals.remove(id);
  }
}

typedef _Providers = ({
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider locations,
  TransactionProvider transactions,
  SettingsProvider settings,
});

Future<_Providers> _providers(WidgetTester tester) async {
  final p = (await tester.runAsync(() async {
    final journeys = JourneyProvider();
    final checklists = ChecklistProvider();
    final locations = LocationProvider();
    final transactions = TransactionProvider();
    final settings = SettingsProvider();
    await journeys.initialize();
    await checklists.initialize();
    await locations.initialize();
    await transactions.initialize();
    await settings.load();
    return (
      journeys: journeys,
      checklists: checklists,
      locations: locations,
      transactions: transactions,
      settings: settings,
    );
  }))!;
  addTearDown(p.journeys.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.locations.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.settings.dispose);
  return p;
}

Widget _app(_Providers p, Widget home, {ThemeData? theme}) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
    ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
    ChangeNotifierProvider<TransactionProvider>.value(value: p.transactions),
    ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
    ChangeNotifierProvider(create: (_) => BudgetProvider()),
    ChangeNotifierProvider(create: (_) => SavingsProvider()),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: theme ?? AppTheme.light(),
    home: home,
  ),
);

Widget _addJourneyApp(JourneyProvider journeys, Journey draft) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: AddJourneyScreen(
        draft: draft,
        ensureNotificationPermission: () async => true,
      ),
    ),
  );
}

Widget _pagerHost(Widget child) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.dark(),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: AppSpacing.screenPadding,
      child: child,
    ),
  ),
);

CategoryBarSegment _segment(String name, double amount, int index) =>
    CategoryBarSegment(
      meta: CategoryMeta(
        id: 'haptic-$index',
        name: name,
        icon: Icons.shopping_basket_outlined,
        color: const Color(0xFF6B7F6B),
        popularity: 1,
      ),
      amount: amount,
    );

List<DayTotal> _days() => [
  for (var day = 1; day <= 30; day++)
    DayTotal(
      date: DateTime(2026, 11, day),
      income: day == 1 ? 18000 : 0,
      expenses: day == 4 ? 1250 : 0,
    ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> vibrates;

  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    AppHaptics.setEnabled(true);
    vibrates = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') vibrates.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    AppHaptics.setEnabled(true);
  });

  List<Object?> args() => [for (final call in vibrates) call.arguments];

  group('one owner per gesture', () {
    testWidgets('trips history card fires one light tap for the card', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _providers(tester);
      await tester.runAsync(() async {
        final start = DateTime.now().subtract(const Duration(days: 20));
        await p.journeys.addJourney(
          Journey(
            id: 'past',
            origin: 'Kathmandu',
            destination: 'Chitwan',
            startTime: start,
            endTime: start.add(const Duration(days: 2)),
            completed: true,
          ),
        );
      });

      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await _settle(tester);

      vibrates.clear();
      await tester.tap(find.text('Chitwan'));
      await _settle(tester);

      expect(find.byType(JourneyDetailScreen), findsOneWidget);
      expect(args(), [_tap]);
    });

    testWidgets(
      'add journey start segment fires one select, no-op re-tap none',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final journeys = _SilentJourneyProvider();
        addTearDown(journeys.dispose);
        final draft = (await tester.runAsync(() async {
          await journeys.loadJourneys();
          return journeys.createDraft(
            destination: 'Pokhara',
            origin: 'Kathmandu',
          );
        }))!;

        await tester.pumpWidget(_addJourneyApp(journeys, draft));
        await _settle(tester);

        vibrates.clear();
        await tester.tap(find.text('In 1 hour'));
        await _settle(tester);
        expect(args(), [_select]);

        vibrates.clear();
        await tester.tap(find.text('In 1 hour'));
        await _settle(tester);
        expect(vibrates, isEmpty);
      },
    );

    testWidgets('add journey reminder switch fires one selection click', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final start = DateTime.now().add(const Duration(hours: 2));
      final createdAt = start.subtract(const Duration(minutes: 1));
      final draft = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: start,
        createdAt: createdAt,
        updatedAt: createdAt,
        isDraft: true,
      );

      await tester.pumpWidget(_addJourneyApp(journeys, draft));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await _settle(tester);

      vibrates.clear();
      await tester.tap(find.byKey(const ValueKey('start-reminder-switch')));
      await _settle(tester);

      expect(
        tester
            .widget<AppSwitch>(
              find.byKey(const ValueKey('start-reminder-switch')),
            )
            .value,
        isTrue,
      );
      expect(args(), [_select]);
    });

    testWidgets('SwipePages dots and swipe each fire one select', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(
        _pagerHost(
          const SwipePages(
            labels: ['Spending', 'Income'],
            pages: [Text('SPEND'), Text('INCOME')],
          ),
        ),
      );
      await _settle(tester);

      vibrates.clear();
      await tester.tap(find.byKey(const ValueKey('swipe-dot-1')));
      await _settle(tester);
      expect(args(), [_select]);

      vibrates.clear();
      await tester.fling(
        find.byKey(const ValueKey('swipe-gesture-area')),
        const Offset(220, 0),
        900,
      );
      await _settle(tester);
      expect(args(), [_select]);
    });

    testWidgets('ChartPager dots and page swipe each fire one select', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(
        _pagerHost(
          const ChartPager(
            heights: [200, 200, 200, 200],
            pages: [Text('A'), Text('B'), Text('C'), Text('D')],
            labels: ['A', 'B', 'C', 'D'],
          ),
        ),
      );
      await _settle(tester);

      vibrates.clear();
      await tester.tap(find.byKey(const ValueKey('chart-dot-3')));
      await _settle(tester);
      expect(args(), [_select]);

      vibrates.clear();
      await tester.fling(find.byType(PageView), const Offset(300, 0), 1000);
      await _settle(tester);
      expect(args(), [_select]);
    });

    testWidgets('TransactionChartArea dot and outer tab each fire one select', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      TransactionChartArea.resetLastTab();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkFor(AppPalette.solitude),
          home: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: AppSpacing.screenPadding,
                child: TransactionChartArea(
                  expenseSegments: [_segment('Groceries', 2400, 0)],
                  incomeSegments: [_segment('Salary', 18000, 1)],
                  currencySymbol: 'Rs. ',
                  dailyTotals: _days(),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);

      vibrates.clear();
      await tester.tap(find.byKey(const ValueKey('chart-dot-1')));
      await _settle(tester);
      expect(args(), [_select]);

      vibrates.clear();
      await tester.tap(find.text('When it changed'));
      await _settle(tester);
      expect(args(), [_select]);
    });

    testWidgets('budgets category row fires one light tap for the row', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 1500));
      final p = await _providers(tester);
      await tester.pumpWidget(_app(p, const Scaffold(body: BudgetsScreen())));
      await _settle(tester);

      vibrates.clear();
      await tester.tap(
        find.byKey(ValueKey('budget-edit-cat:$allCategoriesKey:month')),
      );
      await _settle(tester);

      expect(find.byKey(const ValueKey('limit-editor-field')), findsOneWidget);
      expect(args(), [_tap]);
    });
  });

  group('buttons own their one tap', () {
    Future<_Providers> budgetProvidersWithJourney(WidgetTester tester) async {
      final p = await _providers(tester);
      await tester.runAsync(() async {
        await p.journeys.addJourney(
          Journey(
            id: 'trip-budget',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime.now(),
          ),
        );
      });
      return p;
    }

    testWidgets('journey budget Set limit and Edit limit fire one tap', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2400));
      final p = await budgetProvidersWithJourney(tester);
      final budgets = BudgetProvider();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
            ChangeNotifierProvider<ChecklistProvider>.value(
              value: p.checklists,
            ),
            ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: p.transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
            ChangeNotifierProvider<BudgetProvider>.value(value: budgets),
            ChangeNotifierProvider(create: (_) => SavingsProvider()),
          ],
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: BudgetsScreen()),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('budget-trips-toggle')));
      await _settle(tester);

      final storageKey = BudgetKey.forJourney(
        'trip-budget',
        BudgetPeriod.month,
      ).raw;

      final setLimit = find.byKey(ValueKey('budget-edit-$storageKey'));
      await tester.scrollUntilVisible(
        setLimit,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _settle(tester);
      vibrates.clear();
      await tester.tap(setLimit);
      await _settle(tester);
      expect(args(), [_tap]);
      await tester.tapAt(const Offset(8, 8));
      await _settle(tester);

      await tester.runAsync(
        () => budgets.setLimit(
          scope: 'trip-budget',
          label: 'trip-budget',
          amount: 1000,
        ),
      );
      await _settle(tester);
      final editLimit = find.byKey(ValueKey('budget-tune-$storageKey'));
      await tester.scrollUntilVisible(
        editLimit,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _settle(tester);
      vibrates.clear();
      await tester.tap(editLimit);
      await _settle(tester);
      expect(args(), [_tap]);
    });

    testWidgets('savings Set target and New target fire one tap', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 1800));
      final p = await _providers(tester);
      final savings = SavingsProvider(storage: _MemorySavingsStore());
      await savings.load();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
            ChangeNotifierProvider<ChecklistProvider>.value(
              value: p.checklists,
            ),
            ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: p.transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
            ChangeNotifierProvider(create: (_) => BudgetProvider()),
            ChangeNotifierProvider<SavingsProvider>.value(value: savings),
          ],
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(body: BudgetsScreen()),
          ),
        ),
      );
      await _settle(tester);

      vibrates.clear();
      await tester.tap(find.byKey(const ValueKey('savings-add')));
      await _settle(tester);
      expect(args(), [_tap]);
      await tester.tapAt(const Offset(8, 8));
      await _settle(tester);

      await tester.runAsync(
        () => savings.saveGoal(
          SavingsGoal(
            name: 'Rainy day',
            period: SavingsPeriod.month,
            targetAmount: 1000,
          ),
        ),
      );
      await _settle(tester);
      final another = find.byKey(const ValueKey('savings-add-another'));
      await tester.scrollUntilVisible(
        another,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await _settle(tester);
      vibrates.clear();
      await tester.tap(another);
      await _settle(tester);
      expect(args(), [_tap]);
    });

    testWidgets('calendar Open in Transactions fires one light tap', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final p = await _providers(tester);
      await tester.pumpWidget(
        _app(
          p,
          Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: TextButton(
                  key: const ValueKey('open-calendar-test'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const CalendarScreen(),
                    ),
                  ),
                  child: const Text('open calendar'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-calendar-test')));
      await _settle(tester);
      expect(find.byType(CalendarScreen), findsOneWidget);

      vibrates.clear();
      await tester.tap(
        find.byKey(const ValueKey('calendar-open-selected-day')),
      );
      await _settle(tester);

      expect(find.byType(CalendarScreen), findsNothing);
      expect(args(), [_tap]);
    });
  });

  group('failure announcements', () {
    testWidgets('replay with no connected movement announces and fires error', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final start = DateTime(2026, 12, 20, 9);
      final trip = Journey(
        id: 'no-move-trip',
        origin: 'Home',
        destination: 'Town',
        startTime: start,
        endTime: start.add(const Duration(minutes: 5)),
        completed: true,
      );
      final track = JourneyTrack(
        journeyId: trip.id,
        points: [TrackPoint(latitude: 20, longitude: 70, at: start)],
        updatedAt: start,
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => JourneyReplayScreen.open(context, trip, track),
                child: const Text('open replay'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      vibrates.clear();
      await tester.tap(find.text('open replay'));
      await tester.pump();

      expect(find.text('No connected GPS movement to replay.'), findsOneWidget);
      expect(args(), [_error]);
      final semantics = tester.widgetList<Semantics>(
        find.ancestor(
          of: find.text('No connected GPS movement to replay.'),
          matching: find.byType(Semantics),
        ),
      );
      expect(
        semantics.any(
          (node) => node.container && node.properties.liveRegion == true,
        ),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
