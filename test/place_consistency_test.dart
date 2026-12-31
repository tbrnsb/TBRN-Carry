import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// ONE RULE FOR A PLACE.
///
/// A place's counts and a transaction's own Place row are two views of the same
/// fact, and they must agree: a transaction counted under a place is a
/// transaction whose detail names that place, and nothing else is.
///
/// The matching rule is `Transaction.locationId` on both sides — the place's
/// `transactionsAtLocation(place.id)` compares it directly, and the detail
/// resolves the same id through `LocationProvider`. Coordinates alone never put
/// a row in a place, so they must never make the detail claim one either. These
/// tests pin both directions, because the reported fault was a row counted by a
/// place whose detail showed no Place row.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Location place() => Location(
    id: 'dil-kush',
    name: 'Momo House',
    latitude: 27.6900,
    longitude: 85.3400,
    description: 'A place',
  );

  /// The expense the field report called "PlaceTest".
  ///
  /// [locationId] is the ONLY thing that puts it at a place; the coordinates are
  /// the same in both tests, so a difference in outcome can only come from the
  /// id.
  Expense placeTest({String? locationId}) => Expense(
    amount: 5,
    category: ExpenseCategory.other,
    description: 'PlaceTest',
    locationId: locationId,
    latitude: 27.6900,
    longitude: 85.3400,
    locationCapturedAt: DateTime(2026, 11, 29, 23, 47),
    date: DateTime.now(),
  );

  Future<
    ({
      TransactionProvider transactions,
      LocationProvider locations,
      SettingsProvider settings,
    })
  >
  pumpDetail(WidgetTester tester, Expense expense) async {
    final transactions = (await tester.runAsync(() async {
      await StorageService().addLocation(place());
      final p = TransactionProvider();
      await p.initialize();
      await p.addTransaction(expense);
      return p;
    }))!;

    final locations = (await tester.runAsync(() async {
      final l = LocationProvider();
      await l.initialize();
      return l;
    }))!;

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
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: ExpenseDetailScreen(expense: expense),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    return (
      transactions: transactions,
      locations: locations,
      settings: settings,
    );
  }

  testWidgets(
    'a transaction counted by a place names that place in its detail',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final expense = placeTest(locationId: 'dil-kush');

      final pump = await pumpDetail(tester, expense);

      // The place's own answer: this row is at the place, by id.
      final counted = pump.transactions.transactionsAtLocation('dil-kush');
      expect(counted, hasLength(1));
      expect(counted.single.id, expense.id);
      expect(counted.single.locationId, expense.locationId);

      // The transaction's answer: the same id, so the same place, without
      // revealing the empty rows first.
      expect(
        find.byKey(const ValueKey('transaction-row-place')),
        findsOneWidget,
      );
      expect(find.text('Place'), findsOneWidget);
      expect(find.text('Momo House'), findsOneWidget);
      expect(find.text('Unassigned'), findsNothing);

      // The row is a tap target, not a label: tapping it opens the place control.
      await tester.tap(find.text('Place'));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Momo House'), findsNWidgets(2));
      expect(find.text('Unassigned'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('coordinates alone do not put a row in a place, so the detail '
      'does not claim one', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    // Same position, inside the place's radius, but no named place.
    final expense = placeTest();

    final pump = await pumpDetail(tester, expense);

    // The place counts by id, never by proximity, so this row is not there.
    expect(pump.transactions.transactionsAtLocation('dil-kush'), isEmpty);

    // At rest the Place row is hidden with the other empty rows...
    expect(find.text('Place'), findsNothing);
    expect(find.text('Momo House'), findsNothing);

    // ...and revealing it says Unassigned, never the place whose radius happens
    // to contain the coordinates.
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Place'), findsOneWidget);
    final placeRow = find.byKey(const ValueKey('transaction-row-place'));
    expect(
      find.descendant(of: placeRow, matching: find.text('Unassigned')),
      findsOneWidget,
    );
    expect(find.text('Momo House'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
