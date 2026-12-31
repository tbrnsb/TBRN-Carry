import '../../widgets/valley_painter.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'occasion.dart';
import '../../models/island.dart';
import 'festival_art.dart';

/// A low, two-colour panorama. Its position is independent of the height
/// of the amount, so a long currency string never lands on the ridgeline.
class FieldbookCover extends StatelessWidget {
  const FieldbookCover({
    super.key,
    required this.child,
    required this.footer,
    this.occasion,
    this.scene,
    this.second = false,
    this.previewMidnight = false,
    this.scenery = 'mountains',
    this.hour,
  });
  final String scenery;
  final int? hour;
  final Occasion? occasion;
  final IslandScene? scene;
  final bool second, previewMidnight;
  static Color paper(
    ColorScheme scheme,
    Occasion? event,
    bool second, [
    IslandScene? scene,
  ]) {
    if (event == null && scene == null) return scheme.primaryContainer;
    if (scene != null) return scene.skyFor(scheme);
    final pigment = Color(second ? event!.secondSky : event!.sky);
    if (scheme.brightness == Brightness.light) return pigment;
    final hsl = HSLColor.fromColor(pigment);
    return Color.lerp(
      const Color(0xff10181e),
      hsl.withSaturation(.48).withLightness(.22).toColor(),
      .72,
    )!;
  }

  static Color lettering(
    ColorScheme scheme,
    Occasion? event,
    bool second, [
    IslandScene? scene,
  ]) {
    final bg = paper(scheme, event, second, scene);
    final ink = scheme.onPrimaryContainer;
    final x = bg.computeLuminance() + .05, y = ink.computeLuminance() + .05;
    if (math.max(x, y) / math.min(x, y) >= 4.5) return ink;
    return x > .229 ? const Color(0xff101e24) : const Color(0xfffdfaf1);
  }

  final Widget child;
  final Widget? footer;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sky = paper(scheme, occasion, second, scene);
    final ridge = scene?.footerFor(scheme) ?? silhouette(scheme);
    return _cover(context, scheme, sky, ridge);
  }

  static Color silhouette(ColorScheme scheme) =>
      (scheme.brightness == Brightness.dark
      ? scheme.surfaceContainerLowest
      : Color.alphaBlend(
          scheme.primary.withValues(alpha: .32),
          scheme.onSurface,
        ));
  Widget _cover(
    BuildContext context,
    ColorScheme scheme,
    Color sky,
    Color ridge,
  ) {
    final strip = const {'harbour', 'mill', 'valley'}.contains(scenery)
        ? 88.0
        : scenery == 'mountains-cycle'
        ? 68.0
        : 52.0;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: sky,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 13, 14, 6),
              child: child,
            ),
            if (scene != null)
              AspectRatio(aspectRatio: 3.6, child: IslandArtwork(scene!))
            else if (occasion == null)
              ExcludeSemantics(
                child: SizedBox(
                  height: strip,
                  child: AnimatedSwitcher(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 480),
                    child: CustomPaint(
                      size: Size(double.infinity, strip),
                      key: ValueKey((
                        scenery == 'mountains' ? null : hour,
                        scenery,
                      )),
                      painter: PassPainter(
                        sky,
                        ridge,
                        scheme.tertiary,
                        scenery: scenery,
                        hour: hour,
                      ),
                    ),
                  ),
                ),
              )
            else
              LayoutBuilder(
                builder: (_, bounds) => SizedBox(
                  height: (bounds.maxWidth / 3.6).clamp(78.0, 145.0),
                  child: FestivalArt(
                    event: occasion!,
                    previewMidnight: previewMidnight,
                    second: second,
                    sky: sky,
                    ink: ridge,
                  ),
                ),
              ),
            if (footer != null)
              ColoredBox(
                color: ridge,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 6, 18, 16),
                  child: footer,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Color footerInk(BuildContext context, [IslandScene? scene]) {
    final scheme = Theme.of(context).colorScheme;
    final ridge = scene?.footerFor(scheme) ?? silhouette(scheme);
    return ridge.computeLuminance() > .179 ? Colors.black : Colors.white;
  }
}

class PassPainter extends CustomPainter {
  static const sunriseHour = 6;
  static const sunsetHour = 19;
  static bool isNight(int hour) => hour < sunriseHour || hour >= sunsetHour;

  const PassPainter(
    this.sky,
    this.ink,
    this.blue, {
    this.scenery = 'mountains',
    this.hour,
  });
  final String scenery;
  final int? hour;
  final Color sky, ink, blue;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width, h = size.height;
    final paint = Paint()..isAntiAlias = true;
    // Keep the classic mountain cutout and low sun in the same position
    // across Overview, its settings thumbnail and the launcher widget.
    final classic = scenery == 'mountains';
    final time = classic ? null : hour;
    final night = time == null ? sky.computeLuminance() < .3 : isNight(time);
    if (scenery == 'valley') {
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.scale(w / 360, h / 108);
      canvas.translate(0, -36);
      final twilight = night
          ? Color.lerp(sky, const Color(0xff253952), .85)!
          : sky;
      final rect = const Rect.fromLTWH(0, 36, 360, 108);
      canvas.drawRect(
        rect,
        paint
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [sky, twilight, twilight],
            stops: const [0, .36, 1],
          ).createShader(rect),
      );
      ValleyPainter(
        twilight,
        sky.computeLuminance() < .27 ? Colors.white : ink,
        blue,
        ground: ink,
        nightMode: night,
      ).paint(canvas, const Size(360, 144));
      canvas.drawRect(
        const Rect.fromLTWH(0, 141, 360, 4),
        Paint()..color = ink,
      );
      canvas.restore();
      return;
    }
    final progress = time == null
        ? .83
        : (night ? ((time + 5) % 24) / 11 : (time - 6) / 13);
    final cycle = scenery == 'mountains-cycle';
    final sun = classic
        ? Offset(w * .8, h * .34)
        : Offset(
            w * (.14 + .72 * progress),
            h *
                (cycle
                    ? .32 - .105 * math.sin(progress * math.pi)
                    : .52 - .24 * math.sin(progress * math.pi)),
          );
    final glow = night
        ? const Color(0xffeff4ff)
        : classic
        ? const Color(0xffffbd6c)
        : const Color(0xffffb45c);
    if (time != null) {
      final tone = night
          ? const Color(0xff243263)
          : Color.lerp(
              const Color(0xffff964a),
              const Color(0xffffe7a3),
              math.sin(progress * math.pi),
            )!;
      final rect = Offset.zero & size;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              sky,
              if (night && cycle) Color.lerp(sky, tone, .68)!,
              tone.withValues(alpha: night ? .92 : .58),
            ],
          ).createShader(rect),
      );
      if (night) {
        for (int i = 0; i < 19; i++) {
          canvas.drawCircle(
            Offset((i * 73.0) % w, h * (.15 + (.27 * i) % .36)),
            .95,
            paint..color = Colors.white70,
          );
        }
      }
    }
    final radius = math.min(
      h *
          (classic
              ? .245
              : cycle
              ? .166
              : .197),
      w * .07,
    );
    if (night) {
      // Cut out the crescent so the actual theme sky shows through.
      final moon = Path.combine(
        PathOperation.difference,
        Path()..addOval(Rect.fromCircle(center: sun, radius: radius)),
        Path()..addOval(
          Rect.fromCircle(
            center: sun + Offset(radius * .43, -radius * .18),
            radius: radius * .82,
          ),
        ),
      );
      canvas.drawPath(moon, paint..color = glow);
    } else {
      canvas.drawCircle(sun, radius, paint..color = glow);
    }
    if (scenery == 'mill' || scenery == 'harbour') {
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.scale(w / 360, h / 100);
      _horizon(canvas, glow, night, progress, sun.dx / w * 360);
      canvas.restore();
      return;
    }
    if (scenery == 'dots' || scenery == 'forest') {
      final landscape = _Landscape(canvas, size, sky, ink, glow, night);
      if (scenery == 'dots') {
        landscape.city();
      } else {
        landscape.lake(sun.dx);
      }
      return;
    }

    // Reserve the upper sky for the sun and moon. The high peak used to
    // cover the moon at night and the whole sun on parts of the afternoon.
    canvas.save();
    if (cycle) {
      canvas.translate(0, h * .24);
      canvas.scale(1, .76);
    }
    void layer(Color color, List<(double, double)> pts) {
      final p = Path()..moveTo(0, h + 1);
      for (final (x, y) in pts) {
        p.lineTo(x * w, y * h);
      }
      p.lineTo(w, h + 1);
      p.close();
      canvas.drawPath(p, paint..color = color);
    }

    // Against near-black sky and paper, lift the distant ridges just
    // enough to keep all four silhouettes separate.
    final haze = night && cycle
        ? Color.lerp(sky, const Color(0xff617393), .62)!
        : classic && night
        ? Color.lerp(sky, glow, .26)!
        : sky;
    layer(
      classic ? Color.lerp(haze, ink, .25)! : Color.lerp(haze, blue, .32)!,
      const [
        (0, .48),
        (.08, .4),
        (.13, .49),
        (.24, .2),
        (.28, .35),
        (.32, .28),
        (.43, .55),
        (.55, .43),
        (.67, .6),
        (.73, .37),
        (.8, .54),
        (.9, .32),
        (1, .08),
      ],
    );
    layer(Color.lerp(haze, ink, .52)!, const [
      (0, .36),
      (.07, .52),
      (.12, .47),
      (.24, .64),
      (.32, .56),
      (.42, .7),
      (.53, .37),
      (.56, .4),
      (.61, .18),
      (.63, .21),
      (.67, .03),
      (.75, .45),
      (.8, .56),
      (.85, .48),
      (.93, .67),
      (1, .29),
    ]);
    final snow = Path()
      ..moveTo(w * .61, h * .18)
      ..lineTo(w * .63, h * .21)
      ..lineTo(w * .67, h * .03)
      ..lineTo(w * .715, h * .266)
      ..lineTo(w * .67, h * .17)
      ..lineTo(w * .662, h * .29)
      ..lineTo(w * .65, h * .22)
      ..lineTo(w * .625, h * .33)
      ..close();
    canvas.drawPath(snow, paint..color = Color.lerp(sky, Colors.white, .76)!);
    layer(Color.lerp(haze, ink, .75)!, const [
      (0, .65),
      (.12, .68),
      (.23, .54),
      (.4, .76),
      (.57, .62),
      (.66, .68),
      (.75, .52),
      (.88, .72),
      (1, .58),
    ]);
    layer(ink, const [
      (0, .6),
      (.07, .65),
      (.19, .8),
      (.26, .76),
      (.39, .89),
      (.52, .8),
      (.66, .87),
      (.77, .78),
      (.92, .56),
      (1, .48),
    ]);
    canvas.restore();
  }

  void _horizon(
    Canvas canvas,
    Color glow,
    bool night,
    double phase,
    double sun,
  ) {
    final brush = Paint();
    final haze = Color.lerp(night ? const Color(0xff465c8c) : sky, ink, .43)!;
    final mid = Color.lerp(haze, ink, .46)!;
    void shape(Color color, Path path) =>
        canvas.drawPath(path..close(), brush..color = color);
    void box(double x, double y, double w, double h, Color color) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), brush..color = color);
    shape(
      haze,
      Path()
        ..moveTo(0, 50)
        ..quadraticBezierTo(40, 27, 90, 54)
        ..cubicTo(190, 86, 230, 27, 300, 45)
        ..lineTo(360, 32)
        ..lineTo(360, 100)
        ..lineTo(0, 100),
    );
    if (scenery == 'harbour') {
      box(0, 59, 360, 41, mid);
      for (var i = 0; i < 8; i++) {
        final len = 4.0 + 2 * i;
        box(
          sun - len / 2 + math.sin(i * 4) * 4,
          61 + i * 3,
          len,
          1,
          glow.withValues(alpha: .7 - i * .07),
        );
      }
      // The harbour walls, lighthouse, lantern room and roof form one silhouette.
      shape(
        ink,
        Path()
          ..moveTo(0, 65)
          ..lineTo(69, 63)
          ..lineTo(107, 74)
          ..lineTo(146, 77)
          ..lineTo(172, 85)
          ..lineTo(360, 97)
          ..lineTo(360, 100)
          ..lineTo(0, 100),
      );
      shape(
        ink,
        Path()
          ..moveTo(56, 67)
          ..lineTo(62, 29)
          ..lineTo(72, 29)
          ..lineTo(78, 67),
      );
      box(58, 27, 18, 3, ink);
      box(60, 16, 14, 11, ink);
      box(62, 18, 10, 7, glow);
      box(66, 17, 1.6, 9, ink);
      shape(
        ink,
        Path()
          ..moveTo(56, 16)
          ..lineTo(67, 8)
          ..lineTo(78, 16),
      );
      for (var i = 0; i < 3; i++) {
        box(65, 34.0 + i * 10, 4, 5, glow);
      }
      for (final x in [218.0, 292.0]) {
        final y = x == 218 ? 80.0 : 69.0;
        canvas.save();
        canvas.translate(x, y);
        canvas.scale(x == 218 ? 1 : .62);
        shape(
          ink,
          Path()
            ..moveTo(-21, 0)
            ..lineTo(19, 0)
            ..lineTo(14, 6)
            ..lineTo(-14, 6),
        );
        box(-1, -32, 1.6, 33, ink);
        shape(
          Color.lerp(sky, glow, .7)!,
          Path()
            ..moveTo(-3, -30)
            ..lineTo(-17, -4)
            ..lineTo(-3, -4),
        );
        shape(
          haze,
          Path()
            ..moveTo(2, -26)
            ..lineTo(14, -4)
            ..lineTo(2, -4),
        );
        canvas.restore();
      }
    } else {
      shape(
        mid,
        Path()
          ..moveTo(0, 46)
          ..cubicTo(135, 30, 156, 95, 360, 56)
          ..lineTo(360, 100)
          ..lineTo(0, 100),
      );
      for (final x in [88.0, 243.0, 306.0]) {
        canvas.save();
        canvas.translate(x, x == 88 ? 37 : 56);
        canvas.scale(
          x == 88
              ? 1.0
              : x == 243
              ? 0.52
              : 0.36,
        );
        shape(
          ink,
          Path()
            ..moveTo(-9, 0)
            ..lineTo(9, 0)
            ..lineTo(17, 45)
            ..lineTo(-17, 45),
        );
        shape(
          ink,
          Path()
            ..moveTo(-14, 1)
            ..lineTo(0, -13)
            ..lineTo(14, 1),
        );
        box(-3, 28, 6, 12, glow);
        canvas.rotate(.23 + phase * math.pi + x * .011);
        for (int j = 0; j < 4; j++) {
          canvas.rotate(math.pi / 2);
          box(-1, -30, 2, 30, ink);
          box(1, -30, 6, 20, ink);
        }
        canvas.drawCircle(Offset.zero, 3.5, brush..color = glow);
        canvas.restore();
      }
      shape(
        ink,
        Path()
          ..moveTo(0, 85)
          ..quadraticBezierTo(100, 59, 200, 85)
          ..quadraticBezierTo(290, 68, 360, 74)
          ..lineTo(360, 100)
          ..lineTo(0, 100),
      );
      for (int j = 0; j < 4; j++) {
        canvas.drawPath(
          Path()
            ..moveTo(10 + j * 26, 95)
            ..quadraticBezierTo(90, 76, 148, 87),
          Paint()
            ..color = mid
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(PassPainter old) =>
      old.scenery != scenery ||
      (scenery != 'mountains' && old.hour != hour) ||
      old.sky != sky ||
      old.ink != ink ||
      old.blue != blue;
}

// Both panoramas are drawn in the same narrow strip as the original peak.
// Scale buildings and trees by the shorter dimension to keep a natural
// silhouette on the launcher widget and in the tiny scenery thumbnails.
class _Landscape {
  _Landscape(this.canvas, Size size, this.sky, this.ink, this.glow, this.night)
    : w = size.width,
      h = size.height,
      u = math.min(size.height, size.width * .32);
  final Canvas canvas;
  final double w, h, u;
  final Color sky, ink, glow;
  final bool night;
  final brush = Paint();
  late final mist = night ? Color.lerp(sky, glow, .32)! : sky;
  Color shade(double depth) => Color.lerp(mist, ink, depth)!;
  void block(double x, double y, double width, double height, Color color) =>
      canvas.drawRect(Rect.fromLTWH(x, y, width, height), brush..color = color);
  void fill(Path path, Color color) =>
      canvas.drawPath(path, brush..color = color);

  void lake(double sunX) {
    // A gap between the two slopes opens onto the water.
    fill(
      Path()
        ..moveTo(0, h * .30)
        ..cubicTo(w * .18, h * .25, w * .23, h * .74, w * .44, h * .58)
        ..cubicTo(w * .61, h * .44, w * .76, h * .18, w, h * .42)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      shade(.24),
    );
    fill(
      Path()
        ..moveTo(0, h * .33)
        ..cubicTo(w * .26, h * .43, w * .30, h * .83, w * .57, h * .63)
        ..quadraticBezierTo(w * .85, h * .30, w, h * .35)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      shade(.48),
    );
    final water = h * .71;
    block(0, water, w, h - water, Color.lerp(mist, glow, night ? .12 : .22)!);
    for (int i = 0; i < 5; i++) {
      final length = u * (.38 - .048 * i);
      final x = sunX - length / 2 + math.sin(2 * i) * u * .07;
      block(
        x.clamp(0.0, w - length),
        water + u * (.02 + i * .043),
        length,
        u * .023,
        glow,
      );
    }
    void trees(List<(double, double)> trees, double base, Color color) {
      final p = Path();
      for (final (x, scale) in trees) {
        final t = u * scale;
        for (int n = 0; n < 3; n++) {
          final y = base - t * (1 - .255 * n);
          final r = t * (.13 + n * .039);
          p
            ..moveTo(w * x, y)
            ..lineTo(w * x + r, y + t * .425)
            ..lineTo(w * x - r, y + t * .425)
            ..close();
        }
        block(w * x - t * .022, base - t * .24, t * .044, t * .26, color);
      }
      fill(p, color);
    }

    final bank = shade(.73);
    trees(
      const [
        (.02, .40),
        (.09, .48),
        (.16, .34),
        (.21, .22),
        (.24, .26),
        (.29, .17),
        (.62, .15),
        (.65, .21),
        (.72, .28),
        (.78, .31),
        (.86, .4),
        (.92, .36),
        (.97, .57),
      ],
      water,
      bank,
    );
    block(0, water - u * .04, w * .33, u * .065, bank);
    block(w * .59, water - u * .035, w * .41, u * .076, bank);
    // The cabin sits on the far shore, its two windows reflected below.
    final x = w * .69;
    block(x - u * .16, water - u * .19, u * .32, u * .20, ink);
    block(x + u * .075, water - u * .32, u * .045, u * .15, ink);
    fill(
      Path()
        ..moveTo(x - u * .225, water - u * .17)
        ..lineTo(x, water - u * .35)
        ..lineTo(x + u * .225, water - u * .17)
        ..close(),
      ink,
    );
    for (final d in [-.1, .04]) {
      block(
        x + d * u,
        water - u * .125,
        u * .06,
        u * .07,
        const Color(0xffffcd7a),
      );
      block(
        x + d * u,
        water + u * .07,
        u * .052,
        u * .02,
        const Color(0xffffcd7a),
      );
    }
    trees(
      const [
        (.02, .78),
        (.083, .58),
        (.14, .73),
        (.19, .45),
        (.25, .26),
        (.78, .28),
        (.84, .45),
        (.91, .78),
        (.973, .69),
      ],
      h * .90,
      ink,
    );
    fill(
      Path()
        ..moveTo(0, h * .66)
        ..cubicTo(w * .25, h * .73, w * .23, h * .96, w * .47, h * .96)
        ..quadraticBezierTo(w * .7, h * .96, w, h * .69)
        ..lineTo(w, h + 1)
        ..lineTo(0, h + 1)
        ..close(),
      ink,
    );
  }

  void city() {
    // Two banks of buildings frame an open stretch of river. The rows of
    // round windows share a pitch, even on the stepped roof and clock tower.
    final pitch = u * .091;
    final horizon = h * .79;
    final windows = Path(), lit = Path();
    final cols = (w / pitch).ceil();
    final near = shade(.78);
    for (int i = 0; i < cols; i += 3) {
      final height = (2 + ((i * 7) % 5)) * pitch;
      block(i * pitch, horizon - height, pitch * 3 + .2, height, shade(.25));
    }
    for (int i = 0; i < cols; i += 4) {
      final t = (i + 2) / cols;
      final floors = t > .31 && t < .58 ? 1 : 3 + (i * 11 % 7) % 3;
      final x = i * pitch;
      block(x, horizon - floors * pitch, 4 * pitch + .2, floors * pitch, near);
      if (i % 3 == 0) {
        block(
          x + pitch,
          horizon - (floors + .45) * pitch,
          2 * pitch,
          pitch * .6,
          near,
        );
      }
      for (int j = 0; j < 3; j++) {
        for (int y = 1; y <= floors; y++) {
          final on = (i * 5 + j * 7 + y * 11) % 9 < (night ? 4 : 2);
          final dx = x + (j + .65) * pitch;
          if (dx > w - pitch * .24) continue;
          (on ? lit : windows).addOval(
            Rect.fromCircle(
              center: Offset(dx, horizon - (y - .5) * pitch),
              radius: pitch * .224,
            ),
          );
        }
      }
    }
    fill(windows, shade(.46));
    fill(lit, const Color(0xffffcf83));
    final x = w * .66;
    final y = horizon - u * .54;
    block(x - u * .143, y, u * .286, u * .55, ink);
    block(x - u * .09, y - u * .09, u * .18, u * .1, ink);
    block(x - u * .014, y - u * .2, u * .028, u * .17, ink);
    canvas.drawCircle(Offset(x, y - u * .2), u * .033, brush..color = glow);
    canvas.drawCircle(Offset(x, y + u * .13), u * .088, brush..color = glow);
    block(x - u * .012, y + u * .063, u * .024, u * .077, ink);
    block(x, y + u * .115, u * .054, u * .025, ink);
    block(0, horizon, w, h - horizon, shade(.52));
    for (int i = 0; i < cols; i += 2) {
      block(
        i * pitch,
        horizon + pitch * (.18 + i % 3 * .46),
        pitch * 1.3,
        pitch * .19,
        i % 5 == 0 ? glow : near,
      );
    }
    // Arch bridge leaves the reflections visible through the openings.
    final bridge = Path()
      ..moveTo(0, horizon - u * .04)
      ..lineTo(w, horizon - u * .04)
      ..lineTo(w, h + 1)
      ..lineTo(0, h + 1)
      ..close();
    for (int i = 0; i < 4; i++) {
      final left = w * (.244 + i * .126);
      final span = w * .112;
      bridge
        ..moveTo(left, horizon + u * .16)
        ..quadraticBezierTo(
          left + span / 2,
          horizon - u * .06,
          left + span,
          horizon + u * .16,
        )
        ..lineTo(left, horizon + u * .16)
        ..close();
    }
    bridge.fillType = PathFillType.evenOdd;
    fill(bridge, ink);
  }
}
