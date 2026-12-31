import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'page_indicator.dart';

/// One chart at a time, with tappable page dots.
///
/// The three time-series charts stacked in a column pushed the first transaction
/// row about eleven hundred pixels down, so the screen opened as a wall of graphs
/// and the actual ledger was somewhere below the fold. Splitting them across
/// pages puts one graph on screen at a time and gives the dots room to say how
/// many there are.
///
/// NEVER put two charts side by side here. At 360dp that is about 165 pixels
/// each, and the donut alone is already 132 — two of them would be unreadable
/// rather than compact.
///
/// The dots are tappable and labelled. A carousel whose only way forward is a
/// swipe has no affordance, and nobody finds page two. The count is spelled out
/// in words as well, so it does not depend on recognising a row of pips.
class ChartPager extends StatefulWidget {
  const ChartPager({
    super.key,
    required this.pages,
    this.height,
    this.heights,
    this.labels = const <String>[],
    this.dotsOnly = false,
    this.unpaddedPages = const <int>{},
  });

  /// One widget per page, in order.
  final List<Widget> pages;

  /// One intrinsic height per page, in order.
  ///
  /// Each page of the time series is only as tall as its own content, so the
  /// box grows and shrinks in 240ms when the page changes. A caller that has
  /// not measured its pages can leave this null and fall back to [height].
  final List<double>? heights;

  /// A short name per page, shown beside the count. Optional: an empty list
  /// falls back to the count alone.
  final List<String> labels;

  /// Draws the dots without the "2 of 3, Daily" count beside them.
  ///
  /// A pager that already sits under a named tab does not need its count
  /// restated in words. The dots still say how many pages there are and which
  /// one is showing; the heading names what the pages are.
  final bool dotsOnly;

  /// Pages that need the WHOLE chart width rather than the usual 8dp right
  /// inset. The heatmap card is the one: it centres a fixed-width card, and a
  /// one-sided inset would move its centre 4dp left of the chart's.
  final Set<int> unpaddedPages;

  /// The dot row's height. Part of the pager's own chrome, so a caller that
  /// must fit the whole pager inside a fixed box can subtract it.
  static const double dotsRowHeight = PageDot.rowHeight;

  /// The gap between the page box and the dot row.
  ///
  /// 4, not the row's usual 8: the shared content height is the breakdown's
  /// 224/284, and a 192 chart box plus a 24dp dot row plus 8 left the heatmap
  /// page 2px short. The gap is chrome, not chart, so it pays for the page.
  static const double dotsGap = AppSpacing.xxs;

  /// The page box height that fits a pager inside [contentHeight].
  ///
  /// page box + gap + dots row = [contentHeight], which is what lets the time
  /// series and the breakdown share ONE content box. A caller that already owns
  /// that number passes the result as [height]; the pager then does not grow it
  /// with the text scale a second time.
  static double pageBoxForContent(double contentHeight) =>
      contentHeight - dotsGap - dotsRowHeight;

  /// Overrides the computed box height. Almost never set; it exists so a test
  /// can pin the box, and so a caller that genuinely knows its height need not
  /// ask.
  final double? height;

  /// The most the box is allowed to grow for a large system font.
  ///
  /// A chart page is mostly TEXT -- a title, a legend, a caption -- so a bigger
  /// font needs a bigger box or the plot is drawn over its own heading. The
  /// pages themselves ask for no more room than they are given ([Expanded] plots,
  /// see `spend_trend_cards.dart`), so the box growing is what keeps them from
  /// overflowing rather than trading one clipping problem for another.
  ///
  /// CLAMPED, because at a huge font an unclamped box is a full screen of chart
  /// and the page below it is pushed off; past this the page is allowed to be
  /// cramped rather than unbounded.
  ///
  /// 2.4 rather than 1.6: the base box is 220 now, so the allowance has to reach
  /// higher for the same absolute room. At 1.6 a 2x system font got 352 and the
  /// weekly page's four lines of prose left the plot too little room for
  /// fl_chart's own axis labels, which overflowed the page.
  static const double maxTextScaleGrowth = 2.4;

  /// One height for every page, so nothing below the dots moves while the user
  /// swipes or taps them. Per-page heights were tried and abandoned: measuring
  /// them needs the pages laid out unconstrained off-screen, which means a second
  /// copy of every chart in the tree, and the two attempts at it produced a
  /// stale number that clipped a page and then a layout that fought itself.
  ///
  /// 220: the four time-series pages are COMPACT readings that follow the
  /// ledger, not the screen's subject. The pages fill the box (their plots are
  /// [Expanded]), so the height is the whole cost of the section, and the old
  /// 360 reserved a card-and-a-half of chart under every list. The box still
  /// grows with the system font, clamped by [maxTextScaleGrowth], because a page
  /// is mostly text and a fixed box would draw the plot over its own heading.
  ///
  /// `chart_pager_test.dart` asserts that no page overflows this box at either
  /// viewport, so a chart that grows past it fails a test instead of silently
  /// clipping.
  static const double pageHeight = 220;

  @override
  State<ChartPager> createState() => _ChartPagerState();
}

class _ChartPagerState extends State<ChartPager> {
  final _controller = PageController();
  int _index = 0;

  /// The page a programmatic jump is animating toward, if any. A PageView
  /// fires onPageChanged for every page crossed, so a dot jump from page 0 to
  /// page 3 must not buzz three times for one tap.
  int? _programmaticTarget;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.pages.length;
    if (count == 0) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The surrounding chart area owns the 240ms height animation. An
        // AnimatedSize here would nest inside it and mutate itself during the
        // outer layout pass.
        SizedBox(
          key: const ValueKey('chart-page-box'),
          height: _boxHeight(context),
          child: PageView.builder(
            controller: _controller,
            itemCount: count,
            onPageChanged: (i) {
              // _goTo already moved _index and fired the one haptic; page
              // changes during that programmatic animation are the same dot
              // tap, not new swipes.
              if (_programmaticTarget != null) {
                if (i == _programmaticTarget) _programmaticTarget = null;
                return;
              }
              if (i == _index) return;
              AppHaptics.select();
              setState(() => _index = i);
            },
            itemBuilder: (context, i) => Padding(
              padding: widget.unpaddedPages.contains(i)
                  ? EdgeInsets.zero
                  : const EdgeInsets.only(right: AppSpacing.xs),
              child: KeyedSubtree(
                // A page's identity, so a rebuild does not reuse the previous
                // page's element and leave a chart painted twice.
                key: ValueKey('chart-page-$i'),
                // CLIPPED, and hung from the TOP.
                //
                // The clip is the guarantee, and it is here because a plot that
                // is taller than its slot used to be painted OVER the heading
                // above it. A page now fills its slot exactly, so this normally
                // clips nothing at all.
                //
                // TOP, not centre: every page begins its own heading on the
                // box's first line, so swiping does not shift the reading down
                // and up.
                child: ClipRect(
                  child: Align(
                    alignment: Alignment.topLeft,
                    // A page keeps ITS OWN height even while the box is the
                    // height of a different page. Without this the heatmap,
                    // which is the tallest page, would be laid out in a
                    // shorter page's box whenever the reader swipes away and
                    // would report an overflow while off screen.
                    child: OverflowBox(
                      alignment: Alignment.topLeft,
                      minHeight: _pageHeightFor(context, i),
                      maxHeight: _pageHeightFor(context, i),
                      child: SizedBox(
                        height: _pageHeightFor(context, i),
                        child: _PageShift(
                          controller: _controller,
                          index: i,
                          child: widget.pages[i],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: ChartPager.dotsGap),
        PageIndicatorRow(
          keyPrefix: 'chart',
          count: count,
          index: _index,
          labels: widget.labels,
          showCount: !widget.dotsOnly,
          designFinal: true,
          onSelect: _goTo,
        ),
      ],
    );
  }

  /// The box height for this text scale.
  ///
  /// Grows with the system font, clamped, because a chart page is mostly text and
  /// a fixed box draws the plot over its own heading once the text outgrows it.
  /// The pages ask for no more than they are given -- their plots are
  /// [Expanded] -- so the extra room is absorbed by the plot rather than being
  /// clipped, and nothing below the dots moves.
  double _boxHeight(BuildContext context) => _pageHeightFor(context, _index);

  /// The height of page [index]: its own measure when the caller supplied one,
  /// otherwise the pinned height, otherwise the default grown for the font.
  double _pageHeightFor(BuildContext context, int index) {
    final measured = widget.heights;
    if (measured != null &&
        measured.isNotEmpty &&
        index >= 0 &&
        index < measured.length) {
      return measured[index];
    }
    final pinned = widget.height;
    if (pinned != null) return pinned;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return ChartPager.pageHeight *
        scale.clamp(1.0, ChartPager.maxTextScaleGrowth);
  }

  void _goTo(int i) {
    if (i == _index) return;
    AppHaptics.select();
    setState(() => _index = i);
    _programmaticTarget = i;
    // animateToPage rather than jumpTo: a jump leaves the previous page
    // half-scrolled, which looks like a rendering fault.
    _controller
        .animateToPage(
          i,
          duration: AppMotion.medium,
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (_programmaticTarget == i) _programmaticTarget = null;
        });
  }
}

/// The page's own fade and 12dp shift as the pager moves between pages.
///
/// A [PageView] already slides a page across, so this is the reading settling
/// into place rather than a second slide: the page fades as it leaves and the
/// content shifts a further 12dp in the swipe direction. Reduced motion leaves
/// the page exactly where the viewport puts it.
class _PageShift extends StatelessWidget {
  const _PageShift({
    required this.controller,
    required this.index,
    required this.child,
  });

  final PageController controller;
  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.enabled(context)) return child;
    return AnimatedBuilder(
      animation: controller,
      child: child,
      builder: (context, child) {
        final page = controller.hasClients && controller.position.haveDimensions
            ? (controller.page ?? index.toDouble())
            : index.toDouble();
        final delta = (page - index).clamp(-1.0, 1.0);
        final distance = delta.abs();
        return Opacity(
          opacity: (1 - distance).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(12 * delta, 0),
            child: child,
          ),
        );
      },
    );
  }
}
