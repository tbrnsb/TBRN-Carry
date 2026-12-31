import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/press_scale.dart';
import 'package:daily_companion/widgets/settings_controls.dart';

/// The app's one switch: one size in both states, one tap behaviour, one
/// announcement.
///
/// The bug this covers is Material's M3 switch, whose thumb GROWS when it is
/// on. Measured, that made the same setting look like two controls, so every
/// assertion here is about the two states having the SAME geometry — not about
/// a switch that merely looks close in a screenshot.
void main() {
  /// A switch wired to real state, so a tap is observable.
  Widget app({
    required bool initial,
    bool disableAnimations = false,
    String? label,
    bool excludeSemantics = false,
    ValueChanged<bool>? onChanged,
  }) {
    return MaterialApp(
      theme: AppTheme.light(),
      darkTheme: AppTheme.darkFor(AppPalette.solitude),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        body: _Harness(
          initial: initial,
          label: label,
          excludeSemantics: excludeSemantics,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Finder track() => find.byKey(AppSwitch.trackKey);
  Finder thumb() => find.byKey(AppSwitch.thumbKey);

  testWidgets('on and off draw the same track and the same thumb', (
    tester,
  ) async {
    await tester.pumpWidget(app(initial: false));
    expect(tester.getSize(track()), const Size(44, 26));
    expect(tester.getSize(thumb()), const Size(20, 20));
    // The tap target is the 48dp square, not the track.
    expect(tester.getSize(find.byType(AppSwitch)), const Size(48, 48));

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(track()),
      const Size(44, 26),
      reason: 'the track changed size between off and on',
    );
    expect(
      tester.getSize(thumb()),
      const Size(20, 20),
      reason: 'the thumb changed size between off and on — M3\'s growing knob',
    );
  });

  testWidgets('the thumb sits left when off and right when on', (tester) async {
    await tester.pumpWidget(app(initial: false));
    final offCentre = tester.getCenter(thumb()).dx;
    final trackRect = tester.getRect(track());
    expect(offCentre, lessThan(trackRect.center.dx));

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    final onCentre = tester.getCenter(thumb()).dx;
    expect(onCentre, greaterThan(trackRect.center.dx));
    expect(
      // Symmetric insets: the thumb hugs one end, then the other.
      onCentre - trackRect.center.dx,
      closeTo(trackRect.center.dx - offCentre, 0.5),
    );
  });

  testWidgets('a tap flips the value', (tester) async {
    final seen = <bool>[];
    await tester.pumpWidget(app(initial: false, onChanged: seen.add));

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    expect(seen, [true]);
    expect(
      tester
          .widget<AnimatedAlign>(
            find.descendant(of: track(), matching: find.byType(AnimatedAlign)),
          )
          .alignment,
      Alignment.centerRight,
    );

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    expect(seen, [true, false]);
  });

  testWidgets('the track is a primary fill when on and an outline when off', (
    tester,
  ) async {
    await tester.pumpWidget(app(initial: false));
    final tokens = AppTokens.of(tester.element(track()));

    BoxDecoration decoration() =>
        tester.widget<Container>(track()).decoration! as BoxDecoration;
    BoxDecoration? outline() =>
        tester.widget<Container>(track()).foregroundDecoration
            as BoxDecoration?;
    Color thumbColor() =>
        (tester.widget<Container>(thumb()).decoration! as BoxDecoration).color!;

    expect(decoration().color, Colors.transparent);
    expect(outline()!.border!.top.color, tokens.textSecondary);
    expect(outline()!.border!.top.width, 1.5);
    expect(thumbColor(), tokens.textSecondary);

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();

    final scheme = Theme.of(tester.element(track())).colorScheme;
    expect(decoration().color, tokens.primary);
    expect(outline(), isNull, reason: 'the fill is the edge when on');
    expect(thumbColor(), scheme.onPrimary);
  });

  testWidgets('the thumb slides on a 120ms easeOutCubic', (tester) async {
    await tester.pumpWidget(app(initial: false));
    AnimatedAlign slide() => tester.widget<AnimatedAlign>(
      find.descendant(of: track(), matching: find.byType(AnimatedAlign)),
    );
    expect(slide().duration, const Duration(milliseconds: 120));
    expect(slide().curve, Curves.easeOutCubic);
  });

  testWidgets('reduced motion arrives on the same frame', (tester) async {
    await tester.pumpWidget(app(initial: false, disableAnimations: true));
    await tester.tap(find.byType(AppSwitch));
    // ONE frame: with motion disabled the target alignment is already the
    // state, so nothing is left to animate.
    await tester.pump();

    final slide = tester.widget<AnimatedAlign>(
      find.descendant(of: track(), matching: find.byType(AnimatedAlign)),
    );
    expect(slide.duration, Duration.zero);
    expect(slide.alignment, Alignment.centerRight);
    expect(
      tester.getCenter(thumb()).dx,
      greaterThan(tester.getCenter(track()).dx),
      reason: 'the thumb did not move to the on position',
    );
  });

  testWidgets('it announces a toggled button with its label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app(initial: false, label: 'Hide amounts'));

    var node = tester.getSemantics(find.byType(AppSwitch));
    expect(node.label, 'Hide amounts');
    expect(node.flagsCollection.isButton, isTrue);
    expect(
      node.flagsCollection.isToggled,
      Tristate.isFalse,
      reason: 'the switch is off but does not announce a toggled state',
    );

    await tester.tap(find.byType(AppSwitch));
    await tester.pumpAndSettle();
    node = tester.getSemantics(find.byType(AppSwitch));
    expect(node.flagsCollection.isToggled, Tristate.isTrue);
    handle.dispose();
  });

  testWidgets('the press scale wraps the whole 48dp tap target at 0.92', (
    tester,
  ) async {
    final seen = <bool>[];
    await tester.pumpWidget(app(initial: false, onChanged: seen.add));
    final press = find.descendant(
      of: find.byType(AppSwitch),
      matching: find.byType(PressScale),
    );
    expect(press, findsOneWidget);
    expect(tester.getSize(press), const Size(48, 48));

    // A point on the tap-target ring, outside the 44x26 track, still presses.
    final rect = tester.getRect(find.byType(AppSwitch));
    final gesture = await tester.startGesture(
      rect.topLeft + const Offset(1, 1),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    final transform = find.descendant(
      of: press,
      matching: find.byType(Transform),
    );
    expect(transform, findsOneWidget);
    expect(
      tester.widget<Transform>(transform).transform.storage[0],
      closeTo(0.92, 1e-6),
    );

    await gesture.up();
    await tester.pumpAndSettle();
    expect(seen, [true]);
    expect(
      tester.widget<Transform>(transform).transform.isIdentity(),
      isTrue,
      reason: 'the press scale should return to identity after release',
    );
  });

  testWidgets('a settings switch row has one press scale, not nested ones', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: SettingsSwitchRow(
                label: 'Setting',
                value: false,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final row = find.byType(SettingsSwitchRow);
    expect(
      find.descendant(of: row, matching: find.byType(PressScale)),
      findsOneWidget,
    );
    final inner = tester.widget<AppSwitch>(
      find.descendant(of: row, matching: find.byType(AppSwitch)),
    );
    expect(inner.pressScale, isFalse);
  });

  testWidgets('excludeSemantics leaves the announcement to the parent row', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      app(initial: false, label: 'Hide amounts', excludeSemantics: true),
    );
    expect(
      find.bySemanticsLabel('Hide amounts'),
      findsNothing,
      reason: 'the switch announced itself over its row',
    );
    handle.dispose();
  });
}

/// A switch wired to real state, so a tap is observable.
class _Harness extends StatefulWidget {
  const _Harness({
    required this.initial,
    this.label,
    this.excludeSemantics = false,
    this.onChanged,
  });

  final bool initial;
  final String? label;
  final bool excludeSemantics;
  final ValueChanged<bool>? onChanged;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  late bool value = widget.initial;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AppSwitch(
        value: value,
        label: widget.label,
        excludeSemantics: widget.excludeSemantics,
        onChanged: (next) {
          widget.onChanged?.call(next);
          setState(() => value = next);
        },
      ),
    );
  }
}
