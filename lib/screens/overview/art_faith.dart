part of 'festival_art.dart';

extension _Faith on _Art {
  void faith(Occasion o) {
    switch (o) {
      case Occasion.christmas:
        b ? _cardinal() : _snowVillage();
        _snowfall();
      case Occasion.fitr:
        b ? _coffee() : _shawwal();
      case Occasion.adha:
        b ? _courtyard() : _flock();
      case Occasion.easter:
        b ? _hunt() : _lilies();
      case Occasion.diwali:
        b ? _balcony() : _rangoli();
      case Occasion.hanukkah:
        b ? _dreidel() : _hanukkiah();
      case Occasion.kippur:
        b ? _gates() : _shofar();
      case Occasion.vesak:
        b ? _lanterns() : _lotusPond();
      default:
        return;
    }
  }

  double get _swell => math.sin(t * math.pi);
  double _swingPhase(double phase) =>
      math.sin(2 * math.pi * t + phase) * _swell;

  // Pointed, folded leaves with a curved midrib. The stem is at the origin.
  void _blade(
    num x,
    num y,
    num length,
    double angle,
    Object light,
    Object shade,
  ) {
    at(x, y, length / 30, () {
      fill(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-14, -13, 0, -30)
          ..quadraticBezierTo(15, -11, 0, 0),
        light,
      );
      fill(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-3, -12, 0, -30)
          ..quadraticBezierTo(15, -11, 0, 0),
        shade,
      );
    }, angle);
  }

  void _snowVillage() {
    wash(dark ? 0x395975 : 0x80b3cc);
    final haze = mix(sky, dark ? 0x467890 : ink, .22);
    final middle = mix(sky, dark ? 0x5b8999 : ink, .52);
    const snow = 0xfffff7, lamp = 0xffdf84, brick = 0xb85538, leaf = 0x23786b;
    final random = math.Random(118);
    c.save();
    c.scale(1, 100 / 84);
    void hill(double y, double bend, Object col) => fill(
      Path()
        ..moveTo(0, y)
        ..cubicTo(95, y + bend, 222, y - bend, 360, y + 1)
        ..lineTo(360, 86)
        ..lineTo(0, 86)
        ..close(),
      col,
    );
    void fir(double x, double y, double h, Object color) {
      box(x - 1, y - h, 2, h, color);
      for (int i = 0; i < 3; i++) {
        final t = y - h + i * h * .21, r = h * (.135 + .045 * i);
        fill(
          Path()
            ..moveTo(x, t)
            ..lineTo(x + r, t + h * .48)
            ..lineTo(x - r, t + h * .48)
            ..close(),
          color,
        );
      }
    }

    void sparkle(double x, double y, Object col) {
      line(x, y - 2, x, y + 2, col, 1.3);
      line(x - 2, y, x + 2, y, col, 1.3);
    }

    if (midnight) _sleigh();
    hill(48, -30, haze);
    for (int i = 0; i < 29; i++) {
      fir(i * 13.0, 64, 10 + random.nextDouble() * 34, middle);
    }
    hill(62, 34, snow);
    for (final (x, y, r, col) in [
      (54.0, 67.0, 14.0, leaf),
      (148.0, 63.0, 23.0, brick),
      (195.0, 61.0, 14.0, ink),
      (287.0, 66.0, 18.0, brick),
    ]) {
      box(x - r, y - r, r * 2, r, col);
      fill(
        Path()
          ..moveTo(x - r, y - r)
          ..lineTo(x, y - 2 * r)
          ..lineTo(x + r, y - r),
        col,
      );
      box(x + r * .45, y - r * 1.9, 5, r * .7, ink);
      final roof = Path()
        ..moveTo(x - r - 3, y - r + 2)
        ..lineTo(x, y - 2 * r)
        ..lineTo(x + r + 3, y - r + 2);
      stroke(roof, ink, 5);
      stroke(roof.shift(const Offset(0, -2)), snow, 4);
      box(x - 3, y - r * .64, 6, r * .64, ink);
      for (final i in [-1, 1]) {
        box(x + i * r * .6 - 2, y - r * .7, 4, 6, lamp);
      }
      dot(x, y - r * 1.18, 2.4, lamp);
    }
    for (final (x, h) in [
      (7.0, 49.0),
      (26.0, 32.0),
      (101.0, 49.0),
      (116.0, 31.0),
      (253.0, 40.0),
      (319.0, 61.0),
      (340.0, 41.0),
      (359.0, 53.0),
    ]) {
      fir(x, 76, h, ink);
    }
    hill(69, 22, snow);
    hill(76, -18, ink);
    for (final (x, y) in [
      (122.0, 12.0),
      (70.0, 15.0),
      (267.0, 23.0),
      (231.0, 9.0),
    ]) {
      sparkle(x, y, snow);
    }
    c.restore();
  }

  void _snowfall() {
    // A light flurry on the far side of the houses, with a few closer flakes.
    for (int i = 0; i < 62; i++) {
      final near = i % 5 == 0;
      final x = (i * 139 + 13 * math.sin(i * 3.4 + t * 4) + 31 * t + 360) % 360;
      final y = (i * 47 + 13 + t * (near ? 107 : 67)) % 104 - 2;
      final opacity = math.min(1.0, math.min((y + 2) / 8, (102 - y) / 12));
      dot(x, y, near ? 1.52 : .86, fade(paper, opacity * (near ? .93 : .62)));
    }
  }

  // A tiny, riderless sleigh, a parcel and a single bounding reindeer.
  void _sleigh() {
    final silhouette = dark ? 0xffedc9 : 0x203448;
    final u = (t * 1.18 - .08).clamp(0.0, 1.0);
    at(-48 + 440 * u, 19 - 6 * math.sin(math.pi * u), .57, () {
      poly([-15, -8, -11, -6, 6, -6, 10, -9, 9, -1, -11, -1], silhouette);
      box(-8, -12, 8, 7, silhouette, 1);
      line(-8, -2, -7, 2, silhouette, 2);
      line(5, -2, 6, 2, silhouette, 2);
      stroke(
        Path()
          ..moveTo(-15, 2)
          ..lineTo(9, 2)
          ..quadraticBezierTo(15, 2, 14, -3),
        silhouette,
        1.8,
      );
      stroke(
        Path()
          ..moveTo(9, -7)
          ..quadraticBezierTo(19, 1, 31, -8),
        silhouette,
        1.2,
      );
      at(33, -7 + 1.5 * math.sin(8 * math.pi * u), 1, () {
        oval(0, 0, 8, 3, silhouette);
        line(5, 0, 8, -7, silhouette, 3);
        oval(10, -7, 4, 2, silhouette);
        for (final s in [-1, 1]) {
          line(s * 4, 1, s * (10 + 3 * rise), 5, silhouette, 1.8);
          line(s * 5, 1, s * 6, 7, silhouette, 1.5);
          line(8, -7, 6 + 4 * s, -14, silhouette, 1.5);
        }
      });
    });
  }

  void _cardinal() {
    wash(dark ? 0x404b54 : 0xffbc98);
    if (midnight) _sleigh();
    // Satin glass and brass ferrules above the evergreen bough.
    for (final (x, y, r, col) in [
      (54, 42, 19, 0x088071),
      (113, 62, 26, 0xd7382d),
      (171, 36, 14, 0xd78616),
      (316, 43, 18, 0x087265),
    ]) {
      at(x, -2, 1, () {
        line(0, 0, 0, y - r, ink);
        box(-4, y - r - 5, 8, 6, 0xbb7217);
        dot(0, y, r, col);
        dot(-r * .18, y - r * .14, r * .8, mix(col, paper, .14));
        for (int i = -2; i < 3; i++) {
          final a = i * r * .37;
          poly([
            a - r * .18,
            y,
            a,
            y - r * .29,
            a + r * .18,
            y,
            a,
            y + r * .29,
          ], 0xffd569);
        }
        oval(-r * .36, y - r * .54, r * .19, r * .09, paper);
      }, _swingPhase(x * .05) * .14);
    }
    stroke(
      Path()
        ..moveTo(155, 104)
        ..quadraticBezierTo(254, 58, 366, 84),
      ink,
      6,
    );
    for (int i = 0; i < 22; i++) {
      final x = 369 - i * 9, y = 81 - i * .97 + i * i * .082;
      _blade(x, y, 19 + i % 4 * 4, i.isEven ? -.85 : 1.98, 0x117568, 0x0a4c48);
      if (i % 4 == 0) {
        dot(x, y - 5, 4, 0xc42723);
        dot(x + 6, y - 1, 3, 0xf45727);
      }
    }
    for (final x in [225, 238]) {
      line(x, 61, x - 4, 78, ink, 2);
    }
    poly([243, 48, 306, 79, 289, 81, 237, 65], 0xa21c2e);
    fill(
      Path()
        ..moveTo(207, 35)
        ..quadraticBezierTo(197, 70, 233, 71)
        ..lineTo(265, 65)
        ..quadraticBezierTo(242, 38, 223, 33),
      0xe53723,
    );
    fill(
      Path()
        ..moveTo(222, 40)
        ..quadraticBezierTo(246, 35, 269, 68)
        ..quadraticBezierTo(212, 68, 222, 40),
      0xac1831,
    );
    line(232, 49, 252, 61, 0xff6941, 2);
    at(218, 38, 1, () {
      dot(0, -4, 15, 0xe53723);
      poly([-13, -12, 12, -30, 12, -8], 0xe53723);
      poly([-14, -9, -5, -11, 1, -5, -7, 8, -15, 2], ink);
      poly([-12, -6, -23, -1, -12, 2], 0xffb233);
      dot(-7, -6, 1.8, paper);
    }, .36 * _swingPhase(0));
    fill(
      Path()
        ..moveTo(0, 90)
        ..quadraticBezierTo(185, 102, 360, 87)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }

  void _shawwal() {
    wash(dark ? 0x365176 : 0xffce92);
    final moon = dark ? paper : color(0xfff9de);
    at(105, 32 - 4 * _swell, 1, () {
      fill(
        Path()
          ..moveTo(-5, -24)
          ..cubicTo(-40, -13, -20, 37, 12, 21)
          ..quadraticBezierTo(21, 17, 23, 6)
          ..cubicTo(4, 25, -23, -2, -5, -24),
        moon,
      );
    });
    for (int i = 0; i < 19; i++) {
      final x = (i * 49) % 342 + 7,
          y = (i * 17) % 47 + 4,
          r = 2 + _swingPhase(i * .9);
      poly([x - r, y, x, y - r * 1.8, x + r, y, x, y + r * 1.8], moon);
    }
    for (int i = 0; i < 24; i++) {
      box(i * 16, 61 + i * 7 % 15, 17, 30, mix(sky, 0x124960, .35));
    }
    void tower(num x, num y, double scale) {
      at(x, y, scale, () {
        box(-5, 22, 10, 80, 0x115476);
        box(-5, 22, 3, 80, 0x2f8a97);
        box(-3, 14, 6, 9, ink);
        poly([-5, 14, 0, 0, 5, 14], 0x087575);
        for (final d in [22, 36]) {
          box(-8, d, 16, 3, ink);
          box(-8, d, 16, 1, 0xffc965);
        }
      });
    }

    tower(48, 37, .7);
    tower(165, 18, .9);
    tower(303, 6, 1);
    for (final (x, y, s) in [
      (71, 55, .58),
      (188, 48, .68),
      (278, 51, .68),
      (234, 22, 1.12),
    ]) {
      at(x, y, s, () {
        line(0, -9, 0, 3, ink, 1.4);
        dot(0, -6, 2, 0xd47325);
        fill(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(-7, 10, -38, 11, -27, 37)
            ..lineTo(27, 37)
            ..cubicTo(38, 11, 7, 10, 0, 0),
          0x097575,
        );
        fill(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(-6, 10, -22, 11, -16, 37)
            ..lineTo(-5, 37)
            ..quadraticBezierTo(-8, 19, 0, 0),
          0x50b6ac,
        );
        box(-30, 36, 60, 42, 0x12435e);
        box(-30, 36, 60, 3, 0xffb94b);
        for (int i = -2; i <= 2; i++) {
          box(i * 11 - 3, 43, 6, 18, 0xffdc7a, 3);
        }
      });
    }
    fill(
      Path()
        ..moveTo(0, 74)
        ..quadraticBezierTo(119, 95, 360, 79)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      ink,
    );
    for (int i = 0; i < 30; i++) {
      line(
        172 + i * 37 % 120,
        86 + i * 3 % 11,
        176 + i * 37 % 120 + 3 * _swingPhase(i * .3),
        86 + i * 3 % 11,
        fade(0xffc258, .5),
      );
    }
  }

  void _coffee() {
    wash(dark ? 0x633c48 : 0xf4ad79);
    const bronze = 0x9e3827, gold = 0xe8861c, light = 0xffd974, jade = 0x007367;
    for (final x in [0, 360]) {
      for (int i = 0; i < 8; i++) {
        _blade(
          x,
          83,
          55 + 5 * i,
          (x == 0 ? 1 : -1) * (.06 + i * .22),
          jade,
          0x104844,
        );
      }
    }
    box(0, 78, 360, 24, ink);
    oval(187, 82, 141, 10, 0x874030);
    oval(187, 80, 141, 9, light);
    oval(187, 80, 134, 7, gold);
    // Long curved spout and recurved handle of the dallah.
    stroke(
      Path()
        ..moveTo(81, 37)
        ..cubicTo(42, 20, 60, 73, 86, 58),
      bronze,
      6,
    );
    fill(
      Path()
        ..moveTo(123, 49)
        ..quadraticBezierTo(143, 49, 163, 22)
        ..cubicTo(148, 31, 158, 66, 122, 71),
      bronze,
    );
    fill(
      Path()
        ..moveTo(122, 49)
        ..quadraticBezierTo(146, 45, 163, 22)
        ..quadraticBezierTo(144, 62, 122, 59),
      gold,
    );
    final belly = Path()
      ..moveTo(76, 33)
      ..cubicTo(96, 54, 56, 55, 81, 79)
      ..lineTo(124, 79)
      ..cubicTo(149, 55, 109, 54, 129, 33);
    fill(belly, bronze);
    fill(
      Path()
        ..moveTo(76, 33)
        ..cubicTo(96, 54, 56, 55, 81, 79)
        ..lineTo(108, 79)
        ..cubicTo(121, 50, 102, 55, 114, 33),
      gold,
    );
    oval(92, 62, 6, 13, light);
    fill(
      Path()
        ..moveTo(76, 31)
        ..quadraticBezierTo(85, 15, 102, 15)
        ..quadraticBezierTo(118, 15, 129, 31),
      gold,
    );
    box(73, 29, 59, 5, bronze, 2);
    line(76, 30, 115, 30, light, 2);
    dot(102, 12, 5, bronze);
    dot(101, 10, 2, light);
    for (int i = 0; i < 8; i++) {
      dot(80 + 6 * i, 71, 1.7, bronze);
    }
    for (final x in [178, 213]) {
      for (int i = 0; i < 2; i++) {
        final dx = x + i * 7 - 4.0;
        stroke(
          Path()
            ..moveTo(dx, 53)
            ..cubicTo(
              dx - 12,
              41,
              dx + 14,
              34,
              dx - 6 + 8 * _swingPhase(i * 2),
              21 - 4 * _swell,
            ),
          fade(paper, .78),
          2,
        );
      }
      poly([x - 17, 57, x + 17, 57, x + 11, 80, x - 11, 80], paper);
      oval(x, 57, 17, 3, jade);
      oval(x, 57, 13, 2, 0x632b24);
      line(x - 14, 66, x + 14, 66, jade, 2);
      for (int i = -1; i <= 1; i++) {
        dot(x + i * 8, 71, 2, gold);
      }
    }
    for (final (x, y) in [(258, 74), (287, 74), (274, 59)]) {
      dot(x, y, 12, bronze);
      for (int i = 0; i < 9; i++) {
        dot(
          x + 8 * math.cos(i * .698),
          y + 8 * math.sin(i * .698),
          5,
          0xf3b55b,
        );
      }
      dot(x, y - 1, 8, light);
      dot(x, y - 2, 4, 0xc57134);
    }
  }

  void _flock() {
    wash(dark ? 0x93604a : 0xf7b56d);
    dot(277, 38 - 5 * _swell, 25, 0xfff0af);
    for (int i = 0; i < 12; i++) {
      box(168 + i * 17, 54 + i * 13 % 12, 18, 26, 0xd8824b);
    }
    for (final (x, y, s) in [
      (24, 31, .88),
      (67, 16, 1.0),
      (90, 35, .64),
      (329, 27, .8),
    ]) {
      at(x, y, s, () {
        stroke(
          Path()
            ..moveTo(-9, 66)
            ..quadraticBezierTo(1, 20, 0, 0),
          0x81412e,
          5,
        );
        for (int i = 0; i < 7; i++) {
          at(0, 0, 1, () {
            fill(
              Path()
                ..moveTo(0, 0)
                ..quadraticBezierTo(14, -20, 36, -3)
                ..quadraticBezierTo(25, -6, 0, 0),
              i.isEven ? 0x14514a : 0x388061,
            );
          }, -2.93 + i * .54 + .07 * _swingPhase(i * .4));
        }
      });
    }
    fill(
      Path()
        ..moveTo(0, 64)
        ..quadraticBezierTo(219, 81, 360, 52)
        ..lineTo(360, 100)
        ..lineTo(0, 100),
      0x659255,
    );
    for (final (x, y, s) in [(273, 75, .55), (212, 81, .72), (123, 87, 1.22)]) {
      at(x, y, s, () {
        oval(0, 0, 41, 4, 0x3e6746);
        for (final i in [-24, -15, 15, 24]) {
          line(i, -21, i, 0, ink, 4);
        }
        oval(0, -28, 34, 21, paper);
        for (int i = 0; i < 10; i++) {
          dot(27 * math.cos(i * .628), -29 + 15 * math.sin(i * .628), 9, paper);
        }
        fill(
          Path()
            ..moveTo(-29, -27)
            ..quadraticBezierTo(0, -6, 26, -28)
            ..quadraticBezierTo(0, 0, -29, -27),
          0xd84127,
        );
        for (int i = -2; i < 3; i++) {
          dot(i * 9, -12 - i * i * 1.7, 2, 0xf9a92d);
        }
        at(29, -32, 1, () {
          oval(7, 0, 11, 14, ink);
          oval(14, 6, 8, 6, ink);
          oval(16, -9, 7, 3, ink);
          dot(12, -2, 2, paper);
          stroke(
            Path()
              ..moveTo(12, -9)
              ..cubicTo(2, -28, -19, -10, -9, 1)
              ..quadraticBezierTo(1, 10, 1, -4),
            0xbb722c,
            6,
          );
          stroke(
            Path()
              ..moveTo(11, -10)
              ..cubicTo(2, -28, -20, -9, -8, 1),
            0xffcd78,
            2,
          );
        }, .29 * _swingPhase(s * 6));
      });
    }
    fill(
      Path()
        ..moveTo(0, 77)
        ..quadraticBezierTo(169, 111, 360, 67)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      ink,
    );
    for (final x in [10, 40, 77, 293, 329, 350]) {
      for (final a in [-.65, .15, .9]) {
        _blade(x, x < 80 ? 91 : 86, 14 + x % 9, a, 0x247254, ink);
      }
    }
  }

  void _courtyard() {
    wash(dark ? 0x604b55 : 0xffc779);
    const gold = 0xe3ab43, wall = 0xbc7542, stone = 0xffedc7;
    for (final x in [95, 260]) {
      box(x - 5, 22, 10, 44, stone);
      box(x, 22, 5, 44, wall);
      poly([x - 5, 23, x, 6, x + 5, 23], wall);
      for (int i = 0; i < 3; i++) {
        box(x - 8, 27 + i * 11, 16, 3, gold);
      }
    }
    box(0, 49, 360, 28, stone);
    for (int i = 0; i < 28; i++) {
      box(i * 13, 54, 10, 17, wall, 5);
    }
    box(0, 70, 360, 31, stone);
    for (int i = -6; i <= 6; i++) {
      line(180 + i * 21, 70, 180 + i * 43, 100, 0xe3c499);
    }
    // Three-quarter view of the Kaaba across the marble apron.
    poly([120, 32, 166, 19, 235, 30, 235, 76, 166, 83, 120, 75], 0x282836);
    poly([166, 19, 235, 30, 235, 76, 166, 83], 0x121a28);
    poly([120, 42, 166, 30, 235, 40, 235, 45, 166, 35, 120, 47], gold);
    for (int i = 0; i < 11; i++) {
      box(124 + i * 10, 50 + (i < 4 ? -i * 2 : i - 5), 5, 2, gold);
    }
    box(176, 44, 15, 27, gold);
    box(178, 46, 11, 22, 0xad6a25);
    line(184, 46, 184, 68, gold);
    for (int i = 0; i < 4; i++) {
      at(108 + i * 10 + 10 * t, 11 + (i % 3) * 5, 1, () {
        poly([-5, -2, 0, -.8, 5, -3 + _swingPhase(i * .6), 0, 2], ink);
      });
    }
    for (final x in [0, 360]) {
      c.save();
      c.translate(x.toDouble(), 0);
      if (x != 0) c.scale(-1, 1);
      fill(
        Path()
          ..moveTo(0, 5)
          ..quadraticBezierTo(54, 16, 83, 4)
          ..quadraticBezierTo(32, 23, 38, 51)
          ..lineTo(38, 100)
          ..lineTo(0, 100),
        ink,
      );
      stroke(
        Path()
          ..moveTo(0, 15)
          ..quadraticBezierTo(35, 20, 44, 16)
          ..quadraticBezierTo(26, 25, 29, 45),
        wall,
        2,
      );
      box(0, 49, 44, 6, wall);
      box(0, 56, 42, 2, gold);
      box(0, 86, 44, 7, ink);
      c.restore();
    }
    box(0, 95, 360, 6, ink);
  }

  void _lilies() {
    wash(dark ? 0xc9654c : 0xff9c70);
    for (int i = -8; i <= 8; i++) {
      at(
        127,
        75,
        1,
        () => poly([0, 0, -9, -245, 9, -245], fade(0xffdf76, .37)),
        i * .18,
      );
    }
    dot(127, 69 - 6 * _swell, 40, 0xffedaa);
    box(123, 14, 8, 62, 0x833b34);
    box(106, 30, 42, 7, 0x833b34);
    fill(
      Path()
        ..moveTo(0, 93)
        ..quadraticBezierTo(114, 32, 215, 79)
        ..lineTo(360, 57)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      0x596d52,
    );
    for (final x in [0, 22, 46, 192, 221, 245, 272, 307, 331, 354]) {
      _blade(x, 104, 40 + x % 27, .7 * math.cos(x), 0x39775c, 0x0c5950);
    }
    for (final (x, y, s, r) in [
      (40, 55, .74, -.63),
      (209, 52, .86, -.37),
      (263, 33, 1.16, .19),
      (322, 58, .89, .74),
    ]) {
      stroke(
        Path()
          ..moveTo(x.toDouble(), y.toDouble())
          ..quadraticBezierTo(x - 13 * r, 69, x + 10, 102),
        0x0a574e,
        3,
      );
      at(x, y, s, () {
        for (int i = 0; i < 6; i++) {
          at(0, 0, 1, () {
            fill(
              Path()
                ..moveTo(0, 0)
                ..cubicTo(-19, -5, -2, -19, -4, -29)
                ..quadraticBezierTo(17, -15, 0, 0),
              i.isEven ? 0xffedcc : paper,
            );
            fill(
              Path()
                ..moveTo(0, 0)
                ..quadraticBezierTo(-6, -9, -4, -29)
                ..quadraticBezierTo(-3, -9, 0, 0),
              i.isEven ? 0xe8b578 : 0xf0d7a8,
            );
          }, i * math.pi / 3);
        }
        for (int i = -2; i <= 2; i++) {
          line(0, 0, 4 * i, -12 + i * i, 0xd89f27, 1.2);
          oval(4 * i, -12 + i * i, 1.6, 2.6, 0xb74d24);
        }
      }, r + .17 * _swingPhase(r));
    }
    fill(
      Path()
        ..moveTo(0, 83)
        ..quadraticBezierTo(163, 64, 230, 92)
        ..lineTo(360, 81)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      ink,
    );
  }

  void _hunt() {
    wash(dark ? 0x437a65 : 0x95d7b0);
    for (int i = 0; i < 17; i++) {
      final x = 23 * i, y = 35 + (17 * i) % 37;
      _blade(x, 82, 78 - y, .31, 0x2c966e, 0x106857);
      line(x, 82, x, y, 0x106857, 1.7);
      for (int j = 0; j < 5; j++) {
        dot(x + 4 * math.cos(j * 1.257), y + 4 * math.sin(j * 1.257), 3, paper);
      }
      dot(x, y, 2.6, 0xffb02c);
    }
    fill(
      Path()
        ..moveTo(0, 60)
        ..quadraticBezierTo(180, 97, 360, 56)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      0x318966,
    );
    for (final (x, y, s, col) in [
      (45, 65, .95, 0xc53056),
      (91, 74, .7, 0xf59b19),
      (256, 69, .83, 0x7c52ae),
      (311, 63, 1.04, 0xdc5335),
    ]) {
      at(x, y, s, () {
        fill(
          Path()
            ..moveTo(0, -30)
            ..cubicTo(21, -30, 37, 26, 0, 26)
            ..cubicTo(-37, 26, -21, -30, 0, -30),
          col,
        );
        for (final i in [-1, 1]) {
          line(-17, i * 12, 17, i * 12, 0xffdb70, 3);
        }
        for (int i = -2; i <= 2; i++) {
          final a = i * 8;
          poly([a - 4, 0, a, -7, a + 4, 0, a, 7], paper);
          dot(a, 0, 1.6, 0xf2ae24);
        }
      }, .26 * math.cos(x));
    }
    // White hare in full extension. Flatten its shadow at the top of the leap.
    oval(171, 82, 36 - 15 * _swell, 4 - _swell, 0x125845);
    at(172 + 26 * t, 54 - 15 * _swell, 1, () {
      dot(-36, -6, 8, paper);
      oval(-12, 1, 23, 16, paper);
      oval(6, -2, 22, 13, paper);
      fill(
        Path()
          ..moveTo(-22, 3)
          ..quadraticBezierTo(-37, 22, -51, 20)
          ..quadraticBezierTo(-60, 15, -30, -1),
        paper,
      );
      line(6, 2, 38, 11, paper, 8);
      at(21, -10, 1, () {
        for (final a in [-1.11, -.68]) {
          at(-6, -4, 1, () {
            oval(0, -12, 5, 17, paper);
            oval(0, -13, 2.6, 11, 0xf6a09c);
          }, a - .21 * _swell);
        }
        oval(0, 0, 16, 13, paper);
        dot(7, -3, 2, ink);
        dot(15, 0, 2, 0xc9575e);
      });
    }, .13 * _swingPhase(2));
    for (int i = 0; i < 40; i++) {
      _blade(i * 9, 104, 14 + (i * 7) % 24, .56 * math.cos(i), 0x07503e, ink);
    }
    box(0, 95, 360, 6, ink);
  }

  void _rangoli() {
    wash(dark ? 0x7c253c : 0xed9066);
    // A half rosette built up in concentric rings of coloured powder.
    for (final (x, y, s) in [(4, 97, .69), (356, 97, .69), (180, 108, 1.0)]) {
      at(x, y, s, () {
        for (int j = 0; j < 16; j++) {
          at(0, 0, 1, () {
            for (int i = 0; i < 5; i++) {
              dot(-12 + i * 6, -93 - i * (4 - i), 1.6, paper);
            }
            fill(
              Path()
                ..moveTo(0, -39)
                ..quadraticBezierTo(-33, -65, 0, -94)
                ..quadraticBezierTo(33, -65, 0, -39),
              0x912455,
            );
            fill(
              Path()
                ..moveTo(0, -49)
                ..quadraticBezierTo(-24, -64, 0, -89)
                ..quadraticBezierTo(24, -64, 0, -49),
              0xf44248,
            );
            oval(0, -70, 6, 12, 0xffc328);
            dot(0, -69, 3.5, paper);
          }, j * math.pi / 8 + .17 * _swell);
        }
        dot(0, 0, 55, 0xffd048);
        dot(0, 0, 50, 0x0b6665);
        for (int i = 0; i < 12; i++) {
          at(0, 0, 1, () {
            _blade(0, -13, 32, 0, 0x47bfb0, 0x9addb2);
            dot(0, -26, 3, 0x0b6665);
            dot(10, -39, 1.7, paper);
          }, i * math.pi / 6 - .28 * _swell);
        }
        dot(0, 0, 21, paper);
        dot(0, 0, 17, 0xe6492f);
      });
    }
    for (final x in [89, 271]) {
      for (int i = 0; i < 5; i++) {
        dot(x, 48 - i * 9, 4 - i * .6, i.isEven ? 0xb12355 : paper);
      }
      for (final a in [-.85, .85]) {
        _blade(x, 49, 18, a, 0x096e64, 0x28a48b);
      }
    }
    box(0, 96, 360, 6, ink);
  }

  void _wick(num x, num y, double scale, double phase) {
    at(x, y, scale, () {
      fill(
        Path()
          ..moveTo(0, 1)
          ..cubicTo(-13, -2, -2, -15, 1, -25)
          ..cubicTo(2, -16, 14, -1, 0, 1),
        0xffac27,
      );
      fill(
        Path()
          ..moveTo(0, 0)
          ..cubicTo(-7, 0, 0, -12, 0, -15)
          ..quadraticBezierTo(8, -2, 0, 0),
        paper,
      );
    }, .15 * _swingPhase(phase));
  }

  void _balcony() {
    wash(dark ? 0x523560 : 0xe07b91);
    const red = 0xb52944, peach = 0xff9454, gold = 0xffda57;
    for (int i = 0; i < 18; i++) {
      final x = i * 21, y = 40 + 17 * i % 24;
      box(x, y, 22, 53, 0x773961);
      for (int j = 0; j < 3; j++) {
        box(x + 4 + j * 6, y + 6, 3, 7, j == 1 ? peach : gold, 1.5);
      }
    }
    // Scalloped arches open onto the city. The balcony is viewed obliquely.
    const arch = 0x55203e;
    for (int i = 0; i < 3; i++) {
      final x = i * 132.0;
      at(x, 0, 1, () {
        final scallop = Path()
          ..moveTo(-5, 0)
          ..lineTo(133, 0)
          ..lineTo(133, 72)
          ..lineTo(124, 72)
          ..lineTo(124, 38)
          ..quadraticBezierTo(121, 26, 109, 25)
          ..quadraticBezierTo(100, 15, 89, 18)
          ..quadraticBezierTo(76, 15, 64, 7)
          ..quadraticBezierTo(52, 15, 39, 18)
          ..quadraticBezierTo(26, 15, 19, 25)
          ..quadraticBezierTo(5, 26, 5, 38)
          ..lineTo(5, 72)
          ..lineTo(-5, 72)
          ..close();
        stroke(scallop, peach, 4);
        fill(scallop, arch);
        for (int j = 0; j < 4; j++) {
          box(-9, 18 + j * 11, 19, 3, gold, 1);
        }
        line(64, 8, 64, 27, arch, 1.3);
        at(64, 27, 1, () {
          poly([-7, 4, 0, -4, 7, 4, 7, 12, 0, 18, -7, 12], red);
          poly([-4, 4, 0, -2, 4, 4, 4, 12, 0, 16, -4, 12], gold);
          for (int j = -1; j <= 1; j++) {
            line(3 * j, 16, 3 * j, 24 - j.abs() * 3, peach, 2);
          }
        }, .22 * sway);
      });
    }
    poly([0, 55, 360, 79, 360, 101, 0, 101], ink);
    line(0, 59, 360, 83, peach, 3);
    for (final (x, y, s) in [
      (33, 69, .57),
      (88, 72, .75),
      (181, 81, .6),
      (293, 95, 1.41),
    ]) {
      at(x, y, s, () {
        fill(
          Path()
            ..moveTo(-34, -23)
            ..quadraticBezierTo(-25, 2, 0, 0)
            ..quadraticBezierTo(25, 2, 34, -23),
          red,
        );
        oval(0, -23, 34, 5, peach);
        oval(0, -23, 26, 3, gold);
        for (int j = -3; j <= 3; j++) {
          dot(j * 7, -9 - j * j * .65, 2.1, gold);
        }
        _wick(0, -23, 1, x * .1);
      });
    }
  }

  void _hanukkiah() {
    wash(dark ? 0x15487c : 0x4585ac);
    const blue = 0x183859, gold = 0xeb9a28, shine = 0xffdf7c;
    for (int i = 0; i < 22; i++) {
      final x = i * 17, y = 59 + i * 11 % 18;
      box(x, y, 18, 34, 0x315678);
      poly([x - 2, y, x + 9, y - 10, x + 19, y], blue);
      for (int j = 0; j < 3; j++) {
        box(x + 3 + 5 * j, y + 4, 2, 4, (i + j) % 3 == 0 ? shine : blue);
      }
    }
    for (int i = 0; i < 41; i++) {
      dot((i * 79) % 360, (i * 23 + 9 * t) % 82, i % 2 + .55, fade(paper, .78));
    }
    for (final x in [59, 294]) {
      box(x, 0, 6, 90, blue);
      box(x, 0, 2, 90, 0x387096);
    }
    box(0, 88, 360, 13, ink);
    // Four pairs share one level. Only the central shamash is raised.
    for (int i = 4; i > 0; i--) {
      final h = 50.0 + i * 7;
      for (final j in [-1, 1]) {
        final x = 180.0 + 22 * i * j;
        final arm = Path()
          ..moveTo(x, 52)
          ..quadraticBezierTo(x, h, 180, h);
        stroke(arm, 0x96551c, 5);
        stroke(arm.shift(const Offset(0, -1)), shine, 3);
      }
    }
    box(176, 39, 8, 50, gold);
    box(177, 39, 2, 50, shine);
    for (int i = -4; i <= 4; i++) {
      final x = 180 + i * 22, y = i == 0 ? 20 : 32;
      oval(x, y - 5, 12, 16, fade(shine, .22 + .08 * _swingPhase(i * .3)));
      box(x - 4, y, 8, 18, paper, 1);
      box(x + 1, y, 3, 18, 0x95c4e5);
      line(x, y - 2, x, y + 1, blue, 1.5);
      _wick(x, y - 1, .65, i * .9);
      poly([x - 8, y + 15, x + 8, y + 15, x + 4, y + 22, x - 4, y + 22], gold);
      box(x - 8, y + 15, 16, 2, shine);
    }
    poly([174, 80, 186, 80, 200, 90, 160, 90], gold);
    box(156, 89, 48, 4, shine, 2);
  }

  void _dreidel() {
    wash(dark ? 0x253b77 : 0x76bbcd);
    const blue = 0x284795, pale = 0x568be7, gold = 0xf6a51f, shine = 0xffec8a;
    fill(
      Path()
        ..moveTo(0, 60)
        ..lineTo(360, 48)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      blue,
    );
    for (int i = 0; i < 7; i++) {
      line(0, 63 + i * 7, 360, 51 + i * 7, fade(paper, .22));
    }
    void coin(int x, int y) {
      box(x - 19, y, 38, 4, 0xce6a1c);
      oval(x, y + 4, 19, 5, 0xce6a1c);
      oval(x, y, 19, 5, shine);
      oval(x, y, 15, 3, gold);
      for (int j = -3; j < 4; j++) {
        line(
          x + j * 5,
          y + 6 - j * j * .23,
          x + j * 5,
          y + 8 - j * j * .23,
          gold,
        );
      }
    }

    for (final (x, y, h) in [
      (52, 75, 4),
      (86, 81, 2),
      (242, 65, 2),
      (285, 75, 6),
      (312, 85, 2),
    ]) {
      for (int i = 0; i < h; i++) {
        coin(x, y - i * 6);
      }
    }
    oval(166, 85, 48, 6, 0x152d69);
    for (int i = 0; i < 2; i++) {
      stroke(
        Path()
          ..moveTo(117 - i * 10, 64)
          ..cubicTo(81 - i * 11, 91, 215, 91, 222 + i * 9, 66),
        fade(paper, .58),
        1.4,
      );
    }
    at(161, 83, 1, () {
      box(-5, -81, 10, 24, gold, 1);
      box(-4, -80, 3, 24, shine);
      poly([-30, -58, 0, -65, 30, -58, 4, -52], 0x99c7ff);
      poly([-30, -58, 5, -52, 5, -19, -30, -27], 0x16337a);
      poly([5, -52, 30, -58, 30, -27, 5, -19], pale);
      poly([-30, -27, 5, -19, 30, -27, 0, 0], gold);
      poly([5, -19, 30, -27, 0, 0], 0xc8551d);
      // Nun and gimel, drawn directly on the two angled faces.
      poly([
        -19,
        -50,
        -9,
        -48,
        -9,
        -29,
        -22,
        -32,
        -22,
        -36,
        -13,
        -34,
        -13,
        -45,
        -19,
        -46,
      ], paper);
      poly([
        12,
        -46,
        20,
        -48,
        25,
        -32,
        21,
        -31,
        19,
        -37,
        14,
        -30,
        10,
        -30,
        18,
        -41,
        17,
        -44,
        12,
        -43,
      ], paper);
    }, -.23 + .42 * _swingPhase(0));
    fill(
      Path()
        ..moveTo(0, 87)
        ..lineTo(360, 96)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }

  void _shofar() {
    wash(dark ? 0x425674 : 0xd8d4c1);
    const brown = 0x85472a, amber = 0xc98542, ivory = 0xffdf9b;
    // A folded tallit lies diagonally beneath a ridged ram's horn.
    poly([0, 8, 360, 65, 360, 100, 0, 100], paper);
    for (final (y, w) in [(17, 2), (24, 7), (32, 2), (39, 3)]) {
      line(0, y, 360, y + 57, 0x355984, w);
    }
    for (int i = 0; i < 12; i++) {
      final x = 12 + i * 6;
      line(x, 54 + x * .16, x - 13, 88 + i % 4 * 3, 0xb7ada0, 3);
      line(x + 1, 54 + x * .16, x - 12, 88 + i % 4 * 3, paper, 2);
    }
    oval(174, 84, 103, 7, 0xb6a993);
    final horn = Path()
      ..moveTo(266, 49)
      ..cubicTo(204, 45, 198, 90, 154, 86)
      ..cubicTo(104, 82, 92, 49, 76, 45)
      ..lineTo(123, 10)
      ..cubicTo(124, 76, 169, 66, 201, 51)
      ..quadraticBezierTo(231, 36, 265, 43)
      ..close();
    fill(horn, brown);
    c.save();
    c.clipPath(horn);
    stroke(
      Path()
        ..moveTo(98, 23)
        ..cubicTo(130, 113, 187, 60, 224, 50)
        ..quadraticBezierTo(235, 45, 271, 46),
      amber,
      22,
    );
    stroke(
      Path()
        ..moveTo(104, 24)
        ..cubicTo(134, 98, 170, 66, 211, 51)
        ..quadraticBezierTo(238, 39, 271, 46),
      ivory,
      6,
    );
    for (int i = 0; i < 15; i++) {
      final x = 95 + i * 8;
      stroke(
        Path()
          ..moveTo(x + 29, 13)
          ..quadraticBezierTo(x - 22 + i * 3, 54, x + i * 2, 89),
        fade(brown, .45),
        2,
      );
    }
    box(100 + 167 * t, 10, 12, 90, fade(paper, .22 * _swell));
    c.restore();
    at(100, 28, 1, () {
      oval(0, 0, 31, 13, ivory);
      oval(0, 0, 27, 10, brown);
      oval(3, 1, 23, 8, 0x442c26);
    }, -.65);
    for (final x in [4.0, 356.0]) {
      final d = x == 4 ? 1 : -1;
      stroke(
        Path()
          ..moveTo(x, 95)
          ..quadraticBezierTo(x + d * 28, 63, x + d * 37, 23),
        0x686c3c,
        2,
      );
      for (int i = 0; i < 7; i++) {
        _blade(
          x + d * (9 + i * 5),
          84 - i * 10,
          29,
          d * (i.isEven ? 1.1 : -.44),
          0x81914a,
          0x485f43,
        );
      }
    }
    poly([0, 88, 196, 97, 360, 83, 360, 101, 0, 101], ink);
  }

  void _gates() {
    wash(dark ? 0x9e5052 : 0xed8050);
    for (int i = 0; i < 3; i++) {
      dot(180, 69 + 6 * _swell, 49 - i * 12, [0xfca756, 0xffc768, 0xffedac][i]);
    }
    for (int i = 0; i < 40; i++) {
      final x = i * 10, y = 63 + (i * 17) % 12;
      box(x, y, 11, 26, 0xb85e4b);
      if (i % 4 == 1) {
        dot(x + 6, y, 5, 0xb85e4b);
      }
      box(x + 2, y + 5, 3, 4, 0x773e44);
    }
    box(0, 77, 360, 24, 0x85404a);
    poly([106, 99, 166, 77, 195, 77, 254, 99], 0xf8b263);
    for (final x in [0, 360]) {
      c.save();
      c.translate(x.toDouble(), 0);
      if (x != 0) c.scale(-1, 1);
      // Freestanding gateposts, with a cypress walk behind the low wall.
      for (int i = 0; i < 4; i++) {
        final a = 10 + i * 17;
        oval(a, 48 + i * 4, 9 - i, 33 - i * 6, 0x63364b);
      }
      box(0, 66, 85, 32, ink);
      box(0, 63, 85, 4, 0xbb674a);
      box(74, 17, 40, 80, ink);
      box(102, 17, 12, 80, 0x7e4350);
      box(70, 14, 48, 6, ink);
      box(70, 17, 48, 2, 0xed9962);
      poly([70, 14, 94, 3, 118, 14], 0x7e4350);
      box(70, 83, 48, 14, ink);
      box(70, 81, 48, 2, 0xf1975a);
      for (int j = 0; j < 3; j++) {
        box(80 + 8 * j, 25, 3, 50, 0x7e4350, 1.5);
      }
      // Inward-turning lattice doors leave a narrow shaft of light.
      c.translate(114, 0);
      c.scale(1 + .29 * _swell, 1);
      poly([0, 26, 38, 10, 38, 84, 0, 94], 0x613847);
      for (int i = 0; i < 5; i++) {
        final a = 3 + i * 7;
        box(a, 29 - a * .4, 3, 56 + a * .16, 0xc67945);
        poly([a - 2, 50, a + 1, 42, a + 4, 50, a + 1, 58], 0xffc469);
      }
      dot(34, 63, 3, 0xffc469);
      c.restore();
    }
    box(0, 94, 360, 7, ink);
  }

  void _lotusPond() {
    wash(dark ? 0x116668 : 0x43b1aa);
    // Shafts of light broken by ripples and overlapping notched pads.
    for (int i = 0; i < 44; i++) {
      final x = i * 71 % 349, y = 14 + i * 13 % 81;
      line(
        x,
        y,
        x + 6 + i % 23 + 4 * _swingPhase(i * .36),
        y,
        fade(paper, .39),
        1.4,
      );
    }
    for (final (x, y, s) in [
      (59, 38, .86),
      (145, 54, .53),
      (308, 40, .67),
      (0, 84, 1.0),
      (121, 88, 1.08),
      (247, 79, 1.41),
      (347, 89, 1.02),
    ]) {
      at(x, y, s, () {
        oval(0, 4, 61, 15, 0x146766);
        fill(
          Path()
            ..moveTo(0, 0)
            ..lineTo(-54, 7)
            ..cubicTo(-97, -18, 68, -27, 61, 0)
            ..quadraticBezierTo(52, 22, -37, 13),
          0x24856a,
        );
        for (int i = 0; i < 5; i++) {
          line(
            0,
            0,
            51 * math.cos(i * .9 - 2.3),
            12 * math.sin(i * .9 - 2.3),
            0x7fba70,
          );
        }
      }, .12 * _swingPhase(x * .1));
    }
    for (final (x, y, s) in [(58, 54, .69), (296, 43, .72), (208, 75, 1.43)]) {
      at(x, y, s, () {
        oval(0, 3, 30, 5, 0x0d5c53);
        for (int i = -2; i < 3; i++) {
          _blade(
            0,
            0,
            39 - i * i * 2,
            i * (.41 + .07 * _swingPhase(x * .02)),
            paper,
            0xf5b9bd,
          );
        }
        dot(0, -11, 9, 0xffac25);
        for (final j in [-1, 1]) {
          _blade(0, 0, 33, j * 1.25, 0xf8748d, 0xcc3868);
          _blade(0, 0, 24, j * .86, 0xfa91a0, 0xf15b80);
        }
        _blade(0, 0, 18, 0, 0xf8708e, 0xdd3966);
      });
    }
    // A dragonfly skims the surface, its second pair of wings trailing.
    at(112 + 41 * _swell, 23 + 9 * _swingPhase(1), .87, () {
      for (final d in [-1, 1]) {
        for (final a in [.6, 1.26]) {
          at(
            0,
            0,
            1,
            () => oval(-10, 0, 12, 3, fade(paper, .87)),
            d * (a + .12 * _swingPhase(2)),
          );
        }
      }
      line(-23, 0, 5, 0, ink, 2);
      dot(5, 0, 3, ink);
    }, -.28);
    fill(
      Path()
        ..moveTo(0, 86)
        ..quadraticBezierTo(130, 104, 224, 92)
        ..quadraticBezierTo(311, 80, 360, 93)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }

  void _lanterns() {
    wash(dark ? 0x483372 : 0xa586c5);
    for (int i = 0; i < 32; i++) {
      final x = i * 47 % 360, y = 12 + i * 31 % 77;
      dot(x, y, 1, 0xffef9a);
      if (i % 3 == 0) {
        line(x, y - 3, x, y + 3, paper);
        line(x - 2, y, x + 2, y, paper);
      }
    }
    // Cut paper streamers beneath the square and triangular facets.
    for (final (x, y, s, edge, face) in [
      (29, 45, .78, 0x923266, 0xf89889),
      (110, 25, .54, 0xb36b20, 0xffdb73),
      (174, 39, 1.12, 0xc02d50, 0xff9e46),
      (251, 36, .74, 0x156a89, 0x6bc4d1),
      (319, 31, .9, 0xb05a29, 0xffcb56),
    ]) {
      at(x, -1, 1, () {
        line(0, 0, 0, y, ink, 1.3);
        at(0, y, s, () {
          for (int i = -3; i <= 3; i++) {
            final h = 54 - i.abs() * 4, a = i * 4;
            final v = 4 * _swingPhase(i * .9);
            poly([
              a,
              20,
              a + 3,
              20,
              a + 3 + v,
              h,
              a + v,
              h - 2,
            ], i.isEven ? paper : face);
          }
          poly([
            -13,
            -27,
            13,
            -27,
            27,
            -13,
            27,
            13,
            13,
            27,
            -13,
            27,
            -27,
            13,
            -27,
            -13,
          ], edge);
          box(-13, -13, 26, 26, paper);
          for (int i = 0; i < 4; i++) {
            at(0, 0, 1, () {
              poly([-12, -15, 0, -26, 12, -15], face);
              poly([0, -1, -5, -6, 0, -11, 5, -6], face);
              poly([14, -14, 14, -24, 24, -14], paper);
            }, i * math.pi / 2);
          }
          dot(0, 0, 3.2, edge);
        });
      }, .12 * _swingPhase(x * .03));
    }
    for (int i = 0; i < 18; i++) {
      final x = i * 22, y = 83 + 13 * i % 10;
      poly([x - 14, 101, x, y, x + 17, 101], ink);
    }
    box(0, 96, 360, 6, ink);
  }
}
