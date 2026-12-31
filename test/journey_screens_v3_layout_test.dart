import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:flutter/material.dart';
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
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/widgets.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// P3A: the two journey screens at the tightest phone with scaled text.
///
/// The v3 layout is denser than what it replaced (leaders, a collapsed drafts
/// section, a time rail), and density is where 1.3x text overflows. Both
/// screens are exercised with real records — a running trip, a plan, a past
/// trip, a pack, an expense and a note — so the assertions are about the
/// rendered result, not a skeleton.
Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

typedef _Providers = ({
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider locations,
  TransactionProvider transactions,
  SettingsProvider settings,
});

Future<_Providers> _seed(WidgetTester tester) async {
  final p = (await tester.runAsync(() async {
    await StorageService().clear();

    final now = DateTime.now();
    final running = Journey(
      id: 'running',
      origin: 'Kathmandu',
      destination: 'Pokhara',
      startTime: now.subtract(const Duration(hours: 2)),
    );
    await StorageService().addJourney(
      running.copyWith(
        stops: [
          running.stops[0].copyWith(
            arrivedAt: now.subtract(const Duration(hours: 1)),
          ),
          JourneyStop(
            journeyId: running.id,
            role: JourneyStopRole.waypoint,
            name: 'Bandipur',
            notes: 'Tea and a view of the valley',
            legNote: 'The climb out of the valley',
            order: 1,
          ),
          running.stops[1],
        ],
      ),
    );
    await StorageService().addJourney(
      Journey(
        id: 'upcoming',
        origin: 'Pokhara',
        destination: 'Mustang',
        startTime: now.add(const Duration(days: 3)),
        plannedEndTime: now.add(const Duration(days: 6)),
      ),
    );
    await StorageService().addJourney(
      Journey(
        id: 'past',
        origin: 'Kathmandu',
        destination: 'Chitwan',
        startTime: now.subtract(const Duration(days: 20)),
        endTime: now.subtract(const Duration(days: 19)),
        completed: true,
      ),
    );

    final checklist = Checklist(
      name: 'Pack for Pokhara',
      description: '',
      journeyId: 'running',
    );
    await StorageService().addChecklist(checklist);
    for (final name in ['Boots', 'Jacket', 'Map']) {
      await StorageService().addChecklistItem(
        ChecklistItem(
          name: name,
          checklistId: checklist.id,
          isChecked: name == 'Boots',
        ),
      );
    }

    await StorageService().addTransaction(
      Expense(
        amount: 1250.50,
        category: ExpenseCategory.travel,
        description: 'Bus to the trailhead',
        journeyId: 'running',
        date: now,
      ),
    );

    final journeys = JourneyProvider();
    final checklists = ChecklistProvider();
    final locations = LocationProvider();
    final transactions = TransactionProvider();
    final settings = SettingsProvider();
    await journeys.initialize();
    await checklists.initialize();
    await locations.initialize();
    await transactions.initialize();
    await settings.load();
    return (
      journeys: journeys,
      checklists: checklists,
      locations: locations,
      transactions: transactions,
      settings: settings,
    );
  }))!;

  addTearDown(p.journeys.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.locations.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.settings.dispose);

  // Two plans: one typed (long name), and one untouched draft that the list
  // must hide rather than delete.
  await tester.runAsync(() async {
    await p.journeys.createDraft();
    await p.journeys.createDraft(
      origin: 'Kathmandu',
      destination: 'Pokhara Lakeside, Sarangkot and back down again',
      notes: 'Ferry at six',
    );
  });
  return p;
}

Widget _app(_Providers p, Widget home) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
    ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
    ChangeNotifierProvider<TransactionProvider>.value(value: p.transactions),
    ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.darkFor(AppPalette.solitude),
    home: home,
  ),
);

void main() {
  setUpAll(() async {
    // The bundled face, not Ahem. At 1.3x the amount column keeps its
    // intrinsic width, and a placeholder font makes every glyph a square —
    // a layout this app never renders. Measure the row with the real face.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('Trips at 360dp and 1.3x text', () {
    testWidgets('renders every block without overflowing', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('On the road'), findsOneWidget);
      expect(find.byKey(const ValueKey('open-journey')), findsOneWidget);

      // Every other family: the plans are collapsed, so nothing in them can
      // overflow until the user opens it — and then it still must not.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('drafts-toggle')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Details opens and closes with animations disabled', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final p = await _seed(tester);
      await tester.pumpWidget(
        _app(
          p,
          MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: JourneyDetailScreen(journey: p.journeys.activeJourney!),
          ),
        ),
      );
      await settleUi(tester);
      final toggle = find.byKey(const ValueKey('journey-details-toggle'));
      await tester.scrollUntilVisible(
        toggle,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      for (final open in [true, false]) {
        if (open) {
          await tester.ensureVisible(toggle);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
        } else {
          await tester.binding.handlePopRoute();
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(const ValueKey('journey-detail-log')),
          open ? findsOneWidget : findsNothing,
        );
      }
    });

    testWidgets('the trip list clears the floating add at the bottom', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final list = find.byType(ListView).first;
      final add = find.byKey(const ValueKey('journeys-add'));
      expect(
        find.byKey(const ValueKey('journeys-history-summary')),
        findsOneWidget,
      );
      final before = tester.getRect(add);
      expect(tester.getRect(list).contains(before.center), isTrue);
      expect(
        tester
            .widget<Scaffold>(find.byType(Scaffold).first)
            .bottomNavigationBar,
        isNull,
      );
      expect(
        find.descendant(
          of: list,
          matching: find.byKey(const ValueKey('journeys-history-summary')),
        ),
        findsOneWidget,
      );
      await tester.drag(list, const Offset(0, -4000));
      await settleUi(tester);
      expect(tester.getRect(add), before);
      expect(
        tester.getRect(find.byKey(const ValueKey('past'))).bottom,
        lessThanOrEqualTo(before.top),
      );
    });

    testWidgets(
      'searching past trips keeps the live pass and plans available',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final p = await _seed(tester);
        await tester.pumpWidget(_app(p, const JourneysScreen()));
        await settleUi(tester);
        final query = find.byKey(const ValueKey('search-trip-history'));
        await tester.ensureVisible(query);
        await tester.enterText(query, 'ChiTwAn kath');
        await settleUi(tester);
        expect(find.byKey(const ValueKey('past')), findsOneWidget);
        await tester.enterText(query, 'another place');
        await settleUi(tester);
        expect(find.byKey(const ValueKey('past')), findsNothing);
        expect(find.text('No past trips match your search.'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('active-journey-hero')),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('journey-upcoming')), findsOneWidget);
        await tester.tap(find.byTooltip('Clear trip search'));
        await settleUi(tester);
        expect(find.byKey(const ValueKey('past')), findsOneWidget);
      },
    );

    testWidgets('the receipt shortcut preselects the live journey', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);
      await tester.tap(find.byTooltip('Add trip expense'));
      await settleUi(tester);
      expect(
        tester
            .widget<AddExpenseSheet>(find.byType(AddExpenseSheet))
            .initialJourneyId,
        'running',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the card leads, then the months, and the FAB is the way in', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final hero = tester.getRect(
        find.byKey(const ValueKey('active-journey-hero')),
      );
      // The hero is the RUNNING trip, not a month row; the first month group
      // holds the seeded completed trip, whose month can differ from today's.
      final past = p.journeys.getJourneyById('past')!;
      final firstMonth = tester.getRect(
        find.byKey(
          ValueKey(
            'journey-month-${past.startTime.year}-${past.startTime.month}',
          ),
        ),
      );

      // The running trip is first, the months follow. The way into a new one
      // is the FAB, not a row the list has to make room for.
      expect(hero.top, lessThan(firstMonth.top));
      expect(hero.bottom, lessThanOrEqualTo(915));
      expect(find.byKey(const ValueKey('journeys-add')), findsOneWidget);
      expect(find.text('Start a new journey'), findsNothing);

      // The card itself: status, elapsed, spent so far, route.
      expect(find.text('On the road'), findsOneWidget);
      final running = p.journeys.activeJourney!;
      expect(find.text(running.durationText), findsOneWidget);
      expect(
        find.text(
          'Left ${DateFormat('MMM d, h:mm a').format(running.startTime)}.',
        ),
        findsOneWidget,
      );
      expect(find.text('Spent so far'), findsOneWidget);
      expect(find.text('Rs. 1,250.50'), findsOneWidget);
      expect(find.textContaining('Just started'), findsNothing);
      expect(find.byType(RouteStrip), findsWidgets);
      final activeHero = find.byKey(const ValueKey('active-journey-hero'));
      final route = find.descendant(
        of: activeHero,
        matching: find.byType(RouteStrip),
      );
      final destination = find.descendant(
        of: route,
        matching: find.text(running.destination),
      );
      final origin = find.descendant(
        of: route,
        matching: find.text(running.origin),
      );
      final from = tester.getRect(origin);
      final to = tester.getRect(destination);
      expect(to.left >= from.right || to.top >= from.bottom, isTrue);
      expect(
        find.descendant(
          of: route,
          matching: find.byIcon(Icons.arrow_forward_rounded),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('upcoming trips live in one group above the months', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final upcoming = p.journeys.getJourneyById('upcoming')!;
      final section = find.byKey(const ValueKey('journey-upcoming'));
      // The upcoming trip is pulled out of the months, so the first month
      // group is the seeded completed trip's month, not necessarily this one.
      final past = p.journeys.getJourneyById('past')!;
      final firstMonth = find.byKey(
        ValueKey(
          'journey-month-${past.startTime.year}-${past.startTime.month}',
        ),
      );

      expect(section, findsOneWidget);
      expect(
        tester.getRect(section).top,
        lessThan(tester.getRect(firstMonth).top),
        reason: 'Upcoming is a top group, before the months',
      );
      // A completed trip may fall in the same calendar month as the plan.
      // Look at the membership of the group, not just the month heading.
      final planCard = find.byKey(ValueKey(upcoming.id));
      expect(find.descendant(of: section, matching: planCard), findsOneWidget);
      expect(planCard, findsOneWidget);
      expect(find.descendant(of: firstMonth, matching: planCard), findsNothing);
      expect(
        find.descendant(
          of: firstMonth,
          matching: find.byKey(ValueKey(past.id)),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the saved-place hint spans the content width and dismisses', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final text = find.text('Save Pokhara for arrival alerts');
      final close = find.byTooltip('Dismiss');
      final add = find.byKey(const ValueKey('add-destination-place'));
      final page = tester.getRect(find.byType(Scaffold).first);
      expect(text, findsOneWidget);
      expect(close, findsOneWidget);
      expect(add, findsOneWidget);

      expect(tester.getRect(add).left, closeTo(page.left + AppSpacing.md, 1));
      expect(
        tester.getRect(close).right,
        closeTo(page.right - AppSpacing.md, 1),
      );
      expect(
        tester.getRect(add).right,
        lessThanOrEqualTo(tester.getRect(close).left),
      );
      expect(
        tester.getRect(add).center.dy,
        closeTo(tester.getRect(close).center.dy, 1),
      );
      await tester.tap(close);
      await settleUi(tester);
      expect(text, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the trip card keeps its one secondary Open and overflow', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      // The same card on Overview and Trips, so Open is the same level in
      // both places: Secondary, with the trip's other moves in the overflow.
      final open = tester.widget<AppButton>(
        find.byKey(const ValueKey('open-journey')),
      );
      expect(open.level, AppButtonLevel.secondary);
      expect(find.byKey(const ValueKey('journey-overflow')), findsOneWidget);
      expect(find.text('Heading home'), findsNothing);
      expect(find.text('Complete'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('journey-overflow')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Heading home'), findsOneWidget);
      expect(find.text('Complete'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a row puts the trip shape on the meta line, no middle dot', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final row = find.byKey(const ValueKey('past'));
      await tester.scrollUntilVisible(
        row,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);

      // The route is followed by the date range and the trip's shape.
      final past = p.journeys.getJourneyById('past')!;
      final dateRange = journeyRangeLabel(past);
      final meta = find.descendant(
        of: row,
        matching: find.text('$dateRange, Overnight'),
      );
      expect(meta, findsOneWidget);
      expect(
        tester.getTopLeft(meta).dy,
        greaterThan(
          tester
              .getTopLeft(
                find.descendant(of: row, matching: find.text(past.destination)),
              )
              .dy,
        ),
      );
      expect(
        find.descendant(of: row, matching: find.text('Overnight')),
        findsNothing,
        reason: 'Overnight belongs on the meta line after a comma',
      );
      expect(
        find.descendant(of: row, matching: find.textContaining('·')),
        findsNothing,
        reason: 'middle-dot meta strings are banned',
      );
      final route = tester.widget<RouteStrip>(
        find.descendant(of: row, matching: find.byType(RouteStrip)),
      );
      expect(route.placeFirst, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the month header states its trip count and spend', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final past = p.journeys.getJourneyById('past')!;
      final summary = find.byKey(
        ValueKey(
          'journey-month-summary-${past.startTime.year}-${past.startTime.month}',
        ),
      );
      await tester.scrollUntilVisible(
        summary,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);

      // ONE trailing line on the month's own header: count and group total.
      expect(summary, findsOneWidget);
      expect(
        find.descendant(of: summary, matching: find.text('1 trip · Rs. 0.00')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the soonest upcoming trip is a Next trip card', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      await tester.pumpWidget(_app(p, const JourneysScreen()));
      await settleUi(tester);

      final upcoming = p.journeys.getJourneyById('upcoming')!;
      final card = find.byKey(ValueKey(upcoming.id));
      expect(
        find.descendant(of: card, matching: find.text('Next trip')),
        findsOneWidget,
      );
      // The plan states when it leaves as a countdown, not as a sentence.
      expect(
        find.descendant(of: card, matching: find.textContaining('In ')),
        findsOneWidget,
      );
      // Calendar days: the fixture starts three days from now, so the label
      // is exact rather than "2" or "4" on a long or short day.
      expect(
        find.descendant(of: card, matching: find.text('In 3 days')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.byType(RouteStrip)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('Journey detail at 360dp and 1.3x text', () {
    testWidgets('renders the header, Spent hero, route and Details', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final p = await _seed(tester);
      final journey = p.journeys.getJourneyById('running')!;
      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: journey)));
      await settleUi(tester);

      // Header: the route as the body's headline, the state beside it, and
      // the one meta line.
      expect(find.text('Kathmandu to Pokhara'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Journey'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Kathmandu to Pokhara'),
        ),
        findsNothing,
      );
      expect(find.text('Active'), findsOneWidget);
      expect(
        find.text(
          'Left ${DateFormat('MMM d, h:mm a').format(journey.startTime)}',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('journey-start-edit')), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('journey-header-elapsed')))
            .data,
        journey.durationText,
      );

      // The route now precedes spending. Reveal the lazily built ledger.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('journey-spent-hero')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      // The Spent hero, no tiles and no leaders; the spending list is the
      // shared transaction row.
      expect(find.byKey(const ValueKey('journey-spent-hero')), findsOneWidget);
      expect(find.text('Spent'), findsOneWidget);
      expect(find.byType(LeaderRow), findsNothing);
      expect(
        find.ancestor(
          of: find.text('Bus to the trailhead'),
          matching: find.byType(TransactionRow),
        ),
        findsOneWidget,
      );
      // The log moved to its own screen, so the page no longer carries it.
      expect(find.byKey(const ValueKey('journey-log')), findsNothing);

      // The route keeps its interactive rows: the current stop's action, the
      // mobile rail and the Tertiary add.
      final timeline = find.byKey(const ValueKey('route-timeline'));
      await tester.scrollUntilVisible(
        timeline,
        -180,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(of: timeline, matching: find.text('Mark arrived')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-mark-next-arrived')),
        findsNothing,
      );
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('add-stop')),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(find.text('Add stop'), findsOneWidget);
      final addStop = find.text('Add stop');
      final tokens = AppTokens.of(
        tester.element(find.byKey(const ValueKey('add-stop'))),
      );
      expect(tester.widget<Text>(addStop).style!.color, tokens.tertiary);
      final pageLeft = tester.getRect(find.byType(Scaffold).first).left;
      expect(
        tester.getRect(addStop).left,
        closeTo(pageLeft + AppSpacing.md + 14, 1),
      );

      // Return to the header to open the details sheet.
      final toggle = find.byKey(const ValueKey('journey-details-toggle'));
      await tester.scrollUntilVisible(
        toggle,
        -250,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(find.byKey(const ValueKey('journey-detail-log')), findsNothing);
      await tester.tap(toggle);
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('journey-details-count')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-detail-notes')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-detail-photos')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-detail-shared')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('journey-view-log')), findsOneWidget);
      // The linked pack stays outside the disclosure, as one line.
      expect(find.byKey(const ValueKey('journey-pack-row')), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-detail-pack')), findsNothing);

      expect(tester.takeException(), isNull);
    });

    testWidgets('a zero-spend trip states the zero instead of hiding it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final p = await _seed(tester);
      final journey = p.journeys.getJourneyById('upcoming')!;
      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: journey)));
      await settleUi(tester);

      // A trip that has cost nothing HAS cost nothing; the amount is primary
      // ink rather than a red zero.
      final hero = find.byKey(const ValueKey('journey-spent-hero'));
      await tester.scrollUntilVisible(
        hero,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(hero, findsOneWidget);
      final amount = tester.widget<AmountText>(
        find.descendant(of: hero, matching: find.byType(AmountText)),
      );
      expect(amount.role, AmountRole.card);
      expect(amount.tone, AmountTone.primary);
      expect(find.text('Rs. 0.00'), findsOneWidget);
      expect(find.text('No expenses filed to this trip.'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'the Details sheet blocks the underlying expense button at 412',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final p = await _seed(tester);
        final journey = p.journeys.getJourneyById('running')!;
        await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: journey)));
        await settleUi(tester);

        final toggle = find.byKey(const ValueKey('journey-details-toggle'));
        await tester.scrollUntilVisible(
          toggle,
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await settleUi(tester);
        await tester.tap(toggle);
        await settleUi(tester);

        final lastRow = find.byKey(const ValueKey('journey-detail-log'));
        final fab = find.byKey(const ValueKey('journey-add-expense'));
        await tester.ensureVisible(lastRow);
        await tester.pumpAndSettle();
        expect(fab, findsOneWidget);
        expect(fab.hitTestable(), findsNothing);
        expect(
          find.byKey(const ValueKey('journey-view-log')).hitTestable(),
          findsOneWidget,
        );
        expect(
          tester.getRect(lastRow).bottom,
          lessThanOrEqualTo(
            tester.view.physicalSize.height / tester.view.devicePixelRatio,
          ),
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('Details counts the filled items and keeps the log a door', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      final journey = p.journeys.getJourneyById('running')!;
      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: journey)));
      await settleUi(tester);

      // Pack is linked, and nothing else is filled: one.
      final count = find.byKey(const ValueKey('journey-details-count'));
      await tester.tap(find.byKey(const ValueKey('journey-details-toggle')));
      await settleUi(tester);
      await tester.ensureVisible(count);
      await settleUi(tester);
      expect(tester.widget<Text>(count).data, '1 added');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a completed trip hides its empty rows and its count', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final p = await _seed(tester);
      final journey = p.journeys.getJourneyById('past')!;
      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: journey)));
      await settleUi(tester);

      final toggle = find.byKey(const ValueKey('journey-details-toggle'));
      await tester.scrollUntilVisible(
        toggle,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('journey-details-count')),
        findsNothing,
        reason: 'a record with nothing added has no count to state',
      );

      await tester.tap(toggle);
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('journey-detail-reminder')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('journey-detail-notes')), findsNothing);
      expect(find.byKey(const ValueKey('journey-detail-photos')), findsNothing);
      expect(find.byKey(const ValueKey('journey-view-log')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
