import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

// ===== B4: a backdated expense disappears while the balance drops =====
//
// The list reads `filteredTransactions` (chips + selected day) while the
// headline balance reads the period, so a save that lands behind the Income
// chip or on a day the view is not showing VANISHED from history while the
// balance moved by its amount. And a save dated outside the loaded month had
// to still reach storage, the wide cache and the listeners — the month view
// filtering it out is correct; dropping the write is not.

Expense _expense(
  double amount, {
  required DateTime date,
  String description = 'Backdated coffee',
}) => Expense(
  amount: amount,
  category: ExpenseCategory.food,
  description: description,
  date: date,
);

Income _income(
  double amount, {
  required DateTime date,
  String description = 'Salary',
}) => Income(
  amount: amount,
  category: 'salary',
  description: description,
  date: date,
);

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  group('isVisibleInCurrentView is the list\'s own predicate', () {
    // THE MECHANIC. One definition of "visible", asked of the very list the
    // screen renders — a second copy of the rules is how the two drift, and
    // the drift is exactly the reported bug.
    test(
      'every row the list shows is visible, every row it hides is not',
      () async {
        // A month that has wholly happened. The day picker refuses a day in
        // the future, and on the 1st the current month has no second day to
        // select — anchoring to "now" made this test fail every month's first
        // day. The previous month is past on every date.
        final now = DateTime.now();
        final month = DateTime(now.year, now.month - 1);
        final provider = TransactionProvider();
        await provider.loadTransactionsForMonth(month.year, month.month);
        await provider.addTransaction(
          _income(5000, date: DateTime(month.year, month.month, 1)),
        );
        await provider.addTransaction(
          _expense(300, date: DateTime(month.year, month.month, 2)),
        );

        // With no chips on, the two agree row for row.
        final shown = provider.filteredTransactions.map((t) => t.id).toSet();
        for (final row in provider.transactions) {
          expect(
            provider.isVisibleInCurrentView(row),
            shown.contains(row.id),
            reason: 'the predicate must be the list, not a re-derivation',
          );
        }

        // The Income chip hides the expense from BOTH — the pair that used to
        // disagree with the headline balance.
        final expense = provider.transactions.firstWhere((t) => t.isExpense);
        final income = provider.transactions.firstWhere((t) => t.isIncome);
        provider.filter = TransactionFilter.income;
        expect(
          provider.filteredTransactions.any((t) => t.id == expense.id),
          isFalse,
        );
        expect(provider.isVisibleInCurrentView(expense), isFalse);
        expect(provider.isVisibleInCurrentView(income), isTrue);

        // A selected day hides the other day's rows the same way.
        provider.filter = TransactionFilter.all;
        provider.setSelectedDay(DateTime(month.year, month.month, 2));
        expect(provider.isVisibleInCurrentView(expense), isTrue);
        expect(provider.isVisibleInCurrentView(income), isFalse);
      },
    );

    test('a row in another month is not visible in this view', () async {
      final now = DateTime.now();
      final previous = DateTime(now.year, now.month - 1, 5);
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(now.year, now.month);
      final away = _expense(750, date: previous, description: 'Away spend');

      await provider.addTransaction(away);

      expect(provider.isVisibleInCurrentView(away), isFalse);
    });
  });

  group('a save the current view hides is recorded for the screen', () {
    test(
      'income chip on, expense saved → recorded, balance still moves',
      () async {
        final now = DateTime.now();
        final provider = TransactionProvider();
        await provider.loadTransactionsForMonth(now.year, now.month);
        await provider.addTransaction(
          _income(5000, date: DateTime(now.year, now.month, 1)),
        );
        provider.filter = TransactionFilter.income;

        final before = provider.balance;
        final expense = _expense(300, date: DateTime(now.year, now.month, 1));
        await provider.addTransaction(expense);

        // The headline balance includes it regardless of the chip — that is the
        // stated semantics, not the bug.
        expect(provider.balance, before - 300);
        // The bug is the UNEXPLAINED mismatch, so the save must be recorded.
        expect(provider.lastHiddenSave, isNotNull);
        expect(provider.lastHiddenSave!.id, expense.id);
        expect(provider.isVisibleInCurrentView(expense), isFalse);
      },
    );

    test('a save the view shows records nothing', () async {
      final now = DateTime.now();
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(now.year, now.month);

      final expense = _expense(300, date: DateTime(now.year, now.month, 1));
      await provider.addTransaction(expense);

      expect(provider.lastHiddenSave, isNull);
      expect(provider.isVisibleInCurrentView(expense), isTrue);
    });

    test('an edit that re-dates a row out of view is recorded too', () async {
      final now = DateTime.now();
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(now.year, now.month);
      final expense = _expense(300, date: DateTime(now.year, now.month, 1));
      await provider.addTransaction(expense);

      await provider.updateTransaction(
        expense.copyWith(date: DateTime(now.year, now.month - 1, 5)),
      );

      expect(provider.lastHiddenSave, isNotNull);
      expect(provider.lastHiddenSave!.id, expense.id);
    });
  });

  group('a write outside the loaded month', () {
    test('reaches storage, the wide cache and the listeners', () async {
      final now = DateTime.now();
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(now.year, now.month);
      var notifications = 0;
      provider.addListener(() => notifications++);

      final away = _expense(
        750,
        date: DateTime(now.year, now.month - 1, 5),
        description: 'September spend',
      );
      final written = await provider.addTransaction(away);

      expect(written, isTrue, reason: 'the write reached storage');
      final stored = await StorageService().getAllTransactions();
      expect(
        stored.map((t) => t.description),
        contains('September spend'),
        reason: 'a record dated outside the loaded month is still saved',
      );
      expect(
        provider.allLiveTransactions().map((t) => t.description),
        contains('September spend'),
        reason: 'the all-transactions cache must hear about the write',
      );
      expect(
        notifications,
        greaterThan(0),
        reason:
            'the screen must learn the row exists, even if this month '
            'cannot show it',
      );
    });

    test('does NOT move the month on screen\'s headline balance', () async {
      final now = DateTime.now();
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(now.year, now.month);
      await provider.addTransaction(
        _income(5000, date: DateTime(now.year, now.month, 1)),
      );
      final before = provider.balance;

      final away = _expense(
        750,
        date: DateTime(now.year, now.month - 1, 5),
        description: 'September spend',
      );
      await provider.addTransaction(away);

      // Asserted SEPARATELY from the cache update above: the month view and
      // its headline describe this month, and a September row must not leak
      // into them — while still being saved and visible in the wide cache.
      expect(provider.balance, before);
      expect(
        provider.filteredTransactions.map((t) => t.description),
        isNot(contains('September spend')),
      );
      expect(
        provider.allLiveTransactions().map((t) => t.description),
        contains('September spend'),
      );
      // And the screen has an explanation to show.
      expect(provider.lastHiddenSave?.description, 'September spend');
    });
  });
}
