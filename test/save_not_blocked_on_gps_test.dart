import 'dart:io';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// Adding a transaction must not wait on the satellite.
///
/// The save read: capture a GPS fix (up to a 10s hard timeout), ask whether to
/// link a nearby place, and only then write the row. So the one action the user
/// had already decided on -- recording a coffee -- was queued behind a network
/// round trip and a satellite lock, and on a bad signal it took ten seconds to
/// reach storage. The complaint was "it takes ages when adding a transaction".
///
/// The rule these tests pin, for both forms: the WRITE is issued before
/// `capturePosition`, so `notifyListeners` fires inside `addTransaction` and the
/// ledger updates while any position work happens behind it. The coordinates are
/// backfilled afterwards by a second write, and skipped entirely when there is
/// nothing new to add.
///
/// The widget test holds the GPS response open while the sheet closes.
/// These checks also exercise the write guards against real Hive records.
void main() {
  const expenseSheet = 'lib/screens/transactions/add_expense_sheet.dart';
  const incomeSheet = 'lib/screens/transactions/income_detail_screen.dart';

  int orderIn(String path, String first, String second) {
    final source = File(path).readAsStringSync();
    final write = source.indexOf(first);
    final capture = source.indexOf(second);
    if (write < 0) fail('$path: no "$first" found');
    if (capture < 0) fail('$path: no "$second" found');
    return write < capture ? -1 : 1;
  }

  group('the expense sheet writes before it reads the position', () {
    test('addTransaction is issued before capturePosition', () {
      expect(
        orderIn(
          expenseSheet,
          'provider.addTransaction(row)',
          'TransactionLocationService.capturePosition()',
        ),
        -1,
        reason: 'the ledger must see the row before any GPS work is attempted',
      );
    });

    group('location enrichment', () {
      setUpAll(initTestStorage);
      late TransactionProvider ledger;
      late Expense row;
      final time = DateTime(2026, 12, 1, 9);
      Future<bool> attach({String? locationId}) =>
          ledger.enrichTransactionLocation(
            row.id,
            latitude: 27.7,
            longitude: 85.3,
            locationCapturedAt: time,
            locationId: locationId,
          );

      setUp(() async {
        await StorageService().clear();
        ledger = TransactionProvider();
        await ledger.loadTransactionsForMonth(2026, 12);
        row = Expense(
          amount: 50,
          category: ExpenseCategory.food,
          description: 'Coffee',
          date: time,
        );
        expect(await ledger.addTransaction(row), isTrue);
      });
      tearDown(() => ledger.dispose());

      test('only a confirmed link can amend the same fix', () async {
        expect(await attach(), isTrue);
        expect(await attach(), isFalse);
        expect(await attach(locationId: 'cafe'), isTrue);
        expect(await attach(locationId: 'another'), isFalse);
        final saved = StorageService().getTransaction(row.id)!;
        expect(saved.locationId, 'cafe');
        expect(saved.locationCapturedAt, time);
        expect(ledger.transactions.single.locationId, 'cafe');
      });

      test(
        'late GPS never replaces a manual place or revives a deleted row',
        () async {
          expect(
            await ledger.updateTransaction(row.copyWith(locationId: 'home')),
            isTrue,
          );
          expect(await attach(), isFalse);
          expect(StorageService().getTransaction(row.id)!.locationId, 'home');
          expect(await ledger.deleteTransaction(row.id), isTrue);
          expect(await attach(), isFalse);
          expect(StorageService().getTransaction(row.id), isNull);
          expect(ledger.allLiveTransactions(), isEmpty);
        },
      );
    });

    test('the row carries a position only if one is already known', () {
      final source = File(expenseSheet).readAsStringSync();
      // Ignore the earlier budget preview and any local variable names.
      final save = source.indexOf('Future<void> _save()');
      expect(save, greaterThanOrEqualTo(0));
      final write = source.indexOf('provider.addTransaction(', save);
      expect(write, greaterThan(save));
      final constructor = source.lastIndexOf('= Expense(', write);
      expect(constructor, greaterThan(save));
      final row = source.substring(constructor, write);
      expect(row, contains('longitude: _longitude'));
      expect(row, isNot(contains('capturePosition(')));
      expect(
        row,
        contains('latitude: _latitude'),
        reason: 'the first write must not block on a fix it does not have yet',
      );
    });
  });

  group('the income sheet does the same', () {
    test('addTransaction is issued before capturePosition', () {
      expect(
        orderIn(
          incomeSheet,
          'provider.addTransaction(row)',
          'TransactionLocationService.capturePosition()',
        ),
        -1,
        reason: 'income is money too, and it should not feel slower',
      );
    });
  });

  group('the GPS read is bounded, and tightly', () {
    test('the fix and hard timeouts are seconds, not tens of seconds', () {
      final source = File('lib/services/transaction_location_service.dart')
          .readAsStringSync();
      final fix = RegExp(r'_fixTimeout\s*=\s*Duration\(seconds:\s*(\d+)\)')
          .firstMatch(source);
      final hard = RegExp(r'_hardTimeout\s*=\s*Duration\(seconds:\s*(\d+)\)')
          .firstMatch(source);

      expect(fix, isNotNull, reason: '_fixTimeout is declared');
      expect(hard, isNotNull, reason: '_hardTimeout is declared');

      final fixSeconds = int.parse(fix!.group(1)!);
      final hardSeconds = int.parse(hard!.group(1)!);

      // The bound no longer sits between the user pressing Save and their money
      // being recorded, so it only decides whether a pin gets attached. A pin
      // nobody asked for is not worth eight seconds of patience.
      expect(fixSeconds, lessThanOrEqualTo(4));
      expect(hardSeconds, lessThanOrEqualTo(5));
    });
  });
}
