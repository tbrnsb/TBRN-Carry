import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/place_ledger.dart';

Expense _expense(
  String id, {
  required double amount,
  String? locationId,
  DateTime? date,
  DateTime? deletedAt,
}) => Expense(
  id: id,
  amount: amount,
  category: ExpenseCategory.food,
  description: id,
  locationId: locationId,
  date: date ?? DateTime(2026, 5, 1),
  deletedAt: deletedAt,
);

Income _income(
  String id, {
  required double amount,
  String? locationId,
  DateTime? date,
  DateTime? deletedAt,
}) => Income(
  id: id,
  amount: amount,
  category: 'salary',
  description: id,
  locationId: locationId,
  date: date ?? DateTime(2026, 5, 1),
  deletedAt: deletedAt,
);

void main() {
  group('buildPlaceLedger folds live, placed rows in one pass', () {
    test('no rows is an empty ledger', () {
      expect(buildPlaceLedger(const []), isEmpty);
    });

    test('one row makes one stat', () {
      final ledger = buildPlaceLedger([
        _expense(
          'one',
          amount: 1000,
          locationId: 'ostervale',
          date: DateTime(2026, 5, 4),
        ),
      ]);

      expect(ledger.keys, ['ostervale']);
      expect(ledger['ostervale']!.count, 1);
      expect(ledger['ostervale']!.spent, 1000);
      expect(ledger['ostervale']!.lastDate, DateTime(2026, 5, 4));
    });

    test('many rows keep their places apart', () {
      final ledger = buildPlaceLedger([
        _expense('a', amount: 10, locationId: 'ostervale'),
        _expense('b', amount: 20, locationId: 'brindlecombe'),
        _expense('c', amount: 30, locationId: 'ostervale'),
      ]);

      expect(ledger['ostervale']!.count, 2);
      expect(ledger['ostervale']!.spent, 40);
      expect(ledger['brindlecombe']!.count, 1);
      expect(ledger['brindlecombe']!.spent, 20);
    });

    test('income counts as a transaction but is never spent', () {
      final ledger = buildPlaceLedger([
        _income('salary', amount: 85000, locationId: 'home'),
      ]);

      expect(ledger['home']!.count, 1);
      expect(ledger['home']!.spent, 0);
      expect(ledger['home']!.income, 85000);
    });

    test('count covers both directions while spent covers expenses only', () {
      final ledger = buildPlaceLedger([
        _expense('out', amount: 1250.50, locationId: 'home'),
        _income('in', amount: 9000, locationId: 'home'),
        _expense('out-2', amount: 250, locationId: 'home'),
      ]);

      expect(ledger['home']!.count, 3);
      expect(ledger['home']!.spent, 1500.50);
      expect(ledger['home']!.income, 9000);
    });

    test('a renamed place keeps its stats because the id is the link', () {
      // The ledger has no names in it at all: the same id gets the same stat
      // whether the place is called Ostervale today or something else
      // tomorrow. Renaming rewrites the name on the Location, not this map.
      final ledger = buildPlaceLedger([
        _expense('a', amount: 75, locationId: 'same-id'),
        _expense('b', amount: 25, locationId: 'same-id'),
      ]);

      expect(ledger['same-id']!.count, 2);
      expect(ledger['same-id']!.spent, 100);
    });

    test('deleted rows are skipped, and an orphan id is not guessed at', () {
      final ledger = buildPlaceLedger([
        _expense(
          'trashed',
          amount: 999,
          locationId: 'home',
          deletedAt: DateTime(2026, 5, 2),
        ),
        _expense('live', amount: 10, locationId: 'home'),
        // Its place was deleted; the ledger keeps the fact by id, and the
        // screen ignores ids it cannot name.
        _expense('orphan', amount: 30, locationId: 'gone'),
      ]);

      expect(ledger['home']!.count, 1);
      expect(ledger['home']!.spent, 10);
      expect(ledger['gone']!.count, 1);
    });

    test('a row without a location id is not tied to any place', () {
      final ledger = buildPlaceLedger([
        // Coordinates but no saved-place id: where the phone was, not a place
        // the user named.
        Expense(
          id: 'coords-only',
          amount: 40,
          category: ExpenseCategory.food,
          description: 'coords-only',
          latitude: 27.7,
          longitude: 85.3,
          date: DateTime(2026, 5, 3),
        ),
      ]);

      expect(ledger, isEmpty);
    });

    test('last date is the latest transaction date, not the first seen', () {
      final ledger = buildPlaceLedger([
        _expense(
          'new',
          amount: 10,
          locationId: 'home',
          date: DateTime(2026, 5, 9),
        ),
        _expense(
          'old',
          amount: 10,
          locationId: 'home',
          date: DateTime(2026, 4, 1),
        ),
        _expense(
          'mid',
          amount: 10,
          locationId: 'home',
          date: DateTime(2026, 5, 3),
        ),
      ]);

      expect(ledger['home']!.lastDate, DateTime(2026, 5, 9));
    });
  });
}
