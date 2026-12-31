import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'festival_calendar.dart';
export 'festival_calendar.dart';

class FestiveDay extends StatelessWidget {
  const FestiveDay({
    super.key,
    required this.occasion,
    required this.day,
    required this.style,
  });
  final Occasion? occasion;
  final String day;
  final TextStyle style;
  @override
  Widget build(BuildContext context) {
    final o = occasion;
    final text = Text(
      day,
      style: style.copyWith(
        fontSize: 44,
        letterSpacing: -1.8,
        fontWeight: FontWeight.w800,
      ),
    );
    if (o == null ||
        !const {
          Occasion.holi,
          Occasion.tihar,
          Occasion.christmas,
          Occasion.bloom,
          Occasion.love,
          Occasion.earth,
          Occasion.dashain,
          Occasion.newYear,
          Occasion.birthday,
        }.contains(o)) {
      return text;
    }
    return Padding(
      padding: EdgeInsets.only(
        top: 5,
        bottom: 4,
        right: o == Occasion.tihar ? 33 : 10,
        left: 3,
      ),
      child: CustomPaint(
        foregroundPainter: _Trim(
          o,
          Theme.of(context).brightness == Brightness.dark,
        ),
        child:
            o == Occasion.holi &&
                Theme.of(context).brightness == Brightness.light
            ? ShaderMask(
                blendMode: BlendMode.srcIn,
                shaderCallback: (r) => const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xff98368e),
                    Color(0xffdc3531),
                    Color(0xffb06600),
                    Color(0xff007d76),
                    Color(0xff483095),
                  ],
                ).createShader(r),
                child: text,
              )
            : text,
      ),
    );
  }
}

const _gold = Color(0xffffc539),
    _red = Color(0xffd9462f),
    _teal = Color(0xff00645a),
    _rose = Color(0xffda4986),
    _purple = Color(0xff7550b1),
    _ink = Color(0xff43372b);
const _mix = [_red, _gold, _teal, _rose, _purple];
void _flower(Canvas c, Offset p, double r, Color col) {
  final b = Paint()..color = col;
  for (int i = 0; i < 5; i++) {
    c.drawCircle(
      p + Offset.fromDirection(i * 2 * math.pi / 5, r * .56),
      r * .48,
      b,
    );
  }
  c.drawCircle(p, r * .34, b..color = _gold);
}

class _Trim extends CustomPainter {
  const _Trim(this.o, this.dark);
  final bool dark;
  final Occasion o;
  @override
  void paint(Canvas c, Size size) {
    final w = size.width, h = size.height;
    final p = Paint()..strokeCap = StrokeCap.round;
    void wire(Path path) {
      c.drawPath(
        path,
        p
          ..style = PaintingStyle.stroke
          ..color = dark ? const Color(0xffffdfa3) : _ink
          ..strokeWidth = 1.25,
      );
      p.style = PaintingStyle.fill;
    }

    if (o == Occasion.christmas) {
      final digits = w < 28 ? 1 : 2;
      for (int i = 0; i < digits; i++) {
        final x = i * w / digits + 1, y = h * .045;
        final cap = Path()
          ..moveTo(x, y + 4)
          ..quadraticBezierTo(x + 1, y - 3, x + w * .21, y - 2)
          ..quadraticBezierTo(x + w * .44, y - 4, x + w * .48, y + 4)
          ..quadraticBezierTo(x + w * .42, y + 8, x + w * .36, y + 5)
          ..quadraticBezierTo(x + w * .34, y + 9, x + w * .27, y + 5)
          ..quadraticBezierTo(x + w * .2, y + 2, x + w * .12, y + 6)
          ..quadraticBezierTo(x, y + 9, x, y + 4);
        c.drawPath(
          cap.shift(const Offset(0, 1.4)),
          p..color = const Color(0xff97c4d1),
        );
        c.drawPath(cap, p..color = Colors.white);
      }
      c.drawOval(Rect.fromLTWH(w - 5, 1, 12, 5), p..color = _teal);
      c.drawCircle(Offset(w, 6), 3, p..color = _red);
    } else if (o == Occasion.tihar) {
      final path = Path()
        ..moveTo(w * .86, 0)
        ..quadraticBezierTo(-3, -1, -3, 7)
        ..quadraticBezierTo(-7, 26, -2, h - .5);
      wire(path);
      for (final m in path.computeMetrics()) {
        for (double x = 1; x < m.length; x += 9) {
          final pos = m.getTangentForOffset(x)!.position;
          c.drawCircle(pos, 2.5, p..color = Colors.white);
          c.drawCircle(pos, 1.85, p..color = _mix[(x ~/ 7) % 5]);
        }
      }
      c.save();
      c.translate(8, 0);
      wire(
        Path()
          ..moveTo(w - 3, 5)
          ..lineTo(w + 21, 5)
          ..moveTo(w + 5, 5)
          ..lineTo(w + 1, 31)
          ..moveTo(w + 18, 5)
          ..lineTo(w + 14, 31),
      );
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(w - 2, 30, 20, 4),
          const Radius.circular(2),
        ),
        p..color = _red,
      );
      for (int j = 0; j < 5; j++) {
        c.drawCircle(
          Offset(w + 1 + j * 4.2, 5),
          2.8,
          p..color = j.isEven ? _gold : _rose,
        );
      }
      c.restore();
    } else if (o == Occasion.holi ||
        o == Occasion.newYear ||
        o == Occasion.birthday) {
      for (int i = 0; i < 22; i++) {
        final a = i * 2.4;
        c.drawCircle(
          Offset(
            w * .5 + (w / 2 + 4) * math.cos(a),
            h * .51 + (h * .49) * math.sin(a),
          ),
          i % 3 * .62 + 1,
          p..color = _mix[i % 5],
        );
      }
    } else if (o == Occasion.bloom ||
        o == Occasion.earth ||
        o == Occasion.love) {
      _flower(c, Offset(w - 1, 6), 7, o == Occasion.earth ? _teal : _rose);
      _flower(c, Offset(3, h - 6), 5, _red);
    } else {
      final x = w - 4;
      wire(
        Path()
          ..moveTo(x, 8)
          ..lineTo(x + 10, 29),
      );
      c.drawPath(
        Path()
          ..moveTo(x - 7, 5)
          ..lineTo(x + 4, -3)
          ..lineTo(x + 10, 9)
          ..lineTo(x, 16)
          ..close(),
        p..color = _red,
      );
      c.drawCircle(Offset(x + 1, 7), 3, p..color = _gold);
    }
  }

  @override
  bool shouldRepaint(_Trim old) => o != old.o || dark != old.dark;
}
