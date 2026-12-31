import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';

/// A segmented control whose selection is one sliding pill.
///
/// The pill is one segment wide and moves under the labels, so the control
/// states the answer with position rather than by redrawing each background.
/// Dot's family language is a pill, so the outer and indicator radii become
/// half the control's height there; every other family keeps the mock's 16/12.
///
/// Two or three segments. The ledger filter and Start block use three; the
/// archive's Transactions / Places switch uses two.
class SlideSegmented extends StatelessWidget {
  const SlideSegmented({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.height = 52,
    this.labelSize = 15,
    this.outerRadius,
    this.indicatorRadius,
    this.segmentKeys,
    this.indicatorKey,
  }) : assert(labels.length >= 2, 'a segmented control needs at least two');

  /// Two or three labels, left to right.
  final List<String> labels;

  /// The selected segment, 0..2.
  final int selectedIndex;

  final ValueChanged<int> onChanged;

  /// The control's outer height. The Start block uses 52; the ledger filter 48.
  final double height;

  /// The label size. 15 by default; the ledger filter uses 14.
  final double labelSize;

  /// Overrides the family-derived outer radius (16, or a pill for Dot).
  final double? outerRadius;

  /// Overrides the family-derived indicator radius (12, or a pill for Dot).
  final double? indicatorRadius;

  /// Optional stable keys for the three tappable segments.
  final List<Key?>? segmentKeys;

  /// Optional key for the moving pill, for motion tests.
  final Key? indicatorKey;

  static const Duration _slide = Duration(milliseconds: 240);

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final resolvedOuterRadius =
        outerRadius ?? (roles.isDot ? height / 2 : 16.0);
    final indicatorHeight = height - 8;
    final resolvedIndicatorRadius =
        indicatorRadius ?? (roles.isDot ? indicatorHeight / 2 : 12.0);

    return SizedBox(
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: roles.surface,
          borderRadius: BorderRadius.circular(resolvedOuterRadius),
          border: Border.all(color: roles.line),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Four of padding on each side, shared by the indicator and the
            // label row. The row keeps the FULL height so every segment clears
            // the 48dp target even though the pill is inset by the padding.
            final innerWidth = constraints.maxWidth - 8;
            final segmentWidth = innerWidth / labels.length;
            final start = 4 + segmentWidth * selectedIndex;

            return Stack(
              children: [
                AnimatedPositionedDirectional(
                  duration: AppMotion.enabled(context) ? _slide : Duration.zero,
                  curve: Curves.easeOutCubic,
                  start: start,
                  top: 4,
                  width: segmentWidth,
                  height: indicatorHeight,
                  child: DecoratedBox(
                    key: indicatorKey,
                    decoration: BoxDecoration(
                      color: roles.primary,
                      borderRadius: BorderRadius.circular(
                        resolvedIndicatorRadius,
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Row(
                        children: [
                          for (var i = 0; i < labels.length; i++)
                            Expanded(
                              child: _Segment(
                                key: segmentKeys?[i],
                                label: labels[i],
                                selected: i == selectedIndex,
                                labelSize: labelSize,
                                onTap: () {
                                  if (i != selectedIndex) AppHaptics.select();
                                  onChanged(i);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment({
    super.key,
    required this.label,
    required this.selected,
    required this.labelSize,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final double labelSize;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);

    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        enableFeedback: false,
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: AppMotion.enabled(context)
                ? SlideSegmented._slide
                : Duration.zero,
            curve: Curves.easeOutCubic,
            style: TextStyle(
              fontFamily: 'Bricolage',
              fontSize: labelSize,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? roles.onPrimary : roles.sub,
              fontVariations: [FontVariation('wght', selected ? 600 : 500)],
              fontFeatures: const [FontFeature.enable('tnum')],
              leadingDistribution: TextLeadingDistribution.even,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1, softWrap: false),
            ),
          ),
        ),
      ),
    );
  }
}
