import 'package:flutter/material.dart';

import 'package:daily_companion/models/expense_category_meta.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// One slice of a [CategoryBar]: the category, its amount and the total it is
/// a share of. The same shape `SpendBreakdownCard` feeds the donut, so a bar
/// and a donut of one month cannot disagree about the numbers.
class CategoryBarSegment {
  const CategoryBarSegment({required this.meta, required this.amount});

  final CategoryMeta meta;
  final double amount;
}

/// The stacked category bar: one horizontal bar, one block per category in the
/// category's own colour, in proportion.
///
/// The v3 default for "where did it go" — a donut shows a share; a bar shows a
/// share AND a total to read along. Zero-width segments (a category with
/// nothing in it) are skipped, so a single-category month is one full block,
/// not a bar pretending to have neighbours.
class CategoryBar extends StatelessWidget {
  const CategoryBar({
    super.key,
    required this.segments,
    required this.total,
    this.separateWarmSegments = false,
  });

  /// The one bar height. The "Where it went" pager sizes its plot slot against
  /// this, so a caller never has to guess.
  static const double height = 12;

  /// The air inserted on either side of a red/coral segment, in logical pixels.
  ///
  /// The donut already separates every section by 2dp. The stacked bar cannot
  /// use sectionsSpace, so without this two adjacent reds read as one long
  /// block on the income page.
  static const double warmGap = 2;

  final List<CategoryBarSegment> segments;
  final double total;

  /// Whether a red/coral segment gets a surface-coloured gap around it.
  ///
  /// Only the income page asks for this: income categories are cool by design,
  /// and a warm one is a deliberate exception that must still read as its own
  /// segment. Expenses are warm by design and their bar stays continuous.
  final bool separateWarmSegments;

  /// Whether [colour] is in the red/coral band that needs separating.
  ///
  /// Hue 0–20 and 340–360 with enough saturation to actually read as red (a
  /// muted taupe has a hue in the band too, but nobody would mistake it for the
  /// neighbouring red). The 2dp gap is noise for the neutral colours, so they
  /// are left alone.
  static bool isWarmBand(Color colour) {
    final hsl = HSLColor.fromColor(colour);
    return hsl.saturation >= 0.25 && (hsl.hue <= 20 || hsl.hue >= 340);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final drawable = segments
        .where((s) => s.amount.isFinite && s.amount > 0)
        .toList(growable: false);
    if (drawable.isEmpty || total <= 0) return const SizedBox.shrink();

    final colours = [
      for (final segment in drawable)
        AppCategoryColour.forMeta(segment.meta, scheme.surface, scheme: scheme),
    ];
    final gaps = [
      for (var i = 0; i < drawable.length - 1; i++)
        separateWarmSegments &&
            (isWarmBand(colours[i]) || isWarmBand(colours[i + 1])),
    ];

    // ONE THICKNESS, whatever the count. The bar is a share of one total and
    // the section fixes its height at 12dp; a single-category month used to
    // draw a thinner rule, which made the same chart look like a different
    // component on the month where spending was simple.
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.slip),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            for (var i = 0; i < drawable.length; i++) ...[
              Expanded(
                flex: (drawable[i].amount / total * 1000).round(),
                child: Container(color: colours[i]),
              ),
              if (i < drawable.length - 1 && gaps[i])
                Container(
                  key: ValueKey('category-bar-warm-gap-$i'),
                  width: warmGap,
                  color: scheme.surface,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
