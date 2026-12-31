import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/press_scale.dart';

/// The v3 button, in exactly three levels.
///
/// - [primary]: primary fill, ink that reads on it.
/// - [secondary]: outlined, no fill.
/// - [tertiary]: tertiary text, nothing else — no arrow glyph, no border.
///
/// Disabled = disabled fill + secondary text, whichever level. 48dp minimum:
/// a tap target under the floor is a miss on the phone.
class AppButton extends StatelessWidget {
  /// primary fill. The screen's one primary action.
  const AppButton.primary({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.padding,
    this.height = defaultHeight,
    this.radius,
    this.iconSize = 18,
    this.fillColor,
    this.inkColor,
    this.autofocus = false,
  }) : level = AppButtonLevel.primary;

  /// Outlined. Everything that is not the screen's one primary action.
  const AppButton.secondary({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.padding,
    this.height = defaultHeight,
    this.radius,
    this.iconSize = 18,
    this.fillColor,
    this.inkColor,
    this.autofocus = false,
  }) : level = AppButtonLevel.secondary;

  /// tertiary text, no fill, no outline. The quietest move.
  const AppButton.tertiary({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.padding,
    this.height = defaultHeight,
    this.radius,
    this.iconSize = 18,
    this.fillColor,
    this.inkColor,
    this.autofocus = false,
  }) : level = AppButtonLevel.tertiary;

  /// The 48dp platform target. A form's save action uses 52 so it reads as the
  /// end of the form rather than as one more control.
  static const double defaultHeight = 48;

  /// Which of the three levels this button is.
  final AppButtonLevel level;

  /// What the button says.
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Horizontal content padding. A row of three equal buttons on a 360dp phone
  /// has no room for the default 16dp each side and a full label, so a caller
  /// that packs actions side by side can tighten it. Vertical padding is fixed
  /// by the 48dp target.
  final EdgeInsetsGeometry? padding;

  /// The control's height. Defaults to [defaultHeight]; the form save actions
  /// pass 52 so both directions are the same shape.
  final double height;

  /// The control's corner. Defaults to the theme's control radius; the
  /// design-final primary actions state 18.
  final double? radius;

  /// The leading icon's size. Defaults to 18.
  final double iconSize;

  /// An explicit enabled fill, for a screen drawn from the design-final role
  /// set rather than the Material primary. Disabled buttons keep the disabled
  /// fill whatever this says.
  final Color? fillColor;

  /// The ink on [fillColor]. Defaults to the level's own ink.
  final Color? inkColor;

  /// Whether this is the control the screen's focus enters on mount.
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    final enabled = onPressed != null;
    final (baseFill, baseInk, side) = switch (level) {
      AppButtonLevel.primary when enabled => (
        tokens.primary,
        scheme.onPrimary,
        BorderSide.none,
      ),
      AppButtonLevel.primary => (
        tokens.disabledFill,
        tokens.textSecondary,
        BorderSide.none,
      ),
      AppButtonLevel.secondary when enabled => (
        Colors.transparent,
        tokens.textPrimary,
        // primary, the same accent the primary fills with: an outlined
        // secondary is the same action, one level quieter, not a grey
        // control from another system.
        BorderSide(color: tokens.primary, width: tokens.outlineWidth),
      ),
      AppButtonLevel.secondary => (
        tokens.disabledFill,
        tokens.textSecondary,
        BorderSide.none,
      ),
      AppButtonLevel.tertiary when enabled => (
        Colors.transparent,
        tokens.tertiary,
        BorderSide.none,
      ),
      AppButtonLevel.tertiary => (
        Colors.transparent,
        tokens.textSecondary,
        BorderSide.none,
      ),
    };
    final fill = enabled ? (fillColor ?? baseFill) : baseFill;
    final ink = enabled ? (inkColor ?? baseInk) : baseInk;

    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: iconSize, color: ink),
          const SizedBox(width: AppSpacing.xs),
        ],
        // FLEXIBLE: three equal buttons in a row at 360dp give each about
        // 96dp; a label that refuses to shrink pushes the row past the
        // screen.
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.rowTitle(scheme).copyWith(color: ink),
          ),
        ),
      ],
    );

    final button = Material(
      type: MaterialType.transparency,
      borderRadius: BorderRadius.circular(radius ?? tokens.controlRadius),
      child: InkWell(
        onTap: onPressed == null
            ? null
            : () {
                AppHaptics.tap();
                onPressed!();
              },
        autofocus: autofocus,
        borderRadius: BorderRadius.circular(radius ?? tokens.controlRadius),
        child: Ink(
          height: height,
          // A TERTIARY IS A LABEL, NOT A CONTROL WITH A PADDING. It sat 16dp
          // inside its row, so "Enter coordinates", "More icons", "Add
          // description" and "Add stop" started at x=32 while the fields above
          // them started at x=16. The form's content edge is 16; the action
          // starts on that edge too, and the 48dp target keeps its height.
          padding:
              padding ??
              (level == AppButtonLevel.tertiary
                  ? EdgeInsets.zero
                  : const EdgeInsets.symmetric(horizontal: AppSpacing.md)),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(radius ?? tokens.controlRadius),
            border: side == BorderSide.none
                ? null
                : Border.fromBorderSide(side),
          ),
          child: Center(child: child),
        ),
      ),
    );
    return PressScale(enabled: enabled, child: button);
  }
}

/// The three button levels the v3 system allows.
enum AppButtonLevel { primary, secondary, tertiary }
