import 'package:daily_companion/utils/civil_calendar.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart' show DayTotal;

/// The "When it changed" heatmap: a flat calendar drawn straight on the page.
///
/// The approved design dropped the card fill and border. What is left is a
/// weekday row, six square week-rows and a footer; the page's own ground is the
/// card. Cells are square at every width, always six rows so the shape never
/// changes with the month, and neighbouring-month days are dashed outlines
/// instead of disappearing.
///
/// Colours come from [DesignRoles]. L0 is the recessed surface; L1..L4 blend
/// the chart blue over the surface at 22/45/72/100%, assigned by the quartiles
/// of the month's non-zero daily expenses. The level colours never move; the
/// day number's ink is chosen per level for at least 4.5:1 contrast.
class HeatmapCard extends StatefulWidget {
  const HeatmapCard({
    super.key,
    required this.days,
    this.currencySymbol = AppFormat.rupeeSymbol,
    this.selectedDay,
    this.onSelectDay,
  });

  /// The month's daily totals. Missing days are drawn as zero.
  final List<DayTotal> days;

  final String currencySymbol;

  /// The day the ledger filter is on, ringed on the grid.
  final DateTime? selectedDay;

  /// Called with the tapped day, or null when the selected day is tapped again.
  final ValueChanged<DateTime?>? onSelectDay;

  /// The card's widest measure. Wider surfaces centre it rather than stretch it.
  static const double maxWidth = 412;

  static const int rows = 6;
  static const int columns = 7;
  static const int cellCount = rows * columns;

  static const double _gap = 8;
  static const double gridGap = 5;
  static const double cellRadius = 12;

  static const double weekdaySize = 11;
  static const double daySize = 12;
  static const double monthSize = 18;
  static const double subSize = 13;
  static const double legendSize = 11;
  static const double legendSwatch = 12;
  static const double titleSize = 16;
  static const double titleGap = 12;
  static const double _lineHeight = 1.2;

  /// The heatmap's height for [width] at [textScaler].
  ///
  /// Width-derived: the cells are squares and always six rows, so the grid is
  /// the dominant term and grows with the measure. Text-derived: the weekday
  /// band and footer add their scaled line boxes, and a footer that cannot fit
  /// its month and legend on one line reserves a second line. The pager reads
  /// this number so each page can be its own intrinsic height.
  static double heightFor(double width, TextScaler textScaler) {
    final cardWidth = width.isFinite
        ? math.min(width, HeatmapCard.maxWidth)
        : HeatmapCard.maxWidth;
    final cell = _cellSize(cardWidth);
    final gridHeight = cell * rows + gridGap * (rows - 1);
    final titleHeight = textScaler.scale(titleSize) * _lineHeight + titleGap;
    final weekdayHeight = textScaler.scale(weekdaySize) * _lineHeight;
    final monthHeight = textScaler.scale(monthSize) * _lineHeight;
    final subHeight = textScaler.scale(subSize) * _lineHeight;
    final legendHeight = math.max(
      legendSwatch,
      textScaler.scale(legendSize) * _lineHeight,
    );
    final leftHeight = monthHeight + 2 + subHeight;
    final footerHeight = _footerStacked(cardWidth, textScaler)
        ? leftHeight + 4 + legendHeight
        : math.max(leftHeight, legendHeight);
    // 2dp of cushion: Flutter rounds a text line's box up to a whole pixel,
    // and a half-pixel per line is enough to clip the card's last row.
    return titleHeight +
        weekdayHeight +
        _gap +
        gridHeight +
        _gap +
        footerHeight +
        2;
  }

  /// The square cell for a card [width].
  static double _cellSize(double cardWidth) {
    return (cardWidth - gridGap * (columns - 1)) / columns;
  }

  /// The footer goes to two lines when the longest month plus the legend no
  /// longer fit beside each other. September is the longest name, so the
  /// measurement is stable across months and [heightFor] cannot under-reserve.
  static bool _footerStacked(double cardWidth, TextScaler textScaler) {
    final available = cardWidth - 8;
    final monthWidth = math.max(
      _measure('September', _monthStyle('Bricolage'), textScaler),
      _measure('September', _monthStyle('Doto'), textScaler),
    );
    final leftWidth = math.max(
      monthWidth,
      _measure('Heaviest day Rs. 1,000,000.00', _subStyle(), textScaler),
    );
    final legendWidth = _legendWidth(textScaler);
    return leftWidth + 8 + legendWidth > available;
  }

  static double _legendWidth(TextScaler textScaler) {
    final less = _measure('Less', _legendStyle(), textScaler);
    final more = _measure('More', _legendStyle(), textScaler);
    return less + more + legendSwatch * 5 + gridGap * 6;
  }

  /// The spending level for [value], from the month's non-zero [nonZero] values.
  ///
  /// 0 is the empty level. Non-zero values are bucketed at the 25/50/75th
  /// percentiles of the month, and the month's maximum is pinned to level 4 so
  /// a month with one busy day still shows the top of the ramp.
  @visibleForTesting
  static int levelFor(double value, List<double> nonZero) {
    if (value <= 0 || nonZero.isEmpty) return 0;
    final sorted = [...nonZero]..sort();
    if (sorted.length == 1 || value >= sorted.last) return 4;
    final q1 = _percentile(sorted, 0.25);
    final q2 = _percentile(sorted, 0.50);
    final q3 = _percentile(sorted, 0.75);
    if (value > q3) return 4;
    if (value > q2) return 3;
    if (value > q1) return 2;
    return 1;
  }

  static double _percentile(List<double> sorted, double p) {
    if (sorted.length == 1) return sorted.first;
    final position = (sorted.length - 1) * p;
    final lower = position.floor();
    final upper = position.ceil();
    if (lower == upper) return sorted[lower];
    final fraction = position - lower;
    return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction;
  }

  /// The level's fill: L0 is the recessed surface; L1..L4 are the role set's
  /// own heat ramp (data blended over surface at 22/45/72/100%).
  static Color levelColor(DesignRoles roles, int level) {
    return switch (level) {
      <= 0 => roles.heat0,
      1 => roles.heat1,
      2 => roles.heat2,
      3 => roles.heat3,
      _ => roles.heat4,
    };
  }

  /// The ink for a level, at 4.5:1 or better against [background].
  ///
  /// The role set's own inks are tried first: text, then onPrimary, then bg.
  /// One combination is genuinely impossible — Catppuccin light's full chart
  /// blue is brighter than either of its inks and darker than its page — so a
  /// black/white emergency is used there. The LEVEL colour is never changed.
  static Color numberColorFor(DesignRoles roles, Color background) {
    final candidates = [roles.text, roles.onPrimary, roles.bg];
    var best = candidates.first;
    var bestRatio = 0.0;
    for (final candidate in candidates) {
      final ratio = contrastRatio(candidate, background);
      if (ratio > bestRatio) {
        best = candidate;
        bestRatio = ratio;
      }
    }
    if (bestRatio >= 4.5) return best;
    return contrastRatio(DesignRoles.pureBlack, background) >=
            contrastRatio(DesignRoles.pureWhite, background)
        ? DesignRoles.pureBlack
        : DesignRoles.pureWhite;
  }

  /// WCAG contrast ratio, for the number-colour test.
  static double contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final lighter = math.max(la, lb);
    final darker = math.min(la, lb);
    return (lighter + 0.05) / (darker + 0.05);
  }

  static double _measure(String text, TextStyle style, TextScaler textScaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    return painter.width;
  }

  static TextStyle _titleStyle() => const TextStyle(
    fontFamily: 'Bricolage',
    fontSize: titleSize,
    fontWeight: FontWeight.w600,
    fontVariations: [FontVariation('wght', 600)],
    height: _lineHeight,
    leadingDistribution: TextLeadingDistribution.even,
  );

  static TextStyle _monthStyle(String family) => TextStyle(
    fontFamily: family,
    fontSize: monthSize,
    fontWeight: FontWeight.w600,
    fontVariations: const [FontVariation('wght', 600)],
    height: _lineHeight,
    leadingDistribution: TextLeadingDistribution.even,
  );

  static TextStyle _subStyle() => const TextStyle(
    fontFamily: 'Bricolage',
    fontSize: subSize,
    fontWeight: FontWeight.w500,
    fontVariations: [FontVariation('wght', 500)],
    height: _lineHeight,
    leadingDistribution: TextLeadingDistribution.even,
  );

  static TextStyle _legendStyle() => const TextStyle(
    fontFamily: 'Bricolage',
    fontSize: legendSize,
    fontWeight: FontWeight.w500,
    fontVariations: [FontVariation('wght', 500)],
    height: _lineHeight,
    leadingDistribution: TextLeadingDistribution.even,
  );

  @override
  State<HeatmapCard> createState() => _HeatmapCardState();
}

class _HeatmapCardState extends State<HeatmapCard>
    with SingleTickerProviderStateMixin {
  /// ONE controller for the whole grid: each cell fades on its own diagonal
  /// interval of the same run, so forty-two cells do not need forty-two
  /// tickers.
  late final AnimationController _draw = AnimationController(vsync: this);

  bool _started = false;

  static const Duration _cellFade = Duration(milliseconds: 240);
  static const Duration _cellStagger = Duration(milliseconds: 8);

  Duration get _drawDuration =>
      _cellFade + _cellStagger * (HeatmapCard.cellCount - 1);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (!AppMotion.enabled(context)) {
      _draw.value = 1;
    } else {
      _draw.duration = _drawDuration;
      _draw.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(HeatmapCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changedMonth =
        oldWidget.days.isEmpty ||
        widget.days.isEmpty ||
        oldWidget.days.first.date.year != widget.days.first.date.year ||
        oldWidget.days.first.date.month != widget.days.first.date.month;
    if (changedMonth && AppMotion.enabled(context)) {
      _draw.duration = _drawDuration;
      _draw.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  /// The opacity of a cell during the diagonal draw-in.
  double _cellOpacity(int index) {
    if (!AppMotion.enabled(context) || _draw.value >= 1) return 1;
    final row = index ~/ HeatmapCard.columns;
    final column = index % HeatmapCard.columns;
    // Diagonal order: each step down-right starts 8ms after the one before.
    final order = row + column;
    final total = _drawDuration.inMilliseconds;
    final start = (order * _cellStagger.inMilliseconds) / total;
    final length = _cellFade.inMilliseconds / total;
    final t = ((_draw.value - start) / length).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.days.isEmpty) return const SizedBox.shrink();

    final roles = DesignRoles.of(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final tokens = AppTokens.of(context);

    final calendar = CivilCalendar.display;
    final anchor = widget.days.first.date;
    final (:year, :month, day: _) = calendar.parts(anchor);
    final daysInMonth = calendar.length(year, month);
    final firstWeekday = calendar.date(year, month).weekday - 1;
    final previousMonthDays = calendar.parts(calendar.date(year, month, 0)).day;

    final spendByDay = <int, double>{
      for (final day in widget.days) calendar.parts(day.date).day: day.expenses,
    };
    final nonZero = [
      for (var day = 1; day <= daysInMonth; day++)
        if ((spendByDay[day] ?? 0) > 0) spendByDay[day]!,
    ];
    final heaviest = nonZero.isEmpty
        ? 0.0
        : nonZero.reduce((a, b) => a > b ? a : b);

    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : HeatmapCard.maxWidth;
        final cardWidth = math.min(available, HeatmapCard.maxWidth);
        final cell = HeatmapCard._cellSize(cardWidth);
        final cardHeight = HeatmapCard.heightFor(cardWidth, textScaler);
        final family = tokens.displayFamily;
        final stackedFooter = HeatmapCard._footerStacked(cardWidth, textScaler);

        return RepaintBoundary(
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              key: const ValueKey('heatmap-card'),
              width: cardWidth,
              height: cardHeight,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Spending by day',
                    key: const ValueKey('heatmap-title'),
                    maxLines: 1,
                    softWrap: false,
                    style: HeatmapCard._titleStyle().copyWith(
                      color: roles.text,
                    ),
                  ),
                  const SizedBox(height: HeatmapCard.titleGap),
                  SizedBox(
                    height:
                        textScaler.scale(HeatmapCard.weekdaySize) *
                        HeatmapCard._lineHeight,
                    child: _weekdayRow(roles, cell),
                  ),
                  const SizedBox(height: HeatmapCard._gap),
                  // ONE controller drives every cell's fade. The builder rebuilds
                  // the grid each tick without a setState, so no build is scheduled
                  // from a listener.
                  AnimatedBuilder(
                    animation: _draw,
                    builder: (context, _) => Column(
                      key: const ValueKey('heatmap-grid'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var row = 0; row < HeatmapCard.rows; row++) ...[
                          if (row > 0)
                            const SizedBox(height: HeatmapCard.gridGap),
                          Row(
                            children: [
                              for (
                                var column = 0;
                                column < HeatmapCard.columns;
                                column++
                              ) ...[
                                if (column > 0)
                                  const SizedBox(width: HeatmapCard.gridGap),
                                _cellAt(
                                  roles: roles,
                                  textScaler: textScaler,
                                  cell: cell,
                                  row: row,
                                  column: column,
                                  year: year,
                                  month: month,
                                  daysInMonth: daysInMonth,
                                  firstWeekday: firstWeekday,
                                  previousMonthDays: previousMonthDays,
                                  spendByDay: spendByDay,
                                  nonZero: nonZero,
                                ),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: HeatmapCard._gap),
                  _footer(
                    roles: roles,
                    family: family,
                    textScaler: textScaler,
                    stacked: stackedFooter,
                    monthName: CivilCalendar.display.range(
                      calendar.date(year, month),
                      year: false,
                    ),
                    heaviest: heaviest,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _weekdayRow(DesignRoles roles, double cell) {
    const initials = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Row(
      children: [
        for (var column = 0; column < HeatmapCard.columns; column++) ...[
          if (column > 0) const SizedBox(width: HeatmapCard.gridGap),
          SizedBox(
            width: cell,
            child: Text(
              initials[column],
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Bricolage',
                fontSize: HeatmapCard.weekdaySize,
                fontWeight: FontWeight.w500,
                fontVariations: const [FontVariation('wght', 500)],
                height: HeatmapCard._lineHeight,
                color: roles.sub,
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _cellAt({
    required DesignRoles roles,
    required TextScaler textScaler,
    required double cell,
    required int row,
    required int column,
    required int year,
    required int month,
    required int daysInMonth,
    required int firstWeekday,
    required int previousMonthDays,
    required Map<int, double> spendByDay,
    required List<double> nonZero,
  }) {
    final index = row * HeatmapCard.columns + column;
    final dayNumber = index - firstWeekday + 1;

    if (dayNumber < 1) {
      final previousDay = previousMonthDays + dayNumber;
      return KeyedSubtree(
        key: ValueKey('heatmap-cell-$row-$column'),
        child: _neighbourCell(
          key: ValueKey('heatmap-neighbour-$row-$column'),
          roles: roles,
          cell: cell,
          label:
              '${CivilCalendar.display.parts(CivilCalendar.display.date(year, month - 1, previousDay)).day}',
        ),
      );
    }
    if (dayNumber > daysInMonth) {
      final nextDay = dayNumber - daysInMonth;
      return KeyedSubtree(
        key: ValueKey('heatmap-cell-$row-$column'),
        child: _neighbourCell(
          key: ValueKey('heatmap-neighbour-$row-$column'),
          roles: roles,
          cell: cell,
          label:
              '${CivilCalendar.display.parts(CivilCalendar.display.date(year, month + 1, nextDay)).day}',
        ),
      );
    }

    final amount = spendByDay[dayNumber] ?? 0;
    final level = HeatmapCard.levelFor(amount, nonZero);
    final fill = HeatmapCard.levelColor(roles, level);
    final ink = HeatmapCard.numberColorFor(roles, fill);
    final date = CivilCalendar.display.date(year, month, dayNumber);
    final selected = DateUtils.isSameDay(date, widget.selectedDay);

    final content = SizedBox.square(
      dimension: cell,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (selected)
            Positioned(
              left: -4,
              top: -4,
              right: -4,
              bottom: -4,
              child: IgnorePointer(
                child: TweenAnimationBuilder<double>(
                  key: ValueKey('heatmap-selected-$dayNumber'),
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: AppMotion.enabled(context)
                      ? const Duration(milliseconds: 160)
                      : Duration.zero,
                  curve: Curves.easeOutCubic,
                  builder: (context, t, _) => Opacity(
                    opacity: t,
                    child: Transform.scale(
                      scale: 0.9 + 0.1 * t,
                      child: Container(
                        decoration: BoxDecoration(
                          color: roles.bg,
                          borderRadius: BorderRadius.circular(
                            HeatmapCard.cellRadius + 4,
                          ),
                          border: Border.all(color: roles.text, width: 2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fill,
                borderRadius: BorderRadius.circular(HeatmapCard.cellRadius),
              ),
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${CivilCalendar.display.parts(date).day}',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: 'Bricolage',
                      fontSize: HeatmapCard.daySize,
                      fontWeight: FontWeight.w500,
                      fontVariations: const [FontVariation('wght', 500)],
                      height: 1.0,
                      color: ink,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    // A colour ramp alone cannot say what a cell means. Each square carries
    // ONE semantics node: the date, the spend, and the selected state. The
    // day number is visual only, so a screen reader never hears "18" on its
    // own after the full sentence.
    final monthDay = displayDay(date, DateFormat.MMMMd(), year: false);
    final spend = amount > 0
        ? '${AppFormat.money(amount, symbol: widget.currencySymbol)} spent'
        : 'no spend';
    final canSelect = widget.onSelectDay != null;
    void select() => widget.onSelectDay!(selected ? null : date);

    return KeyedSubtree(
      key: ValueKey('heatmap-cell-$row-$column'),
      child: Opacity(
        opacity: _cellOpacity(index),
        child: Semantics(
          key: ValueKey('heatmap-day-$dayNumber'),
          container: true,
          button: canSelect,
          selected: selected,
          label: '$monthDay, $spend',
          excludeSemantics: true,
          onTap: canSelect ? select : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: canSelect ? select : null,
            child: content,
          ),
        ),
      ),
    );
  }

  Widget _neighbourCell({
    required Key key,
    required DesignRoles roles,
    required double cell,
    required String label,
  }) {
    // Neighbouring-month days are orientation, not data: they stay visible
    // and are excluded from the semantics tree so the month's own days are
    // the only thing a screen reader walks through.
    return ExcludeSemantics(
      child: SizedBox.square(
        key: key,
        dimension: cell,
        child: CustomPaint(
          painter: _DashedRoundedRect(
            color: roles.line,
            radius: HeatmapCard.cellRadius,
          ),
          child: Center(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: 'Bricolage',
                fontSize: HeatmapCard.daySize,
                fontWeight: FontWeight.w500,
                fontVariations: const [FontVariation('wght', 500)],
                height: 1.0,
                color: roles.sub.withValues(alpha: 0.5),
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _footer({
    required DesignRoles roles,
    required String family,
    required TextScaler textScaler,
    required bool stacked,
    required String monthName,
    required double heaviest,
  }) {
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          monthName,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            fontFamily: family,
            fontSize: HeatmapCard.monthSize,
            fontWeight: FontWeight.w600,
            fontVariations: const [FontVariation('wght', 600)],
            height: HeatmapCard._lineHeight,
            color: roles.text,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Heaviest day ${AppFormat.money(heaviest, symbol: widget.currencySymbol)}',
          key: const ValueKey('heatmap-heaviest'),
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: HeatmapCard._subStyle().copyWith(color: roles.sub),
        ),
      ],
    );
    final legend = _legend(roles);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [left, const SizedBox(height: 4), legend],
            )
          : Row(
              children: [
                Expanded(child: left),
                const SizedBox(width: 8),
                legend,
              ],
            ),
    );
  }

  Widget _legend(DesignRoles roles) {
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Less',
          style: HeatmapCard._legendStyle().copyWith(color: roles.sub),
        ),
        for (var level = 0; level <= 4; level++) ...[
          const SizedBox(width: HeatmapCard.gridGap),
          Container(
            width: HeatmapCard.legendSwatch,
            height: HeatmapCard.legendSwatch,
            decoration: BoxDecoration(
              color: HeatmapCard.levelColor(roles, level),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
        const SizedBox(width: HeatmapCard.gridGap),
        Text(
          'More',
          style: HeatmapCard._legendStyle().copyWith(color: roles.sub),
        ),
      ],
    );

    // The swatches are a colour ramp; a screen reader gets the same fact in
    // words instead of five unlabelled boxes. Nothing visual changes, so the
    // crowded 320dp footer keeps its one line.
    return Semantics(
      container: true,
      label: 'Spending intensity: five shades, from less to more',
      child: ExcludeSemantics(child: row),
    );
  }
}

/// A 1px dashed rounded rectangle for the neighbouring-month cells.
class _DashedRoundedRect extends CustomPainter {
  const _DashedRoundedRect({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final rect = (Offset.zero & size).deflate(0.5);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + 4, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += 7;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedRoundedRect oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}
