import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/press_scale.dart';

/// An object card: Slate board fill, 1px border, radius 16, NO shadow.
///
/// Cards are for OBJECTS only (journey, pack, place, transaction day group) —
/// sections, stats and settings stay flat. The fill comes from
/// [AppTokens.card], never the Material raised tier, so the card cannot drift
/// when the ladder moves; the border is [AppTokens.cardBorder].
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.md),
    this.onTap,
    this.color,
    this.borderColor,
    this.radius = AppRadii.surface,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Overrides the card fill. The design-final screens pass their own
  /// surface role; every existing caller keeps [AppTokens.card].
  final Color? color;

  /// Overrides the 1px edge. Same rule as [color].
  final Color? borderColor;

  /// Corner radius. The design-final month card states 24 and the pack cards
  /// 20; the default keeps every existing card at the content-surface corner.
  final double radius;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final borderRadius = BorderRadius.circular(radius);

    final body = Material(
      // TRANSPARENT material type: no elevation, no shadow, ever. The shape
      // and the border are the whole visual.
      type: MaterialType.transparency,
      borderRadius: borderRadius,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          color: color ?? tokens.card,
          borderRadius: borderRadius,
          border: Border.all(color: borderColor ?? tokens.cardBorder),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );

    final tap = onTap;
    if (tap == null) return body;
    return PressScale(
      child: InkWell(
        onTap: () {
          AppHaptics.tap();
          tap();
        },
        borderRadius: borderRadius,
        child: body,
      ),
    );
  }
}
