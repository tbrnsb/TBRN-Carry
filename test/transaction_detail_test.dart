import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/expense_detail_screen.dart';
import 'package:daily_companion/screens/transactions/income_detail_screen.dart';
import 'package:daily_companion/screens/transactions/transaction_detail_view.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/receipt_slip.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A tap that commits a write.
///
/// The write can start only after the sheet's reverse transition finishes on a
/// pumped frame, and Hive's write needs a real event loop. Interleaving frames
/// with real-async windows covers both, whichever comes second.
/// Opens a row's editor inside a real-async zone, so the continuation after the
/// sheet closes — and the write it starts — is not bound to fake time.
Future<void> openAndWait(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 150));
  });
  await settleUi(tester);
}

Future<void> tapAndWait(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  for (var round = 0; round < 3; round++) {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
  }
  await settleUi(tester);
}

typedef Seeded = ({
  TransactionProvider transactions,
  SettingsProvider settings,
});

Future<Seeded> seed(WidgetTester tester, List<Transaction> rows) async {
  final now = DateTime.now();
  late TransactionProvider transactions;
  late SettingsProvider settings;

  await tester.runAsync(() async {
    // Real async: clearing here also lets a write left pending by the previous
    // widget test drain before this test's box lock is taken.
    await StorageService().clear();
    transactions = TransactionProvider();
    await transactions.loadTransactionsForMonth(now.year, now.month);
    for (final row in rows) {
      await transactions.addTransaction(row);
    }
    settings = SettingsProvider();
    await settings.load();
  });

  addTearDown(transactions.dispose);
  addTearDown(settings.dispose);
  return (transactions: transactions, settings: settings);
}

Widget appOf(
  Seeded seeded,
  Widget home, {
  JourneyProvider? journeys,
  LocationProvider? locations,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: seeded.transactions,
      ),
      ChangeNotifierProvider<SettingsProvider>.value(value: seeded.settings),
      ChangeNotifierProvider<LocationProvider>.value(
        value: locations ?? LocationProvider(),
      ),
      ChangeNotifierProvider<JourneyProvider>.value(
        value: journeys ?? JourneyProvider(),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: home,
    ),
  );
}

Expense expense({
  String description = 'Dinner',
  PaymentMethod? payment,
  DateTime? date,
}) => Expense(
  amount: 500,
  category: ExpenseCategory.food,
  description: description,
  paymentMethod: payment,
  date: date ?? DateTime.now(),
);

/// Stores [journey] and returns a provider that knows it.
Future<JourneyProvider> _journeyProvider(
  WidgetTester tester,
  Journey journey,
) async {
  final provider = (await tester.runAsync(() async {
    await StorageService().addJourney(journey);
    final journeys = JourneyProvider();
    await journeys.initialize();
    return journeys;
  }))!;
  addTearDown(provider.dispose);
  return provider;
}

/// Stores [location] and returns a provider that knows it.
Future<LocationProvider> _locationProvider(
  WidgetTester tester,
  Location location,
) async {
  final provider = (await tester.runAsync(() async {
    final locations = LocationProvider();
    await locations.addLocation(location);
    return locations;
  }))!;
  addTearDown(provider.dispose);
  return provider;
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CategoryRegistry.setCustomCategories(const []);
  });

  tearDown(() {
    CategoryRegistry.setCustomCategories(const []);
  });

  testWidgets('states the amount, its category and the filled rows only', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = expense();
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: row)));
    await settleUi(tester);

    // One short title, not the category and not the direction.
    expect(find.widgetWithText(AppBar, 'Transaction'), findsOneWidget);

    // Both directions print on the same slip.
    expect(find.byType(ReceiptSlip), findsOneWidget);

    // Sign before the currency, on the slip's own expense pigment.
    final amountWidget = tester.widget<AmountText>(
      find.descendant(
        of: find.byType(TransactionDetailView),
        matching: find.byType(AmountText),
      ),
    );
    expect(amountWidget.role, AmountRole.card);
    expect(amountWidget.sign, AmountSign.signed);
    expect(amountWidget.isExpense, isTrue);
    expect(amountWidget.tone, AmountTone.onSlipNegative);
    final amount = tester.widget<Text>(find.text('-Rs. 500.00'));
    expect(amount.style?.fontSize, 36);
    expect(amount.style?.fontWeight, FontWeight.w700);
    final tokens = AppTokens.of(
      tester.element(find.byType(TransactionDetailView)),
    );
    expect(amount.style?.color, tokens.slipNegative);

    // The category is a tile plus its name, not another row.
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('Category'), findsNothing);

    // Rows WITH a value. Date always has one; the note here is real text.
    expect(find.text('Date and time'), findsOneWidget);
    expect(find.text(AppFormat.dateTime(row.date)), findsOneWidget);
    expect(find.text('Note'), findsOneWidget);
    expect(find.text('Dinner'), findsOneWidget);

    // Rows that would print "None"/"Unassigned" are behind one action, not
    // six lines of nothing under a dinner receipt.
    expect(find.text('Payment'), findsNothing);
    expect(find.text('Journey'), findsNothing);
    expect(find.text('Stop'), findsNothing);
    expect(find.text('Place'), findsNothing);
    expect(find.text('None'), findsNothing);
    expect(find.text('Unassigned'), findsNothing);
    expect(
      find.byKey(const ValueKey('transaction-add-details')),
      findsOneWidget,
    );
    // The action's WORD starts on the content edge (16), not at 24 past a
    // TextButton's own inset.
    final listRect = tester.getRect(find.byType(ListView));
    expect(
      tester.getRect(find.text('Add details')).left,
      closeTo(listRect.left + AppSpacing.md, 1.0),
      reason: 'Add details starts on the content edge',
    );

    // One tap reveals the empty controls, which is the reason to come here.
    await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
    await settleUi(tester);

    expect(find.text('Payment'), findsOneWidget);
    expect(find.text('Journey'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Place'), findsOneWidget);
    expect(find.text('None'), findsNWidgets(2));
    expect(find.text('Unassigned'), findsNWidgets(2));
    // ...and the action has done its job.
    expect(find.byKey(const ValueKey('transaction-add-details')), findsNothing);

    // 24dp of air over the figure: the amount no longer touches the app bar.
    final figure = find.text('-Rs. 500.00');
    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(TransactionDetailView),
        matching: find.byType(ListView),
      ),
    );
    expect(list.padding, AppSpacing.screenPadding);
    final figureTop = tester.getRect(figure).top;
    final listTop = tester.getTopLeft(find.byType(ListView)).dy;
    expect(
      figureTop - listTop,
      greaterThanOrEqualTo(AppSpacing.md + AppSpacing.lg - 0.5),
      reason: 'the display figure used to sit against the app bar',
    );

    // Delete is a quiet destructive text at the LEFT edge, not a centred
    // second primary button.
    final delete = tester.getRect(
      find.byKey(const ValueKey('transaction-delete')),
    );
    expect(
      delete.left,
      closeTo(listRect.left + AppSpacing.md, 1.0),
      reason: 'Delete starts on the content edge',
    );
    // The word, not just the button box: a TextButton's own 8dp inset used to
    // put the glyphs at x=24 while every row above started at 16.
    expect(
      tester.getRect(find.text('Delete')).left,
      closeTo(listRect.left + AppSpacing.md, 1.0),
      reason: 'the destructive label starts on the content edge',
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('a note that repeats the category is not a note', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    // Legacy rows stored the category name as the description. Printing it
    // under a tile that already says "Food" reads as a duplicate, not a note.
    final row = expense(description: 'Food');
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: row)));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
    await settleUi(tester);

    expect(find.text('Note'), findsNothing);
    expect(find.text('Food'), findsOneWidget, reason: 'the category tile only');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a one-leg trip does not print the stop twice', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journey = Journey(
      id: 'trip-one-leg',
      origin: 'Home',
      destination: 'Riverside',
      startTime: DateTime.now(),
    );
    final row = Expense(
      amount: 500,
      category: ExpenseCategory.food,
      description: 'Dinner',
      paymentMethod: PaymentMethod.cash,
      locationId: 'place-1',
      journeyId: journey.id,
      // The destination is the only stop after the origin, so its leg label is
      // the whole route: "Home to Riverside" twice.
      journeyStopId: journey.stops.last.id,
      date: DateTime.now(),
    );
    final seeded = await seed(tester, [row]);
    final journeys = await _journeyProvider(tester, journey);
    final locations = await _locationProvider(
      tester,
      Location(
        id: 'place-1',
        name: 'Lake Side',
        latitude: 0,
        longitude: 0,
        description: '',
      ),
    );

    await tester.pumpWidget(
      appOf(
        seeded,
        ExpenseDetailScreen(expense: row),
        journeys: journeys,
        locations: locations,
      ),
    );
    await settleUi(tester);

    expect(find.text('Journey'), findsOneWidget);
    expect(find.text('Home to Riverside'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);
    expect(locations.getLocationById('place-1'), isNotNull);
    expect(find.text('Place'), findsOneWidget);

    // Every field has a value except the duplicate stop, which is hidden. A
    // duplicate is not a missing value, so there is nothing to reveal.
    expect(find.byKey(const ValueKey('transaction-add-details')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a duplicate stop stays hidden when Add details reveals gaps', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journey = Journey(
      id: 'trip-one-leg',
      origin: 'Home',
      destination: 'Riverside',
      startTime: DateTime.now(),
    );
    final row = Expense(
      amount: 500,
      category: ExpenseCategory.food,
      description: 'Dinner',
      paymentMethod: PaymentMethod.cash,
      journeyId: journey.id,
      journeyStopId: journey.stops.last.id,
      date: DateTime.now(),
    );
    final seeded = await seed(tester, [row]);
    final journeys = await _journeyProvider(tester, journey);

    await tester.pumpWidget(
      appOf(seeded, ExpenseDetailScreen(expense: row), journeys: journeys),
    );
    await settleUi(tester);

    expect(find.text('Stop'), findsNothing);
    // The missing place is a real gap, so the action is offered for that.
    await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
    await settleUi(tester);

    expect(find.text('Place'), findsOneWidget);
    expect(find.text('Stop'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a note that repeats the place name is not a note', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = expense(
      description: 'Lake Side',
      payment: PaymentMethod.cash,
    ).copyWith(locationId: 'place-1');
    final seeded = await seed(tester, [row]);
    final locations = await _locationProvider(
      tester,
      Location(
        id: 'place-1',
        name: 'Lake Side',
        latitude: 0,
        longitude: 0,
        description: '',
      ),
    );

    await tester.pumpWidget(
      appOf(seeded, ExpenseDetailScreen(expense: row), locations: locations),
    );
    await settleUi(tester);

    expect(find.text('Place'), findsOneWidget);
    expect(
      find.text('Lake Side'),
      findsOneWidget,
      reason: 'the place row only',
    );
    expect(find.text('Note'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
    await settleUi(tester);
    expect(find.text('Note'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a note that is its own text is shown', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = expense(description: 'Dinner with Sam');
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: row)));
    await settleUi(tester);

    expect(find.text('Note'), findsOneWidget);
    expect(find.text('Dinner with Sam'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping Payment edits it with the same picker as the form', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = expense();
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: row)));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
    await settleUi(tester);
    await openAndWait(
      tester,
      find.byKey(const ValueKey('transaction-row-payment')),
    );

    // The same segmented control the Add sheet uses, not a one-off menu.
    expect(find.text('How did you pay?'), findsOneWidget);
    await tapAndWait(tester, find.text('Online'));

    expect(
      seeded.transactions.transactions.single.paymentMethod,
      PaymentMethod.online,
    );
    expect(find.text('Online'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping Note edits the stored description', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = expense();
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: row)));
    await settleUi(tester);

    await openAndWait(
      tester,
      find.byKey(const ValueKey('transaction-row-note')),
    );
    await tester.enterText(
      find.byKey(const ValueKey('transaction-note-field')),
      'Dinner with Sam',
    );
    await tapAndWait(
      tester,
      find.byKey(const ValueKey('transaction-note-save')),
    );
    expect(find.text('Dinner with Sam'), findsOneWidget);
    expect(
      seeded.transactions.transactions.single.description,
      'Dinner with Sam',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('delete asks in one line and can be cancelled', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = expense();
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, ExpenseDetailScreen(expense: row)));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('transaction-delete')));
    await settleUi(tester);

    expect(find.text('Move this transaction to the trash?'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('transaction-delete-confirm')),
      findsOneWidget,
    );

    await tester.tap(find.text('Cancel'));
    await settleUi(tester);

    expect(seeded.transactions.transactions, hasLength(1));
    expect(find.byType(ExpenseDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('income reads the same, with money in its own tone', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final row = Income(
      amount: 2000,
      category: 'salary',
      description: 'Pay',
      date: DateTime.now(),
    );
    final seeded = await seed(tester, [row]);

    await tester.pumpWidget(appOf(seeded, IncomeDetailScreen(income: row)));
    await settleUi(tester);

    expect(find.widgetWithText(AppBar, 'Transaction'), findsOneWidget);
    expect(find.byType(ReceiptSlip), findsOneWidget);
    final amountWidget = tester.widget<AmountText>(
      find.descendant(
        of: find.byType(TransactionDetailView),
        matching: find.byType(AmountText),
      ),
    );
    expect(amountWidget.role, AmountRole.card);
    expect(amountWidget.sign, AmountSign.signed);
    expect(amountWidget.isExpense, isFalse);
    expect(amountWidget.tone, AmountTone.onSlipPositive);
    final amount = tester.widget<Text>(find.text('+Rs. 2,000.00'));
    final tokens = AppTokens.of(
      tester.element(find.byType(TransactionDetailView)),
    );
    expect(amount.style?.color, tokens.slipPositive);

    // Income has no journey fields; an always-empty control would be a dead
    // affordance, so those two rows are not drawn even by Add details.
    expect(find.text('Journey'), findsNothing);
    expect(find.text('Stop'), findsNothing);
    // The one row with a value is the date. Everything else is behind the
    // same action the expense detail uses.
    expect(find.text('Date and time'), findsOneWidget);
    expect(find.text('Payment'), findsNothing);
    expect(find.text('Place'), findsNothing);
    expect(find.text('Note'), findsOneWidget, reason: '"Pay" is a real note');
    await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
    await settleUi(tester);
    expect(find.text('Payment'), findsOneWidget);
    expect(find.text('Place'), findsOneWidget);
    expect(find.text('Note'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the slip is shared, and only a located place offers the maps arrow',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final noLocation = expense(
        description: 'Dinner',
        payment: PaymentMethod.cash,
      );
      final incomeRow = Income(
        amount: 2000,
        category: 'salary',
        description: 'Pay',
        date: DateTime.now(),
      );
      final located = Expense(
        amount: 500,
        category: ExpenseCategory.food,
        description: 'Coffee',
        paymentMethod: PaymentMethod.cash,
        latitude: 27.7172,
        longitude: 85.3240,
        date: DateTime.now(),
      );
      final seeded = await seed(tester, [noLocation, incomeRow, located]);

      // Expense on the slip.
      await tester.pumpWidget(
        appOf(
          seeded,
          ExpenseDetailScreen(
            key: const ValueKey('detail-no-location'),
            expense: noLocation,
          ),
        ),
      );
      await settleUi(tester);
      expect(find.byType(ReceiptSlip), findsOneWidget);
      // The Place row rests behind Add details until it has a value. With no
      // captured coordinates there is nothing to open in Maps.
      await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
      await settleUi(tester);
      expect(find.text('Place'), findsOneWidget);
      expect(find.byIcon(Icons.north_east_rounded), findsNothing);

      // The same slip renders an income.
      await tester.pumpWidget(
        appOf(
          seeded,
          IncomeDetailScreen(
            key: const ValueKey('detail-income'),
            income: incomeRow,
          ),
        ),
      );
      await settleUi(tester);
      expect(find.byType(ReceiptSlip), findsOneWidget);

      // A captured position: the Place value carries the 45-degree arrow and
      // the maps tap target.
      await tester.pumpWidget(
        appOf(
          seeded,
          ExpenseDetailScreen(
            key: const ValueKey('detail-located'),
            expense: located,
          ),
        ),
      );
      await settleUi(tester);
      expect(find.byType(ReceiptSlip), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('transaction-add-details')));
      await settleUi(tester);
      expect(find.text('Place'), findsOneWidget);
      expect(find.byIcon(Icons.north_east_rounded), findsOneWidget);
      expect(
        find.byKey(const ValueKey('transaction-open-in-maps')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final textScale in <double>[1.3, 1.6]) {
    for (final isExpense in <bool>[true, false]) {
      testWidgets(
        '${isExpense ? 'expense' : 'income'} holds at 360dp and ${textScale}x text',
        (tester) async {
          usePhoneLayout(tester, TestViewports.phoneSmall);
          tester.platformDispatcher.textScaleFactorTestValue = textScale;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

          final longNote =
              'A very long note that has to wrap instead of pushing the row '
              'past the edge of a small phone';
          final Transaction row = isExpense
              ? expense(description: longNote)
              : Income(
                  amount: 2000,
                  category: 'salary',
                  description: longNote,
                  date: DateTime.now(),
                );
          final seeded = await seed(tester, [row]);

          await tester.pumpWidget(
            appOf(
              seeded,
              isExpense
                  ? ExpenseDetailScreen(expense: row as Expense)
                  : IncomeDetailScreen(income: row as Income),
            ),
          );
          await settleUi(tester);

          expect(find.widgetWithText(AppBar, 'Transaction'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
