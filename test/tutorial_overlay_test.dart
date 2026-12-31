import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_overlay.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';

/// §9.4 against a small harness, not a real screen: one target, a full-screen
/// background and the AppBar corners the scrim must treat differently.
const Size _phone = Size(412, 915);

TutorialMission _mission({
  String target = 'overlay.target',
  String text = 'Tap the control',
  String body = 'What this is and why.',
  String? signal = 'test.signal',
  int? recoveryTab = 0,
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
        text: text,
        body: body,
        signal: signal,
        recoveryTab: recoveryTab,
        recoveryHint: recoveryHint,
      ),
    ],
  );
}

class _Counters {
  int target = 0;
  int back = 0;
  int gear = 0;
  int background = 0;
}

Widget _underlay({
  required _Counters counters,
  double top = 200,
  String targetName = 'overlay.target',
}) {
  return Stack(
    children: [
      Positioned.fill(
        child: GestureDetector(
          key: const ValueKey('background-tap'),
          behavior: HitTestBehavior.opaque,
          onTap: () => counters.background++,
        ),
      ),
      Positioned(
        left: 120,
        top: top,
        child: TutorialTarget(
          name: targetName,
          child: GestureDetector(
            key: const ValueKey('target-tap'),
            behavior: HitTestBehavior.opaque,
            onTap: () => counters.target++,
            child: SizedBox(
              key: const ValueKey('overlay-target-child'),
              width: 120,
              height: 48,
              child: Semantics(
                label: 'Underlay target',
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
      Positioned(
        left: 0,
        top: 0,
        child: GestureDetector(
          key: const ValueKey('back-tap'),
          behavior: HitTestBehavior.opaque,
          onTap: () => counters.back++,
          child: const SizedBox(width: 56, height: 56),
        ),
      ),
      Positioned(
        right: 0,
        top: 0,
        child: GestureDetector(
          key: const ValueKey('gear-tap'),
          behavior: HitTestBehavior.opaque,
          onTap: () => counters.gear++,
          child: const SizedBox(width: 48, height: 48),
        ),
      ),
    ],
  );
}

Widget _rightAnchoredUnderlay({required _Counters counters}) {
  return Stack(
    children: [
      Positioned(
        right: 24,
        top: 80,
        child: TutorialTarget(
          name: 'overlay.target',
          child: GestureDetector(
            key: const ValueKey('target-tap'),
            behavior: HitTestBehavior.opaque,
            onTap: () => counters.target++,
            child: const SizedBox(
              key: ValueKey('overlay-target-child'),
              width: 120,
              height: 48,
            ),
          ),
        ),
      ),
    ],
  );
}

/// A target built far below the fold inside a real scroll view, so it has a
/// rect before the overlay scrolls it into view.
Widget _scrollUnderlay({required _Counters counters}) {
  return SingleChildScrollView(
    key: const ValueKey('scroll-underlay'),
    child: Column(
      children: [
        const SizedBox(height: 1200),
        Center(
          child: TutorialTarget(
            name: 'overlay.target',
            child: GestureDetector(
              key: const ValueKey('target-tap'),
              behavior: HitTestBehavior.opaque,
              onTap: () => counters.target++,
              child: const SizedBox(
                key: ValueKey('overlay-target-child'),
                width: 120,
                height: 48,
              ),
            ),
          ),
        ),
        const SizedBox(height: 800),
      ],
    ),
  );
}

Widget _app(
  TutorialController controller, {
  Widget? underlay,
  double textScale = 1,
  double keyboard = 0,
}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    navigatorKey: controller.navigatorKey,
    home: Builder(
      builder: (context) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: TextScaler.linear(textScale),
            viewInsets: EdgeInsets.only(bottom: keyboard),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              underlay ?? const SizedBox.shrink(),
              TutorialOverlay(controller: controller),
            ],
          ),
        );
      },
    ),
  );
}

Future<void> _setSurface(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

Future<void> _settleFallback(WidgetTester tester) async {
  // The retry loop runs once per frame; twenty attempts plus a few builds.
  for (var i = 0; i < 26; i++) {
    await tester.pump();
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TutorialRegistry.reset();
  });

  tearDown(TutorialRegistry.reset);

  testWidgets('the hole passes taps; the scrim blocks the rest', (
    tester,
  ) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _app(controller, underlay: _underlay(counters: counters)),
    );
    await tester.pump();

    final target = tester.getRect(
      find.byKey(const ValueKey('overlay-target-child')),
    );
    expect(find.byKey(const ValueKey('tutorial-bubble')), findsOneWidget);

    await tester.tapAt(target.center);
    await tester.pump();
    expect(counters.target, 1);

    // Root Home has no back arrow: the AppBar leading box is NOT exempt, so a
    // tap there is swallowed. The gear at the other end is blocked too.
    await tester.tapAt(const Offset(20, 20));
    await tester.pump();
    expect(counters.back, 0);

    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('gear-tap'))),
    );
    await tester.pump();
    expect(counters.gear, 0);

    await tester.tapAt(const Offset(60, 700));
    await tester.pump();
    expect(counters.background, 0);

    // A point inside the inflated rect but outside its rounded corner is
    // swallowed rather than passed to the full-screen background.
    final hole = target.inflate(8);
    await tester.tapAt(hole.topLeft + const Offset(1, 1));
    await tester.pump();
    expect(counters.background, 0);
  });

  testWidgets('a scrolled-in target re-resolves the hole', (tester) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _app(controller, underlay: _scrollUnderlay(counters: counters)),
    );
    await tester.pumpAndSettle();

    final target = tester.getRect(
      find.byKey(const ValueKey('overlay-target-child')),
    );
    expect(target.top, greaterThanOrEqualTo(0));
    expect(target.bottom, lessThanOrEqualTo(_phone.height));

    // The hole moved with the scroll; a tap at its centre reaches the control.
    // Without the rebuild the hole still sits at the pre-scroll rect.
    await tester.tapAt(target.center);
    await tester.pump();
    expect(counters.target, 1);
  });

  testWidgets('the keyboard pushes the bubble above it and keeps Skip', (
    tester,
  ) async {
    await _setSurface(tester, const Size(412, 800));
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _app(
        controller,
        keyboard: 300,
        underlay: _underlay(counters: counters, top: 650),
      ),
    );
    await tester.pump();

    final bubble = tester.getRect(
      find.byKey(const ValueKey('tutorial-bubble')),
    );
    expect(bubble.bottom, lessThanOrEqualTo(800 - 300));
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets('rotation re-resolves the target without an edit', (
    tester,
  ) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _app(controller, underlay: _underlay(counters: counters)),
    );
    await tester.pump();

    await tester.binding.setSurfaceSize(const Size(915, 412));
    // setSurfaceSize moves the render view; MediaQuery follows the test view,
    // so a real rotation has to move both or the bubble is laid out for the
    // old screen while the page is drawn for the new one.
    tester.view.physicalSize = const Size(915, 412);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    // The first frame lays out the new size; the overlay re-resolves on the
    // next one, which is the behaviour under test.
    await tester.pump();
    await tester.pump();

    expect(tester.takeException(), isNull);
    final bubble = tester.getRect(
      find.byKey(const ValueKey('tutorial-bubble')),
    );
    expect(bubble.left, greaterThanOrEqualTo(0));
    expect(bubble.right, lessThanOrEqualTo(915));
    expect(bubble.top, greaterThanOrEqualTo(0));
    expect(bubble.bottom, lessThanOrEqualTo(412));
  });

  testWidgets('a rotation re-resolves the hole after the settle window', (
    tester,
  ) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _app(controller, underlay: _rightAnchoredUnderlay(counters: counters)),
    );
    await tester.pump();

    // Let the per-step settle window expire. In the device run the tour had
    // been idle for minutes before the rotation, so its self-rebuild was long
    // gone; only the metric observer can re-resolve now.
    for (var i = 0; i < 70; i++) {
      await tester.pump();
    }

    await tester.binding.setSurfaceSize(const Size(915, 412));
    await tester.pump();
    await tester.pump();

    final target = tester.getRect(
      find.byKey(const ValueKey('overlay-target-child')),
    );
    final proxy = tester.getRect(find.byKey(const ValueKey('tutorial-proxy')));
    expect(proxy, target);
    expect(target.right, closeTo(915 - 24, 0.01));

    // The proxy still forwards at the new position.
    await tester.tapAt(target.center);
    await tester.pump();
    expect(counters.target, 1);
  });

  testWidgets('1.6x keeps Skip visible and does not overflow', (tester) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(
      _mission(text: 'Tap the control and keep the practice sheet open'),
    );

    await tester.pumpWidget(
      _app(
        controller,
        textScale: 1.6,
        underlay: _underlay(counters: counters, top: 320),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.text('Skip'), findsOneWidget);
    final bubble = tester.getRect(
      find.byKey(const ValueKey('tutorial-bubble')),
    );
    expect(bubble.height, lessThanOrEqualTo(_phone.height * 0.42));
  });

  testWidgets('a tab fallback offers Show me and Skip', (tester) async {
    await _setSurface(tester, _phone);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission(target: 'missing.target', recoveryTab: 2));

    await tester.pumpWidget(_app(controller));
    await _settleFallback(tester);

    expect(find.text('This step is on Overview.'), findsOneWidget);
    expect(find.text('Show me'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Show me'));
    await tester.pump();
    expect(controller.requestedTab, 2);
  });

  testWidgets('a modal fallback offers only its hint and Skip', (tester) async {
    await _setSurface(tester, _phone);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(
      _mission(
        target: 'missing.modal',
        recoveryTab: null,
        recoveryHint: 'Open the trip picker again.',
      ),
    );

    await tester.pumpWidget(_app(controller));
    await _settleFallback(tester);

    expect(find.text('Open the trip picker again.'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Show me'), findsNothing);
  });

  testWidgets('first run can continue or skip the rest from a complete card', (
    tester,
  ) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(
      _mission(nextMissionId: 'journey'),
      source: TutorialSource.prompt,
    );

    await tester.pumpWidget(
      _app(controller, underlay: _underlay(counters: counters)),
    );
    await tester.pump();

    controller.signal('test.signal');
    await tester.pump();

    expect(controller.phase, TutorialPhase.complete);
    expect(find.text('Test: done'), findsOneWidget);
    expect(find.text('Practice data is gone.'), findsOneWidget);
    expect(find.text('Next: Journey'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
    expect(find.text('Skip tutorial'), findsOneWidget);
  });

  testWidgets('a full Help replay keeps the chain Next on the complete card', (
    tester,
  ) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(
      _mission(nextMissionId: 'journey'),
      source: TutorialSource.helpTour,
    );

    await tester.pumpWidget(
      _app(controller, underlay: _underlay(counters: counters)),
    );
    await tester.pump();

    controller.signal('test.signal');
    await tester.pump();

    expect(controller.phase, TutorialPhase.complete);
    expect(find.text('Next: Journey'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
  });

  testWidgets(
    'the bubble is a live region, the counter is read, Skip is named',
    (tester) async {
      await _setSurface(tester, _phone);
      final counters = _Counters();
      final controller = TutorialController();
      addTearDown(controller.dispose);
      controller.debugBegin(_mission());

      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        _app(controller, underlay: _underlay(counters: counters)),
      );
      await tester.pump();

      final node = tester.getSemantics(
        find.byKey(const ValueKey('tutorial-bubble')),
      );
      expect(node.getSemanticsData().flagsCollection.isLiveRegion, isTrue);
      expect(node.getSemanticsData().label, contains('What this is and why.'));
      expect(find.bySemanticsLabel(RegExp('Step 1 of 1')), findsOneWidget);
      expect(find.text('Test · 1 of 1'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Skip')), findsOneWidget);
      // The Navigator is not excluded: the target is still discoverable.
      expect(find.bySemanticsLabel('Underlay target'), findsOneWidget);
      semantics.dispose();
    },
  );

  testWidgets('a next-only step shows Next and advances with it', (
    tester,
  ) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission(signal: null));

    await tester.pumpWidget(
      _app(controller, underlay: _underlay(counters: counters)),
    );
    await tester.pump();

    expect(find.text('Next'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(controller.phase, TutorialPhase.complete);
  });

  testWidgets('an action step shows Skip but no Next', (tester) async {
    await _setSurface(tester, _phone);
    final counters = _Counters();
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(
      _app(controller, underlay: _underlay(counters: counters)),
    );
    await tester.pump();

    expect(find.text('Next'), findsNothing);
    expect(find.text('Skip'), findsOneWidget);
  });
}
