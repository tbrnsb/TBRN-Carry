// N2's Ask: log a backdated expense at the TIME it happened, and total up an
// exact amount on a keypad that never submits the form.
//
// Three behaviours, so three groups:
//
//  - the date chip names the time the row will carry (`Today, 7:43 PM`) — before
//    N2 it dropped its own half of the timestamp and a 09:15 expense announced
//    only its day, a time the user never set;
//  - the calculator fills the amount field from inside the sheet and never
//    presses Done on the user's behalf — an accidental Enter once filed a row;
//  - the `Now` chip is the reset to the present both pickers need.
//
// The form is driven the way production opens it: `AddExpenseSheet.show`
// through a modal route, against the real providers.

import 'dart:async';

import 'package:daily_companion/screens/transactions/income_detail_screen.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart' show ImageSource;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/category_more_sheet.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/utils/format.dart';

import 'transactions_hidden_save_test.dart' show settleUi, useTallPhone;
import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<TransactionProvider> seedProviders() async {
    final p = TransactionProvider();
    await p.initialize();
    return p;
  }

  Future<void> pumpSheet(
    WidgetTester tester, {
    Expense? existing,
    bool income = false,
    required TransactionProvider transactions,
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
          ChangeNotifierProvider(create: (_) => LocationProvider()),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          darkTheme: AppTheme.dark(),
          themeMode: ThemeMode.dark,
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => income
                      ? IncomeEditSheet.show(context: context)
                      : AddExpenseSheet.show(context, existing: existing),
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

  testWidgets(
    'save part of one income and keep the salary and cash balance intact',
    (t) async {
      useTallPhone(t);
      final ledger = (await t.runAsync(seedProviders))!;
      await pumpSheet(t, transactions: ledger, income: true);
      expect(find.text('0.00'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(
        t
            .widget<TextFormField>(find.byType(TextFormField).first)
            .controller!
            .text,
        isEmpty,
      );
      await t.enterText(find.byType(TextFormField).first, '80000');
      await t.pump();
      final purpose = find.text('Decide later');
      await t.ensureVisible(purpose.last);
      await t.tap(purpose.last);
      await settleUi(t);
      expect(find.text('Reserve for investing'), findsNothing);
      await t.tap(find.text('Put into savings').last);
      await settleUi(t);
      final field = find.byKey(const ValueKey('income-to-savings'));
      await t.enterText(field, '80001');
      await t.pump();
      await t.tap(find.text('Save income'));
      await settleUi(t);
      expect(find.text('You can’t save more than this income'), findsOneWidget);
      expect(ledger.money().total, 0);
      await t.enterText(field, '10000');
      await t.pump();
      expect(find.textContaining('70,000'), findsOneWidget);
      await t.runAsync(() async {
        await t.tap(find.text('Save income'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await settleUi(t);
      expect(ledger.money().protected, 1000000);
      expect(ledger.money().everyday, 7000000);
      expect(ledger.actualBalance, 80000);
      expect(ledger.allLiveMyLedgerTransactions(), hasLength(1));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'a planned custom category below recent records its actual note once',
    (t) async {
      useTallPhone(t);
      final ledger = (await t.runAsync(() async {
        final p = await seedProviders();
        await p.addTransaction(
          Income(amount: 80000, category: 'salary', description: 'Salary'),
        );
        await p.addTransaction(
          Expense(
            amount: 10,
            category: ExpenseCategory.travel,
            description: 'Bus',
          ),
        );
        final item = await p.createTransactionCategory(
          CustomCategory(
            name: 'Kitchen',
            kind: CategoryKind.expense,
            iconKey: 'cafe',
          ),
        );
        final s = p.money();
        await p.editPlan(s, (plan) {
          plan.groups['home'] = 'Home';
          plan.changeGroup('home', s.window.start, 1200000);
          plan.fundCategory(item!.id, 'home', s.window.start, 500000);
        });
        return p;
      }))!;
      final id = ledger.money().categories.keys.single;
      final free = ledger.money().free;
      await pumpSheet(t, transactions: ledger);
      double y(String s) => t.getTopLeft(find.text(s)).dy;
      expect(y('From Money plan'), greaterThan(y('Recent categories')));
      expect(y('From Money plan'), lessThan(y('All categories')));
      expect(find.text('Kitchen'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('tile-$id')));
      await t.pump();
      await t.enterText(find.byType(TextFormField).first, '500');
      await t.enterText(find.byType(TextFormField).at(1), 'Rice and spices');
      await t.pump();
      await t.runAsync(() async {
        await t.tap(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(t);
      final after = ledger.money();
      expect(after.purchases.single.description, 'Rice and spices');
      expect(after.purchases.single.customCategoryId, id);
      expect(after.categories[id]!.left, 450000);
      expect(after.groupFunds['home'], 700000);
      expect(after.free, free);
      expect(t.takeException(), isNull);
    },
  );

  group('the date chip says the moment the row will carry', () {
    testWidgets('a fresh sheet labels today with a clock time', (tester) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      final chipLabel = tester
          .widget<Text>(
            find.descendant(
              of: find.byType(ActionChip),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Text &&
                    RegExp(r'Today, \d{1,2}:\d{2}[ \u202F][AP]M')
                        .hasMatch(w.data ?? ''),
              ),
            ),
          )
          .data;
      expect(
        chipLabel,
        isNotNull,
        reason:
            'the chip used to show only "Today" while the row it filed '
            'carried an entire timestamp — the time must be on the label it '
            'is filed with',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('editing a row filed at 9:15 AM keeps the time', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      final now = DateTime.now();
      final stored = Expense(
        amount: 120,
        category: ExpenseCategory.food,
        description: 'Morning coffee',
        date: DateTime(now.year, now.month, now.day, 9, 15),
      );
      await pumpSheet(tester, existing: stored, transactions: transactions);

      // Both chips carry the stored clock now: the date chip says
      // "Today, 9:15 AM" and any bare clock says "9:15 AM" — two matches.
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && (w.data ?? '').contains('9:15'),
        ),
        findsWidgets,
        reason:
            'the stored row carried 9:15; the chips must say so, not '
            'reset the time to midnight',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('the calculator fills the amount and owns nothing else', () {
    testWidgets('an expression ends in the amount field, form still open', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      final before = transactions.filteredTransactions.length;
      await pumpSheet(tester, transactions: transactions);

      await tester.tap(find.byIcon(Icons.calculate_outlined));
      await settleUi(tester);

      for (final key in ['1', '2', '+', '3 * 4']) {
        // The keypad writes the EXPRESSION; `*` arrives through the × key.
        // Keys by their ValueKey: the empty display also renders a plain "0",
        // so text finders are ambiguous by design.
        for (final digit in key.split('')) {
          final label = digit == '*' ? '×' : digit;
          if (label != ' ') {
            await tester.tap(find.byKey(ValueKey('calc-key-$label')));
          }
          await tester.pump(const Duration(milliseconds: 50));
        }
      }
      await tester.tap(find.byKey(const ValueKey('calc-done')));
      await settleUi(tester);

      expect(
        find.byType(AddExpenseSheet),
        findsOneWidget,
        reason: 'Done fills the amount; the FORM decides when to submit',
      );
      expect(
        tester.widget<TextFormField>(
          find.widgetWithText(TextFormField, '24').first,
        ),
        isNotNull,
      );
      expect(
        transactions.filteredTransactions.length,
        before,
        reason: 'the calculator filled an amount; it never files a row',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the calculator action row has one primary button', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      await tester.tap(find.byIcon(Icons.calculate_outlined));
      await settleUi(tester);

      AppButton button(String key) =>
          tester.widget<AppButton>(find.byKey(ValueKey(key)));

      // Done files the answer: primary fill. "=" works it out: secondary
      // outline. Clear is the quiet text action.
      expect(button('calc-done').level, AppButtonLevel.primary);
      expect(button('calc-equals').level, AppButtonLevel.secondary);
      expect(button('calc-clear').level, AppButtonLevel.tertiary);
      for (final key in ['calc-clear', 'calc-equals', 'calc-done']) {
        expect(
          tester.getSize(find.byKey(ValueKey(key))).height,
          greaterThanOrEqualTo(48),
          reason: '$key keeps its 48dp target',
        );
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('divide by zero is an inline answer, not a stopped flow', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      await tester.tap(find.byIcon(Icons.calculate_outlined));
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('calc-key-1')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('calc-key-÷')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('calc-key-0')));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(find.byKey(const ValueKey('calc-done')));
      await settleUi(tester);

      expect(
        find.byType(AddExpenseSheet),
        findsOneWidget,
        reason: 'the error leaves the FORM open',
      );
      expect(
        find.byKey(const ValueKey('calculator-sheet')),
        findsOneWidget,
        reason:
            'the error keeps the CALCULATOR open so it can be corrected, '
            'not dismissed with the answer missing',
      );
      expect(find.textContaining('divide by zero'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('receipt photo entry', () {
    const picker = MethodChannel('plugins.flutter.io/image_picker');
    const scanner = MethodChannel('com.tbrnsb.daily_companion/receipt');
    const photoPath = '/cache/receipt.jpg';
    String? pickedPath;
    ImageSource? pickedSource;
    FutureOr<List<String>>? lines;
    var scans = 0;

    setUp(() {
      pickedPath = photoPath;
      pickedSource = null;
      lines = [
        'Subtotal Rs. 500',
        'Grand total Rs. 565.75',
        'Balance due Rs. 65.75',
      ];
      scans = 0;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(picker, (call) async {
        expect(call.method, 'pickImage');
        pickedSource = ImageSource.values[call.arguments['source'] as int];
        expect(call.arguments['requestFullMetadata'], isFalse);
        return pickedPath;
      });
      messenger.setMockMethodCallHandler(scanner, (call) async {
        expect(call.method, 'readLines');
        expect(call.arguments, photoPath);
        scans++;
        return lines;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(picker, null);
        messenger.setMockMethodCallHandler(scanner, null);
      });
    });

    final amountField = find.byKey(const ValueKey('amount-field'));
    String amount(WidgetTester tester) =>
        tester.widget<TextFormField>(amountField).controller!.text;

    void expectScanAtFormEdge(WidgetTester tester) {
      final scan = find.text('Scan receipt');
      final field = find.byType(TextFormField).first;
      expect(
        tester.getRect(scan).right,
        closeTo(tester.getRect(field).right, 1),
      );
      expect(
        tester.getRect(scan).left,
        greaterThan(tester.getRect(find.text('Details')).right),
      );
    }

    Future<void> pick(WidgetTester tester, String action) async {
      expectScanAtFormEdge(tester);
      await tester.tap(find.text('Scan receipt'));
      await settleUi(tester);
      await tester.tap(find.text(action));
      await settleUi(tester);
    }

    testWidgets(
      'income scanning sits beside Details and waits for an explicit choice',
      (tester) async {
        useTallPhone(tester);
        final transactions = await seedProviders();
        final before = transactions.filteredTransactions.length;
        await pumpSheet(tester, transactions: transactions, income: true);
        final scan = find.text('Scan receipt');
        expect(
          tester.getCenter(scan).dy,
          closeTo(tester.getCenter(find.text('Details')).dy, 2),
        );
        expect(
          tester.getCenter(scan).dx,
          greaterThan(tester.getCenter(find.text('Details')).dx),
        );
        await pick(tester, 'Choose from gallery');
        await tester.tap(find.text('Grand total Rs. 565.75'));
        await settleUi(tester);
        expect(find.byType(IncomeEditSheet), findsOneWidget);
        expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField).first)
              .controller!
              .text,
          '565.75',
        );
        expect(transactions.filteredTransactions.length, before);
      },
    );

    testWidgets('only a chosen receipt total fills the editable amount', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      final before = transactions.filteredTransactions.length;
      await pumpSheet(tester, transactions: transactions);

      await pick(tester, 'Choose from gallery');

      expect(pickedSource, ImageSource.gallery);
      expect(amount(tester), isEmpty);
      expect(find.text('Grand total Rs. 565.75'), findsOneWidget);
      expect(find.text('Subtotal Rs. 500'), findsNothing);
      await tester.tap(find.text('Balance due Rs. 65.75'));
      await settleUi(tester);

      expect(find.byType(AddExpenseSheet), findsOneWidget);
      expect(amount(tester), '65.75');
      expect(transactions.filteredTransactions.length, before);
      await tester.enterText(amountField, '66.25');
      expect(amount(tester), '66.25');
    });

    testWidgets('cancelled picks and dismissed scans keep the typed amount', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);
      await tester.enterText(amountField, '10.25');

      pickedPath = null;
      await pick(tester, 'Take a photo');
      expect(pickedSource, ImageSource.camera);
      expect(scans, 0);
      expect(find.text('Receipt total'), findsNothing);
      expect(amount(tester), '10.25');

      pickedPath = photoPath;
      final pending = Completer<List<String>>();
      lines = pending.future;
      await pick(tester, 'Take a photo');
      expect(find.text('Reading receipt…'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      pending.complete(['Grand total Rs. 565.75']);
      await settleUi(tester);

      expect(find.text('Receipt total'), findsNothing);
      expect(amount(tester), '10.25');
    });

    testWidgets('retry a failed scan without losing the typed amount', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);
      await tester.enterText(amountField, '10');
      lines = null;
      await pick(tester, 'Take a photo');
      expect(find.textContaining('Couldn’t read'), findsOneWidget);
      lines = ['Total Rs. 98.50'];
      await tester.tap(find.text('Try another photo'));
      await settleUi(tester);
      await tester.tap(find.text('Choose from gallery'));
      await settleUi(tester);
      expect(scans, 2);
      expect(amount(tester), '10.00');
      await tester.tap(find.text('Total Rs. 98.50'));
      await settleUi(tester);
      expect(double.parse(amount(tester)), 98.5);
    });

    testWidgets('a photo without a total leaves manual entry available', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);
      lines = ['Subtotal Rs. 42.25', 'VAT Rs. 5.49'];

      await pick(tester, 'Choose from gallery');
      expect(find.textContaining('No total found.'), findsOneWidget);
      await tester.tap(find.text('View receipt text'));
      await settleUi(tester);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        'Subtotal Rs. 42.25\nVAT Rs. 5.49',
      );
      await tester.tap(find.text('Enter amount manually'));
      await settleUi(tester);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: amountField,
                matching: find.byType(EditableText),
              ),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(amount(tester), isEmpty);
      await tester.enterText(amountField, '47.74');
      expect(amount(tester), '47.74');
    });
  });

  group('the Now chip returns both hands to the present', () {
    testWidgets('editing a backdated row and pressing Now files today', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      final stored = Expense(
        amount: 120,
        category: ExpenseCategory.food,
        description: 'Old one',
        date: DateTime(2026, 1, 2, 8, 0),
      );
      await pumpSheet(tester, existing: stored, transactions: transactions);

      await tester.tap(find.text('Now'));
      await settleUi(tester);

      final chipLabel = tester
          .widget<Text>(
            find.descendant(
              of: find.byType(ActionChip),
              matching: find.byWidgetPredicate(
                (w) =>
                    w is Text &&
                    RegExp(r'Today, \d{1,2}:\d{2}[ \u202F][AP]M')
                        .hasMatch(w.data ?? ''),
              ),
            ),
          )
          .data;
      expect(
        chipLabel,
        isNotNull,
        reason: 'Now resets BOTH the day and the time to the present',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('a stored half-hour is written on every screen that reads it', () {
    testWidgets('the detail screen spells out 9:15', (tester) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      final now = DateTime.now();
      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 500,
            category: ExpenseCategory.food,
            description: 'Backdated breakfast',
            date: DateTime(now.year, now.month, now.day, 9, 15),
          ),
        ),
      );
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
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.dark,
            home: ExpenseDetailScreen(
              expense: transactions.filteredTransactions.first as Expense,
            ),
          ),
        ),
      );
      await settleUi(tester);
      expect(
        find.textContaining('9:15'),
        findsOneWidget,
        reason:
            'an expense filed at 9:15 shows 9:15 on its detail, not a '
            'bare day',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('one date control, not three', () {
    testWidgets('the chip carries day and clock, and Now sits beside it', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      // THE CHIP: day AND clock in one label, keyed as before.
      final chip = find.byKey(const ValueKey('expense-date-chip'));
      expect(chip, findsOneWidget);
      final label = tester
          .widget<Text>(find.descendant(of: chip, matching: find.byType(Text)))
          .data!;
      expect(
        RegExp(r'^Today, \d{1,2}:\d{2}[ \u202F][AP]M$').hasMatch(label),
        isTrue,
        reason: 'the combined chip names the day and the clock, "$label"',
      );

      // NO separate time chip: a bare clock label is the second control the
      // old sheet asked the user to read.
      expect(
        find.byWidgetPredicate(
          (w) => w is Text && RegExp(r'^\d{2}:\d{2}$').hasMatch(w.data ?? ''),
        ),
        findsNothing,
      );

      // And the reset is still there.
      expect(find.text('Now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the chip opens the date, then the clock', (tester) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      final now = DateTime.now();
      // Pick the day BEFORE today so the chip visibly changes; on the 1st the
      // only in-range neighbour is tomorrow (lastDate is now + 1 day).
      final picked = now.day > 1
          ? DateTime(now.year, now.month, now.day - 1)
          : DateTime(now.year, now.month, now.day + 1);
      final dayText = DateFormat.d().format(picked);

      await tester.tap(find.byKey(const ValueKey('expense-date-chip')));
      await settleUi(tester);
      // DATE FIRST, not the clock.
      expect(find.byType(DatePickerDialog), findsOneWidget);

      await tester.tap(find.text(dayText).last);
      await settleUi(tester);
      await tester.tap(find.text('OK').last);
      await settleUi(tester);
      // THEN the clock, in the same flow.
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await tester.tap(find.text('OK').last);
      await settleUi(tester);

      // The sheet is still the thing the user is in, and the chip carries the
      // picked moment — day and clock.
      expect(find.byType(AddExpenseSheet), findsOneWidget);
      final chip = find.byKey(const ValueKey('expense-date-chip'));
      final expectedDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        now.hour,
        now.minute,
      );
      expect(
        tester
            .widget<Text>(
              find.descendant(of: chip, matching: find.byType(Text)),
            )
            .data,
        AppFormat.chipDateTime(expectedDate),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Now puts the chip back to the present after a pick', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      // Move the chip away from now: date, then clock, both committed.
      await tester.tap(find.byKey(const ValueKey('expense-date-chip')));
      await settleUi(tester);
      final now = DateTime.now();
      final picked = now.day > 1
          ? DateTime(now.year, now.month, now.day - 1)
          : DateTime(now.year, now.month, now.day + 1);
      await tester.tap(find.text(DateFormat.d().format(picked)).last);
      await settleUi(tester);
      await tester.tap(find.text('OK').last);
      await settleUi(tester);
      await tester.tap(find.text('OK').last);
      await settleUi(tester);

      // Reset, and the chip says today again.
      await tester.tap(find.text('Now'));
      await settleUi(tester);
      final label = tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(const ValueKey('expense-date-chip')),
              matching: find.byType(Text),
            ),
          )
          .data!;
      expect(
        RegExp(r'^Today, \d{1,2}:\d{2}[ \u202F][AP]M$').hasMatch(label),
        isTrue,
        reason: 'Now resets the chip, "$label"',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('recent and all categories', () {
    Future<void> seedOneRecent(WidgetTester tester) async {
      final storage = StorageService();
      await tester.runAsync(
        () => storage.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
          ),
        ),
      );
    }

    Future<void> seedTwoRecents(WidgetTester tester) async {
      final storage = StorageService();
      final now = DateTime.now();
      await tester.runAsync(() async {
        await storage.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: now,
          ),
        );
        await storage.addTransaction(
          Expense(
            amount: 30,
            category: ExpenseCategory.travel,
            description: 'Bus',
            date: now.subtract(const Duration(minutes: 5)),
          ),
        );
      });
    }

    testWidgets('recents follow description and lead all categories', (
      tester,
    ) async {
      useTallPhone(tester);
      await seedOneRecent(tester);
      final transactions = (await tester.runAsync(seedProviders))!;
      await pumpSheet(tester, transactions: transactions);

      expect(find.text('Recent categories'), findsOneWidget);
      expect(find.text('All categories'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      final food = tester.getTopLeft(find.text('Food').first);
      expect(
        food.dy,
        greaterThan(tester.getTopLeft(find.text('Description (optional)')).dy),
      );
      final gear = tester.getTopLeft(find.text('Gear'));
      expect(
        food.dy,
        lessThanOrEqualTo(gear.dy),
        reason: 'a recent category leads the row it belongs to',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('only the two recent shortcuts repeat in All', (tester) async {
      useTallPhone(tester);
      await seedTwoRecents(tester);
      final transactions = (await tester.runAsync(seedProviders))!;
      await pumpSheet(tester, transactions: transactions);

      // Shortcuts repeat in the complete grid. All other names appear once.
      for (final name in ['Food', 'Travel']) {
        expect(find.text(name), findsNWidgets(2));
      }
      for (final name in [
        'Gear',
        'Housing',
        'Other',
        'Health',
        'Utilities',
        'Shopping',
        'Entertainment',
      ]) {
        expect(find.text(name), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('More searches the full list, customs included', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = (await tester.runAsync(() async {
        final p = await seedProviders();
        await p.addCustomCategory('Coffee');
        return p;
      }))!;
      await pumpSheet(tester, transactions: transactions);

      // Custom names remain searchable without crowding the built-ins.
      expect(find.text('Coffee'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('category-more')));
      await settleUi(tester);

      expect(
        find.descendant(
          of: find.byType(CategoryMoreSheet),
          matching: find.text('All categories'),
        ),
        findsOneWidget,
      );
      final field = find.byKey(const ValueKey('category-search-field'));
      expect(field, findsOneWidget);

      await tester.enterText(field, 'cof');
      await settleUi(tester);

      final sheet = find.byType(CategoryMoreSheet);
      expect(
        find.descendant(of: sheet, matching: find.text('Coffee')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Housing')),
        findsNothing,
        reason: 'filtered out',
      );

      await tester.tap(
        find.descendant(
          of: find.byType(CategoryMoreSheet),
          matching: find.text('Coffee'),
        ),
      );
      await settleUi(tester);

      expect(
        find.byType(CategoryMoreSheet),
        findsNothing,
        reason: 'choosing a row closes the sheet',
      );
      // The selected chip carries the NAME, not the generic Other bucket. The
      // row itself is the value now; there is no separate "Filed under" line.
      expect(
        find.byKey(const ValueKey('category-selected-custom:coffee')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('category-selected-custom:coffee')),
          matching: find.text('Coffee'),
        ),
        findsOneWidget,
      );
      expect(find.text('Other'), findsOneWidget);
      expect(find.textContaining('Filed under'), findsNothing);
      expect(find.text('More'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a custom category chosen from More keeps its name in the chip',
      (tester) async {
        useTallPhone(tester);
        final transactions = (await tester.runAsync(() async {
          final p = await seedProviders();
          await p.addCustomCategory('Kopi');
          return p;
        }))!;
        await pumpSheet(tester, transactions: transactions);

        await tester.tap(find.byKey(const ValueKey('category-more')));
        await settleUi(tester);
        await tester.enterText(
          find.byKey(const ValueKey('category-search-field')),
          'kopi',
        );
        await settleUi(tester);
        await tester.tap(
          find.descendant(
            of: find.byType(CategoryMoreSheet),
            matching: find.text('Kopi'),
          ),
        );
        await settleUi(tester);

        // The name travels with the selection; the chip says Kopi, not Other.
        final chip = find.byKey(
          const ValueKey('category-selected-custom:kopi'),
        );
        expect(chip, findsOneWidget);
        expect(
          find.descendant(of: chip, matching: find.text('Kopi')),
          findsOneWidget,
        );
        expect(find.text('Other'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a built-in chosen from More still selects its category', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = (await tester.runAsync(seedProviders))!;
      await pumpSheet(tester, transactions: transactions);

      await tester.tap(find.byKey(const ValueKey('category-more')));
      await settleUi(tester);
      await tester.enterText(
        find.byKey(const ValueKey('category-search-field')),
        'housing',
      );
      await settleUi(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(CategoryMoreSheet),
          matching: find.text('Housing'),
        ),
      );
      await settleUi(tester);

      // The selected built-in is a chip in its own name; Other is never the
      // fallback a built-in lands on.
      expect(find.text('Housing'), findsOneWidget);
      expect(find.text('Other'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a search with no match says so instead of an empty sheet', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = (await tester.runAsync(seedProviders))!;
      await pumpSheet(tester, transactions: transactions);

      await tester.tap(find.byKey(const ValueKey('category-more')));
      await settleUi(tester);
      await tester.enterText(
        find.byKey(const ValueKey('category-search-field')),
        'zzzz',
      );
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('category-search-empty')),
        findsOneWidget,
      );
      expect(find.textContaining('zzzz'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('More is never selected; the chosen Other leads as itself', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final transactions = await seedProviders();
      await pumpSheet(
        tester,
        transactions: transactions,
        existing: Expense(
          amount: 250,
          category: ExpenseCategory.other,
          customCategoryName: 'Kopi',
          description: 'Flat white',
          date: DateTime.now(),
        ),
      );

      // The value behind More is drawn as the category it is, first in the
      // row, in its own name and icon. More remains a plain door at the end.
      final selected = find.byKey(
        const ValueKey('category-selected-custom:kopi'),
      );
      expect(selected, findsOneWidget);
      expect(find.text('Kopi'), findsWidgets);
      final more = tester.widget<Semantics>(
        find.byKey(const ValueKey('category-more')),
      );
      expect(more.properties.selected, isFalse);
      expect(tester.takeException(), isNull);
    });
  });

  group('the save button follows the amount', () {
    testWidgets('Save expense is the same 52dp control as Save income', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      final button = find.descendant(
        of: find.byKey(const ValueKey('expense-save-bar')),
        matching: find.byType(AppButton),
      );
      expect(button, findsOneWidget);
      expect(tester.getSize(button).height, 52);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no amount, no enabled save; an amount enables it', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      AppButton save() => tester.widget<AppButton>(
        find.descendant(
          of: find.byKey(const ValueKey('expense-save-bar')),
          matching: find.byType(AppButton),
        ),
      );

      expect(
        save().onPressed,
        isNull,
        reason: 'a blank amount cannot be saved, so the button says so',
      );
      // Tapping it writes nothing.
      await tester.tap(find.text('Save expense'));
      await tester.pump();
      expect(find.byType(AddExpenseSheet), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, '250');
      await tester.pump();
      expect(save().onPressed, isNotNull);

      await tester.enterText(find.byType(TextFormField).first, '0');
      await tester.pump();
      expect(
        save().onPressed,
        isNull,
        reason: 'zero is not an amount, which matches the validator',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('a save confirms in two words', () {
    testWidgets('save closes the sheet while GPS is pending and keeps edits', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      const geolocator = MethodChannel('flutter.baseflow.com/geolocator');
      final messenger = tester.binding.defaultBinaryMessenger;
      // The platform channel and Hive complete outside the fake frame clock.
      late final Completer<void> gpsRequested;
      late final Completer<Map<String, Object>> gpsFix;
      late final Completer<void> backfilled;
      await tester.runAsync(() async {
        gpsRequested = Completer<void>();
        gpsFix = Completer<Map<String, Object>>();
        backfilled = Completer<void>();
      });
      messenger.setMockMethodCallHandler(geolocator, (call) async {
        switch (call.method) {
          case 'isLocationServiceEnabled':
            return true;
          case 'checkPermission':
            return 3;
          case 'getCurrentPosition':
            gpsRequested.complete();
            return gpsFix.future;
        }
        throw MissingPluginException(call.method);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(geolocator, null));

      await tester.enterText(find.byType(TextFormField).first, '250');
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
        await gpsRequested.future.timeout(const Duration(seconds: 2));
      });
      await settleUi(tester);

      final stored = transactions.allLiveTransactions().single as Expense;
      expect(StorageService().getTransaction(stored.id)?.amount, 250);
      expect(stored.hasCoordinates, isFalse);
      expect(gpsFix.isCompleted, isFalse);
      expect(find.byType(AddExpenseSheet), findsNothing);
      expect(find.text('Expense saved'), findsOneWidget);

      void observeBackfill() {
        if (transactions.allLiveTransactions().single.hasCoordinates) {
          backfilled.complete();
        }
      }

      transactions.addListener(observeBackfill);
      addTearDown(() => transactions.removeListener(observeBackfill));
      await tester.runAsync(() async {
        expect(
          await transactions.updateTransaction(stored.copyWith(amount: 300)),
          isTrue,
        );
        gpsFix.complete({
          'latitude': 27.7172,
          'longitude': 85.324,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });
        await backfilled.future.timeout(const Duration(seconds: 2));
      });
      await settleUi(tester);

      final enriched = StorageService().getTransaction(stored.id);
      expect(enriched?.amount, 300);
      expect(enriched?.latitude, 27.7172);
      expect(enriched?.longitude, 85.324);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a successful save says Expense saved', (tester) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      await tester.enterText(find.byType(TextFormField).first, '250');
      // The Save button enables on the amount's frame.
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await settleUi(tester);

      expect(find.byType(AddExpenseSheet), findsNothing);
      expect(find.text('Expense saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the form names the record it files', () {
    testWidgets('a new expense is titled Add expense', (tester) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(tester, transactions: transactions);

      expect(find.text('Add expense'), findsOneWidget);
      expect(
        find.text('Add transaction'),
        findsNothing,
        reason:
            'the chooser names the decision; the form files one expense and '
            'must not keep claiming to be the chooser',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('editing an expense is titled Edit expense', (tester) async {
      useTallPhone(tester);
      final transactions = await seedProviders();
      await pumpSheet(
        tester,
        transactions: transactions,
        existing: Expense(
          amount: 120,
          category: ExpenseCategory.food,
          description: 'Morning coffee',
          date: DateTime.now(),
        ),
      );

      expect(find.text('Edit expense'), findsOneWidget);
      expect(find.text('Edit transaction'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the body scrolls clear of the sticky Save bar', () {
    for (final size in <Size>[
      TestViewports.phoneSmall,
      TestViewports.phonePortrait,
    ]) {
      testWidgets(
        'the save bar sits fully on screen at 1.3x on ${size.width.toInt()}dp',
        (tester) async {
          useViewport(tester, size);
          tester.platformDispatcher.textScaleFactorTestValue = 1.3;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final transactions = await seedProviders();
          await pumpSheet(tester, transactions: transactions);

          final media = MediaQuery.of(
            tester.element(find.byType(AddExpenseSheet)),
          );
          final sheet = tester.getRect(find.byType(AddExpenseSheet));
          final bar = tester.getRect(
            find.byKey(const ValueKey('expense-save-bar')),
          );
          final button = tester.getRect(
            find.descendant(
              of: find.byKey(const ValueKey('expense-save-bar')),
              matching: find.byType(AppButton),
            ),
          );

          expect(sheet.top, greaterThanOrEqualTo(0));
          expect(bar.top, greaterThanOrEqualTo(0));
          expect(
            bar.bottom,
            lessThanOrEqualTo(media.size.height),
            reason: 'the save bar must not hang below the viewport',
          );
          expect(button.height, 52);
          expect(
            media.size.height - button.bottom,
            greaterThanOrEqualTo(16),
            reason: 'the bar keeps its 16dp margin above the bottom edge',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    for (final scale in <double>[1.0, 1.3]) {
      testWidgets(
        'at ${scale}x the form scrolls and the last field clears the bar',
        (tester) async {
          // A short phone: that is the viewport where the form genuinely
          // needs to scroll. On a tall one the shorter chip row now fits,
          // which is a good outcome, not a broken test.
          useViewport(tester, TestViewports.phoneSmall);
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final transactions = await seedProviders();
          await pumpSheet(tester, transactions: transactions);

          final scrollView = find.byKey(const ValueKey('expense-form-scroll'));
          final scrollable = tester.state<ScrollableState>(
            find
                .descendant(of: scrollView, matching: find.byType(Scrollable))
                .first,
          );
          expect(
            scrollable.position.maxScrollExtent,
            greaterThan(0),
            reason:
                'the amount, categories, description, payment and date row '
                'together are taller than the phone; the body must scroll',
          );

          // The form leaves one 16dp step between its last picker and the
          // pinned save action; the bar itself is a sibling, so it cannot
          // cover the field.
          final padding =
              tester.widget<SingleChildScrollView>(scrollView).padding
                  as EdgeInsets;
          expect(padding.bottom, 16);

          scrollable.position.jumpTo(scrollable.position.maxScrollExtent);
          await tester.pump();

          final saveBarTop = tester
              .getRect(find.byKey(const ValueKey('expense-save-bar')))
              .top;
          final lastFieldBottom = tester
              .getRect(find.byKey(const ValueKey('expense-meta-row')))
              .bottom;
          expect(
            lastFieldBottom,
            lessThanOrEqualTo(saveBarTop),
            reason:
                'the date/time/place/journey row is the last control; it '
                'must not sit under the Save bar at ${scale}x',
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('the amount states its currency at rest', () {
    testWidgets('an empty, unfocused amount still shows the prefix', (
      tester,
    ) async {
      useTallPhone(tester);
      final transactions = (await tester.runAsync(seedProviders))!;
      await pumpSheet(tester, transactions: transactions);

      // Rest, not focus: `prefixText` used to disappear the moment the field
      // lost focus, leaving an empty amount with no currency at all.
      FocusManager.instance.primaryFocus?.unfocus();
      await settleUi(tester);

      final prefix = find.byKey(const ValueKey('amount-prefix'));
      expect(prefix, findsOneWidget);
      expect(tester.widget<Text>(prefix).data, 'Rs.');
      expect(tester.getSize(prefix).height, greaterThan(0));
      expect(
        find.text('0.00'),
        findsOneWidget,
        reason: 'the hint is still there',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty field stays at Rs. 0 and a typed value formats on '
        'commit, not while typing', (tester) async {
      useTallPhone(tester);
      final transactions = (await tester.runAsync(seedProviders))!;
      await pumpSheet(tester, transactions: transactions);

      String amountText() {
        final editable = find.descendant(
          of: find.byKey(const ValueKey('amount-field')),
          matching: find.byType(EditableText),
        );
        return tester.widget<EditableText>(editable).controller.text;
      }

      // The hint is visible, but the controller holds no digits.
      FocusManager.instance.primaryFocus?.unfocus();
      await settleUi(tester);
      expect(amountText(), isEmpty);
      expect(find.text('0.00'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('amount-field')),
        '0.00',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await settleUi(tester);
      expect(amountText(), isEmpty);

      // Typing is never rewritten under the cursor.
      await tester.enterText(find.byKey(const ValueKey('amount-field')), '5');
      await tester.pump();
      expect(amountText(), '5');

      // Blurring is the commit: the resting field reads as money.
      FocusManager.instance.primaryFocus?.unfocus();
      await settleUi(tester);
      expect(amountText(), '5.00');
      expect(tester.takeException(), isNull);
    });
  });
}
