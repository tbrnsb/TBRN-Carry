import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:daily_companion/models/expense_category_meta.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/ledger_row.dart';

/// One slice of a [SpendBreakdownCard].
class BreakdownSegment {
  const BreakdownSegment({required this.meta, required this.amount});

  final CategoryMeta meta;
  final double amount;
}

/// Donut chart plus legend for one transaction type's category breakdown.
///
/// Expenses and income use the same widget but are fed different segments, so
/// an expense breakdown never shows income categories and vice versa. A type
/// with nothing recorded renders nothing rather than an empty donut.
class SpendBreakdownCard extends StatelessWidget {
  const SpendBreakdownCard({
    super.key,
    this.title,
    required this.segments,
    required this.currencySymbol,
  });

  /// Narrowest measure at which the donut and the legend still sit side by
  /// side. Below this the legend gets too little width for a formatted amount
  /// such as "€ 1,234.50" and the row is stacked instead.
  ///
  /// The old layout was an unconditional 132px donut plus an Expanded legend.
  /// At 360dp that left the legend roughly 148dp, which is not enough for a
  /// long amount, so the two collided. A fixed guess is wrong because the card
  /// is used in a padded list; [LayoutBuilder] measures the real constraint.
  static const double sideBySideBreakpoint = 400;

  /// The donut is square, so its edge sets the height of the side-by-side row.
  static const double _donutSize = 132;

  /// The card's own label. Optional: a host that already names the section
  /// above the card (the Transactions screen's pager) omits it, so the block
  /// is not a heading repeated twice.
  final String? title;
  final List<BreakdownSegment> segments;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    // The provider already drops non-positive totals, but fl_chart cannot lay
    // out a NaN or infinite slice, so the card refuses to draw them.
    final drawable = segments
        .where((s) => s.amount.isFinite && s.amount > 0)
        .toList(growable: false);
    if (drawable.isEmpty) return const SizedBox.shrink();

    final total = drawable.fold<double>(0, (sum, s) => sum + s.amount);

    // ONE category is a fact, not a chart: a donut with one full-circle slice
    // and a 100% legend is decoration around a single number, so the
    // breakdown is one ledger row — still under its own label, so a page
    // never loses the name of what it is showing.
    if (drawable.length == 1) {
      final only = drawable.single;
      final header = title;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (header != null) ...[
            Text(
              header,
              style: AppType.rowTitle(Theme.of(context).colorScheme),
            ),
            const SizedBox(height: AppSpacing.xs),
          ],
          LedgerRow(
            leading: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: AppCategoryColour.forMeta(
                  only.meta,
                  Theme.of(context).colorScheme.surface,
                  scheme: Theme.of(context).colorScheme,
                ),
                borderRadius: AppRadii.controlRadius,
              ),
            ),
            title: only.meta.name,
            // With no card title the row still says what the share is of, in
            // the neutral phrase a section header above does not give it.
            meta: title == null
                ? '100% of the period'
                : '100% of ${title!.toLowerCase()}',
            trailing: AmountText(
              only.amount,
              role: AmountRole.inline,
              symbol: currencySymbol,
            ),
          ),
        ],
      );
    }

    // TWO OR MORE: donut with the total in its centre, legend as direct rows
    // beside it. NO CARD — the section header and the label above the chart
    // give this block its structure, and a box around it would make the
    // screen read as a page of identical panels again.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(title!, style: AppType.rowTitle(Theme.of(context).colorScheme)),
          const SizedBox(height: AppSpacing.md),
        ],
        LayoutBuilder(
          builder: (context, constraints) {
            final legend = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Every segment gets a row. There are only six categories
                // per type, and truncating the list here would leave a
                // donut slice the user cannot identify.
                for (final segment in drawable)
                  _LegendRow(
                    meta: segment.meta,
                    amount: segment.amount,
                    total: total,
                    currencySymbol: currencySymbol,
                  ),
              ],
            );

            if (constraints.maxWidth >= sideBySideBreakpoint) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    height: _donutSize,
                    width: _donutSize,
                    child: _Donut(
                      drawable: drawable,
                      total: total,
                      currencySymbol: currencySymbol,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: legend),
                ],
              );
            }

            // Narrow: the donut goes above and the legend gets the whole
            // measure, so an amount is never truncated to fit beside it.
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: SizedBox(
                    height: _donutSize,
                    width: _donutSize,
                    child: _Donut(
                      drawable: drawable,
                      total: total,
                      currencySymbol: currencySymbol,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                legend,
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Donut extends StatelessWidget {
  const _Donut({
    required this.drawable,
    required this.total,
    required this.currencySymbol,
  });

  final List<BreakdownSegment> drawable;
  final double total;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    // The surface the slices are drawn ON, so the resolver is given the right
    // one. This card is `AppSurfaceTier.raised`, and reading `meta.color`
    // instead is what left Travel at 2.20:1 and Snacks at 1.86:1 on Gruvbox's
    // raised card — the registry hex is tuned for the original cream page, not for
    // whichever palette is active.
    final surface = AppSurfaces.specFor(AppSurfaceTier.raised, scheme).color;

    // ONE resolve for the whole set, then every slice reads its share out of
    // it. Resolving per slice would resolve the set repeatedly inside the
    // resolver anyway, and the set is the unit — several of these colours are
    // browns in one narrow lightness band, and moving only a failing one lands
    // it on top of a passing neighbour.
    //
    // The scheme goes with the surface: the palette decides the cast, the
    // surface decides the lightness, and a resolver given only one of them
    // draws the right colour for the wrong theme.
    final resolved = AppCategoryColour.allBuiltInOn(surface, scheme: scheme);

    // The TOTAL sits in the centre hole: the chart answers "where did it go"
    // AND "how much" without a second read.
    return Stack(
      alignment: Alignment.center,
      children: [
        PieChart(
          PieChartData(
            sectionsSpace: 2,
            centerSpaceRadius: 38,
            startDegreeOffset: -90,
            pieTouchData: PieTouchData(enabled: false),
            sections: [
              for (final segment in drawable)
                PieChartSectionData(
                  value: segment.amount,
                  // From the resolved set, never the registry hex. The `??` is a
                  // fallback for a category the resolver does not know — a custom
                  // one is handed back untouched by design, so this only fires if a
                  // name is missing from the built-in table entirely.
                  color:
                      resolved[segment.meta.name] ??
                      AppCategoryColour.forMeta(
                        segment.meta,
                        surface,
                        scheme: scheme,
                      ),
                  radius: 20,
                  showTitle: false,
                ),
            ],
          ),
        ),
        Text(
          AppFormat.money(total, symbol: currencySymbol),
          style: AppType.rowTitle(scheme)
              .copyWith(fontFeatures: AppType.tabularFigures),
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.meta,
    required this.amount,
    required this.total,
    required this.currencySymbol,
  });

  final CategoryMeta meta;
  final double amount;
  final double total;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final percent = total == 0 ? 0 : (amount / total * 100);

    // Same resolved colour the slice above it was drawn with, on the same
    // surface. A legend swatch that disagrees with its own slice is worse than
    // no legend.
    final swatch = AppCategoryColour.forMeta(
      meta,
      AppSurfaces.specFor(AppSurfaceTier.raised, colorScheme).color,
      scheme: colorScheme,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: swatch,
              // AppRadii.control, not a literal 3. At this swatch's 10px
              // it rounds to a circle, which is what a legend key wants.
              borderRadius: AppRadii.controlRadius,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Text(
              meta.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodySmall,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          // Both figures are Flexible so a long amount shrinks the label
          // rather than overflowing the row. The amount keeps its width
          // first, because it is the number the user is here for.
          Flexible(
            child: Text(
              '${percent.toStringAsFixed(0)}%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              AppFormat.money(amount, symbol: currencySymbol),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
