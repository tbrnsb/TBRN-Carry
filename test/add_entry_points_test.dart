import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The chooser's own copy of a label, not one on the screen behind it.
Finder inChooser(String text) =>
    find.descendant(of: find.byType(BottomSheet), matching: find.text(text));

Widget _app() {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: const HomeScreen(),
    ),
  );
}

Future<void> openOverview(WidgetTester tester) async {
  // The dock order is fixed: 0 Money, 1 Trips, 2 Overview.
  await tester.tap(find.byType(NavigationDestination).at(2));
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    HomeWidgetService.resetDeepLinksForTest();
  });

  tearDown(HomeWidgetService.resetDeepLinksForTest);

  testWidgets('changing navigation layout keeps the active ledger mounted', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_app());
    await settleUi(tester);
    await tester.tap(find.byType(NavigationDestination).first);
    await settleUi(tester);
    final ledger = tester.state(find.byType(TransactionsScreen));
    tester.view.physicalSize = const Size(840, 720);
    await settleUi(tester);
    expect(
      tester.widget<NavigationRail>(find.byType(NavigationRail)).selectedIndex,
      0,
    );
    expect(tester.state(find.byType(TransactionsScreen)), same(ledger));
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Overview'),
      ),
    );
    await settleUi(tester);
    tester.view.physicalSize = TestViewports.phonePortrait;
    await settleUi(tester);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      2,
    );
    expect(tester.takeException(), isNull);
  });

  group('the two ways into a new transaction', () {
    testWidgets('the Overview add button asks money out or money in first', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      await openOverview(tester);
      await tester.tap(find.byKey(const ValueKey('overview-add')));
      await settleUi(tester);

      // The chooser, and only then a form: the Overview ledger shows both
      // directions, so the tap has not answered the question yet.
      expect(inChooser('Add transaction'), findsOneWidget);
      expect(inChooser('Money out'), findsOneWidget);
      expect(inChooser('Money in'), findsOneWidget);
      expect(
        find.byType(AddExpenseSheet),
        findsNothing,
        reason: 'the form must not open before the direction is chosen',
      );

      await tester.tap(inChooser('Money out'));
      await settleUi(tester);

      expect(
        find.byType(AddExpenseSheet),
        findsOneWidget,
        reason: 'choosing Money out opens the expense form',
      );
    });

    testWidgets('the home-widget link still goes straight to the form', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_app());
      await settleUi(tester);

      // The widget's button says "Add expense", so its link skips the chooser.
      HomeWidgetService.publishClickForTest(
        Uri.parse('dailycompanion://add-expense'),
      );
      await settleUi(tester);

      expect(find.byType(TransactionsScreen), findsOneWidget);
      expect(find.byType(AddExpenseSheet), findsOneWidget);
      expect(
        inChooser('Money out'),
        findsNothing,
        reason: 'the deep link already made the choice',
      );
    });
  });

  group('the direction chooser', () {
    Future<void> openChooser(WidgetTester tester) async {
      await tester.pumpWidget(_app());
      await settleUi(tester);
      await openOverview(tester);
      await tester.tap(find.byKey(const ValueKey('overview-add')));
      await settleUi(tester);
    }

    for (final scale in <double>[1.0, 1.3, 1.6]) {
      testWidgets('both directions are readable at ${scale}x on 360dp', (
        tester,
      ) async {
        usePhoneLayout(tester, TestViewports.phoneSmall);
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await openChooser(tester);

        final out = find.byKey(const ValueKey('add-transaction-out'));
        final into = find.byKey(const ValueKey('add-transaction-in'));
        final outRect = tester.getRect(out);
        final intoRect = tester.getRect(into);
        expect(outRect.right, lessThan(intoRect.left));
        expect(outRect.top, closeTo(intoRect.top, 0.5));
        expect(outRect.width, closeTo(intoRect.width, 0.5));
        expect(outRect.height, greaterThanOrEqualTo(48));
        expect(intoRect.height, greaterThanOrEqualTo(48));
        expect(out.hitTestable(), findsOneWidget);
        expect(into.hitTestable(), findsOneWidget);

        for (final label in ['Money out', 'Money in', 'Expense', 'Income']) {
          final text = tester.renderObject<RenderParagraph>(inChooser(label));
          expect(text.didExceedMaxLines, isFalse, reason: label);
        }
        expect(
          find.descendant(of: out, matching: find.byIcon(Icons.remove_rounded)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: into, matching: find.byIcon(Icons.add_rounded)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Money in opens the income form', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);

      await openChooser(tester);
      await tester.tap(inChooser('Money in'));
      await settleUi(tester);

      expect(find.byType(IncomeEditSheet), findsOneWidget);
      expect(find.text('Add income'), findsOneWidget);
    });
  });
}
