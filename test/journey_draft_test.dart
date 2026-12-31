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
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

JourneyProvider newJourneyProvider() {
  final provider = JourneyProvider();
  addTearDown(provider.dispose);
  return provider;
}

ChecklistProvider newChecklistProvider() {
  final provider = ChecklistProvider();
  addTearDown(provider.dispose);
  return provider;
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('the draft model', () {
    test('the flag round-trips, and an old record is not a draft', () {
      final draft = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        isDraft: true,
      );
      expect(Journey.fromJson(draft.toJson()).isDraft, isTrue);

      // Every trip written before drafts existed was a real trip. Reading a
      // missing key as "draft" would hide it from every list in the app.
      final legacy = draft.toJson()..remove('isDraft');
      expect(Journey.fromJson(legacy).isDraft, isFalse);
    });

    test('status is draft before every other state', () {
      final draft = Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        isDraft: true,
        startTime: DateTime.now().subtract(const Duration(days: 2)),
        endTime: DateTime.now().subtract(const Duration(days: 1)),
        completed: true,
      );
      expect(draft.status, JourneyStatus.draft);
      expect(draft.status.label, 'Draft');
      expect(draft.durationMinutes, 0);
    });

    test('the title waits for a typed endpoint', () {
      final draft = Journey(isDraft: true);
      expect(draft.title, 'Untitled journey');

      expect(draft.copyWith(destination: 'Pokhara').title, 'Pokhara');
      expect(draft.copyWith(origin: 'Kathmandu').title, 'Kathmandu');

      // Typing a place and deleting it is not a destination either.
      expect(
        draft.copyWith(destination: 'Pokhara').copyWith(destination: '').title,
        'Untitled journey',
      );
    });

    test('the empty predicate sees every field the form can write', () {
      final empty = Journey(isDraft: true);
      expect(empty.isEmptyDraft, isTrue);
      expect(
        empty
            .copyWith(startTime: empty.createdAt.add(const Duration(hours: 1)))
            .isEmptyDraft,
        isFalse,
      );
      expect(empty.copyWith(startReminderEnabled: true).isEmptyDraft, isFalse);

      expect(empty.copyWith(destination: 'Pokhara').isEmptyDraft, isFalse);
      expect(empty.copyWith(origin: 'Kathmandu').isEmptyDraft, isFalse);
      expect(empty.copyWith(notes: 'Ferry at six').isEmptyDraft, isFalse);
      expect(empty.copyWith(items: ['Boots']).isEmptyDraft, isFalse);
      expect(
        empty
            .copyWith(
              plannedEndTime: DateTime.now().add(const Duration(days: 1)),
            )
            .isEmptyDraft,
        isFalse,
      );
      expect(empty.copyWith(isDraft: false).isEmptyDraft, isFalse);
    });
  });

  group('a draft is saved and reloaded', () {
    test('the text survives a provider reconstruction', () async {
      final first = newJourneyProvider();
      await first.loadJourneys();
      final draft = await first.createDraft(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        notes: 'Ferry at six',
      );
      await first.saveDraft(draft.copyWith(items: ['Boots']));

      // A new provider over the same box is the "app was killed" case.
      final second = newJourneyProvider();
      await second.loadJourneys();

      final restored = second.drafts.single;
      expect(restored.id, draft.id);
      expect(restored.destination, 'Pokhara');
      expect(restored.origin, 'Kathmandu');
      expect(restored.notes, 'Ferry at six');
      expect(restored.items, ['Boots']);
      expect(restored.isDraft, isTrue);
    });

    test('the list is most recently edited first', () async {
      final provider = newJourneyProvider();
      await provider.loadJourneys();
      final older = await provider.createDraft(destination: 'Older');
      final newer = await provider.createDraft(destination: 'Newer');

      // copyWith stamps updatedAt, which is the sort key.
      await provider.saveDraft(older.copyWith(notes: 'touched'));
      expect(provider.drafts.map((d) => d.id), [older.id, newer.id]);
    });
  });

  group('a draft is not a journey yet', () {
    test('it is excluded from every trip aggregate', () async {
      final provider = newJourneyProvider();
      await provider.loadJourneys();
      await provider.createDraft(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        items: ['Boots'],
        plannedEnd: DateTime.now().add(const Duration(days: 3)),
      );

      expect(provider.journeys, isEmpty);
      expect(provider.activeJourney, isNull);
      expect(provider.totalJourneys, 0);
      expect(provider.completedJourneys, 0);
      expect(provider.totalPackedItems, 0);
      expect(provider.averageJourneyMinutes, 0);
      expect(provider.smartReminders, isEmpty);
      expect(provider.getMonthlySummary(DateTime.now())['totalTrips'], 0);
      expect(provider.buildShareSummaryText(), isNot(contains('Pokhara')));
      // The editor can still find it.
      expect(provider.getJourneyById(provider.drafts.single.id), isNotNull);
    });

    test(
      'discarding a draft unlinks the pack and keeps its items after reload',
      () async {
        final journeys = newJourneyProvider();
        final checklists = newChecklistProvider();
        await journeys.loadJourneys();
        await checklists.initialize();

        final draft = await journeys.createDraft(destination: 'Pokhara');
        await checklists.addChecklist(
          Checklist(
            name: 'Pack for Pokhara',
            description: '',
            journeyId: draft.id,
          ),
        );

        final pack = checklists.getChecklistsForJourney(draft.id).single;
        await checklists.addItemToChecklist(
          pack.id,
          ChecklistItem(
            checklistId: pack.id,
            name: 'Passport',
            isChecked: true,
          ),
        );
        expect(
          await journeys.discardDraft(draft.id, checklists: checklists),
          isTrue,
        );
        final again = await StorageService().getChecklist(pack.id);
        expect(again!.journeyId, isNull);
        expect(again.items.single.name, 'Passport');
        expect(again.items.single.isChecked, isTrue);
        expect(journeys.getJourneyById(draft.id), isNull);
        expect(journeys.drafts, isEmpty);
        expect(checklists.getChecklistsForJourney(draft.id), isEmpty);
      },
    );
  });

  group('starting a draft', () {
    test('converts it and creates exactly one checklist', () async {
      final journeys = newJourneyProvider();
      final checklists = newChecklistProvider();
      await journeys.loadJourneys();
      await checklists.initialize();

      final draft = await journeys.createDraft(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        items: ['Boots', 'Tent'],
        plannedStart: DateTime.now().subtract(const Duration(hours: 2)),
      );

      final started = await journeys.startDraft(
        draft.id,
        checklists: checklists,
      );

      expect(started, isNotNull);
      expect(started!.isDraft, isFalse);
      expect(started.status, JourneyStatus.active);
      expect(journeys.drafts, isEmpty);
      expect(journeys.journeys.single.id, draft.id);

      final lists = checklists.getChecklistsForJourney(draft.id);
      expect(lists.length, 1);
      expect(lists.single.items.map((i) => i.name), ['Boots', 'Tent']);

      // Starting again is a no-op, so a double-tap cannot mint a second list.
      expect(
        await journeys.startDraft(draft.id, checklists: checklists),
        isNull,
      );
      expect(checklists.getChecklistsForJourney(draft.id).length, 1);
    });

    test('a start and end both in the past is a completed trip', () async {
      final journeys = newJourneyProvider();
      await journeys.loadJourneys();
      final start = DateTime.now().subtract(const Duration(days: 3));
      final end = DateTime.now().subtract(const Duration(days: 2));
      final draft = await journeys.createDraft(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        plannedStart: start,
        plannedEnd: end,
      );

      final started = await journeys.startDraft(draft.id);

      expect(started!.status, JourneyStatus.completed);
      expect(started.endTime, end);
      expect(started.plannedEndTime, end);
    });

    test('an end still to come is planned, not actual', () async {
      final journeys = newJourneyProvider();
      await journeys.loadJourneys();
      final start = DateTime.now().add(const Duration(days: 1));
      final end = start.add(const Duration(days: 3));
      final draft = await journeys.createDraft(
        destination: 'Mustang',
        origin: 'Pokhara',
        plannedStart: start,
        plannedEnd: end,
      );

      final started = await journeys.startDraft(draft.id);

      expect(started!.status, JourneyStatus.upcoming);
      expect(started.endTime, isNull);
      expect(started.plannedEndTime, end);
    });

    test('a start nobody picked means now', () async {
      final journeys = newJourneyProvider();
      await journeys.loadJourneys();
      final draft = await journeys.createDraft(
        destination: 'Pokhara',
        origin: 'Kathmandu',
      );

      // The draft was created a moment ago; an abandoned plan must not be
      // filed as a trip that began whenever the form happened to open.
      final before = DateTime.now();
      final started = await journeys.startDraft(draft.id);

      expect(started!.status, JourneyStatus.active);
      expect(
        started.startTime.isBefore(before.subtract(const Duration(seconds: 2))),
        isFalse,
      );
    });

    test('no items means no checklist', () async {
      final journeys = newJourneyProvider();
      final checklists = newChecklistProvider();
      await journeys.loadJourneys();
      await checklists.initialize();

      final draft = await journeys.createDraft(
        destination: 'Pokhara',
        origin: 'Kathmandu',
      );
      await journeys.startDraft(draft.id, checklists: checklists);

      expect(checklists.getChecklistsForJourney(draft.id), isEmpty);
    });
  });

  group('the Journeys tab', () {
    Future<JourneyProvider> providerWithDraft(WidgetTester tester) async {
      final provider = newJourneyProvider();
      await tester.runAsync(() async {
        await provider.loadJourneys();
        await provider.createDraft(destination: 'Pokhara', origin: 'Kathmandu');
      });
      return provider;
    }

    Widget app(JourneyProvider journeys) {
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
          home: const JourneysScreen(),
        ),
      );
    }

    testWidgets('shows a collapsed Drafts section with a Continue action', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await providerWithDraft(tester);
      final draft = journeys.drafts.single;

      await tester.pumpWidget(app(journeys));
      await settleUi(tester);

      // Collapsed by default: the header says how many, the chevron says it
      // opens, and the rows are not on screen yet.
      expect(find.text('Drafts (1)'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('drafts-toggle'))).dy,
        closeTo(tester.getBottomLeft(find.byType(AppBar)).dy, 1),
        reason: 'No section gap above a leading Drafts list',
      );
      expect(find.byKey(ValueKey('draft-${draft.id}')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);

      expect(find.text('Pokhara'), findsOneWidget);
      expect(
        find.byKey(ValueKey('draft-continue-${draft.id}')),
        findsOneWidget,
      );
      // The discard is one tap deeper: it lives in the row's overflow, so the
      // screen-level assertion is the overflow button that opens it.
      expect(
        find.byKey(ValueKey('draft-overflow-${draft.id}')),
        findsOneWidget,
      );
      // It is not counted as a trip, and a plan is not the empty state: the
      // first-trip card belongs only to a list with no plans either.
      expect(find.byKey(const ValueKey('journey-empty')), findsNothing);
    });

    testWidgets('an empty draft is hidden, a typed one is not', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = newJourneyProvider();
      await tester.runAsync(() async {
        await provider.loadJourneys();
        // The editor creates a draft on entry; leaving it untouched leaves an
        // empty one behind. It may be hidden — it must never be deleted, and
        // it must never stand in front of a real plan.
        await provider.createDraft();
        await provider.createDraft(destination: 'Pokhara', origin: 'Kathmandu');
      });
      final typed = provider.drafts.firstWhere((d) => !d.isEmptyDraft);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      expect(provider.drafts.length, 2, reason: 'hiding is not deleting');
      expect(
        find.text('Drafts (1)'),
        findsOneWidget,
        reason: 'only the draft with nothing typed is hidden from the count',
      );

      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);
      expect(find.byKey(ValueKey('draft-${typed.id}')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('no drafts draws no Drafts row at all', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = newJourneyProvider();
      await tester.runAsync(provider.loadJourneys);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      expect(find.textContaining('Drafts ('), findsNothing);
      expect(find.byKey(const ValueKey('drafts-toggle')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the FAB makes one draft and Continue reopens it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      await tester.runAsync(journeys.loadJourneys);

      await tester.pumpWidget(app(journeys));
      await settleUi(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('journeys-add')));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);

      expect(find.byType(AddJourneyScreen), findsOneWidget);
      expect(journeys.drafts, hasLength(1));
      final id = journeys.drafts.single.id;

      // Type enough that backing out keeps the plan rather than deleting an
      // empty draft. The 400 ms autosave must land before the close.
      await tester.runAsync(() async {
        await tester.enterText(
          find.byKey(const ValueKey('journey-destination')),
          'Pokhara',
        );
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await settleUi(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('journey-back')));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);

      expect(find.byType(AddJourneyScreen), findsNothing);
      expect(journeys.drafts, hasLength(1));

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('drafts-toggle')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(ValueKey('draft-continue-$id')));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);

      expect(find.byType(AddJourneyScreen), findsOneWidget);
      expect(
        journeys.drafts,
        hasLength(1),
        reason: 'Continue reuses the draft',
      );
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(const ValueKey('journey-destination')),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller?.text, 'Pokhara');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a draft row at 360 keeps its meta on one line and stays a '
        'row, not a block', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      final provider = newJourneyProvider();
      await tester.runAsync(() async {
        await provider.loadJourneys();
        // A long plan name is normal; the title may wrap, the meta may not.
        await provider.createDraft(
          destination: 'Pokhara Lakeside, Sarangkot and back down again',
          origin: 'Kathmandu',
        );
      });
      final draft = provider.drafts.single;

      await tester.pumpWidget(app(provider));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);

      final metaFinder = find.textContaining('Created ');
      expect(metaFinder, findsOneWidget);
      final meta = tester.widget<Text>(metaFinder);
      expect(meta.maxLines, 1);
      expect(meta.overflow, TextOverflow.ellipsis);
      expect(
        meta.data,
        contains('Last edited '),
        reason: 'both dates are stated: created and last touched',
      );

      // Rendered, not just configured: the meta occupies ONE line's height,
      // which is what stops the row becoming a tall block at 360.
      await tester.ensureVisible(metaFinder);
      await settleUi(tester);
      expect(
        tester.getRect(metaFinder).height,
        lessThan(22),
        reason: 'a date that does not fit is trimmed, never stacked',
      );

      // The title is still the plan's name — trimmed only by its own two
      // lines, and the action at the row's end stays usable.
      final open = find.byKey(ValueKey('draft-continue-${draft.id}'));
      expect(open, findsOneWidget);
      final openRect = tester.getRect(open);
      expect(openRect.width, greaterThan(0));
      expect(
        openRect.right,
        lessThanOrEqualTo(360),
        reason: 'Continue must stay on screen and tappable at 360',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('discarding the card removes the record', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = await providerWithDraft(tester);
      final draft = journeys.drafts.single;

      await tester.pumpWidget(app(journeys));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('drafts-toggle')));
      await settleUi(tester);

      // The dialog is OPENED in the real zone as well: its future continuation
      // is registered there, so the discard it starts runs with real IO
      // instead of stalling in the fake-async zone. The discard is one tap
      // deeper now — it lives in the row's overflow, because a destructive
      // action should not share the first tap with Continue.
      await tester.runAsync(() async {
        await tester.tap(find.byKey(ValueKey('draft-overflow-${draft.id}')));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settleUi(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(ValueKey('draft-discard-${draft.id}')));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await settleUi(tester);
      expect(find.text('Discard draft?'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(find.widgetWithText(TextButton, 'Discard'));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);

      expect(journeys.drafts, isEmpty);
      expect(find.text('Drafts (1)'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the editor', () {
    Widget editorApp(JourneyProvider journeys, Journey draft) {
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

    /// A draft created the way the app creates it: through the provider.
    Future<Journey> seedDraft(
      WidgetTester tester,
      JourneyProvider journeys, {
      String destination = '',
      String origin = '',
      List<String> items = const [],
      DateTime? plannedStart,
    }) async {
      return (await tester.runAsync(() async {
        await journeys.loadJourneys();
        return journeys.createDraft(
          destination: destination,
          origin: origin,
          items: items,
          plannedStart: plannedStart,
        );
      }))!;
    }

    /// Pumps the editor for an existing draft.
    ///
    /// The draft is created by the caller, as the Journeys tab does it. A
    /// write started from the editor's own `initState` inside a widget test's
    /// fake-async zone never completes and holds the Hive box lock, so the
    /// screen must be handed a real record.
    Future<void> pumpEditor(
      WidgetTester tester,
      JourneyProvider journeys,
      Journey draft,
    ) async {
      await tester.pumpWidget(editorApp(journeys, draft));
      await settleUi(tester);
    }

    /// Runs an interaction whose handler writes to Hive.
    ///
    /// The tap, and the continuations it starts, must run in the real async
    /// zone; a Hive write begun in the fake zone deadlocks every later test.
    Future<void> tapWriting(WidgetTester tester, Finder finder) async {
      await tester.runAsync(() async {
        await tester.tap(finder);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);
    }

    testWidgets('backing out of an empty editor deletes the draft', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final draft = await seedDraft(tester, journeys);
      await pumpEditor(tester, journeys, draft);

      await tapWriting(tester, find.byKey(const ValueKey('journey-back')));

      expect(
        journeys.drafts,
        isEmpty,
        reason: 'a form the user never filled in is not worth a card',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('typing and leaving keeps the text for Continue planning', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final draft = await seedDraft(tester, journeys);
      await pumpEditor(tester, journeys, draft);

      await tester.runAsync(() async {
        await tester.enterText(
          find.byKey(const ValueKey('journey-destination')),
          'Pokhara',
        );
        // Let the 400 ms debounce fire in the real zone.
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await settleUi(tester);

      await tapWriting(tester, find.byKey(const ValueKey('journey-back')));

      // The next launch reads the same box.
      final reloaded = newJourneyProvider();
      await tester.runAsync(reloaded.loadJourneys);
      expect(reloaded.drafts.single.destination, 'Pokhara');
      expect(reloaded.drafts.single.title, 'Pokhara');
      expect(tester.takeException(), isNull);
    });

    testWidgets('Start converts the draft and pops', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final draft = await seedDraft(
        tester,
        journeys,
        destination: 'Pokhara',
        origin: 'Kathmandu',
        items: ['Boots'],
        plannedStart: DateTime.now().subtract(const Duration(hours: 2)),
      );

      await pumpEditor(tester, journeys, draft);
      await tapWriting(tester, find.byKey(const ValueKey('start-journey')));

      expect(journeys.drafts, isEmpty);
      expect(journeys.journeys.single.destination, 'Pokhara');
      expect(journeys.journeys.single.status, JourneyStatus.active);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the swap button exchanges the two ends and saves them', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final draft = await seedDraft(
        tester,
        journeys,
        destination: 'Pokhara',
        origin: 'Kathmandu',
      );
      await pumpEditor(tester, journeys, draft);

      TextField fieldFor(String key) => tester.widget<TextField>(
        find.descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(TextField),
        ),
      );

      expect(fieldFor('journey-origin').controller?.text, 'Kathmandu');
      expect(fieldFor('journey-destination').controller?.text, 'Pokhara');

      await tapWriting(tester, find.byKey(const ValueKey('journey-swap')));

      expect(fieldFor('journey-origin').controller?.text, 'Pokhara');
      expect(fieldFor('journey-destination').controller?.text, 'Kathmandu');
      // The swap is a real edit, not a display trick: the draft autosave
      // carries it, so leaving and continuing keeps the corrected route.
      expect(journeys.getJourneyById(draft.id)?.origin, 'Pokhara');
      expect(journeys.getJourneyById(draft.id)?.destination, 'Kathmandu');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Trips FAB opens the editor and writes a draft', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      await tester.runAsync(journeys.loadJourneys);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const JourneysScreen(),
          ),
        ),
      );
      await settleUi(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('journeys-add')));
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await settleUi(tester);

      expect(find.byType(AddJourneyScreen), findsOneWidget);
      expect(journeys.drafts.length, 1);
      expect(find.text('New journey'), findsOneWidget);
    });

    // A7 verification. The web run typed the note into the Stops field by
    // mistake, so this drives the real Notes field under More options and
    // follows it all the way to the two places the user looks for it.
    testWidgets('a note typed under More options reaches Details and the log', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final checklists = newChecklistProvider();
      final locations = LocationProvider();
      final transactions = TransactionProvider();
      final settings = SettingsProvider();
      addTearDown(locations.dispose);
      addTearDown(transactions.dispose);
      addTearDown(settings.dispose);
      await tester.runAsync(() async {
        await checklists.initialize();
        await locations.initialize();
        await transactions.initialize();
        await settings.load();
      });

      final draft = await seedDraft(
        tester,
        journeys,
        destination: 'Pokhara',
        origin: 'Kathmandu',
        plannedStart: DateTime.now().subtract(const Duration(hours: 1)),
      );
      await pumpEditor(tester, journeys, draft);

      await tapWriting(tester, find.text('More options'));
      final notesField = find.byKey(const ValueKey('journey-notes'));
      await tester.ensureVisible(notesField);
      await tester.pump();
      await tester.runAsync(() async {
        await tester.enterText(notesField, 'Test note');
        // The form saves on a 400 ms debounce; let it fire in the real zone.
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await settleUi(tester);

      expect(journeys.getJourneyById(draft.id)?.notes, 'Test note');

      await tapWriting(tester, find.byKey(const ValueKey('start-journey')));
      final started = journeys.getJourneyById(draft.id)!;
      expect(started.isDraft, isFalse);
      expect(started.notes, 'Test note');

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
            ChangeNotifierProvider<LocationProvider>.value(value: locations),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: JourneyDetailScreen(journey: started),
          ),
        ),
      );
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
        find.byKey(const ValueKey('journey-detail-notes')),
        findsOneWidget,
        reason: 'the Details section must be open',
      );
      expect(find.text('Test note'), findsOneWidget);

      final log = find.byKey(const ValueKey('journey-view-log'));
      await tester.ensureVisible(log);
      await settleUi(tester);
      await tester.tap(log.hitTestable());
      await settleUi(tester);
      expect(find.byType(JourneyLogScreen), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(JourneyLogScreen),
          matching: find.text('Test note'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a future start offers the start reminder row', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final draft = await seedDraft(
        tester,
        journeys,
        destination: 'Pokhara',
        origin: 'Kathmandu',
        plannedStart: DateTime.now().add(const Duration(days: 1)),
      );
      await pumpEditor(tester, journeys, draft);

      expect(
        find.byKey(const ValueKey('start-reminder-switch')),
        findsNothing,
        reason: 'More options is closed until it is asked for',
      );

      await tapWriting(tester, find.text('More options'));
      final remind = find.byKey(const ValueKey('start-reminder-switch'));
      await tester.scrollUntilVisible(
        remind,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await settleUi(tester);
      expect(remind, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the expense form never attaches money to a draft', () {
    testWidgets('a draft is absent from the picker and a prefilled id is '
        'cleared', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = newJourneyProvider();
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      final settings = SettingsProvider();
      addTearDown(settings.dispose);

      late Journey draft;
      await tester.runAsync(() async {
        await journeys.loadJourneys();
        await transactions.initialize();
        await settings.load();
        draft = await journeys.createDraft(
          destination: 'Draft trip',
          origin: 'Kathmandu',
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => AddExpenseSheet.show(
                      context,
                      initialJourneyId: draft.id,
                    ),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      await tester.tap(find.text('open'));
      await settleUi(tester);

      // The picker itself is gone: with no real journeys there is nothing to
      // assign, and the draft does not create an empty menu.
      expect(
        find.byKey(const ValueKey('assign-journey-picker')),
        findsNothing,
        reason: 'a plan cannot own an expense',
      );
      expect(find.text('Draft trip'), findsNothing);

      // Even a route that prefilled the id cannot save it.
      await tester.enterText(find.byType(TextFormField).first, '250');
      // The Save button enables on the amount's frame.
      await tester.pump();
      // Tap OUTSIDE runAsync, then let the real Hive write finish inside it.
      // Tapping inside runAsync sends the gesture into a zone the widget tree
      // is not listening in, which is why the button appeared to do nothing.
      await tester.tap(find.text('Save expense'));
      await tester.pump();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (transactions.transactions.whereType<Expense>().isEmpty &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await settleUi(tester);

      final saved = transactions.transactions.whereType<Expense>().single;
      expect(saved.journeyId, isNull);
      // A location lookup may outlive the sheet. Let its bounded timeout
      // expire on the fake clock and verify it did not reattach the draft.
      await tester.pump(const Duration(seconds: 5));
      expect(
        transactions.transactions.whereType<Expense>().single.journeyId,
        isNull,
      );
      expect(tester.takeException(), isNull);
    });
  });
}
