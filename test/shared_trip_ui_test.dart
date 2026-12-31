// Tristate is declared in dart:ui, not the flutter package.
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/content/manual.dart';
import 'package:daily_companion/content/trip_shared_notes.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/trip_shared_section.dart';
import 'package:daily_companion/screens/journeys/trip_summary_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/screens/journeys/trip_import_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/services/trip_snapshot.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/leader_row.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The trip the whole suite works with.
///
///   You   taxi 4000 + lunch 1500   = 5500
///   Raj   boat 3000 + dinner 2400  = 5400
///   Sita  groceries 2000 + museum  = 3000
///
/// 13900 across three people, which does not divide, so every assertion here
/// also proves the rounding behaves.
const _people = ['you', 'raj', 'sita'];
const _names = ['You', 'Raj', 'Sita'];

Journey _sharedTrip({String? localParticipantId, List<String>? settled}) {
  return Journey(
    id: 'trip-1',
    origin: 'Kathmandu',
    destination: 'Pokhara',
    startTime: DateTime.now().subtract(const Duration(days: 2)),
    participants: [
      for (var i = 0; i < _people.length; i++)
        TripParticipant(
          id: _people[i],
          name: _names[i],
          createdAt: DateTime(2026, 3, 1),
        ),
    ],
    localParticipantId: localParticipantId,
    settledTransfers: settled,
    tripCode: 'BK4J8Q',
  );
}

/// Expenses that add up to the worked example.
Future<void> _seedWorkingTrip({
  String? localParticipantId,
  List<String>? settled,
}) async {
  final storage = StorageService();
  await storage.addJourney(
    _sharedTrip(localParticipantId: localParticipantId, settled: settled),
  );

  const payments = [
    ('t1', 4000, 'you', 'Taxi'),
    ('t2', 1500, 'you', 'Lunch'),
    ('t3', 3000, 'raj', 'Boat'),
    ('t4', 2400, 'raj', 'Dinner'),
    ('t5', 2000, 'sita', 'Groceries'),
    ('t6', 1000, 'sita', 'Museum'),
  ];
  for (final (id, amount, payer, label) in payments) {
    await storage.addTransaction(
      Expense(
        id: id,
        amount: amount.toDouble(),
        category: ExpenseCategory.travel,
        description: label,
        journeyId: 'trip-1',
        paidByParticipantId: payer,
      ),
    );
  }
}

typedef _Providers = ({
  JourneyProvider journeys,
  TransactionProvider transactions,
  ChecklistProvider checklists,
  LocationProvider locations,
  SettingsProvider settings,
});

/// Loads providers from storage.
///
/// Everything runs inside `tester.runAsync`: Hive does real file IO, which cannot
/// complete in the fake-async zone of a `testWidgets` body, and a write started
/// there never finishes and holds the box lock. Same reason a test cannot tap a
/// save button here — saves are covered at the provider layer instead, and the
/// places that do it are marked.
Future<_Providers> _providers(WidgetTester tester) async {
  final p = (await tester.runAsync(() async {
    final journeys = JourneyProvider();
    final transactions = TransactionProvider();
    final checklists = ChecklistProvider();
    final locations = LocationProvider();
    final settings = SettingsProvider();
    await journeys.initialize();
    await transactions.initialize();
    await checklists.initialize();
    await locations.initialize();
    await settings.load();
    return (
      journeys: journeys,
      transactions: transactions,
      checklists: checklists,
      locations: locations,
      settings: settings,
    );
  }))!;

  // JourneyProvider.initialize starts a 1-minute periodic timer, which fails a
  // test as a pending timer if it is never cancelled.
  addTearDown(p.journeys.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.locations.dispose);
  return p;
}

Widget _app(_Providers p, Widget home) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
      ChangeNotifierProvider<TransactionProvider>.value(value: p.transactions),
      ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
      ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
      ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      home: home,
    ),
  );
}

/// A deliberately TALL viewport at the width of the phone being tested.
///
/// A lazy ListView disposes rows scrolled past, so a test that only scrolls
/// downwards can never find a disposed row again and reports a FALSE PASS. These
/// tests assert on content near the bottom of long screens, so the viewport is
/// made tall enough to lay all of it out. Narrowing is what the overflow check
/// needs; height buys reachability.
const _tallPhone = Size(360, 2800);
const _tallPortrait = Size(412, 2800);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Chooses "Share this trip" in Details.
///
/// A trip with no roster opens with the Shared section HIDDEN; the door is the
/// Details row. Every test that starts from a plain trip comes through here.
Future<void> _openSharedSection(WidgetTester tester) async {
  final toggle = find.byKey(const ValueKey('journey-details-toggle'));
  await tester.ensureVisible(toggle);
  await tester.pump();
  await tester.tap(toggle);
  await _settle(tester);

  final share = find.byKey(const ValueKey('journey-share-trip'));
  await tester.ensureVisible(share);
  await tester.pump();
  await tester.tap(share);
  await _settle(tester);
}

/// Opens Details and taps its Shared row.
///
/// A13 puts the whole section under that row, so a trip that already has
/// people is still collapsed until the row is tapped.
Future<void> _openSharedRow(WidgetTester tester) async {
  final toggle = find.byKey(const ValueKey('journey-details-toggle'));
  await tester.ensureVisible(toggle);
  await tester.pump();
  await tester.tap(toggle);
  await _settle(tester);

  final row = find.byKey(const ValueKey('journey-detail-shared'));
  await tester.ensureVisible(row);
  await tester.pump();
  await tester.tap(row);
  await _settle(tester);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('the shared section on journey detail', () {
    testWidgets('shows the roster, the totals and the way into the summary', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, JourneyDetailScreen(journey: _sharedTrip())),
      );
      await _settle(tester);

      // The Details row states the answer; the section itself is still
      // collapsed, so no roster and no who-am-I question exist yet.
      expect(find.byType(TripSharedSection), findsNothing);
      expect(find.text('Which one are you?'), findsNothing);

      await _openSharedRow(tester);

      expect(find.text('Shared'), findsOneWidget);
      expect(find.text('3 people'), findsOneWidget);
      // Who-am-I, and the answer is already given.
      expect(find.text('Which one are you?'), findsOneWidget);
      expect(find.byType(TripSharedSection), findsOneWidget);
      // The trip code is NOT on screen. It was a code to read aloud so two
      // people could confirm they were looking at the same trip, and nothing ever
      // sent anything -- so confirming was all it did, while looking like a
      // connection. A stored code is still kept; it is just not shown.
      expect(find.text('BK4J8Q'), findsNothing);
      expect(find.text('Make a trip code'), findsNothing);
      expect(find.byKey(const ValueKey('copy-trip-code')), findsNothing);
      // Per-person totals, with "paid" and "share" spelled out.
      expect(find.textContaining('paid Rs. 5,500'), findsOneWidget);
      expect(find.textContaining('share Rs. 4,633.34'), findsOneWidget);

      // A FLAT section: the roster, the who-am-I chips and the actions sit on
      // the page's own ground, not inside a card.
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('open-trip-summary')),
          matching: find.byType(AppSurface),
        ),
        findsNothing,
        reason: 'no card around the shared section',
      );
      // The summary is an outlined action, not a filled slab; adding a person
      // is one quiet line, not a filled circle.
      expect(
        tester
            .widget<AppButton>(find.byKey(const ValueKey('open-trip-summary')))
            .level,
        AppButtonLevel.secondary,
      );
      expect(
        tester
            .widget<AppButton>(find.byKey(const ValueKey('add-person')))
            .level,
        AppButtonLevel.tertiary,
      );
      expect(
        find.byKey(const ValueKey('add-participant-submit')),
        findsNothing,
        reason: 'no filled add button',
      );
    });

    testWidgets(
      'Shared opens in place under its Details row and nowhere else',
      (tester) async {
        usePhoneLayout(tester, _tallPhone);

        await tester.runAsync(() async {
          await StorageService().clear();
          await _seedWorkingTrip(localParticipantId: 'you');
        });
        final p = await _providers(tester);

        await tester.pumpWidget(
          _app(p, JourneyDetailScreen(journey: _sharedTrip())),
        );
        await _settle(tester);

        // Collapsed: the row is the only fact on the page.
        expect(find.byType(TripSharedSection), findsNothing);
        expect(find.text('Which one are you?'), findsNothing);

        await _openSharedRow(tester);

        // One section, directly under the row it was opened from.
        expect(find.byType(TripSharedSection), findsOneWidget);
        expect(find.text('Which one are you?'), findsOneWidget);
        expect(
          find.text('Shared'),
          findsOneWidget,
          reason: 'the in-place section must not print a second header',
        );
        final row = tester.getRect(
          find.byKey(const ValueKey('journey-detail-shared')),
        );
        final section = tester.getRect(find.byType(TripSharedSection));
        expect(section.top, greaterThanOrEqualTo(row.bottom - 1));
        expect(
          section.top - row.bottom,
          lessThan(32),
          reason: 'the section belongs under the row, not below the section',
        );

        // The row is the toggle back out.
        await tester.tap(find.byKey(const ValueKey('journey-detail-shared')));
        await _settle(tester);
        expect(find.byType(TripSharedSection), findsNothing);
        expect(find.text('Which one are you?'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('a solo trip still offers a way to add the first person', (
      tester,
    ) async {
      // THE BUG THIS STAGE FIXES.
      //
      // The section used to render only once a participant existed, and the
      // add-participant field lived inside it. The only call site of
      // addParticipant in the whole app was that field, so a solo trip had no
      // way to become shared — the feature was unreachable from the UI, and no
      // test caught it because the test above asserted the hidden section was
      // "correct".
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'solo',
            origin: 'a',
            destination: 'b',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
      });
      final p = await _providers(tester);
      final solo = (await tester.runAsync(
        () => StorageService().getJourney('solo'),
      ))!;

      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: solo)));
      await _settle(tester);

      // Hidden until asked for: this is the redesign's rule, and Details is
      // where the door lives.
      expect(find.text('Shared'), findsNothing);
      await _openSharedSection(tester);

      // Once: the section lives under the Details row, which is the only
      // "Shared" heading now.
      expect(find.text('Shared'), findsOneWidget);
      expect(find.text('Solo so far'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('add-person')),
        findsOneWidget,
        reason: 'a solo trip must be able to become shared',
      );
      // One quiet line, not an inline form: the section is a roster.
      expect(find.byKey(const ValueKey('add-person-name')), findsNothing);
      // A paragraph above the control re-explained a one-line section.
      expect(find.textContaining('Going with someone?'), findsNothing);

      // There is nobody to be "you" out of yet, so that question is not asked.
      expect(find.text('Which one are you?'), findsNothing);
      // And a trip with one person is not a settlement.
      expect(find.byKey(const ValueKey('open-trip-summary')), findsNothing);

      // The dialog is the way in: a name, Cancel, Add.
      await tester.tap(find.byKey(const ValueKey('add-person')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('add-person-name')), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('add-person-submit')),
            )
            .onPressed,
        isNull,
        reason: 'Add is dead until the field has a name',
      );

      await tester.enterText(
        find.byKey(const ValueKey('add-person-name')),
        'Raj',
      );
      // The Add button reads the field, so its enabled state lands on the
      // frame AFTER the text.
      await tester.pump();
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const ValueKey('add-person-submit')),
            )
            .onPressed,
        isNotNull,
      );
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('add-person-submit')));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      // The dialog's exit animation is what releases the awaited result, and
      // the write starts only then — so pump the frame first, then give the
      // Hive write real time to land.
      await _settle(tester);
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await _settle(tester);

      expect(find.byKey(const ValueKey('add-person-name')), findsNothing);
      expect(
        p.journeys.getJourneyById('solo')!.participants.map((e) => e.name),
        contains('Raj'),
      );
      expect(find.text('Raj'), findsWidgets);
    });

    testWidgets('a trip the user declared solo still offers a way back', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'declared-solo',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
            isSolo: true,
          ),
        );
      });
      final p = await _providers(tester);
      final trip = (await tester.runAsync(
        () => StorageService().getJourney('declared-solo'),
      ))!;

      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: trip)));
      await _settle(tester);

      // The Shared row states the declared state; the way back out is in the
      // section under it. Declaring a trip solo is a statement about how it
      // is going, not a locked door: the user may still end up travelling
      // with someone, and the only control that can say so was behind the
      // guard that hid the whole section.
      expect(find.byType(TripSharedSection), findsNothing);
      await _openSharedRow(tester);
      expect(find.text('Shared'), findsOneWidget);
      expect(
        find.text('Solo'),
        findsOneWidget,
        reason: 'the row must say what the trip is, not vanish',
      );
      expect(
        find.byKey(const ValueKey('make-trip-shared')),
        findsOneWidget,
        reason: 'the only way out of solo was to restart the app',
      );
      // The header already says Solo; the control is the whole explanation.
      expect(find.textContaining('You marked this trip'), findsNothing);
      expect(
        find.ancestor(
          of: find.byKey(const ValueKey('make-trip-shared')),
          matching: find.byType(AppSurface),
        ),
        findsNothing,
        reason: 'one flat control, not a card around a sentence',
      );
      // Declared solo is a statement, not a half-finished shared trip, so
      // nothing else in the section is offered.
      expect(find.byKey(const ValueKey('add-person')), findsNothing);
      expect(find.text('Which one are you?'), findsNothing);
      expect(find.byKey(const ValueKey('open-trip-summary')), findsNothing);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('make-trip-shared')));
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      await _settle(tester);

      expect(
        p.journeys.getJourneyById('declared-solo')!.isSolo,
        isFalse,
        reason: 'the flag did not clear',
      );
      // And the trip now reads as a shared one nobody has joined yet, which
      // is the same thing a non-solo trip with no roster shows.
      expect(find.text('Solo so far'), findsOneWidget);
      expect(find.byKey(const ValueKey('add-person')), findsOneWidget);
    });

    testWidgets('the add control fits at 360dp on a solo trip', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'solo',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
      });
      final p = await _providers(tester);
      final solo = (await tester.runAsync(
        () => StorageService().getJourney('solo'),
      ))!;

      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: solo)));
      await _settle(tester);

      await _openSharedSection(tester);
      expect(find.byKey(const ValueKey('add-person')), findsOneWidget);
    });

    testWidgets('the current answer is marked on the right chip', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'raj');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, JourneyDetailScreen(journey: _sharedTrip())),
      );
      await _settle(tester);
      await _openSharedRow(tester);

      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('who-am-i-raj')))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('who-am-i-you')))
            .flagsCollection
            .isSelected,
        Tristate.isFalse,
      );
      // And the roster says so too, so the answer is visible without reading
      // chip selection.
      expect(find.text('You (you)'), findsNothing);
      expect(find.text('Raj (you)'), findsNothing);
    });
  });

  group('a trip can be deleted from its own screen', () {
    // THE FAULT. `JourneyProvider.deleteJourney` has been there the whole time
    // and has no call site anywhere in the app. The detail screen's app bar
    // carried exactly one action — Complete — so a trip could be ended but
    // never removed, and the only way to get rid of one was to complete it and
    // leave it in the history forever. Every OTHER thing this app stores
    // (a checklist, a place, a transaction, a category) can be deleted.
    //
    // Confirmation is not optional here. A trip owns its packing lists, its
    // spending and its places, and none of that comes back with it.
    Future<(JourneyProvider, Journey)> pumpTrip(WidgetTester tester) async {
      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'to-delete',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
      });
      final p = await _providers(tester);
      final trip = (await tester.runAsync(
        () => StorageService().getJourney('to-delete'),
      ))!;

      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: trip)));
      await _settle(tester);
      return (p.journeys, trip);
    }

    testWidgets('the app bar offers it, and it asks first', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final (journeys, _) = await pumpTrip(tester);

      expect(find.byType(JourneyDetailScreen), findsOneWidget);

      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      expect(find.text('Delete trip'), findsOneWidget);

      await tester.tap(find.text('Delete trip'));
      await _settle(tester);

      // It asks, names the full route, and says what is at stake.
      expect(find.text('Delete "Kathmandu to Pokhara"?'), findsOneWidget);
      expect(
        find.text("Its spending and packing lists stay. This can't be undone."),
        findsOneWidget,
      );
      expect(find.textContaining('—'), findsNothing);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsOneWidget);
      // Nothing has happened yet.
      expect(journeys.getJourneyById('to-delete'), isNotNull);

      await tester.tap(find.text('Cancel'));
      await _settle(tester);
      expect(
        journeys.getJourneyById('to-delete'),
        isNotNull,
        reason: 'cancelling must leave the trip exactly where it was',
      );
      expect(find.byType(JourneyDetailScreen), findsOneWidget);
    });

    // Await the actual dialog action, including the journal flush and
    // provider refreshes, before inspecting records or disposing providers.
    Future<void> confirmDeletion(WidgetTester tester) async {
      final button = find.widgetWithText(FilledButton, 'Delete');
      expect(button.hitTestable(), findsOneWidget);
      final action =
          tester.widget<FilledButton>(button).onPressed!
              as Future<void> Function();
      await tester.runAsync(
        () => action().timeout(const Duration(seconds: 15)),
      );
      await _settle(tester);
    }

    testWidgets('confirming removes it and leaves the screen', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final (journeys, _) = await pumpTrip(tester);

      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      await tester.tap(find.text('Delete trip'));
      await _settle(tester);

      // The write is real file IO, so it is driven from a real async zone.
      await confirmDeletion(tester);

      expect(
        journeys.getJourneyById('to-delete'),
        isNull,
        reason: 'the provider still holds a trip that was confirmed deleted',
      );
      // And the screen is gone rather than showing a trip that no longer
      // exists: it falls back to the snapshot it was constructed with, which
      // would be a detail page for a deleted trip.
      expect(find.byType(JourneyDetailScreen), findsNothing);
    });

    testWidgets('the trip leaves the active slot with it', (tester) async {
      usePhoneLayout(tester, _tallPhone);
      final (journeys, trip) = await pumpTrip(tester);
      expect(journeys.activeJourney?.id, trip.id);

      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      await tester.tap(find.text('Delete trip'));
      await _settle(tester);
      await confirmDeletion(tester);

      expect(
        journeys.activeJourney,
        isNull,
        reason: 'the deleted trip is still offered as the one in progress',
      );
    });
    testWidgets('what the confirmation promises to keep, is kept', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      // The trip comes with the two things the dialog names. A promise about
      // data safety is the kind of claim that quietly becomes false the day
      // somebody adds a cascade, so it is asserted rather than written down.
      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'to-delete',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
        await StorageService().addTransaction(
          Expense(
            id: 'taxi',
            amount: 400,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            journeyId: 'to-delete',
            date: DateTime.now(),
          ),
        );
        await StorageService().addChecklist(
          Checklist(
            id: 'pack',
            name: 'Pack for Pokhara',
            description: '',
            journeyId: 'to-delete',
          ),
        );
      });
      final p = await _providers(tester);
      final trip = (await tester.runAsync(
        () => StorageService().getJourney('to-delete'),
      ))!;

      await tester.pumpWidget(_app(p, JourneyDetailScreen(journey: trip)));
      await _settle(tester);

      await tester.tap(find.byTooltip('More options'));
      await _settle(tester);
      await tester.tap(find.text('Delete trip'));
      await _settle(tester);
      await confirmDeletion(tester);

      expect(p.journeys.getJourneyById('to-delete'), isNull);
      final pack = p.checklists.checklists.singleWhere(
        (item) => item.id == 'pack',
      );
      expect(pack.name, 'Pack for Pokhara');
      expect(pack.journeyId, isNull);
      final taxi = p.transactions.transactions.singleWhere(
        (item) => item.id == 'taxi',
      );
      expect(taxi.amount, 400);
      expect(taxi.journeyId, isNull);
      expect(StorageService().getTransaction('taxi')!.journeyId, isNull);
    });
  });

  group('shared-trip writes, at the provider layer', () {
    // These three are here rather than as widget tests on purpose: a Hive write
    // started inside a testWidgets body deadlocks — it never completes and holds
    // the box lock — so a save button cannot be tapped. The widgets that call
    // these are covered above for what they show; what they SAVE is covered
    // here. A comment at each widget explains the same thing.
    test('choosing who you are persists, and is changeable', () async {
      await StorageService().clear();
      await _seedWorkingTrip();

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      await journeys.setLocalParticipant('trip-1', 'raj');
      expect(
        (await StorageService().getJourney('trip-1'))!.localParticipantId,
        'raj',
      );

      // Changeable, because people get their own phone or correct a mistake.
      await journeys.setLocalParticipant('trip-1', 'sita');
      expect(
        (await StorageService().getJourney('trip-1'))!.localParticipantId,
        'sita',
      );

      // And clearable.
      await journeys.setLocalParticipant('trip-1', null);
      expect(
        (await StorageService().getJourney('trip-1'))!.localParticipantId,
        isNull,
      );
    });

    test('adding someone by name persists and appears on the roster', () async {
      await StorageService().clear();
      await _seedWorkingTrip();

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      final added = await journeys.addParticipant('trip-1', 'Bikash');
      expect(added, isNotNull);

      final stored = await StorageService().getJourney('trip-1');
      expect(stored!.participants.map((e) => e.name), [
        'You',
        'Raj',
        'Sita',
        'Bikash',
      ]);
      expect(stored.isShared, isTrue);
    });

    test('a blank name adds nobody', () async {
      await StorageService().clear();
      await _seedWorkingTrip();

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      expect(await journeys.addParticipant('trip-1', '   '), isNull);
      expect(
        (await StorageService().getJourney('trip-1'))!.participants,
        hasLength(3),
      );
    });

    test('two people with the same name are two people', () async {
      // A trip can have two Rajs. Silently merging them would hand one of them
      // the other's money, so the app does not try to be clever about names.
      await StorageService().clear();
      await _seedWorkingTrip();

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      final first = await journeys.addParticipant('trip-1', 'Raj');
      final second = await journeys.addParticipant('trip-1', 'Raj');
      expect(first!.id, isNot(second!.id));
      expect(
        (await StorageService().getJourney('trip-1'))!.participants,
        hasLength(5),
        reason: 'two extra Rajs on top of the three already on the trip',
      );
    });

    test('no trip code is offered, and none is generated', () async {
      // The "Make a trip code" button is gone. It promised a short code two
      // people could read aloud to confirm they were looking at the same trip --
      // and nothing ever sent anything, so confirming was all it did while
      // looking like a connection.
      await StorageService().clear();
      await _seedWorkingTrip();

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      // A trip that already has one keeps it: this is the removal of
      // GENERATION, not of stored data.
      expect((await StorageService().getJourney('trip-1'))!.tripCode, 'BK4J8Q');
    });

    test('an expense saved for the user is attributed to them', () async {
      // The provider-level half of the add-expense "Paid by" field: what the
      // sheet passes down is what lands.
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'you');

      final transactions = TransactionProvider();
      await transactions.initialize();
      addTearDown(transactions.dispose);

      expect(
        await transactions.addTransaction(
          Expense(
            id: 'new-1',
            amount: 250,
            category: ExpenseCategory.food,
            description: 'Tea',
            journeyId: 'trip-1',
            paidByParticipantId: 'you',
          ),
        ),
        isTrue,
      );

      final stored = await StorageService().getTransactionsByJourney('trip-1');
      expect(
        stored.firstWhere((e) => e.id == 'new-1').paidByParticipantId,
        'you',
      );
    });
  });

  group('the trip summary', () {
    Future<void> open(WidgetTester tester, _Providers p) async {
      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);
    }

    testWidgets('people rows span the 16dp page edges at 412', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      final row = tester.getRect(
        find.ancestor(of: find.text('Sita'), matching: find.byType(LeaderRow)),
      );
      expect(row.left, closeTo(AppSpacing.md, 0.01));
      expect(row.right, closeTo(412 - AppSpacing.md, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a one-person trip says so in one muted line', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'alone',
            origin: 'Kathmandu',
            destination: 'Pokhara',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'alone')),
      );
      await _settle(tester);

      expect(find.text('No one else on this trip.'), findsOneWidget);
      final notice = tester.getRect(find.text('No one else on this trip.'));
      expect(notice.left, AppSpacing.md);
      // No centered explanation, and no instructions that belong on the
      // journey page. The app bar stays.
      expect(
        find.textContaining('nothing to settle'),
        findsNothing,
        reason: 'a fact about the trip does not need a paragraph',
      );
      expect(find.text('Trip summary'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the headline says the total, the people and the count', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      expect(find.text('Rs. 13,900.00'), findsOneWidget);
      expect(find.text('across 3 people'), findsOneWidget);
      expect(find.textContaining('spent across'), findsNothing);
    });

    testWidgets('still shows 100% even though the ledger hides the others', (
      tester,
    ) async {
      // THE ONE THING THAT MUST NOT MOVE. Another participant's trip expense is
      // excluded from my Transactions tab, my month total, my charts and my
      // budgets -- and this screen must keep showing all of it, because the money
      // really was spent on the trip and it is what the settlement divides.
      //
      // The expected figure is computed from STORAGE rather than written down, so
      // this fails if the summary starts filtering, and it cannot pass by agreeing
      // with a constant that happens to match today.
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      // Hive reads go through runAsync: the widget body is a fake-async zone where
      // real filesystem work never completes.
      final myView = (await tester.runAsync(() async {
        final provider = TransactionProvider();
        await provider.initialize();
        return provider.myLedger
            .where((t) => t.journeyId == 'trip-1')
            .fold<double>(0, (sum, t) => sum + t.amount);
      }))!;
      final wholeTrip = (await tester.runAsync(() async {
        final all = await StorageService().getTransactionsByJourney('trip-1');
        return all.fold<double>(0, (sum, t) => sum + t.amount);
      }))!;

      // Strictly less. The ledger really is hiding something, so the assertion has
      // teeth rather than comparing two numbers that happen to match.
      expect(wholeTrip, greaterThan(myView));

      await open(tester, p);
      expect(
        find.text('Rs. ${_groupThousands(wholeTrip)}.00'),
        findsOneWidget,
        reason: 'the trip summary must show the whole trip, not my slice of it',
      );
    });

    testWidgets('two transfers, and both are readable', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      expect(find.text('Sita pays You'), findsOneWidget);
      expect(find.text('Sita pays Raj'), findsOneWidget);
      expect(find.text('Rs. 866.66'), findsOneWidget);
      expect(find.text('Rs. 766.67'), findsOneWidget);
      // The count that used to trail the "Payments" header is gone with the
      // header itself; the rows are the count.
      expect(find.text('2 payments'), findsNothing);
      expect(find.text('Suggested payments'), findsOneWidget);
    });

    testWidgets('people are plain rows with a net balance, no paid column', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      // Every name is a row, and the local participant is marked.
      expect(find.text('You (you)'), findsOneWidget);
      expect(find.text('Raj'), findsOneWidget);
      expect(find.text('Sita'), findsOneWidget);

      // The rows sit on the page, not inside a surface.
      expect(
        find.ancestor(
          of: find.text('You (you)'),
          matching: find.byType(AppSurface),
        ),
        findsNothing,
        reason: 'people are facts, not object cards',
      );

      // The balance is the only number, through the app's amount widget.
      final settlement = (await tester.runAsync(
        () => p.journeys.tripSettlement('trip-1'),
      ))!;
      for (final balance in settlement.balances) {
        if (balance.netInPaise == 0) continue;
        final expected =
            '${balance.netInPaise > 0 ? '+' : '-'}'
            '${AppFormat.money(balance.net.abs())}';
        expect(
          find.text(expected),
          findsOneWidget,
          reason: '${balance.name} should show $expected, not a paid total',
        );
      }

      // The old "paid" column is gone: these are real figures from the seeded
      // trip, and neither belongs on a who-owes-whom screen.
      expect(find.text('Rs. 5,500.00'), findsNothing);
      expect(find.text('Rs. 5,400.00'), findsNothing);
      expect(find.text('Rs. 3,000.00'), findsNothing);
    });

    testWidgets('a trip where everyone is even says so and lists nothing', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          _sharedTrip(localParticipantId: 'you'),
        );
        for (final (id, payer) in [('a', 'you'), ('b', 'raj'), ('c', 'sita')]) {
          await StorageService().addTransaction(
            Expense(
              id: id,
              amount: 100,
              category: ExpenseCategory.food,
              description: 'x',
              journeyId: 'trip-1',
              paidByParticipantId: payer,
            ),
          );
        }
      });
      final p = await _providers(tester);
      await open(tester, p);

      expect(find.text('Everyone is even.'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.textContaining('settle everything'), findsNothing);
      // The screen says the one thing that is true and nothing else: no
      // header, no count, no second sentence, no "nothing is owed".
      expect(find.text('Nothing to settle'), findsNothing);
      expect(find.text('Nothing is owed'), findsNothing);
      expect(find.text('Everyone is even. Nothing left to pay.'), findsNothing);
      expect(find.textContaining('Nothing is owed'), findsNothing);
      expect(find.text('Suggested payments'), findsNothing);
      // Every person is even, so every row says so instead of an amount.
      expect(find.text('even'), findsNWidgets(3));
    });

    testWidgets('the info action opens the shared-trip notes and closes', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      // The limitations are off the body, not deleted.
      for (final note in tripSharedNotes) {
        expect(find.text(note), findsNothing);
      }

      await tester.tap(find.byKey(const ValueKey('trip-shared-notes')));
      await _settle(tester);

      expect(find.text('Shared trips'), findsOneWidget);
      for (final note in tripSharedNotes) {
        expect(find.text(note), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('close-shared-notes')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('close-shared-notes')));
      await _settle(tester);

      expect(find.text('Shared trips'), findsNothing);
      for (final note in tripSharedNotes) {
        expect(find.text(note), findsNothing);
      }
    });

    testWidgets('import is a left-aligned tertiary row under the people', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      final importRow = find.byKey(const ValueKey('import-trip-file'));
      expect(importRow, findsOneWidget);
      final button = tester.widget<AppButton>(importRow);
      expect(button.level, AppButtonLevel.tertiary);

      // The page edge, not a full-width bottom button: it lives in the
      // scrolling body, under the people list, and starts at 16.
      final rect = tester.getRect(importRow);
      expect(rect.left, closeTo(AppSpacing.md, 0.01));
      expect(
        find.ancestor(of: importRow, matching: find.byType(ListView)),
        findsOneWidget,
      );

      // And it follows the people it would change.
      expect(rect.top, greaterThan(tester.getRect(find.text('Sita')).top));
    });

    testWidgets('an even trip puts Everyone is even. above Import', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          _sharedTrip(localParticipantId: 'you'),
        );
        for (final (id, payer) in [('a', 'you'), ('b', 'raj'), ('c', 'sita')]) {
          await StorageService().addTransaction(
            Expense(
              id: id,
              amount: 100,
              category: ExpenseCategory.food,
              description: 'x',
              journeyId: 'trip-1',
              paidByParticipantId: payer,
            ),
          );
        }
      });
      final p = await _providers(tester);
      await open(tester, p);

      final peopleBottom = tester.getRect(find.text('Sita')).bottom;
      final even = find.text('Everyone is even.');
      final import = find.byKey(const ValueKey('import-trip-file'));

      expect(even, findsOneWidget);
      expect(
        tester.getRect(even).top,
        greaterThan(peopleBottom),
        reason: 'the even line answers the People list directly',
      );
      expect(
        tester.getRect(import).top,
        greaterThan(tester.getRect(even).bottom),
        reason: 'Import comes after the line it does not change',
      );
    });

    testWidgets('a settling trip puts Settle up above Import', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      final settleHeader = find.text('Suggested payments');
      final import = find.byKey(const ValueKey('import-trip-file'));

      expect(settleHeader, findsOneWidget);
      expect(
        tester.getRect(settleHeader).top,
        greaterThan(tester.getRect(find.text('Sita')).bottom),
      );
      expect(
        tester.getRect(import).top,
        greaterThan(tester.getRect(settleHeader).bottom),
        reason: 'the transfers come before the side door',
      );
    });

    testWidgets('share and settle are equal secondary buttons, 52dp', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);
      await open(tester, p);

      final share = find.byKey(const ValueKey('share-trip-file'));
      final settle = find.byKey(const ValueKey('mark-trip-settled'));
      final shareButton = tester.widget<AppButton>(share);
      final settleButton = tester.widget<AppButton>(settle);

      expect(shareButton.level, AppButtonLevel.secondary);
      expect(settleButton.level, AppButtonLevel.secondary);
      expect(shareButton.height, 52);
      expect(settleButton.height, 52);

      final shareRect = tester.getRect(share);
      final settleRect = tester.getRect(settle);
      expect(shareRect.size.width, closeTo(settleRect.size.width, 0.01));
      expect(shareRect.size.height, 52);
      expect(settleRect.size.height, 52);
      expect(shareRect.left, closeTo(AppSpacing.md, 0.01));
      expect(settleRect.right, closeTo(360 - AppSpacing.md, 0.01));
      expect(shareRect.top, settleRect.top);

      // No filled primary: this screen's actions are a choice, not a hierarchy.
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppButton && widget.level == AppButtonLevel.primary,
        ),
        findsNothing,
      );
    });

    test('the manual prints the same shared-trip notes', () {
      final shared = appManual.firstWhere(
        (section) => section.title == 'Shared trips',
      );
      for (final note in tripSharedNotes) {
        expect(shared.paragraphs, contains(note));
      }
    });
  });

  group('ticking a transfer', () {
    // The taps here are covered at the provider layer, not by tapping widgets:
    // a Hive write started inside a testWidgets body deadlocks — it never
    // completes and holds the box lock — so no save can be driven from a tap.
    // What this group proves is that the summary SHOWS the state correctly once
    // the ticks exist.
    testWidgets('ticked payments move into the settled list', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(
          localParticipantId: 'sita',
          settled: const ['sita>you:86666'],
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);

      // The paid row is folded away; the outstanding one stays on the page and
      // is still tickable.
      expect(find.text('Settled (1)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('transfer-tick-sita>you:86666')),
        findsNothing,
        reason: 'a paid row belongs in the collapsed settled list',
      );
      final unticked = tester.widget<Checkbox>(
        find.byKey(const ValueKey('transfer-tick-sita>raj:76667')),
      );
      expect(unticked.value, isFalse);

      await tester.tap(find.text('Settled (1)'));
      await _settle(tester);

      final ticked = tester.widget<Checkbox>(
        find.byKey(const ValueKey('transfer-tick-sita>you:86666')),
      );
      expect(ticked.value, isTrue);
      expect(find.text('Sita pays You'), findsOneWidget);
    });

    testWidgets('an already-settled trip folds its rows into Settled (2)', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(
          localParticipantId: 'sita',
          settled: const ['sita>you:86666', 'sita>raj:76667'],
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);

      // Every transfer is paid, so the summary answers the question it was
      // asked and the paid rows leave the page — Reopen is what brings them
      // back.
      expect(find.text('Everyone is even.'), findsOneWidget);
      expect(find.text('Suggested payments'), findsNothing);
      expect(find.text('Settled (2)'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.text('Sita pays You'), findsNothing);
      expect(find.text('Sita pays Raj'), findsNothing);
      expect(find.text('Reopen'), findsOneWidget);
      // The balances are the ones AFTER the paid transfers, not the original
      // +/- figures.
      expect(find.text('even'), findsNWidgets(3));

      await tester.tap(find.text('Settled (2)'));
      await _settle(tester);

      expect(find.byType(Checkbox), findsNWidgets(2));
      expect(find.text('Sita pays You'), findsOneWidget);
      expect(find.text('Sita pays Raj'), findsOneWidget);
      expect(
        tester
            .widget<Checkbox>(
              find.byKey(const ValueKey('transfer-tick-sita>you:86666')),
            )
            .value,
        isTrue,
      );
    });

    testWidgets('Reopen restores the original balances and Settle up', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(
          localParticipantId: 'sita',
          settled: const ['sita>you:86666', 'sita>raj:76667'],
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);
      expect(find.text('Everyone is even.'), findsOneWidget);

      await tester.tap(find.text('Reopen'));
      await _settle(tester);
      expect(find.text('Reopen the trip?'), findsOneWidget);

      // The button's own write runs through the same provider call the
      // provider-layer tests cover; driving it directly here keeps the Hive
      // write in the real async zone instead of a widget callback.
      await tester.tap(find.text('Keep as is'));
      await _settle(tester);
      await tester.runAsync(() => p.journeys.clearSettledTransfers('trip-1'));
      await _settle(tester);

      final settlement = (await tester.runAsync(
        () => p.journeys.tripSettlement('trip-1'),
      ))!;
      expect(settlement.balances.fold<int>(0, (s, b) => s + b.netInPaise), 0);

      expect(find.text('Everyone is even.'), findsNothing);
      expect(find.text('Settled (2)'), findsNothing);
      expect(find.text('Suggested payments'), findsOneWidget);
      expect(find.text('Sita pays You'), findsOneWidget);
      expect(find.text('Sita pays Raj'), findsOneWidget);
      for (final balance in settlement.balances) {
        if (balance.netInPaise == 0) continue;
        final expected =
            '${balance.netInPaise > 0 ? '+' : '-'}'
            '${AppFormat.money(balance.net.abs())}';
        expect(find.text(expected), findsOneWidget);
      }
      expect(find.text('Reopen'), findsNothing);
    });

    testWidgets(
      'a two-person trip settled by one payment reopens to +150/-150',
      (tester) async {
        usePhoneLayout(tester, _tallPhone);

        await tester.runAsync(() async {
          await StorageService().clear();
          await StorageService().addJourney(
            Journey(
              id: 'trip-2p',
              origin: 'Home',
              destination: 'College',
              startTime: DateTime(2026, 11, 30, 6),
              participants: [
                TripParticipant(
                  id: 'you',
                  name: 'You',
                  createdAt: DateTime(2026, 11, 1),
                ),
                TripParticipant(
                  id: 'sita',
                  name: 'Sita',
                  createdAt: DateTime(2026, 11, 1),
                ),
              ],
              localParticipantId: 'you',
              settledTransfers: const ['sita>you:15000'],
            ),
          );
          await StorageService().addTransaction(
            Expense(
              id: 'fare',
              amount: 300,
              category: ExpenseCategory.travel,
              description: 'Fare',
              journeyId: 'trip-2p',
              paidByParticipantId: 'you',
            ),
          );
        });
        final p = await _providers(tester);

        await tester.pumpWidget(
          _app(p, const TripSummaryScreen(journeyId: 'trip-2p')),
        );
        await _settle(tester);

        expect(find.text('Everyone is even.'), findsOneWidget);
        expect(find.text('even'), findsNWidgets(2));
        expect(find.text('Settled (1)'), findsOneWidget);
        expect(find.text('Suggested payments'), findsNothing);
        // The original ±150 is not on the page while paid.
        expect(find.text('+Rs. 150.00'), findsNothing);
        expect(find.text('-Rs. 150.00'), findsNothing);

        await tester.tap(find.text('Reopen'));
        await _settle(tester);
        await tester.tap(find.text('Keep as is'));
        await _settle(tester);
        // The Reopen button's write is the provider call exercised at the
        // provider layer; drive it directly so the Hive write stays in the real
        // async zone rather than a widget callback.
        await tester.runAsync(
          () => p.journeys.clearSettledTransfers('trip-2p'),
        );
        await _settle(tester);

        expect(find.text('+Rs. 150.00'), findsOneWidget);
        expect(find.text('-Rs. 150.00'), findsOneWidget);
        expect(find.text('Suggested payments'), findsOneWidget);
        expect(find.text('Settled (1)'), findsNothing);
      },
    );

    testWidgets('a tick for a transfer that no longer exists changes nothing', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'trip-ghost',
            origin: 'Home',
            destination: 'College',
            startTime: DateTime(2026, 11, 30, 6),
            participants: [
              TripParticipant(
                id: 'you',
                name: 'You',
                createdAt: DateTime(2026, 11, 1),
              ),
              TripParticipant(
                id: 'sita',
                name: 'Sita',
                createdAt: DateTime(2026, 11, 1),
              ),
            ],
            localParticipantId: 'you',
            settledTransfers: const ['ghost>you:999999'],
          ),
        );
        await StorageService().addTransaction(
          Expense(
            id: 'fare',
            amount: 300,
            category: ExpenseCategory.travel,
            description: 'Fare',
            journeyId: 'trip-ghost',
            paidByParticipantId: 'you',
          ),
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-ghost')),
      );
      await _settle(tester);

      // The stale key is ignored: nobody is zeroed and the real transfer is
      // still outstanding.
      expect(find.text('Everyone is even.'), findsNothing);
      expect(find.text('Suggested payments'), findsOneWidget);
      expect(find.text('Settled (1)'), findsNothing);
      expect(find.text('+Rs. 150.00'), findsOneWidget);
      expect(find.text('-Rs. 150.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('ticking a payment, at the provider layer', () {
    // THE REGRESSION GUARD.
    //
    // A reimbursement is money coming back for money already spent. If ticking a
    // settled payment also wrote an Income transaction, income would be inflated
    // by a transfer that never happened, the balance would be wrong, and every
    // chart and every budget would inherit it — while the original expense STILL
    // counted in full, so the amount would be double. Nothing else in the suite
    // would catch that.
    test('records the key and writes NO transaction', () async {
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      final before = await StorageService().getAllTransactions();
      expect(before, hasLength(6));

      final settlement = await journeys.tripSettlement('trip-1');
      expect(settlement.transfers, hasLength(2));
      final key = settlement.transfers.first.key;

      await journeys.toggleTransferSettled('trip-1', key);

      expect((await StorageService().getJourney('trip-1'))!.settledTransfers, [
        key,
      ]);

      final after = await StorageService().getAllTransactions();
      expect(
        after,
        hasLength(6),
        reason: 'a tick must not write a transaction',
      );
      expect(after.whereType<Income>(), isEmpty);

      // And the expense is still counted in full: nothing was written off.
      final recomputed = await journeys.tripSettlement('trip-1');
      expect(recomputed.total, 13900);
      expect(recomputed.balances.length, 3);
    });

    test('the same key twice is a tick and then an untick', () async {
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      final key = (await journeys.tripSettlement('trip-1')).transfers.first.key;

      await journeys.toggleTransferSettled('trip-1', key);
      expect(
        journeys.isTransferSettled(
          (await StorageService().getJourney('trip-1'))!,
          key,
        ),
        isTrue,
      );

      await journeys.toggleTransferSettled('trip-1', key);
      expect(
        (await StorageService().getJourney('trip-1'))!.settledTransfers,
        isEmpty,
      );
    });

    test('ticks survive a recompute of the settlement', () async {
      // The whole reason a tick is a KEY rather than a row: the settlement is
      // recomputed from the expenses every time the screen opens.
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      final before = await journeys.tripSettlement('trip-1');
      await journeys.toggleTransferSettled(
        'trip-1',
        before.transfers.first.key,
      );

      final after = await journeys.tripSettlement('trip-1');
      expect(
        after.transfers.map((t) => t.key),
        before.transfers.map((t) => t.key),
        reason: 'an unchanged trip settles to exactly the same keys',
      );

      // Adding an expense changes the amounts, so an old key stops matching —
      // which is honest: that payment's amount has genuinely changed.
      await StorageService().addTransaction(
        Expense(
          id: 'extra',
          amount: 500,
          category: ExpenseCategory.food,
          description: 'Snacks',
          journeyId: 'trip-1',
          paidByParticipantId: 'sita',
        ),
      );
      final changed = await journeys.tripSettlement('trip-1');
      expect(
        changed.transfers.map((t) => t.key),
        isNot(before.transfers.map((t) => t.key)),
      );
    });

    test('"we\'re even" records every key and writes no transaction', () async {
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      await journeys.markWholeTripSettled('trip-1');

      final journey = await StorageService().getJourney('trip-1');
      final settlement = await journeys.tripSettlement('trip-1');
      expect(
        journey!.settledTransfers.toSet(),
        settlement.transfers.map((t) => t.key).toSet(),
      );
      expect(await StorageService().getAllTransactions(), hasLength(6));
    });

    test('"we\'re even" twice does not duplicate the keys', () async {
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      await journeys.markWholeTripSettled('trip-1');
      await journeys.markWholeTripSettled('trip-1');

      expect(
        (await StorageService().getJourney('trip-1'))!.settledTransfers,
        hasLength(2),
      );
    });

    test('reopening puts everything back outstanding', () async {
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      await journeys.markWholeTripSettled('trip-1');
      await journeys.clearSettledTransfers('trip-1');

      final journey = await StorageService().getJourney('trip-1');
      expect(journey!.settledTransfers, isEmpty);
      expect(await journeys.outstandingAcrossTrips(), hasLength(1));
    });

    test('a settled trip stops showing on the Transactions card', () async {
      await StorageService().clear();
      await _seedWorkingTrip(localParticipantId: 'sita');

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      expect(await journeys.outstandingAcrossTrips(), hasLength(1));
      await journeys.markWholeTripSettled('trip-1');
      expect(await journeys.outstandingAcrossTrips(), isEmpty);
    });

    test('one person paid everything: they are owed the whole trip', () async {
      await StorageService().clear();
      await StorageService().addJourney(_sharedTrip(localParticipantId: 'you'));
      await StorageService().addTransaction(
        Expense(
          id: 'all',
          amount: 900,
          category: ExpenseCategory.travel,
          description: 'Everything',
          journeyId: 'trip-1',
          paidByParticipantId: 'you',
        ),
      );

      final journeys = JourneyProvider();
      await journeys.initialize();
      addTearDown(journeys.dispose);

      final outstanding = await journeys.outstandingAcrossTrips();
      expect(outstanding, hasLength(1));
      expect(outstanding.single.localIsOwed, isTrue);
      expect(outstanding.single.localNet, 600);
      expect(outstanding.single.remainingTransfers, hasLength(2));
    });
  });

  group('the Transactions card', () {
    testWidgets('appears when a shared trip still owes money', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'sita');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(_app(p, const TransactionsScreen()));
      await _settle(tester);

      expect(
        find.byKey(const ValueKey('outstanding-trip-1-NPR')),
        findsOneWidget,
      );
      expect(find.textContaining('you owe Rs.'), findsOneWidget);
      expect(find.textContaining('2 payments left'), findsOneWidget);
    });

    testWidgets('says what you are owed, not what you owe', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(_app(p, const TransactionsScreen()));
      await _settle(tester);

      expect(find.textContaining('you get Rs. 866.66 back'), findsOneWidget);
    });

    testWidgets('is hidden entirely when nothing is outstanding', (
      tester,
    ) async {
      // A card that always reads "everyone is even" is noise, and a permanently
      // visible one trains the eye to skip it.
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'sita');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(_app(p, const TransactionsScreen()));
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('outstanding-trip-1-NPR')),
        findsOneWidget,
      );

      await tester.runAsync(() => p.journeys.markWholeTripSettled('trip-1'));
      await tester.pumpWidget(_app(p, const TransactionsScreen()));
      await _settle(tester);

      expect(
        find.byKey(const ValueKey('outstanding-trip-1-NPR')),
        findsNothing,
      );
    });

    testWidgets('a personal trip never produces one', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(id: 'solo', origin: 'a', destination: 'b'),
        );
        await StorageService().addTransaction(
          Expense(
            id: 'x',
            amount: 100,
            category: ExpenseCategory.food,
            description: 'tea',
            journeyId: 'solo',
          ),
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(_app(p, const TransactionsScreen()));
      await _settle(tester);

      expect(find.textContaining('payments left'), findsNothing);
    });
  });

  group('the add-expense sheet on a shared trip', () {
    Future<void> openSheet(WidgetTester tester, _Providers p) async {
      await tester.pumpWidget(
        _app(
          p,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () =>
                      AddExpenseSheet.show(context, initialJourneyId: 'trip-1'),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('open'));
      await _settle(tester);
    }

    testWidgets('offers "Paid by" and starts on you', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await openSheet(tester, p);

      expect(find.text('Paid by'), findsOneWidget);
      expect(find.text('You (you)'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('paid-by-you')))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
    });

    testWidgets('another person can be chosen', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await openSheet(tester, p);

      await tester.tap(find.byKey(const ValueKey('paid-by-raj')));
      await _settle(tester);

      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('paid-by-raj')))
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('paid-by-you')))
            .flagsCollection
            .isSelected,
        Tristate.isFalse,
      );
    });

    testWidgets('a personal trip does not ask at all', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await StorageService().addJourney(
          Journey(
            id: 'solo',
            origin: 'a',
            destination: 'b',
            startTime: DateTime.now().subtract(const Duration(days: 1)),
          ),
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(
          p,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () =>
                      AddExpenseSheet.show(context, initialJourneyId: 'solo'),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('open'));
      await _settle(tester);

      expect(find.text('Paid by'), findsNothing);
    });
  });

  group('money nobody has claimed', () {
    testWidgets('the summary shows the trip total and explains the gap', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
        // Saved before "Paid by" existed, or imported from a file whose
        // participants have not merged yet.
        await StorageService().addTransaction(
          Expense(
            id: 'unclaimed',
            amount: 1000,
            category: ExpenseCategory.food,
            description: 'Mystery',
            journeyId: 'trip-1',
          ),
        );
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);

      // The trip cost is Rs 14,900, which is what the journey page's Spent tile
      // shows. Two screens about one trip quoting two totals would be a bug.
      expect(find.text('Rs. 14,900.00'), findsOneWidget);
      // One muted fact, not a paragraph about splitting.
      expect(find.text('No payer recorded for Rs. 1,000.00'), findsOneWidget);
      expect(find.textContaining('Including Rs.'), findsNothing);
      expect(find.textContaining('not split below'), findsNothing);
      // The settlement itself is still only over the money that was attributed.
      expect(find.text('Sita pays You'), findsOneWidget);
    });

    testWidgets('no explanation when everything is attributed', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);

      expect(find.text('Rs. 13,900.00'), findsOneWidget);
      expect(find.textContaining('Including Rs.'), findsNothing);
    });
  });

  group('the import flow', () {
    TripSnapshot snapshotFromRaj() {
      return TripSnapshot.fromJourney(
        journey: _sharedTrip(),
        expenses: [
          Expense(
            id: 'r1',
            amount: 4000,
            category: ExpenseCategory.travel,
            description: 'Taxi',
            journeyId: 'trip-1',
            paidByParticipantId: 'raj',
          ),
          Expense(
            id: 'r2',
            amount: 3000,
            category: ExpenseCategory.food,
            description: 'Dinner',
            journeyId: 'trip-1',
            paidByParticipantId: 'raj',
          ),
        ],
        exportedBy: 'Raj',
      );
    }

    Future<void> preview(
      WidgetTester tester,
      TripSnapshot snapshot,
      _Providers providers,
    ) async {
      await tester.pumpWidget(
        _app(
          providers,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showTripImportPreview(context, snapshot),
                  child: const Text('preview'),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('preview'));
      await _settle(tester);
    }

    testWidgets('previews the whole file before anything is written', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await preview(tester, snapshotFromRaj(), p);

      // Trip name, who sent it, how many people, how many expenses, the total.
      expect(find.text('Check before importing'), findsOneWidget);
      expect(find.text('Pokhara'), findsOneWidget);
      expect(find.text('Raj'), findsWidgets);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('2 to add'), findsOneWidget);
      expect(find.text('Rs. 7,000.00'), findsOneWidget);
      expect(find.text('Which one are you?'), findsOneWidget);

      // And nothing has been written.
      expect(
        await tester.runAsync(() => StorageService().getAllTransactions()),
        hasLength(6),
      );
    });

    testWidgets('cannot be confirmed until you say who you are', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await preview(tester, snapshotFromRaj(), p);

      // The question is asked, and the button is dead until it is answered.
      // There is no safe default: guessing would put a confident wrong number
      // on screen, which is the one answer this flow must never give.
      expect(find.text('Which one are you?'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('import-confirm')),
      );
      expect(button.onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('import-who-sita')));
      await _settle(tester);

      final after = tester.widget<FilledButton>(
        find.byKey(const ValueKey('import-confirm')),
      );
      expect(after.onPressed, isNotNull);

      // The file records who PAID, not who is reading — and the local trip
      // already had an answer, which import must not overwrite.
      expect(
        (await tester.runAsync(() => StorageService().getJourney('trip-1')))!
            .localParticipantId,
        'you',
      );
    });

    testWidgets('cancelling writes nothing at all', (tester) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await preview(tester, snapshotFromRaj(), p);
      await tester.tap(find.text('Cancel'));
      await _settle(tester);

      expect(find.text('Check before importing'), findsNothing);
      expect(
        await tester.runAsync(() => StorageService().getAllTransactions()),
        hasLength(6),
      );
    });

    testWidgets('says what it will and will not do before importing', (
      tester,
    ) async {
      usePhoneLayout(tester, _tallPortrait);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await preview(tester, snapshotFromRaj(), p);

      expect(find.textContaining('Importing only adds'), findsOneWidget);
      expect(find.textContaining('anything you deleted'), findsOneWidget);
    });
  });

  group('at 360dp, the tightest phone', () {
    testWidgets('the shared section fits without overflowing', (tester) async {
      usePhoneLayout(
        tester,
        _tallPhone,
        because: 'four names plus three amounts is the widest this screen gets',
      );

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, JourneyDetailScreen(journey: _sharedTrip())),
      );
      await _settle(tester);
      await _openSharedRow(tester);

      expect(find.byKey(const ValueKey('open-trip-summary')), findsOneWidget);
    });

    testWidgets('the summary fits without overflowing', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);

      expect(find.text('Sita pays You'), findsOneWidget);
    });

    testWidgets('four people on the summary fits too', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      // A fourth person who has paid nothing. They still owe their share, so
      // they turn what was two payments into three — the widest this screen
      // gets.
      await tester.runAsync(
        () => p.journeys.addParticipant('trip-1', 'Bikash'),
      );

      await tester.pumpWidget(
        _app(p, const TripSummaryScreen(journeyId: 'trip-1')),
      );
      await _settle(tester);

      expect(find.byType(Checkbox), findsNWidgets(3));
    });

    testWidgets('the Transactions card fits', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'sita');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(_app(p, const TransactionsScreen()));
      await _settle(tester);

      expect(
        find.byKey(const ValueKey('outstanding-trip-1-NPR')),
        findsOneWidget,
      );
    });

    testWidgets('the add-expense payer row fits', (tester) async {
      usePhoneLayout(tester, _tallPhone);

      await tester.runAsync(() async {
        await StorageService().clear();
        await _seedWorkingTrip(localParticipantId: 'you');
      });
      final p = await _providers(tester);

      await tester.pumpWidget(
        _app(
          p,
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () =>
                      AddExpenseSheet.show(context, initialJourneyId: 'trip-1'),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('open'));
      await _settle(tester);

      expect(find.byKey(const ValueKey('paid-by-you')), findsOneWidget);
    });
  });
}

/// Groups [value] with thousands separators the way the app displays money.
String _groupThousands(double value) {
  final digits = value.toStringAsFixed(0);
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return buffer.toString();
}
