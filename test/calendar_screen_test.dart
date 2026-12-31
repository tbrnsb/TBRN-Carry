import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/schedule.dart';
import 'package:daily_companion/models/calendar_event.dart';
import 'package:daily_companion/providers/schedule_provider.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/calendar_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/date_window.dart';
import 'package:daily_companion/widgets/app_calendar.dart';
import 'package:daily_companion/widgets/app_gear.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_search.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// Pumps long enough for a post-frame measurement and any provider load.
Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<TransactionProvider> _transactions(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final provider = TransactionProvider();
    await provider.initialize();
    return provider;
  }))!;
}

Future<JourneyProvider> _journeys(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    final provider = JourneyProvider();
    await provider.initialize();
    return provider;
  }))!;
}

Widget _app({
  required TransactionProvider transactions,
  required JourneyProvider journeys,
  Widget? home,
  ScheduleProvider? schedules,
}) {
  return MultiProvider(
    providers: [
      if (schedules != null) ChangeNotifierProvider.value(value: schedules),
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: home ?? const TransactionsScreen(),
    ),
  );
}

/// A day last month, so a test can assert the picker reaches BACKWARD.
DateTime _lastMonth() {
  final now = DateTime.now();
  return DateTime(now.year, now.month - 1, 15);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  testWidgets(
    'cake marks and removes an annual birthday without a transaction',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      await tester.pumpWidget(
        _app(
          transactions: await _transactions(tester),
          journeys: await _journeys(tester),
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      final icon = find.byKey(const ValueKey('calendar-birthday'));
      final settings = tester.element(icon).read<SettingsProvider>();
      for (final enabled in [true, false]) {
        await tester.tap(icon);
        await settleUi(tester);
        await tester.tap(
          find.widgetWithText(
            FilledButton,
            enabled ? 'Mark birthday' : 'Remove birthday',
          ),
        );
        await settleUi(tester);
        expect(settings.birthdayCalendar(DateTime.now()) != null, enabled);
        expect(
          find.byKey(ValueKey('calendar-birthday-${DateTime.now().day}')),
          enabled ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('birthday, payday and debt share one date and track changes', (
    t,
  ) async {
    usePhoneLayout(t, TestViewports.phoneSmall);
    final day = DateTime(2026, 12, 20);
    final schedules = ScheduleProvider(StorageService());
    addTearDown(schedules.dispose);
    await t.runAsync(() async {
      for (final debt in [true, false]) {
        await schedules.add(
          Schedule(
            name: debt ? 'Maya' : 'Pay',
            first: day,
            end: day,
            minor: 20000,
            currency: Currency.rs,
            debt: debt,
            payday: true,
          ),
        );
      }
    });
    final ledger = await _transactions(t);
    await t.pumpWidget(
      _app(
        transactions: ledger,
        journeys: await _journeys(t),
        schedules: schedules,
        home: CalendarScreen(initialDay: day),
      ),
    );
    await settleUi(t);
    final settings = t
        .element(find.byType(CalendarScreen))
        .read<SettingsProvider>();
    await settings.setBirthday(day, CivilCalendar.ad, true);
    await settleUi(t);
    Finder symbol(String event, int date) =>
        find.byKey(ValueKey('calendar-$event-$date'));
    Rect box(int date) => t.getRect(find.byKey(CalendarScreen.dayKey(date)));
    IconData? paydayIcon() => t.widget<Icon>(symbol('payday', 20)).icon;
    expect(paydayIcon(), Icons.payments_rounded);
    await t.tap(find.byTooltip('Event icons'));
    await settleUi(t);
    await t.tap(find.byKey(const ValueKey('event-payday-Wallet')));
    await settleUi(t);
    await t.tap(find.byTooltip('Close'));
    await settleUi(t);
    expect(paydayIcon(), Icons.account_balance_wallet_rounded);
    final reloaded = SettingsProvider();
    addTearDown(reloaded.dispose);
    await reloaded.load();
    expect(reloaded.eventIcon(CalendarEvent.payday), paydayIcon());
    expect(reloaded.eventIcon(CalendarEvent.birthday), Icons.cake_rounded);
    final cell = box(20);
    final gap = box(21).left - cell.right;
    expect(gap, greaterThan(0));
    expect(box(27).top - cell.bottom, closeTo(gap, 0.01));
    for (final mode in ['month', 'week']) {
      for (final name in ['birthday', 'payday', 'debt']) {
        expect(symbol(name, 20), findsOneWidget, reason: '$mode $name');
      }
      if (mode == 'week') break;
      await t.tap(find.byKey(const ValueKey('calendar-view')));
      await settleUi(t);
    }
    await t.runAsync(
      () => schedules.change(
        schedules.pendingDebts.single,
        postpone: shiftDay(day, 1),
      ),
    );
    await settleUi(t);
    expect(symbol('debt', 20), findsNothing);
    expect(symbol('debt', 21), findsOneWidget);
    expect(symbol('payday', 20), findsOneWidget);
    await t.runAsync(
      () => schedules.pay(schedules.pendingDebts.single, ledger),
    );
    await settleUi(t);
    expect(symbol('debt', 21), findsNothing);
    expect(symbol('birthday', 20), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  group('the calendar stays reachable from the money screens', () {
    testWidgets('Transactions carries the icon, Overview a text action', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const TransactionsScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(AppCalendarButton.buttonKey), findsOneWidget);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('overview-calendar')), findsOneWidget);

      for (final screen in <Widget>[
        const JourneysScreen(),
        const ChecklistsScreen(),
        const LocationsScreen(),
      ]) {
        await tester.pumpWidget(
          _app(transactions: transactions, journeys: journeys, home: screen),
        );
        await settleUi(tester);
        expect(
          find.byKey(AppCalendarButton.buttonKey),
          findsNothing,
          reason: '$screen no longer carries a calendar icon',
        );
        expect(find.byKey(AppGearButton.buttonKey), findsOneWidget);
      }
    });

    testWidgets('the order is search, calendar, settings', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(transactions: transactions, journeys: journeys),
      );
      await settleUi(tester);

      // Read the real x positions rather than trusting the source order, so a
      // reorder cannot pass by accident.
      final search = tester.getCenter(find.byKey(AppSearchButton.buttonKey));
      final calendar = tester.getCenter(
        find.byKey(AppCalendarButton.buttonKey),
      );
      final settings = tester.getCenter(find.byKey(AppGearButton.buttonKey));

      expect(search.dx, lessThan(calendar.dx));
      expect(calendar.dx, lessThan(settings.dx));
    });

    testWidgets('it opens the calendar', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(transactions: transactions, journeys: journeys),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(AppCalendarButton.buttonKey));
      await settleUi(tester);

      expect(find.byType(CalendarScreen), findsOneWidget);
      expect(find.byKey(CalendarScreen.monthLabelKey), findsOneWidget);
    });
  });

  group('the calendar grid', () {
    testWidgets(
      'browse across a month and switch views without losing the selected date',
      (tester) async {
        usePhoneLayout(tester, const Size(390, 844));
        final transactions = await _transactions(tester);
        final journeys = await _journeys(tester);
        final last = DateTime(2026, 11, 30);
        await tester.pumpWidget(
          _app(
            transactions: transactions,
            journeys: journeys,
            home: CalendarScreen(initialDay: last),
          ),
        );
        await settleUi(tester);
        await tester.tap(find.byKey(const ValueKey('calendar-view')));
        await settleUi(tester);
        await tester.tap(find.byTooltip('Next week'));
        await settleUi(tester);
        final selected = DateFormat('EEEE, MMMM d')
            .format(DateTime(2026, 12, 7));
        expect(find.text(selected), findsOneWidget);
        for (var i = 0; i < 2; i++) {
          await tester.tap(find.byKey(const ValueKey('calendar-view')));
          await settleUi(tester);
          expect(find.text(selected), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
    testWidgets('shows the month and lays out at 360dp', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      // Derived from the clock, not a literal: a hardcoded month name passes for
      // a month and then fails at midnight on the 1st, which trains you to
      // ignore the failure.
      final month = DateFormat.yMMMM().format(DateTime.now());
      expect(find.text(month), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the journey list belongs to the month on the grid', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      // A journey that started in a DIFFERENT month. It must not appear under
      // the current month's calendar: "August 18" listed beneath an October grid
      // is not information.
      final longAgo = DateTime(DateTime.now().year, DateTime.now().month - 3);
      journeys.journeys.add(
        Journey(
          destination: 'Old trip',
          origin: 'Kathmandu',
          startTime: longAgo,
          endTime: longAgo.add(const Duration(days: 2)),
        ),
      );

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      expect(find.text('Old trip'), findsNothing);
      expect(find.text(DateFormat.yMMMMd().format(longAgo)), findsNothing);
    });

    testWidgets(
      'opening a day from Insights returns to both sides of the ledger',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final transactions = await _transactions(tester);
        final journeys = await _journeys(tester);
        final today = DateUtils.dateOnly(DateTime.now());
        await tester.runAsync(
          () => transactions.addTransaction(
            Expense(
              amount: 35,
              category: ExpenseCategory.food,
              description: 'Tea',
              date: today,
            ),
          ),
        );
        transactions.filter = TransactionFilter.income;
        await tester.pumpWidget(
          _app(transactions: transactions, journeys: journeys),
        );
        await settleUi(tester);
        await tester.tap(find.byKey(const ValueKey('transactions-insights')));
        await settleUi(tester);
        expect(find.byKey(const ValueKey('ledger-filters')), findsNothing);
        await tester.tap(find.byKey(AppCalendarButton.buttonKey));
        await settleUi(tester);
        final open = find.byKey(const ValueKey('calendar-open-selected-day'));
        await tester.ensureVisible(open);
        await settleUi(tester);
        await tester.tap(open);
        await settleUi(tester);
        expect(transactions.selectedDay, today);
        expect(transactions.filter, TransactionFilter.all);
        expect(find.byKey(const ValueKey('ledger-filters')), findsOneWidget);
        expect(transactions.filteredTransactions.single.amount, 35);
      },
    );

    testWidgets('can plan ahead without posting future transactions', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      final forward = tester.widget<IconButton>(
        find.byKey(CalendarScreen.nextMonthKey),
      );
      expect(forward.onPressed, isNotNull);
      final loaded = transactions.currentMonth;
      await tester.tap(find.byKey(CalendarScreen.nextMonthKey));
      await settleUi(tester);
      await tester.tap(find.byKey(CalendarScreen.dayKey(1)));
      await settleUi(tester);
      expect(
        tester
            .widget<AppButton>(
              find.byKey(const ValueKey('calendar-open-selected-day')),
            )
            .onPressed,
        isNull,
      );
      expect(transactions.currentMonth, loaded);
    });

    testWidgets('can page back, and the label follows', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(CalendarScreen.prevMonthKey));
      await settleUi(tester);

      final expected = DateFormat.yMMMM().format(_lastMonth());
      expect(find.text(expected), findsOneWidget);
    });

    testWidgets('today is selected on entry, with a primary ring', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      final today = DateTime.now();
      expect(
        find.text(DateFormat('EEEE, MMMM d').format(today)),
        findsOneWidget,
      );

      final cell = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(CalendarScreen.dayKey(today.day)),
              matching: find.byType(Container),
            )
            .first,
      );
      final border = (cell.decoration! as BoxDecoration).border! as Border;
      final tokens = AppTokens.of(
        tester.element(find.byKey(CalendarScreen.dayKey(today.day))),
      );
      expect(border.top.width, 2);
      expect(border.top.color, tokens.primary);
    });

    testWidgets('a month step clears the selection and disables its action', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(CalendarScreen.prevMonthKey));
      await settleUi(tester);

      expect(find.text('No day selected'), findsOneWidget);
      expect(find.textContaining('selected'), findsOneWidget);
      // The action is present but disabled while no day is held, and the
      // selected-day figures go with the selection they described.
      final open = tester.widget<AppButton>(
        find.byKey(const ValueKey('calendar-open-selected-day')),
      );
      expect(open.onPressed, isNull);
      expect(find.text('Spent that day'), findsNothing);
      expect(find.text('Nothing recorded'), findsNothing);
    });

    testWidgets('the spend dot grows with the amount', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      final now = DateTime.now();
      final light = DateTime(now.year, now.month, 1);
      final heavy = DateTime(now.year, now.month, 20);
      await tester.runAsync(() async {
        await transactions.addTransaction(
          Expense(
            amount: 50,
            category: ExpenseCategory.food,
            description: 'Tea',
            date: light,
          ),
        );
        await transactions.addTransaction(
          Expense(
            amount: 1000,
            category: ExpenseCategory.food,
            description: 'Dinner',
            date: heavy,
          ),
        );
      });

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      final lightDot = tester.getSize(
        find.byKey(ValueKey('calendar-spend-dot-${light.day}')),
      );
      final heavyDot = tester.getSize(
        find.byKey(ValueKey('calendar-spend-dot-${heavy.day}')),
      );
      expect(heavyDot.width, greaterThan(lightDot.width));
      expect(heavyDot.width, lessThanOrEqualTo(7));
      expect(lightDot.width, greaterThanOrEqualTo(3));
    });

    testWidgets('the spending tint is neutral, not primary', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      final now = DateTime.now();
      // A day in this month that is NOT today: the today cell's treatment
      // replaces the spending fill with its own, which would mask the tint
      // this test is about.
      final dayNumber = now.day == 2 ? 1 : 2;
      final day = DateTime(now.year, now.month, dayNumber);
      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 50,
            category: ExpenseCategory.food,
            description: 'Tea',
            date: day,
          ),
        ),
      );

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      final cell = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(CalendarScreen.dayKey(day.day)),
              matching: find.byType(Container),
            )
            .first,
      );
      final tokens = AppTokens.of(
        tester.element(find.byKey(CalendarScreen.dayKey(day.day))),
      );
      final fill = (cell.decoration! as BoxDecoration).color!;

      // The fill is NEUTRAL ink, not the journey hue: a spending day and a
      // journey day no longer share a colour. Only alpha carries intensity.
      expect(fill.withValues(alpha: 1), tokens.textPrimary);
      expect(fill, isNot(tokens.primary));

      // The two semantic marks keep their own pigments.
      final dot = tester.widget<Container>(
        find.byKey(ValueKey('calendar-spend-dot-${day.day}')),
      );
      expect((dot.decoration! as BoxDecoration).color, tokens.expense);
      expect(tester.takeException(), isNull);
    });

    testWidgets('holds at 360dp and 1.3x text', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      final emptyDay = find.text('Nothing recorded');
      await tester.scrollUntilVisible(
        emptyDay,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(emptyDay, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the day picker reaches the past', () {
    /// Opens "Jump to a day" from the month card, with one expense present so
    /// the month summary card is on screen at all.
    Future<void> openPicker(
      WidgetTester tester,
      TransactionProvider transactions,
      JourneyProvider journeys,
    ) async {
      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
          ),
        ),
      );

      await tester.pumpWidget(
        _app(transactions: transactions, journeys: journeys),
      );
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('month-label')));
      await settleUi(tester);
    }

    testWidgets('its range spans the whole window, so it can reach the past', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await openPicker(tester, transactions, journeys);

      final picker = tester.widget<CalendarDatePicker>(
        find.byKey(const ValueKey('day-picker-calendar')),
      );

      // Relationships, not equality against a separately captured `now`:
      // testWidgets runs on a faked clock, so two DateTime.now() calls in one
      // test are not guaranteed to agree and the assertion would be about the
      // clock rather than about the picker.
      expect(
        picker.firstDate,
        AppDateWindow.monthFloor(picker.lastDate),
        reason: 'the range must start exactly on the shared floor',
      );
      expect(picker.lastDate.day, DateTime.now().day);
      expect(picker.lastDate.isAfter(DateTime.now()), isFalse);

      // THE fix. Scoping the range to the month on screen is what made a day in
      // another month unreachable; the picker drives its own chevrons from this
      // range, so the range IS the behaviour. A one-month range cannot render a
      // chevron that moves.
      expect(
        picker.firstDate.isBefore(
          DateTime(picker.lastDate.year, picker.lastDate.month, 1),
        ),
        isTrue,
      );
    });

    testWidgets('one row of month navigation, not two', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await openPicker(tester, transactions, journeys);

      // The first version added its own chevron row above the picker and left
      // the built-in one below, so the device showed two month navigators and
      // only one of them worked.
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      expect(
        find.byKey(const ValueKey('day-picker-prev-month')),
        findsNothing,
        reason: 'the added chevron row is what created the duplicate',
      );
      expect(
        find.byKey(const ValueKey('day-picker-next-month')),
        findsNothing,
        reason: 'the added chevron row is what created the duplicate',
      );
    });

    testWidgets('it says a day HAS transactions, not HAVE', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await openPicker(tester, transactions, journeys);

      expect(find.textContaining('1 day has transactions'), findsOneWidget);
      expect(find.textContaining('1 day have transactions'), findsNothing);
    });

    testWidgets('whole month is offered once a day is selected', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
          ),
        ),
      );
      await tester.pumpWidget(
        _app(transactions: transactions, journeys: journeys),
      );
      await settleUi(tester);

      // With nothing narrowed there is nothing to escape from, so the control is
      // absent rather than inert.
      await tester.tap(find.byKey(const ValueKey('month-label')));
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('day-picker-whole-month')),
        findsNothing,
      );
      await tester.tapAt(const Offset(20, 20));
      await settleUi(tester);

      // Narrow to a day, and the way back appears.
      transactions.setSelectedDay(DateTime.now());
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('month-label')));
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('day-picker-whole-month')),
        findsOneWidget,
      );
    });
    testWidgets('picking a past day loads ITS month and narrows to it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      // A known past day, inside the window the picker offers.
      final now = DateTime.now();
      final past = DateTime(
        now.year,
        now.month,
        1,
      ).subtract(const Duration(days: 20));
      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: DateTime.now(),
          ),
        ),
      );

      await tester.pumpWidget(
        _app(transactions: transactions, journeys: journeys),
      );
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('month-label')));
      await settleUi(tester);

      // The picker can now OFFER a day outside the loaded month...
      final picker = tester.widget<CalendarDatePicker>(
        find.byKey(const ValueKey('day-picker-calendar')),
      );
      expect(picker.firstDate.isBefore(past), isTrue);

      // ...so selecting one has to load that month. It did not: the day was
      // offered, tapped, and dropped, because setSelectedDay refuses a day whose
      // month it has not read. The tap did nothing and looked broken.
      //
      // Invoked through the callback rather than by tapping the day text:
      // CalendarDatePicker lays its grid out itself, and in a widget test a tap
      // at a day's centre reliably lands on a neighbouring cell. The callback is
      // the same path a real tap takes; the hit test is the part being unreliable,
      // not the behaviour under test.
      picker.onDateChanged(past);
      await settleUi(tester);

      // SELECTING DOES NOT CLOSE. It used to: `onDateChanged` popped the sheet,
      // so one tap on a grid of thirty cells both chose a day and dismissed the
      // thing you choose it in, and a stray tap silently narrowed the month.
      expect(
        find.byKey(const ValueKey('day-picker-apply')),
        findsOneWidget,
        reason: 'the sheet closed on selection',
      );
      // The button says WHICH day it will apply, so the held value is never a
      // secret and a mis-tap is visible before it costs anything.
      expect(find.textContaining('Show'), findsOneWidget);

      // Now commit it.
      await tester.tap(find.byKey(const ValueKey('day-picker-apply')));
      await settleUi(tester);

      expect(transactions.currentMonth?.year, past.year);
      expect(transactions.currentMonth?.month, past.month);
      expect(transactions.selectedDay?.day, past.day);
    });
  });

  group('choosing a day does not LEAVE', () {
    // THE DEVICE REPORT: "clicking on a day on calendar shouldnt immediately
    // close the calendar section". It did, on both surfaces: a tap loaded the
    // month, narrowed the ledger and popped, all in one gesture. A month grid is
    // thirty targets, and one stray touch silently ended the screen you were
    // browsing. Choosing is now one act and committing is a second, named one.
    testWidgets('a tap holds the day, and the sheet stays open', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      await tester.pumpWidget(
        _app(transactions: transactions, journeys: journeys),
      );
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('month-label')));
      await settleUi(tester);

      final picker = tester.widget<CalendarDatePicker>(
        find.byKey(const ValueKey('day-picker-calendar')),
      );
      final past = DateTime.now().subtract(const Duration(days: 9));

      picker.onDateChanged(past);
      await settleUi(tester);

      // Still here.
      expect(
        find.byKey(const ValueKey('day-picker-calendar')),
        findsOneWidget,
        reason: 'the sheet closed just from choosing a day',
      );
      // It says which day it will apply, so the held value is never a secret and
      // a mis-tap is visible before it costs anything.
      final apply = tester.widget<FilledButton>(
        find.byKey(const ValueKey('day-picker-apply')),
      );
      expect(apply.onPressed, isNotNull);
      expect(find.textContaining('Show'), findsOneWidget);

      // Choosing a DIFFERENT day replaces the held one rather than stacking.
      picker.onDateChanged(past.subtract(const Duration(days: 3)));
      await settleUi(tester);
      expect(find.textContaining('Show'), findsOneWidget);

      // Committing is what closes it.
      await tester.tap(find.byKey(const ValueKey('day-picker-apply')));
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('day-picker-calendar')),
        findsNothing,
        reason: 'applying the day did not close the sheet',
      );
    });

    testWidgets('the Calendar screen holds a tapped day behind an Open button', (
      tester,
    ) async {
      // A TALL viewport so the whole month is laid out at once. A `ListView`
      // builds only what is near the viewport, and the grid is far enough down
      // that at phone height the day cells are simply not in the tree -- a test
      // that scrolled to them would be testing the scroll.
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      // The full-screen Calendar itself. On Transactions the calendar button
      // opens the day-picker SHEET, which is a different screen and is covered
      // by the test above.
      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      // TODAY is held on entry, so the summary is visible immediately and the
      // way out is already there.
      expect(
        find.byKey(const ValueKey('calendar-open-selected-day')),
        findsOneWidget,
      );
      expect(
        find.text(DateFormat('EEEE, MMMM d').format(DateTime.now())),
        findsOneWidget,
      );

      await tester.tap(find.byKey(CalendarScreen.dayKey(2)));
      await settleUi(tester);

      // Still on the calendar, with the day named and a way out that is explicit.
      expect(
        find.byKey(const ValueKey('calendar-open-selected-day')),
        findsOneWidget,
      );
      expect(
        find.text(
          DateFormat('EEEE, MMMM d')
              .format(DateTime(DateTime.now().year, DateTime.now().month, 2)),
        ),
        findsOneWidget,
      );
    });

    testWidgets('the day card header does not wrap at 412x915', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);
      final today = DateTime.now();

      await tester.runAsync(
        () => transactions.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: today,
          ),
        ),
      );

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      final open = find.byKey(const ValueKey('calendar-open-selected-day'));
      await tester.scrollUntilVisible(
        open,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);

      // "Wed, Nov 18" alone. The word that wrapped it is gone.
      final title = find.text(DateFormat('EEEE, MMMM d').format(today));
      expect(title, findsOneWidget);
      expect(find.textContaining(' selected'), findsNothing);
      expect(tester.widget<Text>(title).maxLines, 1);

      // Same line, action at the right.
      expect(
        tester.getRect(open).center.dy,
        closeTo(tester.getRect(title).center.dy, 8),
      );
      expect(
        tester.getRect(open).right,
        greaterThan(tester.getRect(title).center.dx),
      );

      // The row is the shared tinted tile, not a bare icon and a string.
      expect(find.byType(TransactionRow), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the selected day answers with its total and its rows', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      final today = DateTime.now();
      await tester.runAsync(() async {
        await transactions.addTransaction(
          Expense(
            amount: 120,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: today,
          ),
        );
        await transactions.addTransaction(
          Expense(
            amount: 60,
            category: ExpenseCategory.travel,
            description: 'Bus',
            date: today,
          ),
        );
      });

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      await tester.tap(find.byKey(CalendarScreen.dayKey(today.day)));
      await settleUi(tester);

      // The panel reads the month ALREADY PEEKED for the grid — no second
      // storage query for the same answer.
      expect(find.text('Spent that day'), findsOneWidget);
      expect(find.text('Rs. 180.00'), findsOneWidget);
      expect(find.text('Lunch'), findsOneWidget);
      expect(find.text('Bus'), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byKey(CalendarScreen.dayKey(today.day))).dy,
        lessThan(tester.getTopLeft(find.text('Lunch')).dy),
      );
      // B4: the card's rows are the shared tinted rows, not a bare icon and a
      // string with a leader. Two transactions, two rows — no third copy.
      expect(find.byType(TransactionRow), findsNWidgets(2));
      // The day is named without the word that used to wrap the header.
      expect(find.textContaining('selected'), findsNothing);
      // The commit is a text action that names where it goes.
      expect(find.text('Open transactions'), findsOneWidget);
      // Tertiary is LAPIS, and it sits at the panel's right edge (a card
      // header action), not centred under the content.
      final openIn = find.text('Open transactions');
      final tokens = AppTokens.of(tester.element(openIn));
      // AppButton.tertiary states tertiary on its label, and never primary.
      expect(tester.widget<Text>(openIn).style!.color, tokens.tertiary);
      // It is the Tertiary level — not a filled primary comping at the card's
      // right edge.
      expect(
        tester
            .widget<AppButton>(
              find.ancestor(of: openIn, matching: find.byType(AppButton)),
            )
            .level,
        AppButtonLevel.tertiary,
      );
      // The action lives in the card's HEADER, on the same line as the day,
      // and at the right edge — not in a block under it.
      final title = find.text(DateFormat('EEEE, MMMM d').format(today));
      expect(
        tester.getRect(openIn).center.dy,
        closeTo(tester.getRect(title).center.dy, 8),
        reason: 'the commit sits in the header row, not below it',
      );
      expect(
        tester.getRect(openIn).right,
        greaterThan(tester.getRect(title).center.dx),
        reason: 'the commit sits at the card\'s right edge, not in its middle',
      );
      // The tint legend and the journey legend differ in SHAPE: a filled
      // circle for spending (12×12 tight), a bar for a journey day (14×3).
      // Two 12x12 markers now: the spend DOT and the intensity TILE. They
      // differ in shape, not size, so both are present.
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.constraints ==
                  const BoxConstraints.tightFor(width: 12, height: 12),
        ),
        findsNWidgets(2),
      );
      expect(
        find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.constraints ==
                  const BoxConstraints.tightFor(width: 14, height: 3),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a journey day carries the underline bar, a plain day does '
        'not', (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      final start = DateTime.now();
      await tester.runAsync(
        () => journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: start,
            endTime: start.add(const Duration(days: 2)),
          ),
        ),
      );

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);
      final journeyDay = start.day;
      // POSITIVE: the journey day itself carries the bar — the key the day
      // cell draws it under (calendar_screen.dart, the journey mark).
      final bar = find.byKey(ValueKey('calendar-journey-bar-$journeyDay'));
      expect(bar, findsOneWidget);
      final tokens = AppTokens.of(tester.element(bar));
      expect(
        (tester.widget<Container>(bar).decoration! as BoxDecoration).color,
        tokens.primary,
        reason: 'the journey bar keeps the primary pigment',
      );
      // ...and it is the underline's SHAPE, scoped to this day's cell: a thin
      // line under the number. The legend's own journey marker is 14×3 and is
      // on screen unconditionally, so the same predicate has to live INSIDE
      // the cell to be about the day at all (the cell's bar is 14×3 too, and
      // sits under the number).
      expect(
        find.descendant(
          of: find.byKey(CalendarScreen.dayKey(journeyDay)),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Container &&
                w.constraints ==
                    const BoxConstraints.tightFor(width: 14, height: 3),
          ),
        ),
        findsOneWidget,
        reason: 'the journey mark is the bar under the day number',
      );
      // A plain day has none.
      final other = journeyDay == 1 ? 2 : 1;
      expect(find.byKey(ValueKey('calendar-journey-bar-$other')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a five-day trip marks every day and lists on day 2', (
      tester,
    ) async {
      usePhoneLayout(tester, const Size(412, 2600));
      final transactions = await _transactions(tester);
      final journeys = await _journeys(tester);

      final now = DateTime.now();
      final start = DateTime(now.year, now.month, 1, 8);
      final end = DateTime(now.year, now.month, 5, 18);
      await tester.runAsync(
        () => journeys.addJourney(
          Journey(
            destination: 'Pokhara',
            origin: 'Kathmandu',
            startTime: start,
            endTime: end,
            completed: true,
          ),
        ),
      );

      await tester.pumpWidget(
        _app(
          transactions: transactions,
          journeys: journeys,
          home: const CalendarScreen(),
        ),
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('calendar-view')), findsOneWidget);
      await settleUi(tester);

      // Every day of the range carries the journey bar; the day after does
      // not. This is the multi-day bug: only the start and end used to mark.
      for (var day = 1; day <= 5; day++) {
        expect(
          find.byKey(ValueKey('calendar-journey-bar-$day')),
          findsOneWidget,
          reason: 'day $day of the trip must be marked',
        );
      }
      expect(
        find.byKey(const ValueKey('calendar-journey-bar-6')),
        findsNothing,
      );

      // Selecting day 2 lists the trip in the day panel, not "nothing".
      await tester.tap(find.byKey(CalendarScreen.dayKey(2)));
      await settleUi(tester);
      expect(find.text('Pokhara'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the bounds are shared with the pickers', () {
    test('the calendar window is the same one the record window uses', () {
      final now = DateTime.now();
      // If these two ever disagree, a calendar can offer a month whose days no
      // picker would accept.
      expect(AppDateWindow.monthCeiling(now), DateTime(now.year, now.month, 1));
      expect(
        AppDateWindow.monthFloor(now),
        DateTime(now.year - AppDateWindow.yearsBack, now.month, 1),
      );
    });
  });
}
