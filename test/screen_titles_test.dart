import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// The five tabs are Transactions, Trips, Overview, Pack, Places. The screen behind
/// each tab has to say the same word as the tab, or the app reads as two
/// products sharing one shell.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<Widget> app(WidgetTester tester, Widget home) async {
    final ready = await tester.runAsync(() async {
      final transactions = TransactionProvider();
      await transactions.initialize();
      final journeys = JourneyProvider();
      await journeys.initialize();
      final locations = LocationProvider();
      await locations.initialize();
      final checklists = ChecklistProvider();
      await checklists.initialize();
      final settings = SettingsProvider();
      await settings.load();
      return (
        transactions: transactions,
        journeys: journeys,
        locations: locations,
        checklists: checklists,
        settings: settings,
      );
    });

    return MultiProvider(
      providers: [
        ChangeNotifierProvider<TransactionProvider>.value(
          value: ready!.transactions,
        ),
        ChangeNotifierProvider<JourneyProvider>.value(value: ready.journeys),
        ChangeNotifierProvider<LocationProvider>.value(value: ready.locations),
        ChangeNotifierProvider<ChecklistProvider>.value(
          value: ready.checklists,
        ),
        ChangeNotifierProvider<SettingsProvider>.value(value: ready.settings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: home,
      ),
    );
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('each tab screen carries its tab name', (tester) async {
    for (final (:screen, :title) in <({Widget screen, String title})>[
      (screen: const TransactionsScreen(), title: 'Transactions'),
      (screen: const JourneysScreen(), title: 'Trips'),
      (
        screen: OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
        title: 'Overview',
      ),
      (screen: const ChecklistsScreen(), title: 'Pack'),
      (screen: const LocationsScreen(), title: 'Places'),
    ]) {
      await tester.pumpWidget(await app(tester, screen));
      await settle(tester);

      expect(
        find.descendant(of: find.byType(AppBar), matching: find.text(title)),
        findsOneWidget,
        reason: '$screen should be titled $title',
      );
    }
  });

  testWidgets('the empty pack screen offers New pack, not Add checklist', (
    tester,
  ) async {
    await tester.pumpWidget(await app(tester, const ChecklistsScreen()));
    await settle(tester);

    expect(find.text('New pack'), findsOneWidget);
    expect(find.text('Add checklist'), findsNothing);
  });

  testWidgets('the in-app manual keeps its title', (tester) async {
    await tester.pumpWidget(await app(tester, const HelpScreen()));
    await settle(tester);

    expect(find.text('How this works'), findsOneWidget);
  });

  testWidgets('the pack form opens as New pack, in pack words', (tester) async {
    await tester.pumpWidget(await app(tester, const AddChecklistScreen()));
    await settle(tester);

    expect(
      find.descendant(
        of: find.byType(AddChecklistScreen),
        matching: find.text('New pack'),
      ),
      findsOneWidget,
      reason: 'the tab says Pack; the form it opens says pack too',
    );
  });
}
