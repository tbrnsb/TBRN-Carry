import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_store.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// The controller's contract: phases, current-step-only signals, the frame-held
/// advance guard, epoch bumps, chaining, and the data the Money prefill exposes.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    await TutorialSession.end();
    await StorageService.practice().clearPractice();
    PracticeMode.active = false;
  });

  tearDown(() async {
    await TutorialSession.end();
  });

  testWidgets('phase transitions and the practice epoch', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);

    expect(controller.phase, TutorialPhase.idle);
    expect(controller.epoch, 0);
    expect(controller.isPracticing, isFalse);

    await tester.runAsync(() => controller.startMission('money'));
    expect(controller.phase, TutorialPhase.mission);
    expect(controller.mission?.id, 'money');
    expect(controller.stepIndex, 0);
    expect(controller.isPracticing, isTrue);
    expect(controller.practiceStorage, same(StorageService.practice()));
    expect(TutorialSession.isActive, isTrue);
    expect(PracticeMode.active, isTrue);
    expect(controller.epoch, 1);

    await tester.runAsync(() => controller.skip());
    expect(controller.phase, TutorialPhase.idle);
    expect(controller.isPracticing, isFalse);
    expect(TutorialSession.isActive, isFalse);
    expect(PracticeMode.active, isFalse);
    expect(controller.epoch, 2);
  });

  testWidgets('only the current signal advances, once per frame', (
    tester,
  ) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(() => controller.startMission('money'));

    // A signal from another step, and an unknown one, are ignored.
    controller.signal('money.addOpened');
    controller.signal('nav.trips');
    controller.signal('not.a.signal');
    expect(controller.stepIndex, 0);

    controller.signal('nav.money');
    expect(controller.stepIndex, 1);
    await tester.pump();

    // The summary explainer is next-only: its own signal is null, so a page
    // signal cannot advance it. Next does.
    controller.signal('money.addOpened');
    expect(controller.stepIndex, 1);
    await tester.pump();
    await controller.next();
    expect(controller.stepIndex, 2);
    await tester.pump();

    // The same-frame double tap: the second call is stale by the guard.
    controller.signal('money.addOpened');
    controller.signal('money.addOpened');
    expect(controller.stepIndex, 3);

    await tester.pump();
    // The guard released on the next frame, so the real next signal advances.
    controller.signal('money.expenseChosen');
    expect(controller.stepIndex, 4);

    await tester.pump();
    // A completed step's signal no longer matches.
    controller.signal('money.expenseChosen');
    expect(controller.stepIndex, 4);
  });

  testWidgets('Journey signals do not satisfy each other', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(() => controller.startMission('journey'));

    controller.signal('nav.trips');
    await tester.pump();
    expect(controller.stepIndex, 1);

    // Step 2 is opening the card, not starting the trip or arriving.
    controller.signal('journey.started');
    controller.signal('journey.goaArrived');
    expect(controller.stepIndex, 1);

    controller.signal('journey.opened');
    await tester.pump();
    expect(controller.stepIndex, 2);

    // Step 3 is starting, not the destination arrival.
    controller.signal('journey.goaArrived');
    expect(controller.stepIndex, 2);

    controller.signal('journey.started');
    await tester.pump();
    expect(controller.stepIndex, 3);

    controller.signal('journey.goaArrived');
    await tester.pump();
    expect(controller.stepIndex, 4);

    controller.signal('journey.completed');
    expect(controller.phase, TutorialPhase.complete);
    expect(TutorialSession.isActive, isTrue);
  });

  testWidgets('complete keeps practice alive until Done', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(() => controller.startMission('money'));

    for (final step in TutorialMissions.money.steps) {
      if (step.nextOnly) {
        await controller.next();
      } else {
        controller.signal(step.signal!);
      }
      await tester.pump();
    }
    expect(controller.phase, TutorialPhase.complete);
    expect(controller.isPracticing, isTrue);
    expect(TutorialSession.isActive, isTrue);

    await tester.runAsync(() => controller.done());
    expect(controller.phase, TutorialPhase.idle);
    expect(TutorialSession.isActive, isFalse);
    expect(
      await tester.runAsync(TutorialStore.completedMissions),
      contains('money'),
    );
  });

  testWidgets('Skip ends once and records the completed mission', (
    tester,
  ) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(() => controller.startMission('pack'));
    for (final step in TutorialMissions.pack.steps) {
      controller.signal(step.signal!);
      await tester.pump();
    }
    expect(controller.phase, TutorialPhase.complete);
    final epoch = controller.epoch;

    await tester.runAsync(
      () => Future.wait<void>([controller.skip(), controller.skip()]),
    );
    expect(controller.phase, TutorialPhase.idle);
    expect(controller.epoch, epoch + 1);
    expect(controller.isPracticing, isFalse);
    expect(TutorialSession.isActive, isFalse);
    expect(
      await tester.runAsync(TutorialStore.completedMissions),
      contains('pack'),
    );
  });

  testWidgets('a prompt start chains Money to Journey', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.startMission('money', source: TutorialSource.prompt),
    );
    for (final step in TutorialMissions.money.steps) {
      if (step.nextOnly) {
        await controller.next();
      } else {
        controller.signal(step.signal!);
      }
      await tester.pump();
    }
    expect(controller.phase, TutorialPhase.complete);

    await tester.runAsync(controller.next);
    expect(controller.phase, TutorialPhase.mission);
    expect(controller.mission?.id, 'journey');
    expect(controller.stepIndex, 0);
    expect(controller.isPracticing, isTrue);
  });

  testWidgets('a Help start has no next mission', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.startMission('money', source: TutorialSource.help),
    );
    for (final step in TutorialMissions.money.steps) {
      if (step.nextOnly) {
        await controller.next();
      } else {
        controller.signal(step.signal!);
      }
      await tester.pump();
    }
    expect(controller.phase, TutorialPhase.complete);

    await tester.runAsync(controller.next);
    expect(controller.phase, TutorialPhase.complete);
    expect(controller.mission?.id, 'money');
  });

  testWidgets('only an answering start writes the first-run marker', (
    tester,
  ) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);

    // Home's invitation keeps its default answer: tapping it is the answer.
    await tester.runAsync(
      () => controller.startMission(
        TutorialMissions.aroundId,
        source: TutorialSource.help,
      ),
    );
    var prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getBool(TutorialKeys.promptDismissed), isTrue);
    await tester.runAsync(controller.end);

    // A Help replay explicitly does not answer it.
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(
      () => controller.startMission(
        TutorialMissions.moneyId,
        source: TutorialSource.help,
        answerFirstRun: false,
      ),
    );
    prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    expect(prefs.getBool(TutorialKeys.promptDismissed), isNull);
    expect(prefs.getString(TutorialKeys.lastMission), isNull);
    await tester.runAsync(controller.end);
  });

  testWidgets(
    'the Help return callback fires from done and skip, never from end or next',
    (tester) async {
      final controller = TutorialController();
      addTearDown(controller.dispose);
      var returns = 0;

      await tester.runAsync(
        () => controller.startMission(
          'money',
          source: TutorialSource.help,
          answerFirstRun: false,
          onHelpFinished: () => returns++,
        ),
      );
      for (final step in TutorialMissions.money.steps) {
        if (step.nextOnly) {
          await controller.next();
        } else {
          controller.signal(step.signal!);
        }
        await tester.pump();
      }
      expect(controller.phase, TutorialPhase.complete);
      expect(returns, 0);

      // A single Help section does not chain, and Next must not return to the
      // guide from a complete card.
      await tester.runAsync(controller.next);
      expect(controller.phase, TutorialPhase.complete);
      expect(returns, 0);

      await tester.runAsync(controller.done);
      expect(controller.phase, TutorialPhase.idle);
      expect(returns, 1);

      // end() alone is not an ending the guide asked for.
      await tester.runAsync(
        () => controller.startMission(
          'around',
          source: TutorialSource.help,
          answerFirstRun: false,
          onHelpFinished: () => returns++,
        ),
      );
      await tester.runAsync(controller.end);
      expect(returns, 1);

      // Skip from a running Help mission returns to the guide.
      await tester.runAsync(
        () => controller.startMission(
          'around',
          source: TutorialSource.help,
          answerFirstRun: false,
          onHelpFinished: () => returns++,
        ),
      );
      await tester.runAsync(controller.skip);
      expect(controller.phase, TutorialPhase.idle);
      expect(returns, 2);
    },
  );

  test('recovery tabs and modal hints are per step', () {
    expect(TutorialMissions.money.steps.map((step) => step.recoveryTab), [
      0,
      0,
      0,
      null,
      null,
      0,
      0,
      0,
    ]);
    expect(TutorialMissions.journey.steps.map((step) => step.recoveryTab), [
      1,
      1,
      1,
      1,
      null,
    ]);
    expect(TutorialMissions.pack.steps.map((step) => step.recoveryTab), [
      3,
      3,
      3,
      3,
      3,
      null,
      3,
      3,
      3,
    ]);

    for (final mission in TutorialMissions.all) {
      for (var i = 0; i < mission.steps.length; i++) {
        final step = mission.steps[i];
        if (step.recoveryTab != null) {
          expect(step.recoveryHint, isNull, reason: step.id);
          expect(step.reopenStepId, isNull, reason: step.id);
          continue;
        }
        // A modal step must either rewind to an earlier page step or carry no
        // hint at all. A hint alone is unactable behind the scrim.
        if (step.recoveryHint != null) {
          expect(step.reopenStepId, isNotNull, reason: step.id);
        }
        final reopen = step.reopenStepId;
        if (reopen != null) {
          final index = mission.steps.indexWhere((s) => s.id == reopen);
          expect(index, isNonNegative, reason: '${step.id} -> $reopen');
          expect(index, lessThan(i), reason: '${step.id} -> $reopen');
          expect(
            mission.steps[index].recoveryTab,
            isNotNull,
            reason: 'the reopen step must live on a page: ${step.id}',
          );
        } else {
          expect(
            step.recoveryHint,
            isNull,
            reason: 'a hint-only modal step cannot be acted on: ${step.id}',
          );
        }
      }
    }
  });

  test('the expense prefill exists only for money.save', () {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    expect(controller.expensePrefillForStep('money.save'), isNotNull);
    for (final step in TutorialMissions.money.steps) {
      if (step.id == 'money.save') continue;
      expect(controller.expensePrefillForStep(step.id), isNull);
    }
    expect(controller.expensePrefillForStep('journey.tab'), isNull);
  });

  test('requested tab is consumed once', () {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    expect(controller.takeRequestedTab(), isNull);
    controller.requestTab(1);
    expect(controller.requestedTab, 1);
    expect(controller.takeRequestedTab(), 1);
    expect(controller.requestedTab, isNull);
    expect(controller.takeRequestedTab(), isNull);
  });

  group('onFinished', () {
    testWidgets('fires once when a prompt tour is Done', (tester) async {
      final controller = TutorialController();
      addTearDown(controller.dispose);
      var fires = 0;
      controller.onFinished = () => fires++;

      await tester.runAsync(
        () => controller.startMission('money', source: TutorialSource.prompt),
      );
      for (final step in TutorialMissions.money.steps) {
        if (step.nextOnly) {
          await controller.next();
        } else {
          controller.signal(step.signal!);
        }
        await tester.pump();
      }
      expect(controller.phase, TutorialPhase.complete);

      await tester.runAsync(() => controller.done());
      expect(controller.phase, TutorialPhase.idle);
      expect(fires, 1);

      await tester.runAsync(() => controller.skip());
      expect(fires, 1);
    });

    testWidgets('fires once on a mid-tour prompt skip', (tester) async {
      final controller = TutorialController();
      addTearDown(controller.dispose);
      var fires = 0;
      controller.onFinished = () => fires++;

      await tester.runAsync(
        () => controller.startMission('pack', source: TutorialSource.prompt),
      );
      expect(controller.phase, TutorialPhase.mission);

      await tester.runAsync(() => controller.skip());
      expect(controller.phase, TutorialPhase.idle);
      expect(fires, 1);
    });

    testWidgets('does not fire for a Help mission', (tester) async {
      final controller = TutorialController();
      addTearDown(controller.dispose);
      var fires = 0;
      controller.onFinished = () => fires++;

      await tester.runAsync(
        () => controller.startMission('money', source: TutorialSource.help),
      );
      for (final step in TutorialMissions.money.steps) {
        if (step.nextOnly) {
          await controller.next();
        } else {
          controller.signal(step.signal!);
        }
        await tester.pump();
      }
      await tester.runAsync(() => controller.done());
      expect(fires, 0);

      await tester.runAsync(
        () => controller.startMission('journey', source: TutorialSource.help),
      );
      await tester.runAsync(() => controller.skip());
      expect(fires, 0);
    });

    testWidgets('does not fire on the between-mission Next chain', (
      tester,
    ) async {
      final controller = TutorialController();
      addTearDown(controller.dispose);
      var fires = 0;
      controller.onFinished = () => fires++;

      await tester.runAsync(
        () => controller.startMission('money', source: TutorialSource.prompt),
      );
      for (final step in TutorialMissions.money.steps) {
        if (step.nextOnly) {
          await controller.next();
        } else {
          controller.signal(step.signal!);
        }
        await tester.pump();
      }
      expect(controller.phase, TutorialPhase.complete);

      await tester.runAsync(controller.next);
      expect(controller.phase, TutorialPhase.mission);
      expect(controller.mission?.id, 'journey');
      expect(fires, 0);
    });
  });

  test('every step has a short title and a plain body', () {
    for (final mission in TutorialMissions.all) {
      expect(mission.label, isNotEmpty, reason: mission.id);
      for (final step in mission.steps) {
        expect(step.text.trim(), isNotEmpty, reason: step.id);
        expect(
          step.text.trim().split(RegExp(r'\s+')).length,
          lessThanOrEqualTo(6),
          reason: '${step.id} title is longer than six words',
        );
        expect(step.body.trim(), isNotEmpty, reason: step.id);
        expect(
          step.body.trim().split(RegExp(r'\s+')).length,
          lessThanOrEqualTo(25),
          reason: '${step.id} body is longer than 25 words',
        );
      }
    }
  });

  testWidgets('Next advances only a next-only step', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(() => controller.startMission('money'));

    // money.tab is an action step; Next is not its control.
    await controller.next();
    expect(controller.stepIndex, 0);

    controller.signal('nav.money');
    await tester.pump();
    expect(controller.stepIndex, 1);

    await controller.next();
    expect(controller.currentStep?.nextOnly, isFalse);
    expect(controller.stepIndex, 2);

    // money.add is an action step again.
    await controller.next();
    expect(controller.stepIndex, 2);
  });

  testWidgets('Around chains into Money with no complete card', (tester) async {
    final controller = TutorialController();
    addTearDown(controller.dispose);
    await tester.runAsync(
      () => controller.startMission('around', source: TutorialSource.prompt),
    );

    for (var i = 0; i < TutorialMissions.around.steps.length - 1; i++) {
      await controller.next();
      await tester.pump();
      expect(controller.phase, TutorialPhase.mission);
      expect(controller.mission?.id, TutorialMissions.aroundId);
    }

    // The last Next leaves the warm-up for Money directly.
    await tester.runAsync(controller.next);
    await tester.pump();
    expect(controller.phase, TutorialPhase.mission);
    expect(controller.mission?.id, TutorialMissions.moneyId);
    expect(controller.stepIndex, 0);
    expect(controller.isPracticing, isTrue);
    expect(
      await tester.runAsync(TutorialStore.completedMissions),
      isNot(contains(TutorialMissions.aroundId)),
    );
  });
}
