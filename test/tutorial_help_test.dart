import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/content/manual.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/screens/settings/help_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_store.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// "Try it" in the guide: the three mission chapters replay their mission from
/// the real Home, and a mission already on screen is refused politely.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'tutorial.v1.prompt_dismissed': true,
    });
    await StorageService().clear();
    await TutorialSession.end();
  });

  tearDown(() async {
    await TutorialSession.end();
  });

  Widget harness(
    TutorialController controller,
    GlobalKey<NavigatorState> key, {
    double textScale = 1,
  }) {
    return TutorialScope(
      controller: controller,
      child: MaterialApp(
        navigatorKey: key,
        debugShowCheckedModeBanner: false,
        theme: AppTheme.darkFor(AppPalette.solitude),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const Scaffold(body: Center(child: Text('Home placeholder'))),
      ),
    );
  }

  Future<void> openHelp(
    WidgetTester tester,
    GlobalKey<NavigatorState> key,
  ) async {
    key.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const HelpScreen()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// Taps a Tutorial-card action. Starting a mission writes Hive, so the tap
  /// runs in real async and the writes get their own turn.
  Future<void> startFromCard(WidgetTester tester, Finder button) async {
    await tester.runAsync(() async {
      await tester.tap(button);
    });
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pumpAndSettle();
  }

  /// Walks the current mission's steps through the same signals the screens
  /// emit. A next-only step uses Next; an action step fires its signal. The
  /// last Next of the Around warm-up, and Next on a complete card, may start
  /// the next mission, so every Next runs in real async.
  Future<void> walkCurrentMission(
    WidgetTester tester,
    TutorialController controller,
  ) async {
    final mission = controller.mission!;
    for (final step in mission.steps) {
      if (step.nextOnly) {
        await tester.runAsync(controller.next);
      } else {
        controller.signal(step.signal!);
      }
      await tester.pump();
    }
  }

  /// A Help replay is not first-run progress: none of the tutorial's
  /// first-run keys may move.
  Future<void> expectNoFirstRunProgress(
    WidgetTester tester, {
    String? reason,
  }) async {
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(
      prefs.getBool(TutorialKeys.promptDismissed),
      isNull,
      reason: reason ?? 'promptDismissed changed',
    );
    expect(
      prefs.getStringList(TutorialKeys.completed),
      isNull,
      reason: reason ?? 'completed changed',
    );
    expect(
      prefs.getString(TutorialKeys.lastMission),
      isNull,
      reason: reason ?? 'lastMission changed',
    );
  }

  test('exactly three chapters carry a mission id', () {
    final withMission = {
      for (final section in appManual)
        if (section.missionId != null) section.title: section.missionId,
    };
    expect(withMission, {
      'Recording money': TutorialMissions.moneyId,
      'Journeys': TutorialMissions.journeyId,
      'Packing': TutorialMissions.packId,
    });
  });

  testWidgets('Try it pops to Home and starts the chapter mission', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));

    final controller = TutorialController();
    addTearDown(controller.dispose);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));
    await openHelp(tester, key);

    await tester.tap(find.text('Recording money'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final tryIt = find.byKey(const ValueKey('help-try-Recording money'));
    expect(tryIt, findsOneWidget);

    // The handler starts the practice session after a frame, and the session's
    // Hive writes need the real event loop. Start the tap in real async, then
    // give the frame and the writes their own turns.
    await tester.runAsync(() async {
      await tester.tap(tryIt);
    });
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 600)),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HelpScreen), findsNothing);
    expect(find.text('Home placeholder'), findsOneWidget);
    expect(controller.phase, TutorialPhase.mission);
    expect(controller.mission?.id, TutorialMissions.moneyId);
    expect(controller.source, TutorialSource.help);
    expect(controller.stepIndex, 0);
  });

  testWidgets('Try it mid-tour refuses and leaves the mission where it was', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));

    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(TutorialMissions.money);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));
    await openHelp(tester, key);

    await tester.tap(find.text('Recording money'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('help-try-Recording money')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Finish this tour first.'), findsOneWidget);
    expect(find.byType(HelpScreen), findsOneWidget);
    expect(controller.phase, TutorialPhase.mission);
    expect(controller.mission?.id, TutorialMissions.moneyId);
    expect(controller.stepIndex, 0);
    expect(controller.source, TutorialSource.help);
  });

  testWidgets(
    'the Tutorial card replays the full tour through all five missions',
    (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      // A completely unseen tour: the replay must not answer the first-run
      // invitation on the user's behalf.
      SharedPreferences.setMockInitialValues({});

      final controller = TutorialController();
      addTearDown(controller.dispose);
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(harness(controller, key));
      await openHelp(tester, key);

      expect(find.byKey(const ValueKey('help-tutorial-card')), findsOneWidget);
      for (final id in const [
        TutorialMissions.aroundId,
        TutorialMissions.moneyId,
        TutorialMissions.journeyId,
        TutorialMissions.packId,
        TutorialMissions.settingsId,
      ]) {
        expect(find.byKey(ValueKey<String>('help-replay-$id')), findsOneWidget);
      }

      await startFromCard(
        tester,
        find.byKey(const ValueKey('help-replay-full')),
      );

      expect(find.byType(HelpScreen), findsNothing);
      expect(find.text('Home placeholder'), findsOneWidget);
      expect(controller.phase, TutorialPhase.mission);
      expect(controller.mission?.id, TutorialMissions.aroundId);
      expect(controller.source, TutorialSource.helpTour);
      expect(controller.stepIndex, 0);

      // The full replay must chain, not stop after the warm-up, and the
      // hand-off must not reopen the guide between missions.
      await walkCurrentMission(tester, controller);
      expect(controller.mission?.id, TutorialMissions.moneyId);
      expect(find.byType(HelpScreen), findsNothing);

      await walkCurrentMission(tester, controller);
      expect(controller.phase, TutorialPhase.complete);
      await tester.runAsync(controller.next);
      await tester.pump();
      expect(controller.mission?.id, TutorialMissions.journeyId);
      // The complete-card hand-off must not record Money as first-run
      // progress.
      await expectNoFirstRunProgress(
        tester,
        reason: 'chained Next wrote completion history',
      );

      await walkCurrentMission(tester, controller);
      expect(controller.phase, TutorialPhase.complete);
      await tester.runAsync(controller.next);
      await tester.pump();
      expect(controller.mission?.id, TutorialMissions.packId);

      await walkCurrentMission(tester, controller);
      expect(controller.phase, TutorialPhase.complete);
      await tester.runAsync(controller.next);
      await tester.pump();
      expect(controller.mission?.id, TutorialMissions.settingsId);

      await walkCurrentMission(tester, controller);
      expect(controller.phase, TutorialPhase.complete);
      expect(controller.source, TutorialSource.helpTour);
      expect(
        find.byType(HelpScreen),
        findsNothing,
        reason: 'the chain must not reopen the guide before the final Done',
      );

      // Final Done returns to the guide, and the replay never answered the
      // first-run invitation.
      await tester.runAsync(controller.done);
      await tester.pumpAndSettle();

      expect(controller.phase, TutorialPhase.idle);
      expect(controller.mission, isNull);
      expect(find.byType(HelpScreen), findsOneWidget);
      await expectNoFirstRunProgress(
        tester,
        reason: 'the final full-tour Done wrote first-run progress',
      );
    },
  );

  testWidgets('each section replay starts exactly that mission', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));

    final controller = TutorialController();
    addTearDown(controller.dispose);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));

    const sections = [
      (TutorialMissions.aroundId, 'Around the app'),
      (TutorialMissions.moneyId, 'Transactions'),
      (TutorialMissions.journeyId, 'Journeys'),
      (TutorialMissions.packId, 'Packs'),
      (TutorialMissions.settingsId, 'Settings'),
    ];

    for (final (missionId, _) in sections) {
      await tester.runAsync(controller.end);
      await tester.pump();
      await openHelp(tester, key);

      final button = find.byKey(ValueKey<String>('help-replay-$missionId'));
      expect(button, findsOneWidget, reason: missionId);
      await startFromCard(tester, button);

      expect(controller.phase, TutorialPhase.mission, reason: missionId);
      expect(controller.mission?.id, missionId);
      expect(controller.source, TutorialSource.help);
      expect(controller.stepIndex, 0);
      expect(find.byType(HelpScreen), findsNothing);
    }
  });

  testWidgets('the Tutorial card refuses while a mission is running', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));

    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(TutorialMissions.money);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));
    await openHelp(tester, key);

    await tester.tap(find.byKey(const ValueKey('help-replay-full')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Finish this tour first.'), findsOneWidget);
    expect(find.byType(HelpScreen), findsOneWidget);
    expect(controller.phase, TutorialPhase.mission);
    expect(controller.mission?.id, TutorialMissions.moneyId);
    expect(controller.stepIndex, 0);
    expect(controller.source, TutorialSource.help);
  });

  testWidgets('a section replay Done returns to Help without chaining', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    SharedPreferences.setMockInitialValues({});

    final controller = TutorialController();
    addTearDown(controller.dispose);
    var finished = 0;
    controller.onFinished = () => finished++;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));
    await openHelp(tester, key);

    await startFromCard(
      tester,
      find.byKey(const ValueKey('help-replay-${TutorialMissions.moneyId}')),
    );
    expect(controller.mission?.id, TutorialMissions.moneyId);
    expect(controller.source, TutorialSource.help);

    // Complete the mission through its real signals, as the screens do.
    await walkCurrentMission(tester, controller);
    expect(controller.phase, TutorialPhase.complete);

    await tester.runAsync(controller.done);
    await tester.pumpAndSettle();

    expect(controller.phase, TutorialPhase.idle);
    expect(controller.mission, isNull, reason: 'a Help section never chains');
    expect(controller.isPracticing, isFalse);
    expect(TutorialSession.isActive, isFalse);
    expect(
      finished,
      0,
      reason: 'Done on a Help mission is not the end of the prompt tour',
    );
    expect(find.byType(HelpScreen), findsOneWidget);
    await expectNoFirstRunProgress(
      tester,
      reason: 'section Done wrote completion history',
    );
  });

  testWidgets(
    'a section replay Skip returns to Help without chaining or first-run marks',
    (tester) async {
      usePhoneLayout(tester, const Size(412, 2600));
      SharedPreferences.setMockInitialValues({});

      final controller = TutorialController();
      addTearDown(controller.dispose);
      var finished = 0;
      controller.onFinished = () => finished++;
      final key = GlobalKey<NavigatorState>();
      await tester.pumpWidget(harness(controller, key));
      await openHelp(tester, key);

      await startFromCard(
        tester,
        find.byKey(const ValueKey('help-replay-${TutorialMissions.aroundId}')),
      );
      expect(controller.mission?.id, TutorialMissions.aroundId);

      await tester.runAsync(controller.skip);
      await tester.pumpAndSettle();

      expect(controller.phase, TutorialPhase.idle);
      expect(controller.mission, isNull);
      expect(controller.isPracticing, isFalse);
      expect(TutorialSession.isActive, isFalse);
      expect(finished, 0);
      expect(find.byType(HelpScreen), findsOneWidget);
      await expectNoFirstRunProgress(
        tester,
        reason: 'section Skip wrote completion history',
      );
    },
  );

  testWidgets('skipping the full replay mid-tour returns to Help', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    SharedPreferences.setMockInitialValues({});

    final controller = TutorialController();
    addTearDown(controller.dispose);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));
    await openHelp(tester, key);

    await startFromCard(tester, find.byKey(const ValueKey('help-replay-full')));
    expect(controller.source, TutorialSource.helpTour);
    expect(controller.mission?.id, TutorialMissions.aroundId);

    await tester.runAsync(controller.skip);
    await tester.pumpAndSettle();

    expect(controller.phase, TutorialPhase.idle);
    expect(controller.mission, isNull);
    expect(find.byType(HelpScreen), findsOneWidget);
    await expectNoFirstRunProgress(
      tester,
      reason: 'mid-tour Skip wrote completion history',
    );
  });

  testWidgets('Reset tour clears only tutorial flags after confirmation', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    SharedPreferences.setMockInitialValues({
      TutorialKeys.promptDismissed: true,
      TutorialKeys.completed: <String>['money'],
      TutorialKeys.lastMission: 'money',
      'appearance_setup_seen': true,
      'currency_name': 'NPR',
    });
    await tester.runAsync(
      () => StorageService().addTransaction(
        Expense(
          amount: 12,
          category: ExpenseCategory.food,
          description: 'Real row',
          date: DateTime.now(),
        ),
      ),
    );

    final controller = TutorialController();
    addTearDown(controller.dispose);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key));
    await openHelp(tester, key);

    // Confirm before resetting: Cancel writes nothing.
    await tester.tap(find.byKey(const ValueKey('help-reset-tour')));
    await tester.pumpAndSettle();
    expect(find.text('Reset the tour?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    var prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getBool(TutorialKeys.promptDismissed), isTrue);

    await tester.tap(find.byKey(const ValueKey('help-reset-tour')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('help-reset-confirm')));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getBool(TutorialKeys.promptDismissed), isNull);
    expect(prefs.getStringList(TutorialKeys.completed), isNull);
    expect(prefs.getString(TutorialKeys.lastMission), isNull);
    // Everything that is not the tour's own memory survives.
    expect(prefs.getBool('appearance_setup_seen'), isTrue);
    expect(prefs.getString('currency_name'), 'NPR');
    expect(
      (await tester.runAsync(() => StorageService().getStorageCounts()))!
          .transactions,
      1,
    );
    expect(find.text('Tour progress reset.'), findsOneWidget);
  });

  testWidgets('the Tutorial card fits at 412dp and 1.6x text', (tester) async {
    usePhoneLayout(tester, const Size(412, 915));

    final controller = TutorialController();
    addTearDown(controller.dispose);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(harness(controller, key, textScale: 1.6));
    await openHelp(tester, key);

    final card = find.byKey(const ValueKey('help-tutorial-card'));
    expect(card, findsOneWidget);
    expect(
      find.descendant(of: card, matching: find.text('Replay the full tour')),
      findsOneWidget,
    );
    for (final label in const [
      'Around the app',
      'Transactions',
      'Journeys',
      'Packs',
      'Settings',
    ]) {
      expect(
        find.descendant(of: card, matching: find.text(label)),
        findsOneWidget,
        reason: label,
      );
    }
    expect(
      find.descendant(of: card, matching: find.text('Reset tour')),
      findsOneWidget,
    );
  });
}
