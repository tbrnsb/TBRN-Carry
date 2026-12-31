import 'package:daily_companion/models/island.dart';
import 'package:clock/clock.dart';
import 'package:daily_companion/services/festival_updates.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/active_journey_card.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/screens/overview/fieldbook_cover.dart';
import 'package:daily_companion/screens/calendar_screen.dart';
import 'package:daily_companion/widgets/app_gear.dart';
import 'package:daily_companion/widgets/app_search.dart';
import 'package:daily_companion/widgets/leader_row.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import 'transactions_hidden_save_test.dart' show useTallPhone;
import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The Overview tab is the home screen: three blocks — the trip, the month,
/// the last three records — with the + FAB as the one add action.
void main() {
  setUpAll(() async {
    // Tests default to the Ahem test font, where every glyph is a full em
    // wide. Load the app's actual face for this file so button and row
    // geometry is the geometry a user sees.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<({TransactionProvider money, JourneyProvider trips})> seed(
    WidgetTester tester, {
    bool withData = true,
  }) async {
    final result = await tester.runAsync(() async {
      final money = TransactionProvider();
      await money.initialize();
      final trips = JourneyProvider();
      await trips.initialize();
      final checklists = ChecklistProvider();
      await checklists.initialize();
      final places = LocationProvider();
      await places.initialize();
      final settings = SettingsProvider();
      await settings.load();

      if (withData) {
        final now = DateTime.now();
        final journey = await trips.startJourney(
          origin: 'Kathmandu',
          destination: 'Pokhara',
          items: const ['Boots', 'Jacket'],
          checklists: checklists,
          plannedStart: now,
        );
        await money.addTransaction(
          Expense(
            amount: 1250.50,
            category: ExpenseCategory.food,
            description: 'Lakeside dinner',
            date: now,
            journeyId: journey.id,
          ),
        );
        await StorageService().addLocation(
          Location(
            name: 'Home',
            latitude: 27.7,
            longitude: 85.3,
            description: '',
          ),
        );
        await places.initialize();
      }

      return (
        money: money,
        trips: trips,
        checklists: checklists,
        places: places,
        settings: settings,
      );
    });
    return (money: result!.money, trips: result.trips);
  }

  Future<void> pumpOverview(
    WidgetTester tester, {
    required TransactionProvider money,
    required JourneyProvider trips,
    FestivalUpdates? festivals,
  }) async {
    final ready = await tester.runAsync(() async {
      final checklists = ChecklistProvider();
      await checklists.initialize();
      final places = LocationProvider();
      await places.initialize();
      final settings = SettingsProvider();
      await settings.load();
      return (checklists: checklists, places: places, settings: settings);
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(value: money),
          ChangeNotifierProvider<JourneyProvider>.value(value: trips),
          ChangeNotifierProvider<ChecklistProvider>.value(
            value: ready!.checklists,
          ),
          ChangeNotifierProvider<LocationProvider>.value(value: ready.places),
          ChangeNotifierProvider<SettingsProvider>.value(value: ready.settings),
          ChangeNotifierProvider.value(
            value: festivals ?? ready.settings.festivals,
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.darkFor(AppPalette.solitude),
          home: OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
        ),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Finder amountWith(double value) => find.byWidgetPredicate(
    (widget) => widget is AmountText && (widget.value - value).abs() < 0.001,
  );

  Finder primaryButtons() => find.byWidgetPredicate(
    (widget) => widget is AppButton && widget.level == AppButtonLevel.primary,
  );

  /// The month card's label is the current month's name, not "This month".
  String monthName() => DateFormat.yMMMM().format(DateTime.now());

  testWidgets(
    'An island can start while Overview is open and be replaced for today',
    (tester) async {
      useTallPhone(tester);
      final data = await seed(tester, withData: false);
      final settings = SettingsProvider();
      final file = DesignFile.parse(
        '''{"version":1,"name":"Race day","metadata":{"schedule":{"start":"2026-12-25","from":"12:00","to":"13:00"}},"scenes":[{"sky":"#FFFACC","shapes":[["circle","#FECF00",180,55,20]]}]}''',
      );
      await settings.saveIsland(
        IslandSchedule(
          file,
          file.timing!.start,
          CivilCalendar.ad,
          'file',
          true,
        ),
      );
      var date = DateTime(2026, 12, 25, 11, 59, 58);
      await withClock(Clock(() => date), () async {
        await pumpOverview(tester, money: data.money, trips: data.trips);
        expect(find.text('Race day'), findsNothing);
        date = DateTime(2026, 12, 25, 12);
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Race day'), findsOneWidget);
        await tester.tap(find.byTooltip('Choose today’s island'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Christmas').last);
        await tester.pumpAndSettle();
        expect(find.text('Christmas'), findsOneWidget);
        expect(find.text('Race day'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets(
    'a published date switches the visible Overview without restarting',
    (tester) async {
      useTallPhone(tester);
      final data = await seed(tester, withData: false);
      final date = CivilCalendar.bs.date(2084, 6, 18);
      final iso = date.toIso8601String().substring(0, 10);
      final updates = FestivalUpdates(
        (uri) async => uri.host == 'trisambat.com'
            ? '{"bsYear":2084,"verified":true,"events":[{"verified":true,"id":"vijaya-dashami","ad":"$iso","bs":{"year":2084,"month":6,"day":18}}]}'
            : 'BEGIN:VCALENDAR\nX-WR-CALNAME:Holidays in Nepal\nEND:VCALENDAR',
      )..load(await SharedPreferences.getInstance());
      await withClock(Clock.fixed(date), () async {
        await pumpOverview(
          tester,
          money: data.money,
          trips: data.trips,
          festivals: updates,
        );
        expect(find.text('Dashain'), findsNothing);
        await updates.refresh();
        await tester.pump();
        expect(find.text('Dashain'), findsOneWidget);
        expect(find.text('Dates from trisambat.com'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets('no trip: monthly totals lead the agenda and trip shortcut', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    await pumpOverview(tester, money: data.money, trips: data.trips);

    expect(find.text('Overview'), findsOneWidget);

    // The date and monthly net lead the agenda.
    final monthTop = tester.getRect(find.text(monthName())).top;
    final start = find.byKey(const ValueKey('start-journey'));
    final startTop = tester.getRect(start).top;
    expect(startTop, greaterThan(monthTop));
    expect(find.text('Recent'), findsNothing);
    expect(find.byKey(const ValueKey('see-all')), findsNothing);
    expect(find.text('Add entry'), findsOneWidget);

    expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
    expect(primaryButtons(), findsNothing);
    expect(find.text('Add expense'), findsNothing);
    expect(find.byKey(const ValueKey('overview-add')), findsOneWidget);

    // No journey card furniture, no explanatory line telling the user what
    // an empty slot is for.
    expect(find.text('No trip running'), findsNothing);
    expect(find.textContaining('This is where'), findsNothing);
    expect(find.byKey(const ValueKey('open-journey')), findsNothing);

    // The FAB remains the add action.
    expect(find.byKey(const ValueKey('overview-add')), findsOneWidget);
    // No quick-action row, and no leaders on the dashboard.
    expect(find.text('Expense'), findsNothing);
    expect(find.byType(LeaderRow), findsNothing);
    expect(find.text('Per day'), findsNothing);

    // Empty money states itself once; the + FAB is the add action.
    expect(find.text('No transactions yet'), findsNothing);
    expect(find.text('Add transaction'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the month card states Remaining, Spent and Income', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    final now = DateTime.now();
    await tester.runAsync(() async {
      await data.money.addTransaction(
        Income(
          amount: 5000,
          category: 'salary',
          description: 'Salary',
          date: now,
        ),
      );
      await data.money.addTransaction(
        Expense(
          amount: 1250.50,
          category: ExpenseCategory.food,
          description: 'Lunch',
          date: now,
        ),
      );
    });
    await pumpOverview(tester, money: data.money, trips: data.trips);

    // The date badge includes the reporting year.
    final title = tester.widget<Text>(find.text(monthName()));
    expect(title.style?.fontSize, 12);
    expect(title.style?.fontVariations, isNotEmpty);

    // "Remaining" is a balance, not a direction: it keeps the plain ink and
    // the mock's Display figure, 40/700.
    final net = tester.widget<AmountText>(amountWith(3749.5));
    expect(net.tone, AmountTone.primary);
    final netText = tester.widget<Text>(
      find.descendant(of: amountWith(3749.5), matching: find.byType(Text)),
    );
    expect(netText.style?.fontSize, 36);
    expect(netText.style?.fontWeight, FontWeight.w700);

    // The two directions are labels above 17/600 values on their own hairline.
    // The board assigns role colours: Spent is the accent, Income is green.
    final ink = FieldbookCover.footerInk(
      tester.element(find.byType(FieldbookCover)),
    );
    expect(find.text('This month’s net'), findsOneWidget);
    // "Left" stands alone. The owner asked for the formula caption to go:
    // the label is a balance, and the word says so without a second line.
    expect(find.byKey(const ValueKey('overview-left-caption')), findsNothing);
    expect(find.textContaining('Income −'), findsNothing);
    for (final label in ['Spent', 'Income']) {
      final style = tester.widget<Text>(find.text(label)).style;
      expect(style?.fontSize, 13, reason: '$label label size');
      expect(style?.fontWeight, FontWeight.w600, reason: '$label label weight');
      expect(style?.color, ink, reason: '$label label ink');
    }
    final spent = tester.widget<AmountText>(
      find.descendant(
        of: find.byKey(const ValueKey('overview-month-spent')),
        matching: find.byType(AmountText),
      ),
    );
    final income = tester.widget<AmountText>(
      find.descendant(
        of: find.byKey(const ValueKey('overview-month-income')),
        matching: find.byType(AmountText),
      ),
    );
    expect(spent.value, 1250.5);
    expect(spent.tone, AmountTone.primary);
    expect(spent.color, ink);
    expect(income.value, 5000);
    expect(income.tone, AmountTone.primary);
    expect(income.color, ink);
    final spentText = tester.widget<Text>(
      find
          .descendant(
            of: find.byKey(const ValueKey('overview-month-spent')),
            matching: find.byType(Text),
          )
          .last,
    );
    expect(spentText.style?.fontSize, 17);
    expect(spentText.style?.fontWeight, FontWeight.w600);

    // Two EQUAL direction columns under their own hairline rules.
    final spentRect = tester.getRect(
      find.byKey(const ValueKey('overview-month-spent')),
    );
    final incomeRect = tester.getRect(
      find.byKey(const ValueKey('overview-month-income')),
    );
    expect((spentRect.width - incomeRect.width).abs(), lessThan(0.5));
    expect(find.byKey(const ValueKey('overview-month-bars')), findsNothing);

    expect(tester.takeException(), isNull);
  });

  testWidgets('calendar opens from the header without a week strip', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    await pumpOverview(tester, money: data.money, trips: data.trips);
    expect(find.byKey(const ValueKey('overview-day-0')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('overview-calendar')));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarScreen), findsOneWidget);
  });

  testWidgets(
    'month cover keeps calendar reachable and signed totals distinct',
    (tester) async {
      useTallPhone(tester);
      final data = await seed(tester, withData: false);
      await pumpOverview(tester, money: data.money, trips: data.trips);
      expect(find.byType(FieldbookCover), findsOneWidget);
      expect(find.byTooltip('Calendar'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('overview-calendar'))).width,
        greaterThanOrEqualTo(48),
      );
      expect(find.byIcon(Icons.north_east_rounded), findsOneWidget);
      expect(find.byIcon(Icons.south_west_rounded), findsOneWidget);
      final start = find.byKey(const ValueKey('start-journey'));
      expect(tester.getSize(start).height, greaterThanOrEqualTo(48));
      expect(
        tester.getRect(start).right,
        lessThan(
          tester.getRect(find.byKey(const ValueKey('overview-add'))).left,
        ),
      );

      // An empty ledger has no recent rows to expand.
      expect(find.text('See all'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('no sparkline, even with three spending days', (tester) async {
    useTallPhone(tester);
    final now = DateTime.now();
    if (now.day < 3) return;
    final data = await seed(tester, withData: false);
    await tester.runAsync(() async {
      for (var day = 1; day <= 3; day++) {
        await data.money.addTransaction(
          Expense(
            amount: 100.0 * day,
            category: ExpenseCategory.food,
            description: 'Day $day',
            date: DateTime(now.year, now.month, day, 12),
          ),
        );
      }
    });
    await pumpOverview(tester, money: data.money, trips: data.trips);

    // The approved card is a figure and two columns; the month-shape bars were
    // dropped, so even a month with plenty of spending days draws none.
    expect(find.byKey(const ValueKey('overview-month-bars')), findsNothing);
    expect(find.text('Spent'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a negative month still prints its minus', (tester) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    await tester.runAsync(
      () => data.money.addTransaction(
        Expense(
          amount: 500,
          category: ExpenseCategory.food,
          description: 'Out only',
          date: DateTime.now(),
        ),
      ),
    );
    await pumpOverview(tester, money: data.money, trips: data.trips);

    // "Remaining" is a balance: it keeps the plain ink, and the minus sign says
    // the month is behind without a second semantic colour.
    final net = tester.widget<AmountText>(amountWith(-500));
    expect(net.tone, AmountTone.primary);
    expect(
      find.descendant(of: amountWith(-500), matching: find.text('-Rs. 500.00')),
      findsOneWidget,
    );

    final income = tester.widget<AmountText>(
      find.descendant(
        of: find.byKey(const ValueKey('overview-month-income')),
        matching: find.byType(AmountText),
      ),
    );
    expect(income.value, 0);
    expect(
      income.color,
      FieldbookCover.footerInk(tester.element(find.byType(FieldbookCover))),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the month is ONE flat card, not a stack of stat cards', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    await pumpOverview(tester, money: data.money, trips: data.trips);

    // With no trip the month card is the only card on the screen.
    expect(find.byType(FieldbookCover), findsOneWidget);
    // Calendar stays reachable as the small text action, not as a third icon.
    expect(find.byKey(const ValueKey('overview-calendar')), findsOneWidget);
    expect(
      tester.widget<IconButton>(
        find.byKey(const ValueKey('overview-calendar')),
      ),
      isNotNull,
    );
    expect(find.byTooltip('Calendar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the month card holds the streak and the header holds Calendar', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    await pumpOverview(tester, money: data.money, trips: data.trips);

    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.actions, hasLength(3));
    expect(
      find.descendant(
        of: find.byType(FieldbookCover),
        matching: find.byKey(const ValueKey('overview-check-in')),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('overview-add')), findsOneWidget);
    expect(find.byKey(AppSearchButton.buttonKey), findsOneWidget);
    expect(find.byKey(AppGearButton.buttonKey), findsOneWidget);
    expect(find.byIcon(Icons.calendar_month_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the running journey opens from a flat row with elapsed time and spend',
    (tester) async {
      useTallPhone(tester);
      final data = await seed(tester);
      await pumpOverview(tester, money: data.money, trips: data.trips);

      // The running trip follows the month.
      expect(
        tester.getRect(find.byKey(const ValueKey('open-journey'))).top,
        greaterThan(tester.getRect(find.text(monthName())).top),
      );
      expect(find.text('On the road'), findsOneWidget);
      expect(find.text('Kathmandu'), findsOneWidget);
      expect(find.text('Pokhara'), findsOneWidget);

      expect(
        find.descendant(
          of: find.byKey(const ValueKey('open-journey')),
          matching: find.byIcon(Icons.arrow_forward_rounded),
        ),
        findsOneWidget,
      );
      expect(find.byType(ActiveJourneyCard), findsOneWidget);

      // The top-right duration is the elapsed fact; the sentence says only when
      // the trip left, never the elapsed time twice.
      final journey = data.trips.activeJourney!;
      expect(
        find.text(
          'Left ${DateFormat('MMM d, h:mm a').format(journey.startTime)}',
        ),
        findsOneWidget,
      );
      expect(find.text(journey.durationText), findsOneWidget);
      expect(find.textContaining('Just started.'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('open-journey')),
          matching: find.text('Spent'),
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('active-journey-spent')),
        findsOneWidget,
      );

      final open = tester.widget<InkWell>(
        find.byKey(const ValueKey('open-journey')),
      );
      expect(open.onTap, isNotNull);
      expect(find.text('Open'), findsNothing);
      expect(find.byKey(const ValueKey('active-journey-thread')), findsNothing);
      expect(primaryButtons(), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('heading home lives in the card overflow, not beside Open', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester);
    await pumpOverview(tester, money: data.money, trips: data.trips);

    // Not a mixed button row: the phrase is not on the card's surface.
    expect(find.text('Heading home'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('journey-overflow')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Heading home'), findsOneWidget);
    expect(find.text('Complete'), findsOneWidget);
    expect(find.byKey(const ValueKey('complete-journey')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running trip states its duration once, at the top right', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    await tester.runAsync(
      () => data.trips.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        plannedStart: DateTime.now().subtract(const Duration(minutes: 90)),
      ),
    );
    await pumpOverview(tester, money: data.money, trips: data.trips);

    final journey = data.trips.activeJourney!;
    expect(find.text(journey.durationText), findsOneWidget);
    expect(
      find.text(
        'Left ${DateFormat('MMM d, h:mm a').format(journey.startTime)}',
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('open-journey')),
        matching: find.text('Spent'),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Just started'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a planned trip states when it starts, never that it has left', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    final starts = DateTime.now().add(const Duration(days: 2));
    await tester.runAsync(() async {
      final checklists = ChecklistProvider();
      await checklists.initialize();
      await data.trips.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        items: const ['Boots'],
        checklists: checklists,
        plannedStart: starts,
      );
    });
    await pumpOverview(tester, money: data.money, trips: data.trips);

    expect(find.byKey(const ValueKey('open-journey')), findsOneWidget);
    expect(
      find.text('Starts ${DateFormat('MMM d, h:mm a').format(starts)}'),
      findsOneWidget,
    );
    expect(find.text('On the road'), findsNothing);
    expect(find.textContaining('Left '), findsNothing);
    expect(find.textContaining('Just started'), findsNothing);
    expect(find.textContaining('so far'), findsNothing);
    expect(find.text('Open'), findsNothing);
    expect(find.byKey(const ValueKey('start-journey')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('finishing a trip restores the shortcut above month totals', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester);
    final journey = data.trips.activeJourney!;
    await tester.runAsync(() => data.trips.completeJourney(journey.id));
    await pumpOverview(tester, money: data.money, trips: data.trips);

    expect(find.byKey(const ValueKey('start-journey')), findsOneWidget);
    expect(find.text('Start a journey'), findsOneWidget);
    expect(find.byKey(const ValueKey('open-journey')), findsNothing);
    expect(find.text('On the road'), findsNothing);
    expect(
      tester.getRect(find.text(monthName())).top,
      lessThan(tester.getRect(find.byKey(const ValueKey('start-journey'))).top),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an earlier month does not leak into this month', (tester) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    final now = DateTime.now();
    await tester.runAsync(
      () => data.money.addTransaction(
        Expense(
          amount: 500,
          category: ExpenseCategory.food,
          description: 'Last month',
          date: DateTime(now.year, now.month - 1, 15),
        ),
      ),
    );
    await pumpOverview(tester, money: data.money, trips: data.trips);

    // The month's net is zero, not the earlier month's outflow.
    final netFinder = find.byKey(const ValueKey('overview-month-net'));
    final net = tester.widget<AmountText>(netFinder);
    expect(net.value, 0);
    expect(net.tone, AmountTone.primary);
    expect(
      find.descendant(of: netFinder, matching: find.text('Rs. 0.00')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: netFinder, matching: find.text('-Rs. 500.00')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Recent takes three rows, ungrouped, with See all', (
    tester,
  ) async {
    useTallPhone(tester);
    final data = await seed(tester, withData: false);
    final now = DateTime.now();
    await tester.runAsync(() async {
      for (var i = 0; i < 6; i++) {
        await data.money.addTransaction(
          Expense(
            amount: 20.0 + i,
            category: ExpenseCategory.travel,
            description: 'Ride $i',
            date: now.subtract(Duration(minutes: i + 1)),
          ),
        );
      }
    });
    await pumpOverview(tester, money: data.money, trips: data.trips);

    final recentRows = find.byWidgetPredicate(
      (widget) =>
          widget is TransactionRow &&
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('overview-txn-'),
    );
    expect(recentRows, findsNWidgets(3));
    final list = find
        .ancestor(
          of: recentRows.first,
          matching: find.byType(SingleChildScrollView),
        )
        .first;
    for (final id in ['start-journey', 'overview-add']) {
      final action = find.byKey(ValueKey(id));
      expect(
        tester.getRect(list).bottom,
        lessThanOrEqualTo(tester.getRect(action).top),
      );
    }
    expect(find.text('Ride 0'), findsOneWidget);
    expect(find.text('Ride 2'), findsOneWidget);
    expect(find.text('Ride 3'), findsNothing);

    // No day headers were smuggled back in.
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget.key is ValueKey<String> &&
            (widget.key! as ValueKey<String>).value.startsWith('day-'),
      ),
      findsNothing,
    );

    // "See all" is the data-blue text action, on the right and on one line.
    final seeAll = find.byKey(const ValueKey('see-all'));
    expect(seeAll, findsOneWidget);
    expect(
      find.descendant(of: seeAll, matching: find.text('See all')),
      findsOneWidget,
    );
    final roles = DesignRoles.of(tester.element(find.text('See all')));
    expect(tester.widget<Text>(find.text('See all')).style?.color, roles.data);
    expect(
      tester.getRect(find.text('See all')).center.dx,
      greaterThan(tester.getRect(find.byType(Scaffold)).center.dx),
    );
    expect(tester.takeException(), isNull);
  });

  group('the recent rows', () {
    testWidgets('a row with no description is titled by its category, '
        'dated alone', (tester) async {
      useTallPhone(tester);
      final data = await seed(tester, withData: false);
      final now = DateTime.now();
      final nameless = Expense(
        amount: 200,
        category: ExpenseCategory.food,
        description: '',
        date: now,
      );
      final named = Expense(
        amount: 300,
        category: ExpenseCategory.travel,
        description: 'Rickshaw',
        date: now.subtract(const Duration(minutes: 1)),
      );
      await tester.runAsync(() async {
        await data.money.addTransaction(nameless);
        await data.money.addTransaction(named);
      });
      await pumpOverview(tester, money: data.money, trips: data.trips);

      final day = DateFormat.MMMd().format(now);
      expect(
        find.descendant(
          of: find.byKey(ValueKey('overview-txn-${named.id}')),
          matching: find.text('Rickshaw'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey('overview-txn-${named.id}')),
          matching: find.text('Travel, $day'),
        ),
        findsOneWidget,
        reason: 'a real description still carries the category in the meta',
      );
      // The nameless row: the CATEGORY is its title, and the meta does not
      // repeat the word — the date alone.
      expect(
        find.descendant(
          of: find.byKey(ValueKey('overview-txn-${nameless.id}')),
          matching: find.text('Food'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(ValueKey('overview-txn-${nameless.id}')),
          matching: find.text(day),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a recent expense row signs itself minus, never plus', (
      tester,
    ) async {
      useTallPhone(tester);
      final data = await seed(tester, withData: false);
      final today = Expense(
        amount: 700,
        category: ExpenseCategory.travel,
        description: 'Airport bus',
        date: DateTime.now(),
      );
      await tester.runAsync(() => data.money.addTransaction(today));
      await pumpOverview(tester, money: data.money, trips: data.trips);

      final row = find.byKey(ValueKey('overview-txn-${today.id}'));
      expect(
        row,
        findsOneWidget,
        reason: "today's expense is not in the Recent list",
      );
      expect(
        find.descendant(of: row, matching: find.text('-Rs. 700.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('+Rs.')),
        findsNothing,
        reason: 'an expense is an outflow; the row may not sign it plus',
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('no overflow on the small phone', () {
    testWidgets('the journey, month and rows hold 360dp at 1.6x', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final now = DateTime.now();
      final data = await seed(tester, withData: false);
      await tester.runAsync(() async {
        await data.money.addTransaction(
          Income(
            amount: 987654.32,
            category: 'salary',
            description: 'Pay',
            date: now,
          ),
        );
        await data.money.addTransaction(
          Expense(
            amount: 1234.56,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: now,
          ),
        );
      });
      await tester.runAsync(() async {
        await data.trips.startJourney(
          origin: 'Kathmandu and the surrounding valley',
          destination: 'Pokhara and the Annapurna circuit',
          plannedStart: now.subtract(const Duration(hours: 30)),
        );
      });
      await pumpOverview(tester, money: data.money, trips: data.trips);

      final departure = find.text(
        'Left ${DateFormat('MMM d, h:mm a').format(data.trips.activeJourney!.startTime)}',
      );
      expect(
        tester.renderObject<RenderParagraph>(departure).didExceedMaxLines,
        isFalse,
      );
      final calendar = find.byKey(const ValueKey('overview-calendar'));
      await tester.scrollUntilVisible(
        calendar,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      final add = find.byKey(const ValueKey('overview-add'));
      expect(tester.getRect(calendar).overlaps(tester.getRect(add)), isFalse);
      expect(find.byKey(const ValueKey('overview-month-bars')), findsNothing);
      await tester.scrollUntilVisible(
        find.text('Lunch'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('Lunch'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the month, start button and rows hold 360dp at 1.6x', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final now = DateTime.now();
      final data = await seed(tester, withData: false);
      await tester.runAsync(() async {
        await data.money.addTransaction(
          Income(
            amount: 987654.32,
            category: 'salary',
            description: 'Pay',
            date: now,
          ),
        );
        await data.money.addTransaction(
          Expense(
            amount: 1234.56,
            category: ExpenseCategory.food,
            description: 'Lunch',
            date: now,
          ),
        );
      });
      await pumpOverview(tester, money: data.money, trips: data.trips);

      expect(find.text(monthName()), findsOneWidget);
      expect(find.text('This month’s net'), findsOneWidget);
      expect(find.byKey(const ValueKey('overview-left-caption')), findsNothing);
      expect(find.text('Income − spent'), findsNothing);
      expect(find.text('Spent'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('start-journey')),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const ValueKey('start-journey')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Lunch'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump();
      expect(find.text('Lunch'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the empty screen holds 360dp at 1.3x with only the floating add action',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phoneSmall);
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final data = await seed(tester, withData: false);
        await pumpOverview(tester, money: data.money, trips: data.trips);

        expect(find.text(monthName()), findsOneWidget);
        expect(primaryButtons(), findsNothing);
        expect(find.byKey(const ValueKey('overview-add')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
