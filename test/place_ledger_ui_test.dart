import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

/// A quiet tile source for the map the arrow opens: no socket in a test.
class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(TileProvider.transparentImage);
}

/// Places without storage or GPS: the list only needs the records themselves.
class _FixedLocations extends LocationProvider {
  _FixedLocations(this.places);

  final List<Location> places;

  @override
  List<Location> get locations => places;

  @override
  Future<void> fastRefresh() async {}

  @override
  Future<void> startWatchingPosition() async {}

  @override
  Future<void> stopWatchingPosition() async {}

  /// Replaces one place's record and tells the screen, the way an edit does.
  void rename(int index, String name) {
    places[index] = places[index].copyWith(name: name);
    notifyListeners();
  }
}

/// The live ledger without a Hive box. [calls] is how the 2,000-row test tells
/// one build-time fold from a per-row query.
class _FixedTransactions extends TransactionProvider {
  _FixedTransactions(this.rows);

  final List<Transaction> rows;
  int calls = 0;

  @override
  DateTime? get currentMonth => DateTime(2026, 5);

  @override
  List<Transaction> allLiveTransactions() {
    calls++;
    return rows;
  }

  /// The map the arrow opens asks for the current month; answer from [rows]
  /// so a pushed MapScreen never reaches the storage layer in a widget test.
  @override
  Future<List<Transaction>> peekTransactionsForMonth(
    int year,
    int month,
  ) async {
    return rows
        .where((t) => t.date.year == year && t.date.month == month)
        .toList();
  }
}

Location _place({
  String id = 'ostervale',
  String name = 'Ostervale',
  String description = 'By the river',
}) => Location(
  id: id,
  name: name,
  latitude: 27.7,
  longitude: 85.3,
  description: description,
);

Position _fix() => Position(
  latitude: 27.7,
  longitude: 85.3,
  timestamp: DateTime.now(),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Expense _expense(
  String id, {
  required String locationId,
  required double amount,
  required DateTime date,
  DateTime? deletedAt,
}) => Expense(
  id: id,
  amount: amount,
  category: ExpenseCategory.food,
  description: id,
  locationId: locationId,
  date: date,
  deletedAt: deletedAt,
);

Income _income(
  String id, {
  required String locationId,
  required double amount,
  required DateTime date,
}) => Income(
  id: id,
  amount: amount,
  category: 'Salary',
  description: id,
  locationId: locationId,
  date: date,
);

Widget _app({
  required LocationProvider locations,
  required TransactionProvider transactions,
  TextScaler textScaler = TextScaler.noScaling,
  ThemeData? theme,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocationProvider>.value(value: locations),
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      // The 45° arrow can push the map, which reads these too.
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => JourneyTrackProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: LocationsScreen(mapTileProvider: _FakeTileProvider()),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  testWidgets('a place with no ledger says so, once', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final locations = _FixedLocations([_place()]);
    final transactions = _FixedTransactions([]);

    await tester.pumpWidget(
      _app(locations: locations, transactions: transactions),
    );
    await _settle(tester);

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.textContaining('transactions, '), findsNothing);
  });

  testWidgets('one transaction is singular, many are plural', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final locations = _FixedLocations([_place()]);
    final date = DateTime(2026, 5, 4);

    await tester.pumpWidget(
      _app(
        locations: locations,
        transactions: _FixedTransactions([
          _expense('one', locationId: 'ostervale', amount: 950, date: date),
        ]),
      ),
    );
    await _settle(tester);
    expect(find.text('1 transaction, Rs. 950.00 spent'), findsOneWidget);

    await tester.pumpWidget(
      _app(
        locations: locations,
        transactions: _FixedTransactions([
          _expense('one', locationId: 'ostervale', amount: 950, date: date),
          _expense('two', locationId: 'ostervale', amount: 845, date: date),
        ]),
      ),
    );
    await _settle(tester);
    expect(find.text('2 transactions, Rs. 1,795.00 spent'), findsOneWidget);
  });

  testWidgets('count and amount never ellipsize at 1.6x on 320dp', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(320, 915));
    // A fix keeps the no-fix summary row (fixed-width label + action) out of
    // this 1.6x measurement; the row under test is the place's ledger line.
    final locations = _FixedLocations([_place()])
      ..debugSetCurrentPosition(_fix());
    final transactions = _FixedTransactions([
      _expense(
        'one',
        locationId: 'ostervale',
        amount: 1234567.89,
        date: DateTime(2026, 5, 4),
      ),
      for (var i = 0; i < 14; i++)
        _expense(
          'row-$i',
          locationId: 'ostervale',
          amount: 100,
          date: DateTime(2026, 5, 4),
        ),
    ]);

    await tester.pumpWidget(
      _app(
        locations: locations,
        transactions: transactions,
        textScaler: const TextScaler.linear(1.6),
      ),
    );
    await _settle(tester);

    // The ledger line is one scaled line: it never ellipsizes and never wraps,
    // so a FittedBox(scaleDown) shrinks it to fit instead of adding rows.
    final count = tester.widget<Text>(
      find.byKey(const ValueKey('place-ledger-count-ostervale')),
    );
    expect(count.maxLines, 1);
    expect(count.softWrap, isFalse);
    expect(count.overflow, isNot(TextOverflow.ellipsis));
    expect(count.data, '15 transactions, Rs. 12,35,967.89 spent');
    final countFinder = find.byKey(
      const ValueKey('place-ledger-count-ostervale'),
    );
    expect(
      find.ancestor(of: countFinder, matching: find.byType(FittedBox)),
      findsOneWidget,
    );

    final last = tester.widget<Text>(
      find.byKey(const ValueKey('place-ledger-last-ostervale')),
    );
    expect(last.overflow, isNot(TextOverflow.ellipsis));
    expect(last.softWrap, isFalse);

    // The date sits under the count at every scale, so the spend line keeps
    // the full width instead of yielding a right-hand column.
    final countRect = tester.getRect(countFinder);
    final lastRect = tester.getRect(
      find.byKey(const ValueKey('place-ledger-last-ostervale')),
    );
    expect(lastRect.top, greaterThanOrEqualTo(countRect.bottom - 0.5));
  });

  testWidgets('spend and income decide spent vs earned', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final date = DateTime(2026, 5, 4);

    // Income larger than spend: the row reports money earned.
    await tester.pumpWidget(
      _app(
        locations: _FixedLocations([_place()]),
        transactions: _FixedTransactions([
          _expense('e', locationId: 'ostervale', amount: 100, date: date),
          _income('i', locationId: 'ostervale', amount: 500, date: date),
        ]),
      ),
    );
    await _settle(tester);
    expect(find.text('2 transactions, Rs. 500.00 earned'), findsOneWidget);
    expect(find.text('2 transactions, Rs. 100.00 spent'), findsNothing);

    // Spend larger: the row reports spend, not the income that also landed.
    await tester.pumpWidget(
      _app(
        locations: _FixedLocations([_place()]),
        transactions: _FixedTransactions([
          _expense('e', locationId: 'ostervale', amount: 800, date: date),
          _income('i', locationId: 'ostervale', amount: 500, date: date),
        ]),
      ),
    );
    await _settle(tester);
    expect(find.text('2 transactions, Rs. 800.00 spent'), findsOneWidget);

    // Equal amounts are a spend line: "spent" wins the tie.
    await tester.pumpWidget(
      _app(
        locations: _FixedLocations([_place()]),
        transactions: _FixedTransactions([
          _expense('e', locationId: 'ostervale', amount: 500, date: date),
          _income('i', locationId: 'ostervale', amount: 500, date: date),
        ]),
      ),
    );
    await _settle(tester);
    expect(find.text('2 transactions, Rs. 500.00 spent'), findsOneWidget);
  });

  testWidgets('the last date sits under the ledger line at normal scale', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(
      _app(
        locations: _FixedLocations([_place()]),
        transactions: _FixedTransactions([
          _expense(
            'one',
            locationId: 'ostervale',
            amount: 950,
            date: DateTime(2026, 5, 4),
          ),
        ]),
      ),
    );
    await _settle(tester);

    final countFinder = find.byKey(
      const ValueKey('place-ledger-count-ostervale'),
    );
    final lastFinder = find.byKey(
      const ValueKey('place-ledger-last-ostervale'),
    );
    final countRect = tester.getRect(countFinder);
    final lastRect = tester.getRect(lastFinder);

    // Under, not beside: the date shares the ledger column's left edge and
    // begins at or below the one-line amount.
    expect(lastRect.top, greaterThanOrEqualTo(countRect.bottom - 0.5));
    expect((lastRect.left - countRect.left).abs(), lessThan(1.0));
  });

  testWidgets('the 45° arrow opens the map focused on the place', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final locations = _FixedLocations([_place(name: 'Ostervale')]);

    await tester.pumpWidget(
      _app(locations: locations, transactions: _FixedTransactions(const [])),
    );
    await _settle(tester);

    final arrow = find.byKey(const ValueKey('place-open-map-ostervale'));
    expect(arrow, findsOneWidget);

    await tester.tap(arrow);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // The map's bar takes the place's name, and the focus pin is on the map.
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Ostervale'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('map-focus-marker')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renaming the place keeps its stats; the id is the link', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final locations = _FixedLocations([_place(name: 'Ostervale')]);
    final transactions = _FixedTransactions([
      _expense(
        'one',
        locationId: 'ostervale',
        amount: 950,
        date: DateTime(2026, 5, 4),
      ),
    ]);

    await tester.pumpWidget(
      _app(locations: locations, transactions: transactions),
    );
    await _settle(tester);
    expect(find.text('1 transaction, Rs. 950.00 spent'), findsOneWidget);

    locations.rename(0, 'Ostervale Market');
    await tester.pump();
    await tester.pump();

    expect(find.text('Ostervale Market'), findsOneWidget);
    expect(find.text('1 transaction, Rs. 950.00 spent'), findsOneWidget);
  });

  testWidgets('a deleted row and an orphan id leave the row honest', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final locations = _FixedLocations([_place()]);
    final transactions = _FixedTransactions([
      _expense(
        'trashed',
        locationId: 'ostervale',
        amount: 999,
        date: DateTime(2026, 5, 4),
        deletedAt: DateTime(2026, 5, 5),
      ),
      // Its place no longer exists; the screen must not find a row for it or
      // crash trying.
      _expense(
        'orphan',
        locationId: 'deleted-place',
        amount: 50,
        date: DateTime(2026, 5, 5),
      ),
    ]);

    await tester.pumpWidget(
      _app(locations: locations, transactions: transactions),
    );
    await _settle(tester);

    expect(find.text('No transactions yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('place-row-ostervale')), findsOneWidget);
    expect(find.byKey(const ValueKey('place-row-deleted-place')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the last place clears the floating add after scrolling', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final places = [
      for (var i = 0; i < 12; i++) _place(id: 'place-$i', name: 'Place $i'),
    ];
    final locations = _FixedLocations(places);
    final transactions = _FixedTransactions([]);

    await tester.pumpWidget(
      _app(locations: locations, transactions: transactions),
    );
    await _settle(tester);

    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('place-row-place-11')),
      400,
      scrollable: list,
    );
    // Keep going to the true end: "visible" is not "clear of the button".
    await tester.drag(list, const Offset(0, -1200));
    await tester.pump();

    final lastRow = tester.getRect(
      find.byKey(const ValueKey('place-row-place-11')),
    );
    final fab = tester.getRect(find.byType(FloatingActionButton));

    expect(
      lastRow.bottom,
      lessThanOrEqualTo(fab.top),
      reason:
          'the last place is still under the floating add after scrolling to '
          'the end; bottom ${lastRow.bottom} vs FAB top ${fab.top}',
    );
  });

  testWidgets('18 places and 2,000 rows ask the ledger once per build', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final places = [
      for (var i = 0; i < 18; i++) _place(id: 'place-$i', name: 'Place $i'),
    ];
    final rows = [
      for (var i = 0; i < 2000; i++)
        _expense(
          'row-$i',
          locationId: 'place-${i % 18}',
          amount: 10,
          date: DateTime(2026, 5, 1 + (i % 20)),
        ),
    ];
    final locations = _FixedLocations(places);
    final transactions = _FixedTransactions(rows);

    await tester.pumpWidget(
      _app(locations: locations, transactions: transactions),
    );
    await _settle(tester);

    expect(
      transactions.calls,
      1,
      reason: 'the ledger is folded once for the whole list, not per row',
    );
    expect(tester.takeException(), isNull);
  });
}
