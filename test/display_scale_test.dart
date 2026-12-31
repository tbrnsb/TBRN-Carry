import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/widgets/display_scale.dart';

import 'test_viewports.dart';

/// The display scale's contract is a single sentence: the subtree is told the
/// screen is `1 / scale` of its real size and then painted back up. These tests
/// read the [MediaQuery] the subtree actually receives, which is the fact every
/// screen, sheet, dialog and overlay depends on.
///
/// The real size and the insets are all divisible by both 0.5 and 1.5, so an
/// exact integer comparison is meaningful and a rounding slip cannot hide.
void main() {
  const realSize = Size(600, 900);
  const data = MediaQueryData(
    size: realSize,
    devicePixelRatio: 2,
    padding: EdgeInsets.fromLTRB(12, 24, 36, 48),
    viewPadding: EdgeInsets.fromLTRB(18, 30, 42, 54),
    viewInsets: EdgeInsets.fromLTRB(6, 9, 12, 120),
    textScaler: TextScaler.linear(1.3),
  );

  MediaQueryData? seen;

  Widget capture() => Builder(
    builder: (context) {
      seen = MediaQuery.of(context);
      return const SizedBox.expand();
    },
  );

  Future<void> pumpAt(WidgetTester tester, double scale) async {
    seen = null;
    await tester.pumpWidget(
      MediaQuery(
        data: data,
        child: DisplayScale(scale: scale, child: capture()),
      ),
    );
  }

  testWidgets('at 0.5 the subtree gets double the logical screen', (
    tester,
  ) async {
    useViewport(tester, realSize);
    await pumpAt(tester, 0.5);

    expect(seen, isNotNull);
    expect(seen!.size, const Size(1200, 1800));
    expect(seen!.padding, const EdgeInsets.fromLTRB(24, 48, 72, 96));
    expect(seen!.viewPadding, const EdgeInsets.fromLTRB(36, 60, 84, 108));
    expect(seen!.viewInsets, const EdgeInsets.fromLTRB(12, 18, 24, 240));

    // Geometry scales; the system's text scale is copied through untouched.
    expect(seen!.textScaler, const TextScaler.linear(1.3));
    expect(seen!.devicePixelRatio, 2);

    expect(find.byType(FittedBox), findsOneWidget);
    expect(find.byType(ClipRect), findsOneWidget);
    expect(tester.getSize(find.byType(FittedBox)), realSize);
  });

  testWidgets('at 1.5 the subtree gets two-thirds of the screen', (
    tester,
  ) async {
    useViewport(tester, realSize);
    await pumpAt(tester, 1.5);

    expect(seen, isNotNull);
    expect(seen!.size, const Size(400, 600));
    expect(seen!.padding, const EdgeInsets.fromLTRB(8, 16, 24, 32));
    expect(seen!.viewPadding, const EdgeInsets.fromLTRB(12, 20, 28, 36));
    expect(seen!.viewInsets, const EdgeInsets.fromLTRB(4, 6, 8, 80));
    expect(seen!.textScaler, const TextScaler.linear(1.3));
    expect(tester.getSize(find.byType(FittedBox)), realSize);
  });

  testWidgets('at 1.0 the child is exactly the old tree', (tester) async {
    useViewport(tester, realSize);
    await pumpAt(tester, 1.0);

    // No extra layout widgets: this is what keeps old tests and goldens on
    // the exact tree they had before the setting existed.
    expect(find.byType(FittedBox), findsNothing);
    expect(find.byType(ClipRect), findsNothing);

    expect(seen, isNotNull);
    expect(seen!.size, realSize);
    expect(seen!.padding, data.padding);
    expect(seen!.viewPadding, data.viewPadding);
    expect(seen!.viewInsets, data.viewInsets);
    expect(seen!.textScaler, data.textScaler);
  });
}
