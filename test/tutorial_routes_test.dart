import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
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

TutorialMission _mission({
  String target = 'route.target',
  int? recoveryTab,
  String? recoveryHint,
  String? nextMissionId,
}) {
  return TutorialMission(
    id: 'test',
    label: 'Test',
    completeTitle: 'Test: done',
    completeBody: 'Practice data is gone.',
    nextMissionId: nextMissionId,
    steps: [
      TutorialStep(
        id: 'test.one',
        target: target,
        text: 'Tap the control',
        body: 'What this is and why.',
        signal: 'test.signal',
        recoveryTab: recoveryTab,
        recoveryHint: recoveryHint,
      ),
    ],
  );
}

/// A route with no transition, so a pop removes its targets in one frame and
/// the frame budget under test belongs to the overlay, not the animation.
Route<void> _instantRoute(Widget child) => PageRouteBuilder<void>(
  pageBuilder: (_, _, _) => child,
  transitionDuration: Duration.zero,
  reverseTransitionDuration: Duration.zero,
);

Widget _page({
  required String target,
  double top = 300,
  String? extraTarget,
  VoidCallback? onBackAreaTap,
}) {
  return Scaffold(
    body: Stack(
      children: [
        if (onBackAreaTap != null)
          Positioned(
            left: 0,
            top: 0,
            child: GestureDetector(
              key: const ValueKey('back-area'),
              behavior: HitTestBehavior.opaque,
              onTap: onBackAreaTap,
              child: const SizedBox(width: 56, height: 56),
            ),
          ),
        if (extraTarget != null)
          Positioned(
            left: 20,
            top: 100,
            child: TutorialTarget(
              name: extraTarget,
              child: const SizedBox(width: 100, height: 40),
            ),
          ),
        Positioned(
          left: 100,
          top: top,
          child: TutorialTarget(
            name: target,
            child: const SizedBox(width: 120, height: 48),
          ),
        ),
      ],
    ),
  );
}

Widget _overlayApp(TutorialController controller, {required Widget home}) {
  return MaterialApp(
    navigatorKey: controller.navigatorKey,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark(),
    navigatorObservers: [TutorialRouteObserver(controller)],
    builder: (context, child) => Stack(
      fit: StackFit.expand,
      children: [
        TutorialContainment(
          active: controller.isMissionRunning,
          excludeFocus: controller.isMissionRunning,
          proxyFocus: controller.proxyFocusNode,
          child: child ?? const SizedBox.shrink(),
        ),
        TutorialOverlay(controller: controller),
      ],
    ),
    home: home,
  );
}

Future<void> _setSurface(WidgetTester tester) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _phone;
  addTearDown(tester.view.reset);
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
      // these tests are about tutorial routing, not first-run setup.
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

  testWidgets('a pushed route pops and the fallback appears within 3 frames', (
    tester,
  ) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(
      _mission(target: 'modal.target', recoveryHint: 'Open the sheet again.'),
    );

    await tester.pumpWidget(
      _overlayApp(controller, home: const Scaffold(body: SizedBox.expand())),
    );
    await tester.pump();

    controller.navigatorKey.currentState!.push(
      _instantRoute(_page(target: 'modal.target', top: 500)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const ValueKey('tutorial-proxy')), findsOneWidget);
    expect(find.text('Open the sheet again.'), findsNothing);

    controller.navigatorKey.currentState!.pop();
    await tester.pump();
    // Three frames is the whole grace budget for a route that took its target
    // with it. No rotation, no twenty-frame retry.
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }

    expect(find.text('Open the sheet again.'), findsOneWidget);
    expect(find.byKey(const ValueKey('tutorial-proxy')), findsNothing);
  });

  testWidgets('the back hole exists only on a pushed PageRoute', (
    tester,
  ) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission(target: 'route.target'));
    var homeBackTaps = 0;
    var pushedBackTaps = 0;

    await tester.pumpWidget(
      _overlayApp(
        controller,
        home: _page(
          target: 'route.target',
          onBackAreaTap: () => homeBackTaps++,
        ),
      ),
    );
    await tester.pump();

    // Root Home has no back arrow, so the top-left 56x56 stays blocked.
    expect(controller.hasBackButton, isFalse);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(homeBackTaps, 0);

    controller.navigatorKey.currentState!.push(
      _instantRoute(
        _page(
          target: 'route.target',
          top: 500,
          onBackAreaTap: () => pushedBackTaps++,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // A real page with Home below it shows an app-bar back: the scrim exempts
    // exactly that box, so a finger there reaches the button.
    expect(controller.hasBackButton, isTrue);
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(pushedBackTaps, 1);

    // System Back is untouched by the scrim, and the exemption follows the
    // stack back to the root.
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump();
    expect(controller.hasBackButton, isFalse);
  });

  testWidgets('a closed modal step rewinds to the control that opened it', (
    tester,
  ) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(TutorialMissions.money);

    await tester.pumpWidget(
      _overlayApp(controller, home: _page(target: 'transactions.add')),
    );
    await tester.pump();

    // Walk to the chooser step on the page below, then push the route that
    // carries its control.
    controller.signal('nav.money');
    await tester.pump();
    // The summary is the new explain-only step; it advances with Next, not a
    // page signal.
    await controller.next();
    await tester.pump();
    controller.signal('money.addOpened');
    await tester.pump();
    expect(controller.currentStep?.id, 'money.out');

    controller.navigatorKey.currentState!.push(
      _instantRoute(_page(target: 'expense.out', top: 500)),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Tap Money out'), findsOneWidget);

    // Back closes the chooser. The step's control left with the route, so the
    // tour rewinds to Tap + rather than showing an unactable hint.
    controller.navigatorKey.currentState!.pop();
    for (var i = 0; i < 8; i++) {
      await tester.pump();
    }

    expect(controller.currentStep?.id, 'money.add');
    expect(find.text('Tap + to add an expense'), findsOneWidget);
    expect(find.text('Open the expense sheet again.'), findsNothing);
    expect(find.byKey(const ValueKey('tutorial-proxy')), findsOneWidget);
  });

  testWidgets('current-route resolution ignores a target on a covered route', (
    tester,
  ) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _overlayApp(
        controller,
        home: _page(
          target: 'shared.target',
          top: 100,
          extraTarget: 'home.only',
        ),
      ),
    );
    await tester.pump();

    final homeRect = TutorialRegistry.rectOfCurrent('shared.target');
    expect(homeRect, isNotNull);
    expect(TutorialRegistry.rectOfCurrent('home.only'), isNotNull);

    controller.navigatorKey.currentState!.push(
      _instantRoute(_page(target: 'shared.target', top: 600)),
    );
    await tester.pump();
    await tester.pump();

    final pushedRect = TutorialRegistry.rectOfCurrent('shared.target');
    expect(pushedRect, isNotNull);
    expect(pushedRect!.top, greaterThan(homeRect!.top));
    // The covered route's own target is invisible to the tour even though the
    // general registry can still find it for a fallback.
    expect(TutorialRegistry.rectOfCurrent('home.only'), isNull);
    expect(TutorialRegistry.rectOf('home.only'), isNotNull);

    controller.navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump();
    expect(TutorialRegistry.rectOfCurrent('home.only'), isNotNull);
  });

  testWidgets('end pops practice routes and returns to Overview', (
    tester,
  ) async {
    // Returning to the real Overview refreshes the home widget files.
    final temp = Directory.systemTemp.createTempSync('practice-routes');
    const path = MethodChannel('plugins.flutter.io/path_provider');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(path, (call) async => temp.path);
    addTearDown(() {
      messenger.setMockMethodCallHandler(path, null);
      if (temp.existsSync()) temp.deleteSync(recursive: true);
    });
    await _setSurface(tester);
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
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    final controller = TutorialController.maybeOf(
      tester.element(find.byType(HomeScreen)),
    )!;

    // Leave Overview so the return to index 2 is a real change.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Trips'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(JourneysScreen), findsOneWidget);

    controller.debugBegin(TutorialMissions.money);
    await tester.pump();

    unawaited(
      controller.navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('practice route')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('practice route'), findsOneWidget);

    await tester.runAsync(controller.end);
    await tester.pumpAndSettle();

    expect(controller.phase, TutorialPhase.idle);
    expect(find.text('practice route'), findsNothing);
    expect(find.byType(OverviewScreen), findsOneWidget);
    expect(find.byType(JourneysScreen), findsNothing);
  });

  testWidgets('a Help complete card has Done and Skip but no Next', (
    tester,
  ) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission(nextMissionId: 'journey'));

    await tester.pumpWidget(
      _overlayApp(controller, home: _page(target: 'route.target')),
    );
    await tester.pump();
    controller.signal('test.signal');
    await tester.pump();

    expect(controller.phase, TutorialPhase.complete);
    expect(find.text('Test: done'), findsOneWidget);
    expect(find.text('Next: Journey'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('a prompt complete card keeps Next', (tester) async {
    await _setSurface(tester);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(
      _mission(nextMissionId: 'journey'),
      source: TutorialSource.prompt,
    );

    await tester.pumpWidget(
      _overlayApp(controller, home: _page(target: 'route.target')),
    );
    await tester.pump();
    controller.signal('test.signal');
    await tester.pump();

    expect(controller.phase, TutorialPhase.complete);
    expect(find.text('Next: Journey'), findsOneWidget);
    expect(find.text('Skip tutorial'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
  });
}
