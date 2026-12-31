import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_overlay.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';

const Size _phone = Size(412, 915);

TutorialMission _mission() {
  return const TutorialMission(
    id: 'test',
    label: 'Test',
    completeTitle: 'Test: done',
    completeBody: 'Practice data is gone.',
    steps: [
      TutorialStep(
        id: 'test.one',
        target: 'focus.target',
        text: 'Tap the spotlit action',
        body: 'What this is and why.',
        signal: 'test.signal',
        recoveryTab: null,
        recoveryHint: 'Find the action again.',
      ),
    ],
  );
}

TutorialMission _textMission() {
  return const TutorialMission(
    id: 'test',
    label: 'Test',
    completeTitle: 'Test: done',
    completeBody: 'Practice data is gone.',
    steps: [
      TutorialStep(
        id: 'test.text',
        target: 'focus.text',
        text: 'Type a name',
        body: 'What this is and why.',
        signal: 'test.text',
        recoveryTab: null,
        recoveryHint: 'Find the field again.',
        acceptsText: true,
      ),
    ],
  );
}

class _Counters {
  int target = 0;
  int background = 0;
}

Widget _underlay(_Counters counters, FocusNode backgroundFocus) {
  return Scaffold(
    key: const ValueKey('focus-underlay'),
    body: Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: TextButton(
              key: const ValueKey('background-button'),
              focusNode: backgroundFocus,
              onPressed: () => counters.background++,
              child: const Text('Background settings'),
            ),
          ),
        ),
        Positioned(
          left: 120,
          top: 300,
          child: TutorialTarget(
            name: 'focus.target',
            child: TextButton(
              key: const ValueKey('target-button'),
              onPressed: () => counters.target++,
              child: const Text('Spotlit action'),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _textUnderlay(
  _Counters counters,
  FocusNode backgroundFocus,
  FocusNode textFocus,
  TextEditingController textController,
) {
  return Scaffold(
    key: const ValueKey('focus-underlay'),
    body: Stack(
      children: [
        Positioned.fill(
          child: Center(
            child: TextButton(
              key: const ValueKey('background-button'),
              focusNode: backgroundFocus,
              onPressed: () => counters.background++,
              child: const Text('Background settings'),
            ),
          ),
        ),
        Positioned(
          left: 60,
          top: 300,
          child: SizedBox(
            width: 292,
            child: TutorialTarget(
              name: 'focus.text',
              child: TextField(
                key: const ValueKey('text-target'),
                controller: textController,
                focusNode: textFocus,
                decoration: const InputDecoration(hintText: 'Pack name'),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _app(
  TutorialController controller,
  _Counters counters,
  FocusNode backgroundFocus, {
  Widget? home,
}) {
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
    home: home ?? _underlay(counters, backgroundFocus),
  );
}

Future<void> _setSurface(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(_phone);
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

bool _isWithin(BuildContext? context, Key key) {
  var found = false;
  context?.visitAncestorElements((element) {
    if (element.widget.key == key) {
      found = true;
      return false;
    }
    return true;
  });
  return found;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TutorialRegistry.reset();
  });

  tearDown(TutorialRegistry.reset);

  testWidgets('the background is not in the semantics tree; proxy names the '
      'step', (tester) async {
    await _setSurface(tester);
    final counters = _Counters();
    final backgroundFocus = FocusNode();
    addTearDown(backgroundFocus.dispose);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(controller, counters, backgroundFocus));
    await tester.pump();
    await tester.pump();

    final proxy = tester.getSemantics(
      find.byKey(const ValueKey('tutorial-proxy')),
    );
    expect(proxy.getSemanticsData().label, 'Tap the spotlit action');
    expect(proxy.getSemanticsData().flagsCollection.isButton, isTrue);
    expect(find.bySemanticsLabel(RegExp('Step 1 of 1')), findsOneWidget);
    expect(find.bySemanticsLabel('Background settings'), findsNothing);
    expect(find.bySemanticsLabel('Spotlit action'), findsNothing);
    semantics.dispose();
  });

  testWidgets('Tab stops stay in the overlay and Enter drives the target', (
    tester,
  ) async {
    await _setSurface(tester);
    final counters = _Counters();
    final backgroundFocus = FocusNode();
    addTearDown(backgroundFocus.dispose);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(_app(controller, counters, backgroundFocus));
    await tester.pump();
    await tester.pump();

    final focus = FocusManager.instance.primaryFocus;
    expect(backgroundFocus.hasFocus, isFalse);
    expect(_isWithin(focus?.context, const ValueKey('tutorial-layer')), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(counters.target, 1);
    expect(counters.background, 0);
  });

  testWidgets('Tab cycles only overlay stops while a step is active', (
    tester,
  ) async {
    await _setSurface(tester);
    final counters = _Counters();
    final backgroundFocus = FocusNode();
    addTearDown(backgroundFocus.dispose);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    await tester.pumpWidget(_app(controller, counters, backgroundFocus));
    await tester.pump();
    await tester.pump();

    for (var i = 0; i < 10; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(backgroundFocus.hasFocus, isFalse);
      expect(
        _isWithin(
          FocusManager.instance.primaryFocus?.context,
          const ValueKey('tutorial-layer'),
        ),
        isTrue,
        reason: 'Tab left the overlay on press ${i + 1}',
      );
    }
  });

  testWidgets('a typable step keeps its field but Tab never leaves the '
      'overlay', (tester) async {
    await _setSurface(tester);
    final counters = _Counters();
    final backgroundFocus = FocusNode();
    final textFocus = FocusNode();
    final textController = TextEditingController();
    addTearDown(backgroundFocus.dispose);
    addTearDown(textFocus.dispose);
    addTearDown(textController.dispose);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_textMission());

    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      _app(
        controller,
        counters,
        backgroundFocus,
        home: _textUnderlay(
          counters,
          backgroundFocus,
          textFocus,
          textController,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    // The step takes text, so focus is not excluded and its field is typable.
    expect(controller.currentStepAcceptsText, isTrue);
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('text-target'))),
    );
    await tester.pump();
    expect(textFocus.hasFocus, isTrue);

    await tester.enterText(
      find.byKey(const ValueKey('text-target')),
      'Goa bag',
    );
    await tester.pump();
    expect(find.text('Goa bag'), findsOneWidget);
    expect(textController.text, 'Goa bag');

    // Tab sends focus to the tour, not the app behind it.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(textFocus.hasFocus, isFalse);
    expect(backgroundFocus.hasFocus, isFalse);
    expect(
      _isWithin(
        FocusManager.instance.primaryFocus?.context,
        const ValueKey('tutorial-layer'),
      ),
      isTrue,
    );

    for (var i = 0; i < 6; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(backgroundFocus.hasFocus, isFalse);
      expect(
        _isWithin(
          FocusManager.instance.primaryFocus?.context,
          const ValueKey('tutorial-layer'),
        ),
        isTrue,
        reason: 'Tab left the overlay on press ${i + 1}',
      );
    }

    // The same from the field in the other direction.
    await tester.tapAt(
      tester.getCenter(find.byKey(const ValueKey('text-target'))),
    );
    await tester.pump();
    expect(textFocus.hasFocus, isTrue);
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(textFocus.hasFocus, isFalse);
      expect(backgroundFocus.hasFocus, isFalse);
      expect(
        _isWithin(
          FocusManager.instance.primaryFocus?.context,
          const ValueKey('tutorial-layer'),
        ),
        isTrue,
        reason: 'Shift+Tab left the overlay on press ${i + 1}',
      );
    }

    expect(find.bySemanticsLabel('Background settings'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the complete card is the only focusable surface', (
    tester,
  ) async {
    await _setSurface(tester);
    final counters = _Counters();
    final backgroundFocus = FocusNode();
    addTearDown(backgroundFocus.dispose);
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(_mission());

    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_app(controller, counters, backgroundFocus));
    await tester.pump();
    await tester.pump();

    controller.signal('test.signal');
    await tester.pump();
    await tester.pump();

    expect(controller.phase, TutorialPhase.complete);
    expect(find.byKey(const ValueKey('tutorial-proxy')), findsNothing);
    expect(find.bySemanticsLabel('Background settings'), findsNothing);

    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(backgroundFocus.hasFocus, isFalse);
      expect(
        _isWithin(
          FocusManager.instance.primaryFocus?.context,
          const ValueKey('tutorial-complete'),
        ),
        isTrue,
        reason: 'Tab left the complete card on press ${i + 1}',
      );
    }
    semantics.dispose();
  });
}
