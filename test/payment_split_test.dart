import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';

import 'visual_smoke_test.dart' show initTestStorage;

// ===== B5: the balance knows whether the money was cash or online =====
//
// The balance has always been a single net number. The user reports that an
// ONLINE income never shows up in an ONLINE balance — because there was no
// online balance: income was never asked how it arrived, and nothing split the
// total into Cash / Online / Unspecified. The split must obey the very rules
// the net balance obeys — live rows only, my-ledger only, the month or the
// selected day — so that the buckets reconcile with the total EXACTLY. The
// moment a second copy of "which rows count" exists, the split and the total
// disagree on one screen, which is the failure the myLedger accessor exists to
// prevent.

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  /// A date inside the month `initialize()` loads, so the split sees it.
  DateTime inMonth(int day) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, day, 9, 30);
  }

  Income income(double amount, PaymentMethod? method, DateTime date) {
    return Income(
      amount: amount,
      category: 'salary',
      description: 'Income',
      paymentMethod: method,
      date: date,
    );
  }

  Expense expense(double amount, PaymentMethod? method, DateTime date) {
    return Expense(
      amount: amount,
      category: ExpenseCategory.food,
      description: 'Expense',
      paymentMethod: method,
      date: date,
    );
  }

  group('the cash/online split of the balance', () {
    test('a mixed month splits cash, online and unspecified, and the buckets reconcile', () async {
      final provider = TransactionProvider();
      await provider.initialize();
      await provider.addTransaction(
        income(500, PaymentMethod.cash, inMonth(1)),
      );
      await provider.addTransaction(
        income(300, PaymentMethod.online, inMonth(2)),
      );
      // A legacy income with no method: it is real money and it counts, but
      // in the Unspecified bucket — not guessed into cash.
      await provider.addTransaction(income(200, null, inMonth(3)));
      await provider.addTransaction(
        expense(100, PaymentMethod.cash, inMonth(4)),
      );
      await provider.addTransaction(
        expense(50, PaymentMethod.online, inMonth(5)),
      );
      await provider.addTransaction(expense(75, null, inMonth(6)));

      final split = provider.paymentSplit;
      // Income grows its bucket, expenses shrink it.
      expect(split.cash, 400, reason: '500 in − 100 out');
      expect(split.online, 250, reason: '300 in − 50 out');
      expect(split.unspecified, 125, reason: '200 in − 75 out');

      // THE INVARIANT. Each record has exactly one payment bucket, so the
      // buckets sum to the net balance the headline prints — always, and by
      // construction, because the split walks the very same rows.
      expect(split.total, provider.balance);
      // And the existing income/expense totals still hold independently.
      expect(provider.totalIncome, 1000);
      expect(provider.totalExpenses, 225);
    });

    test(
      'a trashed row leaves every bucket, and the split still reconciles',
      () async {
        final provider = TransactionProvider();
        await provider.initialize();
        final row = expense(100, PaymentMethod.online, inMonth(2));
        await provider.addTransaction(
          income(500, PaymentMethod.cash, inMonth(1)),
        );
        await provider.addTransaction(row);

        expect(provider.paymentSplit.cash, 500);
        expect(provider.paymentSplit.online, -100);

        final ok = await provider.moveToTrash(row.id);
        expect(
          ok,
          isTrue,
          reason: 'the trash must behave for the test to count',
        );

        final split = provider.paymentSplit;
        expect(split.online, 0, reason: 'trashed money does not count');
        expect(split.unspecified, 0, reason: 'it must not slide into a bucket');
        expect(split.cash, 500);
        expect(split.total, provider.balance);
        expect(split.total, 500);
      },
    );

    test(
      'the split follows the selected day, in step with the balance',
      () async {
        final provider = TransactionProvider();
        await provider.initialize();
        await provider.addTransaction(
          income(300, PaymentMethod.cash, inMonth(1)),
        );
        await provider.addTransaction(
          income(400, PaymentMethod.online, inMonth(2)),
        );

        provider.setSelectedDay(inMonth(1));
        var split = provider.paymentSplit;
        expect(split.cash, 300);
        expect(split.online, 0);
        expect(split.total, provider.balance);

        provider.setSelectedDay(inMonth(2));
        split = provider.paymentSplit;
        expect(split.cash, 0);
        expect(split.online, 400);
        expect(split.total, provider.balance);
      },
    );

    test("another participant's trip expense lands in no bucket", () async {
      final provider = TransactionProvider();
      await provider.initialize();
      // The shared-trip rule is expressed by payer id on the row and the
      // "who is me" map the provider already keeps; a journey record is not
      // needed to exercise it in isolation.
      provider.setLocalParticipant('trip-1', 'me');
      await provider.addTransaction(
        expense(
          100,
          PaymentMethod.online,
          inMonth(1),
        ).copyWith(journeyId: 'trip-1', paidByParticipantId: 'sita'),
      );
      await provider.addTransaction(
        expense(
          50,
          PaymentMethod.cash,
          inMonth(2),
        ).copyWith(journeyId: 'trip-1', paidByParticipantId: 'me'),
      );

      final split = provider.paymentSplit;
      expect(split.online, 0, reason: 'sita paid it, so it is not my money');
      expect(split.cash, -50);
      expect(split.total, provider.balance);
    });

    test('a month that is not on screen is not in any bucket', () async {
      final provider = TransactionProvider();
      await provider.initialize();

      // Saved while October (the loaded month) is on screen, dated September.
      final now = DateTime.now();
      final lastMonth = DateTime(now.year, now.month - 1);
      await provider.addTransaction(
        expense(
          999,
          PaymentMethod.cash,
          DateTime(lastMonth.year, lastMonth.month, 3),
        ),
      );

      final split = provider.paymentSplit;
      expect(split.cash + split.online + split.unspecified, 0);
      expect(split.total, provider.balance);
    });
  });

  group('the pure split helper', () {
    test('an empty list is all zeroes', () {
      final split = splitByPaymentMethod(const []);
      expect(split.cash, 0);
      expect(split.online, 0);
      expect(split.unspecified, 0);
      expect(split.total, 0);
    });

    test('each bucket is signed: income adds, expenses subtract', () {
      final day = DateTime(2024, 5, 4, 13, 30);
      final split = splitByPaymentMethod([
        income(100, PaymentMethod.cash, day),
        expense(30, PaymentMethod.cash, day),
        expense(10, null, day),
      ]);
      expect(split.cash, 70);
      expect(split.unspecified, -10);
      expect(split.online, 0);
      expect(split.total, 60);
    });
  });
}
