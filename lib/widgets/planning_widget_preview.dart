import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/index.dart';
import '../models/commute.dart';
import '../services/commute_analysis.dart';
import '../theme/design_roles.dart';
import '../theme/widget_theme.dart';
import '../utils/civil_calendar.dart';
import '../utils/format.dart';
import 'widget_preview.dart';
import 'widget_preview_charts.dart';

/// The planning cards use the same footprint rules as their launcher views.
class PlanningWidgetPreview extends StatelessWidget {
  const PlanningWidgetPreview.budget({
    super.key,
    required this.plan,
    required this.size,
    this.cell = 80,
    this.radius = 18,
    this.hidden = false,
    this.now,
  }) : prediction = null,
       route = null,
       _budget = true;

  const PlanningWidgetPreview.commute({
    super.key,
    required this.route,
    this.prediction,
    required this.size,
    this.cell = 80,
    this.radius = 18,
    this.hidden = false,
  }) : plan = null,
       now = null,
       _budget = false;

  final Map<String, Object>? plan;
  final CommuteRoute? route;
  final CommutePrediction? prediction;
  final WidgetMiniatureSize size;
  final double cell;
  final double radius;
  final bool hidden;
  final DateTime? now;
  final bool _budget;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size.columns * cell,
      height: size.rows * cell,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final card = _PlanningCard(this, context, bounds.biggest);
          return DecoratedBox(
            decoration: BoxDecoration(
              color: card.roles.surface,
              borderRadius: BorderRadius.circular(
                card.tiny ? math.min(14.0, radius) : radius,
              ),
            ),
            child: Padding(
              padding: EdgeInsets.all(card.pad),
              child: _budget ? card.budget() : card.commute(),
            ),
          );
        },
      ),
    );
  }
}

class _PlanningCard {
  _PlanningCard(this.preview, this.context, this.bounds);

  final PlanningWidgetPreview preview;
  final BuildContext context;
  final Size bounds;
  late final roles = DesignRoles.of(context);
  late final theme = Theme.of(context);
  late final colours = WidgetColours(roles, theme.colorScheme);
  late final scale = MediaQuery.textScalerOf(context).scale(12) / 12;

  bool get hidden => preview.hidden;
  int get c => preview.size.columns;
  int get r => preview.size.rows;
  bool get slim => c == 1;
  bool get short => r == 1;
  bool get wide => c >= 3;
  bool get tiny => slim && short;
  bool get boost => scale > 1.01;
  bool get high => scale > 1.31;
  double get pad => tiny
      ? 8
      : slim || short
      ? 10
      : 13;
  double get gap => short ? 5 : 8;
  double get ih => bounds.height - pad * 2;
  double get iw => bounds.width - pad * 2;
  double get fs =>
      ((tiny
                  ? 10
                  : slim
                  ? 11
                  : 12) *
              scale)
          .roundToDouble();
  double get head {
    final size =
        ((slim
                    ? 13
                    : bounds.width < 165
                    ? 15
                    : wide
                    ? 20
                    : 17) *
                scale)
            .roundToDouble();
    if (short) return math.min(size, (ih - (fs * 1.2).ceil() - 4) / 1.2);
    return boost ? math.min(size, wide ? 23 : 17) : size;
  }

  double get numberSize {
    final compact = bounds.width < 165;
    final base = slim
        ? 19
        : compact
        ? 23
        : wide
        ? 32
        : 26;
    final ratio = slim
        ? 3.6
        : compact
        ? 5.5
        : 6.4;
    final fit = math.min(base * scale, iw / ratio).roundToDouble();
    final accessible = boost
        ? math.min(
            fit,
            slim
                ? 19.0
                : compact
                ? 22.0
                : 30.0,
          )
        : fit;
    return short
        ? math.min(accessible, math.max(12.0, (ih - fs * 1.25 - 3) / 1.22))
        : accessible;
  }

  Widget text(
    String value, {
    bool strong = false,
    double? size,
    int lines = 1,
    Color? color,
    TextAlign? align,
  }) => Text(
    value,
    textScaler: TextScaler.noScaling,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    textAlign: align,
    style: theme.textTheme.bodySmall?.copyWith(
      fontSize: size ?? fs,
      height: 1.2,
      fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
      color: color ?? (strong ? roles.text : roles.sub),
    ),
  );

  Widget stack(
    List<Widget> children, {
    double spacing = 4,
    MainAxisAlignment main = MainAxisAlignment.start,
  }) => Column(
    mainAxisAlignment: main,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, child) in children.indexed) ...[
        if (index > 0) SizedBox(height: spacing),
        child,
      ],
    ],
  );

  Widget center(List<Widget> children, {double spacing = 8}) =>
      stack(children, spacing: spacing, main: MainAxisAlignment.center);

  Widget split(Widget left, Widget right) => Row(
    children: [
      Expanded(child: left),
      const SizedBox(width: 12),
      Expanded(child: right),
    ],
  );

  Widget rule(Widget child) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: roles.line)),
    ),
    child: Padding(
      padding: EdgeInsets.only(top: gap),
      child: child,
    ),
  );

  Widget action(String title) => Container(
    height: 44,
    decoration: BoxDecoration(
      color: roles.primary,
      borderRadius: BorderRadius.circular(99),
    ),
    alignment: Alignment.center,
    child: text(title, strong: true, color: colours.onPrimary),
  );

  Widget mark(double size) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: WidgetDrawing.mark(WidgetMark.route, colours.data),
    ),
  );

  Widget commute() {
    final route = hidden ? null : preview.route;
    final status = hidden ? 'Route hidden' : route?.name ?? 'No saved route';
    final verb = hidden
        ? 'Open commutes'
        : route == null
        ? 'Choose route'
        : 'Start journey';
    if (slim) {
      return center([
        Align(alignment: Alignment.center, child: mark(short ? 22 : 34)),
        if (!short)
          text(
            route == null ? 'Commute' : status,
            size: head,
            strong: true,
            align: TextAlign.center,
            lines: 2,
          ),
        text(
          route != null
              ? 'Start'
              : hidden
              ? 'Hidden'
              : 'Choose',
          strong: true,
          align: TextAlign.center,
        ),
      ], spacing: short ? 3 : 6);
    }
    if (short) {
      return Row(
        children: [
          mark(29),
          const SizedBox(width: 4),
          Expanded(
            child: center([
              text(route == null ? 'Commute' : status, strong: true),
              if (ih >= fs * 2.5) text(route != null ? 'Start' : verb),
            ], spacing: 2),
          ),
        ],
      );
    }

    final details =
        route != null &&
        ih >=
            ((fs * 1.2).ceil() * 2 + 2) * (wide ? 1 : 2) +
                80 +
                2 * (fs * 1.2).ceil() &&
        route.originName.isNotEmpty &&
        route.destinationName.isNotEmpty;
    final subtitle = hidden
        ? 'Open Favourite routes.'
        : route == null
        ? 'Choose a route in Favourite routes.'
        : route.methodAndVariant;

    Widget endpoint(String title, String name) =>
        stack([text(title), text(name, strong: true)], spacing: 2);
    final Widget summary;
    if (details) {
      final times = preview.prediction;
      final lineHeight = (fs * 1.2).ceil();
      final room =
          ih - (lineHeight * 2 + 2) * (wide ? 1 : 2) - 80 - 2 * lineHeight;
      final from = endpoint('From', route.originName);
      final to = endpoint('To', route.destinationName);
      summary = stack([
        if (wide) split(from, to) else stack([from, to], spacing: 8),
        text(subtitle),
        if (times != null && room >= 2 * lineHeight + 2 * gap && wide)
          split(
            endpoint('Usual', commuteDuration(times.typical)),
            endpoint('Last time', commuteDuration(times.previous)),
          )
        else if (times != null && room >= lineHeight + gap)
          text('Usual · ${commuteDuration(times.typical)}', strong: true),
      ], spacing: gap);
    } else {
      summary = Row(
        children: [
          mark(32),
          SizedBox(width: gap),
          Expanded(
            child: stack([
              text(
                status,
                size: head,
                strong: true,
                lines: ih < (high ? 163 : 144) ? 1 : 2,
              ),
              if (ih >= (boost ? 178 : 168) && !high) text(subtitle, lines: 2),
            ]),
          ),
        ],
      );
    }
    if (ih >= (high ? 121 : 110)) {
      return stack([
        text('Commute'),
        Expanded(child: center([summary])),
        action(verb),
      ], spacing: gap);
    }
    return center([summary, text(verb, strong: true)], spacing: 5);
  }

  Widget budget() {
    final plan = preview.plan;
    final until = DateTime.tryParse(plan?['until'] as String? ?? '');
    final remaining = until == null
        ? 0
        : daysBetween(preview.now ?? DateTime.now(), until);
    final showButton = !slim && !short && ih >= (high ? 109 : 91);
    if (hidden || remaining <= 0) {
      final status = hidden
          ? 'Amounts hidden'
          : until == null
          ? 'No budget data'
          : 'Budget period ended';
      final body = [
        text(slim || short ? 'Budget' : 'Everyday money'),
        text(
          slim
              ? (hidden ? '•••' : 'Open')
              : short
              ? 'Open plan'
              : status,
          strong: true,
          size: head,
        ),
      ];
      return showButton
          ? stack([
              Expanded(child: center(body)),
              action('Open money plan'),
            ], spacing: gap)
          : center(body, spacing: short ? 2 : gap);
    }

    final unit = CurrencyX.fromCode(plan?['unit'] as String?) ?? Currency.rs;
    final categories = plan?['categories'] as List? ?? const [];
    final progress = plan?['used'] as int? ?? -1;
    final days = remaining == 1 ? '1 day left' : '$remaining days left';
    double value(Object? raw) => (raw as num?)?.toDouble() ?? 0;
    Widget amount(double value, {double? size, bool negativeAccent = false}) {
      final exact = AppFormat.money(value, symbol: unit.symbol);
      final short = value.abs() < 1000
          ? exact
          : '${value < 0 ? '−' : ''}${NumberFormat.compact(locale: 'en').format(value.abs()).toLowerCase()}';
      return LayoutBuilder(
        builder: (context, available) {
          final fontSize = size ?? fs;
          final painter = TextPainter(
            text: TextSpan(
              text: exact,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
              ),
            ),
            textDirection: Directionality.of(context),
          )..layout();
          final fits = painter.width <= available.maxWidth;
          painter.dispose();
          return Semantics(
            label: exact,
            child: ExcludeSemantics(
              child: FittedBox(
                alignment: size == null
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: text(
                  fits ? exact : short,
                  size: fontSize,
                  strong: true,
                  color: negativeAccent && value < 0 ? colours.error : null,
                ),
              ),
            ),
          );
        },
      );
    }

    final figure = stack([
      text(slim || short ? 'Everyday' : 'Everyday · ${unit.code}'),
      amount(value(plan?['everyday']), size: numberSize, negativeAccent: true),
    ], spacing: short ? 2 : 4);
    if (short) {
      return wide
          ? split(center([figure]), center([text(days)]))
          : center([figure]);
    }
    if (slim) {
      return center([
        figure,
        text(days),
        if (progress >= 0 && r >= 3) text('$progress% used'),
      ]);
    }

    Widget entry(String label, Object? raw) => Row(
      children: [
        Expanded(child: text(label)),
        const SizedBox(width: 5),
        Flexible(flex: 2, child: amount(value(raw))),
      ],
    );
    final summary = stack([figure, text(days)], spacing: 3);
    final commitments = stack([
      entry('Bills', plan?['bills']),
      entry('Savings', plan?['savings']),
    ]);
    final hasCategories = categories.isNotEmpty;
    final count = r == 4 && !boost
        ? 4
        : r >= 3 && !high
        ? 2
        : 1;
    final detail = hasCategories
        ? stack([
            text(wide || r >= 3 ? 'Category balances' : 'Categories'),
            for (final row in categories.take(count))
              entry(row['name'] as String, row['left']),
          ])
        : stack([
            text('No category budgets'),
            text('Open money plan', strong: true),
          ]);
    if (r == 2 && wide) {
      return split(
        center([
          summary,
          if (progress >= 0 && ih >= (high ? 126 : 105))
            text('$progress% used')
          else if (progress < 0 &&
              ih >=
                  (high
                      ? 156
                      : boost
                      ? 142
                      : 118))
            commitments,
        ]),
        center([
          hasCategories
              ? detail
              : progress >= 0
              ? commitments
              : detail,
        ]),
      );
    }
    if (r == 2) {
      return center([
        summary,
        if (ih >=
            (high
                ? 157
                : boost
                ? 145
                : 112))
          rule(hasCategories ? detail : commitments),
      ], spacing: 6);
    }

    return stack(
      [
        wide ? split(summary, commitments) : summary,
        if (!wide &&
            ih >=
                (high
                    ? 258
                    : boost
                    ? 237
                    : 213))
          rule(commitments),
        if (progress >= 0 && (!high || wide) && (wide || r == 4 || !boost))
          text('$progress% of category budgets used'),
        if (hasCategories)
          rule(detail)
        else if (showButton && (wide || ih >= (high ? 284 : 248)))
          Expanded(child: center([text('No category budgets')])),
        if (showButton && !hasCategories) action('Open money plan'),
      ],
      spacing: gap,
      main: MainAxisAlignment.spaceBetween,
    );
  }
}
