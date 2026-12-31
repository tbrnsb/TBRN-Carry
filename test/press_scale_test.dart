import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/press_scale.dart';

import 'test_viewports.dart';

Widget _wrap(Widget child, {bool disableAnimations = false}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  builder: (context, home) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
    child: home!,
  ),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  const targetKey = ValueKey('press-target');
  const target = SizedBox(key: targetKey, width: 100, height: 100);

  Finder transformIn(WidgetTester tester) => find.descendant(
    of: find.byType(PressScale),
    matching: find.byType(Transform),
  );

  double scaleIn(WidgetTester tester) =>
      tester.widget<Transform>(transformIn(tester)).transform.storage[0];

  void expectIdentityAtRest(WidgetTester tester) {
    expect(transformIn(tester), findsOneWidget);
    expect(
      tester.widget<Transform>(transformIn(tester)).transform.isIdentity(),
      isTrue,
      reason: 'the interactive wrapper should not scale the child at rest',
    );
    expect(
      tester.binding.transientCallbackCount,
      0,
      reason: 'no ticker should run at rest',
    );
  }

  testWidgets(
    'down scales toward 0.97, keeps layout, and up returns to identity',
    (tester) async {
      useViewport(tester, const Size(400, 400));
      await tester.pumpWidget(_wrap(const PressScale(child: target)));
      expectIdentityAtRest(tester);
      expect(tester.getSize(find.byKey(targetKey)), const Size(100, 100));

      final gesture = await tester.startGesture(
        tester.getCenter(find.byKey(targetKey)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(transformIn(tester), findsOneWidget);
      final midway = scaleIn(tester);
      expect(midway, greaterThan(0.97));
      expect(midway, lessThan(1.0));
      // The transform is paint-only: the layout box is unchanged.
      expect(tester.getSize(find.byKey(targetKey)), const Size(100, 100));

      await tester.pump(const Duration(milliseconds: 60));
      expect(scaleIn(tester), closeTo(0.97, 1e-6));

      await gesture.up();
      await tester.pump();
      await tester.pumpAndSettle();
      expectIdentityAtRest(tester);
      expect(tester.getSize(find.byKey(targetKey)), const Size(100, 100));
    },
  );

  testWidgets('reduced motion never renders a Transform', (tester) async {
    useViewport(tester, const Size(400, 400));
    await tester.pumpWidget(
      _wrap(const PressScale(child: target), disableAnimations: true),
    );
    expect(transformIn(tester), findsNothing);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(targetKey)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(transformIn(tester), findsNothing);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(transformIn(tester), findsNothing);
  });

  testWidgets('a pointer moving more than 12dp cancels the press', (
    tester,
  ) async {
    useViewport(tester, const Size(400, 400));
    await tester.pumpWidget(_wrap(const PressScale(child: target)));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(targetKey)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(transformIn(tester), findsOneWidget);

    // Inside the cancel radius the press stays.
    await gesture.moveBy(const Offset(11, 0));
    await tester.pump();
    expect(transformIn(tester), findsOneWidget);

    // Past it, the gesture belongs to the list/map/slider, not the press.
    await gesture.moveBy(const Offset(3, 0));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(transformIn(tester), findsOneWidget);
    expect(scaleIn(tester), 1.0);

    // Returning within the radius does not re-arm while the pointer is down.
    await gesture.moveBy(const Offset(-14, 0));
    await tester.pump();
    expect(transformIn(tester), findsOneWidget);
    expect(scaleIn(tester), 1.0);

    await gesture.up();
    await tester.pumpAndSettle();
    expectIdentityAtRest(tester);
  });

  testWidgets('disabled PressScale leaves the child untouched', (tester) async {
    useViewport(tester, const Size(400, 400));
    await tester.pumpWidget(
      _wrap(const PressScale(enabled: false, child: target)),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(targetKey)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    expect(transformIn(tester), findsNothing);
    expect(
      find.descendant(
        of: find.byType(PressScale),
        matching: find.byType(Listener),
      ),
      findsNothing,
    );
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a child InkWell still receives taps', (tester) async {
    useViewport(tester, const Size(400, 400));
    var taps = 0;
    await tester.pumpWidget(
      _wrap(
        PressScale(
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => taps++,
              child: const SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byType(InkWell));
    await tester.pumpAndSettle();
    expect(taps, 1);
    expectIdentityAtRest(tester);
  });

  testWidgets(
    'a held press across animation frames fires the tap exactly once',
    (tester) async {
      useViewport(tester, const Size(400, 400));
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          PressScale(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: () => taps++,
                child: const SizedBox(width: 100, height: 100),
              ),
            ),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(InkWell)),
      );
      await tester.pump();
      // The animation advances across several frames while the finger is down.
      await tester.pump(const Duration(milliseconds: 45));
      await tester.pump(const Duration(milliseconds: 45));
      await tester.pump(const Duration(milliseconds: 180));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
    },
  );

  testWidgets(
    'a held press on a wrapped AppButton fires onPressed exactly once',
    (tester) async {
      useViewport(tester, const Size(400, 400));
      var presses = 0;
      await tester.pumpWidget(
        _wrap(AppButton.primary(label: 'Save', onPressed: () => presses++)),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AppButton)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      await tester.pump(const Duration(milliseconds: 45));
      await tester.pump(const Duration(milliseconds: 180));

      await gesture.up();
      await tester.pumpAndSettle();
      expect(presses, 1);
    },
  );

  testWidgets('a held press preserves the child element and its state', (
    tester,
  ) async {
    useViewport(tester, const Size(400, 400));
    var created = 0;
    var disposed = 0;
    await tester.pumpWidget(
      _wrap(
        PressScale(
          child: _StateProbe(
            onInit: () => created++,
            onDispose: () => disposed++,
          ),
        ),
      ),
    );
    expect(created, 1);
    expect(disposed, 0);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(_StateProbe)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(created, 1, reason: 'the press remounted the child subtree');
    expect(disposed, 0, reason: 'the press disposed the child state');

    await tester.pump(const Duration(milliseconds: 45));
    await tester.pump(const Duration(milliseconds: 180));
    expect(created, 1);
    expect(disposed, 0);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(created, 1);
    expect(disposed, 0);
  });
}

class _StateProbe extends StatefulWidget {
  const _StateProbe({required this.onInit, required this.onDispose});

  final VoidCallback onInit;
  final VoidCallback onDispose;

  @override
  State<_StateProbe> createState() => _StateProbeState();
}

class _StateProbeState extends State<_StateProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 100, height: 100);
}
