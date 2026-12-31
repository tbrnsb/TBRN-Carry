import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

typedef Seeded = ({
  TransactionProvider transactions,
  SavingsProvider savings,
  SettingsProvider settings,
});

Income _income(double amount, DateTime date) =>
    Income(amount: amount, category: 'salary', description: 'Pay', date: date);

Expense _expense(double amount, DateTime date) => Expense(
  amount: amount,
  category: ExpenseCategory.food,
  description: 'Lunch',
  date: date,
);

SavingsGoal _goal({
  String name = 'Rainy day',
  SavingsPeriod period = SavingsPeriod.month,
  double target = 1000,
}) => SavingsGoal(name: name, period: period, targetAmount: target);

/// Savings goals for the UI tests, kept in memory.
///
/// The screen is what is under test here; whether the goal reaches a Hive box is
/// `savings_provider_test`'s question, and it answers it against the real box.
/// Driving a disk write from inside a widget test's fake clock is the one thing
/// this harness must not do: the box's background work outlives the test's zone,
/// and the next test in the file then waits on it forever.
class MemorySavingsStore implements SavingsGoalStore {
  final Map<String, SavingsGoal> _goals = {};

  @override
  Future<List<SavingsGoal>> getAllSavingsGoals() async {
    final goals = _goals.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return goals;
  }

  @override
  Future<void> updateSavingsGoal(SavingsGoal goal) async {
    _goals[goal.id] = goal;
  }

  @override
  Future<void> deleteSavingsGoal(String id) async {
    _goals.remove(id);
  }
}

/// Real async for the transactions and settings, which really do touch Hive: a
/// widget test's fake clock does not move file I/O, and a provider that never
/// finishes loading renders an empty screen.
Future<Seeded> seed(
  WidgetTester tester, {
  List<Transaction> rows = const [],
  List<SavingsGoal> goals = const [],
}) async {
  final savings = SavingsProvider(storage: MemorySavingsStore());
  await savings.load();
  for (final goal in goals) {
    await savings.saveGoal(goal);
  }

  final seeded = await tester.runAsync(() async {
    final transactions = TransactionProvider();
    await transactions.initialize();
    for (final row in rows) {
      await transactions.addTransaction(row);
    }

    final settings = SettingsProvider();
    await settings.load();
    return (transactions: transactions, settings: settings);
  });
  return (
    transactions: seeded!.transactions,
    savings: savings,
    settings: seeded.settings,
  );
}

Widget appOf(
  Seeded seeded, {
  DateTime? anchor,
  BudgetPeriod period = BudgetPeriod.month,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: seeded.transactions,
      ),
      ChangeNotifierProvider<SavingsProvider>.value(value: seeded.savings),
      ChangeNotifierProvider<SettingsProvider>.value(value: seeded.settings),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: Scaffold(
        body: BudgetsScreen(initialAnchor: anchor, initialPeriod: period),
      ),
    ),
  );
}

String _amountText(WidgetTester tester) {
  final text = tester.widget<Text>(
    find.byKey(const ValueKey('savings-amount')),
  );
  return text.textSpan!.toPlainText();
}

/// Taps [finder] and lets the resulting transitions finish.
///
/// No real I/O is involved: the savings provider writes to an in-memory store,
/// so a handful of frames is all a save or a sheet dismissal needs.
Future<void> _tapAndSettle(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets('an empty period invites a target instead of showing zero', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1500));
    final seeded = await seed(tester);

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    expect(find.byKey(const ValueKey('savings-empty')), findsOneWidget);
    // The absence of a target is one flat row with the action that fills it.
    expect(find.text('No target set'), findsOneWidget);
    expect(find.byKey(const ValueKey('savings-add')), findsOneWidget);
    expect(find.text('Set target'), findsOneWidget);
    expect(find.byKey(const ValueKey('savings-card')), findsNothing);
    // The net-saved assumption is in a sheet, not a paragraph on the page.
    expect(find.text('Net saved = income − expenses'), findsNothing);
    // The assumption is ONE INFO ICON beside the section title, not a text
    // action under it competing with "Set target".
    final explainer = find.byKey(const ValueKey('savings-explainer'));
    expect(explainer, findsOneWidget);
    expect(find.byIcon(Icons.info_outline_rounded), findsOneWidget);
    expect(find.text('How net saved works'), findsNothing);
    expect(
      tester.getRect(explainer).center.dx,
      greaterThan(tester.getRect(find.text('Savings')).center.dx),
      reason: 'the icon sits beside the Savings heading',
    );
    await tester.tap(explainer);
    await settleUi(tester);
    expect(
      find.textContaining('Net saved = income − expenses'),
      findsOneWidget,
      reason: 'the explainer sheet carries the assumption',
    );
    await tester.tapAt(const Offset(10, 10));
    await settleUi(tester);
    expect(find.text('Spend budgets'), findsOneWidget);
  });

  testWidgets(
    'past months use their actual net and current targets return in the current month',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final prior = DateTime(now.year, now.month - 1, 15);
      final seeded = await seed(
        tester,
        rows: [_income(100, prior), _expense(24.75, prior), _income(500, now)],
        goals: [_goal()],
      );
      await tester.pumpWidget(appOf(seeded, anchor: prior));
      await settleUi(tester);

      expect(find.text('Rainy day'), findsNothing);
      expect(find.text('Net saved'), findsOneWidget);
      expect(find.text('Rs. 75.25'), findsOneWidget);
      expect(find.text('Monthly review'), findsOneWidget);
      await _tapAndSettle(tester, find.byTooltip('Next budget month'));
      expect(find.text('Rainy day'), findsOneWidget);
      expect(find.text('Savings pots'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Yearly Budget opens the same Gregorian review and PDF in BS mode',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final year = DateTime.now().year - 1;
      final seeded = await seed(
        tester,
        rows: [
          _expense(50, DateTime(year, 1, 5)),
          _expense(25, DateTime(year, 12, 10)),
          _expense(10, DateTime(year + 1, 1, 1)),
        ],
      );
      addTearDown(() => CivilCalendar.display = CivilCalendar.ad);
      await tester.runAsync(
        () => seeded.settings.setDisplayCalendar(CivilCalendar.bs),
      );
      await tester.pumpWidget(
        appOf(seeded, anchor: DateTime(year, 1, 5), period: BudgetPeriod.year),
      );
      await settleUi(tester);

      expect(find.text('$year AD'), findsOneWidget);
      expect(find.text('Rs. 75.00'), findsWidgets);
      await _tapAndSettle(tester, find.text('Year in review'));
      expect(find.text('$year AD'), findsOneWidget);
      expect(find.text('Jan 1, $year to Dec 31, $year'), findsOneWidget);
      await _tapAndSettle(tester, find.byTooltip('Export PDF'));
      expect(find.text('$year AD'), findsOneWidget);
      expect(find.text('Jan 1, $year to Dec 31, $year'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a month target shows net saved, percentage and pace', (
    tester,
  ) async {
    // The narrow phone: the amount, the target and the percentage share one
    // row, and this is where that row runs out of room first.
    usePhoneLayout(tester, const Size(360, 1500));
    final now = DateTime.now();
    final seeded = await seed(
      tester,
      rows: [_income(1000, now), _expense(250, now)],
      goals: [_goal(target: 1000)],
    );

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    expect(find.byKey(const ValueKey('savings-card')), findsOneWidget);
    expect(find.text('Rainy day'), findsOneWidget);
    expect(find.text('Net saved for this month'), findsOneWidget);
    expect(_amountText(tester), 'Rs. 750.00 / Rs. 1,000.00');
    expect(find.text('75%'), findsOneWidget);
    // Month goals are the only ones with a pace line.
    expect(find.byKey(const ValueKey('savings-pace')), findsOneWidget);
  });

  testWidgets('the screen period reads each scope goal', (tester) async {
    usePhoneLayout(tester, const Size(412, 1500));
    final now = DateTime.now();
    final seeded = await seed(
      tester,
      rows: [_income(1000, now), _expense(250, now)],
      goals: [
        _goal(name: 'Daily', period: SavingsPeriod.day, target: 100),
        _goal(name: 'Monthly', period: SavingsPeriod.month, target: 1000),
      ],
    );

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    // ONE period control governs savings and spend; the Month scope shows the
    // month goal.
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Daily'), findsNothing);

    // Day is a scope of the screen's one control now.
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('budget-period-control')),
        matching: find.text('Day'),
      ),
    );
    await settleUi(tester);

    expect(find.text('Daily'), findsOneWidget);
    expect(find.text('Monthly'), findsNothing);
    expect(
      find.text('100%'),
      findsOneWidget,
      reason: '750 saved against a 100 target clamps to 100 percent',
    );
    expect(
      find.byKey(const ValueKey('savings-pace')),
      findsNothing,
      reason: 'a day target has no month pace',
    );

    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('budget-period-control')),
        matching: find.text('Year'),
      ),
    );
    await settleUi(tester);

    expect(find.byKey(const ValueKey('savings-empty')), findsOneWidget);
  });

  testWidgets('adding a target saves it and the card shows progress', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1500));
    final now = DateTime.now();
    final seeded = await seed(
      tester,
      rows: [_income(1000, now), _expense(250, now)],
    );

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('savings-add')));
    await settleUi(tester);

    await tester.enterText(
      find.byKey(const ValueKey('savings-name')),
      'Rainy day',
    );
    await tester.enterText(
      find.byKey(const ValueKey('savings-target')),
      '1000',
    );
    await _tapAndSettle(tester, find.byKey(const ValueKey('savings-save')));

    expect(find.byKey(const ValueKey('savings-card')), findsOneWidget);
    expect(find.text('Rainy day'), findsOneWidget);
    expect(find.text('75%'), findsOneWidget);
    expect(seeded.savings.activeGoalFor(SavingsPeriod.month), isNotNull);
  });

  testWidgets('a second target for the same period asks before replacing', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1800));
    final now = DateTime.now();
    final seeded = await seed(
      tester,
      rows: [_income(1000, now), _expense(250, now)],
      goals: [_goal(name: 'Old goal', target: 1000)],
    );

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('savings-add-another')));
    await settleUi(tester);

    await tester.enterText(
      find.byKey(const ValueKey('savings-name')),
      'New goal',
    );
    await tester.enterText(
      find.byKey(const ValueKey('savings-target')),
      '3000',
    );
    await _tapAndSettle(tester, find.byKey(const ValueKey('savings-save')));

    expect(
      find.byKey(const ValueKey('savings-replace-dialog')),
      findsOneWidget,
      reason: 'one active target per period is the rule',
    );

    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('savings-replace-confirm')),
    );

    expect(find.text('New goal'), findsOneWidget);
    expect(find.text('25%'), findsOneWidget);
    expect(seeded.savings.goals.length, 2);
    expect(
      seeded.savings.goals.firstWhere((g) => g.name == 'Old goal').isActive,
      isFalse,
    );
    expect(seeded.savings.activeGoalFor(SavingsPeriod.month)!.name, 'New goal');
  });

  testWidgets('negative net saved is shown as it is, at zero percent', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1500));
    final now = DateTime.now();
    final seeded = await seed(
      tester,
      rows: [_expense(500, now)],
      goals: [_goal(target: 1000)],
    );

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    expect(find.text('0%'), findsOneWidget);
    expect(
      _amountText(tester),
      '-Rs. 500.00 / Rs. 1,000.00',
      reason: 'the bar clamps, the amount does not lie',
    );
  });

  testWidgets('the savings amount and bar stay right, both target links left', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1600));
    final seeded = await seed(tester, goals: [_goal()]);

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    final list = tester.getRect(find.byType(ListView));
    final rightEdge = list.right - AppSpacing.md;
    final leftEdge = list.left + AppSpacing.md;
    expect(
      tester.getRect(find.byKey(const ValueKey('savings-amount'))).right,
      closeTo(rightEdge, 1.0),
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('savings-bar'))).right,
      closeTo(rightEdge, 1.0),
    );
    // "New target" and "Edit target" are tertiary LINKS, so they lead their
    // lines at the same 16dp edge as the target's name — not centred and not
    // parked in the far corner.
    //
    // Measure the LABEL, not the AppButton's own box: the button's Ink is 48dp
    // tall and, given loose width, fills the line while centring its label
    // inside. A rect on the key therefore read 16dp even when the words sat in
    // the middle of the screen, which is exactly the bug this asserts against.
    final editTarget = tester.getRect(find.text('Edit target'));
    expect(editTarget.left, closeTo(leftEdge, 1.0));
    final newTarget = tester.getRect(find.text('New target'));
    expect(
      newTarget.left,
      closeTo(leftEdge, 1.0),
      reason: 'the new-target link starts on the 16dp content edge',
    );
    expect(
      newTarget.center.dx,
      lessThan(list.center.dx),
      reason: 'a centred label means the link is floating, not leading',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting a target returns the section to its empty state', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 1600));
    final seeded = await seed(tester, goals: [_goal()]);

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('savings-edit')));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('savings-delete')));
    await settleUi(tester);
    await _tapAndSettle(
      tester,
      find.byKey(const ValueKey('savings-delete-confirm')),
    );

    expect(find.byKey(const ValueKey('savings-empty')), findsOneWidget);
    expect(seeded.savings.goals, isEmpty);
  });

  testWidgets('the active target holds at 360dp and 1.3x text', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final now = DateTime.now();
    final seeded = await seed(
      tester,
      rows: [_income(1000, now), _expense(250, now)],
      goals: [_goal(name: 'A very long rainy day', target: 1000000)],
    );

    await tester.pumpWidget(appOf(seeded));
    await settleUi(tester);

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('savings-card')),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await settleUi(tester);
    expect(find.byKey(const ValueKey('savings-card')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
