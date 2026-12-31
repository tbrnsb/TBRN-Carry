import 'dart:math' as math;

import 'package:flutter/material.dart';

class ValleyPainter extends CustomPainter {
  const ValleyPainter(
    this.sky,
    this.ink,
    this.primary, {
    this.ground,
    this.nightMode,
  });
  final Color sky, primary;
  final Color? ground;
  final bool? nightMode;
  final Color ink;
  @override
  void paint(Canvas canvas, Size size) {
    final night = nightMode ?? (sky.computeLuminance() < .27);
    final front =
        ground ??
        (night
            ? Color.lerp(sky, Colors.black, .69)!
            : Color.lerp(ink, primary, .24)!);
    final glow = night ? const Color(0xffffedbb) : const Color(0xffffb454);
    final tint = night ? primary : ink;
    final w = size.width, h = size.height;
    final brush = Paint();
    void dot(double x, double y, double r, Color color) =>
        canvas.drawCircle(Offset(x, y), r, brush..color = color);
    void box(double x, double y, double width, double height, Color c) =>
        canvas.drawRect(Rect.fromLTWH(x, y, width, height), brush..color = c);
    void layer(Color c, List<(double, double)> points) {
      final p = Path()..moveTo(0, h);
      for (final (x, y) in points) {
        p.lineTo(x * w, y * h);
      }
      canvas.drawPath(
        p
          ..lineTo(w, h)
          ..close(),
        brush..color = c,
      );
    }

    final radius = math.min(h * .125, w * .064);
    dot(.70 * w, .47 * h, radius, glow);
    if (night) {
      dot(.70 * w + radius * .39, .47 * h - radius * .27, radius * .88, sky);
      for (final (x, y) in const [
        (.27, .41),
        (.44, .34),
        (.52, .43),
        (.79, .30),
        (.60, .23),
        (.14, .51),
        (.89, .42),
      ]) {
        dot(x * w, y * h, 1, glow);
      }
    }
    layer(Color.lerp(sky, tint, night ? .19 : .23)!, const [
      (0, .55),
      (.11, .49),
      (.17, .53),
      (.29, .45),
      (.35, .51),
      (.39, .48),
      (.54, .62),
      (.69, .52),
      (.77, .55),
      (.88, .39),
      (.93, .48),
      (1, .42),
    ]);
    final ridge = Color.lerp(sky, tint, night ? .32 : .41)!;
    layer(ridge, const [
      (0, .62),
      (.12, .54),
      (.24, .64),
      (.31, .61),
      (.46, .43),
      (.49, .46),
      (.54, .365),
      (.62, .53),
      (.67, .55),
      (.75, .65),
      (.9, .55),
      (1, .59),
    ]);
    canvas.drawPath(
      Path()
        ..moveTo(.42 * w, .48 * h)
        ..lineTo(.46 * w, .43 * h)
        ..lineTo(.49 * w, .46 * h)
        ..lineTo(.54 * w, .365 * h)
        ..lineTo(.594 * w, .48 * h)
        ..lineTo(.54 * w, .414 * h)
        ..lineTo(.511 * w, .478 * h)
        ..lineTo(.48 * w, .49 * h)
        ..lineTo(.46 * w, .458 * h)
        ..close(),
      brush..color = Colors.white.withValues(alpha: night ? .56 : .85),
    );
    layer(Color.lerp(sky, front, .48)!, const [
      (0, .59),
      (.2, .69),
      (.34, .63),
      (.56, .72),
      (.64, .70),
      (.86, .57),
      (1, .51),
    ]);
    // The line follows a shallow catenary. Hang each cabin from the curve.
    double wire(double x) => h * (.35 + .5 * x - .22 * x * x);
    final line = Path()..moveTo(0, wire(0));
    for (var i = 1; i <= 60; i++) {
      line.lineTo(w * i / 60, wire(i / 60));
    }
    canvas.drawPath(
      line,
      Paint()
        ..color = ink.withValues(alpha: .74)
        ..strokeWidth = 1.2
        ..style = PaintingStyle.stroke,
    );
    for (final x in [.18, .39]) {
      final k = x == .18 ? 1.0 : .66;
      canvas.save();
      canvas.translate(x * w, wire(x));
      canvas.scale(k);
      box(-4, -1, 8, 2, ink);
      box(-1, 0, 2, 10, ink);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-13, 9, 26, 19),
          const Radius.circular(5),
        ),
        brush..color = front,
      );
      box(-10, 12, 9, 8, glow);
      box(1, 12, 9, 8, glow);
      box(-11, 7, 22, 3, front);
      canvas.restore();
    }
    for (var i = 0; i < 2; i++) {
      final c = i == 0 ? Color.lerp(sky, front, .73)! : front;
      final step = i == 0 ? 13.0 : 21.0;
      for (var j = 0; j * step < w; j++) {
        final left = j * step;
        final y =
            h *
            (.79 +
                i * .115 -
                .085 * math.cos(6 * left / w) -
                .05 * math.sin(5 * j + i));
        box(left, y, step + 1, h - y, c);
        box(left - 1, y - 2, step + 2, 3, c);
        if (j % 3 == 0) box(left + 3, y - 7, step / 2, 6, c);
        for (var b = 0; b < 3; b++) {
          if ((j + b) % 4 != 0) {
            box(
              left + 2 + step * b / 3,
              y + 4,
              step / 6,
              4,
              (night ? glow : sky).withValues(
                alpha: (j + b) % 3 == 0 ? .85 : .33,
              ),
            );
          }
        }
      }
    }
    final cx = w * .825, base = h * .815;
    for (var i = 0; i < 3; i++) {
      final y = base - i * 14, half = math.min(w * .105, 38.0) - i * 9;
      box(cx - half * .62, y - 5, half * 1.24, 17, front);
      for (final j in [-1, 0, 1]) {
        box(cx + j * half * .32 - 1.8, y + 1, 3.6, 6, glow);
      }
      canvas.drawPath(
        Path()
          ..moveTo(cx - half, y - 6)
          ..quadraticBezierTo(cx - half * .65, y - 1, cx, y - 17)
          ..quadraticBezierTo(cx + half * .65, y - 1, cx + half, y - 6)
          ..lineTo(cx + half - 5, y)
          ..lineTo(cx - half + 5, y)
          ..close(),
        brush..color = front,
      );
    }
    box(cx - 1, base - 55, 2, 12, front);
    dot(cx, base - 53, 2.3, front);
  }

  @override
  bool shouldRepaint(ValleyPainter old) =>
      old.sky != sky ||
      old.primary != primary ||
      old.ink != ink ||
      old.ground != ground ||
      old.nightMode != nightMode;
}
