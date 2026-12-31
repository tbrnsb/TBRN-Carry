// B6: a Travel expense's place picker is labelled `From:` and the free field
// stays `Where to?`. Other categories keep the plain `No place` chip and have
// no free destination field.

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

import 'transactions_hidden_save_test.dart' show settleUi, useTallPhone;
import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<(TransactionProvider, LocationProvider)> seed(
    WidgetTester tester,
  ) async {
    return (await tester.runAsync(() async {
      final transactions = TransactionProvider();
      await transactions.initialize();

      await StorageService().addLocation(
        Location(
          id: 'place-pokhara',
          name: 'Pokhara',
          latitude: 28.2096,
          longitude: 83.9856,
          description: 'Lakeside',
        ),
      );
      final locations = LocationProvider();
      await locations.initialize();
      return (transactions, locations);
    }))!;
  }

  Future<void> pumpSheet(
    WidgetTester tester, {
    required TransactionProvider transactions,
    required LocationProvider locations,
  }) async {
    final settings = (await tester.runAsync(() async {
      final s = SettingsProvider();
      await s.load();
      return s;
    }))!;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(
            value: transactions,
          ),
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => AddExpenseSheet.show(context),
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
  }

  testWidgets('Travel labels the place chip From: and keeps Where to?', (
    tester,
  ) async {
    useTallPhone(tester);
    final (transactions, locations) = await seed(tester);
    await pumpSheet(tester, transactions: transactions, locations: locations);

    TextField chipField(String category) => tester.widget<TextField>(
      find.descendant(
        of: find.byKey(ValueKey('expense-place-chip-$category')),
        matching: find.byType(TextField),
      ),
    );

    // Food is the first category: the place chip is there, with the plain
    // placeholder, and no travel destination field.
    final foodHint = chipField('food').decoration?.hintText;
    expect(foodHint, 'No place');
    expect(find.textContaining('From:'), findsNothing);
    expect(
      find.byKey(const ValueKey('travel-destination-field')),
      findsNothing,
    );

    // Travel asks both questions.
    await tester.tap(find.text('Travel'));
    await settleUi(tester);
    expect(chipField('travel').decoration?.hintText, 'From: No place');
    expect(
      find.byKey(const ValueKey('travel-destination-field')),
      findsOneWidget,
    );
    expect(find.text('Where to?'), findsOneWidget);

    // Choosing a place updates the chip itself, not only the menu.
    await tester.tap(find.text('From: No place').first);
    await settleUi(tester);
    await tester.tap(find.text('From: Pokhara').last);
    await settleUi(tester);
    expect(chipField('travel').controller?.text, 'From: Pokhara');
    expect(tester.takeException(), isNull);
  });
}
