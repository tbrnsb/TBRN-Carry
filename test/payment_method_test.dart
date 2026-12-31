// Tristate is declared in dart:ui, not in the flutter package.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// A date the fixtures all share, so nothing depends on the clock.
final _day = DateTime(2024, 5, 4, 13, 30);

Expense _expense({PaymentMethod? paid, String description = 'Lunch'}) {
  return Expense(
    amount: 250,
    category: ExpenseCategory.food,
    description: description,
    paymentMethod: paid,
    date: _day,
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  group('how an expense was paid', () {
    test('round-trips through storage', () {
      for (final method in PaymentMethod.values) {
        final restored = Expense.fromJson(_expense(paid: method).toJson());
        expect(restored.paymentMethod, method, reason: method.name);
      }
    });

    test('is stored by name, not by index', () {
      // Reordering the enum must not change what a saved record means.
      expect(
        _expense(paid: PaymentMethod.online).toJson()['paymentMethod'],
        'online',
      );
      expect(
        _expense(paid: PaymentMethod.cash).toJson()['paymentMethod'],
        'cash',
      );
    });

    test('a record written before the field existed loads as unknown', () {
      // The migration story for existing data: the key is simply absent.
      final restored = Expense.fromJson({
        'id': 'old',
        'amount': 100,
        'category': 'food',
        'description': 'Old lunch',
        'date': _day.toIso8601String(),
        'createdAt': _day.toIso8601String(),
      });

      expect(restored.paymentMethod, isNull);
    });

    test('an unrecognised stored value is treated as unknown, not a crash', () {
      // A record written by a future build must still load.
      final restored = Expense.fromJson({
        'id': 'future',
        'amount': 100,
        'category': 'food',
        'description': 'Wallet',
        'paymentMethod': 'crypto',
        'date': _day.toIso8601String(),
        'createdAt': _day.toIso8601String(),
      });

      expect(restored.paymentMethod, isNull);
    });

    test('copyWith keeps the method', () {
      final edited = _expense(paid: PaymentMethod.cash).copyWith(amount: 300);
      expect(edited.paymentMethod, PaymentMethod.cash);
      expect(edited.amount, 300);
    });
  });

  group('the payment method itself', () {
    test('is cash or online, and nothing else', () {
      // Several accounts/wallets was considered and deliberately not built, so
      // the set of answers is asserted: adding a wallet would fail here.
      expect(PaymentMethod.values, [PaymentMethod.cash, PaymentMethod.online]);
    });

    test('has readable labels', () {
      expect(PaymentMethod.cash.label, 'Cash');
      expect(PaymentMethod.online.label, 'Online');
    });

    test('reads a stored name, ignoring an unknown one', () {
      expect(PaymentMethodX.fromName('cash'), PaymentMethod.cash);
      expect(PaymentMethodX.fromName('online'), PaymentMethod.online);
      expect(PaymentMethodX.fromName('CASH'), isNull);
      expect(PaymentMethodX.fromName(null), isNull);
      expect(PaymentMethodX.fromName(''), isNull);
    });
  });

  group('income carries it too', () {
    test('an income round-trips its method', () {
      final income = Income(
        amount: 5000,
        category: 'allowance',
        description: 'Monthly',
        paymentMethod: PaymentMethod.online,
        date: _day,
      );
      final restored = Income.fromJson(income.toJson());

      expect(restored.paymentMethod, PaymentMethod.online);
      expect(restored.category, 'allowance');
    });

    test('an old income with no method still loads', () {
      final restored = Income.fromJson({
        'id': 'old',
        'amount': 5000,
        'type': 'income',
        'category': 'salary',
        'description': 'Salary',
        'date': _day.toIso8601String(),
        'createdAt': _day.toIso8601String(),
      });

      expect(restored.paymentMethod, isNull);
    });
  });

  group('on the screens the user actually sees', () {
    Future<void> settleUi(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    /// Storage wiped before every case (the setUpAll only readies Hive paths),
    /// so cases cannot read each other's leftovers.
    Future<({TransactionProvider transactions, SettingsProvider settings})>
    seed(WidgetTester tester, List<Transaction> items) async {
      return (await tester.runAsync(() async {
        await StorageService().clear();
        final transactions = TransactionProvider();
        final settings = SettingsProvider();
        await transactions.initialize();
        await settings.load();
        for (final item in items) {
          await transactions.addTransaction(item);
        }
        return (transactions: transactions, settings: settings);
      }))!;
    }

    Widget app(
      ({TransactionProvider transactions, SettingsProvider settings}) p,
      Widget home,
    ) {
      return MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(
            value: p.transactions,
          ),
          ChangeNotifierProvider(create: (_) => LocationProvider()),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          home: home,
        ),
      );
    }

    DateTime inMonth(int day) {
      final now = DateTime.now();
      return DateTime(now.year, now.month, day, 9, 30);
    }

    Income income(double amount, PaymentMethod? method, {int day = 1}) {
      return Income(
        amount: amount,
        category: 'salary',
        description: 'Income',
        paymentMethod: method,
        date: inMonth(day),
      );
    }

    Expense expense(double amount, PaymentMethod? method, {int day = 2}) {
      return Expense(
        amount: amount,
        category: ExpenseCategory.food,
        description: 'Expense',
        paymentMethod: method,
        date: inMonth(day),
      );
    }

    /// Hive writes land inside the sheet's own async chain, which cannot
    /// complete in the fake-async zone, so the save tap runs in real async.
    Future<void> saveAndWait(WidgetTester tester, String label) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(label));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settleUi(tester);
    }

    testWidgets(
      'the income form asks how the money arrived, starting on cash',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final p = await seed(tester, const []);

        await tester.pumpWidget(
          app(
            p,
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => IncomeEditSheet.show(context: context),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await settleUi(tester);
        await tester.tap(find.text('open'));
        await settleUi(tester);

        expect(find.text('How did you receive it?'), findsOneWidget);
        expect(find.text('Cash'), findsOneWidget);
        expect(find.text('Online'), findsOneWidget);
        // Cash is the common arrival, so it is preselected — the same default
        // the expense form uses for spending.
        expect(
          tester
              .getSemantics(find.byKey(const ValueKey('pay-cash')))
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('saving an online income persists it as Online', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await seed(tester, const []);

      await tester.pumpWidget(
        app(
          p,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => IncomeEditSheet.show(context: context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, '0.00'),
        '2500',
      );
      await settleUi(tester);
      await tester.tap(find.text('Online'));
      await settleUi(tester);
      await saveAndWait(tester, 'Save income');

      final saved = p.transactions.transactions.whereType<Income>().toList();
      expect(saved.length, 1);
      expect(saved.single.amount, 2500);
      // THE USER REPORT. The money arrived by phone, and the record says so:
      // an online income belongs to the online balance, not to cash by default.
      expect(saved.single.paymentMethod, PaymentMethod.online);

      // And the detail screen says it out loud, next to the category row.
      await tester.pumpWidget(
        app(p, Scaffold(body: IncomeDetailScreen(income: saved.single))),
      );
      await settleUi(tester);
      expect(find.text('Online'), findsOneWidget);
      expect(find.text('Payment'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a successful income save says Income saved', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await seed(tester, const []);

      await tester.pumpWidget(
        app(
          p,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => IncomeEditSheet.show(context: context),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      await tester.enterText(
        find.widgetWithText(TextFormField, '0.00'),
        '2500',
      );
      await settleUi(tester);
      await saveAndWait(tester, 'Save income');

      // The income twin of the expense form's two-word confirmation.
      expect(find.byType(IncomeEditSheet), findsNothing);
      expect(find.text('Income saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the summary shows Cash and Online once an online record exists',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        // A method-ful income, an OLD income whose row predates the field, and
        // an online expense. The old row is not shown as its own bucket; the
        // Cash figure is what the actual balance has left after Online.
        final p = await seed(tester, [
          income(300, PaymentMethod.cash),
          income(200, null, day: 3),
          expense(50, PaymentMethod.online),
        ]);

        await tester.pumpWidget(
          app(p, const Scaffold(body: SafeArea(child: TransactionsScreen()))),
        );
        await settleUi(tester);

        // The two payment amounts reconcile to the all-time balance and
        // appear together below the monthly totals.
        final split = find.byKey(const ValueKey('summary-payment-split'));
        final balance = find.byKey(const ValueKey('summary-actual-balance'));
        expect(
          tester.getRect(split).top,
          greaterThan(tester.getRect(balance).bottom),
        );
        expect(
          tester.getRect(find.byKey(const ValueKey('summary-period'))).bottom,
          lessThan(tester.getRect(balance).top),
        );
        expect(
          find.descendant(of: split, matching: find.byType(AmountText)),
          findsNWidgets(2),
        );
        expect(
          find.descendant(of: split, matching: find.text('Online')),
          findsOneWidget,
        );
        expect(
          tester
              .getRect(find.byKey(const ValueKey('summary-payment-tag')))
              .right,
          closeTo(tester.getRect(split).right, 1),
        );

        final cashValue = find.descendant(
          of: find.byKey(const ValueKey('summary-cash')),
          matching: find.text(
            AppFormat.money(500, symbol: p.settings.currency.symbol),
          ),
        );
        expect(
          tester.getBottomLeft(find.text('Cash')).dy,
          lessThan(tester.getTopLeft(cashValue).dy),
          reason: 'the label sits above its value',
        );

        // Actual balance 450, Online -50, so Cash is 500. The two buckets add
        // back up to the headline, and the legacy 200 is not a third row.
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('summary-cash')),
            matching: find.text(
              AppFormat.money(500, symbol: p.settings.currency.symbol),
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('summary-online')),
            matching: find.text(
              AppFormat.money(-50, symbol: p.settings.currency.symbol),
            ),
          ),
          findsOneWidget,
        );
        // Both amounts stay together in the breakdown.
        expect(
          find.ancestor(
            of: find.byKey(const ValueKey('summary-cash')),
            matching: split,
          ),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(const ValueKey('summary-online')),
            matching: split,
          ),
          findsOneWidget,
        );

        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('an online-dominant month puts Online left at 70%', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await seed(tester, [
        income(300, PaymentMethod.cash),
        expense(50, PaymentMethod.online),
        expense(20, PaymentMethod.online, day: 3),
      ]);

      await tester.pumpWidget(
        app(p, const Scaffold(body: SafeArea(child: TransactionsScreen()))),
      );
      await settleUi(tester);

      // Two online records beat one cash record: Online is the 7-flex
      // dominant bucket on the left, Cash the 3-flex minority tag on the right.
      final online = tester.getRect(
        find.byKey(const ValueKey('summary-online')),
      );
      final cash = tester.getRect(find.byKey(const ValueKey('summary-cash')));
      expect(online.left, lessThan(cash.left));
      expect(online.width, greaterThan(cash.width * 2));
      expect(online.width, lessThan(cash.width * 2.7));
      // The tag names the minority method: cash.
      final tag = find.byKey(const ValueKey('summary-payment-tag'));
      expect(tag, findsOneWidget);
      expect(
        find.descendant(of: tag, matching: find.text('Cash')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('summary-cash')),
          matching: find.text('Cash'),
        ),
        findsOneWidget,
      );
      expect(find.text('Cash'), findsOneWidget);

      // Both amounts survive the reorder and still tile the balance.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('summary-cash')),
          matching: find.text(
            AppFormat.money(300, symbol: p.settings.currency.symbol),
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('summary-online')),
          matching: find.text(
            AppFormat.money(-70, symbol: p.settings.currency.symbol),
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a cash-dominant month keeps Cash left at 70%', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await seed(tester, [
        income(400, PaymentMethod.cash),
        income(100, PaymentMethod.cash, day: 3),
        expense(50, PaymentMethod.online),
      ]);

      await tester.pumpWidget(
        app(p, const Scaffold(body: SafeArea(child: TransactionsScreen()))),
      );
      await settleUi(tester);

      final cash = tester.getRect(find.byKey(const ValueKey('summary-cash')));
      final online = tester.getRect(
        find.byKey(const ValueKey('summary-online')),
      );
      expect(cash.left, lessThan(online.left));
      expect(cash.width, greaterThan(online.width * 2));
      expect(cash.width, lessThan(online.width * 2.7));
      // The tag names the minority method: online.
      final tag = find.byKey(const ValueKey('summary-payment-tag'));
      expect(tag, findsOneWidget);
      expect(
        find.descendant(of: tag, matching: find.text('Online')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('summary-online')),
          matching: find.text('Online'),
        ),
        findsOneWidget,
      );
      expect(find.text('Online'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the summary hides the Unspecified row when every record carries a method',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final p = await seed(tester, [
          income(300, PaymentMethod.cash),
          expense(50, PaymentMethod.online),
        ]);

        await tester.pumpWidget(
          app(p, const Scaffold(body: SafeArea(child: TransactionsScreen()))),
        );
        await settleUi(tester);

        expect(find.text('Cash'), findsOneWidget);
        // Tied counts keep Cash left, with Online on the right.
        final tag = find.byKey(const ValueKey('summary-payment-tag'));
        expect(tag, findsOneWidget);
        expect(
          find.descendant(of: tag, matching: find.text('Online')),
          findsOneWidget,
        );
        expect(find.text('Online'), findsOneWidget);
        expect(find.text('Unspecified'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a cash-only ledger shows no split and no method tag', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // Only one method has rows anywhere, and the month has no online
      // record, so there is no minority to name and nothing to split.
      final p = await seed(tester, [
        income(300, PaymentMethod.cash),
        expense(50, PaymentMethod.cash),
      ]);

      await tester.pumpWidget(
        app(p, const Scaffold(body: SafeArea(child: TransactionsScreen()))),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('summary-payment-split')), findsNothing);
      expect(find.byKey(const ValueKey('summary-payment-tag')), findsNothing);
      expect(find.text('Cash'), findsNothing);
      expect(find.text('Online'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the summary hides the split when this month has no Online row',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final now = DateTime.now();
        // Online money exists, but in the PREVIOUS month only. The strip is
        // news about the month being browsed, so it must not appear while the
        // ledger is showing cash-only May.
        final p = await seed(tester, [
          income(300, PaymentMethod.cash),
          Expense(
            amount: 50,
            category: ExpenseCategory.food,
            description: 'Last month online',
            paymentMethod: PaymentMethod.online,
            date: DateTime(now.year, now.month - 1, 15, 9, 30),
          ),
        ]);

        await tester.pumpWidget(
          app(p, const Scaffold(body: SafeArea(child: TransactionsScreen()))),
        );
        await settleUi(tester);

        expect(
          find.byKey(const ValueKey('summary-payment-split')),
          findsNothing,
          reason: 'no Online transaction in the browsed month',
        );
        expect(
          find.byKey(const ValueKey('summary-payment-tag')),
          findsNothing,
          reason: 'no split means no method tag beside Balance now',
        );
        expect(find.text('Cash'), findsNothing);
        expect(find.text('Online'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('editing an income keeps its method unless it is changed', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await seed(tester, [income(400, PaymentMethod.online)]);
      // Named for what it is rather than `income`, which is the name of the
      // fixture helper above — a local of the same name would be an error to
      // reference before its declaration.
      final original = p.transactions.transactions.whereType<Income>().single;

      await tester.pumpWidget(
        app(
          p,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => IncomeEditSheet.show(
                    context: context,
                    existing: original,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.text('open'));
      await settleUi(tester);

      // The picker starts on what was saved, not on cash.
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('pay-online')))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );

      await tester.enterText(find.widgetWithText(TextFormField, '400'), '450');
      await settleUi(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 310);
      addTearDown(tester.view.resetViewInsets);
      await settleUi(tester);
      final bar = find.byKey(const ValueKey('income-save-bar'));
      expect(tester.getBottomLeft(bar).dy, lessThanOrEqualTo(915 - 310));
      expect(find.text('Save changes').hitTestable(), findsOneWidget);
      await saveAndWait(tester, 'Save changes');

      final edited = p.transactions.transactions.whereType<Income>().single;
      // Untouched picker → untouched record, with the amount edit applied.
      expect(edited.amount, 450);
      expect(edited.paymentMethod, PaymentMethod.online);
    });

    testWidgets(
      'editing a legacy income stays Unspecified until the user picks one',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final legacy = income(200, null);
        final p = await seed(tester, [legacy]);

        await tester.pumpWidget(
          app(
            p,
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => IncomeEditSheet.show(
                      context: context,
                      existing: legacy,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await settleUi(tester);
        await tester.tap(find.text('open'));
        await settleUi(tester);

        // The picker DISPLAYS cash, as a starting place — but saving without
        // touching it must not write a guess into the user's data.
        await saveAndWait(tester, 'Save changes');
        var stored = p.transactions.transactions.whereType<Income>().single;
        expect(
          stored.paymentMethod,
          isNull,
          reason: 'saving without choosing must not backfill null to cash',
        );

        // Now the user actively edits: re-open the sheet on the reloaded row
        // and pick Online. The choice lands.
        final reloaded = p.transactions.transactions.whereType<Income>().single;
        await tester.pumpWidget(
          app(
            p,
            Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => IncomeEditSheet.show(
                      context: context,
                      existing: reloaded,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        );
        await settleUi(tester);
        await tester.tap(find.text('open'));
        await settleUi(tester);
        await tester.tap(find.text('Online'));
        await settleUi(tester);
        await saveAndWait(tester, 'Save changes');

        stored = p.transactions.transactions.whereType<Income>().single;
        expect(stored.paymentMethod, PaymentMethod.online);
      },
    );
  });
}
