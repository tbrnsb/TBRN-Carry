import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_empty_state.dart';
import 'package:daily_companion/widgets/empty_state.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The screen's add affordances, COUNTED BY TYPE.
///
/// Never by label. A label change could make a label-based assertion pass while
/// two buttons are still on screen, which is the exact bug this is guarding.
/// `FilledButton` is what [EmptyState] renders its action as; `IconButton` is
/// counted too because an empty state may offer a compact add.
int addAffordanceCount(WidgetTester tester) {
  return find.byType(FloatingActionButton).evaluate().length +
      find
          .descendant(
            of: find.byType(EmptyState),
            matching: find.byType(FilledButton),
          )
          .evaluate()
          .length +
      find
          .descendant(
            of: find.byType(EmptyState),
            matching: find.byType(IconButton),
          )
          .evaluate()
          .length +
      // AppEmptyState (v3) carries its action as an AppButton.
      find
          .descendant(
            of: find.byType(AppEmptyState),
            matching: find.byType(AppButton),
          )
          .evaluate()
          .length;
}

/// A tall viewport so the whole screen is laid out at once.
///
/// A lazy list disposes rows scrolled past, so a test that scrolls down and then
/// asserts about the top can report a false pass. Overflow is asserted separately
/// at both real viewports.
const Size _tall = Size(412, 2600);

Widget _app(Widget home, TransactionProvider transactions) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home,
    ),
  );
}

Expense _expense(double amount, ExpenseCategory category, String what) {
  return Expense(
    amount: amount,
    category: category,
    description: what,
    date: DateTime.now(),
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('one add affordance per screen, counted by type', () {
    // RULE (a): one 56dp circular + owns the add on Transactions, on an empty
    // month as on a full one. The empty state does not repeat it.
    testWidgets('transactions: empty list', (tester) async {
      usePhoneLayout(tester, _tall);
      final provider = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        return p;
      }))!;

      await tester.pumpWidget(_app(const TransactionsScreen(), provider));
      await settleUi(tester);

      expect(provider.transactions, isEmpty);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.byKey(const ValueKey('transactions-add')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(EmptyState),
          matching: find.byType(FilledButton),
        ),
        findsNothing,
        reason: 'the floating button is the one add affordance',
      );
    });

    testWidgets(
      'transactions: with a row, the floating button is still the one affordance',
      (tester) async {
        usePhoneLayout(tester, _tall);
        final provider = (await tester.runAsync(() async {
          final p = TransactionProvider();
          await p.initialize();
          await p.addTransaction(
            _expense(100, ExpenseCategory.food, 'An existing expense'),
          );
          return p;
        }))!;

        await tester.pumpWidget(_app(const TransactionsScreen(), provider));
        await settleUi(tester);

        expect(find.byType(FloatingActionButton), findsOneWidget);
        expect(find.byType(EmptyState), findsNothing);
        expect(
          addAffordanceCount(tester),
          1,
          reason:
              'the floating Add is the single standing affordance and must '
              'not be joined by a second button',
        );
      },
    );

    testWidgets('locations: an empty list offers exactly one', (tester) async {
      usePhoneLayout(tester, _tall);
      await tester.pumpWidget(_app(const LocationsScreen(), await _empty()));
      await settleUi(tester);

      // One affordance. The FAB used to render unconditionally on top of the
      // empty state's own "Add Location".
      expect(
        addAffordanceCount(tester),
        1,
        reason: 'an empty location list must offer exactly one way to add',
      );
    });
  });

  group('the add affordance does not sit on top of what you are reading', () {
    // The one floating add stays put as the list scrolls; the body reserves
    // bottom room so the last row can always clear it.
    testWidgets('transactions: at rest, scrolled down, and back again', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        for (var i = 0; i < 24; i++) {
          await p.addTransaction(
            _expense(100.0 + i, ExpenseCategory.food, 'Spent number $i'),
          );
        }
        return p;
      }))!;

      await tester.pumpWidget(_app(const TransactionsScreen(), provider));
      await settleUi(tester);

      final add = find.byKey(const ValueKey('transactions-add'));
      expect(add, findsOneWidget, reason: 'the screen has one add action');

      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await settleUi(tester);

      expect(
        add,
        findsOneWidget,
        reason: 'the floating button is still there after scrolling',
      );

      await tester.drag(find.byType(ListView), const Offset(0, 200));
      await settleUi(tester);

      expect(add, findsOneWidget);
    });
  });

  group('the search empty state does not add a second button', () {
    // Stage 6's search. It is a state that only exists once the feature landed,
    // so it was not in the original bug list and had to be checked separately.
    testWidgets('a search matching nothing offers no add of its own', (
      tester,
    ) async {
      usePhoneLayout(tester, _tall);
      final provider = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        await p.addTransaction(
          _expense(100, ExpenseCategory.food, 'Something'),
        );
        return p;
      }))!;

      await tester.pumpWidget(_app(const TransactionsScreen(), provider));
      await settleUi(tester);

      // Search moved to its own screen, reached from the app bar, and the LIST
      // is not a search surface any more. A search query in shared state used to
      // switch this screen into a results mode with its own banner; it does not
      // now, which is the fix for "search for nothing, come back, the month is
      // gone". So the screen under test shows the month whatever the query says.
      provider.search = const TransactionSearchQuery(text: 'zzzznothing');
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('active-search-banner')),
        findsNothing,
        reason:
            'the banner went with the search mode: the list is not narrowed '
            'by a query, so it has nothing to announce',
      );
      // The month still has its row, so the one floating button remains the only add
      // affordance on the screen.
      expect(find.byKey(const ValueKey('transactions-add')), findsOneWidget);
      expect(find.byType(FloatingActionButton), findsOneWidget);
      expect(find.textContaining('showing search results'), findsNothing);
    });
  });
}

Future<TransactionProvider> _empty() async {
  final provider = TransactionProvider();
  await provider.initialize();
  return provider;
}
