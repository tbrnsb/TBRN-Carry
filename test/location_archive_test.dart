// Archiving a saved place: the model field, the live-vs-archived reads and the
// swipe/restore paths on the Places and Archived screens.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Location _place({
  String id = 'p1',
  String name = 'Ostervale',
  String? journeyId,
  DateTime? archivedAt,
  double latitude = 27.7,
  double longitude = 85.3,
}) => Location(
  id: id,
  name: name,
  latitude: latitude,
  longitude: longitude,
  description: 'By the river',
  journeyId: journeyId,
  archivedAt: archivedAt,
);

Expense _expense(String id, {DateTime? archivedAt}) => Expense(
  id: id,
  amount: 100,
  category: ExpenseCategory.food,
  description: 'Expense $id',
  date: DateTime(2026, 12, 1),
  archivedAt: archivedAt,
);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Places in memory, for the UI tests.
///
/// The provider's real archive/unarchive/delete paths write through Hive, and a
/// widget test cannot let that real file I/O run between pumps. Those paths are
/// covered by the provider tests above; this double lets the swipe and Archived
/// screens be driven without a storage round-trip.
class _MemoryLocations extends LocationProvider {
  _MemoryLocations(this.places);

  final List<Location> places;

  @override
  List<Location> get locations =>
      places.where((place) => !place.isArchived).toList();

  @override
  List<Location> get archivedLocations {
    final archived = places.where((place) => place.isArchived).toList();
    archived.sort((a, b) {
      final aAt = a.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bAt = b.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bAt.compareTo(aAt);
    });
    return archived;
  }

  @override
  Future<void> loadLocations() async {}

  @override
  Future<void> fastRefresh() async {}

  @override
  Future<void> startWatchingPosition() async {}

  @override
  Future<void> stopWatchingPosition() async {}

  @override
  Future<bool> addLocation(Location location) async {
    places.add(location);
    notifyListeners();
    return true;
  }

  @override
  Future<void> deleteLocation(String id) async {
    places.removeWhere((place) => place.id == id);
    notifyListeners();
  }

  @override
  Future<bool> archiveLocation(String id) async {
    final index = places.indexWhere((place) => place.id == id);
    if (index == -1 || places[index].isArchived) return false;
    places[index] = places[index].copyWith(archivedAt: DateTime(2026, 12, 1));
    notifyListeners();
    return true;
  }

  @override
  Future<bool> unarchiveLocation(String id) async {
    final index = places.indexWhere((place) => place.id == id);
    if (index == -1 || !places[index].isArchived) return false;
    places[index] = places[index].copyWith(clearArchivedAt: true);
    notifyListeners();
    return true;
  }
}

Widget _locationsApp(LocationProvider locations) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocationProvider>.value(value: locations),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const LocationsScreen(),
    ),
  );
}

Widget _archiveApp({
  required TransactionProvider transactions,
  required LocationProvider locations,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider<LocationProvider>.value(value: locations),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.dark(),
      home: const ArchivedTransactionsScreen(),
    ),
  );
}

void main() {
  group('archivedAt on the Location model', () {
    test('round-trips through JSON and copyWith', () {
      final archivedAt = DateTime(2026, 12, 1, 9, 30);
      final place = _place(archivedAt: archivedAt);

      expect(place.isArchived, isTrue);
      final restored = Location.fromJson(place.toJson());
      expect(restored.archivedAt, archivedAt);
      expect(restored.isArchived, isTrue);

      final cleared = restored.copyWith(clearArchivedAt: true);
      expect(cleared.archivedAt, isNull);
      expect(cleared.isArchived, isFalse);
      expect(cleared.copyWith(archivedAt: DateTime(2027)).isArchived, isTrue);
    });

    test('a record without archivedAt loads live', () {
      final legacy = _place().toJson()..remove('archivedAt');
      final restored = Location.fromJson(legacy);
      expect(restored.archivedAt, isNull);
      expect(restored.isArchived, isFalse);
    });
  });

  group('storage and provider separate live from archived places', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().clear();
    });

    test(
      'getAllLocations keeps both; getArchivedPlaces is newest first',
      () async {
        final storage = StorageService();
        await storage.addLocation(_place(id: 'live'));
        await storage.addLocation(
          _place(id: 'older', archivedAt: DateTime(2026, 11, 1)),
        );
        await storage.addLocation(
          _place(id: 'newer', archivedAt: DateTime(2026, 12, 1)),
        );

        expect((await storage.getAllLocations()).map((p) => p.id).toSet(), {
          'live',
          'older',
          'newer',
        });
        expect((await storage.getArchivedPlaces()).map((p) => p.id), [
          'newer',
          'older',
        ]);
      },
    );

    test(
      'provider lists live, resolves archived by id, hides it from checks',
      () async {
        final storage = StorageService();
        await storage.addLocation(_place(id: 'live', journeyId: 'j1'));
        await storage.addLocation(
          _place(
            id: 'archived',
            journeyId: 'j1',
            latitude: 27.7,
            longitude: 85.3,
            archivedAt: DateTime(2026, 12, 1),
          ),
        );

        final provider = LocationProvider();
        await provider.loadLocations();

        expect(provider.locations.map((p) => p.id), ['live']);
        expect(provider.archivedLocations.map((p) => p.id), ['archived']);
        expect(provider.getLocationById('archived')?.name, 'Ostervale');
        expect(provider.getLocationsForJourney('j1').map((p) => p.id), [
          'live',
        ]);
        expect(provider.checkpointsAt(27.7, 85.3).map((p) => p.id), ['live']);
      },
    );

    test(
      'archive, unarchive and delete move the place without losing the row',
      () async {
        await StorageService().addLocation(_place(id: 'p1'));
        final provider = LocationProvider();
        await provider.loadLocations();

        expect(await provider.archiveLocation('p1'), isTrue);
        expect(provider.locations, isEmpty);
        expect(provider.archivedLocations.map((p) => p.id), ['p1']);
        expect((await StorageService().getArchivedPlaces()).map((p) => p.id), [
          'p1',
        ]);

        expect(await provider.unarchiveLocation('p1'), isTrue);
        expect(provider.locations.map((p) => p.id), ['p1']);
        expect(provider.archivedLocations, isEmpty);

        await provider.deleteLocation('p1');
        expect(provider.locations, isEmpty);
        expect((await StorageService().getAllLocations()), isEmpty);
      },
    );
  });

  group('the Places row carries the same swipe tray', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().clear();
    });

    testWidgets(
      'swipe reveals Detail, Archive and Delete; archive and Undo work',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        final provider = _MemoryLocations([
          _place(id: 'p1', name: 'Ostervale'),
        ]);

        await tester.pumpWidget(_locationsApp(provider));
        await _settle(tester);

        final row = find.byKey(const ValueKey('swipe-row-place-p1'));
        expect(row, findsOneWidget);
        await tester.ensureVisible(row);
        await tester.drag(row, const Offset(-180, 0));
        await tester.pumpAndSettle();

        expect(find.text('Detail'), findsOneWidget);
        expect(find.text('Archive'), findsOneWidget);
        expect(find.text('Delete'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('swipe-action-archive-place-p1')),
        );
        await tester.pump();
        await _settle(tester);

        expect(provider.locations, isEmpty);
        expect(find.text('"Ostervale" archived.'), findsOneWidget);
        expect(find.text('Undo'), findsOneWidget);

        await tester.tap(find.text('Undo'));
        await tester.pump();
        await _settle(tester);

        expect(provider.locations.map((p) => p.id), ['p1']);
        expect(find.text('Ostervale'), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Let the Undo snackbar's own timer expire before the test ends.
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets('a full swipe deletes and Undo puts the same place back', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = _MemoryLocations([_place(id: 'p1', name: 'Ostervale')]);

      await tester.pumpWidget(_locationsApp(provider));
      await _settle(tester);

      final row = find.byKey(const ValueKey('swipe-row-place-p1'));
      await tester.ensureVisible(row);
      await tester.drag(row, const Offset(-400, 0));
      await tester.pump();
      await _settle(tester);

      expect(provider.locations, isEmpty);
      expect(find.text('"Ostervale" deleted.'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pump();
      await _settle(tester);

      expect(provider.locations.map((p) => p.id), ['p1']);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('the Archived screen handles both kinds', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().clear();
    });

    testWidgets('switches tabs and restores an archived place', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final transactions = (await tester.runAsync(() async {
        final storage = StorageService();
        await storage.addTransaction(
          _expense('t1', archivedAt: DateTime(2026, 12, 1)),
        );
        final provider = TransactionProvider();
        await provider.loadTransactionsForMonth(2026, 12);
        return provider;
      }))!;
      final locations = _MemoryLocations([
        _place(id: 'p1', name: 'Ostervale', archivedAt: DateTime(2026, 12, 1)),
      ]);

      await tester.pumpWidget(
        _archiveApp(transactions: transactions, locations: locations),
      );
      await _settle(tester);

      expect(find.text('Expense t1'), findsOneWidget);
      expect(
        find.textContaining('hidden from the ledger, totals, charts'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('archive-tab-places')));
      await tester.pumpAndSettle();

      expect(find.text('Ostervale'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('archived-place-row-p1')),
          matching: find.textContaining('Archived'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('archived-place-restore-p1')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('archived-place-restore-p1')));
      await _settle(tester);

      expect(locations.locations.map((p) => p.id), ['p1']);
      expect(find.text('Ostervale'), findsNothing);
      expect(find.text('No archived places.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
