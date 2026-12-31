import 'package:flutter/material.dart';

/// The vertical rail between route nodes: a dotted line, one 1px dot every
/// 3px, in the caller's ink.
///
/// It is the ROUTE language the horizontal [RouteStrip] uses, turned upright,
/// and the same rhythm as a leader row's dots — one motif doing three jobs.
/// The line is a painter rather than a border because a border draws a solid
/// rule: the dots ARE the meaning (a route is a sequence of places, not a
/// divider).
///
/// Fills whatever height its parent gives it (the route and the log both put
/// it inside an [Expanded]), so the rail matches the row it runs beside.
class RouteRailLine extends StatelessWidget {
  const RouteRailLine({
    super.key,
    required this.color,
    this.aheadColor,
    this.splitAt,
    this.dotDiameter = 1,
    this.gap = 3,
    this.drawAbove = true,
    this.drawBelow = true,
  });

  /// The dots' colour above [splitAt]: primary for a reached leg, outline for
  /// one still ahead.
  final Color color;

  /// The dots' colour below [splitAt]. Null keeps one colour down the box.
  final Color? aheadColor;

  /// Where the line changes colour, measured from the box's top. Null keeps
  /// [color] the whole way.
  final double? splitAt;

  /// Dot diameter in logical pixels; 1 is a hairline dot, 2 a route bead.
  final double dotDiameter;

  /// Empty space between dots, so 1px dot + 3px gap is a 4px pitch.
  final double gap;

  /// Whether the line is drawn above/below [splitAt]. The route starts at the
  /// origin and ends at the destination, so those two ends are switched off.
  final bool drawAbove;
  final bool drawBelow;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: RouteRailPainter(
      color: color,
      aheadColor: aheadColor,
      splitAt: splitAt,
      dotDiameter: dotDiameter,
      gap: gap,
      drawAbove: drawAbove,
      drawBelow: drawBelow,
    ),
  );
}

/// Paints the dots down the middle of [RouteRailLine]'s box.
class RouteRailPainter extends CustomPainter {
  const RouteRailPainter({
    required this.color,
    this.aheadColor,
    this.splitAt,
    this.dotDiameter = 1,
    this.gap = 3,
    this.drawAbove = true,
    this.drawBelow = true,
  });

  final Color color;

  /// The colour below [splitAt]; null paints [color] all the way down.
  final Color? aheadColor;

  /// The y where the dots change from [color] to [aheadColor].
  final double? splitAt;

  /// Dot diameter in logical pixels; 1 is a hairline dot.
  final double dotDiameter;

  /// Empty space between dots, so 1px dot + 3px gap is a 4px pitch.
  final double gap;

  /// Whether to paint above/below [splitAt].
  final bool drawAbove;
  final bool drawBelow;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final ahead = Paint()..color = aheadColor ?? color;
    final x = size.width / 2;
    final step = dotDiameter + gap;
    if (step <= 0) return;
    // Start half a dot in so the first dot is not clipped by the top edge.
    for (var y = dotDiameter / 2; y <= size.height; y += step) {
      final isAbove = splitAt == null || y < splitAt!;
      if (isAbove ? !drawAbove : !drawBelow) continue;
      canvas.drawCircle(Offset(x, y), dotDiameter / 2, isAbove ? paint : ahead);
    }
  }

  @override
  bool shouldRepaint(RouteRailPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.aheadColor != aheadColor ||
      oldDelegate.splitAt != splitAt ||
      oldDelegate.dotDiameter != dotDiameter ||
      oldDelegate.gap != gap ||
      oldDelegate.drawAbove != drawAbove ||
      oldDelegate.drawBelow != drawBelow;
}
