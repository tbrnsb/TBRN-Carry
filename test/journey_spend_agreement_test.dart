// A1: one definition of what a trip cost.
//
// The active card, the Trips row, the Overview card and the detail hero all
// read `TransactionProvider.tripSpendForJourney`, so a shared trip reports the
// trip total even when somebody else paid. "Your share" belongs to the trip
// summary; the row says `shared` and nothing about one person.

import 'package:flutter/material.dart';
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
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/amount_text.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

typedef _Providers = ({
  JourneyProvider journeys,
  TransactionProvider transactions,
  ChecklistProvider checklists,
  LocationProvider places,
  SettingsProvider settings,
});

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<_Providers> _providers(
  WidgetTester tester, {
  required List<Journey> journeys,
  required List<Transaction> transactions,
}) async {
  await tester.runAsync(() async {
    await StorageService().clear();
    for (final journey in journeys) {
      await StorageService().addJourney(journey);
    }
    for (final transaction in transactions) {
      await StorageService().addTransaction(transaction);
    }
  });

  final p = (await tester.runAsync(() async {
    final journeysP = JourneyProvider();
    final transactionsP = TransactionProvider();
    final checklists = ChecklistProvider();
    final places = LocationProvider();
    final settings = SettingsProvider();
    await journeysP.initialize();
    await transactionsP.initialize();
    await checklists.initialize();
    await places.initialize();
    await settings.load();
    return (
      journeys: journeysP,
      transactions: transactionsP,
      checklists: checklists,
      places: places,
      settings: settings,
    );
  }))!;

  addTearDown(p.journeys.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.places.dispose);
  return p;
}

Widget _app(_Providers p, Widget home) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<TransactionProvider>.value(value: p.transactions),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
    ChangeNotifierProvider<LocationProvider>.value(value: p.places),
    ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    home: home,
  ),
);

double _amount(WidgetTester tester, String key) {
  return tester.widget<AmountText>(find.byKey(ValueKey(key))).value;
}

Finder _rowFor(String journeyId) => find.ancestor(
  of: find.byKey(ValueKey('journey-spent-$journeyId')),
  matching: find.byType(InkWell),
);

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('a solo trip states one spend', () {
    testWidgets('card, row and hero agree before and after it completes', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2000));
      final start = DateTime.now().subtract(const Duration(hours: 2));
      final trip = Journey(
        id: 'solo',
        origin: 'Home',
        destination: 'Market',
        startTime: start,
      );
      final lunch = Expense(
        id: 'solo-lunch',
        amount: 250,
        category: ExpenseCategory.food,
        description: 'Lunch',
        journeyId: 'solo',
        date: start.add(const Duration(minutes: 30)),
      );
      final p = await _providers(
        tester,
        journeys: [trip],
        transactions: [lunch],
      );

      expect(p.transactions.tripSpendForJourney('solo'), closeTo(250, 0.001));

      // The card on Trips.
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);
      expect(_amount(tester, 'active-journey-spent'), closeTo(250, 0.001));

      // The same card on Overview, whose acceptance names it explicitly.
      await tester.pumpWidget(
        _app(p, OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {})),
      );
      await settleUi(tester);
      expect(_amount(tester, 'active-journey-spent'), closeTo(250, 0.001));

      // The hero on the detail page.
      await tester.pumpWidget(
        _app(
          p,
          JourneyDetailScreen(journey: p.journeys.getJourneyById('solo')!),
        ),
      );
      await settleUi(tester);
      expect(_amount(tester, 'journey-spent-amount'), closeTo(250, 0.001));

      // The row once the trip is history.
      await tester.runAsync(() => p.journeys.completeJourney('solo'));
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);
      expect(_amount(tester, 'journey-spent-solo'), closeTo(250, 0.001));
      expect(
        find.descendant(
          of: _rowFor('solo'),
          matching: find.textContaining('shared'),
        ),
        findsNothing,
      );
    });
  });

  group('a shared trip states the trip total, not one person\u2019s share', () {
    testWidgets('another person\u2019s payment still counts on card and hero', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2000));
      final start = DateTime.now().subtract(const Duration(hours: 2));
      final trip = Journey(
        id: 'shared',
        origin: 'Home',
        destination: 'Lake',
        startTime: start,
        localParticipantId: 'me',
        participants: [
          TripParticipant(
            id: 'me',
            name: 'You',
            createdAt: DateTime(2026, 1, 1),
          ),
          TripParticipant(
            id: 'raj',
            name: 'Raj',
            createdAt: DateTime(2026, 1, 1),
          ),
        ],
      );
      final boat = Expense(
        id: 'shared-boat',
        amount: 300,
        category: ExpenseCategory.travel,
        description: 'Boat',
        journeyId: 'shared',
        paidByParticipantId: 'raj',
        date: start.add(const Duration(minutes: 30)),
      );
      final p = await _providers(
        tester,
        journeys: [trip],
        transactions: [boat],
      );

      expect(p.transactions.tripSpendForJourney('shared'), closeTo(300, 0.001));

      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);
      expect(_amount(tester, 'active-journey-spent'), closeTo(300, 0.001));
      // One person's share is 150; the card must not print it.
      final card = find.byKey(const ValueKey('active-journey-hero'));
      expect(
        find.descendant(of: card, matching: find.text('Rs. 150.00')),
        findsNothing,
      );

      // Overview draws the same shared trip, and the same trip total.
      await tester.pumpWidget(
        _app(p, OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {})),
      );
      await settleUi(tester);
      expect(_amount(tester, 'active-journey-spent'), closeTo(300, 0.001));

      // The widget snapshot reads the same trip total.
      final snapshot = HomeWidgetSnapshotBuilder.build(
        transactions: p.transactions,
        journeys: p.journeys,
        checklists: p.checklists,
        settings: p.settings,
      );
      expect(snapshot.journey, isNotNull);
      expect(snapshot.journey!.spend, closeTo(300, 0.001));

      // The detail hero.
      await tester.pumpWidget(
        _app(
          p,
          JourneyDetailScreen(journey: p.journeys.getJourneyById('shared')!),
        ),
      );
      await settleUi(tester);
      expect(_amount(tester, 'journey-spent-amount'), closeTo(300, 0.001));

      // The row after completion, with `shared` in its meta.
      await tester.runAsync(() => p.journeys.completeJourney('shared'));
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);
      expect(_amount(tester, 'journey-spent-shared'), closeTo(300, 0.001));
      expect(
        find.descendant(
          of: _rowFor('shared'),
          matching: find.textContaining('shared'),
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'a trashed trip expense leaves display spend but not settlement',
      (tester) async {
        usePhoneLayout(tester, const Size(412, 2000));
        final start = DateTime.now().subtract(const Duration(days: 1));
        final trip = Journey(
          id: 'trash-trip',
          origin: 'Home',
          destination: 'Hill',
          startTime: start,
          endTime: start.add(const Duration(hours: 1)),
          completed: true,
        );
        final live = Expense(
          id: 'trash-live',
          amount: 200,
          category: ExpenseCategory.food,
          description: 'Lunch',
          journeyId: 'trash-trip',
          date: start.add(const Duration(minutes: 20)),
        );
        final trashed = Expense(
          id: 'trash-deleted',
          amount: 50,
          category: ExpenseCategory.travel,
          description: 'Taxi',
          journeyId: 'trash-trip',
          date: start.add(const Duration(minutes: 40)),
          deletedAt: start.add(const Duration(hours: 2)),
        );
        final p = await _providers(
          tester,
          journeys: [trip],
          transactions: [live, trashed],
        );

        // The display total is live-only.
        expect(
          p.transactions.tripSpendForJourney('trash-trip'),
          closeTo(200, 0.001),
        );

        // Settlement keeps counting the trashed row: the money was spent.
        final settlement = (await tester.runAsync(
          () => p.journeys.tripSettlement('trash-trip'),
        ))!;
        expect(settlement.tripTotal, closeTo(250, 0.001));

        // The hero follows the display total, not the settlement.
        await tester.pumpWidget(
          _app(
            p,
            JourneyDetailScreen(
              journey: p.journeys.getJourneyById('trash-trip')!,
            ),
          ),
        );
        await settleUi(tester);
        expect(_amount(tester, 'journey-spent-amount'), closeTo(200, 0.001));
      },
    );
  });
}
