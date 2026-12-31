import 'package:flutter/material.dart';

import '../../theme/app_palettes.dart';
import '../../theme/app_theme.dart';
import '../../widgets/amount_text.dart';
import '../../widgets/app_motion.dart';

/// All papers print the same ledger snapshot. The printer owns motion and
/// sound, so changing the stock cannot emit a transaction or start a print.
class ReceiptLayout extends StatelessWidget {
  const ReceiptLayout({
    super.key,
    required this.palette,
    required this.paper,
    required this.ink,
    required this.netLabel,
    required this.net,
    required this.symbol,
    required this.entries,
    required this.through,
    required this.rows,
    required this.monthSwitcher,
  });
  final AppPalette? palette;
  final Color paper, ink;
  final String netLabel, symbol, entries, through;
  final double net;
  final List<(String, String)> rows;
  final Widget monthSwitcher;

  TextStyle get mono => TextStyle(
    fontFamily: 'monospace',
    fontFamilyFallback: const ['Bricolage'],
    fontSize: 13,
    color: ink,
    fontWeight: FontWeight.w600,
  );
  Color tint(double t) => Color.lerp(paper, ink, t)!;
  Widget stack(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: children,
  );
  Widget pad(Widget child, {double x = 0, double y = 0}) => Padding(
    padding: EdgeInsets.symmetric(horizontal: x, vertical: y),
    child: child,
  );
  Widget fit(
    String text, {
    TextStyle? style,
    Alignment alignment = Alignment.centerLeft,
  }) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: alignment,
    child: Text(text, style: style),
  );
  Widget rule([double weight = 1]) => ColoredBox(
    color: tint(.36),
    child: SizedBox(height: weight),
  );

  Widget _line((String, String) pair, {bool footer = false, Color? color}) {
    final style = mono.copyWith(
      color: color ?? ink,
      fontSize: footer ? 12 : 13,
      fontWeight: footer ? FontWeight.w400 : FontWeight.w600,
    );
    final label = fit(pair.$1, style: footer ? style : TextStyle(color: ink));
    final amount = fit(pair.$2, style: style, alignment: Alignment.centerRight);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(style.fontSize!);
        if (box.maxWidth <
            (pair.$1.length + pair.$2.length) * scale * .62 +
                (footer ? 16 : 24)) {
          return stack([label, if (footer) const SizedBox(height: 2), amount]);
        }
        return Row(
          children: [
            Expanded(flex: footer ? 4 : 5, child: label),
            const SizedBox(width: 8),
            Expanded(flex: footer ? 6 : 9, child: amount),
          ],
        );
      },
    );
  }

  Widget _sum(_Net placement, Color sumInk, Color labelInk) {
    final align = placement == _Net.flush || placement == _Net.right
        ? Alignment.centerRight
        : Alignment.centerLeft;
    Widget number(AmountRole role, Alignment alignment) => AppCountUp(
      value: net,
      builder: (value) => FittedBox(
        alignment: alignment,
        fit: BoxFit.scaleDown,
        child: AmountText(value, role: role, color: sumInk, symbol: symbol),
      ),
    );
    return LayoutBuilder(
      key: const ValueKey('summary-period-net'),
      builder: (context, bounds) {
        final scale = MediaQuery.textScalerOf(context).scale(13);
        final inline =
            placement == _Net.inline &&
            scale < 16 &&
            bounds.maxWidth >= 250 &&
            bounds.maxWidth >
                (netLabel.length +
                        symbol.length +
                        net.abs().truncate().toString().length +
                        5) *
                    scale *
                    .63;
        if (inline) {
          return Row(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bounds.maxWidth * .45),
                child: fit(netLabel),
              ),
              const SizedBox(width: 10),
              Expanded(child: number(AmountRole.card, Alignment.centerRight)),
            ],
          );
        }
        return stack([
          Align(
            alignment: placement == _Net.flush ? Alignment.centerLeft : align,
            child: Text(netLabel, style: TextStyle(color: labelInk)),
          ),
          SizedBox(height: palette == null ? 4 : 3),
          number(AmountRole.display, align),
        ]);
      },
    );
  }

  Widget _row(int index, _Rows style, Color primary, Color emphasis) {
    final entry = rows[index];
    final line = _line(entry);
    if (style == _Rows.plain || style == _Rows.ruled) return line;
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(13);
        // Preserve the amount as one unit. Give long labels and currency codes
        // the full line when they would collide with the printed column.
        if (scale > 16 ||
            box.maxWidth <
                (entry.$1.length + entry.$2.length) * scale * .62 + 32) {
          return line;
        }
        final label = fit(entry.$1);
        if (style == _Rows.margin) {
          return Row(
            children: [
              Expanded(flex: 4, child: label),
              Container(
                height: 23,
                width: 1,
                color: Color.lerp(paper, primary, .44),
              ),
              Expanded(
                flex: 7,
                child: fit(
                  entry.$2,
                  style: mono,
                  alignment: Alignment.centerRight,
                ),
              ),
            ],
          );
        }
        if (style == _Rows.signs) {
          final sign = entry.$2.startsWith('− ')
              ? '−'
              : entry.$2.startsWith('+ ') || index == 0
              ? '+'
              : '';
          final amount = entry.$2.replaceFirst(RegExp('^[−+] '), '');
          return Row(
            children: [
              Expanded(child: label),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .72),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (sign.isNotEmpty) ...[
                        Text(sign, style: mono.copyWith(color: emphasis)),
                        const SizedBox(width: 7),
                      ],
                      Text(amount, style: mono),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        final dot = style == _Rows.mark;
        const pastel = [
          Color(0xff4bb595),
          Color(0xffdd7497),
          Color(0xff9181de),
        ];
        return Row(
          children: [
            Container(
              height: dot ? 6 : 2,
              width: dot ? 6 : 11,
              decoration: BoxDecoration(
                color: dot ? pastel[index % pastel.length] : primary,
                shape: dot ? BoxShape.circle : BoxShape.rectangle,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: line),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final family = palette;
    final classic = family == null;
    final style = _Print.forPalette(family ?? AppPalette.generic);
    final cream = family == AppPalette.gruvbox && paper.computeLuminance() > .5;
    final primary = cream ? const Color(0xff995317) : scheme.primary;
    final accent = Color.lerp(primary, ink, .12)!;
    final emphasis = Color.lerp(ink, accent, .62)!;
    final soft = classic ? ink : tint(.82);
    Widget divider(_Rule rule) => SizedBox(
      height: 4,
      child: CustomPaint(
        painter: _DividerInk(
          rule,
          tint(rule == _Rule.line ? .28 : .49),
          accent,
        ),
      ),
    );
    Widget tear() => Padding(
      padding: const EdgeInsets.symmetric(vertical: 7.5),
      child: divider(_Rule.tear),
    );
    return DefaultTextStyle(
      style: AppType.meta(scheme).copyWith(color: ink),
      child: Padding(
        key: ValueKey('receipt-${family?.name ?? "classic"}'),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        child: stack([
          monthSwitcher,
          if (classic) ...[
            tear(),
            for (final (i, r) in rows.indexed) ...[
              if (i != 0) const SizedBox(height: 4),
              _line(r),
            ],
            tear(),
            _sum(_Net.left, ink, ink),
            tear(),
          ] else ...[
            divider(style.head),
            const SizedBox(height: 7),
            for (int i = 0; i < rows.length; i++) ...[
              if (i > 0 && style.lines == _Rows.ruled) rule(.5),
              pad(
                _row(
                  i,
                  style.lines,
                  style.lines == _Rows.margin ? accent : primary,
                  emphasis,
                ),
                y: style.lines == _Rows.margin ? 0 : 3,
              ),
            ],
            const SizedBox(height: 7),
            divider(style.sum),
            pad(
              _sum(style.net, style.inked ? emphasis : ink, soft),
              y: style.net == _Net.inline ? 15 : 9,
            ),
            divider(style.tail),
            const SizedBox(height: 8),
          ],
          _line((entries, through), footer: true, color: soft),
        ]),
      ),
    );
  }
}

/// Preserve imported stock colours and the original green-on-ivory option.
/// Gruvbox offers a light roll without changing its dark-only app palette.
class ReceiptColours {
  const ReceiptColours(this.paper, this.ink, [this.housing]);
  final Color paper, ink;
  final Color? housing;
  factory ReceiptColours.resolve(
    ColorScheme scheme, {
    required AppPalette? palette,
    bool imported = false,
    Color? customPaper,
    bool lightGruvbox = false,
  }) {
    if (imported) {
      final paper =
          customPaper ?? Color.lerp(scheme.surface, scheme.primary, .045)!;
      final ink = paper.computeLuminance() > .179
          ? const Color(0xff15191a)
          : const Color(0xfffffcf1);
      return ReceiptColours(paper, ink);
    }
    if (palette == null) {
      return const ReceiptColours(Color(0xfffffcf1), Color(0xff163531));
    }
    final cream = palette == AppPalette.gruvbox && lightGruvbox;
    final dark = !cream && scheme.brightness == Brightness.dark;
    final surface = cream ? const Color(0xffffedbf) : scheme.surface;
    final housing = cream ? const Color(0xff995317) : scheme.primary;
    return ReceiptColours(
      Color.lerp(surface, Colors.white, dark ? .135 : .58)!,
      Color.lerp(
        dark ? const Color(0xfffcf9f1) : const Color(0xff171918),
        housing,
        .14,
      )!,
      housing,
    );
  }
}

enum _Rule { none, line, tear, pair, dots, ends, tab }

enum _Rows { plain, margin, ruled, ticks, mark, signs }

enum _Net { left, right, flush, inline }

class _Print {
  const _Print(
    this.head,
    this.lines,
    this.sum,
    this.tail,
    this.net, {
    this.inked = false,
  });
  final _Rule head, sum, tail;
  final _Rows lines;
  final _Net net;
  final bool inked;
  static _Print forPalette(AppPalette palette) => switch (palette) {
    AppPalette.fieldbook => const _Print(
      _Rule.none,
      _Rows.margin,
      _Rule.line,
      _Rule.line,
      _Net.right,
      inked: true,
    ),
    AppPalette.generic => const _Print(
      _Rule.tear,
      _Rows.plain,
      _Rule.tear,
      _Rule.tear,
      _Net.left,
    ),
    AppPalette.solitude => const _Print(
      _Rule.line,
      _Rows.ruled,
      _Rule.line,
      _Rule.tear,
      _Net.inline,
    ),
    AppPalette.dot => const _Print(
      _Rule.dots,
      _Rows.plain,
      _Rule.dots,
      _Rule.dots,
      _Net.left,
    ),
    AppPalette.tokyonight => const _Print(
      _Rule.line,
      _Rows.ticks,
      _Rule.line,
      _Rule.tear,
      _Net.inline,
    ),
    AppPalette.nord => const _Print(
      _Rule.line,
      _Rows.plain,
      _Rule.ends,
      _Rule.line,
      _Net.left,
      inked: true,
    ),
    AppPalette.everforest => const _Print(
      _Rule.tear,
      _Rows.plain,
      _Rule.tab,
      _Rule.tear,
      _Net.left,
      inked: true,
    ),
    AppPalette.rosepine => const _Print(
      _Rule.tear,
      _Rows.ruled,
      _Rule.pair,
      _Rule.tear,
      _Net.flush,
      inked: true,
    ),
    AppPalette.catppuccin => const _Print(
      _Rule.tear,
      _Rows.mark,
      _Rule.line,
      _Rule.tear,
      _Net.left,
    ),
    AppPalette.gruvbox => const _Print(
      _Rule.tear,
      _Rows.signs,
      _Rule.pair,
      _Rule.tear,
      _Net.inline,
    ),
  };
}

class _DividerInk extends CustomPainter {
  const _DividerInk(this.rule, this.ink, this.accent);
  final _Rule rule;
  final Color ink, accent;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final pen = Paint()..color = ink;
    void line(double from, double to, double y, double thickness) =>
        canvas.drawRect(Rect.fromLTWH(from, y, to - from, thickness), pen);
    switch (rule) {
      case _Rule.none:
        break;
      case _Rule.line:
        line(0, w, 1.5, 1);
      case _Rule.tear:
      case _Rule.dots:
        final round = rule == _Rule.dots;
        final count = (w / (round ? 5 : 6)).round().clamp(2, 200);
        for (int i = 0; i < count; i++) {
          final x = 1.5 + (w - 3) * i / (count - 1);
          if (round) {
            canvas.drawCircle(Offset(x, 2), .85, pen);
          } else {
            line(x - 1.5, x + 1.5, 1.5, 1);
          }
        }
      case _Rule.pair:
        line(0, w, 0, 1.5);
        line(0, w, 3, .6);
      case _Rule.ends:
        line(0, w, 1.5, .75);
        pen.color = accent;
        line(0, 9, 1, 2);
        line(w - 9, w, 1, 2);
      case _Rule.tab:
        line(0, w, 1.5, .75);
        pen.color = accent;
        line(0, 31, 1, 2);
    }
  }

  @override
  bool shouldRepaint(_DividerInk old) =>
      old.rule != rule || old.ink != ink || old.accent != accent;
}
