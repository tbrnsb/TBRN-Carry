import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';

/// A two-tab header whose underline slides and resizes to the selected label.
///
/// The two tabs are equal halves of the control, but the underline is the
/// LABEL's width plus 24dp, centred under the selected half. A full-half
/// underline read as a border under the row rather than as a pointer at a
/// word; a fixed-width one jumped between tabs because the two labels are not
/// the same length.
///
/// The width is measured with a [TextPainter] at the current text scale, in the
/// selected weight, so it does not depend on when the label's own cross-fade
/// finishes. [AnimatedPositioned] carries the previous geometry to the new one
/// over 240ms, which is what makes the control slide rather than snap.
class SlidingUnderlineTabs extends StatelessWidget {
  const SlidingUnderlineTabs({
    super.key,
    required this.labels,
    required this.selectedIndex,
    required this.onChanged,
    this.tabKeys,
    this.wrapTab,
    this.height = 48,
    this.labelSize = 16,
  }) : assert(labels.length == 2, 'the design is a two-tab header');

  /// Two labels, left to right.
  final List<String> labels;

  /// The selected tab, 0 or 1.
  final int selectedIndex;

  final ValueChanged<int> onChanged;

  /// Stable keys for the tappable halves, if the caller wants them.
  final List<Key?>? tabKeys;

  /// Wraps a tappable half, so a caller can add a tutorial registry name
  /// without this widget knowing what a tutorial is.
  final Widget Function(int index, Widget tab)? wrapTab;

  /// The control's height. 48 keeps the tap target above the owner's floor.
  final double height;

  /// The label size. 16 on the design-final header.
  final double labelSize;

  static const Duration slide = Duration(milliseconds: 240);
  static const Curve slideCurve = Curves.easeOutCubic;

  /// The underline's extra width around the label.
  static const double underlineOverhang = 24;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final selectedStyle = _style(roles, selected: true);
    final idleStyle = _style(roles, selected: false);

    return SizedBox(
      height: height,
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final half = constraints.maxWidth / 2;
          final labelWidth = _measure(
            labels[selectedIndex],
            selectedStyle,
            textScaler,
            Directionality.of(context),
          );
          // The overhang is the design's; the clamp keeps a 1.6x label's
          // underline inside its own half on the narrowest phone rather than
          // letting it run under the other tab. At normal scale the clamp is
          // never reached.
          final underlineWidth = math.min(labelWidth + underlineOverhang, half);
          final underlineStart =
              half * selectedIndex + (half - underlineWidth) / 2;

          return Stack(
            children: [
              AnimatedPositionedDirectional(
                duration: AppMotion.enabled(context) ? slide : Duration.zero,
                curve: slideCurve,
                start: underlineStart,
                bottom: 0,
                width: underlineWidth,
                height: 2,
                child: DecoratedBox(
                  key: const ValueKey('sliding-underline'),
                  decoration: BoxDecoration(
                    color: roles.text,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              Positioned.fill(
                child: Row(
                  children: [
                    for (var i = 0; i < labels.length; i++)
                      Expanded(
                        child: _buildTab(
                          context,
                          roles,
                          i,
                          selectedStyle,
                          idleStyle,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTab(
    BuildContext context,
    DesignRoles roles,
    int index,
    TextStyle selectedStyle,
    TextStyle idleStyle,
  ) {
    final tab = Semantics(
      selected: selectedIndex == index,
      button: true,
      child: InkWell(
        key: tabKeys?[index],
        onTap: selectedIndex == index ? null : () => onChanged(index),
        // The underline is the only state. Material's grey hover/splash
        // rectangle sits over the chart page and reads as a second surface.
        hoverColor: Colors.transparent,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Center(
          child: AnimatedDefaultTextStyle(
            duration: AppMotion.enabled(context) ? slide : Duration.zero,
            curve: slideCurve,
            style: selectedIndex == index ? selectedStyle : idleStyle,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(labels[index], maxLines: 1, softWrap: false),
            ),
          ),
        ),
      ),
    );
    final wrapper = wrapTab;
    return wrapper == null ? tab : wrapper(index, tab);
  }

  TextStyle _style(DesignRoles roles, {required bool selected}) => TextStyle(
    fontFamily: 'Bricolage',
    fontSize: labelSize,
    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
    color: selected ? roles.text : roles.sub,
    fontVariations: [FontVariation('wght', selected ? 600 : 500)],
    fontFeatures: const [FontFeature.enable('tnum')],
    leadingDistribution: TextLeadingDistribution.even,
  );

  static double _measure(
    String text,
    TextStyle style,
    TextScaler textScaler,
    TextDirection direction,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: textScaler,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }
}
