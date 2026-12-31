import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/budgets/budgets_screen.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/app_motion.dart';
import 'package:daily_companion/widgets/edition.dart';
import 'package:daily_companion/widgets/leader_row.dart';

import 'seed_fixture.dart';

import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The money figure out of the category LEADER row, parsed back to a number.
///
/// Read from the rendered value rather than from the provider: the row is what
/// the user sees, and a test that read the model instead would pass while the
/// screen showed the wrong figure. [period] names the row explicitly, so this
/// can never quietly read the previous period's reading after the control
/// switched.
double _foodTotal(WidgetTester tester, BudgetPeriod period) {
  final spent = tester.widget<Text>(
    find.byKey(ValueKey('budget-spent-cat:food:${period.name}')),
  );
  final match = RegExp(r'([\d,]+(?:\.\d+)?)').firstMatch(spent.data!);
  return double.parse(match!.group(1)!.replaceAll(',', ''));
}

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Expense _expense(
  double amount,
  ExpenseCategory category, {
  DateTime? date,
  String description = 'Test expense',
  String? journeyId,
  String? paidByParticipantId,
  String? customCategoryName,
}) {
  return Expense(
    amount: amount,
    category: category,
    customCategoryName: customCategoryName,
    description: description,
    date: date ?? DateTime.now(),
    journeyId: journeyId,
    paidByParticipantId: paidByParticipantId,
  );
}

/// Picks [label] in the budgets category dropdown.
///
/// The default subject is now "All", so a test about a SPECIFIC category has to
/// choose it — which is the real flow anyway, and means these tests exercise the
/// selector instead of assuming a default.
/// The storage-key middle segment for the all-categories budget.
const allKey = allCategoriesKey;

/// Scrolls the budgets list until the leader row for [name] is on screen.
///
/// Every category has its own row now, so reaching one is a scroll, not a
/// dropdown selection. The row itself is the control: its Set limit/Edit limit
/// action opens the same editor the picker used to.
Future<void> revealCategory(WidgetTester tester, String name) async {
  await tester.scrollUntilVisible(
    find.widgetWithText(LeaderRow, name),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await settleUi(tester);
}

/// Opens the "Other categories (N)" disclosure.
///
/// The unspent, unlimited categories are collapsed by default, so a test that
/// needs one of them opens the section the way a reader does.
Future<void> revealOtherCategories(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('budget-other-toggle')),
    250,
    scrollable: find.byType(Scrollable).first,
  );
  await settleUi(tester);
  final toggle = find.byKey(const ValueKey('budget-other-toggle'));
  final collapsed = find.widgetWithText(LeaderRow, 'Food').evaluate().isEmpty;
  if (collapsed) await tester.tap(toggle);
  await settleUi(tester);
}

/// Scrolls back up to the period control after reading a category row.
///
/// The rows are one long list now, so a test that checks both a lower
/// category and the period control has to travel between them the way a
/// reader does — the control is not pinned.
Future<void> revealPeriodControl(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('budget-period-control')),
    -250,
    scrollable: find.byType(Scrollable).first,
  );
  await settleUi(tester);
}

void main() {
  setUpAll(() async {
    // The app's face, not Ahem: under the test font every glyph is a full em,
    // so "All categories" measures twice its real width and the label cap
    // question becomes a measurement of the test font.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('period-aware storage keys', () {
    // THE KEY IS THE PERIOD. It used to be `cat:food`, so a monthly food limit
    // and a weekly one shared one slot: setting the weekly number replaced the
    // monthly one, and only whichever was written last was ever readable.
    test('a limit for one period does not disturb another', () async {
      final budgets = BudgetProvider();
      await budgets.setLimit(
        label: 'food',
        amount: 2000,
        period: BudgetPeriod.month,
      );
      await budgets.setLimit(
        label: 'food',
        amount: 500,
        period: BudgetPeriod.week,
      );

      expect(budgets.limitFor(label: 'food', period: BudgetPeriod.month), 2000);
      expect(budgets.limitFor(label: 'food', period: BudgetPeriod.week), 500);
      expect(
        budgets.limitFor(label: 'food', period: BudgetPeriod.year),
        isNull,
      );

      // And they SURVIVE a reload, so this is not just in-memory bookkeeping.
      final reloaded = BudgetProvider();
      await reloaded.load();
      expect(
        reloaded.limitFor(label: 'food', period: BudgetPeriod.month),
        2000,
      );
      expect(reloaded.limitFor(label: 'food', period: BudgetPeriod.week), 500);
      expect(reloaded.budgets.length, 2);
    });

    test('a trip limit is period-aware too', () async {
      final budgets = BudgetProvider();
      await budgets.setLimit(
        scope: 'trip-1',
        label: 'trip-1',
        amount: 8000,
        period: BudgetPeriod.month,
      );
      await budgets.setLimit(
        scope: 'trip-1',
        label: 'trip-1',
        amount: 2000,
        period: BudgetPeriod.year,
      );

      expect(
        budgets.limitFor(
          scope: 'trip-1',
          label: 'trip-1',
          period: BudgetPeriod.month,
        ),
        8000,
      );
      expect(
        budgets.limitFor(
          scope: 'trip-1',
          label: 'trip-1',
          period: BudgetPeriod.year,
        ),
        2000,
      );
    });

    test('a key reads back with its period attached', () {
      expect(BudgetKey.parse('cat:food:week')!.period, BudgetPeriod.week);
      expect(BudgetKey.parse('cat:food:week')!.isLegacy, isFalse);
      expect(BudgetKey.parse('cat:food:week')!.label, 'food');
      expect(BudgetKey.parse('cat:food:week')!.isJourneyLevel, isFalse);

      final trip = BudgetKey.parse('trip:8f14e45f:year')!;
      expect(trip.scope, '8f14e45f');
      expect(trip.period, BudgetPeriod.year);
      expect(trip.isJourneyLevel, isTrue);

      // A segment that is not a period is REJECTED rather than guessed at: a
      // corrupt key reported as a real budget is worse than a key ignored.
      expect(BudgetKey.parse('cat:food:fortnight'), isNull);
      expect(BudgetKey.parse('nonsense'), isNull);
    });

    test(
      'only the budgets for a period are read against that spending',
      () async {
        // A monthly limit and a weekly one both exist, so reading every budget
        // against one period's spending would judge each against the wrong figure.
        final provider = BudgetProvider();
        await provider.setLimit(
          label: 'food',
          amount: 500,
          period: BudgetPeriod.week,
        );
        await provider.setLimit(
          label: 'food',
          amount: 2000,
          period: BudgetPeriod.month,
        );
        final index = BudgetSpendIndex(
          period: BudgetPeriod.week,
          anchorMonth: DateTime(2026, 10),
          total: 900,
          byCategory: {'food': 900},
          byJourney: const {},
        );
        final statuses = provider.statusesFor(index, journeyLabels: const {});
        expect(statuses.length, 1);
        expect(statuses.single.period, BudgetPeriod.week);
        expect(statuses.single.label, 'Food');
      },
    );

    test('a notification key is period-aware, so a crossing speaks twice', () {
      // With a period-less key, this week's crossing was suppressed as a
      // duplicate of this month's and the user was told about it once, ever.
      const month = BudgetStatus(
        label: 'Food',
        limit: 100,
        spent: 120,
        period: BudgetPeriod.month,
      );
      const week = BudgetStatus(
        label: 'Food',
        limit: 100,
        spent: 120,
        period: BudgetPeriod.week,
      );
      expect(month.storageKey, isNot(week.storageKey));
      expect(month.storageKey, 'cat:Food:month');
      expect(week.storageKey, 'cat:Food:week');
    });
  });

  group('the period-less key migration', () {
    // Limits were stored as `budget_limit_cat:food`. They belong to MONTH,
    // because month was the only period that ever existed. The old key is
    // REMOVED so the migration cannot run twice and cannot leave a shadow copy
    // that a later write would resurrect.
    test(
      'a period-less limit lands on month and the old key is gone',
      () async {
        // Stored in hundredths, so 4500 rupees is 450000. The first version of
        // this test wrote 4500 and expected 4500 back, which would also have
        // passed against a provider that ignored units entirely.
        SharedPreferences.setMockInitialValues({
          'budget_limit_cat:food': 450000,
        });
        final prefs = await SharedPreferences.getInstance();

        final budgets = BudgetProvider();
        await budgets.load();

        expect(budgets.migrationsApplied, 1);
        expect(
          budgets.limitFor(label: 'food', period: BudgetPeriod.month),
          4500,
        );
        expect(prefs.containsKey('budget_limit_cat:food'), isFalse);
        expect(prefs.getInt('budget_limit_cat:food:month'), 450000);

        // The migrated value survives a second load, and the migration does NOT
        // run again — the key it would migrate no longer exists.
        final again = BudgetProvider();
        await again.load();
        expect(again.migrationsApplied, 0);
        expect(again.limitFor(label: 'food', period: BudgetPeriod.month), 4500);
      },
    );

    test('a period-less trip limit migrates to month too', () async {
      // Not only categories: leaving trip limits on the old key would orphan
      // every limit the user had set for a trip.
      SharedPreferences.setMockInitialValues({
        'budget_limit_trip:abc123': 900000,
      });
      final prefs = await SharedPreferences.getInstance();

      final budgets = BudgetProvider();
      await budgets.load();

      expect(budgets.migrationsApplied, 1);
      expect(
        budgets.limitFor(
          scope: 'abc123',
          label: 'abc123',
          period: BudgetPeriod.month,
        ),
        9000,
      );
      expect(prefs.containsKey('budget_limit_trip:abc123'), isFalse);
      expect(prefs.getInt('budget_limit_trip:abc123:month'), 900000);
    });

    test('period-aware and legacy limits coexist after a migration', () async {
      SharedPreferences.setMockInitialValues({
        'budget_limit_cat:food': 450000,
        'budget_limit_cat:food:week': 50000,
      });

      final budgets = BudgetProvider();
      await budgets.load();

      expect(budgets.migrationsApplied, 1);
      expect(budgets.limitFor(label: 'food', period: BudgetPeriod.month), 4500);
      expect(budgets.limitFor(label: 'food', period: BudgetPeriod.week), 500);
      expect(budgets.budgets.length, 2);
    });

    test('an unparseable key is left alone rather than deleted', () async {
      // It might belong to a future version. Removing it would destroy a limit
      // this build has no way to interpret.
      SharedPreferences.setMockInitialValues({
        'budget_limit_cat:food:fortnight': 70000,
      });
      final prefs = await SharedPreferences.getInstance();

      final budgets = BudgetProvider();
      await budgets.load();

      expect(budgets.migrationsApplied, 0);
      expect(prefs.containsKey('budget_limit_cat:food:fortnight'), isTrue);
    });
  });

  group('period windows', () {
    test('a month window is half-open, so the last day is inside it', () {
      final window = BudgetPeriod.month.window(DateTime(2024, 5));
      expect(window.start, DateTime(2024, 5, 1));
      expect(window.end, DateTime(2024, 6, 1));
      // The 31st is in May. `isBefore(end)` rather than `isAfter(start)` and
      // `<= lastDay`, because a one-day range returning nothing at all is a
      // silent empty result rather than an error.
      expect(DateTime(2024, 5, 31).isBefore(window.end), isTrue);
    });

    test('a week window starts on Monday, matching the weekly chart', () {
      // 2024-05-15 is a Wednesday.
      final window = BudgetPeriod.week.window(DateTime(2024, 5, 15));
      expect(window.start, DateTime(2024, 5, 13));
      expect(window.start.weekday, DateTime.monday);
      expect(window.end, DateTime(2024, 5, 20));
    });

    test('a year window is the calendar year', () {
      final window = BudgetPeriod.year.window(DateTime(2024, 5, 15));
      expect(window.start, DateTime(2024));
      expect(window.end, DateTime(2025));
    });
  });

  group('the spending accessor', () {
    Future<TransactionProvider> seeded() async {
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(2024, 5);
      await provider.addTransaction(
        _expense(100, ExpenseCategory.food, date: DateTime(2024, 5, 3)),
      );
      await provider.addTransaction(
        _expense(250, ExpenseCategory.travel, date: DateTime(2024, 5, 8)),
      );
      // Outside the month, must not be counted.
      await provider.addTransaction(
        _expense(999, ExpenseCategory.food, date: DateTime(2024, 4, 30)),
      );
      return provider;
    }

    test('totals and per-category figures agree with each other', () async {
      final provider = await seeded();
      final index = provider.spendIndex(anchor: DateTime(2024, 5));

      expect(index.total, 350);
      expect(index.forCategory(ExpenseCategory.food), 100);
      expect(index.forCategory(ExpenseCategory.travel), 250);
      // The April record is outside the window.
      expect(index.totalSpendCategory(ExpenseCategory.food.name), 100);
    });

    test('a day and week anchor measure the day they are GIVEN, not the 1st', () async {
      // 20 May 2024 was a Monday. The accessor used to normalize the anchor to
      // DateTime(y, m) before window(), so a DAY budget anchored on the 20th
      // measured the 1st, and a WEEK budget measured the week containing the
      // 1st. Different amounts make the misread visible: 250 on the 20th,
      // 400 on the 1st.
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(2024, 5);
      await provider.addTransaction(
        _expense(250, ExpenseCategory.food, date: DateTime(2024, 5, 20, 9)),
      );
      await provider.addTransaction(
        _expense(400, ExpenseCategory.food, date: DateTime(2024, 5, 1, 9)),
      );

      // DAY anchored on the 20th counts the 20th only.
      expect(
        provider
            .spendIndex(period: BudgetPeriod.day, anchor: DateTime(2024, 5, 20))
            .total,
        250,
      );
      // WEEK anchored on the 20th is the week containing the 20th
      // (Mon 20 – Sun 26), which the 1st's 400 falls outside.
      expect(
        provider
            .spendIndex(
              period: BudgetPeriod.week,
              anchor: DateTime(2024, 5, 20),
            )
            .total,
        250,
      );
      // MONTH and YEAR ignore the day, so both records are in both windows.
      expect(
        provider
            .spendIndex(
              period: BudgetPeriod.month,
              anchor: DateTime(2024, 5, 20),
            )
            .total,
        650,
      );
      expect(
        provider
            .spendIndex(
              period: BudgetPeriod.year,
              anchor: DateTime(2024, 5, 20),
            )
            .total,
        650,
      );
    });

    test('a period wider than the loaded month is not answered off one month', () async {
      final provider = TransactionProvider();
      // The screen is showing May.
      await provider.loadTransactionsForMonth(2024, 5);
      await provider.addTransaction(
        _expense(100, ExpenseCategory.food, date: DateTime(2024, 5, 3)),
      );
      // A record in another month, as if saved and then navigated away from.
      await provider.addTransaction(
        _expense(7000, ExpenseCategory.travel, date: DateTime(2024, 2, 10)),
      );

      // May, asked about May: the loaded month answers it.
      expect(provider.spendIndex(anchor: DateTime(2024, 5)).total, 100);
      // A YEAR anchored on May must not report May's 100 as a year's spending.
      // Reading the loaded month for a wide window is the failure this guards:
      // a yearly budget would show 1% used and the user would set no limits.
      expect(
        provider
            .spendIndex(period: BudgetPeriod.year, anchor: DateTime(2024, 5))
            .total,
        7100,
      );
      // A MONTH anchored on a month that is not loaded must not report nothing.
      expect(provider.spendIndex(anchor: DateTime(2024, 2)).total, 7000);
    });

    test('a week anchor narrows the same accessor', () async {
      final provider = await seeded();
      // The 3rd is a Friday; that Monday-to-Sunday week runs 29 April to 5 May,
      // so it catches the 3rd's 100 and the 8th's 250 falls outside it. A week
      // window is not a month window with fewer days — it has to be able to
      // reach into the month before.
      final index = provider.spendIndex(
        period: BudgetPeriod.week,
        anchor: DateTime(2024, 5, 3),
      );
      // The 3rd (100) is in that week. The 8th (250) is not. The seeded 30 April
      // record (999) IS — which is the point: a week window has to reach back
      // into the previous month, so it cannot be answered from a list holding
      // only May.
      expect(index.total, 1099);
      expect(index.forCategory(ExpenseCategory.food), 1099);
      expect(index.forCategory(ExpenseCategory.travel), 0);
    });

    test('the accessor is the single source: totalSpend and categorySpend read it', () async {
      final provider = await seeded();
      final anchor = DateTime(2024, 5);
      // If these three ever computed their own sums, a change to what counts as
      // my spending would move the index and leave these behind. They are here to
      // fail if someone inlines one.
      expect(
        provider.totalSpend(anchor: anchor),
        provider.spendIndex(anchor: anchor).total,
      );
      expect(
        provider.categorySpend(ExpenseCategory.food, anchor: anchor),
        provider.spendIndex(anchor: anchor).forCategory(ExpenseCategory.food),
      );
    });
  });

  group('journey budgets are a separate pool', () {
    test('a trip expense I paid counts in BOTH pools', () async {
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(2024, 5);
      // "Me" is a fact about the TRIP, not the expense, so the provider has to be
      // told. Omitting this is not a no-op: the first version of the rule assumed
      // any non-null payer was somebody else and silently dropped the user's own
      // trip spending while looking exactly correct.
      provider.setLocalParticipant('trip-1', 'me');
      await provider.addTransaction(
        _expense(
          500,
          ExpenseCategory.food,
          date: DateTime(2024, 5, 4),
          journeyId: 'trip-1',
          paidByParticipantId: 'me',
        ),
      );
      final index = provider.spendIndex(anchor: DateTime(2024, 5));

      // The CORRECTED rule: my own trip spending is my spending. It has to agree
      // with the month total printed directly above the budget.
      expect(index.forCategory(ExpenseCategory.food), 500);
      expect(index.total, 500);
      // And it is also the trip's cost.
      expect(index.forJourney('trip-1'), 500);
    });

    test("another participant's trip expense counts nowhere", () async {
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(2024, 5);
      provider.setLocalParticipant('trip-1', 'me');
      await provider.addTransaction(
        _expense(
          700,
          ExpenseCategory.food,
          date: DateTime(2024, 5, 4),
          journeyId: 'trip-1',
          paidByParticipantId: 'someone-else',
        ),
      );
      final index = provider.spendIndex(anchor: DateTime(2024, 5));

      expect(index.total, 0);
      expect(index.forCategory(ExpenseCategory.food), 0);
      expect(index.forJourney('trip-1'), 0);
    });

    test('a trip expense with no recorded payer counts — pre-field history', () async {
      final provider = TransactionProvider();
      await provider.loadTransactionsForMonth(2024, 5);
      provider.setLocalParticipant('trip-1', 'me');
      await provider.addTransaction(
        _expense(
          300,
          ExpenseCategory.travel,
          date: DateTime(2024, 5, 6),
          journeyId: 'trip-1',
        ),
      );
      final index = provider.spendIndex(anchor: DateTime(2024, 5));

      // Every expense written before `paidByParticipantId` existed has no payer.
      // Treating those as somebody else's would erase real spending. The
      // participant is set here precisely to prove it: the rule must not treat
      // an unknown payer as "not mine" just because a trip has an answer.
      expect(index.total, 300);
      expect(index.forJourney('trip-1'), 300);
    });

    test(
      'a plain expense with no journey counts in the app pool only',
      () async {
        final provider = TransactionProvider();
        await provider.loadTransactionsForMonth(2024, 5);
        await provider.addTransaction(
          _expense(80, ExpenseCategory.food, date: DateTime(2024, 5, 6)),
        );
        final index = provider.spendIndex(anchor: DateTime(2024, 5));

        expect(index.forCategory(ExpenseCategory.food), 80);
        expect(index.byJourney, isEmpty);
      },
    );
  });

  group('limits are stored, spend is not', () {
    test(
      'a limit round-trips through SharedPreferences with no new box',
      () async {
        final provider = BudgetProvider();
        await provider.setLimit(label: 'food', amount: 4500);

        // A fresh provider reading the same store sees the same limit. This is
        // what proves the limit is persisted rather than held in memory.
        final reloaded = BudgetProvider();
        await reloaded.load();
        expect(reloaded.limitFor(label: 'food'), 4500);
      },
    );

    test('a fractional limit is not rounded away', () async {
      final provider = BudgetProvider();
      await provider.setLimit(label: 'food', amount: 199.5);
      final reloaded = BudgetProvider();
      await reloaded.load();
      expect(reloaded.limitFor(label: 'food'), 199.5);
    });

    test('zero and negative mean unset, not a budget of nothing', () async {
      final provider = BudgetProvider();
      await provider.setLimit(label: 'food', amount: 5000);
      await provider.setLimit(label: 'food', amount: 0);
      expect(provider.hasLimit(label: 'food'), isFalse);

      await provider.setLimit(label: 'food', amount: -100);
      expect(provider.hasLimit(label: 'food'), isFalse);
    });

    test(
      'a journey limit and a category limit with the same name coexist',
      () async {
        final provider = BudgetProvider();
        await provider.setLimit(label: 'food', amount: 5000);
        await provider.setLimit(
          scope: 'journey-1',
          label: 'food',
          amount: 20000,
        );

        expect(provider.limitFor(label: 'food'), 5000);
        expect(provider.limitFor(scope: 'journey-1', label: 'food'), 20000);
        expect(provider.budgets, hasLength(2));
      },
    );
  });

  group('against a realistic month', () {
    // The invariant the whole accessor exists to protect: the per-category
    // figures and the month total come from ONE pass over the data, so they
    // cannot disagree. Run against the seeded fixture rather than a
    // hand-built list, because the fixture is where shared-trip expenses,
    // custom categories and a settlement all coexist — the cases a synthetic
    // list would leave out.
    test('per-category totals add up to the month total', () async {
      await SeedFixture.seed();
      final provider = TransactionProvider();
      await provider.initialize();

      final index = provider.spendIndex(
        anchor: provider.currentMonth ?? DateTime.now(),
      );

      // EVERY key, not just the nine enum values.
      //
      // Summing only the enum categories used to equal the total, because every
      // custom category was filed under `other` and was therefore inside the
      // sum. Now each custom category has its own key — which is the point, so
      // "Coffee" can be budgeted — and the enum-only sum legitimately falls
      // SHORT by exactly the custom spend. The invariant that matters is that no
      // money is unaccounted for, and that is the full sum below.
      var customSum = 0.0;
      for (final key in index.byCategory.keys) {
        if (key.startsWith('custom:')) {
          customSum += index.byCategory[key]!;
        }
      }
      expect(
        customSum,
        greaterThan(0),
        reason: 'the fixture has custom categories and they must be separate',
      );

      var categorySum = 0.0;
      for (final value in index.byCategory.values) {
        categorySum += value;
      }
      expect(
        categorySum,
        moreOrLessEquals(index.total, epsilon: 0.01),
        reason:
            'a budget that reads one and the month card that reads the '
            'other is exactly the inconsistency this accessor exists to prevent',
      );

      // And the two halves of that sum are genuinely disjoint: no custom money
      // left inside `other`, which is the bug the split fixed.
      for (final category in ExpenseCategory.values) {
        if (category != ExpenseCategory.other) continue;
        final other = index.forCategory(ExpenseCategory.other);
        for (final key in index.byCategory.keys) {
          if (!key.startsWith('custom:')) continue;
          expect(
            index.byCategory[key],
            isNot(equals(other)),
            reason: '$key is still collapsed into other',
          );
        }
      }

      // Every by-journey figure is a subset of the total, never additional to
      // it. A trip's cost is already counted in a category; adding the two pools
      // together would double-count every trip expense.
      var journeySum = 0.0;
      for (final amount in index.byJourney.values) {
        journeySum += amount;
      }
      expect(
        journeySum,
        lessThanOrEqualTo(index.total + 0.01),
        reason: 'the two pools are views of the same spend, not two spends',
      );
    });
  });

  group('BudgetStatus', () {
    test('an unset limit reports no limit and no progress', () {
      const status = BudgetStatus(label: 'Food', limit: null, spent: 900);
      expect(status.hasLimit, isFalse);
      expect(status.progress, 0);
      expect(status.shouldNotify, isFalse);
      expect(status.describe((v) => '$v'), 'No limit set');
    });

    test('progress is clamped but the ratio is not', () {
      const status = BudgetStatus(label: 'Food', limit: 100, spent: 250);
      // A progress bar cannot ask for more than its own track.
      expect(status.progress, 1.0);
      // But the copy needs the real ratio to be able to say "over by".
      expect(status.ratio, 2.5);
      expect(status.isOverspent, isTrue);
    });

    test('near-limit and overspent are different states', () {
      const near = BudgetStatus(label: 'Food', limit: 100, spent: 85);
      const over = BudgetStatus(label: 'Food', limit: 100, spent: 120);
      expect(near.isNearLimit, isTrue);
      expect(near.isOverspent, isFalse);
      expect(over.isNearLimit, isFalse);
      expect(over.isOverspent, isTrue);
      // Both notify, for different reasons.
      expect(near.shouldNotify, isTrue);
      expect(over.shouldNotify, isTrue);
    });

    test('spend at exactly the limit is not yet overspent', () {
      const status = BudgetStatus(label: 'Food', limit: 100, spent: 100);
      expect(status.isOverspent, isFalse);
      expect(status.isNearLimit, isTrue);
    });
  });

  group('the budgets screen', () {
    Future<TransactionProvider> pump(
      WidgetTester tester, {
      List<Transaction>? items,
      BudgetProvider? budgetProvider,
      List<String> recentCustomCategories = const [],
    }) async {
      final provider = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        for (final item in items ?? <Transaction>[]) {
          await p.addTransaction(item);
        }
        // The SECOND source the picker reads. Both have to be present to
        // reproduce the device, where the same category was filed under two
        // different ids and listed twice.
        for (final name in recentCustomCategories) {
          await p.addCustomCategory(name);
        }
        return p;
      }))!;
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;
      final budgets = budgetProvider ?? BudgetProvider();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(value: provider),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider<BudgetProvider>.value(value: budgets),
            ChangeNotifierProvider(create: (_) => SavingsProvider()),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const Scaffold(body: BudgetsScreen()),
          ),
        ),
      );
      await settleUi(tester);
      return provider;
    }

    testWidgets('All leads, and an unset all-categories cap says so', (
      tester,
    ) async {
      // The aggregate is the first spend reading: a cap on everything in the
      // period is what most people mean. Every category has its own leader row
      // below it, at every count — there is no picker over the same list.
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pump(tester);

      // The whole row is the control that sets the limit, so the unset state
      // is still one tap away — and the aggregate prints its total rather
      // than "No limit", because a total of nothing is still a reading.
      expect(find.byKey(ValueKey('budget-edit-cat:$allKey:month')), findsOne);
      expect(
        find.byKey(ValueKey('budget-percent-cat:$allKey:month')),
        findsNothing,
        reason: 'the row is one line: no percentage, no bar',
      );
      expect(find.text('All categories'), findsWidgets);
      expect(find.text('Everything you spend'), findsNothing);
      // The aggregate's right-hand side is its total, not "No limit".
      expect(find.byKey(const ValueKey('budget-total-line')), findsOneWidget);
      expect(find.textContaining('No limit set'), findsNothing);
    });

    testWidgets('at 360dp the All row carries no clipped caption', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await pump(tester);

      final all = find.byKey(const ValueKey('budget-edit-cat:$allKey:month'));
      expect(all, findsOneWidget);

      // No caption under the label at all, so there is nothing that can be
      // ellipsized there. Read from the rendered row as well as the widget
      // field, so a caption added by the caller could not slip past.
      final texts = find
          .descendant(of: all, matching: find.byType(Text))
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .whereType<String>()
          // The leader's own dot run is a Text child of the row; it is the
          // leader, not a caption.
          .where((text) => !text.startsWith('. '))
          .toList();
      expect(texts.first, 'All categories');
      expect(
        texts.where(
          (text) => text != 'All categories' && !RegExp(r'\d').hasMatch(text),
        ),
        isEmpty,
        reason: 'the row is the label and the amount, nothing between',
      );
      expect(find.byKey(const ValueKey('budget-row-subtitle')), findsNothing);
    });

    testWidgets('1.3x text keeps the All label whole at 360dp', (tester) async {
      // The 1.3x audit caught this row as "All cate...": the label cap was half
      // the group's width and the words need about 0.57 of it. The wider cap
      // may shorten the dotted leader, never the value.
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(
        tester,
        items: [_expense(1250.50, ExpenseCategory.food, description: 'Lunch')],
      );

      final all = find.byKey(const ValueKey('budget-edit-cat:$allKey:month'));
      expect(all, findsOneWidget);
      final label = find.descendant(
        of: all,
        matching: find.text('All categories'),
      );
      final paragraph = tester.renderObject<RenderParagraph>(label);
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: 'the All row must print its name whole at 1.3x',
      );

      final total = find.byKey(const ValueKey('budget-total-line'));
      expect(total, findsOneWidget);
      final rowRect = tester.getRect(all);
      final listRect = tester.getRect(find.byType(ListView));
      if (isDaypass) {
        expect(
          tester.getRect(total).left,
          closeTo(tester.getRect(label).left, 1),
        );
        expect(rowRect.left, closeTo(listRect.left + AppSpacing.md + 18, 1));
      } else {
        expect(tester.getRect(total).right, closeTo(rowRect.right, 1));
        expect(rowRect.right, closeTo(listRect.right - AppSpacing.md - 14, 1));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'dots centre on labels and controls align to their containers',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phoneSmall);
        await pump(
          tester,
          items: [
            _expense(1250.50, ExpenseCategory.food, description: 'Lunch'),
          ],
        );

        final category = isDaypass ? 'Food' : 'All categories';
        final row = find.widgetWithText(LeaderRow, category);
        final label = find.descendant(of: row, matching: find.text(category));
        final dot = find.byKey(
          ValueKey(
            isDaypass
                ? 'budget-dot-cat:food:month'
                : 'budget-dot-cat:$allKey:month',
          ),
        );
        expect(dot, findsOneWidget);

        final labelRect = tester.getRect(label);
        final dotRect = tester.getRect(dot);
        // The dot is a bullet on the reading line, not a mark riding the top of
        // the row's box.
        expect(
          dotRect.center.dy,
          closeTo(labelRect.center.dy, 4),
          reason: 'the category dot must centre with its label',
        );

        final listRight = tester.getRect(find.byType(ListView)).right;
        final aligned = isDaypass
            ? find.byKey(const ValueKey('budget-spent-cat:food:month'))
            : find.byKey(const ValueKey('budget-total-line'));
        expect(
          tester.getRect(aligned).right,
          closeTo(listRight - AppSpacing.md - (isDaypass ? 0 : 14), 1),
        );

        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('budget-other-toggle')),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await settleUi(tester);
        final chevron = tester.getRect(
          find.descendant(
            of: find.byKey(const ValueKey('budget-other-toggle')),
            matching: find.byIcon(Icons.expand_more_rounded),
          ),
        );
        expect(chevron.right, closeTo(listRight - AppSpacing.md, 1.0));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('the list starts with All, then every built-in category', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pump(tester);

      // "All" FIRST. It is the aggregate and the thing most people mean by a
      // budget. Read from the rendered rows, in order, because the rows are
      // the reading now — there is no picker list to inspect separately.
      final all = find.byKey(const ValueKey('budget-edit-cat:$allKey:month'));
      expect(all, findsOneWidget);

      // Every unspent, unlimited category sits under one disclosure now —
      // the list above it is the categories with a reading.
      expect(find.byKey(const ValueKey('budget-other-toggle')), findsOneWidget);
      await revealOtherCategories(tester);
      final food = find.widgetWithText(LeaderRow, 'Food');
      expect(food, findsOneWidget);

      await revealCategory(tester, 'Travel');
      expect(find.widgetWithText(LeaderRow, 'Travel'), findsOneWidget);
      // Nothing invented appears when there is no custom spending.
      expect(find.widgetWithText(LeaderRow, 'Coffee'), findsNothing);
    });

    testWidgets('a category added to an expense is offered as a budget', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      // The app-integration case: a category the user typed into an expense.
      // Before this it filed under "other" and could not be budgeted at all.
      await pump(
        tester,
        items: [
          _expense(
            500,
            ExpenseCategory.other,
            customCategoryName: 'Coffee',
            description: 'Flat white',
          ),
        ],
        // The device had BOTH: spending filed it as `suggested:coffee` and the
        // recent list as `custom:coffee`, so the list showed Coffee twice.
        recentCustomCategories: const ['Coffee'],
      );

      await revealCategory(tester, 'Coffee');
      final coffeeRow = find.widgetWithText(LeaderRow, 'Coffee');
      expect(
        coffeeRow,
        findsOneWidget,
        reason: 'a category spent on must be budgetable',
      );

      // And it reads its OWN money, not the whole of `other`. The id is read
      // back from the row's own amount key rather than written here: a custom
      // category whose name matches one the app suggests is filed under
      // `suggested:coffee` so it keeps that icon, and hardcoding `custom:`
      // would be asserting a storage detail the registry is allowed to choose.
      final spent = tester
          .widgetList<Text>(
            find.descendant(of: coffeeRow, matching: find.byType(Text)),
          )
          .firstWhere((text) {
            final key = text.key;
            return key is ValueKey<String> &&
                key.value.startsWith('budget-spent-cat:');
          });
      final storageKey = (spent.key! as ValueKey<String>).value.substring(
        'budget-spent-'.length,
      );
      expect(
        find.byKey(ValueKey('budget-edit-$storageKey')),
        findsOne,
        reason: 'the Coffee row is its own subject and opening it sets a limit',
      );
      // ONE LINE: dot, name, leader, amount. No caption, no subtitle.
      expect(find.byKey(ValueKey('budget-caption-$storageKey')), findsNothing);
      expect(find.text('Your own category'), findsNothing);
      // Tapping the row opens the existing limit editor.
      await tester.tap(find.byKey(ValueKey('budget-edit-$storageKey')));
      await settleUi(tester);
      expect(find.byKey(const ValueKey('limit-editor-field')), findsOneWidget);

      // ONCE. The device showed "Coffee" TWICE: the spending key was
      // `suggested:coffee` while the recent-name key was `custom:coffee`, and a
      // set of IDS cannot know they are the same category. Two entries means two
      // separate budgets for one thing.
      expect(
        find.widgetWithText(LeaderRow, 'Coffee'),
        findsOneWidget,
        reason: 'a category is identified by its name, so it is listed once',
      );
    });

    testWidgets('an all-categories limit is a limit on the total', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        await b.load();
        await b.setLimit(label: allCategoriesKey, amount: 1000);
        return b;
      }))!;

      await pump(
        tester,
        budgetProvider: budgets,
        items: [
          _expense(300, ExpenseCategory.food, date: now),
          _expense(200, ExpenseCategory.travel, date: now),
        ],
      );

      // The aggregate carries the period TOTAL, and its row is the editor
      // for the total's cap.
      expect(
        find.byKey(const ValueKey('budget-tune-cat:$allKey:month')),
        findsOne,
      );
      final total = tester.widget<Text>(
        find.byKey(const ValueKey('budget-total-line')),
      );
      expect(total.data, contains('500'));
      // The cap itself is read in the sheet the row opens.
      await tester.tap(
        find.byKey(const ValueKey('budget-tune-cat:$allKey:month')),
      );
      await settleUi(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('limit-editor-field')))
            .controller!
            .text,
        '1000',
      );
    });

    testWidgets('there is ONE reading, not a picker over a second reading', (
      tester,
    ) async {
      // The control set is a decision. A category picker over the same list
      // was two controls for one thing — and it duplicated the aggregate, which
      // already states the total. The rows themselves are the reading.
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pump(tester);

      expect(
        find.byKey(const ValueKey('budget-category-select')),
        findsNothing,
        reason: 'the dropdown is gone; every category is a leader row',
      );
      // No chip row of categories either.
      for (final category in budgetableCategories()) {
        expect(
          find.byKey(ValueKey('budget-category-chip-${category.name}')),
          findsNothing,
        );
      }
      // The aggregate is still the FIRST row; categories with a reading
      // follow it, and the rest are one disclosure below.
      expect(find.byKey(const ValueKey('budget-total-line')), findsOne);
      await revealOtherCategories(tester);
      await revealCategory(tester, 'Food');
      expect(find.widgetWithText(LeaderRow, 'Food'), findsOneWidget);
    });

    testWidgets('the period and named range lead the category readings', (
      tester,
    ) async {
      // A tall canvas so the aggregate and the first category row are both
      // laid out: this test is about the ORDER on the page, not the fold.
      usePhoneLayout(tester, const Size(412, 1600));
      await pump(tester);

      final control = find.byKey(const ValueKey('budget-period-control'));
      final range = find.byKey(const ValueKey('budget-range-label'));
      expect(control, findsOne);
      expect(range, findsOne);
      expect(
        tester.getTopLeft(range).dy,
        lessThan(tester.getTopLeft(control).dy),
      );

      // The aggregate leads the spend section, and its leader row carries the
      // one total. The header no longer prints a second one.
      expect(find.byKey(const ValueKey('budget-total-line')), findsOne);
      final total = tester.getTopLeft(
        find.byKey(const ValueKey('budget-total-line')),
      );
      final totalLine = tester.widget<Text>(
        find.byKey(const ValueKey('budget-total-line')),
      );
      expect(totalLine.data, contains('Rs.'));
      await revealOtherCategories(tester);
      await revealCategory(tester, 'Food');
      final food = tester.getTopLeft(find.widgetWithText(LeaderRow, 'Food'));
      expect(tester.getTopLeft(control).dy, lessThan(food.dy));
      expect(
        total.dy,
        lessThan(food.dy),
        reason: 'All categories is the first spend reading',
      );
      expect(
        find.textContaining('spent'),
        findsNothing,
        reason: 'the removed header total must not come back beside the row',
      );
    });

    testWidgets('the four period segments stay on one line at 360dp', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await pump(tester);

      final control = tester.getSize(
        find.byKey(const ValueKey('budget-period-control')),
      );
      // A wrapped label ("Mo/nth") pushes the control past the single-row
      // height the tab sets.
      expect(control.height, lessThanOrEqualTo(48));
      // Every segment label is present whole.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('budget-period-control')),
          matching: find.text('Month'),
        ),
        findsOne,
      );
      // And nothing is clipped by a selection check: the default check icon
      // ate the selected segment's room, rendering "Month" as "Mon" at 360.
      // The selection is already filled, so the icon is redundant.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('budget-period-control')),
          matching: find.byIcon(Icons.check),
        ),
        findsNothing,
        reason: 'the selected segment shows its fill, not a check icon',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a set limit draws the bar and says what is left', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        await b.setLimit(label: 'food', amount: 1000);
        return b;
      }))!;

      await pump(
        tester,
        budgetProvider: budgets,
        items: [_expense(250, ExpenseCategory.food, date: now)],
      );

      await revealCategory(tester, 'Food');

      // The row still carries its amount, and now a thin bar plus the one
      // sentence the amount alone did not state: what is left.
      final amount = tester.widget<Text>(
        find.byKey(const ValueKey('budget-spent-cat:food:month')),
      );
      expect(amount.data, contains('250'));

      final barFinder = find.byKey(const ValueKey('budget-bar-cat:food:month'));
      expect(barFinder, findsOneWidget);
      expect(tester.widget<AppProgressBar>(barFinder).value, 0.25);

      final caption = tester.widget<Text>(
        find.byKey(const ValueKey('budget-caption-cat:food:month')),
      );
      expect(caption.data, 'Budget left: Rs. 750.00');
      expect(
        caption.textAlign,
        TextAlign.end,
        reason: 'the money sentence sits under the amount it qualifies',
      );
      final tokens = AppTokens.of(tester.element(barFinder));
      expect(
        tester.widget<AppProgressBar>(barFinder).color,
        tokens.primary,
        reason: 'plenty of room is the ordinary accent, not a warning',
      );
    });

    testWidgets('80% or more is the warning state', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        await b.setLimit(label: 'food', amount: 1000);
        return b;
      }))!;
      await pump(
        tester,
        budgetProvider: budgets,
        items: [_expense(850, ExpenseCategory.food, date: now)],
      );
      await revealCategory(tester, 'Food');

      final bar = find.byKey(const ValueKey('budget-bar-cat:food:month'));
      final tokens = AppTokens.of(tester.element(bar));
      expect(
        tester.widget<AppProgressBar>(bar).color,
        tokens.warning,
        reason: 'the last fifth of a limit is a warning, not the normal accent',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('budget-caption-cat:food:month')),
            )
            .data,
        'Budget left: Rs. 150.00',
      );
    });

    testWidgets('a passed limit is the expense colour and says over', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        await b.setLimit(label: 'food', amount: 1000);
        return b;
      }))!;
      await pump(
        tester,
        budgetProvider: budgets,
        items: [_expense(1200, ExpenseCategory.food, date: now)],
      );
      await revealCategory(tester, 'Food');

      final bar = find.byKey(const ValueKey('budget-bar-cat:food:month'));
      final tokens = AppTokens.of(tester.element(bar));
      expect(
        tester.widget<AppProgressBar>(bar).color,
        tokens.expense,
        reason: 'a passed limit uses the money-out colour',
      );
      expect(
        tester
            .widget<Text>(
              find.byKey(const ValueKey('budget-caption-cat:food:month')),
            )
            .data,
        'Over budget: Rs. 200.00',
      );
    });

    testWidgets('the limit sheet carries one meta line and no explanation', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        await b.setLimit(label: 'food', amount: 1000);
        return b;
      }))!;
      await pump(
        tester,
        budgetProvider: budgets,
        items: [_expense(250, ExpenseCategory.food, date: now)],
      );

      await revealCategory(tester, 'Food');
      await tester.tap(
        find.byKey(const ValueKey('budget-tune-cat:food:month')),
      );
      await settleUi(tester);

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('limit-editor-spent')))
            .data,
        'Spent Rs. 250.00 · '
        '${DateFormat.yMMMd().format(DateTime(now.year, now.month))} – '
        '${DateFormat.yMMMd().format(DateTime(now.year, now.month + 1, 0))}',
      );
      expect(find.text('Applies every month.'), findsOneWidget);
      expect(
        find.textContaining('The period is the reset'),
        findsNothing,
        reason: 'the explanation belongs in Help, not above the field',
      );
      expect(find.byKey(const ValueKey('limit-editor-field')), findsOneWidget);
      expect(find.byKey(const ValueKey('limit-editor-save')), findsOneWidget);
    });

    testWidgets('no bar is drawn for a category with no limit', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pump(
        tester,
        items: [_expense(250, ExpenseCategory.food, date: DateTime.now())],
      );

      // An empty track would imply a budget of zero, which is not the same
      // thing as no budget.
      expect(
        find.byKey(const ValueKey('budget-bar-cat:food:month')),
        findsNothing,
      );
      // The absence is the button that fixes it.
      expect(find.byKey(ValueKey('budget-edit-cat:$allKey:month')), findsOne);
    });

    testWidgets('the period control changes the window the figures come from', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      await pump(
        tester,
        items: [
          _expense(400, ExpenseCategory.food, date: now),
          // Last month: inside the year window, outside this month's.
          _expense(
            700,
            ExpenseCategory.food,
            date: DateTime(now.year, now.month - 1, 15),
          ),
        ],
      );

      // Food is the subject, so the figures below are food's. The default
      // subject is "All" and this test is about one category's window.
      await revealCategory(tester, 'Food');

      final monthTotal = _foodTotal(tester, BudgetPeriod.month);
      // The savings section above has its own Day/Month/Year tabs, so the
      // budget's segment is named explicitly rather than by bare text.
      await revealPeriodControl(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('budget-period-control')),
          matching: find.text('Year'),
        ),
      );
      await settleUi(tester);
      // The range line now names a year, read through [BudgetPeriodX.window]
      // rather than recomputed here. Read before scrolling down to the row:
      // the control and its range line are one header.
      expect(find.byKey(const ValueKey('budget-range-label')), findsOne);
      await revealCategory(tester, 'Food');

      // The year window still contains today AND last month, so the reading must
      // grow. A control that does not change the figure is not a control.
      expect(
        _foodTotal(tester, BudgetPeriod.year),
        greaterThan(monthTotal),
        reason: 'the year window covers last month, this month does not',
      );
    });

    testWidgets('Day and Week measure today, Month and Year the browsed month', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final first = DateTime(now.year, now.month, 1);
      // The same Monday-start week the week window uses, containing today.
      final monday = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: now.weekday - 1));
      final firstInWeek = !first.isBefore(monday);
      // A run on the 1st itself collapses the two expenses into one day; the
      // assertions then expect both, which is correct for that date.
      final todayIsFirst = now.day == 1;

      await pump(
        tester,
        items: [
          _expense(250, ExpenseCategory.food, date: now),
          _expense(400, ExpenseCategory.food, date: first),
        ],
      );

      // The header's own total for the period on screen, parsed back to a
      // number — the figure the user reads, not the model's.
      double total() {
        final line = tester.widget<Text>(
          find.byKey(const ValueKey('budget-total-line')),
        );
        final match = RegExp(r'([\d,]+(?:\.\d+)?)').firstMatch(line.data!);
        return double.parse(match!.group(1)!.replaceAll(',', ''));
      }

      String rangeLabel() => tester
          .widget<Text>(find.byKey(const ValueKey('budget-range-label')))
          .data!;

      Future<void> pick(String label) async {
        await tester.tap(
          find.descendant(
            of: find.byKey(const ValueKey('budget-period-control')),
            matching: find.text(label),
          ),
        );
        await settleUi(tester);
      }

      // DAY. Before the anchor fix this measured the 1st: the 400, not the 250.
      await pick('Day');
      expect(rangeLabel(), 'Today');
      expect(total(), todayIsFirst ? 650.0 : 250.0);

      // WEEK: the current week — the 1st only when it falls in this week.
      await pick('Week');
      final weekEnd = monday.add(const Duration(days: 6));
      expect(
        rangeLabel(),
        '${DateFormat.MMMd().format(monday)} – ${DateFormat.MMMd().format(weekEnd)}',
      );
      expect(total(), todayIsFirst || firstInWeek ? 650.0 : 250.0);

      // MONTH: the browsed month holds both records.
      await pick('Month');
      expect(rangeLabel(), DateFormat.yMMMM().format(now));
      expect(total(), 650.0);

      // YEAR: the calendar year holds both.
      await pick('Year');
      expect(rangeLabel(), DateFormat.y().format(now));
      expect(total(), 650.0);
    });

    testWidgets('switching period re-reads the SAME category through it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final now = DateTime.now();
      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        // A limit PER PERIOD: the same subject has a different number to read
        // through each lens, and an unset week lens has no percentage at all.
        await b.setLimit(label: 'food', amount: 1000);
        await b.setLimit(label: 'food', amount: 200, period: BudgetPeriod.week);
        return b;
      }))!;
      await pump(
        tester,
        budgetProvider: budgets,
        items: [
          _expense(400, ExpenseCategory.food, date: now),
          _expense(
            700,
            ExpenseCategory.food,
            date: DateTime(now.year, now.month - 1, 15),
          ),
        ],
      );

      // Same subject, different lens: the row key changes with the period, and
      // the category does not.
      await revealCategory(tester, 'Food');
      expect(find.byKey(ValueKey('budget-tune-cat:food:month')), findsOne);
      await revealPeriodControl(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('budget-period-control')),
          matching: find.text('Week'),
        ),
      );
      await settleUi(tester);
      await revealCategory(tester, 'Food');
      expect(find.byKey(ValueKey('budget-tune-cat:food:week')), findsOne);
      expect(find.byKey(ValueKey('budget-tune-cat:food:month')), findsNothing);
    });

    testWidgets('the four period tabs are in Day, Week, Month, Year order', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await pump(tester);

      final xs = <String, double>{};
      for (final label in ['Day', 'Week', 'Month', 'Year']) {
        xs[label] = tester
            .getCenter(
              find.descendant(
                of: find.byKey(const ValueKey('budget-period-control')),
                matching: find.text(label),
              ),
            )
            .dx;
      }
      expect(xs['Day']!, lessThan(xs['Week']!));
      expect(xs['Week']!, lessThan(xs['Month']!));
      expect(xs['Month']!, lessThan(xs['Year']!));
    });

    testWidgets('trips are secondary but reachable', (tester) async {
      // A tall canvas: every category row is on the page now, so the trip
      // section sits below a long list. This test is about its ORDER, not
      // about fitting on the fold.
      usePhoneLayout(tester, const Size(412, 2400));
      await pump(tester);

      // Below the fold: the primary reading comes first.
      final subject = tester.getTopLeft(
        find.byKey(const ValueKey('budget-total-line')),
      );
      final toggle = tester.getTopLeft(
        find.byKey(const ValueKey('budget-trips-toggle')),
      );
      expect(toggle.dy, greaterThan(subject.dy));

      // Reachable: tapping it opens the section rather than doing nothing.
      expect(find.byKey(const ValueKey('budget-trips-toggle')), findsOne);
      await tester.tap(find.byKey(const ValueKey('budget-trips-toggle')));
      await settleUi(tester);
      expect(find.textContaining('Trip budgets'), findsOne);
    });

    testWidgets('trip budgets are a flat section carrying the count', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2400));
      final journeys = (await tester.runAsync(() async {
        final p = JourneyProvider();
        await p.initialize();
        await p.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: DateTime.now(),
          ),
        );
        await p.addJourney(
          Journey(
            destination: 'Chitwan',
            origin: 'Kathmandu',
            startTime: DateTime.now(),
          ),
        );
        return p;
      }))!;

      final provider = (await tester.runAsync(() async {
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
            ChangeNotifierProvider(create: (_) => BudgetProvider()),
            ChangeNotifierProvider(create: (_) => SavingsProvider()),
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(body: BudgetsScreen()),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('Trip budgets (2)'), findsOneWidget);
    });

    testWidgets('holds at 360dp and 1.3x text', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final budgets = (await tester.runAsync(() async {
        final b = BudgetProvider();
        await b.setLimit(label: 'food', amount: 1000);
        return b;
      }))!;
      await pump(
        tester,
        budgetProvider: budgets,
        items: [_expense(250, ExpenseCategory.food, date: DateTime.now())],
      );

      expect(tester.takeException(), isNull);
    });

    for (final viewport in [
      TestViewports.phonePortrait,
      TestViewports.phoneSmall,
    ]) {
      testWidgets('no overflow at $viewport', (tester) async {
        usePhoneLayout(tester, viewport);
        final budgets = (await tester.runAsync(() async {
          final b = BudgetProvider();
          await b.setLimit(label: 'food', amount: 1000);
          await b.setLimit(label: 'travel', amount: 100);
          return b;
        }))!;
        await pump(
          tester,
          budgetProvider: budgets,
          items: [
            _expense(2500, ExpenseCategory.food, date: DateTime.now()),
            _expense(900, ExpenseCategory.travel, date: DateTime.now()),
          ],
        );

        expect(tester.takeException(), isNull);
      });
    }
  });
}
