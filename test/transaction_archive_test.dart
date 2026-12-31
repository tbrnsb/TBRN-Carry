// Archiving: the model field, the storage-level filter and the provider calls
// that move a row between the ledger and the archive.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Expense _expense(
  String id,
  double amount, {
  DateTime? date,
  String? locationId,
  DateTime? archivedAt,
}) {
  return Expense(
    id: id,
    amount: amount,
    category: ExpenseCategory.food,
    description: 'Expense $id',
    locationId: locationId,
    date: date ?? DateTime(2024, 1, 10),
    archivedAt: archivedAt,
  );
}

Income _income(String id, double amount, {DateTime? date}) {
  return Income(
    id: id,
    amount: amount,
    category: 'salary',
    description: 'Income $id',
    date: date ?? DateTime(2024, 1, 10),
  );
}

Future<TransactionProvider> _providerFor(int year, int month) async {
  final provider = TransactionProvider();
  await provider.loadTransactionsForMonth(year, month);
  return provider;
}

void main() {
  group('archivedAt on the model', () {
    test('an Expense keeps archivedAt across a JSON round trip', () {
      final archivedAt = DateTime(2026, 12, 1, 9, 30);
      final expense = _expense('e1', 100, archivedAt: archivedAt);

      expect(expense.isArchived, isTrue);
      final restored = Expense.fromJson(expense.toJson());
      expect(restored.archivedAt, archivedAt);
      expect(restored.isArchived, isTrue);
    });

    test('an Income keeps archivedAt across a JSON round trip', () {
      final archivedAt = DateTime(2026, 12, 2, 18, 5);
      final income = Income(
        id: 'i1',
        amount: 200,
        category: 'salary',
        description: 'Payday',
        date: DateTime(2024, 1, 10),
        archivedAt: archivedAt,
      );

      expect(income.isArchived, isTrue);
      final restored = Income.fromJson(income.toJson());
      expect(restored.archivedAt, archivedAt);
      expect(restored.isArchived, isTrue);
    });

    test('a record without archivedAt loads unchanged and is not archived', () {
      final legacy = <String, dynamic>{
        'id': 'legacy-1',
        'amount': 42.0,
        'description': 'Recorded before archive existed',
        'category': 'food',
        'date': DateTime(2023, 7, 4).toIso8601String(),
      };

      final restored = Transaction.fromJson(legacy);
      expect(restored.archivedAt, isNull);
      expect(restored.isArchived, isFalse);
    });

    test('expense copyWith sets and clears archivedAt', () {
      final expense = _expense('e1', 100, archivedAt: DateTime(2026));
      final cleared = expense.copyWith(clearArchivedAt: true);

      expect(cleared.archivedAt, isNull);
      expect(cleared.isArchived, isFalse);
      expect(cleared.copyWith(archivedAt: DateTime(2027)).isArchived, isTrue);
    });

    test('income copyWith sets and clears archivedAt', () {
      final income = Income(
        id: 'i1',
        amount: 200,
        category: 'salary',
        description: 'Payday',
        archivedAt: DateTime(2026),
      );
      final cleared = income.copyWith(clearArchivedAt: true);

      expect(cleared.archivedAt, isNull);
      expect(cleared.isArchived, isFalse);
      expect(cleared.copyWith(archivedAt: DateTime(2027)).isArchived, isTrue);
    });
  });

  group('storage hides archived rows from every live read', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      await StorageService().clear();
    });

    test('every live query excludes archived rows', () async {
      final storage = StorageService();
      final archivedAt = DateTime(2026, 12, 1);
      await storage.addTransaction(
        _expense('live', 100, locationId: 'place-1'),
      );
      await storage.addTransaction(
        _expense('archived', 50, locationId: 'place-1', archivedAt: archivedAt),
      );

      final all = await storage.getAllTransactions();
      final month = await storage.getTransactionsForMonth(2024, 1);
      final location = await storage.getTransactionsByLocation('place-1');

      expect(all.map((t) => t.id), ['live']);
      expect(month.map((t) => t.id), ['live']);
      expect(location.map((t) => t.id), ['live']);

      final archived = await storage.getArchivedTransactions();
      expect(archived.map((t) => t.id), ['archived']);
      expect(archived.single.archivedAt, archivedAt);
    });

    test('getArchivedTransactions sorts the newest archive first', () async {
      final storage = StorageService();
      await storage.addTransaction(
        _expense('older', 10, archivedAt: DateTime(2026, 11, 1)),
      );
      await storage.addTransaction(
        _expense('newer', 20, archivedAt: DateTime(2026, 12, 1)),
      );

      final archived = await storage.getArchivedTransactions();
      expect(archived.map((t) => t.id), ['newer', 'older']);
    });
  });

  group('the provider moves rows between the ledger and the archive', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      await StorageService().clear();
    });

    test('archive removes the row from totals and lists', () async {
      await StorageService().addTransaction(_expense('target', 100));
      await StorageService().addTransaction(_income('in', 200));
      final provider = await _providerFor(2024, 1);

      expect(provider.totalExpenses, 100);
      expect(provider.myLedger.length, 2);

      expect(await provider.archiveTransaction('target'), isTrue);

      expect(provider.transactions.map((t) => t.id), isNot(contains('target')));
      expect(provider.myLedger.map((t) => t.id), isNot(contains('target')));
      expect(provider.totalExpenses, 0);
      expect(provider.balance, 200);
      expect(
        (await StorageService().getAllTransactions()).map((t) => t.id),
        isNot(contains('target')),
      );

      final archived = await provider.loadArchivedTransactions();
      expect(archived.map((t) => t.id), ['target']);
    });

    test('unarchive restores the row to the ledger and its totals', () async {
      await StorageService().addTransaction(_expense('target', 100));
      final provider = await _providerFor(2024, 1);
      await provider.archiveTransaction('target');

      expect(await provider.unarchiveTransaction('target'), isTrue);

      expect(provider.transactions.map((t) => t.id), contains('target'));
      expect(provider.totalExpenses, 100);
      expect(await provider.loadArchivedTransactions(), isEmpty);
    });

    test(
      'deleting an archived row moves it to trash, not back to the ledger',
      () async {
        await StorageService().addTransaction(_expense('target', 100));
        final provider = await _providerFor(2024, 1);
        await provider.archiveTransaction('target');

        expect(await provider.moveToTrash('target'), isTrue);

        expect(await provider.loadArchivedTransactions(), isEmpty);
        final trashed = await provider.loadTrashedTransactions();
        expect(trashed.map((t) => t.id), ['target']);
        expect(provider.transactions, isEmpty);
      },
    );

    test('a restored trashed row comes back live, not archived', () async {
      await StorageService().addTransaction(_expense('target', 100));
      final provider = await _providerFor(2024, 1);
      await provider.archiveTransaction('target');
      await provider.moveToTrash('target');

      expect(await provider.restoreFromTrash('target'), isTrue);

      final restored = provider.transactions.single;
      expect(restored.id, 'target');
      expect(restored.isArchived, isFalse);
      expect(provider.totalExpenses, 100);
    });
  });

  group('the Archived screen', () {
    setUpAll(() async {
      await initTestStorage();
    });

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().clear();
    });

    testWidgets('lists an archived row with Restore and Delete, and says why', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final provider = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.loadTransactionsForMonth(2024, 1);
        await p.addTransaction(_expense('kept', 300));
        await p.archiveTransaction('kept');
        return p;
      }))!;
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(value: provider),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const ArchivedTransactionsScreen(),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Expense kept'), findsOneWidget);
      expect(
        find.textContaining('hidden from the ledger, totals, charts'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('archived-restore-kept')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('archived-delete-kept')),
        findsOneWidget,
      );
      // The list is the archive: the row is not in a live list any more.
      expect(provider.transactions, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
