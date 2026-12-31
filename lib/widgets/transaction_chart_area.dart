import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/breakdown_pager.dart';
import 'package:daily_companion/widgets/category_bar.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';
import 'package:daily_companion/widgets/page_indicator.dart';

import 'package:daily_companion/widgets/spend_trend_cards.dart';

/// The two questions the month's money answers on one screen area.
enum TransactionChartTab { where, when }

/// One graphs carousel for the period shown in Transactions.
///
/// Eight cards, in the order the owner asked for:
///
///   0 Expenses bar      4 In and out, by day
///   1 Income bar        5 Running balance
///   2 Expenses donut    6 Heatmap
///   3 Income donut      7 By week
///
/// The top tabs, the Expenses/Income sub-tabs and the bar/donut pill all follow
/// the card, so one swipe across a type/view boundary moves the two controls
/// that describe it. Tapping any control jumps to the matching card; the page
/// controls let readers jump to the four cards in either section.
///
/// Each card is only as tall as its own content and the area animates the
/// change in 240ms. Reduced motion jumps straight to the end state.
class TransactionChartArea extends StatefulWidget {
  const TransactionChartArea({
    super.key,
    required this.expenseSegments,
    required this.incomeSegments,
    required this.currencySymbol,
    required this.dailyTotals,
    this.highlightedDate,
    this.onSelectDay,
  });

  /// The month's expense categories, largest first.
  final List<CategoryBarSegment> expenseSegments;

  /// The month's income categories, largest first.
  final List<CategoryBarSegment> incomeSegments;

  final String currencySymbol;

  /// The month's day totals, for the four time-series cards.
  final List<DayTotal> dailyTotals;

  /// The day the ledger filter is on, marked on every page with a day axis.
  final DateTime? highlightedDate;

  /// Called when a heatmap day is tapped. Null clears the day filter.
  final ValueChanged<DateTime?>? onSelectDay;

  /// The chart area's readable measure on a wide screen.
  static const double maxWidth = 720;

  /// The outer tab row's height, additional to the content box.
  static const double headerHeight = 48;

  static const Duration resize = Duration(milliseconds: 240);

  /// Cards in the Where it went section.
  static const int whereCards = 4;

  /// Cards in total.
  static const int cardCount = 8;

  /// The session's last outer tab.
  static TransactionChartTab _lastTab = TransactionChartTab.where;

  /// The tab the area will open on.
  @visibleForTesting
  static TransactionChartTab get lastTab => _lastTab;

  /// Forgets the remembered tab. Tests only.
  @visibleForTesting
  static void resetLastTab() => _lastTab = TransactionChartTab.where;

  /// Opens the next chart area on Where. Called when a practice session starts,
  /// so a mission that teaches both tabs always begins on the first one.
  static void resetForSession() => resetLastTab();

  /// The intrinsic height of each time-series page at [textScale] and [width].
  ///
  /// Kept for callers comparing the four When cards against the old pager.
  static List<double> pageHeights({
    required double width,
    required TextScaler textScaler,
  }) {
    final scale = textScaler.scale(1).clamp(1.0, 1.6);
    final cardWidth = math.min(width, HeatmapCard.maxWidth);
    return [
      230 * scale,
      230 * scale,
      HeatmapCard.heightFor(cardWidth, textScaler),
      300 * scale,
    ];
  }

  @override
  State<TransactionChartArea> createState() => _TransactionChartAreaState();
}

class _TransactionChartAreaState extends State<TransactionChartArea>
    with AutomaticKeepAliveClientMixin {
  late final PageController _controller;
  late int _index;

  /// The page a programmatic jump is animating toward, if any.
  ///
  /// A PageView fires onPageChanged once for every page crossed during an
  /// animation, so jumping from Where card 1 to When card 4 would otherwise
  /// buzz three times for one tap. The tap's own _goTo already fired the one
  /// haptic; page changes during that jump are part of the same gesture.
  int? _programmaticTarget;

  @override
  void initState() {
    super.initState();
    _index = TransactionChartArea._lastTab == TransactionChartTab.where ? 0 : 4;
    _controller = PageController(initialPage: _index);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  bool get _showsWhere => _index < TransactionChartArea.whereCards;

  /// 0 = Expenses, 1 = Income, valid in the Where section only.
  int get _direction => _index % 2;

  /// The view the active Where card draws.
  BreakdownView get _view =>
      _index < 2 ? BreakdownView.bar : BreakdownView.donut;

  /// The card's position inside its four-card section.
  int get _inSection => _index % TransactionChartArea.whereCards;

  int get _sectionStart => _showsWhere ? 0 : TransactionChartArea.whereCards;

  List<CategoryBarSegment> get _expenseDrawable =>
      BreakdownCard.drawableOf(widget.expenseSegments);

  List<CategoryBarSegment> get _incomeDrawable =>
      BreakdownCard.drawableOf(widget.incomeSegments);

  void _selectSection(bool where) {
    if (where != _showsWhere) {
      TutorialController.maybeOf(context)
          ?.signal(where ? 'money.whereOpened' : 'money.whenOpened');
    }
    _goTo(where ? 0 : TransactionChartArea.whereCards);
  }

  /// A sub-tab jumps to the same view of the other direction.
  void _selectDirection(int direction) {
    if (!_showsWhere || direction == _direction) return;
    _goTo((_view == BreakdownView.bar ? 0 : 2) + direction);
  }

  /// The pill jumps to the same direction's other view.
  void _selectView(BreakdownView view) {
    if (!_showsWhere || view == _view) return;
    _goTo((view == BreakdownView.bar ? 0 : 2) + _direction);
  }

  void _onPageChanged(int index) {
    if (_programmaticTarget != null) {
      if (index == _programmaticTarget) _programmaticTarget = null;
      return;
    }
    if (index == _index) return;
    AppHaptics.select();
    setState(() {
      _index = index;
      TransactionChartArea._lastTab = index < TransactionChartArea.whereCards
          ? TransactionChartTab.where
          : TransactionChartTab.when;
    });
  }

  void _goTo(int index) {
    if (index == _index) return;
    AppHaptics.select();
    setState(() {
      _index = index;
      TransactionChartArea._lastTab = index < TransactionChartArea.whereCards
          ? TransactionChartTab.where
          : TransactionChartTab.when;
    });
    if (AppMotion.enabled(context)) {
      _programmaticTarget = index;
      _controller
          .animateToPage(
            index,
            duration: TransactionChartArea.resize,
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (_programmaticTarget == index) _programmaticTarget = null;
          });
    } else {
      _controller.jumpToPage(index);
    }
  }

  /// The four When cards' page keys, unchanged for readers of the old pager.
  static const List<String> _whenLabels = [
    'Daily',
    'Balance',
    'Heatmap',
    'Weekly',
  ];

  /// The intrinsic height of card [index] at [pageWidth].
  double _heightForCard(int index, double pageWidth) {
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(1);
    switch (index) {
      case 0:
        return BreakdownPager.cardHeightFor(
          count: _expenseDrawable.length,
          view: BreakdownView.bar,
          textScale: scale,
        );
      case 1:
        return BreakdownPager.cardHeightFor(
          count: _incomeDrawable.length,
          view: BreakdownView.bar,
          textScale: scale,
        );
      case 2:
        return BreakdownPager.cardHeightFor(
          count: _expenseDrawable.length,
          view: BreakdownView.donut,
          textScale: scale,
        );
      case 3:
        return BreakdownPager.cardHeightFor(
          count: _incomeDrawable.length,
          view: BreakdownView.donut,
          textScale: scale,
        );
      case 4:
        return DailyTotalsChart.heightFor(scale);
      case 5:
        return 230 * scale.clamp(1.0, 1.6);
      case 6:
        final cardWidth = math.min(pageWidth, HeatmapCard.maxWidth);
        return HeatmapCard.heightFor(cardWidth, scaler);
      default:
        return WeeklyTotalsChart.heightFor(scale);
    }
  }

  Widget _card(int index) {
    switch (index) {
      case 0:
        return BreakdownCard(
          id: 'expenses',
          view: BreakdownView.bar,
          segments: widget.expenseSegments,
          currencySymbol: widget.currencySymbol,
        );
      case 1:
        return BreakdownCard(
          id: 'income',
          view: BreakdownView.bar,
          segments: widget.incomeSegments,
          currencySymbol: widget.currencySymbol,
        );
      case 2:
        return BreakdownCard(
          id: 'expenses',
          view: BreakdownView.donut,
          segments: widget.expenseSegments,
          currencySymbol: widget.currencySymbol,
        );
      case 3:
        return BreakdownCard(
          id: 'income',
          view: BreakdownView.donut,
          segments: widget.incomeSegments,
          currencySymbol: widget.currencySymbol,
        );
      case 4:
        return DailyTotalsChart(
          days: widget.dailyTotals,
          currencySymbol: widget.currencySymbol,
          highlightedDate: widget.highlightedDate,
        );
      case 5:
        return CumulativeBalanceChart(
          days: widget.dailyTotals,
          currencySymbol: widget.currencySymbol,
        );
      case 6:
        return HeatmapCard(
          days: widget.dailyTotals,
          currencySymbol: widget.currencySymbol,
          selectedDay: widget.highlightedDate,
          onSelectDay: widget.onSelectDay,
        );
      default:
        return WeeklyTotalsChart(
          days: widget.dailyTotals,
          currencySymbol: widget.currencySymbol,
        );
    }
  }

  /// The content column, with the 240ms height animation when motion is on.
  Widget _resizable({required bool enabled, required Widget child}) {
    if (!enabled) {
      return KeyedSubtree(
        key: const ValueKey('transaction-chart-content'),
        child: child,
      );
    }
    return AnimatedSize(
      key: const ValueKey('transaction-chart-content'),
      duration: TransactionChartArea.resize,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final showsWhere = _showsWhere;
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final pageWidth = math.min(
          constraints.maxWidth,
          TransactionChartArea.maxWidth,
        );
        final pageHeight = _heightForCard(_index, pageWidth);

        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showsWhere)
              SizedBox(
                height: BreakdownPager.controlHeight,
                child: BreakdownControls(
                  direction: _direction,
                  view: _view,
                  onDirectionChanged: _selectDirection,
                  onViewChanged: _selectView,
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Wrap(
                  key: const ValueKey('graphs-dots'),
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: [
                    for (var i = 0; i < _whenLabels.length; i++)
                      ChoiceChip(
                        key: ValueKey('chart-dot-$i'),
                        label: Text(_whenLabels[i]),
                        selected: _inSection == i,
                        selectedColor: scheme.primary,
                        labelStyle: TextStyle(
                          color: _inSection == i
                              ? scheme.onPrimary
                              : scheme.onSurface,
                        ),
                        showCheckmark: false,
                        onSelected: (_) => _goTo(_sectionStart + i),
                      ),
                  ],
                ),
              ),
            // THE CAROUSEL. Every card is laid out at its own measured height
            // inside a slot that is currently the active card's height; the
            // OverflowBox keeps the others from overflowing while they are off
            // screen or while the area animates between two heights.
            SizedBox(
              key: const ValueKey('graphs-page-box'),
              height: pageHeight,
              child: PageView.builder(
                controller: _controller,
                itemCount: TransactionChartArea.cardCount,
                onPageChanged: _onPageChanged,
                itemBuilder: (context, index) {
                  final height = _heightForCard(index, pageWidth);
                  return Padding(
                    // The heatmap card centres itself; the rest leave the
                    // usual 8dp gutter so the page edge does not touch a plot.
                    padding: index == 6
                        ? EdgeInsets.zero
                        : const EdgeInsets.only(right: AppSpacing.xs),
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: OverflowBox(
                          alignment: Alignment.topLeft,
                          minHeight: height,
                          maxHeight: height,
                          child: SizedBox(
                            height: height,
                            child: _GraphPageShift(
                              controller: _controller,
                              index: index,
                              child: KeyedSubtree(
                                key: ValueKey('graph-card-$index'),
                                child: _card(index),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (showsWhere) ...[
              const SizedBox(height: AppSpacing.xs),
              PageIndicatorRow(
                key: const ValueKey('graphs-dots'),
                keyPrefix: 'chart',
                count: TransactionChartArea.whereCards,
                index: _inSection,
                labels: const [],
                showCount: false,
                designFinal: true,
                onSelect: (dot) => _goTo(dot),
              ),
            ],
          ],
        );

        return Center(
          child: ConstrainedBox(
            key: const ValueKey('transaction-chart-area'),
            constraints: const BoxConstraints(
              maxWidth: TransactionChartArea.maxWidth,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: double.infinity,
                  height: TransactionChartArea.headerHeight,
                  child: Row(
                    children: [
                      for (final where in [true, false])
                        Expanded(
                          child: TutorialTarget(
                            name: where ? 'charts.tabWhere' : 'charts.tabWhen',
                            child: Semantics(
                              selected: where == showsWhere,
                              child: TextButton(
                                key: ValueKey(
                                  where
                                      ? 'transaction-chart-tab-where'
                                      : 'transaction-chart-tab-when',
                                ),
                                style: TextButton.styleFrom(
                                  // Both labels keep their width when switching tabs.
                                  textStyle: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                  backgroundColor: where == showsWhere
                                      ? scheme.primary.withValues(alpha: .11)
                                      : Colors.transparent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  foregroundColor: where == showsWhere
                                      ? scheme.onSurface
                                      : scheme.primary,
                                ),
                                onPressed: () => _selectSection(where),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    where ? 'Where it went' : 'When it changed',
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _resizable(enabled: AppMotion.enabled(context), child: content),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The page's own fade and 12dp shift as the carousel moves between cards.
///
/// A [PageView] already slides a page across, so this is the reading settling
/// into place rather than a second slide. Reduced motion leaves the page
/// exactly where the viewport puts it.
class _GraphPageShift extends StatelessWidget {
  const _GraphPageShift({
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
