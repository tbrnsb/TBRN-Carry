import '../models/widget_style.dart';

import 'package:daily_companion/utils/civil_calendar.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/home_widget_snapshot.dart';

import '../theme/app_chart_colors.dart';
import '../theme/design_roles.dart';
import '../theme/widget_theme.dart';
import '../utils/format.dart';
import '../utils/number_style.dart';
import 'widget_preview_charts.dart';
import 'at_a_glance.dart';

import 'package:provider/provider.dart';

import '../providers/settings_provider.dart';
import '../providers/schedule_provider.dart';

enum WidgetMiniatureKind { overview, money, graph, nudge, journey }

enum WidgetMiniatureSize {
  oneByOne(1, 1),
  twoByOne(2, 1),
  threeByOne(3, 1),
  fourByOne(4, 1),
  oneByTwo(1, 2),
  twoByTwo(2, 2),
  threeByTwo(3, 2),
  fourByTwo(4, 2),
  oneByThree(1, 3),
  twoByThree(2, 3),
  threeByThree(3, 3),
  fourByThree(4, 3),
  oneByFour(1, 4),
  twoByFour(2, 4),
  threeByFour(3, 4),
  fourByFour(4, 4);

  const WidgetMiniatureSize(this.columns, this.rows);
  final int columns;
  final int rows;
  String get label => '$columns×$rows';
}

enum WidgetPreviewState { normal, empty, private }

enum _GraphFilter { all, expenses, income }

class WidgetMiniature extends StatefulWidget {
  const WidgetMiniature({
    super.key,
    required this.kind,
    this.size = WidgetMiniatureSize.twoByTwo,
    this.snapshot,
    this.state = WidgetPreviewState.normal,
    this.cell = 80,
    this.radius = 18,
    this.illustrated = false,
    this.previewStyle,
    this.onOpen,
    this.onLog,
  });

  final WidgetMiniatureKind kind;
  final WidgetMiniatureSize size;
  final HomeWidgetSnapshot? snapshot;

  /// Used by the reference preview and tests. A live snapshot can additionally
  /// require privacy even when the requested preview state is normal.
  final WidgetPreviewState state;
  final double cell;
  final double radius;
  final bool illustrated;
  final WidgetStyle? previewStyle;
  final VoidCallback? onOpen;
  final VoidCallback? onLog;

  @override
  State<WidgetMiniature> createState() => _WidgetMiniatureState();
}

class _WidgetMiniatureState extends State<WidgetMiniature> {
  int _page = 0;
  _GraphFilter? _filter;
  double _drag = 0;

  void _flip(int direction) => setState(() => _page = (_page + direction) % 4);

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final width = size.columns * widget.cell;
    final height = size.rows * widget.cell;

    return SizedBox(
      width: width,
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final board = _Board(
            context,
            widget,
            constraints.biggest,
            _page,
            _filter ?? (_page == 1 ? _GraphFilter.all : _GraphFilter.expenses),
            _flip,
            (filter) => setState(() => _filter = filter),
          );
          final settings = context.watch<SettingsProvider?>();
          if (widget.kind == WidgetMiniatureKind.overview && settings != null) {
            final stamp = widget.snapshot?.updatedAt ?? DateTime.now();
            final day = dayOnly(stamp);
            final names =
                context
                    .watch<ScheduleProvider?>()
                    ?.between(day, day)
                    .where((i) => !i.handled)
                    .map((i) => i.schedule.name) ??
                const <String>[];
            return GestureDetector(
              onTap: widget.onOpen,
              child: IslandTile(
                radius: widget.radius,
                frame: IslandFrame(
                  stamp,
                  settings.islandScheme(
                    Theme.of(context).colorScheme,
                    widget: true,
                    preview: widget.previewStyle,
                  ),
                  settings,
                  names,
                ),
                also: board.private ? '' : board.data?.alsoMonthNet ?? '',
                amountLabel: board.data?.islandLabel ?? 'Monthly net',
                amount: board.private
                    ? null
                    : AppFormat.money(
                        board.empty ? 0 : board.data?.islandAmount ?? board.net,
                        symbol:
                            board.data?.currencySymbol ?? AppFormat.rupeeSymbol,
                        symbolAfter: board.data?.currencySymbolAfter,
                      ),
              ),
            );
          }
          final (content, action, label) = board.content();
          final child = DecoratedBox(
            decoration: BoxDecoration(
              color: board.roles.surface,

              borderRadius: BorderRadius.circular(
                board.tiny ? math.min(14.0, widget.radius) : widget.radius,
              ),
            ),
            child: CustomPaint(
              painter: widget.illustrated
                  ? _CornerArt(
                      widget.kind,
                      board.roles.primary,
                      board.tiny
                          ? math.min(14.0, widget.radius)
                          : widget.radius,
                    )
                  : null,
              child: Padding(
                padding: EdgeInsets.all(board.pad + 1),
                child: content,
              ),
            ),
          );
          final tile = action == null
              ? child
              : Semantics(
                  button: true,
                  hint: label,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: action,
                    child: child,
                  ),
                );
          if (widget.kind != WidgetMiniatureKind.graph) return tile;
          return GestureDetector(
            onHorizontalDragStart: (_) => _drag = 0,
            onHorizontalDragUpdate: (details) => _drag += details.delta.dx,
            onHorizontalDragEnd: (_) {
              if (_drag.abs() > 35) _flip(_drag < 0 ? 1 : -1);
            },
            child: tile,
          );
        },
      ),
    );
  }
}

/// The dimensions and content priorities follow makeTile in the v7 reference.
/// Optional detail is selected before layout, including at larger text sizes.
class _Board {
  _Board(
    this.context,
    this.widget,
    this.bounds,
    this.page,
    this.filter,
    this.flip,
    this.setFilter,
  );

  final BuildContext context;
  final WidgetMiniature widget;
  final Size bounds;
  final int page;
  final _GraphFilter filter;
  final ValueChanged<int> flip;
  final ValueChanged<_GraphFilter> setFilter;

  late final roles = DesignRoles.of(context);
  late final theme = Theme.of(context);
  late final colours = WidgetColours(roles, theme.colorScheme);
  late final text = theme.textTheme.bodySmall ?? const TextStyle();
  late final display = theme.textTheme.titleLarge ?? text;
  late final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
  late final data = widget.snapshot;
  bool get demo => data == null && widget.state != WidgetPreviewState.empty;
  bool get private =>
      widget.state == WidgetPreviewState.private ||
      (data?.hideAmounts ?? false);
  bool get empty => widget.state == WidgetPreviewState.empty;
  bool get noMonth => empty || (!demo && spent == 0 && income == 0);
  bool get idle => empty || (!demo && (activity.lastOrNull ?? 0) == 0);
  bool get nudgeOff => !empty && (data?.nudgeOff ?? false);
  bool get trip => !empty && (demo || data?.journey != null);

  int get c => widget.size.columns;
  int get r => widget.size.rows;
  double get h => bounds.height;
  double get w => bounds.width;
  bool get slim => c == 1;
  bool get short => r == 1;
  bool get tiny => slim && short;
  bool get wide => c >= 3;
  bool get compact => w < 165;
  bool get boost => scale > 1.01;
  bool get high => scale > 1.31;
  double get pad => tiny
      ? 7
      : slim || short
      ? 9
      : 12;
  double get gap => tiny
      ? 3
      : short
      ? 5
      : 8;
  double get iw => w - 2 * (pad + 1);
  double get ih => h - 2 * (pad + 1);
  double get fs =>
      ((tiny
                  ? 10
                  : slim
                  ? 11
                  : 12) *
              scale)
          .roundToDouble();
  double get numSize {
    final base =
        (slim
            ? 19
            : compact
            ? 23
            : wide
            ? 32
            : 26) *
        scale;
    final fit = math
        .min(
          base,
          iw /
              (slim
                  ? 3.6
                  : compact
                  ? 5.5
                  : 6.4),
        )
        .roundToDouble();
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
        ? math.min(
            accessible,
            ((ih - (fs * 1.2).ceil() - 2) / 1.16).floorToDouble(),
          )
        : accessible;
  }

  double get heading {
    final base =
        ((slim
                    ? 13
                    : compact
                    ? 15
                    : wide
                    ? 20
                    : 17) *
                scale)
            .roundToDouble();
    return boost ? math.min(base, wide ? 23 : 17) : base;
  }

  double get iconSize => tiny
      ? 29
      : short
      ? 34
      : slim
      ? math.min(43, iw - 4)
      : r == 2
      ? 35
      : math.min(w * .27, 68);

  String get month => demo
      ? 'December'
      : data?.monthLabel.isNotEmpty == true
      ? data!.monthLabel
      : CivilCalendar.display.range(DateTime.now(), year: false);
  String get monthShort => demo
      ? 'Dec'
      : CivilCalendar.display == CivilCalendar.bs
      ? month
      : DateFormat.MMM().format(data?.updatedAt ?? DateTime.now());
  double get spent => empty ? 0 : data?.monthSpent ?? 8290;
  double get income => empty ? 0 : data?.monthIncome ?? 2350;
  double get net => empty ? 0 : data?.monthNet ?? -5940;
  double get balance => empty ? 0 : data?.totalBalance ?? net;
  double get dailyAverage => empty ? 0 : data?.dailyAverage ?? spent / 11;
  List<double> get activity => empty
      ? const [0, 0, 0, 0, 0, 0, 0]
      : data?.nudgeActivity ?? const [1, 1, 1, 0, 1, 1, 1];
  String get tripTitle => private
      ? 'Journey'
      : demo
      ? 'Brindlecombe'
      : (data?.journey?.destination.isNotEmpty == true
                ? data!.journey!.destination
                : data?.journey?.title) ??
            'Journey';
  bool get planned =>
      !demo && (data?.journey?.startDate.isAfter(DateTime.now()) ?? false);
  String get tripStatus => planned ? 'Planned' : 'On the way';
  String get elapsed {
    if (demo) return '2h 25m';
    final start = data?.journey?.startDate;
    if (start == null) return 'Ready';
    if (planned) return displayDay(start, DateFormat.MMMd(), year: false);
    final duration = (data?.journey?.endDate ?? DateTime.now()).difference(
      start,
    );
    if (duration.inDays > 0) {
      return '${duration.inDays}d ${duration.inHours % 24}h';
    }
    if (duration.inHours > 0) {
      return '${duration.inHours}h ${duration.inMinutes % 60}m';
    }
    return '${math.max(0, duration.inMinutes)}m';
  }

  List<double> recent(List<double> values) {
    final day = (data?.updatedAt.day ?? values.length) - 1;
    return [
      for (var i = day - 6; i <= day; i++)
        i >= 0 && i < values.length ? values[i] : 0,
    ];
  }

  late final demoOut = [180.0, 320.0, 0.0, 620.0, 410.0, 0.0, 350.0];
  late final demoIn = [0.0, 500.0, 0.0, 0.0, 800.0, 0.0, 0.0];
  List<double> get weekOut => demo
      ? demoOut
      : data?.graphRecentOut.length == 7
      ? data!.graphRecentOut
      : recent(data?.graphDailyOut ?? const []);
  List<double> get weekIn => demo
      ? demoIn
      : data?.graphRecentIn.length == 7
      ? data!.graphRecentIn
      : recent(data?.graphDailyIn ?? const []);
  DateTime get chartDate =>
      data?.updatedAt ?? (demo ? DateTime(2026, 12, 11) : DateTime.now());
  DateTime datesAgo(int days) =>
      DateTime(chartDate.year, chartDate.month, chartDate.day - days);
  List<double> get balanceSeries => demo
      ? const [0.0, -900.0, -800.0, -1500.0, -2600.0, -3400.0, -4800.0, -5940.0]
      : data?.runningBalance ?? const [];
  List<double> get heatValues => demo
      ? [for (var i = 0; i < 31; i++) ((i * 11 + i % 3) % 5).toDouble()]
      : data?.graphMonthSpent ?? const [];
  String axisAmount(double value, {bool compact = true}) {
    if (compact && value.abs() >= 1000) return amount(value, abbreviated: true);
    final sign = value < 0 ? '−' : '';
    return '$sign${NumberFormat('#,##0.##', 'en').format(value.abs())}';
  }

  List<String> get weekdays {
    if (demo) return 'MTWTFSS'.split('');
    final date = data?.updatedAt ?? DateTime.now();
    return [
      for (var i = 6; i >= 0; i--)
        DateFormat.E()
            .format(DateTime(date.year, date.month, date.day - i))
            .characters
            .first,
    ];
  }

  late final categoryColours = AppCategoryColour.allBuiltInOn(
    roles.surface,
    scheme: theme.colorScheme,
  );
  late final demoExpenses = [
    demoSlice('Utilities', 2400),
    demoSlice('Food', 2380),
    demoSlice('MOM', 1980),
    demoSlice('Travel', 1530),
  ];
  late final demoIncome = [
    demoSlice('Salary', 1900),
    demoSlice('Other Income', 450),
  ];
  HomeWidgetSlice demoSlice(String label, double value) => HomeWidgetSlice(
    label: label,
    amount: value,
    colour: homeWidgetHex(
      categoryColours[label] ??
          AppCategoryColour.resolveAll([roles.accent], roles.surface).single,
    ),
  );

  List<HomeWidgetSlice> get topExpenses => demo
      ? demoExpenses
      : data?.widgetRanks['expenses'] ?? data?.donut ?? const [];

  List<HomeWidgetSlice> get graphRanks {
    if (demo) {
      return switch (filter) {
        _GraphFilter.all => [
          ...demoExpenses,
          ...demoIncome,
        ]..sort((a, b) => b.amount.compareTo(a.amount)),
        _GraphFilter.expenses => demoExpenses,
        _GraphFilter.income => demoIncome,
      };
    }
    return data?.widgetRanks[filter.name] ?? data?.graphRank ?? const [];
  }

  double get rankTotal => switch (filter) {
    _GraphFilter.all => spent + income,
    _GraphFilter.expenses => spent,
    _GraphFilter.income => income,
  };

  String amount(
    double value, {
    bool abbreviated = false,
    bool currency = false,
    bool exact = false,
  }) {
    if (private) return '•••';
    if (!value.isFinite) return '0';
    final sign = value < 0 ? '−' : '';
    if (abbreviated && value.abs() >= 1000) {
      return '$sign${(NumberFormat.compact(locale: 'en')..maximumSignificantDigits = 2).format(value.abs()).toLowerCase()}';
    }
    final symbol = data?.currencySymbol ?? AppFormat.rupeeSymbol;
    final code = CurrencyX.fromSymbol(symbol)?.code ?? AppFormat.currencyCode;
    final style =
        NumberStyle.values.asNameMap()[data?.numberStyle] ??
        AppFormat.numberStyle;
    if (exact) {
      final formatted = formatWith(style, value.abs(), currencyCode: code);
      return (data?.currencySymbolAfter ?? false)
          ? '$sign$formatted ${symbol.trim()}'
          : '$sign$symbol$formatted';
    }
    final integral = formatWith(
      style,
      value.abs().roundToDouble(),
      currencyCode: code,
    ).split(RegExp(style == NumberStyle.spaceComma ? ',' : r'\.')).first;
    if (!currency) return '$sign$integral';
    return (data?.currencySymbolAfter ?? false)
        ? '$sign$integral ${symbol.trim()}'
        : '$sign$symbol$integral';
  }

  Widget label(String value, {bool center = false}) => type(
    value,
    color: colours.sub,
    align: center ? TextAlign.center : TextAlign.start,
  );
  Widget strong(String value, {bool center = false}) => type(
    value,
    weight: FontWeight.w600,
    align: center ? TextAlign.center : TextAlign.start,
  );
  Widget headline(
    String value, {
    bool center = false,
    int lines = 1,
    double? size,
  }) => type(
    value,
    size: size ?? heading,
    weight: FontWeight.w600,
    face: display,
    lines: lines,
    align: center ? TextAlign.center : TextAlign.start,
    tracking: -.02 * heading,
  );
  Widget number(
    double value, {
    bool exact = false,
    bool abbreviated = false,
    bool center = false,
  }) => LayoutBuilder(
    builder: (context, box) {
      final color = value < 0 && !private ? colours.error : roles.text;
      final style = figureStyle(numSize, color);
      return fittedValue(
        amount(value, abbreviated: abbreviated, exact: exact),
        amount(value, abbreviated: true),
        style,
        box.maxWidth,
        align: center ? TextAlign.center : TextAlign.start,
      );
    },
  );

  TextStyle figureStyle(double size, Color color) => display.copyWith(
    fontSize: size,
    color: color,
    height: 1.16,
    letterSpacing: -.035 * size,
    fontFeatures: const [FontFeature.tabularFigures()],
    fontVariations: [
      FontVariation('wght', switch (widget.kind) {
        WidgetMiniatureKind.overview => 570,
        WidgetMiniatureKind.money => 700,
        _ => 650,
      }),
    ],
    fontWeight: switch (widget.kind) {
      WidgetMiniatureKind.overview => FontWeight.w500,
      WidgetMiniatureKind.money => FontWeight.w700,
      _ => FontWeight.w600,
    },
  );

  double _width(String value, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: value, style: style),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  Widget type(
    String value, {
    Color? color,
    double? size,
    FontWeight? weight,
    TextStyle? face,
    TextStyle? style,
    TextAlign align = TextAlign.start,
    int lines = 1,
    double tracking = 0,
  }) {
    final fontWeight = weight ?? FontWeight.w400;
    final resolved =
        style ??
        (face ?? text).copyWith(
          color: color ?? roles.text,
          fontSize: size ?? fs,
          height: 1.2,
          fontWeight: fontWeight,
          fontVariations: [FontVariation('wght', fontWeight.value.toDouble())],
          letterSpacing: tracking,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    return Text(
      value,
      textScaler: TextScaler.noScaling,
      strutStyle: StrutStyle.fromTextStyle(resolved, forceStrutHeight: true),
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      textAlign: align,
      style: resolved,
    );
  }

  Widget stack(
    List<Widget> children, {
    double spacing = 4,
    bool center = false,
    MainAxisAlignment main = MainAxisAlignment.start,
  }) => Column(
    mainAxisAlignment: main,
    crossAxisAlignment: center
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.stretch,
    children: _space(children, SizedBox(height: spacing)),
  );

  Widget horizontal(List<Widget> children, {double spacing = 5}) =>
      Row(children: _space(children, SizedBox(width: spacing)));

  List<Widget> _space(List<Widget> children, Widget spacer) => [
    for (var index = 0; index < children.length; index++) ...[
      if (index > 0) spacer,
      children[index],
    ],
  ];

  Widget figure(
    String title,
    double value, {
    bool center = false,
    bool abbreviated = false,
    bool numberFirst = false,
    bool exact = false,
  }) {
    final caption = label(title, center: center);
    final figure = number(
      value,
      center: center,
      abbreviated: abbreviated,
      exact: exact,
    );
    return stack(
      numberFirst ? [figure, caption] : [caption, figure],
      center: false,
      spacing: short ? 2 : 4,
    );
  }

  Widget fittedValue(
    String full,
    String short,
    TextStyle style,
    double width, {
    TextAlign align = TextAlign.end,
  }) {
    final value = _width(full, style) <= width ? full : short;
    final ratio = math.min(1.0, width / math.max(1, _width(value, style)));
    final child = type(
      value,
      style: style.copyWith(fontSize: style.fontSize! * ratio),
      align: align,
    );
    return value == full
        ? child
        : Semantics(label: full, excludeSemantics: true, child: child);
  }

  TextStyle get entryStyle => text.copyWith(
    fontSize: fs,
    fontWeight: FontWeight.w600,
    height: 1.2,
    color: roles.text,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  Widget row(String title, String value, {String? abbreviated}) =>
      LayoutBuilder(
        builder: (context, box) => horizontal([
          Expanded(child: label(title)),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: box.maxWidth * .66),
            child: LayoutBuilder(
              builder: (context, available) => fittedValue(
                value,
                abbreviated ?? value,
                entryStyle,
                available.maxWidth,
              ),
            ),
          ),
        ]),
      );
  Widget rule(List<Widget> children) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: roles.line)),
    ),
    child: Padding(
      padding: EdgeInsets.only(top: gap),
      child: stack(children),
    ),
  );

  Widget center(List<Widget> children, {double? spacing}) => stack(
    children,
    center: true,
    main: MainAxisAlignment.center,
    spacing: spacing ?? gap,
  );
  Widget tile(List<Widget> children, {bool spread = false}) => stack(
    children,
    spacing: gap,
    main: spread ? MainAxisAlignment.spaceBetween : MainAxisAlignment.start,
  );

  Widget button(String value, VoidCallback? onTap, {bool small = false}) {
    final style = text.copyWith(
      fontSize: fs,
      fontWeight: FontWeight.w600,
      color: colours.onPrimary,
      height: 1.2,
      letterSpacing: 0,
    );
    final children = SizedBox(
      height: 44,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: small ? 10 : 8),
        child: Center(
          child: type(value, style: style, align: TextAlign.center),
        ),
      ),
    );
    return Semantics(
      button: true,
      child: Material(
        color: roles.primary,
        borderRadius: BorderRadius.circular(99),
        child: InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap ?? () {},
          child: small
              ? SizedBox(
                  width: math.max(44, _width(value, style) + 20),
                  child: children,
                )
              : children,
        ),
      ),
    );
  }

  Widget picture(
    WidgetDrawing drawing, {
    String? description,
    double? width,
    double? height,
  }) {
    final figure = SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: drawing),
    );
    return description == null
        ? figure
        : Semantics(image: true, label: description, child: figure);
  }

  Widget mark(WidgetMark mark) => picture(
    WidgetDrawing.mark(
      mark,
      mark == WidgetMark.coinHappy ? colours.green : colours.data,
    ),
    width: iconSize,
    height: iconSize,
  );

  Widget split(Widget left, Widget right, {double spacing = 12}) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: left),
      SizedBox(width: spacing),
      Expanded(child: right),
    ],
  );

  Widget ranks(
    List<HomeWidgetSlice> list,
    double total,
    int count, {
    bool percent = false,
    bool dual = false,
    bool narrow = false,
  }) => LayoutBuilder(
    builder: (context, box) {
      final lineSize = narrow
          ? 10.0
          : widget.kind == WidgetMiniatureKind.graph
          ? math.min(fs, 14.0)
          : fs;
      final capacity = ((box.maxHeight + 5) / ((lineSize * 1.2).ceil() + 15))
          .floor();
      final entries = list
          .take(math.min(count, math.max(0, capacity) * (dual ? 2 : 1)))
          .toList();
      final bars = [
        for (final slice in entries)
          stack([
            if (narrow)
              type(
                slice.label == 'Utilities' ? 'Utility' : slice.label,
                size: lineSize,
              )
            else
              LayoutBuilder(
                builder: (context, available) => horizontal([
                  Expanded(child: type(slice.label, size: lineSize)),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: available.maxWidth * .66,
                    ),
                    child: type(
                      '${amount(slice.amount)}${percent ? ' · ${(slice.amount / math.max(total, 1) * 100).round()}%' : ''}',
                      size: lineSize,
                      weight: FontWeight.w600,
                      align: TextAlign.end,
                    ),
                  ),
                ]),
              ),
            SizedBox(
              height: 6,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: ColoredBox(
                  color: roles.surface2,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: (slice.amount / math.max(total, 1)).clamp(
                        0.0,
                        1.0,
                      ),
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(
                            int.tryParse(
                                  slice.colour.replaceFirst('#', ''),
                                  radix: 16,
                                ) ??
                                colours.data.toARGB32(),
                          ),
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]),
      ];
      if (dual) {
        return stack(
          [
            for (var index = 0; index < bars.length; index += 2)
              horizontal([
                Expanded(child: bars[index]),
                Expanded(
                  child: index + 1 < bars.length
                      ? bars[index + 1]
                      : const SizedBox(),
                ),
              ], spacing: 12),
          ],
          spacing: 5,
          main: MainAxisAlignment.spaceEvenly,
        );
      }
      return stack(bars, spacing: 5, main: MainAxisAlignment.spaceEvenly);
    },
  );

  Widget bars({bool grouped = false, bool labels = false}) {
    final out = grouped && filter == _GraphFilter.income
        ? const <double>[]
        : weekOut;
    final incoming = grouped && filter != _GraphFilter.expenses
        ? weekIn
        : const <double>[];
    return picture(
      WidgetDrawing.bars(
        out,
        incoming,
        colours.data,
        colours.green,
        colours.sub,
        grouped: grouped,
        labels: labels
            ? [for (var i = 6; i >= 0; i--) '${datesAgo(i).day}']
            : const [],
        format: axisAmount,
      ),
      width: double.infinity,
      height: double.infinity,
      description: grouped ? 'Daily income and spending' : 'Daily spending',
    );
  }

  Widget week({bool vertical = false}) {
    final heights = r >= 3
        ? math.min(boost && r == 3 ? 34.0 : 48.0, (h * .17).roundToDouble())
        : 28.0;
    Widget block(bool on) => picture(
      WidgetDrawing.activity(on, colours.green, colours.sub),
      width: vertical ? 18 : double.infinity,
      height: vertical ? 12 : heights - 16,
    );
    final days = [
      for (var i = 0; i < 7; i++)
        if (vertical)
          horizontal([
            block(activity[i] > 0),
            type(weekdays[i], size: 10, color: colours.sub),
          ], spacing: 7)
        else
          Expanded(
            child: stack([
              block(activity[i] > 0),
              type(
                weekdays[i],
                size: 10,
                color: colours.sub,
                align: TextAlign.center,
              ),
            ], spacing: 4),
          ),
    ];
    return Semantics(
      label: '${activity.where((day) => day > 0).length} of 7 days logged',
      child: vertical ? stack(days, spacing: 5) : horizontal(days, spacing: 4),
    );
  }

  (Widget, VoidCallback?, String?) content() => switch (widget.kind) {
    WidgetMiniatureKind.overview => (
      overview(),
      widget.onOpen,
      'Open overview',
    ),
    WidgetMiniatureKind.money => money(),
    WidgetMiniatureKind.graph => graph(),
    WidgetMiniatureKind.nudge => nudge(),
    WidgetMiniatureKind.journey => journey(),
  };

  Widget overview() {
    final also = private ? '' : data?.alsoMonthNet ?? '';
    Widget netFigure({String? title, bool centered = false}) => figure(
      title ?? (slim ? 'Month net' : 'Net · $monthShort'),
      net,
      center: centered,
      exact: true,
    );
    if (tiny || short && !wide) return center([netFigure(centered: true)]);
    if (short) {
      return horizontal([
        Expanded(child: netFigure()),
        Expanded(child: also.isEmpty ? figure('Spent', spent) : label(also)),
      ], spacing: gap);
    }
    if (slim) {
      return tile([
        netFigure(),
        if (also.isEmpty)
          figure('Spent', spent, abbreviated: true)
        else
          label(also),
        if (r >= 3) figure('In', income, abbreviated: true),
        if (r == 4) label(monthShort),
      ], spread: true);
    }
    if (r == 2 && wide && !boost) {
      return split(
        tile([
          netFigure(),
          if (also.isNotEmpty) label(also),
          row('Spent', amount(spent)),
        ], spread: true),
        stack([
          label('Top categories'),
          Expanded(
            child: private || noMonth
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: label(
                      private ? 'Amounts hidden' : 'No transactions',
                    ),
                  )
                : ranks(topExpenses, spent, 2),
          ),
        ]),
      );
    }
    if (r == 2) {
      return tile([
        netFigure(),
        if (also.isNotEmpty) label(also),
        rule([
          if (!high && also.isEmpty)
            row(boost ? 'In' : 'Income', amount(income)),
          row('Spent', amount(spent)),
        ]),
      ], spread: true);
    }
    return tile([
      netFigure(title: 'Net · $month'),
      if (also.isNotEmpty) label(also),
      rule([
        row(boost ? 'In' : 'Income', amount(income)),
        row(boost ? 'Out' : 'Expenses', amount(spent)),
      ]),
      if (private || noMonth)
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: label(private ? 'Hidden' : 'No data'),
          ),
        )
      else if (!boost)
        Expanded(
          child: stack([
            label('Top categories'),
            Expanded(
              child: ranks(
                topExpenses,
                spent,
                r == 4
                    ? h < 320
                          ? 2
                          : compact
                          ? 3
                          : 4
                    : h < 250
                    ? 1
                    : 2,
                percent: wide,
              ),
            ),
          ]),
        ),
    ], spread: true);
  }

  (Widget, VoidCallback?, String?) money() {
    final also = private ? '' : data?.alsoTotalBalance ?? '';
    final title = slim || short || boost ? 'Balance' : 'All-time balance';
    Widget balanceFigure({bool centered = false}) => figure(
      title,
      balance,
      center: centered,
      exact: true,
      numberFirst: true,
    );
    final showBars = !private && weekOut.any((value) => value > 0);
    Widget body;
    if (tiny || short && !wide) {
      body = center([balanceFigure(centered: true)]);
    } else if (short) {
      body = horizontal([
        Expanded(child: balanceFigure()),
        if (also.isNotEmpty)
          Expanded(child: label(also))
        else if (c == 4 && !boost && showBars)
          Expanded(child: bars()),
      ], spacing: gap);
    } else if (slim) {
      body =
          (r == 2 ? center : (List<Widget> items) => tile(items, spread: true))(
            [
              balanceFigure(centered: r == 2),
              if (also.isNotEmpty) label(also, center: r == 2),
              if (r >= 3 && !boost && showBars) Expanded(child: bars()),
              if (r == 4) button('Log', widget.onLog),
            ],
          );
    } else {
      body = tile([
        balanceFigure(),
        if (also.isNotEmpty) label(also),
        if (!private &&
            (!high || also.isEmpty) &&
            (r >= 3 || also.isEmpty || wide))
          if (c == 2 && r == 2 && high && showBars && ih >= 5.5 * fs)
            stack([
              label('Per day'),
              LayoutBuilder(
                builder: (context, available) => fittedValue(
                  amount(dailyAverage, exact: true),
                  amount(dailyAverage, abbreviated: true),
                  entryStyle,
                  available.maxWidth,
                  align: TextAlign.start,
                ),
              ),
            ], spacing: 2)
          else
            row(
              'Per day',
              amount(dailyAverage, exact: true),
              abbreviated: amount(dailyAverage, abbreviated: true),
            ),
        if (r >= 3)
          rule([row('In', amount(income)), row('Out', amount(spent))]),
        if (showBars && !high)
          Expanded(
            child: r == 2
                ? bars(labels: true)
                : stack([
                    label('Daily spending'),
                    Expanded(child: bars(labels: true)),
                  ]),
          )
        else if (private || !showBars)
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: label(private ? 'Amounts hidden' : 'No spending'),
            ),
          ),
        if (r == 4)
          button(c == 2 || iw < 175 ? 'Add' : 'Add transaction', widget.onLog),
      ]);
    }
    return (body, r == 4 ? null : widget.onOpen, 'Open money');
  }

  (Widget, VoidCallback?, String?) nudge() {
    final status = nudgeOff
        ? 'Nudges off'
        : idle
        ? 'Log today'
        : 'Logged today';
    final face = mark(
      idle || nudgeOff ? WidgetMark.coinCalm : WidgetMark.coinHappy,
    );
    Widget body;
    var hasButton = false;
    if (tiny) {
      body = center([
        face,
        label(
          nudgeOff
              ? 'Off'
              : idle
              ? 'Log'
              : 'Logged',
        ),
      ]);
    } else if (short) {
      hasButton = c == 4 && !boost;
      body = horizontal([
        face,
        Expanded(
          child: stack([
            strong(status),
            if (wide && !high && !nudgeOff)
              label(idle ? 'Add an entry' : 'Tap to log'),
          ], main: MainAxisAlignment.center),
        ),
        if (hasButton) button('Log', widget.onLog, small: true),
      ], spacing: gap);
    } else if (slim) {
      hasButton = r >= 3;
      body = center([
        face,
        headline(status, center: true, lines: 2),
        if (r >= 3 && !boost && !nudgeOff)
          Expanded(
            child: stack(
              [
                type(
                  idle ? 'No entry yet' : 'Today’s entry saved',
                  color: colours.sub,
                  lines: 2,
                  align: TextAlign.center,
                ),
                if (r == 4 && h >= 304) week(vertical: true),
              ],
              center: true,
              main: MainAxisAlignment.center,
            ),
          ),
        if (hasButton) button('Log', widget.onLog),
      ]);
    } else {
      hasButton = true;
      final message = nudgeOff || boost || c == 2
          ? status
          : idle
          ? 'No entry today'
          : 'Logged today';
      final showWeek = !nudgeOff && (r >= 3 || h >= 155 && !boost);
      body = tile([
        horizontal([
          face,
          Expanded(
            child: c == 2 && r == 2
                ? strong(status)
                : headline(
                    message,
                    lines: r >= 3 && !boost ? 3 : 2,
                    size: r == 2 && showWeek
                        ? math.min(heading, 18)
                        : r == 4 && c == 3 && w < 230
                        ? math.min(heading, 19)
                        : null,
                  ),
          ),
        ], spacing: gap),
        if (showWeek && r == 2) week(),
        if (showWeek && r >= 3)
          Expanded(
            child: stack([
              label('Logged · Last 7 days'),
              week(),
            ], main: MainAxisAlignment.center),
          ),
        if (!nudgeOff && r == 4 && !high)
          rule([
            row(
              'Days logged',
              '${activity.where((value) => value > 0).length} / 7',
            ),
            if (!private)
              row(
                'Spent this week',
                amount(empty ? 0 : data?.nudgeWeekSpent ?? 1880),
              ),
            if (wide && !boost)
              row(
                'Last entry',
                empty
                    ? 'None'
                    : demo
                    ? 'Today, 09:15'
                    : data?.transactions.firstOrNull == null
                    ? 'None'
                    : displayDay(
                        data!.transactions.first.date,
                        DateFormat.MMMd(),
                        year: false,
                      ),
              ),
          ]),
        button('Log now', widget.onLog),
      ], spread: true);
    }
    return (body, hasButton ? null : widget.onLog, 'Log transaction');
  }

  (Widget, VoidCallback?, String?) journey() {
    final route = !slim && ((!trip && r == 2 && boost) || (r == 3 && boost))
        ? picture(
            WidgetDrawing.mark(WidgetMark.route, colours.data),
            width: 25,
            height: 25,
          )
        : mark(WidgetMark.route);
    final status = trip ? (planned ? 'Planned' : 'On trip') : 'No trip';
    final action = trip ? 'Open' : 'Start';
    final routeAction = widget.onOpen;
    Widget body;
    var hasButton = false;
    if (tiny) {
      body = center([route, label(status)]);
    } else if (short) {
      hasButton = c == 4 && !boost;
      body = horizontal([
        route,
        Expanded(
          child: stack([
            strong(trip ? tripStatus : 'No journey'),
            if (!boost || wide)
              label(
                trip
                    ? boost || planned
                          ? elapsed
                          : '$elapsed elapsed'
                    : 'Tap to start',
              ),
          ], main: MainAxisAlignment.center),
        ),
        if (hasButton) button(action, routeAction, small: true),
      ], spacing: gap);
    } else if (slim) {
      hasButton = r >= 3 && !high;
      body = center([
        route,
        headline(status, center: true, lines: 2),
        if (trip && !(high && r == 2))
          strong(
            high && iw < 56 ? elapsed.split(' ').first : elapsed,
            center: true,
          ),
        if (hasButton) button(action, routeAction),
      ]);
    } else if (!trip) {
      hasButton = true;
      body = tile([
        Expanded(
          child: horizontal([
            picture(
              WidgetDrawing.mark(WidgetMark.route, colours.data),
              width: r >= 3 ? 36 : 26,
              height: r >= 3 ? 36 : 26,
            ),
            Expanded(child: headline('No active journey')),
          ], spacing: gap),
        ),
        button(c == 2 && high ? action : '$action journey', routeAction),
      ], spread: true);
    } else if (r == 2 && wide && !boost) {
      hasButton = true;
      body = split(
        tile([
          label(tripStatus),
          type(elapsed, style: figureStyle(c == 3 ? 21 : numSize, roles.text)),
          label(planned ? 'Departure' : 'Elapsed'),
        ], spread: true),
        tile([
          label('Destination'),
          strong(tripTitle),
          button(c == 3 ? action : '$action journey', routeAction),
        ], spread: true),
      );
    } else {
      hasButton = true;
      final facts = stack([
        label(tripStatus),
        type(elapsed, style: figureStyle(numSize, roles.text)),
      ]);
      body = tile([
        if (r == 2)
          facts
        else
          horizontal([route, Expanded(child: facts)], spacing: gap),
        if (r >= 3)
          Expanded(
            child: stack([
              label('Destination'),
              headline(tripTitle),
              picture(
                WidgetDrawing.mark(
                  WidgetMark.progress,
                  colours.data,
                  line: roles.line,
                ),
                width: double.infinity,
                height: 8,
              ),
            ], main: MainAxisAlignment.center),
          ),
        if (r >= 3 &&
            !private &&
            !high &&
            (r == 4 || h >= (boost ? 250 : 240) || (!boost && c == 2)))
          rule([
            row(
              c == 2 ? 'Spent' : 'Trip spending',
              amount(demo ? 640 : data?.journey?.spend ?? 0, currency: c >= 3),
            ),
          ]),
        button(c == 2 && boost ? action : '$action journey', routeAction),
      ], spread: true);
    }
    return (body, hasButton ? null : routeAction, '$action journey');
  }

  (Widget, VoidCallback?, String?) graph() {
    const names = ['Categories', 'Daily in / out', 'Balance', 'Heatmap'];
    const shortNames = ['Spend', 'Daily', 'Balance', 'Days'];
    const longNames = [
      'Where did it go?',
      'Daily in / out',
      'Running balance',
      'Spending days',
    ];
    final noGraph =
        empty ||
        (switch (page) {
          0 => graphRanks.isEmpty,
          1 =>
            (filter == _GraphFilter.income || !weekOut.any((v) => v > 0)) &&
                (filter == _GraphFilter.expenses || !weekIn.any((v) => v > 0)),
          2 => balanceSeries.length < 2,
          _ => !heatValues.any((v) => v > 0),
        });
    final emptyLabel = switch (page) {
      0 =>
        'No ${filter == _GraphFilter.all ? 'transactions' : filter.name} this month',
      1 => 'No entries in this period',
      2 => 'No balance history',
      _ => 'No spending this month',
    };
    final small = slim || short || (boost && r == 2) || ih < 86;
    if (small) {
      final summary = private
          ? '•••'
          : noGraph
          ? 'No data'
          : switch (page) {
              1 => slim ? '7 days' : 'Last 7 days',
              3 => DateFormat.MMMM().format(chartDate),
              _ => '',
            };
      return (
        center([
          label(slim ? shortNames[page] : names[page], center: true),
          if (summary.isNotEmpty)
            strong(summary, center: true)
          else
            number(
              page == 0 ? rankTotal : balanceSeries.lastOrNull ?? balance,
              abbreviated: slim,
              center: true,
            ),
          if (!short) label('${page + 1} / 4 · Next', center: true),
          if (slim && r >= 3 && !private && !noGraph && !boost)
            Expanded(child: graphBody(narrow: true)),
        ], spacing: short ? 2 : gap),
        () => flip(1),
        'Next chart',
      );
    }

    final withFilter = r == 4 && wide && !boost && page <= 1;
    return (
      tile([
        type(wide ? longNames[page] : names[page], weight: FontWeight.w600),
        if (withFilter)
          horizontal([
            for (final option in _GraphFilter.values)
              Expanded(
                child: graphControl(
                  option.name[0].toUpperCase() + option.name.substring(1),
                  () => setFilter(option),
                  selected: option == filter,
                  filterButton: true,
                ),
              ),
          ], spacing: 4),
        Expanded(
          child: private || noGraph
              ? Center(
                  child: label(
                    private ? 'Amounts hidden' : emptyLabel,
                    center: true,
                  ),
                )
              : graphBody(),
        ),
        horizontal([
          graphControl(
            'Previous chart',
            () => flip(-1),
            icon: Icons.chevron_left,
          ),
          Expanded(
            child: type(
              '${page + 1} of 4',
              size: 10,
              color: colours.sub,
              align: TextAlign.center,
            ),
          ),
          graphControl('Next chart', () => flip(1), icon: Icons.chevron_right),
        ]),
      ]),
      null,
      null,
    );
  }

  Widget graphControl(
    String value,
    VoidCallback tap, {
    IconData? icon,
    bool selected = false,
    bool filterButton = false,
  }) {
    final border = BorderRadius.circular(filterButton ? 99 : 12);
    return Semantics(
      button: true,
      selected: filterButton ? selected : null,
      label: icon == null ? null : value,
      child: Material(
        color: selected ? roles.primary : Colors.transparent,
        borderRadius: border,
        child: InkWell(
          borderRadius: border,
          onTap: tap,
          child: Container(
            width: icon == null ? null : 44,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: border,
              border: Border.all(color: selected ? roles.primary : roles.line),
            ),
            child: icon == null
                ? type(
                    value,
                    size: 11,
                    color: selected ? colours.onPrimary : roles.text,
                  )
                : Icon(icon, color: roles.text, size: 20),
          ),
        ),
      ),
    );
  }

  Widget graphBody({bool narrow = false}) {
    switch (page) {
      case 0:
        return ranks(
          narrow ? topExpenses : graphRanks,
          narrow ? spent : rankTotal,
          narrow
              ? 4
              : r >= 3
              ? 8
              : c == 4
              ? 4
              : 2,
          narrow: narrow,
          percent: wide && !boost && r >= 3,
          dual: r == 2 && c == 4 && h >= 155 && !boost,
        );
      case 1:
        return narrow || ih < 113
            ? bars(grouped: true, labels: !narrow)
            : stack([
                horizontal([
                  if (filter != _GraphFilter.income)
                    legend('Out', colours.data),
                  if (filter != _GraphFilter.expenses)
                    legend('In', colours.green),
                  if (wide) type('Last 7 days', size: 10, color: colours.sub),
                ], spacing: 8),
                Expanded(child: bars(grouped: true, labels: true)),
              ], spacing: 4);
      case 2:
        final series = balanceSeries;
        final last = series.lastOrNull ?? balance;
        final range = series.isEmpty
            ? 0.0
            : series.reduce(math.max) - series.reduce(math.min);
        final line = picture(
          WidgetDrawing.balance(
            series,
            colours.error,
            colours.data,
            colours.sub,
            (value) => axisAmount(value, compact: range >= 1000),
          ),
          description: 'Running balance, latest ${amount(last, exact: true)}',
          width: double.infinity,
          height: double.infinity,
        );
        return narrow
            ? line
            : stack([
                Expanded(child: line),
                if (ih >= 112)
                  horizontal([
                    Expanded(
                      child: type(
                        DateFormat.MMMd().format(
                          datesAgo(math.max(0, series.length - 1)),
                        ),
                        size: 10,
                        color: colours.sub,
                      ),
                    ),
                    type(
                      DateFormat.MMMd().format(chartDate),
                      size: 10,
                      color: colours.sub,
                    ),
                  ], spacing: 4),
                if (r >= 3)
                  row(
                    'Latest',
                    amount(last, exact: true),
                    abbreviated: amount(last, abbreviated: true),
                  ),
              ], spacing: 4);
      default:
        final offset = DateTime(chartDate.year, chartDate.month).weekday - 1;
        final month = DateFormat.MMMM().format(chartDate);
        final chart = picture(
          WidgetDrawing.heat(heatValues, offset, roles.data, roles.surface2, [
            for (var i = 0; i < 7; i++)
              DateFormat.E().format(DateTime(2026, 12, 7 + i)),
          ], colours.sub),
          description:
              '$month spending by day. Spending scale from low to high.',
          width: double.infinity,
          height: double.infinity,
        );
        return narrow || ih < 112
            ? chart
            : stack([
                Expanded(child: chart),
                horizontal([
                  Expanded(child: type(month, size: 10, color: colours.sub)),
                  legend('Low', Color.lerp(roles.surface2, roles.data, .22)!),
                  legend('High', roles.data),
                ], spacing: 6),
              ], spacing: 3);
    }
  }

  Widget legend(String value, Color color) => horizontal([
    Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
    type(value, size: 10, color: colours.sub),
  ], spacing: 3);
}

/// The same normalized drawings are used by WidgetV7Layout on Android.
class _CornerArt extends CustomPainter {
  const _CornerArt(this.kind, this.color, this.radius);
  final WidgetMiniatureKind kind;
  final Color color;
  final double radius;
  @override
  void paint(Canvas c, Size size) {
    c.save();
    c.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
    );
    final unit = math.min(size.height, size.width) / 100;
    c.translate(size.width - 100 * unit, size.height - 100 * unit);
    c.scale(unit);
    final p = Paint()..color = color.withValues(alpha: .13);
    if (kind.name == 'money') {
      c.translate(58, 47);
      c.rotate(-.21);
      final slip = Path()
        ..moveTo(0, 0)
        ..lineTo(39, 0)
        ..lineTo(39, 62);
      for (int i = 3; i >= 0; i--) {
        slip.lineTo(i * 10.0 + 5, 57);
        slip.lineTo(i * 10.0, 62);
      }
      c.drawPath(slip..close(), p);
      for (int i = 0; i < 4; i++) {
        c.drawRect(Rect.fromLTWH(6, 10 + i * 8, i == 3 ? 14 : 27, 2), p);
      }
      c.drawCircle(const Offset(-4, 33), 13, p);
      c.drawCircle(
        const Offset(-4, 33),
        9,
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    } else if (kind.name == 'graph') {
      for (int i = 0; i < 6; i++) {
        final y = [96, 82, 87, 67, 73, 48][i].toDouble();
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(18 + i * 14, y, 29 + i * 14, 107),
            const Radius.circular(4),
          ),
          p,
        );
      }
      c.drawCircle(const Offset(86, 41), 6, p);
    } else if (kind.name == 'nudge') {
      c.drawCircle(const Offset(74, 74), 21, p);
      for (int i = 0; i < 2; i++) {
        c.drawOval(Rect.fromLTWH(-34 + i * 70, 80 - i * 9, 145, 65), p);
      }
      c.translate(74, 74);
      for (int i = 0; i < 12; i++) {
        c.rotate(math.pi / 6);
        c.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(-1.5, -34, 3, 8),
            const Radius.circular(2),
          ),
          p,
        );
      }
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_CornerArt old) =>
      old.kind != kind || old.color != color || old.radius != radius;
}
