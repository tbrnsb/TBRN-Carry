import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';

/// One tappable page dot, shared by every pager in the app.
///
/// Lives here rather than inside [ChartPager] because there is more than one
/// pager now, and two copies of a control is how a screen ends up with a row of
/// pips that look subtly different from the row above it.
class PageDot extends StatelessWidget {
  const PageDot({
    super.key,
    required this.index,
    required this.selected,
    required this.onTap,
    this.keyPrefix = 'page',
    this.designFinal = false,
  });

  final int index;
  final bool selected;
  final VoidCallback onTap;

  /// Namespaces the dot's key.
  ///
  /// Two pagers on one screen both have a dot 0, a dot 1 and so on, so a shared
  /// key makes `find.byKey` ambiguous and a test that taps "the second dot" taps
  /// whichever it happens to hit first. Each pager passes its own prefix.
  final String keyPrefix;

  /// Draws the design-final dot: an 8dp pip in roles.text / roles.sub, with
  /// the visual gap handled by the row. The layout height stays [rowHeight];
  /// the touch target overflows to 48dp.
  final bool designFinal;

  /// The tap target is a fixed-width box around the pip, not the pip itself.
  ///
  /// Sized rather than padded on purpose. Padding the pip up to a 32-pixel
  /// target made a row of three exactly one pixel too wide at 360dp; a fixed
  /// width gets the same target without the row's arithmetic depending on it.
  ///
  /// The height is the row's height, NOT the touch target. Growing it to a
  /// 44dp target — which is what the month chevrons one widget away use, and
  /// what this row was below — pushed the pager's own dots past the bottom of
  /// the viewport at a 1.3 text scale, so the control meant to move between
  /// pages went off screen. The target therefore OVERFLOWS the row: [Stack]
  /// with `clipBehavior: Clip.none` gives a 44dp hit area that costs the layout
  /// nothing.
  static const double _targetWidth = AppSpacing.xl + AppSpacing.xs;

  /// The height of one dot's row, before the overflow target.
  ///
  /// Public because a pager that must fit inside a caller's fixed box has to
  /// subtract this row from it, and a copied 24 would drift from the real one.
  static const double rowHeight = AppSpacing.lg;

  /// The height actually tappable, which is larger than [rowHeight].
  ///
  /// 44 rather than Material's 48, because the chevrons beside it on the same
  /// screen are 44 and two controls of different sizes are the problem being
  /// fixed here.
  static const double _touchHeight = AppSpacing.xl + AppSpacing.sm;

  /// The alpha an inactive page dot is painted at.
  ///
  /// Measured, not guessed. At the 0.35 this used, an inactive dot composited to
  /// **1.63:1 on cream and 2.25:1 on Gruvbox** — the single worst offender in
  /// the app, and the "nearly invisible" a swipe control gets judged on. 0.75 is
  /// the lowest alpha that clears 3:1 (the non-text floor) in all six specs;
  /// measured, it gives 3.22 on Latte and 3.40 on cream.
  ///
  /// It stays clearly quieter than the active dot, which is full strength
  /// `primary`. An inactive indicator needs to be findable, not to shout.
  static const double inactiveDotAlpha = 0.75;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final roles = DesignRoles.of(context);

    if (designFinal) {
      final pip = AnimatedContainer(
        duration: AppMotion.enabled(context)
            ? const Duration(milliseconds: 240)
            : Duration.zero,
        curve: Curves.easeOutCubic,
        width: AppSpacing.xs,
        height: AppSpacing.xs,
        decoration: BoxDecoration(
          // Active is the text colour. The rest stay on `sub`, not the
          // hairline `line`: a page dot is a non-text control and must clear
          // 3:1 on the card, which `line` does not in every palette. The two
          // still differ, so "which page am I on" has an answer.
          color: selected ? roles.text : roles.sub,
          borderRadius: BorderRadius.circular(AppSpacing.xxs),
        ),
      );

      return SizedBox(
        width: AppSpacing.xs,
        height: rowHeight,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // The visual gap between pips is 10dp, paid by the row. The hit
            // area takes half of that gap on each side so neighbouring targets
            // meet exactly without overlapping, and 12dp above/below gives
            // 48dp of height without growing the row.
            Positioned(
              top: -12,
              bottom: -12,
              left: -5,
              right: -5,
              child: Semantics(
                button: true,
                selected: selected,
                label: 'Page ${index + 1}',
                child: InkWell(
                  key: ValueKey('$keyPrefix-dot-$index'),
                  onTap: onTap,
                  borderRadius: BorderRadius.circular(AppRadii.control),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
            IgnorePointer(child: pip),
          ],
        ),
      );
    }

    final pip = AnimatedContainer(
      duration: AppMotion.fast,
      // The selected pip was 12×8 and the inactive 8×8, so "which page am I on"
      // was answered by a change of SHAPE rather than a change of fill — which
      // reads as a different control next to the other three. Same square both
      // ways; only the colour moves.
      width: AppSpacing.xs,
      height: AppSpacing.xs,
      decoration: BoxDecoration(
        color: selected
            ? scheme.primary
            : scheme.onSurfaceVariant.withValues(alpha: inactiveDotAlpha),
        borderRadius: BorderRadius.circular(AppSpacing.xxs),
      ),
    );

    return SizedBox(
      width: _targetWidth,
      // The ROW is [rowHeight] whatever the touch target is. See [rowHeight].
      height: rowHeight,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // The touch area, centred on the row and allowed to overflow it.
          Positioned(
            top: -(_touchHeight - rowHeight) / 2,
            bottom: -(_touchHeight - rowHeight) / 2,
            left: 0,
            right: 0,
            child: Semantics(
              button: true,
              selected: selected,
              label: 'Page ${index + 1}',
              child: InkWell(
                key: ValueKey('$keyPrefix-dot-$index'),
                onTap: onTap,
                borderRadius: BorderRadius.circular(AppRadii.control),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          // The pip itself, painted above the hit area so a ripple reads.
          IgnorePointer(child: pip),
        ],
      ),
    );
  }
}

/// The dot row plus the "2 of 3, Label" count, shared by every pager.
///
/// The dots go first at their natural width and the count label takes what is
/// left. Sized last, the label is the one element here whose text length is not
/// known in advance — "1 of 4, Heatmap" against a long label — and a Row will
/// overflow by a pixel rather than shrink it.
class PageIndicatorRow extends StatelessWidget {
  const PageIndicatorRow({
    super.key,
    required this.count,
    required this.index,
    required this.labels,
    required this.onSelect,
    this.keyPrefix = 'page',
    this.countOnTheLeft = false,
    this.showCount = true,
    this.designFinal = false,
  });

  /// See [SwipePages.countOnTheLeft].
  final bool countOnTheLeft;

  /// Whether the "2 of 3, Daily" count is drawn beside the dots.
  ///
  /// A pager under a heading that already names its two tabs does not need the
  /// count restated: the heading answers "which", and the dots answer "how
  /// many". Turning the label off leaves the dots alone instead of replacing
  /// the row with a second copy of the pager.
  final bool showCount;

  final int count;
  final int index;
  final List<String> labels;
  final ValueChanged<int> onSelect;

  /// See [PageDot.keyPrefix].
  final String keyPrefix;

  /// Draws the design-final dots: 8dp pips, roles.text / roles.sub, with a
  /// 10dp visual gap between them.
  final bool designFinal;

  /// "2 of 3, Daily" — the count in words, and what this page is.
  String get countLabel {
    final position = '${index + 1} of $count';
    if (index < labels.length && labels[index].isNotEmpty) {
      return '$position, ${labels[index]}';
    }
    return position;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final label = Text(
      countLabel,
      key: ValueKey('$keyPrefix-indicator-count'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: countOnTheLeft ? TextAlign.start : TextAlign.end,
      style: theme.textTheme.labelMedium?.copyWith(
        color: scheme.onSurfaceVariant,
      ),
    );

    return Row(
      // Dots without a count are the row's whole content, so they CENTRE
      // under the page. Left-packed they read as a stray row of pips pinned
      // to the chart's left edge. A row that also prints "2 of 3" keeps the
      // dots first and the count taking the rest.
      mainAxisAlignment: showCount
          ? MainAxisAlignment.start
          : MainAxisAlignment.center,
      children: [
        // The count FIRST when something floats over the right of the screen.
        //
        // `Flexible` in BOTH orders, not `Expanded` in one of them. Expanded
        // stretches the label to fill whatever the dots left, so moving the
        // label from right to left would have changed its width by the width of
        // the dots and made the two versions of this row visibly different
        // sizes. Flexible lets it take exactly what it needs in either position,
        // and the leftover space falls at the end of the row both times.
        if (showCount && countOnTheLeft) ...[
          Flexible(child: label),
          const SizedBox(width: AppSpacing.xs),
        ],
        for (var i = 0; i < count; i++) ...[
          if (designFinal && i > 0) const SizedBox(width: 10),
          PageDot(
            keyPrefix: keyPrefix,
            index: i,
            selected: i == index,
            designFinal: designFinal,
            onTap: () {
              if (i == index) return;
              onSelect(i);
            },
          ),
        ],
        if (showCount && !countOnTheLeft) ...[
          const SizedBox(width: AppSpacing.xs),
          Flexible(child: label),
        ],
      ],
    );
  }
}
