import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_overlay.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';

import 'visual_smoke_test.dart' show initTestStorage;

const Size _phone = Size(412, 915);

class _NoopHomeWidgetPlatform implements HomeWidgetPlatform {
  @override
  Future<void> saveSnapshot(String json) async {}

  @override
  Future<void> updateWidgets() async {}
}

TutorialMission _mission() {
  return const TutorialMission(
    id: 'test',
    label: 'Test',
    completeTitle: 'Test: done',
    completeBody: 'Practice data is gone.',
    steps: [
      TutorialStep(
        id: 'test.one',
        target: 'touch.target',
        text: 'Tap the control',
        body: 'What this is and why.',
        signal: 'test.signal',
        recoveryTab: 0,
      ),
    ],
  );
}

Widget _overlayApp(TutorialController controller, {Widget? home}) {
  return MaterialApp(
    navigatorKey: controller.navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    builder: (context, child) => Stack(
      fit: StackFit.expand,
      children: [
        TutorialContainment(
          active: controller.isMissionRunning,
          excludeFocus:
              controller.isMissionRunning && !controller.currentStepAcceptsText,
          proxyFocus: controller.proxyFocusNode,
          child: child ?? const SizedBox.shrink(),
        ),
        TutorialOverlay(controller: controller),
      ],
    ),
    home:
        home ??
        Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 120,
                top: 300,
                child: TutorialTarget(
                  name: 'touch.target',
                  child: const SizedBox(width: 120, height: 48),
                ),
              ),
            ],
          ),
        ),
  );
}

Future<void> _setSurface(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _phone;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester, {int ms = 400}) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'tutorial.v1.prompt_dismissed': true,
      // MainApp would otherwise push the one-time appearance setup over Home;
      // these tests are about mission touch handling, not first-run setup.
      'appearance_setup_seen': true,
    });
    TutorialRegistry.reset();
    await StorageService().clear();
    await StorageService.practice().initializePractice();
    await StorageService.practice().clearPractice();
    await TutorialSession.end();
    PracticeMode.active = false;
  });

  tearDown(() async {
    TutorialRegistry.reset();
    await TutorialSession.end();
  });

  testWidgets('the overlay Skip responds at its visible centre', (
    tester,
  ) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(_overlayApp(controller));
    await tester.pump();
    expect(find.text('Skip'), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.text('Skip')));
    await tester.pump();
    await _settle(tester);

    expect(controller.phase, TutorialPhase.idle);
    expect(TutorialSession.isActive, isFalse);
    expect(find.text('Skip'), findsNothing);
  });

  testWidgets('a target inside a scrollable receives the forwarded tap', (
    tester,
  ) async {
    await _setSurface(tester);
    var taps = 0;
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _overlayApp(
        controller,
        home: Scaffold(
          body: ListView(
            padding: EdgeInsets.zero,
            children: [
              const SizedBox(height: 420),
              Center(
                child: TutorialTarget(
                  name: 'touch.target',
                  child: ElevatedButton(
                    key: const ValueKey('scroll-target'),
                    onPressed: () => taps++,
                    child: const Text('Scroll target'),
                  ),
                ),
              ),
              const SizedBox(height: 600),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpAndSettle();

    final centre = tester.getCenter(
      find.byKey(const ValueKey('scroll-target')),
    );
    await tester.tapAt(centre);
    await tester.pump();
    await tester.pump();

    expect(taps, 1);
  });

  testWidgets('a tap outside the hole does nothing', (tester) async {
    await _setSurface(tester);
    var taps = 0;
    var background = 0;
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _overlayApp(
        controller,
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  key: const ValueKey('touch-background'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => background++,
                ),
              ),
              Positioned(
                left: 120,
                top: 300,
                child: TutorialTarget(
                  name: 'touch.target',
                  child: ElevatedButton(
                    key: const ValueKey('touch-button'),
                    onPressed: () => taps++,
                    child: const Text('Spotlit'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tapAt(const Offset(20, 760));
    await tester.pump();
    await tester.pump();

    expect(taps, 0);
    expect(background, 0);
  });

  testWidgets('a target that already works fires once, not twice', (
    tester,
  ) async {
    await _setSurface(tester);
    var taps = 0;
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _overlayApp(
        controller,
        home: Scaffold(
          body: Stack(
            children: [
              Positioned(
                left: 120,
                top: 300,
                child: TutorialTarget(
                  name: 'touch.target',
                  child: ElevatedButton(
                    key: const ValueKey('once-target'),
                    onPressed: () {
                      taps++;
                      controller.signal('test.signal');
                    },
                    child: const Text('Once'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('once-target'))),
    );
    await tester.pump();
    // Past the 250ms centre fallback: the step advanced, so it must be skipped.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();
    await tester.pump();

    expect(taps, 1);
    expect(controller.phase, TutorialPhase.complete);
  });

  testWidgets('the Money Add button target advances from a tap at its centre', (
    tester,
  ) async {
    await _setSurface(tester);
    final hiveDir = Directory.systemTemp.createTempSync('tutorial_touch');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => hiveDir.path,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
    });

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
        homeWidgetPlatform: _NoopHomeWidgetPlatform(),
      ),
    );
    await tester.pump();
    await _settle(tester);
    await _settle(tester);

    final controller = TutorialController.maybeOf(
      tester.element(find.byType(HomeScreen)),
    )!;
    await tester.runAsync(() => controller.startMission('money'));
    await _settle(tester);

    // The dock step, tapped at the label's centre.
    await tester.tapAt(
      tester.getCenter(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Transactions'),
        ),
      ),
    );
    await _settle(tester);
    expect(controller.stepIndex, 1);
    // The slip builds once the practice ledger has loaded; the Add button exists
    // before it, so wait for the overlay to resolve it and draw the bubble.
    for (
      var i = 0;
      i < 40 && find.text('Your money at a glance').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('Your money at a glance'), findsOneWidget);

    // The summary explainer advances with Next.
    await tester.tap(find.text('Next'));
    await _settle(tester);
    expect(controller.stepIndex, 2);

    // The Money Add button, tapped where it is actually painted.
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('transactions-add'))),
    );
    await _settle(tester);
    for (
      var i = 0;
      i < 40 && find.text('Tap Money out').evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(controller.stepIndex, 3);
    expect(find.text('Tap Money out'), findsOneWidget);

    await tester.runAsync(controller.skip);
    await _settle(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() => StorageService().clear());
  });
}
