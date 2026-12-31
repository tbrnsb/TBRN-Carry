// A6: the New journey form refuses to start twice, or to go nowhere.
//
// Two guards live here: a route whose From and To are the same place (an
// inline error, nothing starts), and a second journey while one is RUNNING (a
// sheet that either ends the old trip and starts the new one, or cancels). An
// upcoming journey is not running, so it never blocks.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Taps something whose handler writes to Hive, from the real async zone.
Future<void> tapWriting(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 900));
  });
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

  Widget formApp(JourneyProvider journeys, Journey draft) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: AddJourneyScreen(draft: draft),
      ),
    );
  }

  Future<Journey> seedDraft(
    WidgetTester tester,
    JourneyProvider journeys, {
    String origin = 'Kathmandu',
    String destination = 'Pokhara',
  }) async {
    final draft = await tester.runAsync(() async {
      await journeys.loadJourneys();
      return journeys.createDraft(destination: destination, origin: origin);
    });
    return draft!;
  }

  Future<Journey> seedRunning(
    WidgetTester tester,
    JourneyProvider journeys,
  ) async {
    final journey = await tester.runAsync(() async {
      await journeys.loadJourneys();
      return journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        plannedStart: DateTime.now().subtract(const Duration(hours: 1)),
      );
    });
    return journey!;
  }

  Future<Journey> seedUpcoming(
    WidgetTester tester,
    JourneyProvider journeys,
  ) async {
    final journey = await tester.runAsync(() async {
      await journeys.loadJourneys();
      return journeys.startJourney(
        origin: 'Kathmandu',
        destination: 'Pokhara',
        plannedStart: DateTime.now().add(const Duration(days: 1)),
      );
    });
    return journey!;
  }

  testWidgets('the same From and To puts an inline error under To and starts '
      'nothing', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(
      tester,
      journeys,
      origin: 'Kathmandu',
      destination: 'Kathmandu',
    );

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('start-journey')));
    await settleUi(tester);

    final toError = find.byKey(const ValueKey('journey-destination-error'));
    expect(toError, findsOneWidget);
    expect(find.text('Pick a different destination'), findsOneWidget);
    expect(
      tester.getRect(toError).top,
      greaterThanOrEqualTo(
        tester
            .getRect(find.byKey(const ValueKey('journey-destination')))
            .bottom,
      ),
    );
    // Nothing started: the record is still the draft the form opened.
    expect(journeys.journeys, isEmpty);
    expect(journeys.drafts.single.isDraft, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a running journey shows the in-progress sheet', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final running = await seedRunning(tester, journeys);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('start-journey')));
    await settleUi(tester);

    expect(find.text('You already have a journey in progress'), findsOneWidget);
    expect(find.text('End it and start this'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    // The old trip is still running; the draft has not been converted.
    expect(journeys.activeJourney?.id, running.id);
    expect(journeys.drafts, hasLength(1));
    expect(journeys.journeys, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cancel keeps exactly the one active journey', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final running = await seedRunning(tester, journeys);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('journey-title')),
      'Bus to Pokhara',
    );
    // Cancelling the sheet now saves the last edit. Start in the real async
    // zone so the Hive write can finish after the sheet returns its result.
    final saved = await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('start-journey')));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('cancel-active-start')));
      await settleUi(tester);
      return StorageService().getJourney(draft.id);
    });
    await settleUi(tester);

    expect(saved?.customTitle, 'Bus to Pokhara');

    expect(find.text('You already have a journey in progress'), findsNothing);
    expect(journeys.journeys, hasLength(1));
    expect(journeys.journeys.single.id, running.id);
    expect(journeys.journeys.single.completed, isFalse);
    expect(journeys.activeJourney?.id, running.id);
    expect(journeys.drafts.single.id, draft.id);
    // Still on the form, so the reader can change their mind.
    expect(find.byKey(const ValueKey('start-journey')), findsOneWidget);
  });

  testWidgets('End it completes the old trip and starts the new one', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final running = await seedRunning(tester, journeys);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tester.runAsync(() async {
      // Start inside the real zone so its continuation (the sheet's answer,
      // then two writes) never falls back into the fake-async zone.
      await tester.tap(find.byKey(const ValueKey('start-journey')));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await tester.tap(find.byKey(const ValueKey('end-active-and-start')));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    });
    await settleUi(tester);

    final old = journeys.getJourneyById(running.id)!;
    expect(old.completed, isTrue);
    expect(old.endTime, isNotNull);

    final started = journeys.journeys.where((j) => j.id != running.id).single;
    expect(started.isDraft, isFalse);
    expect(journeys.activeJourney?.id, started.id);
    expect(journeys.drafts, isEmpty);
    expect(journeys.journeys, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an upcoming journey never blocks a new start', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final upcoming = await seedUpcoming(tester, journeys);
    expect(upcoming.status, JourneyStatus.upcoming);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tapWriting(tester, find.byKey(const ValueKey('start-journey')));

    expect(find.text('You already have a journey in progress'), findsNothing);
    final started = journeys.journeys.where((j) => j.id != upcoming.id).single;
    expect(started.isDraft, isFalse);
    expect(journeys.activeJourney?.id, started.id);
    expect(journeys.drafts, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
