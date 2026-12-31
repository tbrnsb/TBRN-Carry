import 'package:daily_companion/utils/civil_calendar.dart';

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';

/// One day's totals, as the charts consume them.
class DayTotal {
  const DayTotal({
    required this.date,
    required this.income,
    required this.expenses,
  });

  final DateTime date;
  final double income;
  final double expenses;

  double get net => income - expenses;
}

/// Money in and money out per day, as grouped thin bars.
class DailyTotalsChart extends StatelessWidget {
  const DailyTotalsChart({
    super.key,
    required this.days,
    required this.currencySymbol,
    this.highlightedDate,
  });

  final List<DayTotal> days;
  final String currencySymbol;

  /// The day the user has filtered to, if any. Marked in the chart so the graph
  /// and the day filter cannot disagree about what is being looked at.
  final DateTime? highlightedDate;

  /// The page's intrinsic height at [textScale].
  static double heightFor(double textScale) => 230 * textScale.clamp(1.0, 1.6);

  bool isHighlighted(DateTime date) {
    final target = highlightedDate;
    if (target == null) return false;
    return date.year == target.year &&
        date.month == target.month &&
        date.day == target.day;
  }

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();

    final roles = DesignRoles.of(context);

    final peak = days.fold<double>(
      0,
      (m, d) => [m, d.income, d.expenses].reduce((a, b) => a > b ? a : b),
    );
    final maxY = peak <= 0 ? 1.0 : peak * 1.15;
    final range = _rangeLabel(days);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.max,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'In and out, by day',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _titleStyle(roles),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    range,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _subStyle(roles),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            // The legend occupies its half of the heading and is pinned to
            // the card's right content edge. It used to be a Flexible that
            // asked only for its intrinsic width, so it floated mid-right; a
            // trailing peak amount now ends exactly on the content edge the
            // chart below ends on.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: _Legend(
                    roles: roles,
                    items: [(roles.sub, 'In'), (roles.data, 'Out')],
                    trailing: peak > 0
                        ? _shortMoney(peak, currencySymbol)
                        : null,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _GrowIn(
            key: const ValueKey('daily-chart-grow'),
            duration: Duration(
              milliseconds: 360 + 15 * math.max(0, days.length - 1),
            ),
            child: (progress) => LayoutBuilder(
              builder: (context, box) {
                final slot = box.maxWidth / days.length;
                final stride =
                    (MediaQuery.textScalerOf(context).scale(28) / slot)
                        .ceil()
                        .clamp(1, days.length);
                final rodWidth = (slot * .30).clamp(1.0, 6.0);
                return RepaintBoundary(
                  child: BarChart(
                    BarChartData(
                      alignment: BarChartAlignment.spaceAround,
                      minY: 0,
                      maxY: maxY,
                      barTouchData: BarTouchData(enabled: false),
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      extraLinesData: ExtraLinesData(
                        horizontalLines: [
                          if (peak > 0)
                            HorizontalLine(
                              y: peak,
                              color: roles.line,
                              strokeWidth: 1,
                              dashArray: const [3, 5],
                              label: HorizontalLineLabel(
                                show: false,
                                alignment: Alignment.topRight,
                                padding: const EdgeInsets.only(bottom: 2),
                                style: _axisStyle(roles),
                                labelResolver: (_) =>
                                    _shortMoney(peak, currencySymbol),
                              ),
                            ),
                        ],
                      ),
                      titlesData: FlTitlesData(
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 22,
                            getTitlesWidget: (value, meta) {
                              final index = value.toInt();
                              if (index < 0 ||
                                  index >= days.length ||
                                  (index % stride != 0 &&
                                      index != days.length - 1) ||
                                  (index != days.length - 1 &&
                                      days.length - 1 - index < stride)) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${CivilCalendar.display.parts(days[index].date).day}',
                                  style: _axisStyle(roles),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (var i = 0; i < days.length; i++)
                          BarChartGroupData(
                            x: i,
                            barsSpace: math.min(_groupBarGap, slot * .15),
                            barRods: [
                              if (days[i].income > 0)
                                _rod(
                                  days[i].income,
                                  roles.sub,
                                  scale: _barProgress(progress, i, days.length),
                                  width: rodWidth,
                                  highlighted: isHighlighted(days[i].date),
                                ),
                              if (days[i].expenses > 0)
                                _rod(
                                  days[i].expenses,
                                  roles.data,
                                  scale: _barProgress(progress, i, days.length),
                                  width: rodWidth,
                                  highlighted: isHighlighted(days[i].date),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// Cumulative income minus expenses in the selected month.
class CumulativeBalanceChart extends StatelessWidget {
  const CumulativeBalanceChart({
    super.key,
    required this.days,
    required this.currencySymbol,
  });

  final List<DayTotal> days;
  final String currencySymbol;

  /// The page's intrinsic height at [textScale].
  static double heightFor(double textScale) => 214 * textScale.clamp(1.0, 1.6);

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();

    final roles = DesignRoles.of(context);

    // The chart shows net movement during this period. Begin before the first
    // entry so a payday on day one is counted in both the graph and its label.
    final running = <double>[0];
    var total = 0.0;
    for (final day in days) {
      total += day.net;
      running.add(total);
    }

    final lowest = running.reduce((a, b) => a < b ? a : b);
    final highest = running.reduce((a, b) => a > b ? a : b);
    final span = highest - lowest;
    final padding = span == 0 ? 1.0 : span * 0.2;
    final minY = lowest - padding;
    final maxY = highest + padding;

    final changed = running.last;
    final direction = changed > 0 ? 'Up' : 'Down';
    final range = _rangeLabel(days);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.max,
      children: [
        Text(
          'Net change this month',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _titleStyle(roles),
        ),
        const SizedBox(height: 2),
        Text(
          changed.abs() < .005
              ? 'No net change · $range'
              : '$direction ${_shortMoney(changed.abs(), currencySymbol)} · $range',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: _subStyle(roles),
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _GrowIn(
            key: const ValueKey('balance-chart-grow'),
            duration: const Duration(milliseconds: 360),
            child: (progress) => RepaintBoundary(
              child: ClipRect(
                clipper: _LeftToRightClipper(
                  Curves.easeOutCubic.transform(progress),
                ),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 9),
                  child: LineChart(
                    LineChartData(
                      minY: minY,
                      maxY: maxY,
                      minX: 0,
                      maxX: days.length.toDouble(),
                      lineTouchData: const LineTouchData(enabled: false),
                      gridData: const FlGridData(show: false),
                      borderData: FlBorderData(show: false),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        leftTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 20,
                            interval: 1,
                            getTitlesWidget: (value, meta) {
                              final index = value.round();
                              if (index != 0 && index != days.length) {
                                return const SizedBox.shrink();
                              }
                              final isFirst = index == 0;
                              return SideTitleWidget(
                                axisSide: meta.axisSide,
                                space: 4,
                                fitInside: SideTitleFitInsideData.fromTitleMeta(
                                  meta,
                                  enabled: true,
                                ),
                                child: Text(
                                  isFirst
                                      ? 'Start'
                                      : '${CivilCalendar.display.parts(days.last.date).day}/${CivilCalendar.display.parts(days.last.date).month}',
                                  textAlign: isFirst
                                      ? TextAlign.left
                                      : TextAlign.right,
                                  style: _axisStyle(roles),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      extraLinesData: ExtraLinesData(
                        horizontalLines: [
                          HorizontalLine(
                            y: running.first,
                            label: HorizontalLineLabel(
                              show: true,
                              alignment: Alignment.topLeft,
                              padding: const EdgeInsets.only(
                                left: 4,
                                bottom: 2,
                              ),
                              style: _axisStyle(roles),
                              labelResolver: (_) => '0',
                            ),
                            color: roles.line,
                            strokeWidth: 1,
                            dashArray: const [3, 5],
                          ),
                        ],
                      ),
                      lineBarsData: [
                        LineChartBarData(
                          spots: [
                            for (var i = 0; i < running.length; i++)
                              FlSpot(i.toDouble(), running[i]),
                          ],
                          isCurved: running.length > 2,
                          curveSmoothness: 0.18,
                          preventCurveOverShooting: true,
                          barWidth: 2.5,
                          color: roles.data,
                          dotData: FlDotData(
                            show: true,
                            checkToShowDot: (spot, barData) {
                              return spot.x == barData.spots.last.x;
                            },
                            getDotPainter: (spot, percent, bar, index) =>
                                FlDotCirclePainter(
                                  radius: 5,
                                  color: roles.data,
                                  strokeWidth: 3,
                                  strokeColor: roles.bg,
                                ),
                          ),
                          belowBarData: BarAreaData(
                            show: true,
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                roles.data.withValues(
                                  alpha:
                                      0.3 *
                                      Curves.easeOutCubic.transform(
                                        ((progress - 0.5) / 0.5).clamp(
                                          0.0,
                                          1.0,
                                        ),
                                      ),
                                ),
                                roles.data.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One ISO week of the month, as the weekly chart consumes it.
class WeekTotal {
  const WeekTotal({
    required this.weekStart,
    required this.income,
    required this.expenses,
    required this.dayCount,
  });

  final DateTime weekStart;
  final double income;
  final double expenses;

  /// How many of the month's days fall in this week.
  final int dayCount;

  double get net => income - expenses;
}

/// Spending grouped into weeks.
class WeeklyTotalsChart extends StatelessWidget {
  const WeeklyTotalsChart({
    super.key,
    required this.days,
    required this.currencySymbol,
  });

  final List<DayTotal> days;
  final String currencySymbol;

  /// The page's intrinsic height at [textScale].
  static double heightFor(double textScale) => 300 * textScale.clamp(1.0, 1.6);

  /// Splits [days] into weeks starting on Monday.
  static List<WeekTotal> groupByWeek(List<DayTotal> days) {
    final weeks = <DateTime, ({double income, double expenses, int days})>{};
    for (final day in days) {
      final monday = DateTime(
        day.date.year,
        day.date.month,
        day.date.day,
      ).subtract(Duration(days: day.date.weekday - 1));
      final existing = weeks[monday];
      weeks[monday] = (
        income: (existing?.income ?? 0) + day.income,
        expenses: (existing?.expenses ?? 0) + day.expenses,
        days: (existing?.days ?? 0) + 1,
      );
    }
    final keys = weeks.keys.toList()..sort();
    return [
      for (final key in keys)
        WeekTotal(
          weekStart: key,
          income: weeks[key]!.income,
          expenses: weeks[key]!.expenses,
          dayCount: weeks[key]!.days,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) return const SizedBox.shrink();

    final roles = DesignRoles.of(context);
    final weeks = groupByWeek(days);
    if (weeks.isEmpty) return const SizedBox.shrink();

    final peak = weeks.fold<double>(
      0,
      (m, w) => [m, w.income, w.expenses].reduce((a, b) => a > b ? a : b),
    );
    final maxY = peak <= 0 ? 1.0 : peak * 1.15;

    final heaviest = weeks.reduce((a, b) => b.expenses > a.expenses ? b : a);
    final quietest = weeks.reduce((a, b) => b.expenses < a.expenses ? b : a);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.max,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text('By week', style: _titleStyle(roles))),
            const SizedBox(width: 12),
            // The In/Out key is pinned to the same right content edge as the
            // trailing peak amount on the daily card.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: _Legend(
                    roles: roles,
                    items: [(roles.sub, 'In'), (roles.data, 'Out')],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Wrap(
          spacing: 12,
          runSpacing: 2,
          children: [
            Text(
              'Heaviest ${_shortMoney(heaviest.expenses, currencySymbol)}',
              style: _subStyle(roles),
            ),
            if (weeks.length > 1)
              Text(
                'Quietest ${_shortMoney(quietest.expenses, currencySymbol)}',
                style: _subStyle(roles),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Expanded(
          child: _GrowIn(
            key: const ValueKey('weekly-chart-grow'),
            duration: Duration(
              milliseconds: 360 + 15 * math.max(0, weeks.length - 1),
            ),
            child: (progress) => RepaintBoundary(
              child: BarChart(
                BarChartData(
                  alignment: BarChartAlignment.spaceAround,
                  minY: 0,
                  maxY: maxY,
                  barTouchData: BarTouchData(enabled: false),
                  gridData: const FlGridData(show: false),
                  borderData: FlBorderData(show: false),
                  extraLinesData: ExtraLinesData(
                    horizontalLines: [
                      if (peak > 0)
                        HorizontalLine(
                          y: peak,
                          color: roles.line,
                          strokeWidth: 1,
                          dashArray: const [3, 5],
                          label: HorizontalLineLabel(
                            show: true,
                            alignment: Alignment.topRight,
                            padding: const EdgeInsets.only(bottom: 2),
                            style: _axisStyle(roles),
                            labelResolver: (_) =>
                                _shortMoney(peak, currencySymbol),
                          ),
                        ),
                    ],
                  ),
                  titlesData: FlTitlesData(
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 || index >= weeks.length) {
                            return const SizedBox.shrink();
                          }
                          final start = weeks[index].weekStart;
                          return Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              '${CivilCalendar.display.parts(start).day}/${CivilCalendar.display.parts(start).month}',
                              style: _axisStyle(roles),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < weeks.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: _groupBarGap,
                        barRods: [
                          if (weeks[i].income > 0)
                            _rod(
                              weeks[i].income,
                              roles.sub,
                              scale: _barProgress(progress, i, weeks.length),
                            ),
                          if (weeks[i].expenses > 0)
                            _rod(
                              weeks[i].expenses,
                              roles.data,
                              scale: _barProgress(progress, i, weeks.length),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The clear space between the two rods of one bar group, in logical pixels.
const double _groupBarGap = 5;

/// How far a bar has grown at [progress], staggered by [index].
double _barProgress(double progress, int index, int count) {
  if (progress >= 1) return 1;
  final total = 360 + 15 * math.max(0, count - 1);
  final start = (index * 15) / total;
  final length = 360 / total;
  final t = ((progress - start) / length).clamp(0.0, 1.0);
  return Curves.easeOutCubic.transform(t);
}

BarChartRodData _rod(
  double value,
  Color color, {
  double scale = 1,
  double width = 6,
  bool highlighted = false,
}) {
  return BarChartRodData(
    toY: value * scale,
    width: highlighted ? width * 1.3 : width,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
    color: color,
    rodStackItems: const [],
  );
}

/// Drives every bar's grow-in from one implicit controller.
class _GrowIn extends StatelessWidget {
  const _GrowIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 470),
  });

  final Widget Function(double progress) child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    if (!AppMotion.enabled(context)) return child(1);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: Curves.linear,
      builder: (context, value, _) => child(value),
    );
  }
}

/// Hides the chart to the right of [fraction] of its width.
class _LeftToRightClipper extends CustomClipper<Rect> {
  _LeftToRightClipper(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftToRightClipper oldClipper) =>
      oldClipper.fraction != fraction;
}

/// A 16/600 chart title.
TextStyle _titleStyle(DesignRoles roles) => TextStyle(
  fontFamily: 'Bricolage',
  fontSize: 16,
  fontWeight: FontWeight.w600,
  fontVariations: const [FontVariation('wght', 600)],
  color: roles.text,
  leadingDistribution: TextLeadingDistribution.even,
);

/// A 13/500 chart caption.
TextStyle _subStyle(DesignRoles roles) => TextStyle(
  fontFamily: 'Bricolage',
  fontSize: 13,
  fontWeight: FontWeight.w500,
  fontVariations: const [FontVariation('wght', 500)],
  color: roles.sub,
  leadingDistribution: TextLeadingDistribution.even,
);

TextStyle _axisStyle(DesignRoles roles) => TextStyle(
  fontFamily: 'Bricolage',
  fontSize: 11,
  fontWeight: FontWeight.w500,
  fontVariations: const [FontVariation('wght', 500)],
  color: roles.sub,
  fontFeatures: const [FontFeature.enable('tnum')],
  leadingDistribution: TextLeadingDistribution.even,
);

/// The In/Out key, top right of a chart heading.
class _Legend extends StatelessWidget {
  const _Legend({required this.roles, required this.items, this.trailing});

  final DesignRoles roles;
  final List<(Color, String)> items;

  /// A compact value printed after the keys, e.g. the max gridline's amount.
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 14),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: items[i].$1,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(items[i].$2, style: _subStyle(roles)),
        ],
        if (trailing != null) ...[
          const SizedBox(width: 14),
          Text(
            trailing!,
            key: const ValueKey('daily-chart-max-label'),
            style: _subStyle(roles),
          ),
        ],
      ],
    );
  }
}

/// "Nov 2 to 19" for a month's recorded days.
String _rangeLabel(List<DayTotal> days) {
  if (days.isEmpty) return '';
  final first = days.first.date;
  final last = days.last.date;
  if (DateUtils.isSameDay(first, last)) {
    return CivilCalendar.display == CivilCalendar.bs
        ? CivilCalendar.bs.format(first, year: false)
        : DateFormat.MMMd().format(first);
  }
  if (CivilCalendar.display == CivilCalendar.bs) {
    return '${CivilCalendar.bs.format(first, year: false)} to ${CivilCalendar.bs.format(last, year: false)}';
  }
  return '${DateFormat.MMM().format(first)} ${first.day} to ${last.day}';
}

/// "Rs. 3,210" — the compact money on a chart axis.
String _shortMoney(double value, String symbol) {
  final rounded = value.round();
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return '${rounded < 0 ? '-' : ''}$symbol${buffer.toString()}';
}
