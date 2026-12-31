import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/widgets.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

Widget _app(
  JourneyProvider journeys,
  ThemeData theme, {
  TransactionProvider? transactions,
}) =>
    _appWith(journeys, ChecklistProvider(), theme, transactions: transactions);

/// Same screen, with the checklist provider the test wants to control.
///
/// The default above hands the tree a fresh, uninitialised provider, which is
/// right for a test that never opens the Pack tab and wrong for the one that
/// has to put a real checklist behind a trip.
///
/// [transactions] is optional: most tests here are about the card's shape, and
/// a harness with no ledger is the same state a user with no expenses has.
Widget _appWith(
  JourneyProvider journeys,
  ChecklistProvider checklists,
  ThemeData theme, {
  TransactionProvider? transactions,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
      if (transactions != null)
        ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: const JourneysScreen(),
    ),
  );
}

/// The same trip on Overview, where the card is the shared component too.
Widget _overviewApp(
  JourneyProvider journeys,
  ChecklistProvider checklists,
  ThemeData theme, {
  required TransactionProvider transactions,
  required SettingsProvider settings,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
      ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
      ChangeNotifierProvider<SettingsProvider>.value(value: settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: OverviewScreen(onOpenTab: (_) {}, onAddTransaction: () {}),
    ),
  );
}

/// A running trip with a nine-item pack, four of them ticked.
Future<({JourneyProvider journeys, ChecklistProvider checklists})>
_seedPackedJourney(WidgetTester tester) async {
  final journeys = JourneyProvider();
  final checklists = ChecklistProvider();
  addTearDown(journeys.dispose);
  addTearDown(checklists.dispose);
  await tester.runAsync(() async {
    await StorageService().clear();
    await journeys.initialize();
    await checklists.initialize();
    await journeys.startJourney(
      origin: 'Kathmandu',
      destination: 'Pokhara',
      items: const [
        'Boots',
        'Jacket',
        'Map',
        'Water',
        'Hat',
        'Socks',
        'Tent',
        'Rope',
        'Lamp',
      ],
      checklists: checklists,
    );
    final list = checklists
        .getChecklistsForJourney(journeys.journeys.single.id)
        .single;
    for (final item in list.items.take(4)) {
      await checklists.toggleItem(item.id);
    }
  });
  return (journeys: journeys, checklists: checklists);
}

/// A journey with a long name, items and reminders, at one palette.
Future<JourneyProvider> _withActiveJourney(WidgetTester tester) async {
  final journeys = JourneyProvider();
  addTearDown(journeys.dispose);
  await tester.runAsync(() async {
    await StorageService().clear();
    await journeys.initialize();
    await journeys.startJourney(
      origin: 'Kathmandu',
      destination: 'Pokhara',
      items: ['Boots', 'Waterproof jacket', 'Headlamp', 'Water bottle'],
    );
  });
  return journeys;
}

/// The colour a piece of text is actually painted in.
Color _textColour(WidgetTester tester, String text) {
  final widget = tester.widget<Text>(find.text(text).first);
  return widget.style?.color ?? const Color(0xFFFFFFFF);
}

AppCard _activeCard(WidgetTester tester) => tester.widget<AppCard>(
  find.descendant(
    of: find.byKey(const ValueKey('active-journey-hero')),
    matching: find.byType(AppCard),
  ),
);

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('the running trip is the screen\u2019s one card', () {
    testWidgets('a multi-day trip states Day N of M; same-day stays quiet', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day - 2, 8);
      await tester.runAsync(() async {
        await StorageService().clear();
        await journeys.initialize();
        await journeys.addJourney(
          Journey(
            id: 'five-day',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: start,
            plannedEndTime: start.add(const Duration(days: 4)),
          ),
        );
      });

      await tester.pumpWidget(_app(journeys, AppTheme.light()));
      await settleUi(tester);

      expect(find.text('Day 3 of 5'), findsOneWidget);
      expect(find.byKey(const ValueKey('active-journey-day')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a same-day running trip shows no Day N', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await _withActiveJourney(tester);

      await tester.pumpWidget(_app(journeys, AppTheme.light()));
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('active-journey-day')),
        findsNothing,
        reason: 'Day 1 of 1 says nothing the clock does not already say',
      );
      expect(tester.takeException(), isNull);
    });

    // THE SPEC: two container families only — the active journey card and
    // flat object rows. The card states the trip (status, elapsed, route) and
    // offers ONE primary action, and the primary bar is its mark.
    for (final palette in AppPalette.values) {
      testWidgets('$palette leads with the destination on an accent surface', (
        tester,
      ) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final journeys = await _withActiveJourney(tester);

        await tester.pumpWidget(_app(journeys, AppTheme.darkFor(palette)));
        await settleUi(tester);

        final hero = find.byKey(const ValueKey('active-journey-hero'));
        expect(hero, findsOneWidget);
        expect(
          find.descendant(of: hero, matching: find.byType(AppCard)),
          findsOneWidget,
          reason: 'the running trip is an object card',
        );
        // ONE card on the screen: the records below are flat rows.
        expect(find.byType(AppCard), findsOneWidget);

        final scheme = Theme.of(tester.element(hero)).colorScheme;
        expect(_activeCard(tester).color, scheme.primaryContainer);
        expect(
          tester.getTopLeft(find.text('Pokhara')).dy,
          lessThan(tester.getTopLeft(find.text('On the road')).dy),
        );

        // The status line, the elapsed fact and the route names.
        expect(
          find.descendant(of: hero, matching: find.text('On the road')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.byType(RouteStrip)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text('Kathmandu')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: hero, matching: find.text('Pokhara')),
          findsOneWidget,
        );

        // The elapsed sentence is the provider's own answer, so the card and
        // the trip screen cannot disagree about how long the trip has run.
        final live = journeys.getJourneyById(journeys.journeys.single.id)!;
        expect(
          find.descendant(of: hero, matching: find.text(live.durationText)),
          findsOneWidget,
        );
      });
    }

    testWidgets('states the trip total, not one person\u2019s share', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await _withActiveJourney(tester);
      final journey = journeys.journeys.single;

      // Somebody else paid: before A1 this was zero on the card because the
      // figure came from the local person's ledger.
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await transactions.addTransaction(
          Expense(
            amount: 300,
            category: ExpenseCategory.travel,
            description: 'Boat',
            journeyId: journey.id,
            paidByParticipantId: 'raj',
            date: journey.startTime.add(const Duration(minutes: 10)),
          ),
        );
      });

      await tester.pumpWidget(
        _app(
          journeys,
          AppTheme.darkFor(AppPalette.solitude),
          transactions: transactions,
        ),
      );
      await settleUi(tester);

      final amount = tester.widget<AmountText>(
        find.byKey(const ValueKey('active-journey-spent')),
      );
      expect(amount.value, closeTo(300, 0.001));
    });
  });

  group('pack progress is one line on the shared card', () {
    testWidgets('Trips states Pack 4/9 when a pack is linked', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seeded = await _seedPackedJourney(tester);

      await tester.pumpWidget(
        _appWith(
          seeded.journeys,
          seeded.checklists,
          AppTheme.darkFor(AppPalette.solitude),
        ),
      );
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('active-journey-pack')),
        findsOneWidget,
        reason: 'a trip with a linked pack has one progress line to state',
      );
      expect(find.text('Pack 4/9'), findsOneWidget);
    });

    testWidgets('Trips draws no pack line when the trip has no pack', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await _withActiveJourney(tester);

      await tester.pumpWidget(
        _app(journeys, AppTheme.darkFor(AppPalette.solitude)),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('active-journey-pack')), findsNothing);
      expect(find.textContaining('Pack '), findsNothing);
    });

    testWidgets('Overview states the same Pack 4/9', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final seeded = await _seedPackedJourney(tester);
      final transactions = TransactionProvider();
      final settings = SettingsProvider();
      addTearDown(transactions.dispose);
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await settings.load();
      });

      await tester.pumpWidget(
        _overviewApp(
          seeded.journeys,
          seeded.checklists,
          AppTheme.darkFor(AppPalette.solitude),
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('active-journey-pack')), findsOneWidget);
      expect(find.text('Pack 4/9'), findsOneWidget);
    });

    testWidgets('Overview draws no pack line when the trip has no pack', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await _withActiveJourney(tester);
      final transactions = TransactionProvider();
      final settings = SettingsProvider();
      addTearDown(transactions.dispose);
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await settings.load();
      });

      await tester.pumpWidget(
        _overviewApp(
          journeys,
          ChecklistProvider(),
          AppTheme.darkFor(AppPalette.solitude),
          transactions: transactions,
          settings: settings,
        ),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('active-journey-pack')), findsNothing);
      expect(find.textContaining('Pack '), findsNothing);
    });
  });

  group('active trip text and live mark contrast on the accent surface', () {
    for (final palette in AppPalette.values) {
      testWidgets('$palette meets contrast for the live mark and text', (
        tester,
      ) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final journeys = await _withActiveJourney(tester);

        await tester.pumpWidget(_app(journeys, AppTheme.darkFor(palette)));
        await settleUi(tester);

        final card = _activeCard(tester).color!;
        final liveMark = tester.widget<PulsingDot>(
          find.byKey(const ValueKey('active-journey-dot')),
        );
        expect(_contrast(liveMark.color!, card), greaterThanOrEqualTo(3.0));

        for (final text in ['On the road', 'Pokhara', 'Kathmandu']) {
          final ink = _textColour(tester, text);
          expect(
            _contrast(ink, card),
            greaterThanOrEqualTo(4.5),
            reason: 'on $palette "$text" is $ink on $card',
          );
        }
      });
    }
  });

  group('a long trip name does not collide with the open affordance', () {
    for (final viewport in [
      TestViewports.phonePortrait,
      TestViewports.phoneSmall,
    ]) {
      testWidgets('no overflow at $viewport', (tester) async {
        usePhoneLayout(tester, viewport);
        final journeys = JourneyProvider();
        addTearDown(journeys.dispose);
        await tester.runAsync(() async {
          await StorageService().clear();
          await journeys.initialize();
          await journeys.startJourney(
            origin: 'Kathmandu and the surrounding valley',
            destination: 'Pokhara and the Annapurna circuit',
            items: ['Boots', 'Waterproof jacket'],
          );
        });

        await tester.pumpWidget(_app(journeys, AppTheme.dark()));
        await settleUi(tester);

        final hero = find.byKey(const ValueKey('active-journey-hero'));
        for (final name in [
          'Kathmandu and the surrounding valley',
          'Pokhara and the Annapurna circuit',
        ]) {
          final text = tester.widget<Text>(
            find.descendant(of: hero, matching: find.text(name)),
          );
          expect(text.maxLines, 2);
          expect(text.overflow, TextOverflow.ellipsis);
        }
        expect(tester.getRect(hero).right, lessThanOrEqualTo(viewport.width));
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('the card has one action row, and its other moves live in the overflow', () {
    // THE SPEC: ONE bottom row. Open on the left as a Secondary, the trip's
    // other moves behind an overflow on the right. No filled Open, no centered
    // tertiary link competing with it.
    for (final palette in AppPalette.values) {
      testWidgets('$palette keeps Open secondary with one overflow', (
        tester,
      ) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final journeys = await _withActiveJourney(tester);

        await tester.pumpWidget(_app(journeys, AppTheme.darkFor(palette)));
        await settleUi(tester);

        final open = find.byKey(const ValueKey('open-journey'));
        expect(open, findsOneWidget);
        expect(tester.widget<AppButton>(open).level, AppButtonLevel.secondary);

        // Neither move is on the card at all until the menu is opened.
        expect(find.text('Heading home'), findsNothing);
        expect(find.text('Complete'), findsNothing);
        expect(find.byKey(const ValueKey('complete-journey')), findsNothing);

        final overflow = find.byKey(const ValueKey('journey-overflow'));
        expect(overflow, findsOneWidget);
        // One row: the two controls share a centre line.
        expect(
          tester.getRect(open).center.dy,
          closeTo(tester.getRect(overflow).center.dy, 0.01),
        );

        await tester.tap(overflow);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        expect(find.text('Heading home'), findsOneWidget);
        expect(find.text('Complete'), findsOneWidget);
        expect(find.byKey(const ValueKey('complete-journey')), findsOneWidget);

        // No Primary anywhere in the card, and no Material slab competing
        // with the outlined control.
        final hero = find.byKey(const ValueKey('active-journey-hero'));
        expect(
          find.descendant(
            of: hero,
            matching: find.byWidgetPredicate(
              (w) => w is AppButton && w.level == AppButtonLevel.primary,
            ),
          ),
          findsNothing,
        );
        expect(
          find.descendant(of: hero, matching: find.byType(FilledButton)),
          findsNothing,
        );
      });
    }
  });

  group('the packing list is shown once, not twice', () {
    // THE FAULT. The card used to draw `journey.items` as a row of untickable
    // chips whenever the trip had any, with no regard for whether those items
    // had already become a real checklist. Every trip started from the app now
    // does have one, so a trip with a linked checklist showed its items here
    // as decoration AND on the trip's own screen and in the Pack tab as
    // tickable rows: two visual forms for one list, one of which could never
    // be ticked, on two different screens.
    testWidgets('a trip with a linked checklist draws no chips', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final journeys = JourneyProvider();
      final checklists = ChecklistProvider();
      addTearDown(journeys.dispose);
      addTearDown(checklists.dispose);
      await tester.runAsync(() async {
        await StorageService().clear();
        await journeys.initialize();
        await checklists.initialize();
        // The way the app itself starts a trip: items in, checklist out.
        await journeys.startJourney(
          origin: 'Kathmandu',
          destination: 'Pokhara',
          items: ['Boots', 'Waterproof jacket'],
          checklists: checklists,
        );
      });

      await tester.pumpWidget(_appWith(journeys, checklists, AppTheme.dark()));
      await settleUi(tester);

      expect(find.text('On the road'), findsOneWidget);
      expect(
        find.text('Boots'),
        findsNothing,
        reason:
            'the item is a tickable row on the trip screen and in the Pack '
            'tab; drawing it here too shows the same list twice',
      );
      expect(find.text('Waterproof jacket'), findsNothing);
    });

    testWidgets('a trip written before checklists still shows its items', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      // No checklist provider passed to startJourney, which is the state every
      // trip on an older device is in. The money providers are seeded because
      // the trip's own screen reads them.
      final journeys = await _withActiveJourney(tester);
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await transactions.initialize();
        await settings.load();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.dark(),
            home: const JourneysScreen(),
          ),
        ),
      );
      await settleUi(tester);

      // The card no longer draws the legacy list; it moved to the trip's own
      // screen, inside Details, where the same trip's newer checklists also
      // live.
      await tester.tap(find.byKey(const ValueKey('open-journey')));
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

      expect(
        find.text('Boots, Waterproof jacket, Headlamp, Water bottle'),
        findsOneWidget,
        reason:
            'these rows have no ticks and no Pack-tab entry, so the trip '
            'screen is where they exist',
      );
    });
  });
}
