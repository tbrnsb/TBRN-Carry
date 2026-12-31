import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_palettes.dart';

/// A live 16:9 miniature of a palette's dark variant.
///
/// Drawn from the same [AppPalettes.darkFor] roles the app paints with, so a
/// swatch cannot drift from the theme it advertises: the page, the raised card,
/// the accent pill and the seven-point chart line are the real colours. The
/// whole thing is one fixed 320x180 canvas scaled by a [FittedBox], which is
/// what makes the miniature "scale as one canvas" instead of re-laying itself
/// out at every width.
///
/// The internals are excluded from semantics: the surrounding card states the
/// palette and that this is a dark preview, and seven decorative shapes are
/// noise to a screen reader.
class ThemeMiniature extends StatelessWidget {
  const ThemeMiniature({super.key, required this.palette});

  final AppPalette palette;

  @override
  Widget build(BuildContext context) {
    final spec = AppPalettes.darkFor(palette);

    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: 320,
        height: 180,
        // The miniature is a canvas, not body copy: the user's text scale must
        // not re-lay it out. The FittedBox scales the whole drawing instead.
        child: MediaQuery.withNoTextScaling(
          child: ExcludeSemantics(
            child: Stack(
              children: [
                Positioned.fill(child: ColoredBox(color: spec.background)),
                // The accent pill: one solid primary stroke and a quiet second.
                Positioned(
                  left: 16,
                  top: 14,
                  child: Container(
                    width: 54,
                    height: 18,
                    decoration: BoxDecoration(
                      color: spec.primary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Positioned(
                  left: 78,
                  top: 14,
                  child: Container(
                    width: 26,
                    height: 18,
                    decoration: BoxDecoration(
                      color: spec.surfaceHigh,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: spec.outlineSoft),
                    ),
                  ),
                ),
                // The raised balance card.
                Positioned(
                  left: 16,
                  right: 16,
                  top: 44,
                  bottom: 16,
                  child: Container(
                    decoration: BoxDecoration(
                      color: spec.surfaceLow,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: spec.outlineSoft),
                    ),
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Balance',
                                style: TextStyle(
                                  fontSize: 9,
                                  height: 1.1,
                                  color: spec.secondary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Rs 24,800',
                                style: TextStyle(
                                  fontSize: 21,
                                  height: 1.05,
                                  fontWeight: FontWeight.w700,
                                  color: spec.onSurface,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                'This week',
                                style: TextStyle(
                                  fontSize: 8,
                                  height: 1.1,
                                  color: spec.secondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 124,
                          child: CustomPaint(
                            painter: _MiniChartPainter(
                              color: spec.primary,
                              accent: spec.surfaceHighest,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Seven points, joined by a round-capped line — the dashboard chart, reduced
/// to the one shape that says "this is a chart".
class _MiniChartPainter extends CustomPainter {
  const _MiniChartPainter({required this.color, required this.accent});

  final Color color;
  final Color accent;

  static const List<double> _levels = [
    0.62,
    0.38,
    0.55,
    0.30,
    0.48,
    0.20,
    0.34,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final grid = Paint()
      ..color = accent
      ..strokeWidth = 1;
    for (var i = 0; i < 3; i++) {
      final y = size.height * (0.18 + i * 0.32);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    for (var i = 0; i < _levels.length; i++) {
      final x = size.width * i / (_levels.length - 1);
      final y = size.height * _levels[i];
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(path, line);

    final dot = Paint()..color = color;
    final lastX = size.width;
    final lastY = size.height * _levels.last;
    canvas.drawCircle(Offset(lastX, lastY), 2.6, dot);
  }

  @override
  bool shouldRepaint(_MiniChartPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.accent != accent;
}
