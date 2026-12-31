// A3: a journey picker that can reach history without listing all of it.
//
// Add expense and Edit transaction offer Active, Upcoming and the 10 newest
// completed trips. Typing in the journey menu searches every completed trip
// under an `Older` heading, so the 11th is reachable. The shared ContextMenuRow
// grows the search only when the caller asks for it: the stop and place
// pickers must keep working with no field and no filtering.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/context_menu_chip.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

typedef _Providers = ({
  JourneyProvider journeys,
  TransactionProvider transactions,
  LocationProvider places,
  SettingsProvider settings,
});

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 12 completed trips, one active and one upcoming.
///
/// `Trip 12` is the newest completed, `Trip 01` the oldest, so Recent is
/// Trip 12 down to Trip 03 and the 11th is Trip 02.
List<Journey> _history() {
  final trips = <Journey>[];
  for (var i = 1; i <= 12; i++) {
    final start = DateTime(2026, 11, i, 9);
    trips.add(
      Journey(
        id: 'done-$i',
        origin: 'Home',
        destination: 'Trip ${i.toString().padLeft(2, '0')}',
        startTime: start,
        endTime: start.add(const Duration(hours: 1)),
        completed: true,
      ),
    );
  }
  trips.add(
    Journey(
      id: 'running',
      origin: 'Home',
      destination: 'Active',
      startTime: DateTime.now().subtract(const Duration(hours: 1)),
    ),
  );
  trips.add(
    Journey(
      id: 'future',
      origin: 'Home',
      destination: 'Future',
      startTime: DateTime.now().add(const Duration(days: 1)),
    ),
  );
  return trips;
}

Future<_Providers> _providers(WidgetTester tester, {Expense? existing}) async {
  await tester.runAsync(() async {
    await StorageService().clear();
    for (final journey in _history()) {
      await StorageService().addJourney(journey);
    }
    if (existing != null) {
      await StorageService().addTransaction(existing);
    }
  });

  final settings = (await tester.runAsync(() async {
    final s = SettingsProvider();
    await s.load();
    return s;
  }))!;

  final p = (await tester.runAsync(() async {
    final journeys = JourneyProvider();
    final transactions = TransactionProvider();
    final places = LocationProvider();
    await journeys.initialize();
    await transactions.initialize();
    await places.initialize();
    return (journeys: journeys, transactions: transactions, places: places);
  }))!;

  addTearDown(p.journeys.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.places.dispose);

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
        ChangeNotifierProvider<TransactionProvider>.value(
          value: p.transactions,
        ),
        ChangeNotifierProvider<LocationProvider>.value(value: p.places),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () =>
                    AddExpenseSheet.show(context, existing: existing),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await settleUi(tester);
  await tester.tap(find.text('open'));
  await settleUi(tester);

  return (
    journeys: p.journeys,
    transactions: p.transactions,
    places: p.places,
    settings: settings,
  );
}

Future<void> _openJourneyPicker(WidgetTester tester) async {
  final picker = find.byKey(const ValueKey('assign-journey-picker'));
  await tester.ensureVisible(picker);
  await tester.tap(picker);
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('the journey picker', () {
    testWidgets('offers the 10 newest completed trips, not the 11th', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2000));
      await _providers(tester);
      await _openJourneyPicker(tester);

      expect(find.text('Active'), findsOneWidget);
      expect(find.text('Upcoming'), findsOneWidget);
      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('Completed'), findsNothing);

      // Recent is the 10 newest by start time.
      for (var i = 12; i >= 3; i--) {
        expect(
          find.text('Home to Trip ${i.toString().padLeft(2, '0')}'),
          findsOneWidget,
          reason: 'Trip $i belongs in Recent',
        );
      }
      expect(find.text('Home to Trip 02'), findsNothing);
      expect(find.text('Home to Trip 01'), findsNothing);
      expect(find.text('Home to Active'), findsOneWidget);
      expect(find.text('Home to Future'), findsOneWidget);
    });

    testWidgets('search finds an older completed trip under Older', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2000));
      await _providers(tester);
      await _openJourneyPicker(tester);

      await tester.enterText(
        find.byKey(const ValueKey('context-menu-search')),
        'trip 02',
      );
      await settleUi(tester);

      expect(find.text('Older'), findsOneWidget);
      expect(find.text('Home to Trip 02'), findsOneWidget);

      // Selecting the older trip writes its title into the row label.
      await tester.tap(find.text('Home to Trip 02').hitTestable().last);
      await settleUi(tester);
      expect(find.text('Journey: Home to Trip 02'), findsOneWidget);
    });

    testWidgets('the edit sheet has the same Recent and search behaviour', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2000));
      final existing = Expense(
        id: 'edit-me',
        amount: 40,
        category: ExpenseCategory.food,
        description: 'Snack',
        date: DateTime(2026, 11, 20, 12),
      );
      await _providers(tester, existing: existing);
      await _openJourneyPicker(tester);

      expect(find.text('Recent'), findsOneWidget);
      expect(find.text('Home to Trip 02'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('context-menu-search')),
        'Trip 02',
      );
      await settleUi(tester);
      expect(find.text('Older'), findsOneWidget);

      await tester.tap(find.text('Home to Trip 02').hitTestable().last);
      await settleUi(tester);
      expect(find.text('Journey: Home to Trip 02'), findsOneWidget);
    });
  });

  group('a plain ContextMenuRow', () {
    testWidgets('has no search field and still opens and selects', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      String? chosen = '';
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: StatefulBuilder(
            builder: (context, setState) => Scaffold(
              body: Center(
                child: ContextMenuRow<String?>(
                  icon: Icons.place_rounded,
                  label: 'Pick a place',
                  value: chosen,
                  entries: const [
                    DropdownMenuEntry<String?>(value: 'a', label: 'Alpha'),
                    DropdownMenuEntry<String?>(value: 'b', label: 'Beta'),
                  ],
                  onChanged: (value) => setState(() => chosen = value),
                ),
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      await tester.tap(find.text('Pick a place'));
      await settleUi(tester);
      expect(find.byKey(const ValueKey('context-menu-search')), findsNothing);
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('Beta'), findsOneWidget);

      await tester.tap(find.text('Beta'));
      await settleUi(tester);
      expect(chosen, 'b');
      expect(find.text('Pick a place'), findsOneWidget);
    });
  });
}
