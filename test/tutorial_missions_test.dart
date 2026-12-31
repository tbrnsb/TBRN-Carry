import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/practice_seed.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The home-widget channel, counted instead of called.
class _RecordingHomeWidgetPlatform implements HomeWidgetPlatform {
  int saved = 0;
  int updates = 0;

  /// The last snapshot exactly as the service wrote it. A duplicate identical
  /// snapshot is not a new widget; only its clock may differ.
  String? lastSnapshot;

  @override
  Future<void> saveSnapshot(String json) async {
    saved++;
    lastSnapshot = json;
  }

  @override
  Future<void> updateWidgets() async => updates++;
}

/// The snapshot without its clock: two writes with identical content but a
/// later `updatedAt` are the same widget.
String? _snapshotContent(String? json) {
  if (json == null) return null;
  final decoded = jsonDecode(json) as Map<String, dynamic>..remove('updatedAt');
  return jsonEncode(decoded);
}

/// Real async for the Hive writes a real tap starts, then frames for the UI.
Future<void> _settle(WidgetTester tester, {int ms = 400}) async {
  // The spotlit control is reached through the overlay proxy, which forwards a
  // tap after one frame. Let that frame run before waiting on real async.
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  // A lazy list may not have built the new target on the first frame, so give
  // the retry loop and the scroll's 180ms animation real frames to finish. The
  // trailing ballistic activity also ignores pointers until it retires.
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Finder _navLabel(String label) =>
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

/// Waits until the recorder stops changing, so a slow start-up refresh is part
/// of the baseline rather than a false side effect after it.
///
/// A widget test's fake clock drives the debounce, while the PNG chain runs in
/// real async; the two can finish after a fixed wait under load. Ten unchanged
/// 100ms ticks (or [timeout]) mean real quiet, and any change resets the count.
Future<void> _drainHomeWidgets(
  WidgetTester tester,
  _RecordingHomeWidgetPlatform platform, {
  Duration timeout = const Duration(seconds: 30),
  int quietTicks = 60,
}) async {
  const tick = Duration(milliseconds: 100);
  var elapsed = Duration.zero;
  var stableTicks = 0;
  var last = (saved: platform.saved, updates: platform.updates);
  while (stableTicks < quietTicks && elapsed < timeout) {
    await tester.runAsync(() => Future<void>.delayed(tick));
    // Advance the fake clock too, or a debounce scheduled by a late provider
    // notification can never fire while we wait.
    await tester.pump(tick);
    elapsed += tick;
    final now = (saved: platform.saved, updates: platform.updates);
    if (now == last) {
      stableTicks++;
    } else {
      stableTicks = 0;
      last = now;
    }
  }
}

// The overlay owns the pointer and forwards it to the highlighted control.
// Tap its screen position, then verify the mission advances after each action.
Future<void> _tapSpotlight(WidgetTester tester, Finder target) async {
  final point = tester.getCenter(target);
  final viewport =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  expect(
    viewport.contains(point),
    isTrue,
    reason: 'Target must be visible: $target',
  );
  await tester.tapAt(point);
}

void main() {
  final notifications = <MethodCall>[];
  final geolocator = <MethodCall>[];
  final platform = _RecordingHomeWidgetPlatform();
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('tutorial_missions');
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'tutorial.v1.prompt_dismissed': true,
      // These tests all run against MainApp with an answered prompt. Without
      // this marker the one-time appearance setup would push over Home and
      // hide it from the finders below; the setup has its own test file.
      'appearance_setup_seen': true,
    });
    notifications.clear();
    geolocator.clear();
    platform.saved = 0;
    platform.updates = 0;
    await StorageService().clear();
    await StorageService.practice().initializePractice();
    await StorageService.practice().clearPractice();
    await TutorialSession.end();
    PracticeMode.active = false;

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    void record(String channel, List<MethodCall> into) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), (call) async {
        into.add(call);
        return null;
      });
    }

    record('dexterous.com/flutter/local_notifications', notifications);
    record('flutter.baseflow.com/geolocator', geolocator);
    record('flutter.baseflow.com/geolocator_android', geolocator);
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => switch (call.method) {
        'getApplicationSupportDirectory' ||
        'getTemporaryDirectory' => hiveDir.path,
        _ => null,
      },
    );
  });

  tearDown(() async {
    await TutorialSession.end();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final channel in const [
      'dexterous.com/flutter/local_notifications',
      'flutter.baseflow.com/geolocator',
      'flutter.baseflow.com/geolocator_android',
      'plugins.flutter.io/path_provider',
    ]) {
      messenger.setMockMethodCallHandler(MethodChannel(channel), null);
    }
  });

  test('every emitted signal names a step and every Money and Journey step is '
      'emitted', () {
    // The source scan: a signal literal no step names would advance nothing,
    // and a step whose signal is never emitted would strand the tour.
    final emitted = <String>{};
    // The argument, not a fixed `signal('…')` shape: dart format wraps the
    // chart tab's ternary across lines.
    final signalCall = RegExp(r'\.signal\(([^)]*)\)');
    final quoted = RegExp(r"'([^']+)'");
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      for (final match in signalCall.allMatches(source)) {
        for (final literal in quoted.allMatches(match.group(1)!)) {
          emitted.add(literal.group(1)!);
        }
      }
    }

    final allStepSignals = {
      for (final mission in TutorialMissions.all)
        for (final step in mission.steps)
          if (step.signal != null) step.signal!,
    };
    expect(
      allStepSignals.containsAll(emitted),
      isTrue,
      reason:
          'a signal literal has no step: ${emitted.difference(allStepSignals)}',
    );

    // Every mission's steps must actually be wired: a step whose signal is
    // never emitted would strand the tour.
    final moneyStepSignals = {
      for (final step in TutorialMissions.money.steps)
        if (step.signal != null) step.signal!,
    };
    expect(
      emitted.containsAll(moneyStepSignals),
      isTrue,
      reason:
          'a Money step is never emitted: '
          '${moneyStepSignals.difference(emitted)}',
    );

    final journeyStepSignals = {
      for (final step in TutorialMissions.journey.steps)
        if (step.signal != null) step.signal!,
    };
    expect(
      emitted.containsAll(journeyStepSignals),
      isTrue,
      reason:
          'a Journey step is never emitted: '
          '${journeyStepSignals.difference(emitted)}',
    );

    final packStepSignals = {
      for (final step in TutorialMissions.pack.steps)
        if (step.signal != null) step.signal!,
    };
    expect(
      emitted.containsAll(packStepSignals),
      isTrue,
      reason:
          'a Pack step is never emitted: '
          '${packStepSignals.difference(emitted)}',
    );

    final settingsStepSignals = {
      for (final step in TutorialMissions.settings.steps)
        if (step.signal != null) step.signal!,
    };
    expect(
      emitted.containsAll(settingsStepSignals),
      isTrue,
      reason:
          'a Settings step is never emitted: '
          '${settingsStepSignals.difference(emitted)}',
    );
  });

  test('five missions chain pack to settings, and settings is last', () {
    expect(TutorialMissions.all.map((mission) => mission.id).toList(), [
      TutorialMissions.aroundId,
      TutorialMissions.moneyId,
      TutorialMissions.journeyId,
      TutorialMissions.packId,
      TutorialMissions.settingsId,
    ]);
    expect(TutorialMissions.pack.nextMission, same(TutorialMissions.settings));
    expect(TutorialMissions.settings.nextMissionId, isNull);
    expect(TutorialMissions.settings.label, 'Settings');
    expect(TutorialMissions.settings.completeTitle, 'You finished the tour');
    expect(
      TutorialMissions.settings.completeBody,
      'To practise again, open Settings → How this works → Tutorial.',
    );

    expect(TutorialMissions.settings.steps.map((step) => step.id).toList(), [
      'settings.open',
      'settings.widgets',
      'settings.categories',
    ]);
    expect(
      TutorialMissions.settings.steps.map((step) => step.target).toList(),
      ['settings.open', 'settings.widgets', 'settings.categories'],
    );
    expect(
      TutorialMissions.settings.steps.map((step) => step.signal).toList(),
      ['settings.open', null, 'settings.categories'],
    );
    expect(
      TutorialMissions.settings.steps.map((step) => step.recoveryTab).toList(),
      [2, null, 2],
    );
    // The Widgets row is on the pushed Settings route, so it recovers by
    // rewinding to the gear that opened Settings, not by naming a Home tab.
    expect(TutorialMissions.settings.steps[1].reopenStepId, 'settings.open');
    expect(TutorialMissions.settings.steps[0].text, 'Open Settings');
    expect(
      TutorialMissions.settings.steps[0].body,
      'Use the gear to open All settings.',
    );
    expect(TutorialMissions.settings.steps[1].text, 'Widgets');
    expect(
      TutorialMissions.settings.steps[1].body,
      'On Android, you can add a budget or a favourite route to your home screen.',
    );
    expect(TutorialMissions.settings.steps[2].text, 'Categories');
    expect(
      TutorialMissions.settings.steps[2].body,
      'Open Categories to see your spending or add a custom category.',
    );
  });

  test('the tutorial copy has no interim practice place left', () {
    // The practice place is Goa again. The interim rename must leave no trace
    // in copy, step ids, tests or docs.
    const forbidden =
        'Vey'
        'ra';
    final files = <File>[
      File('lib/tutorial/practice_seed.dart'),
      File('lib/tutorial/tutorial_steps.dart'),
      File('docs/tutorial.md'),
      ...Directory('test').listSync().whereType<File>().where(
        (file) =>
            file.path.endsWith('.dart') &&
            file.uri.pathSegments.last.startsWith('tutorial_'),
      ),
    ];
    final word = RegExp('\\b${RegExp.escape(forbidden)}\\b');
    for (final file in files) {
      expect(
        word.hasMatch(file.readAsStringSync()),
        isFalse,
        reason: '${file.path} still names the old practice place',
      );
    }
  });

  testWidgets(
    'Money runs through the real dock, toolbar, chooser, save and both charts',
    (tester) async {
      // 1.6x: the same real flow is the overflow assertion.
      usePhoneLayout(tester, TestViewports.phonePortrait);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final settings = (await tester.runAsync(() async {
        final provider = SettingsProvider();
        await provider.load();
        return provider;
      }))!;
      final budgets = (await tester.runAsync(() async {
        final provider = BudgetProvider();
        await provider.load();
        return provider;
      }))!;

      await tester.pumpWidget(
        MainApp(
          settings: settings,
          budgets: budgets,
          homeWidgetPlatform: platform,
        ),
      );
      await tester.pump();
      await _settle(tester);
      await _settle(tester);

      // Wait for the startup initialisation chain to finish before taking a
      // baseline. Until it does, a later provider notification legitimately
      // schedules a widget refresh and the "nothing fired" assertion would be
      // measuring the harness's pump order, not the mission.
      final homeContext = tester.element(find.byType(HomeScreen));
      final realTransactions = Provider.of<TransactionProvider>(
        homeContext,
        listen: false,
      );
      final realJourneys = Provider.of<JourneyProvider>(
        homeContext,
        listen: false,
      );
      final realChecklists = Provider.of<ChecklistProvider>(
        homeContext,
        listen: false,
      );
      for (
        var i = 0;
        i < 60 &&
            !(realTransactions.isInitialized &&
                realJourneys.isInitialized &&
                realChecklists.isInitialized);
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(realTransactions.isInitialized, isTrue);
      expect(realJourneys.isInitialized, isTrue);
      expect(realChecklists.isInitialized, isTrue);

      // Drain the start-up home-widget refresh: its timer only fires when fake
      // time advances, and its PNG render is a chain of real async steps that
      // each need a pump after their IO completes. Alternate the two until the
      // whole chain has run; otherwise it finishes mid-mission and looks like a
      // side effect the mission caused.
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      // PROVE THE RECORDER SEES THE REAL WRITE PATH. The wrapper's first
      // refresh is scheduled in the fake-async zone and may never reach the
      // platform in a widget test, so a zero baseline would make "nothing
      // fired" true by accident. One refresh through the same injected
      // platform and the same providers establishes a non-zero baseline.
      final baselineService = HomeWidgetService(
        transactions: Provider.of<TransactionProvider>(
          homeContext,
          listen: false,
        ),
        journeys: Provider.of<JourneyProvider>(homeContext, listen: false),
        checklists: Provider.of<ChecklistProvider>(homeContext, listen: false),
        settings: settings,
        platform: platform,
        supportDirectory: () async => hiveDir,
      );
      await tester.runAsync(baselineService.refresh);
      baselineService.dispose();
      expect(
        platform.saved,
        greaterThan(0),
        reason: 'the home-widget recorder never saw the real write path',
      );

      await _drainHomeWidgets(tester, platform);

      final baselineSnapshot = _snapshotContent(platform.lastSnapshot);
      expect(
        baselineSnapshot,
        isNotNull,
        reason: 'the recorder never saw a home-widget snapshot',
      );
      final baseline = (
        notifications: notifications.length,
        geolocator: geolocator.length,
      );

      final controller = TutorialController.maybeOf(
        tester.element(find.byType(HomeScreen)),
      )!;
      await tester.runAsync(() => controller.startMission('money'));
      await _settle(tester);

      // 1 — the ledger has to be opened before the toolbar action exists.
      expect(find.text('Open Transactions'), findsOneWidget);
      expect(controller.stepIndex, 0);
      expect(find.byKey(const ValueKey('transactions-add')), findsNothing);

      await _tapSpotlight(tester, _navLabel('Transactions'));
      await _settle(tester);
      // The overlay re-resolves the new step over a few frames; the slip may
      // also arrive with the practice ledger.
      for (
        var i = 0;
        i < 40 && find.text('Your money at a glance').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(controller.stepIndex, 1);
      expect(find.text('Your money at a glance'), findsOneWidget);
      // The real Transactions screen registers the slip target.
      expect(TutorialRegistry.rectOfCurrent('money.summary'), isNotNull);

      // The summary explainer advances with Next.
      await tester.tap(find.text('Next'));
      await _settle(tester);
      expect(controller.stepIndex, 2);
      expect(find.text('Tap + to add an expense'), findsOneWidget);

      // 2 — the real toolbar action.
      await _tapSpotlight(
        tester,
        find.byKey(const ValueKey('transactions-add')),
      );
      await _settle(tester);
      expect(controller.stepIndex, 3);
      expect(find.text('Tap Money out'), findsOneWidget);

      // 3 — the real chooser tile.
      await _tapSpotlight(
        tester,
        find.byKey(const ValueKey('add-transaction-out')),
      );
      await _settle(tester);
      expect(controller.stepIndex, 4);
      expect(find.text('Tap Save expense'), findsOneWidget);
      expect(find.text('Practice. Nothing is saved.'), findsOneWidget);

      // The prefill put a real amount on the form, so Save is enabled.
      expect(find.text('250'), findsOneWidget);
      expect(find.text('Practice coffee'), findsOneWidget);

      // 4 — the real save. The tap runs in real async, like every other test
      // that saves through a provider, so its Hive write is not left pending
      // in the fake-async zone when the session later clears the boxes.
      await tester.runAsync(() async {
        await _tapSpotlight(tester, find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await _settle(tester);
      expect(controller.stepIndex, 5);
      expect(find.text('Open When it changed'), findsOneWidget);

      // The row landed in the practice ledger, never the real one.
      final practiceRows = await tester.runAsync(
        () => StorageService.practice().getStorageCounts(),
      );
      expect(practiceRows!.transactions, 1);
      final realRows = await tester.runAsync(
        () => StorageService().getStorageCounts(),
      );
      expect(realRows!.transactions, 0);

      // 5 — the second chart tab.
      await _tapSpotlight(
        tester,
        find.byKey(const ValueKey('transaction-chart-tab-when')),
      );
      await _settle(tester);
      expect(controller.stepIndex, 6);
      expect(find.text('Open Where it went'), findsOneWidget);

      // 6 — back to the first.
      await _tapSpotlight(
        tester,
        find.byKey(const ValueKey('transaction-chart-tab-where')),
      );
      await _settle(tester);

      expect(controller.stepIndex, 7);
      expect(find.text('Receipt and scenery settings'), findsOneWidget);

      // 7 — the closing next-only step, whose target is the real gear.
      expect(TutorialRegistry.rectOfCurrent('settings.open'), isNotNull);
      await tester.tap(find.text('Next'));
      await _settle(tester);

      expect(controller.phase, TutorialPhase.complete);
      expect(controller.stepIndex, 7);
      expect(find.text('You found the coffee'), findsOneWidget);
      expect(
        find.text(
          'You can check purchases by date or category. Your own ledger stays separate.',
        ),
        findsOneWidget,
      );
      expect(find.text('Next: Journey'), findsOneWidget);

      // No GPS fix and no notification while the practice session ran.
      expect(geolocator, isEmpty);
      expect(notifications, isEmpty);

      // Done remounts real Home; no provider notification wakes the widget
      // refresh a second time.
      await tester.runAsync(controller.done);
      await _settle(tester);
      await _drainHomeWidgets(tester, platform);
      expect(
        (notifications: notifications.length, geolocator: geolocator.length),
        baseline,
        reason: 'a side effect fired after the pre-session baseline',
      );
      // A late refresh is allowed: the debounce runs in real time and can land
      // after the drain under load. Duplicate identical snapshots are not a
      // practice side effect; only changed content is.
      expect(
        _snapshotContent(platform.lastSnapshot),
        baselineSnapshot,
        reason: 'home-widget content changed after the pre-session baseline',
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() => StorageService().clear());
    },
  );

  testWidgets(
    'Journey runs through Trips, the upcoming card, Start, arrival and '
    'Complete',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final settings = (await tester.runAsync(() async {
        final provider = SettingsProvider();
        await provider.load();
        return provider;
      }))!;
      final budgets = (await tester.runAsync(() async {
        final provider = BudgetProvider();
        await provider.load();
        return provider;
      }))!;

      await tester.pumpWidget(
        MainApp(
          settings: settings,
          budgets: budgets,
          homeWidgetPlatform: platform,
        ),
      );
      await tester.pump();
      await _settle(tester);
      await _settle(tester);

      final homeContext = tester.element(find.byType(HomeScreen));
      final realJourneys = Provider.of<JourneyProvider>(
        homeContext,
        listen: false,
      );
      for (var i = 0; i < 60 && !realJourneys.isInitialized; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(realJourneys.isInitialized, isTrue);

      // Drain the start-up widget-refresh timers so none fires mid-mission.
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      final controller = TutorialController.maybeOf(homeContext)!;
      await tester.runAsync(() => controller.startMission('journey'));
      await _settle(tester);

      // 1 — the dock.
      expect(find.text('Open Trips'), findsOneWidget);
      expect(controller.stepIndex, 0);

      await _tapSpotlight(tester, _navLabel('Trips'));
      await _settle(tester);
      expect(controller.stepIndex, 1);
      expect(find.text('Open Goa'), findsOneWidget);

      // 2 — the seeded Upcoming card.
      final upcomingRow = find.byKey(const ValueKey(PracticeSeed.journeyId));
      expect(upcomingRow, findsOneWidget);
      await tester.ensureVisible(upcomingRow);
      await tester.pump();
      await _tapSpotlight(tester, upcomingRow);
      await _settle(tester);
      expect(controller.stepIndex, 2);
      expect(find.text('Tap Start now'), findsOneWidget);

      // 3 — Start now, which turns the planned trip active.
      final startNow = find.byKey(const ValueKey('journey-start-now'));
      await tester.ensureVisible(startNow);
      await tester.pump();
      await tester.runAsync(() async {
        await _tapSpotlight(tester, startNow);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await _settle(tester);
      expect(controller.stepIndex, 3);

      // The destination is the only stop with an arrival control: the origin
      // never renders one.
      final detailContext = tester.element(find.byType(JourneyDetailScreen));
      final practiceJourneys = Provider.of<JourneyProvider>(
        detailContext,
        listen: false,
      );
      final trip = practiceJourneys.getJourneyById(PracticeSeed.journeyId)!;
      final origin = trip.stops.firstWhere(
        (stop) => stop.role == JourneyStopRole.origin,
      );
      final destination = trip.stops.firstWhere(
        (stop) => stop.role == JourneyStopRole.destination,
      );
      expect(find.byKey(ValueKey('stop-arrive-${origin.id}')), findsNothing);
      final arrive = find.byKey(ValueKey('stop-arrive-${destination.id}'));
      expect(arrive, findsOneWidget);

      // 4 — the destination's arrival, which asks to finish the trip.
      await tester.ensureVisible(arrive);
      await tester.pump();
      await tester.runAsync(() async {
        await _tapSpotlight(tester, arrive);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await _settle(tester);
      expect(controller.stepIndex, 4);
      expect(find.text('Complete this journey?'), findsOneWidget);

      // 5 — Complete.
      final confirm = find.byKey(const ValueKey('journey-confirm-complete'));
      await tester.runAsync(() async {
        await _tapSpotlight(tester, confirm);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await _settle(tester);

      expect(controller.phase, TutorialPhase.complete);
      expect(controller.stepIndex, 5);
      expect(TutorialMissions.journey.steps, hasLength(5));
      expect(find.text('You reached Goa'), findsOneWidget);
      expect(
        find.text('You recorded when you left Home and arrived in Goa.'),
        findsOneWidget,
      );
      expect(find.text('Next: Pack'), findsOneWidget);

      // The trip landed in the practice box, never the real one.
      final practiceCounts = await tester.runAsync(
        () => StorageService.practice().getStorageCounts(),
      );
      expect(practiceCounts!.journeys, 1);
      final realCounts = await tester.runAsync(
        () => StorageService().getStorageCounts(),
      );
      expect(realCounts!.journeys, 0);

      // No notification (including the completion cancel) and no GPS fix.
      expect(notifications, isEmpty);
      expect(geolocator, isEmpty);

      // Done clears the practice boxes and returns to real Home.
      await tester.runAsync(controller.done);
      await _settle(tester);
      final practiceAfter = await tester.runAsync(
        () => StorageService.practice().getStorageCounts(),
      );
      expect(practiceAfter!.journeys, 0);
      final realAfter = await tester.runAsync(
        () => StorageService().getStorageCounts(),
      );
      expect(realAfter!.journeys, 0);
      expect(notifications, isEmpty);
      expect(geolocator, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() => StorageService().clear());
    },
  );

  testWidgets(
    'Pack runs through the empty state, form, seeded trip picker, card and '
    'first tick',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final settings = (await tester.runAsync(() async {
        final provider = SettingsProvider();
        await provider.load();
        return provider;
      }))!;
      final budgets = (await tester.runAsync(() async {
        final provider = BudgetProvider();
        await provider.load();
        return provider;
      }))!;

      await tester.pumpWidget(
        MainApp(
          settings: settings,
          budgets: budgets,
          homeWidgetPlatform: platform,
        ),
      );
      await tester.pump();
      await _settle(tester);
      await _settle(tester);

      final homeContext = tester.element(find.byType(HomeScreen));
      final realChecklists = Provider.of<ChecklistProvider>(
        homeContext,
        listen: false,
      );
      for (var i = 0; i < 60 && !realChecklists.isInitialized; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(realChecklists.isInitialized, isTrue);

      // Drain the start-up widget-refresh timers so none fires mid-mission.
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }

      final controller = TutorialController.maybeOf(homeContext)!;
      await tester.runAsync(() => controller.startMission('pack'));
      await _settle(tester);

      // 1 — the dock.
      expect(find.text('Open Pack'), findsOneWidget);
      expect(controller.stepIndex, 0);

      await _tapSpotlight(tester, _navLabel('Pack'));
      await _settle(tester);
      expect(controller.stepIndex, 1);
      expect(find.text('Tap New pack'), findsOneWidget);

      // 2 — the empty state's own action, inside its target.
      await _tapSpotlight(tester, find.text('New pack'));
      await _settle(tester);
      expect(controller.stepIndex, 2);
      expect(find.text('Name your pack'), findsOneWidget);

      // 3 — a non-empty name.
      await tester.enterText(
        find.byKey(const ValueKey('pack-name')),
        'Goa bag',
      );
      await _settle(tester);
      expect(controller.stepIndex, 3);
      expect(find.text('Add one item'), findsOneWidget);

      // 4 — type an item and press the + inside pack.itemRow.
      await tester.enterText(
        find.byKey(const ValueKey('pack-item-field')),
        'Sunscreen',
      );
      await tester.pump();
      await _tapSpotlight(tester, find.byKey(const ValueKey('pack-add-item')));
      await _settle(tester);
      expect(controller.stepIndex, 4);
      expect(find.text('Link the trip'), findsOneWidget);
      expect(find.text('Sunscreen'), findsOneWidget);

      // 5 — the Journey link row.
      final journeyLink = find.text('Journey');
      await tester.ensureVisible(journeyLink);
      await tester.pump();
      await _tapSpotlight(tester, journeyLink);
      await _settle(tester);
      expect(controller.stepIndex, 5);
      expect(find.text('Pick the trip'), findsOneWidget);

      // 6 — the seeded trip in the picker modal.
      final seededTrip = find.widgetWithText(ListTile, 'Goa');
      expect(seededTrip, findsOneWidget);
      await _tapSpotlight(tester, seededTrip);
      await _settle(tester);
      expect(controller.stepIndex, 6);
      expect(find.text('Create the pack'), findsOneWidget);

      // 7 — save, which writes through the provider and pops.
      await tester.runAsync(() async {
        await _tapSpotlight(tester, find.byKey(const ValueKey('save-pack')));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await _settle(tester);
      expect(controller.stepIndex, 7);
      expect(find.text('Open your pack'), findsOneWidget);

      // 8 — the new unfinished card.
      final packCard = find.text('Goa bag');
      expect(packCard, findsOneWidget);
      await tester.ensureVisible(packCard);
      await tester.pump();
      await _tapSpotlight(tester, packCard);
      await _settle(tester);
      expect(controller.stepIndex, 8);
      expect(find.text('Tick it off'), findsOneWidget);

      // 9 — the first item's checkbox.
      await tester.runAsync(() async {
        await _tapSpotlight(tester, find.byType(Checkbox).first);
        await Future<void>.delayed(const Duration(milliseconds: 600));
      });
      await _settle(tester);

      expect(controller.phase, TutorialPhase.complete);
      expect(controller.stepIndex, 9);
      expect(TutorialMissions.pack.steps, hasLength(9));
      expect(find.text('You packed your first item'), findsOneWidget);
      expect(
        find.text('Open a trip to find its linked packing list.'),
        findsOneWidget,
      );
      expect(find.text('Next: Settings'), findsOneWidget);
      expect(find.text('Skip tutorial'), findsOneWidget);

      // The pack and its one item live in the practice boxes, never the real
      // ones.
      final practiceCounts = await tester.runAsync(
        () => StorageService.practice().getStorageCounts(),
      );
      expect(practiceCounts!.checklists, 1);
      expect(practiceCounts.checklistItems, 1);
      final realCounts = await tester.runAsync(
        () => StorageService().getStorageCounts(),
      );
      expect(realCounts!.checklists, 0);
      expect(realCounts.checklistItems, 0);

      expect(notifications, isEmpty);
      expect(geolocator, isEmpty);

      // Done clears both practice boxes and returns to real Home.
      await tester.runAsync(controller.done);
      await _settle(tester);
      final practiceAfter = await tester.runAsync(
        () => StorageService.practice().getStorageCounts(),
      );
      expect(practiceAfter!.checklists, 0);
      expect(practiceAfter.checklistItems, 0);
      final realAfter = await tester.runAsync(
        () => StorageService().getStorageCounts(),
      );
      expect(realAfter!.checklists, 0);
      expect(realAfter.checklistItems, 0);
      expect(notifications, isEmpty);
      expect(geolocator, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(() => StorageService().clear());
    },
  );
}
