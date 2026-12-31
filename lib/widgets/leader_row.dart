import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/press_scale.dart';

/// The leader: a label left, a dotted leader line, a value right.
///
/// The one motif of the receipt language: everything priced uses a dotted
/// leader between the thing and its price (`Food ........ Rs. 1,250.50`).
///
/// The recipe is deliberately the boring one, because two cleverer versions
/// both had dead space: a Flexible label split the row's free space with the
/// leader and then abandoned what its words did not need, and a nested
/// label/leader Row left the dots short of the amount. Here the label is
/// intrinsic (capped so a long one cannot win the row), the leader is ONE
/// `Expanded` Text of pre-composed dots, and the value is intrinsic on the
/// right. The `Expanded` takes every pixel the other two leave, so the dots
/// run edge to edge by construction — and a real Text baseline keeps them on
/// the reading line.
class LeaderRow extends StatelessWidget {
  const LeaderRow({
    super.key,
    required this.label,
    this.value = '',
    this.labelMeta,
    this.labelKey,
    this.labelMetaKey,
    this.valueWidget,
    this.onTap,
    this.dense = false,
    this.valueColor,
    this.leading,
    this.onSlip = false,
    this.showLeader = false,
    this.horizontalPadding,
    this.minHeight = minRowHeight,
  });

  /// What the row is about, on the left in body weight.
  final String label;

  /// The value, right-aligned as a plain string in row weight. Ignored when
  /// [valueWidget] is given.
  final String value;

  /// A short annotation under the label — a percentage, a count. Rendered in
  /// the secondary tone so the label stays the reading line. Null when the
  /// row has nothing to annotate.
  final String? labelMeta;

  /// A key on the annotation, for callers whose tests need to reach it.
  final Key? labelMetaKey;

  /// A key on the label, for callers who kept a key from an earlier layout.
  final Key? labelKey;

  /// A richer right side — usually an [AmountText], which carries its own
  /// colour and tabular figures. Overrides [value].
  final Widget? valueWidget;

  /// The row's tap, when the row leads somewhere or does something.
  final VoidCallback? onTap;

  /// Accepted for source compatibility with the dense groups that pass it.
  /// The geometry no longer varies: 44dp (48 for a tappable row) and 10dp of
  /// vertical room is the floor a row needs on a phone, so a "dense" row is a
  /// normal row.
  final bool dense;

  /// The colour of the plain value text. Defaults to the primary ink.
  final Color? valueColor;

  /// An optional mark before the label — a category swatch. It sits in the
  /// label's column, so a row with a swatch keeps its leading edge.
  final Widget? leading;

  /// Whether this row is printed on a [ReceiptSlip].
  ///
  /// The slip is the one light surface in the dark app (and inverted in the
  /// light one), so the page's ink is illegible on it. `onSlip` resolves the
  /// label, annotation, plain value and dotted leader from [AppTokens.slipInk]
  /// instead of the theme's `onSurface`/`outline` — the row cannot forget and
  /// paint light text on bone paper. The slip owns its 20dp padding, so an
  /// on-slip row adds none of its own.
  final bool onSlip;

  /// Whether the dotted leader is drawn.
  ///
  /// Off by default: most rows on these screens are facts, not prices, and a
  /// half-row of dots under "Places 4" reads as a rendering fault. The money
  /// slip is the one place that still prints a leader, so its rows pass true.
  final bool showLeader;

  /// Overrides the row's horizontal inset. Defaults to [AppSpacing.md] (16) on
  /// a page and 0 on a slip.
  ///
  /// A row inside a panel that already has its own content padding passes 0 so
  /// its label starts at the panel's title, not 16 past it — the "Spent that
  /// day" line on the calendar's selected-day card was the visible symptom of
  /// the two insets disagreeing.
  final double? horizontalPadding;

  /// The row's floor. Plain rows keep the 44dp line height; the money slip's
  /// printed lines are 40 because the slip already has its own padding. A row
  /// with an [onTap] is a target and is raised to [minTapHeight] regardless of
  /// what is passed here — a caller may ask for a denser row, never a smaller
  /// tap.
  final double minHeight;

  /// The most of its available width the label may claim. Past this it
  /// ellipsizes, so a very long name can never push the value out of the row;
  /// below it the label is intrinsic and the dots take the rest.
  ///
  /// 0.75, not 0.5: at 1.3x the budget aggregate "All categories" needs about
  /// 0.72 of its group once the dot and the amount have taken theirs, and half
  /// the width cut it to "All cate...". The value is measured intrinsically
  /// FIRST and the group is what is left, so a wider label cap shortens the
  /// dots rather than moving the money off the row.
  static const double _labelMaxFraction = 0.75;

  /// The row's floor, in logical pixels. A plain leader is a fact, not a
  /// control, and 44 is the line height the receipt language needs.
  static const double minRowHeight = 44;

  /// The floor for a leader with an [onTap]. The owner's tap-target rule is
  /// 48dp; the label, the dots and the amount keep their own line, and the
  /// extra four pixels are hit area rather than type.
  static const double minTapHeight = 48;

  /// The row's vertical breathing room.
  static const double rowPadding = 10;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;

    final ink = onSlip ? tokens.slipInk : tokens.textPrimary;
    final secondaryInk = onSlip
        ? tokens.slipInk.withValues(alpha: 0.78)
        : tokens.textSecondary;
    final leaderInk = onSlip
        ? tokens.slipInk.withValues(alpha: 0.35)
        : tokens.outline;

    // The widest leading mark this row carries is an avatar (34dp) plus the
    // 12dp gap after it. Reserving that from the value's cap keeps the mark
    // and the amount from fighting over the same pixels when text is scaled
    // up; a row without a mark pays no such reserve.
    final leadingReserve = leading == null
        ? 0.0
        : AppSpacing.xl + AppSpacing.md;

    final right =
        valueWidget ??
        Text(
          value,
          style: AppType.rowTitle(scheme).copyWith(color: valueColor ?? ink),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        );

    // A tappable leader is a target: it takes the 48dp floor even when the
    // caller asked for a denser row. The ink response is the same box, so the
    // floor is what the finger gets.
    final rowFloor = onTap == null || minHeight >= minTapHeight
        ? minHeight
        : minTapHeight;

    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: rowFloor),
      child: Padding(
        padding: EdgeInsets.symmetric(
          // A slip row starts at the slip's own 20dp content edge; adding
          // another 16 would indent every line inside the paper.
          horizontal: horizontalPadding ?? (onSlip ? 0 : AppSpacing.md),
          vertical: rowPadding,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // THE LABEL + LEADER GROUP. It owns every pixel the value leaves,
            // and inside it the label is intrinsic (up to its cap) while the
            // leader is the one Expanded child — so the dots take exactly the
            // gap and the group always fills the row. A flat label/leader/value
            // Row cannot do both: the label's unused share is abandoned before
            // the value, and capping the value to pay for it ellipsized a wide
            // value widget (the Pack row's "Link a pack") on a narrow phone.
            Widget group(double groupWidth) => Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                // THE LABEL: intrinsic, up to a share of the group. Past that
                // it ellipsizes rather than starving the value.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: groupWidth * _labelMaxFraction,
                  ),
                  child: labelMeta == null
                      ? Text(
                          label,
                          key: labelKey,
                          style: AppType.body(scheme).copyWith(color: ink),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              key: labelKey,
                              style: AppType.body(scheme).copyWith(color: ink),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              labelMeta!,
                              key: labelMetaKey,
                              style: AppType.meta(scheme)
                                  .copyWith(color: secondaryInk),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                ),
                // THE LEADER: one Expanded Text of pre-composed dots. It
                // takes exactly the width the label and the value leave, and
                // its own baseline is the row's, so the dots sit on the
                // reading line. `clip` (not ellipsis) means the last dot is
                // cut by the edge instead of the row ending in "...".
                if (showLeader)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      // The dots are typography, not content: a screen reader
                      // would otherwise announce two hundred ". " pairs after
                      // the label. The label and the value already carry the
                      // row's meaning.
                      child: ExcludeSemantics(
                        child: Text(
                          '. ' * 200,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                          style: AppType.body(scheme)
                              .copyWith(color: leaderInk),
                        ),
                      ),
                    ),
                  )
                else
                  const Spacer(),
              ],
            );

            return Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                if (leading != null)
                  // The leading mark has no text and therefore no baseline: the
                  // Row's baseline alignment top-aligns it, which is where a
                  // swatch or an avatar belongs.
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.sm),
                    child: leading!,
                  ),
                // A nested LayoutBuilder because the cap is a share of the
                // GROUP's width, not of the row: the leading mark and the
                // value have already taken their pixels.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, inner) => group(inner.maxWidth),
                  ),
                ),
                // THE VALUE: intrinsic width, NEVER a flex child. It is
                // measured at its content width (IntrinsicWidth) so a widget
                // that would fill a loose box — an AppButton — cannot claim
                // the row, and capped so a very large amount at 1.3x still
                // has room for the leading mark.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: (constraints.maxWidth - leadingReserve).clamp(
                      0.0,
                      constraints.maxWidth,
                    ),
                  ),
                  child: IntrinsicWidth(child: right),
                ),
              ],
            );
          },
        ),
      ),
    );

    final tap = onTap;
    if (tap == null) return row;
    return PressScale(
      child: InkWell(
        onTap: () {
          AppHaptics.tap();
          tap();
        },
        borderRadius: AppRadii.controlRadius,
        child: row,
      ),
    );
  }
}
