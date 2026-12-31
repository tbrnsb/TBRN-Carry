import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/press_scale.dart';

/// The app's one switch.
///
/// WHY NOT MATERIAL'S [Switch]. In M3 the thumb GROWS when the switch is on, so
/// an off switch and an on switch are two different shapes: the same setting
/// looked like two controls depending on its state, and a column of switches in
/// Settings showed a ragged mix of small and large knobs. Here the track and
/// the thumb are the same size in both states — only the colours and the
/// thumb's position change.
///
/// The geometry is stated once and never measured from the text: a 44x26 track
/// at radius 13, a 20dp thumb, and a 48x48 tap target around it. The thumb
/// slides 120ms on `easeOutCubic`; with the platform's reduced-motion setting
/// on, it arrives on this frame instead.
///
/// It is a plain control with no idea what a settings row looks like. A caller
/// that has a row announcer already (the settings rows announce
/// "label, currently on/off" themselves) passes [excludeSemantics] so the state
/// is not read out twice; a caller standing the switch on its own passes
/// [label].
class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
    this.excludeSemantics = false,
    this.pressScale = true,
  });

  /// Whether it is on.
  final bool value;

  /// Called with the new state on a tap. The caller persists it.
  final ValueChanged<bool> onChanged;

  /// The spoken name, for a switch that is NOT inside a row that announces it.
  final String? label;

  /// Drops the switch's own semantics node.
  ///
  /// The settings rows wrap label and state in ONE [Semantics] node, so a
  /// second node here would announce the switch twice — once as "Switch, on"
  /// and once as the row. The visual control and its tap stay; only the second
  /// announcement goes.
  final bool excludeSemantics;

  /// Whether the switch gives its own press scale.
  ///
  /// A settings row already wraps the whole row in a [PressScale]; scaling the
  /// inner switch as well would shrink the track twice on one press. The row
  /// opts the inner switch out so there is exactly one press response.
  final bool pressScale;

  /// The fixed track: 44 wide, 26 high, so the radius is half the height.
  static const double trackWidth = 44;
  static const double trackHeight = 26;

  /// The fixed thumb, the same size in both states.
  static const double thumbSize = 20;

  /// The tap target, which is larger than the track on purpose.
  static const double tapTarget = 48;

  /// How long the thumb takes to cross the track.
  static const Duration slide = Duration(milliseconds: 120);

  /// Keys for the two painted parts, so a test can measure them rather than
  /// infer the geometry from a screenshot.
  static const Key trackKey = ValueKey('app-switch-track');
  static const Key thumbKey = ValueKey('app-switch-thumb');

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final onPrimary = Theme.of(context).colorScheme.onPrimary;
    final motion = AppMotion.enabled(context);

    // The gap between the thumb and the track's inner edge. Three logical
    // pixels: 20 + 3 + 3 = 26, exactly the track's height, so the thumb is
    // concentric with the rounded end in both states.
    const inset = (trackHeight - thumbSize) / 2;

    final track = Container(
      key: trackKey,
      width: trackWidth,
      height: trackHeight,
      decoration: BoxDecoration(
        color: value ? tokens.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(trackHeight / 2),
      ),
      // The OFF state has to be visible on a white page and on a dark one,
      // which a fill cannot do at this size; a 1.5dp line in the secondary ink
      // can. ON draws no line: the fill is the edge.
      //
      // A FOREGROUND border, not `BoxDecoration.border`: a border insets the
      // child by its own width, so the off track's thumb would sit 1.5dp
      // further in than the on track's and the knob would not travel a
      // symmetric distance. Painted over the top instead, the geometry is the
      // same in both states.
      foregroundDecoration: value
          ? null
          : BoxDecoration(
              borderRadius: BorderRadius.circular(trackHeight / 2),
              border: Border.all(color: tokens.textSecondary, width: 1.5),
            ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: inset),
        child: AnimatedAlign(
          duration: motion ? slide : Duration.zero,
          curve: Curves.easeOutCubic,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            key: thumbKey,
            width: thumbSize,
            height: thumbSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value ? onPrimary : tokens.textSecondary,
            ),
          ),
        ),
      ),
    );

    // The press scale wraps the whole 48dp target, so a press anywhere on the
    // tap target gives the same response. The visual track still shrinks to
    // 0.92 because the target is centred on it; at rest the press scale is an
    // identity transform and no geometry change. The gesture detector stays
    // OUTSIDE the scale so a press that lasts more than a frame does not
    // remount the detector.
    Widget target = SizedBox(
      width: tapTarget,
      height: tapTarget,
      // The whole 48dp square is the target, not only the 44x26 track: a
      // switch is a small thing to hit, and the extra ring costs the row
      // nothing because the row band is taller than this.
      child: Center(child: track),
    );
    if (pressScale) {
      target = PressScale(scale: 0.92, child: target);
    }
    Widget control = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        AppHaptics.toggle();
        onChanged(!value);
      },
      child: target,
    );

    if (excludeSemantics) {
      control = ExcludeSemantics(child: control);
    } else {
      control = Semantics(
        button: true,
        toggled: value,
        label: label,
        child: control,
      );
    }
    return control;
  }
}
