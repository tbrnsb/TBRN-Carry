import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/amount_text.dart';
import 'package:daily_companion/widgets/category_bar.dart';

/// Which picture the breakdown draws: the ranked bars or the ring.
enum BreakdownView { bar, donut }

/// "Where it went": expenses and income, one direction at a time.
///
/// The two halves share one 48dp control row — a compact sliding-underline
/// sub-tab pair on the left and the bar/donut pill on the right — and one
/// content box that is only as tall as the page currently showing. Expenses
/// draws a ranked list: name, share and amount over a 4dp track in the
/// category's own colour. Income draws the ring beside its legend. Both end in
/// the pinned total under a hairline.
///
/// The box is intrinsic, never a fixed reservation. As the page, its view or
/// the number of categories changes, the pager resizes in 240ms, so the ledger
/// below moves only when the content genuinely needs a different height.
class BreakdownPager extends StatefulWidget {
  const BreakdownPager({
    super.key,
    required this.expenseSegments,
    required this.incomeSegments,
    required this.currencySymbol,
    this.showTitle = true,
    this.contentHeight,
  });

  /// The month's expense categories, largest first.
  final List<CategoryBarSegment> expenseSegments;

  /// The month's income categories, largest first.
  final List<CategoryBarSegment> incomeSegments;

  final String currencySymbol;

  /// Whether the pager's own "Where it went" title is drawn.
  ///
  /// False when a shared chart area already carries the title in its outer tab
  /// header. Kept so the standalone widget can still name itself.
  final bool showTitle;

  /// A fixed height for the whole box, when the owner has already measured it.
  ///
  /// Null means "measure the page I am showing"; the shared chart area passes
  /// null so the pager can be its own intrinsic height.
  final double? contentHeight;

  /// The baseline the old fixed box used. Still exposed for callers and tests
  /// that compare a minimum against the mock's first-drawn height.
  static const double height = 224;

  /// The legacy ceiling at large text scales.
  static const double maxHeight = 284;

  /// The pager's legacy height for a text scale, capped.
  static double heightFor(double textScale) =>
      math.min(height * textScale, maxHeight);

  /// The page's height inside the legacy box.
  static double pageHeightFor(double textScale) =>
      heightFor(textScale) - controlHeight;

  /// The ring's outer diameter and thickness.
  static const double donutDiameter = 150;
  static const double donutThickness = 20;

  /// The ring's inner hole, derived so the drawn outer edge is exactly
  /// [donutDiameter] across.
  static const double ringHoleRadius = donutDiameter / 2 - donutThickness;

  /// The ranked row's track height.
  static const double barHeight = 4;

  /// The one control row: the sub-tabs on the left, the view pill on the right.
  static const double controlHeight = 48;

  /// One ranked row: its text line, the 7dp gap and the 4dp track.
  static const double rankedRowHeight = 44;

  /// One legend row beside the ring.
  static const double legendRowHeight = 30;

  /// The pinned total: the hairline, a gap and the amount line.
  static const double totalRowHeight = 44;

  /// One view-toggle tap target. The visual pill is smaller.
  static const double viewToggleSize = 48;

  /// The visible width of one view-toggle segment.
  static const double viewToggleWidth = 46;
  static const double viewToggleHeight = 38;

  /// The sub-tab label size.
  static const double subTabLabelSize = 15;

  /// Positive segments, the only ones the rows, ring and legend draw.
  static int positiveCount(List<CategoryBarSegment> segments) =>
      segments.where((s) => s.amount.isFinite && s.amount > 0).length;

  /// The height a page needs for [count] listed categories.
  ///
  /// The height is intrinsic: it is the control row plus the rows (or the ring
  /// and its legend) plus the pinned total. At a larger text scale the rows
  /// grow with the text, so nothing is clipped.
  static double heightForPage({
    required int count,
    required BreakdownView view,
    required double textScale,
  }) {
    final scale = textScale.clamp(1.0, 2.0);
    final body = view == BreakdownView.donut
        ? math.max(donutDiameter, count * legendRowHeight * scale)
        : count * rankedRowHeight * scale;
    return controlHeight + body + totalRowHeight;
  }

  /// The card body's height once the 48dp control row has been lifted out.
  ///
  /// The unified graphs carousel owns the control row above all eight cards, so
  /// each breakdown card asks for only its body: the rows (or ring and legend)
  /// plus the pinned total. Keeping the subtraction here means the carousel and
  /// the standalone pager cannot disagree about how much a card needs.
  static double cardHeightFor({
    required int count,
    required BreakdownView view,
    required double textScale,
  }) {
    return math.max(
      0,
      heightForPage(count: count, view: view, textScale: textScale) -
          controlHeight,
    );
  }

  /// The tallest of the two directions at the current page and view.
  ///
  /// Used by callers that want one stable height for the whole section. The
  /// pager itself asks [heightForPage] for the page it is showing.
  static double contentHeightFor({
    required int expenseCount,
    required int incomeCount,
    required double pageWidth,
    required double textScale,
  }) {
    final bar = heightForPage(
      count: math.max(expenseCount, incomeCount),
      view: BreakdownView.bar,
      textScale: textScale,
    );
    final donut = heightForPage(
      count: math.max(expenseCount, incomeCount),
      view: BreakdownView.donut,
      textScale: textScale,
    );
    return math.max(bar, donut);
  }

  /// The legacy legend-grid helpers, kept so callers that still ask the old
  /// question get a coherent answer; the pager no longer uses a grid.
  static int legendColumnsFor(double pageWidth) {
    if (pageWidth >= 640) return 3;
    if (pageWidth >= 360) return 2;
    return 1;
  }

  static int legendRowsFor(int categories, int columns) {
    if (categories <= 0 || columns <= 0) return 0;
    return (categories + columns - 1) ~/ columns;
  }

  @override
  State<BreakdownPager> createState() => _BreakdownPagerState();
}

class _BreakdownPagerState extends State<BreakdownPager>
    with AutomaticKeepAliveClientMixin {
  /// SESSION state only: which direction and which picture each direction
  /// remembers. Expenses opens as the ranked list, Income as the ring, exactly
  /// as the mocks show them.
  int _page = 0;
  final List<BreakdownView> _views = [BreakdownView.bar, BreakdownView.donut];

  double _dragDx = 0;

  @override
  bool get wantKeepAlive => true;

  List<CategoryBarSegment> get _segments =>
      _page == 0 ? widget.expenseSegments : widget.incomeSegments;

  List<CategoryBarSegment> get _drawable => _segments
      .where((s) => s.amount.isFinite && s.amount > 0)
      .toList(growable: false);

  void _selectPage(int page) {
    if (page == _page) return;
    setState(() => _page = page);
  }

  void _selectView(BreakdownView view) {
    if (_views[_page] == view) return;
    setState(() => _views[_page] = view);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final view = _views[_page];
    final targetHeight =
        widget.contentHeight ??
        BreakdownPager.heightForPage(
          count: _drawable.length,
          view: view,
          textScale: textScale,
        );

    // The chart area around this pager owns the 240ms height animation. An
    // AnimatedSize here would nest inside that one and fight it during layout.
    return SizedBox(
      key: const ValueKey('breakdown-pager'),
      height: targetHeight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: BreakdownPager.controlHeight,
            child: BreakdownControls(
              showTitle: widget.showTitle,
              direction: _page,
              view: view,
              onDirectionChanged: _selectPage,
              onViewChanged: _selectView,
            ),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragStart: (_) => _dragDx = 0,
              onHorizontalDragUpdate: (details) => _dragDx += details.delta.dx,
              onHorizontalDragEnd: (_) {
                if (_dragDx < -40 && _page == 0) _selectPage(1);
                if (_dragDx > 40 && _page == 1) _selectPage(0);
                _dragDx = 0;
              },
              child: AnimatedSwitcher(
                duration: AppMotion.enabled(context)
                    ? const Duration(milliseconds: 240)
                    : Duration.zero,
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeOutCubic,
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.topLeft,
                  children: [...previous, ?current],
                ),
                child: KeyedSubtree(
                  key: ValueKey('breakdown-page-$_page'),
                  child: _pageBody(view),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pageBody(BreakdownView view) {
    final id = _page == 0 ? 'expenses' : 'income';
    return BreakdownCard(
      id: id,
      view: view,
      segments: _segments,
      currencySymbol: widget.currencySymbol,
    );
  }
}

/// The body of one breakdown card: ranked rows or the ring, then the total.
///
/// Extracted so the standalone [BreakdownPager] and the unified graphs
/// carousel draw the same page at the same measures. The control row is NOT
/// part of this widget: the carousel lifts it above all eight cards.
///
/// The body interprets its own height. It is normally handed exactly the
/// measure [BreakdownPager.cardHeightFor] asks for; if the text scale or a
/// category name ever needs more, the rows scroll INSIDE the card while the
/// total stays pinned, instead of overflowing the card and clipping a row.
class BreakdownCard extends StatelessWidget {
  const BreakdownCard({
    super.key,
    required this.id,
    required this.view,
    required this.segments,
    required this.currencySymbol,
  });

  /// `expenses` or `income`; names the body, the empty copy and its keys.
  final String id;

  final BreakdownView view;
  final List<CategoryBarSegment> segments;
  final String currencySymbol;

  /// The segments this card actually draws, largest-first as supplied.
  static List<CategoryBarSegment> drawableOf(
    List<CategoryBarSegment> segments,
  ) {
    return segments
        .where((s) => s.amount.isFinite && s.amount > 0)
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    final drawable = drawableOf(segments);
    if (drawable.isEmpty) {
      return _EmptyBreakdownPage(
        id: id,
        view: view,
        copy: id == 'expenses'
            ? 'No expenses this month.'
            : 'No income this month.',
        roles: roles,
      );
    }
    final total = drawable.fold<double>(0, (sum, s) => sum + s.amount);
    return Column(
      key: ValueKey('breakdown-body-$id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          // The scroll view is a floor, not the normal state: the pinned
          // height is measured to fit these rows. If a future font or a very
          // long list outgrows it, the rows remain reachable instead of
          // becoming a black-and-yellow overflow stripe.
          child: SingleChildScrollView(
            key: ValueKey('breakdown-scroll-$id'),
            child: RepaintBoundary(
              child: view == BreakdownView.donut
                  ? _DonutPanel(segments: drawable, total: total, roles: roles)
                  : _RankedRows(
                      segments: drawable,
                      total: total,
                      roles: roles,
                      currencySymbol: currencySymbol,
                    ),
            ),
          ),
        ),
        _TotalRow(
          key: ValueKey('breakdown-total-$id'),
          total: total,
          currencySymbol: currencySymbol,
          roles: roles,
        ),
      ],
    );
  }
}

/// Expenses | Income and the bar/donut pill, on one 48dp row.
///
/// The unified graphs carousel owns this row above the cards; [BreakdownPager]
/// draws it inside its own box. One widget, one set of keys, so both routes
/// through the same control move the same page.
class BreakdownControls extends StatelessWidget {
  const BreakdownControls({
    super.key,
    required this.direction,
    required this.view,
    required this.onDirectionChanged,
    required this.onViewChanged,
    this.showTitle = false,
  });

  /// 0 = Expenses, 1 = Income.
  final int direction;

  final BreakdownView view;
  final ValueChanged<int> onDirectionChanged;
  final ValueChanged<BreakdownView> onViewChanged;

  /// Whether the standalone pager's "Where it went" title is drawn.
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final roles = DesignRoles.of(context);
    return SizedBox(
      height: BreakdownPager.controlHeight,
      child: Row(
        children: [
          if (showTitle)
            Flexible(
              child: Text(
                'Where it went',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.label(Theme.of(context).colorScheme),
              ),
            ),
          // A large system font must not push the view pill off the row. The
          // tabs keep their drawn size and scale down as one unit.
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: _SubTabs(
                  selectedIndex: direction,
                  onChanged: onDirectionChanged,
                  roles: roles,
                ),
              ),
            ),
          ),
          _ViewPill(roles: roles, selected: view, onChanged: onViewChanged),
        ],
      ),
    );
  }
}

/// The compact Expenses | Income sub-tabs with a sliding underline.
///
/// Same language as the outer header, one size down: 15sp labels, a 2dp
/// underline that is the label plus 24dp, sliding and resizing in 240ms. The
/// 48dp row is the tap target; the drawn band is 40.
class _SubTabs extends StatelessWidget {
  const _SubTabs({
    required this.selectedIndex,
    required this.onChanged,
    required this.roles,
  });

  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final DesignRoles roles;

  static const List<String> _labels = ['Expenses', 'Income'];
  static const double _bandHeight = 40;
  static const double _horizontalPadding = 12;

  TextStyle _style({required bool selected}) => TextStyle(
    fontFamily: 'Bricolage',
    fontSize: BreakdownPager.subTabLabelSize,
    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
    color: selected ? roles.text : roles.sub,
    fontVariations: [FontVariation('wght', selected ? 600 : 500)],
    fontFeatures: const [FontFeature.enable('tnum')],
    leadingDistribution: TextLeadingDistribution.even,
  );

  double _width(String label, TextStyle style, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout();
    return painter.width + _horizontalPadding * 2;
  }

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final styles = [_style(selected: true), _style(selected: false)];
    final widths = [
      _width(_labels[0], styles[0], scaler),
      _width(_labels[1], styles[1], scaler),
    ];
    final underlineLeft = selectedIndex == 0 ? 0.0 : widths[0];
    final underlineWidth = widths[selectedIndex];

    return SizedBox(
      height: BreakdownPager.controlHeight,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return Stack(
            clipBehavior: Clip.none,
            children: [
              AnimatedPositioned(
                duration: AppMotion.enabled(context)
                    ? const Duration(milliseconds: 240)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                left: underlineLeft,
                bottom: (BreakdownPager.controlHeight - _bandHeight) / 2,
                width: underlineWidth,
                height: 2,
                child: DecoratedBox(
                  key: const ValueKey('breakdown-sub-underline'),
                  decoration: BoxDecoration(
                    color: roles.text,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _labels.length; i++)
                    SizedBox(
                      width: widths[i],
                      height: BreakdownPager.controlHeight,
                      child: InkWell(
                        key: ValueKey(
                          i == 0
                              ? 'breakdown-tab-expenses'
                              : 'breakdown-tab-income',
                        ),
                        onTap: selectedIndex == i ? null : () => onChanged(i),
                        hoverColor: Colors.transparent,
                        splashColor: Colors.transparent,
                        highlightColor: Colors.transparent,
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: SizedBox(
                            height: _bandHeight,
                            child: Center(
                              child: AnimatedDefaultTextStyle(
                                duration: AppMotion.enabled(context)
                                    ? const Duration(milliseconds: 240)
                                    : Duration.zero,
                                curve: Curves.easeOutCubic,
                                style: i == selectedIndex
                                    ? styles[0]
                                    : styles[1],
                                child: Text(
                                  _labels[i],
                                  maxLines: 1,
                                  softWrap: false,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The bar/donut pill: two segments under one sliding primary indicator.
class _ViewPill extends StatelessWidget {
  const _ViewPill({
    required this.roles,
    required this.selected,
    required this.onChanged,
  });

  final DesignRoles roles;
  final BreakdownView selected;
  final ValueChanged<BreakdownView> onChanged;

  @override
  Widget build(BuildContext context) {
    final selectedIndex = selected == BreakdownView.bar ? 0 : 1;
    const target = BreakdownPager.viewToggleSize;
    return Center(
      // The pill's LAYOUT is 48dp tall even though its visual is the mock's
      // 38, so each segment's tap target is real rather than an overflow box
      // that Flutter will not hit-test outside its parent.
      child: SizedBox(
        width: target * 2,
        height: target,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // The visual pill, 88x38, centred in the 96x48 target pair.
            DecoratedBox(
              decoration: BoxDecoration(
                color: roles.surface,
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: roles.line),
              ),
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ViewSegment(
                      roles: roles,
                      fillKey: const ValueKey('breakdown-view-bar-fill'),
                      selected: selectedIndex == 0,
                      icon: Icons.bar_chart_outlined,
                      selectedIcon: Icons.bar_chart_rounded,
                    ),
                    const SizedBox(width: 2),
                    _ViewSegment(
                      roles: roles,
                      fillKey: const ValueKey('breakdown-view-donut-fill'),
                      selected: selectedIndex == 1,
                      icon: Icons.pie_chart_outline_rounded,
                      selectedIcon: Icons.pie_chart_rounded,
                    ),
                  ],
                ),
              ),
            ),
            // Two 48dp targets over the visual. The bar target owns the left
            // half, the donut target the right.
            Positioned.fill(
              child: Row(
                children: [
                  Expanded(
                    child: _ViewTarget(
                      buttonKey: const ValueKey('breakdown-view-bar'),
                      tooltip: 'Bar chart',
                      selected: selectedIndex == 0,
                      onTap: () => onChanged(BreakdownView.bar),
                    ),
                  ),
                  Expanded(
                    child: _ViewTarget(
                      buttonKey: const ValueKey('breakdown-view-donut'),
                      tooltip: 'Donut chart',
                      selected: selectedIndex == 1,
                      onTap: () => onChanged(BreakdownView.donut),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One 48dp pill segment target, transparent over the visual.
class _ViewTarget extends StatelessWidget {
  const _ViewTarget({
    required this.buttonKey,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  final Key buttonKey;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        selected: selected,
        label: tooltip,
        child: InkWell(
          key: buttonKey,
          onTap: onTap,
          hoverColor: Colors.transparent,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// One pill segment's visual: a 40x32 fill and an 18dp glyph.
class _ViewSegment extends StatelessWidget {
  const _ViewSegment({
    required this.roles,
    required this.fillKey,
    required this.selected,
    required this.icon,
    required this.selectedIcon,
  });

  final DesignRoles roles;
  final Key fillKey;
  final bool selected;
  final IconData icon;
  final IconData selectedIcon;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedContainer(
        key: selected ? fillKey : null,
        duration: AppMotion.enabled(context)
            ? const Duration(milliseconds: 240)
            : Duration.zero,
        curve: Curves.easeOutCubic,
        width: 40,
        height: 32,
        decoration: BoxDecoration(
          color: selected ? roles.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(
          selected ? selectedIcon : icon,
          size: 18,
          color: selected ? roles.onPrimary : roles.sub,
        ),
      ),
    );
  }
}

/// The ranked list: one row per category, a 4dp track in its own colour.
class _RankedRows extends StatelessWidget {
  const _RankedRows({
    required this.segments,
    required this.total,
    required this.roles,
    required this.currencySymbol,
  });

  final List<CategoryBarSegment> segments;
  final double total;
  final DesignRoles roles;
  final String currencySymbol;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shares = legendPercentShares([
      for (final segment in segments) segment.amount,
    ], total);

    return ClipRect(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < segments.length; i++)
            _RankedRow(
              key: ValueKey('breakdown-ranked-row-$i'),
              segment: segments[i],
              share: shares[i],
              roles: roles,
              scheme: scheme,
              currencySymbol: currencySymbol,
              fraction: total <= 0 ? 0 : segments[i].amount / total,
              index: i,
            ),
        ],
      ),
    );
  }
}

class _RankedRow extends StatelessWidget {
  const _RankedRow({
    super.key,
    required this.segment,
    required this.share,
    required this.roles,
    required this.scheme,
    required this.currencySymbol,
    required this.fraction,
    required this.index,
  });

  final CategoryBarSegment segment;
  final int share;
  final DesignRoles roles;
  final ColorScheme scheme;
  final String currencySymbol;
  final double fraction;
  final int index;

  @override
  Widget build(BuildContext context) {
    final colour = AppCategoryColour.forMeta(
      segment.meta,
      scheme.surface,
      scheme: scheme,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              // The name takes what is left; the amount gets a bounded column
              // so a large system font scales the money down instead of
              // pushing the percent off the row.
              final amountWidth = math.min(140.0, constraints.maxWidth * 0.42);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      segment.meta.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Bricolage',
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        fontVariations: const [FontVariation('wght', 500)],
                        color: roles.text,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '$share%',
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: 'Bricolage',
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      fontVariations: const [FontVariation('wght', 500)],
                      color: roles.sub,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: amountWidth,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        AppFormat.money(segment.amount, symbol: currencySymbol),
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          fontFamily: 'Bricolage',
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          fontVariations: const [FontVariation('wght', 600)],
                          color: roles.text,
                          fontFeatures: const [FontFeature.enable('tnum')],
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 7),
          _GrowBar(
            key: ValueKey('breakdown-ranked-track-$index'),
            colour: colour,
            fraction: fraction,
            roles: roles,
            index: index,
          ),
        ],
      ),
    );
  }
}

/// A 4dp track whose coloured fill grows from zero with a 30ms stagger.
class _GrowBar extends StatefulWidget {
  const _GrowBar({
    super.key,
    required this.colour,
    required this.fraction,
    required this.roles,
    required this.index,
  });

  final Color colour;
  final double fraction;
  final DesignRoles roles;
  final int index;

  @override
  State<_GrowBar> createState() => _GrowBarState();
}

class _GrowBarState extends State<_GrowBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _grow;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _grow = CurvedAnimation(
      parent: _controller,
      curve: Interval(
        (widget.index * 30 / 360).clamp(0.0, 0.9),
        ((widget.index * 30 + 300) / 360).clamp(0.0, 1.0),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!AppMotion.enabled(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: BreakdownPager.barHeight,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: widget.roles.surface2,
          borderRadius: BorderRadius.circular(2),
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: AnimatedBuilder(
            animation: _grow,
            builder: (context, _) => FractionallySizedBox(
              widthFactor: (widget.fraction * _grow.value).clamp(0.0, 1.0),
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: widget.colour,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The ring beside its legend, with the arcs sweeping clockwise.
class _DonutPanel extends StatelessWidget {
  const _DonutPanel({
    required this.segments,
    required this.total,
    required this.roles,
  });

  final List<CategoryBarSegment> segments;
  final double total;
  final DesignRoles roles;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shares = legendPercentShares([
      for (final segment in segments) segment.amount,
    ], total);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: BreakdownPager.donutDiameter,
          height: BreakdownPager.donutDiameter,
          child: _SweptDonut(segments: segments),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < segments.length; i++)
                SizedBox(
                  height: BreakdownPager.legendRowHeight,
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: AppCategoryColour.forMeta(
                            segments[i].meta,
                            scheme.surface,
                            scheme: scheme,
                          ),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          segments[i].meta.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: 'Bricolage',
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            fontVariations: const [FontVariation('wght', 500)],
                            color: roles.text,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${shares[i]}%',
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'Bricolage',
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          fontVariations: const [FontVariation('wght', 500)],
                          color: roles.sub,
                          leadingDistribution: TextLeadingDistribution.even,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// The ring, revealed by a clockwise wedge over 360ms.
class _SweptDonut extends StatefulWidget {
  const _SweptDonut({required this.segments});

  final List<CategoryBarSegment> segments;

  @override
  State<_SweptDonut> createState() => _SweptDonutState();
}

class _SweptDonutState extends State<_SweptDonut>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!AppMotion.enabled(context)) {
      _controller.value = 1;
    } else if (!_controller.isAnimating && !_controller.isCompleted) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final chart = RepaintBoundary(
      child: PieChart(
        PieChartData(
          sectionsSpace: 3,
          centerSpaceRadius: BreakdownPager.ringHoleRadius,
          startDegreeOffset: -90,
          pieTouchData: PieTouchData(enabled: false),
          sections: [
            for (final segment in widget.segments)
              PieChartSectionData(
                value: segment.amount,
                color: AppCategoryColour.forMeta(
                  segment.meta,
                  scheme.surface,
                  scheme: scheme,
                ),
                radius: BreakdownPager.donutThickness,
                showTitle: false,
              ),
          ],
        ),
      ),
    );
    if (!AppMotion.enabled(context)) return chart;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) =>
          ClipPath(clipper: _SweepClipper(_controller.value), child: child),
      child: chart,
    );
  }
}

/// A wedge from twelve o'clock, clockwise, covering [fraction] of the circle.
class _SweepClipper extends CustomClipper<Path> {
  _SweepClipper(this.fraction);

  final double fraction;

  @override
  Path getClip(Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    if (fraction >= 1) {
      return Path()..addRect(Offset.zero & size);
    }
    final path = Path()..moveTo(centre.dx, centre.dy);
    final sweep = math.pi * 2 * fraction;
    path.arcTo(
      Rect.fromCircle(center: centre, radius: size.longestSide),
      -math.pi / 2,
      sweep,
      false,
    );
    path.close();
    return path;
  }

  @override
  bool shouldReclip(_SweepClipper oldClipper) =>
      oldClipper.fraction != fraction;
}

/// The pinned total: a rule, then "Total" and the type's month figure.
class _TotalRow extends StatelessWidget {
  const _TotalRow({
    super.key,
    required this.total,
    required this.currencySymbol,
    required this.roles,
  });

  final double total;
  final String currencySymbol;
  final DesignRoles roles;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: BreakdownPager.totalRowHeight,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Divider(height: 1, thickness: 1, color: roles.line),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Total',
                style: TextStyle(
                  fontFamily: 'Bricolage',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  fontVariations: const [FontVariation('wght', 700)],
                  color: roles.text,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
              const SizedBox(width: 12),
              // The amount owns ALL the width the label leaves, then aligns
              // itself to that content edge. A Spacer beside a Flexible split
              // the free width in two, so a short total stopped mid-row while
              // the ranked amounts above it ended at the card's edge.
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: AmountText(
                      total,
                      role: AmountRole.transaction,
                      symbol: currencySymbol,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A type with nothing recorded: an outline of the chart, and one true line.
class _EmptyBreakdownPage extends StatelessWidget {
  const _EmptyBreakdownPage({
    required this.id,
    required this.view,
    required this.copy,
    required this.roles,
  });

  final String id;
  final BreakdownView view;
  final String copy;
  final DesignRoles roles;

  @override
  Widget build(BuildContext context) {
    final line = Text(
      copy,
      key: ValueKey('breakdown-empty-$id'),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontFamily: 'Bricolage', fontSize: 13, color: roles.sub),
    );

    if (view == BreakdownView.donut) {
      return Row(
        children: [
          Container(
            key: ValueKey('breakdown-empty-outline-$id'),
            width: BreakdownPager.donutDiameter,
            height: BreakdownPager.donutDiameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: roles.line,
                width: BreakdownPager.donutThickness,
              ),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(child: line),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          key: ValueKey('breakdown-empty-outline-$id'),
          height: BreakdownPager.barHeight,
          decoration: BoxDecoration(
            border: Border.all(color: roles.line),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(height: 12),
        line,
      ],
    );
  }
}

/// The legend's whole-number shares, adding up to exactly 100.
List<int> legendPercentShares(List<double> amounts, double total) {
  if (amounts.isEmpty) return const <int>[];
  if (total <= 0) return List<int>.filled(amounts.length, 0);

  final exact = [for (final amount in amounts) amount / total * 100];
  final shares = [for (final value in exact) value.floor()];
  final remaining = 100 - shares.fold<int>(0, (sum, share) => sum + share);

  final byRemainder = List<int>.generate(exact.length, (i) => i)
    ..sort((a, b) {
      final order = (exact[b] - shares[b]).compareTo(exact[a] - shares[a]);
      return order != 0 ? order : a.compareTo(b);
    });
  for (var i = 0; i < remaining && i < byRemainder.length; i++) {
    shares[byRemainder[i]]++;
  }
  return shares;
}
