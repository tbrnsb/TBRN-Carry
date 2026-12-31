import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../models/place_card.dart';
import '../../theme/app_theme.dart';

const placePapers = {
  '': 'Follow theme',
  '#165A50': 'Spruce',
  '#29446B': 'Indigo',
  '#843C47': 'Clay',
  '#EDCA78': 'Honey',
  '#C2DAD9': 'Mist',
  '#5C416D': 'Plum',
  '#EDB99E': 'Apricot',
  '#323533': 'Graphite',
};

const placePatterns = {
  'contours': 'Contour lines',
  'orbit': 'Distance rings',
  'street': 'City blocks',
  'tidal': 'Tide lines',
  'folds': 'Folded paper',
  'canopy': 'Palm frond',
  'field': 'Terraces',
  'plain': 'Solid colour',
};

(Color, Color) placeCardColors(
  ColorScheme scheme,
  String? code,
  PlaceCardDesign? custom,
) {
  final original = scheme.brightness == Brightness.dark
      ? custom?.nightPaper ?? custom?.paper
      : custom?.paper;
  final paper = code == 'original' && original != null
      ? original
      : (code != null && code.isNotEmpty && placePapers.containsKey(code))
      ? Color(0xff000000 | int.parse(code.substring(1), radix: 16))
      : scheme.primary;
  return (paper, paper.computeLuminance() < .179 ? Colors.white : Colors.black);
}

/// Only the artwork changes. The labels remain sharp and in the same place
/// throughout a transition. The high contrast side stays behind the facts.
class PlaceCardSurface extends StatelessWidget {
  const PlaceCardSurface({
    super.key,
    required this.paper,
    required this.ink,
    required this.artwork,
    required this.custom,
    required this.mirror,
    required this.strength,
    required this.child,
    this.small = false,
  });
  final Color paper, ink;
  final String artwork;
  final PlaceCardDesign? custom;
  final bool mirror, small;
  final double strength;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = !small && AppMotion.enabled(context)
        ? AppMotion.medium
        : Duration.zero;
    final art = RepaintBoundary(
      key: ValueKey((artwork, mirror, custom?.id)),
      child: CustomPaint(
        painter: _PlacePattern(artwork, ink, custom, mirror),
        size: Size.infinite,
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(small ? 12 : 22),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            child: AnimatedContainer(
              // Switch paper and ink together if their contrast reverses.
              key: ValueKey(ink),
              duration: duration,
              color: paper,
              curve: Curves.easeOutCubic,
            ),
          ),
          Positioned.fill(
            child: ExcludeSemantics(
              child: IgnorePointer(
                child: Opacity(
                  opacity: strength.clamp(.06, .32),
                  child: duration == Duration.zero
                      ? art
                      : AnimatedSwitcher(
                          duration: duration,
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          layoutBuilder: (current, previous) => Stack(
                            fit: StackFit.expand,
                            children: [...previous, ?current],
                          ),
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                                opacity: animation,
                                child: SlideTransition(
                                  position: Tween<Offset>(
                                    begin: const Offset(.035, 0),
                                    end: Offset.zero,
                                  ).animate(animation),
                                  child: child,
                                ),
                              ),
                          child: art,
                        ),
                ),
              ),
            ),
          ),
          if (!small && artwork != 'plain')
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedContainer(
                  key: ValueKey(ink),
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        paper.withValues(alpha: .92),
                        paper.withValues(alpha: .82),
                        paper.withValues(alpha: .01),
                      ],
                      stops: const [0, .38, .88],
                    ),
                  ),
                ),
              ),
            ),
          child,
        ],
      ),
    );
  }
}

class _PlacePattern extends CustomPainter {
  const _PlacePattern(this.kind, this.ink, this.custom, this.mirror);
  final String kind;
  final Color ink;
  final PlaceCardDesign? custom;
  final bool mirror;

  @override
  void paint(Canvas c, Size s) {
    if (kind == 'plain' || s.isEmpty) return;
    c.save();
    // Keep circles circular on long or short cards and pin the artwork to
    // the same right-hand focal point on each size.
    final scale = math.max(s.width / 360, s.height / 200);
    c.translate(s.width * .76, s.height * .5);
    c.scale(scale, scale);
    c.translate(-360 * .76, -100);
    if (mirror) {
      c.translate(0, 200);
      c.scale(1, -1);
    }
    final p = Paint()
      ..isAntiAlias = true
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink;
    if (custom case final design?) {
      for (final layer in design.layers) {
        c.drawPath(
          layer.path,
          p
            ..style = layer.width == 0
                ? PaintingStyle.fill
                : PaintingStyle.stroke
            ..strokeWidth = layer.width
            ..color = layer.color ?? ink,
        );
      }
    } else {
      _draw(c, p);
    }
    c.restore();
  }

  void _draw(Canvas c, Paint p) {
    switch (kind) {
      case 'orbit':
        for (int i = 0; i < 17; i++) {
          c.drawCircle(const Offset(306, 48), 32 + i * 14.0, p);
        }
      case 'street':
        c.translate(286, 69);
        c.rotate(-.34);
        for (int i = -20; i <= 14; i++) {
          final d = i * 19.0;
          c.drawLine(Offset(d, -380), Offset(d, 380), p);
          c.drawLine(Offset(-380, d), Offset(380, d), p);
        }
        c.drawPath(
          Path()
            ..moveTo(-290, 199)
            ..lineTo(-38, -38)
            ..lineTo(38, -38)
            ..lineTo(175, -160),
          p..strokeWidth = 6,
        );
      case 'tidal':
        for (int i = 0; i < 13; i++) {
          final y = 56 + i * 13.0;
          c.drawPath(
            Path()
              ..moveTo(-20, y)
              ..cubicTo(125, y + 100, 190, y - 118, 280, y - 34)
              ..quadraticBezierTo(338, y + 21, 400, y - 34),
            p,
          );
        }
      case 'folds':
        p.style = PaintingStyle.fill;
        for (int i = 0; i < 4; i++) {
          final x = 65 + i * 76.0;
          c.drawPath(
            Path()
              ..moveTo(x, 210)
              ..lineTo(x + 110, -10)
              ..lineTo(x + 60, 155)
              ..close(),
            p,
          );
        }
      case 'canopy':
        c.translate(349, 232);
        c.rotate(-.48);
        c.drawPath(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(-13, -115, 16, -238),
          p..strokeWidth = 3,
        );
        p.style = PaintingStyle.fill;
        for (int i = 0; i < 12; i++) {
          final y = -22 - i * 16.0;
          final x = 16 * (y / 238) * (y / 238) - 4;
          final length = 87 - i * 4.0;
          for (final side in [-1, 1]) {
            c.drawPath(
              Path()
                ..moveTo(x, y)
                ..quadraticBezierTo(
                  x + length * .37 * side,
                  y - 32,
                  x + length * side,
                  y - 46,
                )
                ..quadraticBezierTo(x + length * .49 * side, y - 12, x, y)
                ..close(),
              p,
            );
          }
        }
      case 'field':
        // Staggered terrace edges meet on three different levels.
        for (int i = 0; i < 12; i++) {
          final y = 92 + i * 15.0;
          final x = 157 + i * 7.0;
          c.drawPath(
            Path()
              ..moveTo(-90, y + 64)
              ..lineTo(x - 76, y + 64)
              ..relativeQuadraticBezierTo(18, 0, 18, -18)
              ..relativeQuadraticBezierTo(0, -18, 18, -18)
              ..lineTo(x, y + 28)
              ..relativeQuadraticBezierTo(16, 0, 16, -16)
              ..relativeLineTo(0, -36)
              ..relativeQuadraticBezierTo(0, -16, 16, -16)
              ..lineTo(x + 61, y - 40)
              ..relativeQuadraticBezierTo(17, 0, 17, -17)
              ..relativeLineTo(0, -22)
              ..relativeQuadraticBezierTo(0, -17, 17, -17)
              ..lineTo(490, y - 96),
            p..strokeWidth = i % 4 == 0 ? 5 : 1.8,
          );
        }
      default:
        c.translate(306, 60);
        for (int i = 0; i < 15; i++) {
          final r = 24 + i * 15.0;
          c.drawPath(
            Path()
              ..moveTo(-r, 0)
              ..cubicTo(-r * 1.7, -r * .67, -r * .3, -r * 1.4, r, -r)
              ..quadraticBezierTo(r * 1.3, r * .7, 0, r)
              ..cubicTo(-r * .42, r * 1.2, -r * .68, r * .35, -r, 0),
            p,
          );
        }
    }
  }

  @override
  bool shouldRepaint(_PlacePattern old) =>
      old.kind != kind ||
      old.ink != ink ||
      old.custom != custom ||
      old.mirror != mirror;
}
