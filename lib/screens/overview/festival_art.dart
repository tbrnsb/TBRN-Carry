import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'festival_calendar.dart';

part 'art_nepal.dart';
part 'art_valley.dart';
part 'art_world.dart';
part 'art_faith.dart';
part 'art_seasonal.dart';

/// Repaint only the illustration. No timer runs after the one shot ends.
class FestivalArt extends StatefulWidget {
  const FestivalArt({
    super.key,
    required this.event,
    required this.second,
    required this.sky,
    required this.ink,
    this.previewMidnight = false,
  });
  final Occasion event;
  final bool previewMidnight;

  static bool christmasMidnight(DateTime local) =>
      local.month == 12 &&
      local.day == 25 &&
      local.hour == 0 &&
      local.minute == 0;

  static Duration durationFor(Occasion event) =>
      Duration(milliseconds: event == Occasion.christmas ? 5400 : 1800);

  final bool second;
  final Color sky, ink;

  @override
  State<FestivalArt> createState() => _FestivalArtState();
}

class _FestivalArtState extends State<FestivalArt>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: FestivalArt.durationFor(widget.event),
  );
  bool? _enabled;
  bool _midnight = false;
  void _play() {
    _midnight =
        widget.event == Occasion.christmas &&
        (widget.previewMidnight ||
            FestivalArt.christmasMidnight(clock.now().toLocal()));
    _motion.duration = FestivalArt.durationFor(widget.event);
    _motion.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = AppMotion.enabled(context);
    if (enabled == _enabled) return;
    _enabled = enabled;
    if (enabled) {
      _play();
    } else {
      _motion.value = 1;
    }
  }

  @override
  void didUpdateWidget(FestivalArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_enabled == true &&
        (widget.event != oldWidget.event ||
            widget.second != oldWidget.second ||
            widget.previewMidnight != oldWidget.previewMidnight)) {
      _play();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final caption = widget.second ? widget.event.second : widget.event.first;
    final art = RepaintBoundary(
      child: CustomPaint(painter: _Print(widget, _motion, () => _midnight)),
    );
    if (_enabled != true) {
      return Semantics(image: true, label: caption, child: art);
    }
    return Semantics(
      button: true,
      label: 'Replay $caption',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _play,
        child: art,
      ),
    );
  }
}

CustomPainter stillArt(Occasion event, bool second, Color sky, Color ink) =>
    _Print(
      FestivalArt(event: event, second: second, sky: sky, ink: ink),
      const AlwaysStoppedAnimation(1.0),
      () => false,
    );

class _Print extends CustomPainter {
  _Print(this.spec, this.motion, this.midnight) : super(repaint: motion);
  final FestivalArt spec;
  final ValueGetter<bool> midnight;
  final Animation<double> motion;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Keep the plate proportional on phones. Wide cards bleed horizontally.
    final scale = math.max(size.height / 100, size.width / 360);
    canvas.translate((size.width - 360 * scale) / 2, 0);
    canvas.scale(scale, size.height / 100);
    final art = _Art(
      canvas,
      spec.sky,
      spec.ink,
      spec.second,
      motion.value,
      midnight(),
    );
    switch (spec.event) {
      case Occasion.christmas ||
          Occasion.fitr ||
          Occasion.adha ||
          Occasion.easter ||
          Occasion.diwali ||
          Occasion.hanukkah ||
          Occasion.kippur ||
          Occasion.vesak:
        art.faith(spec.event);
      case Occasion.carnival ||
          Occasion.halloween ||
          Occasion.muertos ||
          Occasion.thanksgiving ||
          Occasion.oktoberfest ||
          Occasion.patrick ||
          Occasion.autumn ||
          Occasion.love:
        art.seasonal(spec.event);
      case Occasion.newYear ||
          Occasion.nowruz ||
          Occasion.lunar ||
          Occasion.songkran ||
          Occasion.earth ||
          Occasion.workers ||
          Occasion.bloom ||
          Occasion.birthday:
        art.world(spec.event);
      default:
        art.nepal(spec.event);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Print old) =>
      spec.event != old.spec.event ||
      spec.second != old.spec.second ||
      spec.sky != old.spec.sky ||
      spec.ink != old.spec.ink ||
      motion != old.motion;
}

/// Artwork coordinates are in a 360 × 100 print. Pigments are RGB integers
/// or blended Colors. All output uses the same tiny canvas vocabulary.
class _Art {
  _Art(this.c, this.sky, this.ink, this.b, this.t, this.midnight);
  final Canvas c;
  final Color sky, ink;
  final paper = const Color(0xfffff7e5);
  final bool b, midnight;
  final double t;
  late final dark = sky.computeLuminance() < .3;
  final _brush = Paint()
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  Color color(Object v) => v is Color ? v : Color(0xff000000 | (v as int));
  Color mix(Object a, Object b, num f) =>
      Color.lerp(color(a), color(b), f.toDouble())!;
  Color fade(Object a, num opacity) =>
      color(a).withValues(alpha: opacity.toDouble().clamp(0, 1));
  Paint _solid(Object pigment) => _brush
    ..style = PaintingStyle.fill
    ..color = color(pigment);
  Paint _pen(Object pigment, num width) => _brush
    ..style = PaintingStyle.stroke
    ..strokeWidth = width.toDouble()
    ..color = color(pigment);
  Offset _p(num x, num y) => Offset(x.toDouble(), y.toDouble());
  void box(num x, num y, num w, num h, Object pigment, [num radius = 0]) {
    final r = Rect.fromLTWH(
      x.toDouble(),
      y.toDouble(),
      w.toDouble(),
      h.toDouble(),
    );
    if (radius == 0) {
      c.drawRect(r, _solid(pigment));
    } else {
      c.drawRRect(
        RRect.fromRectAndRadius(r, Radius.circular(radius.toDouble())),
        _solid(pigment),
      );
    }
  }

  void dot(num x, num y, num r, Object pigment) =>
      c.drawCircle(_p(x, y), r.toDouble(), _solid(pigment));
  void oval(num x, num y, num rx, num ry, Object pigment) => c.drawOval(
    Rect.fromCenter(center: _p(x, y), width: rx * 2.0, height: ry * 2.0),
    _solid(pigment),
  );
  void line(num x, num y, num u, num v, Object pigment, [num width = 1]) =>
      c.drawLine(_p(x, y), _p(u, v), _pen(pigment, width));
  void poly(List<num> xy, Object pigment) {
    final path = Path()..moveTo(xy[0].toDouble(), xy[1].toDouble());
    for (int i = 2; i < xy.length; i += 2) {
      path.lineTo(xy[i].toDouble(), xy[i + 1].toDouble());
    }
    fill(path..close(), pigment);
  }

  void fill(Path path, Object pigment) => c.drawPath(path, _solid(pigment));
  void stroke(Path path, Object pigment, [num width = 1]) =>
      c.drawPath(path, _pen(pigment, width));
  void at(num x, num y, num scale, VoidCallback draw, [num rotation = 0]) {
    c.save();
    c.translate(x.toDouble(), y.toDouble());
    c.scale(scale.toDouble());
    if (rotation != 0) c.rotate(rotation.toDouble());
    draw();
    c.restore();
  }

  void wash(Object horizon) {
    const rect = Rect.fromLTWH(-20, 0, 400, 100);
    c.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [sky, color(horizon)],
        ).createShader(rect),
    );
  }
}
