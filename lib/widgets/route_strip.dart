import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// A compact horizontal route line: the origin dot, a dotted thread, the
/// destination dot, and the two place names under their ends.
///
/// The journeys motif, one row of it, for cards that state a trip rather than
/// walking it. No gestures, no logic: it paints the two ends the caller gives.
class RouteStrip extends StatelessWidget {
  const RouteStrip({
    super.key,
    required this.origin,
    required this.destination,
    this.color,
    this.lineColor,
    this.dotDiameter = 6,
    this.lineWidth = 1,
    this.hollowDestination = false,
    this.placeFirst = false,
    this.destinationStyle,
  });

  final String origin;
  final String destination;

  /// The thread colour. Defaults to AppTokens.primary — the accent IS the
  /// route line.
  final Color? color;

  /// The dotted line's colour. Defaults to [color]. The active journey's card
  /// passes the card outline so the ENDS read primary while the run between
  /// them stays a quiet dotted rule.
  final Color? lineColor;

  /// The diameter of the two end dots, in logical pixels.
  final double dotDiameter;

  /// The diameter of a dot in the dotted line between them.
  final double lineWidth;

  /// Draws the destination as a ring instead of a solid dot.
  ///
  /// The filled origin and hollow destination read as "from here, to there":
  /// the place being left is settled, the place being reached is still an
  /// outline. A list/summary route keeps both ends filled.
  final bool hollowDestination;

  /// Shows the route as a heading with a directional arrow.
  final bool placeFirst;
  final TextStyle? destinationStyle;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final threadColor = color ?? tokens.primary;

    if (placeFirst) {
      final title = destinationStyle ?? AppType.rowTitle(scheme);
      Widget place(String name) => Text(
        name,
        style: title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );

      return Semantics(
        label: '$origin to $destination',
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context);
            double widthOf(String name) {
              final painter = TextPainter(
                text: TextSpan(text: name, style: title),
                textDirection: Directionality.of(context),
                textScaler: scale,
              )..layout();
              final width = painter.width;
              painter.dispose();
              return width;
            }

            final arrow = Icon(
              Icons.arrow_forward_rounded,
              size: 22,
              color: threadColor,
            );
            if (widthOf(origin) + widthOf(destination) + 52 > box.maxWidth) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  place(origin),
                  Row(
                    children: [
                      arrow,
                      const SizedBox(width: 8),
                      Expanded(child: place(destination)),
                    ],
                  ),
                ],
              );
            }
            return Row(
              children: [
                place(origin),
                const SizedBox(width: 12),
                Expanded(
                  child: Divider(height: 2, thickness: 2, color: threadColor),
                ),
                Transform.translate(offset: const Offset(-5, 0), child: arrow),
                const SizedBox(width: 3),
                place(destination),
              ],
            );
          },
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // THE LINE: origin dot — dotted thread — destination dot. The dots are
        // the same 1px/3px rhythm the ledger leader uses, so a card's route
        // and a slip's price read as the same language.
        CustomPaint(
          size: Size(double.infinity, (dotDiameter + lineWidth).clamp(10, 14)),
          painter: _RouteLinePainter(
            color: threadColor,
            lineColor: lineColor ?? threadColor,
            dotSize: dotDiameter,
            lineWidth: lineWidth,
            hollowDestination: hollowDestination,
          ),
        ),
        const SizedBox(height: AppSpacing.xxs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                origin,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.meta(scheme),
              ),
            ),
            Flexible(
              child: Text(
                destination,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.meta(scheme),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Origin dot at the left edge, destination dot at the right edge, a dotted
/// thread spanning between.
class _RouteLinePainter extends CustomPainter {
  const _RouteLinePainter({
    required this.color,
    required this.lineColor,
    required this.dotSize,
    required this.lineWidth,
    required this.hollowDestination,
  });

  final Color color;
  final Color lineColor;
  final double dotSize;
  final double lineWidth;
  final bool hollowDestination;

  @override
  void paint(Canvas canvas, Size size) {
    final endPaint = Paint()..color = color;
    final linePaint = Paint()..color = lineColor;
    final radius = dotSize / 2;
    final cy = size.height / 2;

    // The two ends: one solid dot, one ring at the destination when the route
    // is stating a place still to be reached. Both sit one radius up from the
    // pitch dots so the thread reads as running BETWEEN them.
    canvas.drawCircle(Offset(radius, cy), radius, endPaint);
    if (hollowDestination) {
      const stroke = 1.5;
      canvas.drawCircle(
        Offset(size.width - radius, cy),
        radius - stroke / 2,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke,
      );
    } else {
      canvas.drawCircle(Offset(size.width - radius, cy), radius, endPaint);
    }

    // The thread: the leader's rhythm, inset to clear the two end dots. A dot
    // the line's own width, so 2dp reads as 2dp rather than as a faint smudge.
    const pitch = 6.0;
    var x = radius * 2 + pitch / 2;
    while (x + lineWidth / 2 <= size.width - radius * 2) {
      canvas.drawCircle(Offset(x, cy), lineWidth / 2, linePaint);
      x += pitch;
    }
  }

  @override
  bool shouldRepaint(_RouteLinePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.lineColor != lineColor ||
      oldDelegate.dotSize != dotSize ||
      oldDelegate.lineWidth != lineWidth ||
      oldDelegate.hollowDestination != hollowDestination;
}
