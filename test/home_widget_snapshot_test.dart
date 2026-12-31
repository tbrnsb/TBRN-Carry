import 'dart:convert';

import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/models/payment_purpose.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/home_widget_snapshot.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'visual_smoke_test.dart' show initTestStorage;

typedef _Providers = ({
  TransactionProvider transactions,
  JourneyProvider journeys,
  ChecklistProvider checklists,
  SettingsProvider settings,
});

Future<_Providers> _providers() async {
  final settings = SettingsProvider();
  await settings.load();
  await settings.setThemeMode(ThemeMode.light);

  final transactions = TransactionProvider();
  await transactions.initialize();
  final journeys = JourneyProvider();
  await journeys.initialize();
  final checklists = ChecklistProvider();
  await checklists.initialize();

  return (
    transactions: transactions,
    journeys: journeys,
    checklists: checklists,
    settings: settings,
  );
}

HomeWidgetSnapshot _build(_Providers providers, DateTime now) {
  return HomeWidgetSnapshotBuilder.build(
    transactions: providers.transactions,
    journeys: providers.journeys,
    checklists: providers.checklists,
    settings: providers.settings,
    now: now,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  test('the island follows Overview without changing ledger totals', () async {
    final providers = await _providers();
    final now = DateTime.now();
    final ledger = providers.transactions;
    await ledger.addTransaction(
      Income(
        amount: 80000,
        category: 'salary',
        description: 'Salary',
        purpose: IncomePurpose.savings,
        savedMinor: 1000000,
        date: now,
      ),
    );
    await ledger.addTransaction(
      Expense(
        amount: 500,
        category: ExpenseCategory.food,
        description: 'Rice',
        date: now,
      ),
    );
    final data = _build(providers, now).toJson();
    final snapshot = HomeWidgetSnapshot.fromJson(data);
    expect(snapshot.islandLabel, 'After savings');
    expect(snapshot.islandAmount, 69500);
    expect(snapshot.monthNet, 79500);
    expect(snapshot.monthSpent + snapshot.monthNet, snapshot.monthIncome);
    final old = HomeWidgetSnapshot.fromJson(data..remove('monthSavedMinor'));
    expect(old.islandLabel, 'Monthly net');
    expect(old.islandAmount, 79500);
  });

  test('balances reconcile and the split is this month', () async {
    final providers = await _providers();
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);

    await providers.transactions.addTransaction(
      Income(
        amount: 1000,
        category: 'Salary',
        description: 'Salary',
        paymentMethod: PaymentMethod.cash,
        date: month.add(const Duration(days: 1)),
      ),
    );
    await providers.transactions.addTransaction(
      Expense(
        amount: 300,
        category: ExpenseCategory.food,
        description: 'Lunch',
        paymentMethod: PaymentMethod.online,
        date: month.add(const Duration(days: 2)),
      ),
    );
    await providers.transactions.addTransaction(
      Expense(
        amount: 50,
        category: ExpenseCategory.travel,
        description: 'Bus',
        paymentMethod: PaymentMethod.cash,
        date: month.add(const Duration(days: 3)),
      ),
    );
    // Last month: part of the running balance, not this month's split.
    await providers.transactions.addTransaction(
      Expense(
        amount: 200,
        category: ExpenseCategory.travel,
        description: 'Old bus',
        paymentMethod: PaymentMethod.cash,
        date: DateTime(now.year, now.month - 1, 20),
      ),
    );

    final snapshot = _build(providers, now);

    expect(snapshot.totalBalance, closeTo(450, 0.001));
    expect(snapshot.monthNet, closeTo(650, 0.001));
    // The Overview widget reads the two directions separately. This month:
    // 1,000 in, 350 out, so 650 left.
    expect(snapshot.monthIncome, closeTo(1000, 0.001));
    expect(snapshot.monthSpent, closeTo(350, 0.001));
    expect(snapshot.monthLabel, isNotEmpty);
    expect(snapshot.daysLeft, greaterThanOrEqualTo(0));
    expect(snapshot.monthWeeks, hasLength(4));
    // Every row in this test lands in the first week of the month.
    expect(snapshot.monthWeeks.first, closeTo(350, 0.001));
    expect(snapshot.dailyAverage, closeTo(350 / now.day, 0.001));
    // All-time split: total 450, Online -300, so Cash is the 750 left.
    expect(snapshot.cashTotal, closeTo(750, 0.001));
    expect(snapshot.onlineTotal, closeTo(-300, 0.001));
    expect(snapshot.unspecifiedTotal, 0);
    expect(snapshot.runningBalance, hasLength(30));
    // The ring answers "where did this month's money go?" — Food 300, Travel 50,
    // largest first — not an income/expense two-colour split.
    expect(snapshot.donut.first.label, 'Food');
    expect(snapshot.donut.last.label, 'Travel');
    expect(snapshot.donut.first.amount, closeTo(300, 0.001));
    expect(snapshot.donut.last.amount, closeTo(50, 0.001));

    // The Graph widget's ranked page honours the app's last filter, and its
    // day series are the same month as the totals above.
    expect(snapshot.graphFilter, TransactionFilter.all.name);
    expect(snapshot.graphRank.first.amount, closeTo(1000, 0.001));
    final food = snapshot.graphRank.firstWhere(
      (slice) => slice.label == 'Food',
    );
    expect(food.amount, closeTo(300, 0.001));
    expect(food.colour, startsWith('#'));
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    expect(snapshot.graphDailyIn, hasLength(daysInMonth));
    expect(snapshot.graphDailyOut, hasLength(daysInMonth));
    expect(snapshot.graphMonthSpent, hasLength(daysInMonth));
    expect(snapshot.graphDailyIn.fold<double>(0, (a, b) => a + b), 1000);
    expect(snapshot.graphDailyOut.fold<double>(0, (a, b) => a + b), 350);
    expect(snapshot.graphMonthSpent.fold<double>(0, (a, b) => a + b), 350);
  });

  test('the ranked graph page follows the app\'s last filter', () async {
    final providers = await _providers();
    final now = DateTime(2026, 12, 10, 12);
    await providers.transactions.addTransaction(
      Income(
        amount: 900,
        category: 'Salary',
        description: 'Salary',
        date: DateTime(2026, 12, 2, 9),
      ),
    );
    await providers.transactions.addTransaction(
      Expense(
        amount: 40,
        category: ExpenseCategory.food,
        description: 'Lunch',
        date: DateTime(2026, 12, 3, 9),
      ),
    );

    providers.transactions.filter = TransactionFilter.income;
    final income = _build(providers, now);
    expect(income.graphFilter, 'income');
    expect(
      income.graphRank.map((slice) => slice.label),
      isNot(contains('Food')),
    );
    expect(income.graphRank.first.amount, closeTo(900, 0.001));

    providers.transactions.filter = TransactionFilter.expenses;
    final expenses = _build(providers, now);
    expect(expenses.graphFilter, 'expenses');
    expect(expenses.graphRank.first.label, 'Food');
    expect(expenses.graphRank.first.amount, closeTo(40, 0.001));

    // The day series stays the whole ledger whichever page is ranked: in/out
    // and balance are not the rank page's filter.
    expect(expenses.graphDailyIn.fold<double>(0, (a, b) => a + b), 900);
    expect(expenses.graphDailyOut.fold<double>(0, (a, b) => a + b), 40);
  });

  test(
    'seven nudge days run oldest to today, income or expense counts',
    () async {
      final providers = await _providers();
      final now = DateTime(2026, 12, 7, 12);
      Future<void> log(Transaction row) =>
          providers.transactions.addTransaction(row);

      // Five days ago (Dec 2): expense. Two days ago (Dec 5): income only.
      // Today (Dec 7): expense. Dec 1, 3, 4 and 6 stay quiet.
      await log(
        Expense(
          amount: 12,
          category: ExpenseCategory.food,
          description: 'Tea',
          date: DateTime(2026, 12, 2, 9),
        ),
      );
      await log(
        Income(
          amount: 500,
          category: 'Salary',
          description: 'Gift',
          date: DateTime(2026, 12, 5, 15),
        ),
      );
      await log(
        Expense(
          amount: 8,
          category: ExpenseCategory.travel,
          description: 'Bus',
          date: DateTime(2026, 12, 7, 8),
        ),
      );
      // Outside the window, so it must not light a bar.
      await log(
        Expense(
          amount: 99,
          category: ExpenseCategory.other,
          description: 'Old',
          date: DateTime(2026, 11, 30, 11),
        ),
      );

      final snapshot = _build(providers, now);

      expect(snapshot.nudgeActivity, hasLength(7));
      expect(snapshot.nudgeActivity, [0, 1, 0, 0, 1, 0, 1]);
    },
  );

  test('the nudge activity is tolerant when a snapshot predates it', () async {
    final providers = await _providers();
    final json = _build(providers, DateTime.now()).toJson()
      ..remove('nudgeActivity');

    final roundTrip = HomeWidgetSnapshot.fromJson(json);

    expect(roundTrip.nudgeActivity, hasLength(7));
    expect(roundTrip.nudgeActivity, everyElement(0));
  });

  test(
    'the Overview fields are tolerant when a snapshot predates them',
    () async {
      final providers = await _providers();
      final json = _build(providers, DateTime.now()).toJson()
        ..remove('monthLabel')
        ..remove('monthSpent')
        ..remove('monthIncome')
        ..remove('daysLeft')
        ..remove('monthWeeks')
        ..remove('dailyAverage')
        ..remove('graphRank')
        ..remove('graphDailyIn')
        ..remove('graphDailyOut')
        ..remove('graphMonthSpent')
        ..remove('graphFilter')
        ..remove('nudgeWeekSpent');
      (json['theme'] as Map<String, dynamic>)
        ..remove('secondary')
        ..remove('line')
        ..remove('money')
        ..remove('surface2')
        ..remove('radius');

      final roundTrip = HomeWidgetSnapshot.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
      );

      expect(roundTrip.monthLabel, '');
      expect(roundTrip.monthSpent, 0);
      expect(roundTrip.monthIncome, 0);
      expect(roundTrip.daysLeft, 0);
      expect(roundTrip.monthWeeks, hasLength(4));
      expect(roundTrip.monthWeeks, everyElement(0));
      expect(roundTrip.dailyAverage, 0);
      expect(roundTrip.theme.secondary, '');
      expect(roundTrip.theme.line, '');
      expect(roundTrip.theme.money, '');

      // And the Graph fields are just as tolerant: an old snapshot draws no
      // bars rather than throwing in the renderer.
      expect(roundTrip.theme.surface2, '');
      expect(roundTrip.graphFilter, 'all');
      expect(roundTrip.graphRank, isEmpty);
      expect(roundTrip.graphDailyIn, isEmpty);
      expect(roundTrip.graphDailyOut, isEmpty);
      expect(roundTrip.graphMonthSpent, isEmpty);
      expect(roundTrip.graphRankSmallPath, isNull);
      expect(roundTrip.graphHeatmapLargePath, isNull);
      expect(roundTrip.nudgeStripLargePath, isNull);
      expect(roundTrip.nudgeWeekSpent, 0);
      expect(roundTrip.theme.radius, 22);
    },
  );

  test('an old snapshot reads the symbol as a prefix', () async {
    final providers = await _providers();
    final json = _build(providers, DateTime.now()).toJson()
      ..remove('currencySymbolAfter');

    final roundTrip = HomeWidgetSnapshot.fromJson(json);

    expect(roundTrip.currencySymbolAfter, isFalse);
  });

  test('the symbol placement follows the currency', () async {
    final providers = await _providers();

    final rupees = _build(providers, DateTime.now());
    expect(rupees.currencySymbol, 'Rs. ');
    expect(rupees.currencySymbolAfter, isFalse);

    await providers.settings.setCurrency(Currency.usd);
    final dollars = _build(providers, DateTime.now());
    expect(dollars.currencySymbol, '\$');
    expect(dollars.currencySymbolAfter, isTrue);
  });

  test('only live rows reach the snapshot', () async {
    final providers = await _providers();
    final now = DateTime.now();
    final deleted = Expense(
      amount: 99,
      category: ExpenseCategory.food,
      description: 'Deleted',
      date: DateTime(now.year, now.month, 4),
    );
    await providers.transactions.addTransaction(deleted);
    await providers.transactions.addTransaction(
      Expense(
        amount: 10,
        category: ExpenseCategory.food,
        description: 'Live',
        date: DateTime(now.year, now.month, 5),
      ),
    );
    await providers.transactions.deleteTransaction(deleted.id);

    final snapshot = _build(providers, now);

    expect(snapshot.transactions.map((t) => t.description), ['Live']);
    expect(snapshot.totalBalance, closeTo(-10, 0.001));
  });

  test('the last five are newest first', () async {
    final providers = await _providers();
    final now = DateTime.now();
    for (var i = 1; i <= 6; i++) {
      await providers.transactions.addTransaction(
        Expense(
          amount: i.toDouble(),
          category: ExpenseCategory.food,
          description: 'Row $i',
          date: DateTime(now.year, now.month, i),
        ),
      );
    }

    final snapshot = _build(providers, now);

    expect(snapshot.transactions, hasLength(5));
    expect(snapshot.transactions.map((t) => t.description), [
      'Row 6',
      'Row 5',
      'Row 4',
      'Row 3',
      'Row 2',
    ]);
  });

  test(
    'a private commute never writes endpoints to the widget journey',
    () async {
      final providers = await _providers();
      final now = DateTime.now();
      await providers.settings.setHideWidgetAmounts(true);
      final trip = await providers.journeys.startJourney(
        destination: 'Private Office',
        origin: 'Private Home',
        items: const [],
        checklists: providers.checklists,
        plannedStart: now,
      );
      await providers.journeys.updateJourney(
        trip.copyWith(
          commute: const CommuteJourney(
            routeId: 'private',
            mode: CommuteRecordingMode.full,
          ),
        ),
      );
      final card = _build(providers, now).journey!;
      expect(card.title, 'Commute');
      expect(card.origin, isEmpty);
      expect(card.destination, 'Commute');
      expect(card.nextStop, isNull);
    },
  );

  test('only the active journey and its first five checklist items', () async {
    final providers = await _providers();
    final now = DateTime.now();
    final journey = await providers.journeys.startJourney(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      items: const ['Boots', 'Jacket', 'Map', 'Water', 'Hat', 'Socks'],
      checklists: providers.checklists,
      plannedStart: now,
    );
    await providers.transactions.addTransaction(
      Expense(
        amount: 120,
        category: ExpenseCategory.travel,
        description: 'Taxi',
        date: now,
        journeyId: journey.id,
      ),
    );

    // The card reads `Pack 2/6` from the same provider query; the widget's
    // snapshot has to carry the same packed/total or the two disagree.
    final list = providers.checklists
        .getChecklistsForJourney(journey.id)
        .single;
    for (final item in list.items.take(2)) {
      await providers.checklists.toggleItem(item.id);
    }

    final snapshot = _build(providers, now);

    expect(snapshot.journey?.id, journey.id);
    expect(snapshot.journey?.origin, 'Kathmandu');
    expect(snapshot.journey?.destination, 'Pokhara');
    expect(snapshot.journey?.stopCount, greaterThanOrEqualTo(2));
    expect(snapshot.journey?.spend, closeTo(120, 0.001));
    expect(snapshot.journey?.total, 6);
    expect(snapshot.journey?.packed, 2);
    expect(snapshot.checklist, hasLength(5));
    expect(snapshot.checklist.first.name, 'Boots');

    // A planned end is a statement about the future, not an end. Sending it as
    // endDate made the Kotlin widget subtract a future instant and print 0m.
    expect(
      snapshot.journey?.endDate,
      isNull,
      reason: 'an active trip has no actual end yet; the widget must use now',
    );
  });

  test('a journey snapshot without an origin still reads', () async {
    final providers = await _providers();
    final now = DateTime.now();
    await providers.journeys.startJourney(
      destination: 'Pokhara',
      origin: 'Kathmandu',
      items: const ['Boots'],
      checklists: providers.checklists,
      plannedStart: now,
    );
    final json = _build(providers, now).toJson();
    final journey = Map<String, dynamic>.from(json['journey'] as Map)
      ..remove('origin');
    json['journey'] = journey;

    final roundTrip = HomeWidgetSnapshot.fromJson(json);

    expect(roundTrip.journey?.origin, '');
    expect(roundTrip.journey?.destination, 'Pokhara');
  });

  test(
    'a future-dated newest row gets good-mood copy, not a negative day count',
    () async {
      final providers = await _providers();
      final now = DateTime.now();
      await providers.transactions.addTransaction(
        Expense(
          amount: 10,
          category: ExpenseCategory.other,
          description: 'Dated tomorrow',
          date: now.add(const Duration(days: 1)),
        ),
      );

      final snapshot = _build(providers, now);

      expect(snapshot.nudgeMood, NudgeMood.good.name);
      expect(snapshot.nudgeTitle, isNot(contains('-1')));
      expect(snapshot.nudgeBody, contains('Dated tomorrow'));
    },
  );

  test('mood, voice and last entry reach the snapshot', () async {
    final providers = await _providers();
    final now = DateTime(2026, 12, 8, 12);
    await providers.transactions.addTransaction(
      Expense(
        amount: 8,
        category: ExpenseCategory.food,
        description: 'Momo and fruit',
        date: DateTime(2026, 12, 1, 9),
      ),
    );

    final snapshot = _build(providers, now);

    expect(snapshot.nudgeMood, NudgeMood.sleep.name);
    expect(snapshot.nudgeVoice, NudgeVoice.sassy.name);
    expect(snapshot.nudgeLast, contains('Momo and fruit'));
    expect(snapshot.nudgeAccent, startsWith('#'));
    expect(snapshot.nudgeOff, isFalse);
  });

  test('Off keeps the widget and shows the sleep state', () async {
    final providers = await _providers();
    await providers.settings.setNudgeVoice(NudgeVoice.off);

    final snapshot = _build(providers, DateTime.now());

    expect(snapshot.nudgeOff, isTrue);
    expect(snapshot.nudgeVoice, NudgeVoice.off.name);
    expect(snapshot.nudgeMood, NudgeMood.sleep.name);
    expect(snapshot.nudgeTitle, 'Nudges off');
  });

  test('the empty state is empty, not invented', () async {
    final providers = await _providers();
    final now = DateTime.now();

    final snapshot = _build(providers, now);

    expect(snapshot.totalBalance, 0);
    expect(snapshot.monthNet, 0);
    expect(snapshot.monthSpent, 0);
    expect(snapshot.monthIncome, 0);
    expect(snapshot.monthWeeks, hasLength(4));
    expect(snapshot.monthWeeks, everyElement(0));
    expect(snapshot.dailyAverage, 0);
    expect(snapshot.transactions, isEmpty);
    expect(snapshot.journey, isNull);
    expect(snapshot.checklist, isEmpty);
    expect(snapshot.runningBalance, hasLength(30));
  });

  test('the month is split into four weekly spending bars', () async {
    final providers = await _providers();
    final now = DateTime(2026, 12, 20, 12);
    Future<void> log(ExpenseCategory category, double amount, int day) =>
        providers.transactions.addTransaction(
          Expense(
            amount: amount,
            category: category,
            description: 'Row $day',
            date: DateTime(2026, 12, day, 10),
          ),
        );

    await log(ExpenseCategory.food, 10, 2); // week 1
    await log(ExpenseCategory.food, 20, 8); // week 2
    await log(ExpenseCategory.travel, 30, 15); // week 3
    await log(ExpenseCategory.travel, 40, 22); // week 4
    await log(ExpenseCategory.other, 50, 31); // folds into week 4

    final snapshot = _build(providers, now);

    expect(snapshot.monthWeeks, [10, 20, 30, 90]);
    expect(snapshot.monthSpent, closeTo(150, 0.001));
    expect(snapshot.dailyAverage, closeTo(150 / 20, 0.001));
    // The 20th of a 31-day month leaves 11 whole days.
    expect(snapshot.daysLeft, 11);
  });

  test('the privacy flag reaches the snapshot', () async {
    final providers = await _providers();
    await providers.settings.setHideWidgetAmounts(true);

    final snapshot = _build(providers, DateTime.now());

    expect(snapshot.hideAmounts, isTrue);
    expect(snapshot.toJson()['hideAmounts'], isTrue);
  });

  test(
    'the widget theme follows the platform brightness in System mode',
    () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      final providers = await _providers();
      await providers.settings.setThemeMode(ThemeMode.system);
      addTearDown(binding.platformDispatcher.clearPlatformBrightnessTestValue);

      binding.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      final dark = _build(providers, DateTime.now());
      binding.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      final light = _build(providers, DateTime.now());

      final palette = providers.settings.palette;
      final darkScheme = AppTheme.forVariant(
        palette,
        ThemeVariant.dark,
      ).colorScheme;
      final lightScheme = AppTheme.forVariant(
        palette,
        ThemeVariant.light,
      ).colorScheme;

      expect(
        dark.theme.background,
        homeWidgetHex(darkScheme.surfaceContainerHigh),
      );
      expect(
        light.theme.background,
        homeWidgetHex(lightScheme.surfaceContainerLowest),
      );
      expect(dark.theme.foreground, homeWidgetHex(darkScheme.onSurface));
      expect(light.theme.foreground, homeWidgetHex(lightScheme.onSurface));
      expect(dark.theme.background, isNot(light.theme.background));
      expect(dark.theme.foreground, isNot(light.theme.foreground));
    },
  );

  test('the serif flag matches the palette family', () async {
    final providers = await _providers();
    final now = DateTime.now();

    await providers.settings.setPalette(AppPalette.solitude);
    expect(_build(providers, now).theme.serif, isTrue);

    await providers.settings.setPalette(AppPalette.catppuccin);
    expect(_build(providers, now).theme.serif, isTrue);

    await providers.settings.setPalette(AppPalette.gruvbox);
    expect(_build(providers, now).theme.serif, isFalse);

    await providers.settings.setPalette(AppPalette.dot);
    expect(_build(providers, now).theme.serif, isFalse);
  });

  test('the theme radius matches the palette family', () async {
    final providers = await _providers();
    final now = DateTime.now();

    await providers.settings.setPalette(AppPalette.dot);
    expect(_build(providers, now).theme.radius, 32);

    await providers.settings.setPalette(AppPalette.gruvbox);
    expect(_build(providers, now).theme.radius, 18);

    for (final palette in [
      AppPalette.solitude,
      AppPalette.catppuccin,
      AppPalette.generic,
      AppPalette.nord,
      AppPalette.tokyonight,
      AppPalette.everforest,
      AppPalette.rosepine,
    ]) {
      await providers.settings.setPalette(palette);
      expect(
        _build(providers, now).theme.radius,
        22,
        reason: '${palette.name} uses the standard radius',
      );
    }
  });

  test('the Nudge week spend starts Monday at midnight', () async {
    final providers = await _providers();
    // Thursday 10 Dec 2026; that week starts Monday 7 December.
    final now = DateTime(2026, 12, 10, 12);
    Future<void> log(Transaction row) =>
        providers.transactions.addTransaction(row);

    await log(
      Expense(
        amount: 11,
        category: ExpenseCategory.food,
        description: 'Sunday',
        date: DateTime(2026, 12, 6, 23, 59),
      ),
    );
    await log(
      Expense(
        amount: 22,
        category: ExpenseCategory.food,
        description: 'Monday',
        date: DateTime(2026, 12, 7, 0, 1),
      ),
    );
    await log(
      Expense(
        amount: 33,
        category: ExpenseCategory.travel,
        description: 'Thursday',
        date: DateTime(2026, 12, 10, 9),
      ),
    );
    await log(
      Income(
        amount: 500,
        category: 'Salary',
        description: 'Income is not spend',
        date: DateTime(2026, 12, 9, 9),
      ),
    );

    final snapshot = _build(providers, now);

    expect(snapshot.nudgeWeekSpent, closeTo(55, 0.001));
  });

  test('the graph pages carry a spoken summary, masked when private', () async {
    final providers = await _providers();
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);

    await providers.transactions.addTransaction(
      Income(
        amount: 1000,
        category: 'Salary',
        description: 'Salary',
        date: month.add(const Duration(days: 1)),
      ),
    );
    await providers.transactions.addTransaction(
      Expense(
        amount: 300,
        category: ExpenseCategory.food,
        description: 'Lunch',
        date: month.add(const Duration(days: 2)),
      ),
    );
    await providers.transactions.addTransaction(
      Expense(
        amount: 50,
        category: ExpenseCategory.travel,
        description: 'Bus',
        date: month.add(const Duration(days: 3)),
      ),
    );

    final spoken = _build(providers, now);
    expect(spoken.graphDescriptions, hasLength(4));
    expect(spoken.graphDescriptions[0], contains('Where did it go?'));
    expect(spoken.graphDescriptions[0], contains('Food'));
    expect(spoken.graphDescriptions[0], contains('Travel'));
    expect(spoken.graphDescriptions[1], contains('in'));
    expect(spoken.graphDescriptions[1], contains('out'));
    expect(spoken.graphDescriptions[2], contains('balance'));
    expect(spoken.graphDescriptions[3], contains('heaviest'));

    await providers.settings.setHideWidgetAmounts(true);
    final private = _build(providers, now);
    for (final line in private.graphDescriptions) {
      expect(line, contains('hidden'));
      expect(line, isNot(contains('Rs.')));
    }
  });

  test('the JSON contract is stable and round-trips', () async {
    final providers = await _providers();
    final now = DateTime.now();
    await providers.transactions.addTransaction(
      Income(amount: 50, category: 'Salary', description: 'Gift', date: now),
    );

    final snapshot = _build(providers, now);
    final json = snapshot.toJson();

    expect(json['version'], 7);
    expect(
      json.keys,
      containsAll([
        'version',
        'updatedAt',
        'hideAmounts',
        'totalBalance',
        'monthNet',
        'monthLabel',
        'monthSpent',
        'monthIncome',
        'daysLeft',
        'monthWeeks',
        'dailyAverage',
        'cashTotal',
        'onlineTotal',
        'unspecifiedTotal',
        'transactions',
        'donut',
        'runningBalance',
        'nudgeActivity',
        'graphRank',
        'graphDailyIn',
        'graphDailyOut',
        'graphMonthSpent',
        'graphFilter',
        'journey',
        'checklist',
        'theme',
        'currencySymbol',
        'currencySymbolAfter',
        'numberStyle',
        'donutPath',
        'sparklinePath',
        'nudgeGraphPath',
        'nudgeCoinPath',
        'nudgeStripLargePath',
        'nudgeWeekSpent',
        'graphRankSmallPath',
        'graphDailySmallPath',
        'graphBalanceSmallPath',
        'graphHeatmapSmallPath',
        'graphRankLargePath',
        'graphDailyLargePath',
        'graphBalanceLargePath',
        'graphHeatmapLargePath',
        'contentHash',
        'nudgeMood',
        'nudgeAccent',
        'nudgeLast',
        'nudgeVoice',
        'nudgeOff',
      ]),
    );

    final roundTrip = HomeWidgetSnapshot.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, dynamic>,
    );
    expect(roundTrip.toJson(), json);
  });
}
