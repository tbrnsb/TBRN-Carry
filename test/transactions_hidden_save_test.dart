import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

// ===== B4: a backdated expense disappears while the balance drops =====
//
// The user story: on Oct 23 they logged an expense dated Oct 21. It never
// appeared in history, but the balance went down. The list reads
// `filteredTransactions` (chips + selected day); the headline balance reads
// the period. A save behind the Income chip — or on a day the view is not
// showing, or in a month the view is not on — vanished from the list with
// NOTHING on screen saying where it went. These tests pin the explanation:
// the summary states its scope, a hidden save gets a persistent banner and a
// one-shot SnackBar, and both offer the one tap that reveals the row.

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Phone width, tall enough that the list below the charts is actually on
/// screen. A lazy `ListView` does not build rows scrolled out of view, so at a
/// phone height `find.text` would miss the very banner this file exists to
/// find.
void useTallPhone(WidgetTester tester) {
  useViewport(tester, const Size(360, 1733));
  final watch = OverflowWatch.install();
  addTearDown(() => expectNoOverflow(tester, watch: watch));
}

Future<TransactionProvider> pumpScreen(
  WidgetTester tester, {
  TransactionProvider? withProvider,
}) async {
  // A provider handed in is REUSED, not rebuilt: the tab-return story is
  // what these tests simulate, and provider state survives the trip.
  final provider =
      withProvider ??
      (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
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
        ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        home: const TransactionsScreen(),
      ),
    ),
  );
  await settleUi(tester);
  return provider;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  testWidgets(
    'an expense saved behind the Income chip is explained and revealable',
    (tester) async {
      // THE REPORTED BUG, in full: seed income, sit on the Income chip, log an
      // expense for earlier this month. The balance drops, the row is not in
      // the list — and before this fix nothing on screen said so.
      useTallPhone(tester);
      final now = DateTime.now();
      final provider = await pumpScreen(tester);

      await tester.runAsync(
        () => provider.addTransaction(
          Income(
            amount: 5000,
            category: 'salary',
            description: 'Salary',
            date: DateTime(now.year, now.month, 1),
          ),
        ),
      );
      await settleUi(tester);

      // The user is on the Income chip.
      await tester.tap(find.byKey(const ValueKey('ledger-filter-income')));
      await settleUi(tester);
      expect(provider.filter, TransactionFilter.income);

      final before = provider.balance;
      final backdated = Expense(
        amount: 300,
        category: ExpenseCategory.food,
        description: 'Backdated coffee',
        date: DateTime(now.year, now.month, 1),
      );
      await tester.runAsync(() => provider.addTransaction(backdated));
      await settleUi(tester);

      // The headline net balance includes the expense regardless of the chip —
      // stated semantics, not the bug.
      expect(provider.balance, before - 300);

      // The row is NOT in the list…
      expect(find.text('Backdated coffee'), findsNothing);

      // …and the screen says why: a persistent banner and a one-shot SnackBar.
      expect(
        find.text('1 transaction hidden by the Income filter'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Expense saved for ${DateFormat.MMMd().format(backdated.date)} — '
          'hidden by the Income filter',
        ),
        findsOneWidget,
        reason: 'the SnackBar names the day AND the filter',
      );

      // "Show all" clears the chip and the row appears.
      await tester.tap(find.text('Show all'));
      await settleUi(tester);

      expect(provider.filter, TransactionFilter.all);
      expect(
        find.text('1 transaction hidden by the Income filter'),
        findsNothing,
      );
      expect(find.text('Backdated coffee'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('an expense saved for another DAY offers "Show <day>"', (
    tester,
  ) async {
    useTallPhone(tester);
    // A month that has wholly happened. "Another day in the loaded month"
    // only exists once the 2nd has arrived, and the day picker refuses a
    // future day — anchoring to now made this test impossible on the 1st.
    // The previous month always has both days.
    final now = DateTime.now();
    // The previous month always has both days, and the pair never collapses on
    // the 1st: view its 1st, save on its 2nd. Both days exist in every month.
    final month = DateTime(now.year, now.month - 1);
    final viewDay = DateTime(month.year, month.month, 1);
    final saveDay = DateTime(month.year, month.month, 2);
    final provider = await pumpScreen(tester);
    await tester.runAsync(
      () => provider.loadTransactionsForMonth(month.year, month.month),
    );
    await settleUi(tester);

    await tester.runAsync(
      () => provider.addTransaction(
        Income(
          amount: 2000,
          category: 'salary',
          description: 'Salary',
          date: viewDay,
        ),
      ),
    );
    await settleUi(tester);

    provider.setSelectedDay(viewDay);
    await settleUi(tester);
    // Scoped to the list row: the income breakdown's legend also says
    // "Salary", and this assertion is about the LEDGER showing the day. The
    // ledger row is the one with a tap; the breakdown row has none.
    expect(
      find.byWidgetPredicate(
        (w) => w is TransactionRow && w.title == 'Salary' && w.onTap != null,
      ),
      findsOneWidget,
    );

    final backdated = Expense(
      amount: 120,
      category: ExpenseCategory.food,
      description: 'Backdated lunch',
      date: saveDay,
    );
    await tester.runAsync(() => provider.addTransaction(backdated));
    await settleUi(tester);

    expect(find.text('Backdated lunch'), findsNothing);
    expect(find.text('1 transaction hidden by the day filter'), findsOneWidget);

    // The banner names the day it will show.
    final action = 'Show ${DateFormat.MMMd().format(saveDay)}';
    expect(find.text(action), findsOneWidget);

    await tester.tap(find.text(action));
    await settleUi(tester);

    expect(
      provider.selectedDay,
      isNull,
      reason: 'the reveal clears the day filter',
    );
    expect(find.text('1 transaction hidden by the day filter'), findsNothing);
    expect(find.text('Backdated lunch'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a September expense saved while viewing October explains "Open September"',
    (tester) async {
      useTallPhone(tester);
      final now = DateTime.now();
      final previousMonth = DateTime(now.year, now.month - 1);
      final provider = await pumpScreen(tester);

      await tester.runAsync(
        () => provider.addTransaction(
          Income(
            amount: 1000,
            category: 'salary',
            description: 'October salary',
            date: DateTime(now.year, now.month, 2),
          ),
        ),
      );
      await settleUi(tester);

      final before = provider.balance;
      final away = Expense(
        amount: 750,
        category: ExpenseCategory.food,
        description: 'September spend',
        date: DateTime(previousMonth.year, previousMonth.month, 5),
      );
      await tester.runAsync(() => provider.addTransaction(away));
      await settleUi(tester);

      // Persisted…
      final stored = (await tester.runAsync(
        () => StorageService().getAllTransactions(),
      ))!;
      expect(stored.map((t) => t.description), contains('September spend'));
      // …NOT in the October list, and the October headline did not move.
      expect(find.text('September spend'), findsNothing);
      expect(provider.balance, before);

      // Both surfaces name the row's month and offer the way there.
      expect(
        find.text(
          '1 transaction hidden — it belongs to '
          '${DateFormat.MMMM().format(previousMonth)}',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Expense saved for ${DateFormat.MMMd().format(away.date)} — '
          'it belongs to '
          '${DateFormat.MMMM().format(previousMonth)}',
        ),
        findsOneWidget,
      );

      final openLabel = 'Open ${DateFormat.MMMM().format(previousMonth)}';
      await tester.tap(
        find.descendant(
          of: find.byType(SnackBarAction),
          matching: find.text(openLabel),
        ),
      );
      await settleUi(tester);

      expect(
        provider.currentMonth,
        DateTime(previousMonth.year, previousMonth.month),
      );
      expect(find.text('September spend'), findsOneWidget);
      expect(
        find.text(
          '1 transaction hidden — it belongs to '
          '${DateFormat.MMMM().format(previousMonth)}',
        ),
        findsNothing,
        reason: 'the row is on screen now, so the explanation retires',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'the summary states its scope, and the type chip does not change it',
    (tester) async {
      useTallPhone(tester);
      final now = DateTime.now();
      final provider = await pumpScreen(tester);
      final day = DateTime(now.year, now.month, 1);

      await tester.runAsync(
        () => provider.addTransaction(
          Income(
            amount: 5000,
            category: 'salary',
            description: 'Salary',
            date: day,
          ),
        ),
      );
      await tester.runAsync(
        () => provider.addTransaction(
          Expense(
            amount: 300,
            category: ExpenseCategory.food,
            description: 'Groceries',
            date: day,
          ),
        ),
      );
      await settleUi(tester);

      // The month NAVIGATOR names the scope — the summary no longer prints a
      // second copy of the month under the balance.
      final monthLabel = tester.widget<Text>(
        find.byKey(const ValueKey('month-label')),
      );
      expect(monthLabel.data, DateFormat.yMMMM().format(now));

      // The Income chip narrows the list and the charts — not the hero.
      await tester.tap(find.byKey(const ValueKey('ledger-filter-income')));
      await settleUi(tester);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('month-label'))).data,
        DateFormat.yMMMM().format(now),
      );

      // A selected day surfaces a chip carrying the day; the navigator keeps
      // naming the month.
      provider.setSelectedDay(day);
      await settleUi(tester);
      expect(
        find.textContaining(DateFormat.yMMMMd().format(day)),
        findsOneWidget,
      );
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('month-label'))).data,
        DateFormat.yMMMM().format(now),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a hidden save announces once, not again on the next mount', (
    tester,
  ) async {
    useTallPhone(tester);
    final now = DateTime.now();
    final backdated = Expense(
      amount: 42,
      category: ExpenseCategory.food,
      description: 'Backdate for a later visit',
      date: DateTime(now.year, now.month, now.day - 1 > 0 ? now.day - 1 : 1),
    );

    // Home screens swap bodies through AnimatedSwitcher, so returning to the
    // Transactions tab builds a FRESH state — same provider, same record.
    // The memo that must survive that journey lives with the record.
    final provider = await pumpScreen(tester);
    // Viewing today; the backdated save belongs to yesterday's row, so the
    // save lands behind the day filter — the hidden-save story itself.
    provider.setSelectedDay(DateTime(now.year, now.month, now.day));
    await settleUi(tester);
    await tester.runAsync(() => provider.addTransaction(backdated));
    await settleUi(tester);
    expect(find.byType(SnackBar), findsOneWidget);

    // The fake zone does not run the messenger's dismissal on pumps here, so
    // retire pumps do not clear the bar — remember WHICH bar is showing, so
    // the remount can tell "still the old one" from "a new announcement".
    final barBefore = tester.widget(find.byType(SnackBar));

    await pumpScreen(tester, withProvider: provider);
    await settleUi(tester);

    if (find.byType(SnackBar).evaluate().isNotEmpty) {
      final barAfter = tester.widget(find.byType(SnackBar));
      // A remount that issues its own SnackBar makes a NEW instance. The
      // forever-nagger — a one-shot nudge re-firing on every tab return —
      // is exactly that.
      expect(
        identical(barAfter, barBefore),
        isTrue,
        reason:
            're-mounting the tab must not announce an already-announced '
            'record again — the memo belongs beside the record',
      );
    }
    expect(tester.takeException(), isNull);
  });
}
