part of 'festival_art.dart';

extension _Seasonal on _Art {
  void seasonal(Occasion o) {
    switch (o) {
      case Occasion.carnival:
        b ? _lagoon() : _bateria();
      case Occasion.halloween:
        b ? _patch() : _familiar();
      case Occasion.muertos:
        b ? _monarchs() : _ofrenda();
      case Occasion.thanksgiving:
        b ? _turkey() : _lattice();
      case Occasion.oktoberfest:
        b ? _pretzel() : _wiesn();
      case Occasion.patrick:
        b ? _fiddle() : _liffey();
      case Occasion.autumn:
        b ? _moonCakes() : _moonRabbits();
      case Occasion.love:
        b ? _airMail() : _swans();
      default:
        return;
    }
  }

  double get _seasonLift => math.sin(math.pi * t);
  double get _seasonSwing => math.sin(2 * math.pi * t);

  void _bateria() {
    const mint = 0x008c85, red = 0xd93359, gold = 0xffb51c, violet = 0x471b72;
    wash(dark ? 0x63477b : 0xffbd72);
    // Curled feather vanes behind the surdos.
    for (final (x, a, col) in [
      (91, -1.25, violet),
      (98, -.92, mint),
      (107, -.54, red),
      (255, .46, violet),
      (268, .79, red),
      (278, 1.21, mint),
    ]) {
      at(x, 89, 1, () {
        fill(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(-22, -49, -8, -79, 9, -92)
            ..quadraticBezierTo(24, -49, 0, 0),
          col,
        );
        stroke(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(-3, -51, 7, -84),
          gold,
          1.4,
        );
        for (int i = 0; i < 5; i++) {
          final y = -19 - 10 * i;
          line(i, y, i + 9, y - 13, fade(paper, .63), 1.5);
        }
      }, a + .07 * _seasonSwing);
    }
    for (int i = 0; i < 37; i++) {
      at(
        (i * 157) % 363,
        8 + (i * i * 43) % 65 + 13 * _seasonLift,
        .7 + ((i * 3) % 5) * .13,
        () {
          box(-1.6, -3.6, 3.2, 7.2, [red, gold, mint, violet][i % 4], .5);
        },
        i * 1.33 + math.pi * t,
      );
    }
    for (final (x, y, k, a, col) in [
      (118, 57, .72, -.31, mint),
      (246, 50, .84, .32, violet),
      (184, 39, 1.0, -.085, red),
    ]) {
      at(x, y, k, () {
        box(-39, 0, 78, 65, col);
        oval(0, 0, 39, 13, gold);
        box(-39, 0, 78, 5, gold);
        oval(0, 5, 39, 13, gold);
        oval(0, 0, 36, 10, paper);
        for (int i = -2; i < 2; i++) {
          final u = i * 19;
          poly([
            u,
            13,
            u + 10,
            52,
            u + 19,
            13,
            u + 18,
            22,
            u + 10,
            61,
            u,
            19,
          ], gold);
          dot(u + 10, 52, 2.4, paper);
        }
        box(-39, 58, 78, 6, gold);
      }, a);
    }
    for (final (x, a) in [(159, -1.09), (206, 1.14)]) {
      at(x, 34 - 9 * _seasonLift, 1, () {
        line(0, 0, 0, -48, violet, 4);
        dot(0, 0, 8, violet);
        dot(-2, -2, 4, 0x864ab1);
      }, a * (1 + .1 * _seasonLift));
    }
    poly([0, 78, 94, 94, 234, 99, 313, 92, 360, 73, 360, 101, 0, 101], ink);
  }

  void _lagoon() {
    const plum = 0x482662, rose = 0xc05169, gold = 0xffbf54;
    wash(dark ? 0x83528b : 0xffad91);
    dot(220, 47, 29, 0xffedb2);
    // Campanile, palazzi and the arches of the loggia.
    for (int j = 0; j < 14; j++) {
      final x = j * 27, y = 45 + (j * 17) % 13;
      box(x, y, 28, 25, mix(sky, plum, .52));
      poly([x - 2, y, x + 12, y - 5, x + 31, y], rose);
      for (int i = 0; i < 3; i++) {
        box(x + 4 + i * 8, y + 4, 4, 14, plum, 2);
      }
    }
    box(88, 26, 16, 42, rose);
    box(98, 26, 6, 42, plum);
    box(86, 20, 20, 10, paper);
    poly([85, 20, 96, 3, 107, 20], 0x1f6269);
    for (int i = 0; i < 4; i++) {
      box(88 + 4.5 * i, 22, 2.5, 7, plum, 1.3);
    }
    box(16, 49, 62, 19, plum);
    for (int i = 0; i < 6; i++) {
      box(18 + i * 10, 51, 7, 22, 0xffc793, 4);
    }
    box(0, 65, 360, 35, 0x497793);
    for (int i = 0; i < 30; i++) {
      final x = (i * 79) % 360;
      line(
        x,
        68 + (i * 7) % 24,
        x + 10 + i % 16,
        68 + (i * 7) % 24,
        x > 180 && x < 250 ? gold : 0x91d1c8,
        1.4,
      );
    }
    at(150 + 16 * _seasonLift, 80 + _seasonSwing * 2, 1, () {
      fill(
        Path()
          ..moveTo(-65, -14)
          ..quadraticBezierTo(-28, 1, 42, -6)
          ..quadraticBezierTo(63, -8, 69, -23)
          ..quadraticBezierTo(64, 1, 34, 3)
          ..lineTo(-37, 3)
          ..quadraticBezierTo(-56, 1, -65, -14),
        ink,
      );
      poly([67, -19, 65, -27, 75, -28, 71, -19, 71, -11, 67, -11], paper);
      box(-16, -15, 27, 11, plum, 4);
      line(-17, -14, 11, -14, gold, 2);
      line(-36, -19, -59, 6, ink, 2);
    });
    // A gilded half mask suspended from the side of the frame.
    at(299, 49, 1, () {
      for (final s in [-1.0, 1.0]) {
        c.save();
        c.scale(s, 1);
        fill(
          Path()
            ..moveTo(-1, -7)
            ..quadraticBezierTo(17, -22, 51, -30)
            ..cubicTo(39, 8, 29, 21, 11, 14)
            ..lineTo(-1, 25),
          gold,
        );
        fill(
          Path()
            ..moveTo(0, -4)
            ..quadraticBezierTo(23, -19, 46, -24)
            ..quadraticBezierTo(34, 22, 8, 9)
            ..lineTo(0, 19),
          plum,
        );
        fill(
          Path()
            ..moveTo(7, 3)
            ..quadraticBezierTo(15, -8, 32, -6)
            ..quadraticBezierTo(25, 8, 7, 3),
          paper,
        );
        for (int i = 0; i < 5; i++) {
          dot(8 + i * 6, -6 - i * 2.5, 1.4, gold);
        }
        c.restore();
      }
      poly([0, -18, 6, -8, 0, 2, -6, -8], 0x11b4ac);
    }, .13 + .08 * _seasonSwing);
    box(0, 95, 360, 7, ink);
  }

  void _familiar() {
    const night = 0x201532, window = 0xffb347;
    wash(dark ? 0xa980b9 : 0x75558d);
    dot(222, 43, 38, 0xffebb7);
    for (int i = 0; i < 12; i++) {
      final x = i * 32 - 10, y = 48 + i * 19 % 27;
      final tone = mix(0x48254f, 0x8971ad, (i % 4) / 5);
      box(x, y, 34, 52, tone);
      poly([x - 7, y, x + 11, y - 16 - i % 5, x + 37, y], tone);
      box(x + 20, y - 17, 5, 18, tone);
      for (int j = 0; j < 3; j++) {
        box(x + 3 + 9 * j, y + 4, 4, 8, (j + i) % 3 == 0 ? window : night, 2);
      }
    }
    for (final (x, y, k) in [
      (78, 20, .85),
      (113, 30, .56),
      (269, 25, .56),
      (292, 13, .42),
    ]) {
      at(x + 18 * _seasonLift, y + 6 * _seasonSwing, k, () {
        c.scale(1, 1 + math.sin(8 * t * math.pi) * .47);
        fill(
          Path()
            ..moveTo(-17, -6)
            ..quadraticBezierTo(-8, -8, -3, -2)
            ..lineTo(-2, -6)
            ..lineTo(1, -3)
            ..lineTo(3, -6)
            ..lineTo(3, -2)
            ..quadraticBezierTo(9, -9, 17, -6)
            ..quadraticBezierTo(11, -4, 11, 1)
            ..quadraticBezierTo(4, -1, 0, 8)
            ..quadraticBezierTo(-3, 0, -11, 1)
            ..quadraticBezierTo(-11, -4, -17, -6),
          night,
        );
      });
    }
    poly([
      0,
      88,
      78,
      70,
      115,
      80,
      179,
      73,
      250,
      75,
      306,
      87,
      360,
      67,
      360,
      101,
      0,
      101,
    ], ink);
    box(146, 73, 81, 27, night);
    box(139, 72, 94, 6, night, 1);
    line(151, 80, 222, 80, 0x4d395e, 2);
    stroke(
      Path()
        ..moveTo(166, 67)
        ..cubicTo(132, 83, 123, 56, 138, 51)
        ..quadraticBezierTo(150 + 7 * _seasonSwing, 46, 145, 37),
      night,
      6,
    );
    oval(178, 62, 22, 13, night);
    oval(195, 55, 12, 20, night);
    at(199, 37, 1, () {
      poly([-15, -16, -5, -9, 6, -9, 16, -16, 14, 3, -14, 3], night);
      oval(0, 0, 15, 12, night);
      for (final s in [-1, 1]) {
        oval(6 * s, 0, 3.4, 3 - .28 * _seasonLift, window);
        oval(6 * s, 0, 1, 3, night);
        for (int j = 0; j < 2; j++) {
          line(9 * s, 4, 20 * s, 3 + 4 * j, night);
        }
      }
      poly([-2, 4, 2, 4, 0, 6], 0xf79c96);
    }, .14 * _seasonSwing);
    line(188, 47, 205, 49, 0xe35a35, 3);
    dot(204, 52, 2.3, window);
    box(0, 97, 360, 5, ink);
  }

  void _patch() {
    final vine = dark ? 0x1e1830 : 0x383151;
    const rind = 0xe36026, light = 0xffed85;
    wash(dark ? 0xde7255 : 0xf28f49);
    for (int i = 0; i < 22; i++) {
      final x = i * 19 - 10, y = 26 + ((i * 23) % 33);
      poly([
        x,
        90,
        x + 3,
        y,
        x + 9,
        y - 8,
        x + 15,
        y,
        x + 15,
        90,
      ], mix(sky, vine, .39));
    }
    box(0, 58, 360, 5, mix(sky, vine, .45));
    fill(
      Path()
        ..moveTo(0, 57)
        ..quadraticBezierTo(189, 110, 360, 54)
        ..lineTo(360, 103)
        ..lineTo(0, 103),
      vine,
    );
    for (final (x, y, k, a) in [
      (29, 65, .67, -.28),
      (328, 68, .66, .17),
      (91, 59, .91, .17),
      (261, 69, .93, -.13),
      (178, 55, 1.21, -.09),
    ]) {
      at(x, y, k, () {
        stroke(
          Path()
            ..moveTo(0, -19)
            ..quadraticBezierTo(-6, -30, 5, -36)
            ..lineTo(9, -35),
          vine,
          6,
        );
        stroke(
          Path()
            ..moveTo(1, -27)
            ..cubicTo(37, -51, 32, -13, 19, -25)
            ..quadraticBezierTo(17, -30, 23, -30),
          vine,
          1.6,
        );
        oval(0, 1, 39, 26, 0xbe411d);
        for (int j = -1; j <= 1; j++) {
          oval(j * 20, 0, 17, 25, rind);
        }
        oval(0, 0, 15, 27, 0xff9321);
        final glow = mix(light, paper, .7 * _seasonLift);
        if (x == 91 || x == 261) {
          for (final s in [-1, 1]) {
            if (x == 261) {
              oval(s * 15, -7, 6, 7, glow);
            } else {
              stroke(
                Path()
                  ..moveTo(s * 21.0, -5)
                  ..quadraticBezierTo(s * 15.0, -16, s * 9.0, -5),
                glow,
                4,
              );
            }
          }
        } else {
          poly([-26, -3, -15, -15, -7, -3], glow);
          poly([26, -3, 15, -15, 7, -3], glow);
        }
        poly([-3, 3, 0, -3, 4, 3], glow);
        if (x == 261) {
          oval(0, 12, 7, 6, glow);
        } else {
          fill(
            Path()
              ..moveTo(-26, 5)
              ..lineTo(-15, 9)
              ..lineTo(-14, 13)
              ..lineTo(-9, 13)
              ..lineTo(-9, 9)
              ..lineTo(11, 9)
              ..lineTo(11, 13)
              ..lineTo(16, 12)
              ..lineTo(16, 8)
              ..lineTo(25, 4)
              ..quadraticBezierTo(4, 32, -26, 5),
            glow,
          );
        }
      }, a);
    }
    at(301, 17 + 13 * _seasonLift, 1, () {
      line(0, -50, 0, 0, vine);
      for (int j = 0; j < 4; j++) {
        for (final s in [-1, 1]) {
          stroke(
            Path()
              ..moveTo(0, 0)
              ..lineTo(8.0 * s, -5.0 + 3 * j)
              ..lineTo(12.0 * s, -3.0 + 4 * j),
            vine,
            1.4,
          );
        }
      }
      dot(0, 0, 6, vine);
      dot(-2, 1, 1, paper);
      dot(2, 1, 1, paper);
    });
    poly([0, 76, 73, 91, 206, 95, 303, 89, 360, 80, 360, 101, 0, 101], ink);
  }

  void _cempasuchil(num x, num y, num r) {
    at(x, y, r, () {
      for (int j = 0; j < 10; j++) {
        final a = j * math.pi / 5;
        dot(.68 * math.sin(a), .68 * math.cos(a), .37, 0xff830d);
      }
      for (int j = 0; j < 7; j++) {
        final a = j * math.pi * 2 / 7;
        dot(.42 * math.sin(a), .42 * math.cos(a), .3, 0xffc937);
      }
      dot(0, 0, .34, 0xdc521b);
    });
  }

  void _ofrenda() {
    const teal = 0x056660, magenta = 0xbc2663, gold = 0xf7b444;
    wash(dark ? 0x7c345f : 0xf7976e);
    box(117, 47, 126, 40, teal);
    box(58, 67, 244, 22, magenta);
    box(0, 84, 360, 17, ink);
    for (int i = 0; i < 20; i++) {
      dot(66 + 12 * i, 68, 6, paper);
      dot(66 + 12 * i, 69, 2, magenta);
    }
    // A framed flower rests on the highest tier.
    box(155, 7, 50, 54, 0x773a47, 3);
    box(158, 10, 44, 48, gold);
    box(161, 13, 38, 42, 0x9ad8cd);
    line(180, 30, 180, 55, teal, 2);
    oval(174, 46, 6, 3, teal);
    oval(186, 50, 6, 3, teal);
    _cempasuchil(180, 30, 13);
    for (final (x, y, h) in [
      (40, 84, 26),
      (106, 67, 30),
      (133, 67, 41),
      (223, 67, 32),
      (246, 67, 24),
      (311, 84, 41),
    ]) {
      box(x - 6, y - h, 12, h, paper, 2);
      box(x + 2, y - h, 4, h, 0xffdea1, 2);
      at(x, y - h, 1, () {
        dot(0, -6, 15, fade(gold, .27));
        fill(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(-9, -6, 2, -17)
            ..quadraticBezierTo(8, -3, 0, 0),
          0xffa11e,
        );
        oval(0, -5, 2.2, 4, paper);
      }, .24 * math.sin(6 * math.pi * t + x));
    }
    oval(181, 79, 27, 5, paper);
    oval(181, 74, 20, 9, 0xc15d27);
    for (int s in [-1, 1]) {
      stroke(
        Path()
          ..moveTo(181, 66)
          ..quadraticBezierTo(181.0 + 10 * s, 68, 181.0 + 13 * s, 80),
        0xffbd60,
        3,
      );
    }
    dot(181, 66, 4, 0xfca54c);
    for (int i = 0; i < 22; i++) {
      if (i >= 9 && i <= 12) continue;
      _cempasuchil(12 + i * 16, 83 + (i % 3) * 3, 8 + i % 4);
    }
    for (final x in [73, 259]) {
      for (int i = 0; i < 3; i++) {
        _cempasuchil(x + i * 11, 58 + i % 2 * 4, 9 - i % 2);
      }
    }
  }

  void _monarchs() {
    wash(dark ? 0x603979 : 0xffb177);
    const wing = 0x312039;
    for (int i = 0; i < 15; i++) {
      final x = (i * 73) % 360 + _seasonSwing * 7;
      final y = 6 + (i * 13) % 43;
      oval(x, y, 3, 1.3, i.isEven ? 0xf69d26 : 0xd34c36);
    }
    for (int j = 0; j < 26; j++) {
      final x = j * 15, y = 66 + (j * 13) % 26;
      line(x, y, x - 7, 101, 0x165955, 2);
      _cempasuchil(x, y, 9 + (j * 7) % 6);
    }
    for (final (x, y, k, a) in [
      (86, 46, .55, -.37),
      (195, 51, .91, .13),
      (280, 48, .45, .45),
    ]) {
      at(x + 16 * _seasonLift, y - 3 * _seasonLift, k, () {
        c.scale(1 - .26 * math.sin(5 * math.pi * t).abs(), 1);
        for (final s in [-1.0, 1.0]) {
          c.save();
          c.scale(s, 1);
          fill(
            Path()
              ..moveTo(0, 3)
              ..cubicTo(5, -13, 34, -27, 42, -22)
              ..quadraticBezierTo(43, -5, 28, 2)
              ..cubicTo(37, 22, 13, 30, 0, 5),
            wing,
          );
          poly([3, 1, 13, -11, 35, -19, 26, -5], 0xff8621);
          poly([7, 3, 24, 2, 23, 14, 13, 16], 0xf45c26);
          for (int i = 0; i < 3; i++) {
            line(2, 2, 25 + i * 6, -17 + i * 4, wing, 1.3);
            dot(39 - i * 3, -15 + i * 6, 1.4, paper);
            dot(16 + 5 * i, 19 - i * 4, 1.2, paper);
          }
          line(1, -5, 6, -12, wing);
          c.restore();
        }
        oval(0, 1, 2, 11, wing);
      }, a);
    }
    fill(
      Path()
        ..moveTo(0, 79)
        ..quadraticBezierTo(175, 113, 360, 77)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      ink,
    );
  }

  void _lattice() {
    const burnt = 0xb34d2e, butter = 0xffc55d, berry = 0x891f3a;
    wash(dark ? 0x684134 : 0xffbf83);
    box(0, 54, 360, 47, burnt);
    for (int j = 0; j < 17; j++) {
      box(j * 22, 54, 10, 47, fade(paper, .34));
    }
    for (int j = 0; j < 4; j++) {
      box(0, 56 + 12 * j, 360, 5, fade(paper, .32));
    }
    oval(182, 79, 108, 16, 0x7a3b38);
    oval(182, 74, 108, 15, paper);
    // Cross-weave, clipped to the fruit filling.
    poly([101, 54, 263, 54, 249, 75, 115, 75], burnt);
    oval(182, 72, 69, 9, burnt);
    for (int i = 0; i < 56; i++) {
      final a = math.pi * i / 28;
      dot(
        182 + 79 * math.cos(a),
        53 + 22 * math.sin(a),
        6,
        i.isEven ? 0xf69736 : butter,
      );
    }
    final crust = Path()
      ..addOval(
        Rect.fromCenter(center: const Offset(182, 52), width: 147, height: 38),
      );
    fill(crust, berry);
    c.save();
    c.clipPath(crust);
    for (int i = 0; i < 13; i++) {
      final x = 61 + i * 14;
      line(x, 28, x + 46, 76, butter, 6);
      line(x + 46, 28, x, 76, 0xf9953b, 6);
    }
    c.restore();
    for (int i = 0; i < 3; i++) {
      at(153 + i * 27, 29, 1, () {
        stroke(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(12, -10, -14, -12, 1, -24),
          dark ? paper : 0xc3764d,
          2,
        );
      }, .1 + .23 * _seasonSwing);
    }
    for (final (x, y, k) in [(68, 58, 1.0), (289, 51, .81), (321, 64, .76)]) {
      at(x, y, k, () {
        oval(-7, 0, 15, 19, berry);
        oval(7, 0, 15, 19, 0xe54927);
        line(0, -11, 4, -29, ink, 3);
        fill(
          Path()
            ..moveTo(1, -21)
            ..quadraticBezierTo(-14, -18, -20, -31)
            ..quadraticBezierTo(-4, -33, 1, -21),
          0x487443,
        );
        oval(13, -7, 3, 5, 0xff9554);
      });
    }
    box(0, 96, 360, 5, ink);
  }

  void _turkey() {
    const sepia = 0x562a29, rust = 0xb14b25, straw = 0xfba632;
    wash(dark ? 0x966044 : 0xffbc64);
    dot(278, 42, 28, 0xffefc6);
    fill(
      Path()
        ..moveTo(0, 54)
        ..quadraticBezierTo(128, 37, 225, 68)
        ..lineTo(360, 45)
        ..lineTo(360, 100)
        ..lineTo(0, 100),
      0xd17837,
    );
    for (int i = 0; i < 15; i++) {
      at(14 + 25 * i, 98, .48 + (i * 7) % 5 * .13, () {
        line(0, 0, 0, -60, 0x8e4325, 2);
        for (int j = 0; j < 5; j++) {
          for (final s in [-1, 1]) {
            line(0, -32 - 6 * j, 6 * s, -41 - 6 * j, straw, 4);
          }
        }
      }, .28 * math.sin(i) + .09 * _seasonSwing);
    }
    fill(
      Path()
        ..moveTo(0, 79)
        ..quadraticBezierTo(211, 107, 360, 67)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
    for (int i = -5; i <= 5; i++) {
      at(151, 75, 1, () {
        oval(0, -37, 12, 34, sepia);
        oval(0, -42, 10, 26, straw);
        oval(0, -36, 10, 25, rust);
        oval(0, -29, 9, 24, sepia);
        line(0, -23, 0, -48, 0xd66a31, 1.4);
      }, i * (.247 + .023 * _seasonLift));
    }
    for (final x in [159, 181]) {
      line(x, 75, x - 3, 92, straw, 3);
      line(x - 3, 91, x + 6, 91, straw, 2);
    }
    oval(167, 66, 40, 19, 0x23323c);
    fill(
      Path()
        ..moveTo(118, 70)
        ..quadraticBezierTo(158, 29, 182, 64)
        ..quadraticBezierTo(173, 89, 118, 70),
      rust,
    );
    for (int j = 0; j < 4; j++) {
      stroke(
        Path()
          ..moveTo(130 + 9.0 * j, 66)
          ..quadraticBezierTo(140 + 9.0 * j, 75, 144 + 9.0 * j, 61),
        straw,
        2,
      );
    }
    at(191, 65, 1, () {
      stroke(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(15, -6, 12, -26),
        0x205464,
        16,
      );
      dot(13, -28, 12, 0x26838b);
      poly([22, -32, 37, -25, 22, -23], straw);
      oval(21, -19, 5, 12, 0xd83228);
      dot(16, -31, 3.3, paper);
      dot(17, -31, 2, ink);
    }, .19 * _seasonLift);
  }

  void _wiesn() {
    const blue = 0x105590, red = 0xdb4038, yellow = 0xffb91c;
    wash(dark ? 0x415d8b : 0xffe1b5);
    for (final (x, y) in [(58, 27), (226, 29), (300, 18)]) {
      box(x - 34, y, 73, 6, fade(paper, .8), 3);
      oval(x, y, 16, 9, paper);
      dot(x + 11, y, 6, paper);
    }
    for (int j = 0; j < 16; j++) {
      final x = j * 24, y = 55 + (j * 17) % 17;
      box(x, y, 25, 36, mix(sky, blue, .62));
      poly([x - 4, y, x + 12, y - 9, x + 27, y], blue);
    }
    // Each gondola hangs upright while the wheel advances by one seat.
    for (final r in [27.0, 39.0]) {
      stroke(
        Path()
          ..addOval(Rect.fromCircle(center: const Offset(133, 46), radius: r)),
        blue,
        1.4,
      );
    }
    for (int j = 0; j < 14; j++) {
      final a = 2 * math.pi * (j + t) / 14,
          x = 133 + 39 * math.sin(a),
          y = 46 - 39 * math.cos(a);
      line(133, 46, x, y, blue, 1);
      line(133, 46, x, y, paper, .5);
      box(x - 5, y, 10, 8, red, 2);
      box(x - 3.5, y + 1, 7, 4, paper);
      line(x - 5, y, x + 5, y, yellow, 2);
    }
    for (final x in [111, 155]) {
      line(133, 46, x, 97, blue, 4);
    }
    dot(133, 46, 8, yellow);
    dot(133, 46, 4, red);
    for (final (x, y, k, col) in [
      (205, 51, .72, red),
      (310, 43, .92, red),
      (39, 41, 1.06, blue),
      (253, 31, 1.24, blue),
    ]) {
      at(x, y, k, () {
        line(0, 0, 0, -7, ink, 1.5);
        dot(0, -8, 3.6, yellow);
        box(-46, 31, 92, 28, paper);
        box(-36, 38, 72, 23, blue);
        for (int j = -5; j < 5; j++) {
          poly([0, 0, j * 10, 29, j * 10 + 10, 29], j.isEven ? paper : col);
          box(j * 10, 28, 10, 7, j.isEven ? paper : col, 3);
        }
        for (int j = -3; j <= 3; j++) {
          dot(j * 10, 42, 2, yellow);
        }
      });
    }
    box(0, 92, 360, 9, ink);
  }

  void _pretzel() {
    const blue = 0x16629b, brown = 0x88300e, crust = 0xd46716;
    wash(dark ? 0x344f70 : 0xb1d9ed);
    for (int j = 0; j < 3; j++) {
      for (int i = 0; i < 10; i++) {
        final x = i * 46 - 11 + j * 16;
        poly([
          x,
          22 + j * 26,
          x + 15,
          1 + j * 26,
          x + 43,
          22 + j * 26,
          x + 28,
          43 + j * 26,
        ], fade(blue, .26));
      }
    }
    box(0, 75, 360, 26, 0x794427);
    box(0, 79, 360, 3, 0xb86f38);
    for (final (x, a) in [(48, -.41), (87, .1), (297, -.41), (324, .42)]) {
      at(x, 88, 1, () {
        line(0, 0, 0, -53, 0x225d48, 3);
        for (int i = 0; i < 5; i++) {
          for (final s in [-1, 1]) {
            line(0, -24 - i * 7, 8 * s, -35 - i * 7, 0xd89114, 6);
          }
        }
        line(0, -51, 0, -69, 0xf7b129, 5);
      }, a + .08 * _seasonSwing);
    }
    oval(184, 89, 99, 7, 0x562d29);
    at(184, 52 - 4 * _seasonLift, 1, () {
      final loop = Path()
        ..moveTo(-40, 24)
        ..cubicTo(-11, 8, 13, -35, 43, -35)
        ..cubicTo(90, -35, 78, 30, 0, 30)
        ..cubicTo(-80, 30, -90, -35, -43, -35)
        ..cubicTo(-10, -35, 3, 9, 39, 24);
      stroke(loop, brown, 20);
      stroke(loop, crust, 14);
      stroke(loop, 0xf79026, 9);
      final twist = Path()
        ..moveTo(-12, 2)
        ..lineTo(14, -19);
      stroke(twist, brown, 19);
      stroke(twist, crust, 14);
      stroke(twist, 0xf79026, 9);
      stroke(
        Path()
          ..moveTo(-39, 19)
          ..quadraticBezierTo(-7, 34, 32, 22),
        0xffce7a,
        4,
      );
      for (final s in [-1, 1]) {
        for (final (x, y) in [
          (16, 30),
          (40, -33),
          (45, 21),
          (65, -9),
          (24, -24),
          (50, -34),
          (60, 4),
          (31, 28),
          (11, -11),
        ]) {
          line(x * s, y, x * s + 1.6, y - 1, paper, 2.5);
        }
      }
    }, -.095 * _seasonSwing);
    box(0, 96, 360, 5, ink);
  }

  void _liffey() {
    const green = 0x05614c, river = 0x218479;
    wash(dark ? 0x35716e : 0xfff1bd);
    dot(203, 34, 22, 0xffdb74);
    // The Spire above the quays and a Georgian terrace.
    poly([125, 52, 128, 5, 130, 52], green);
    for (int i = 0; i < 18; i++) {
      final x = i * 21 - 5, y = 30 + (i * 11) % 19;
      final tone = [0xb9562f, green, 0xd78d47, 0x3b6955, 0x975440][i % 5];
      box(x, y, 22, 39, tone);
      box(x + 4, y - 6, 4, 7, tone);
      box(x - 1, y, 23, 2, 0x244640);
      for (int j = 0; j < 6; j++) {
        box(x + 3 + 6 * (j % 3), y + 5 + 9 * (j ~/ 3), 3, 5, 0xffe8bf, 1);
      }
    }
    box(0, 64, 360, 36, river);
    for (int i = 0; i < 52; i++) {
      final x = (i * 73) % 360 + _seasonSwing * 5, y = 66 + (i * 11) % 31;
      line(x, y, x + 4 + i % 15, y, [0x62bf9e, 0xffca78, green][i % 3], 1.2);
    }
    // Ha'penny Bridge. Curve of the railing is parallel to the rib.
    double deck(double x) => 43 + 36 * ((x - 177) / 158) * ((x - 177) / 158);
    for (int j = 0; j < 47; j++) {
      final x = 16 + 7.0 * j;
      line(x, deck(x) - 13, x, deck(x), paper, 1.5);
      line(x, deck(x), x + 7, deck(x + 7) - 12, paper, 1);
    }
    for (final (offset, col, w) in [
      (2.0, green, 6),
      (-1.0, 0xffe2a5, 4),
      (-13.0, paper, 2),
    ]) {
      stroke(
        Path()
          ..moveTo(19, 79 + offset)
          ..quadraticBezierTo(177, 7 + offset, 335, 79 + offset),
        col,
        w,
      );
    }
    for (final x in [73.0, 177.0, 281.0]) {
      final y = deck(x);
      stroke(
        Path()
          ..moveTo(x - 10, y - 1)
          ..quadraticBezierTo(x, y - 45, x + 10, y - 1),
        green,
        2,
      );
      line(x, y - 20, x, y - 30, green, 2);
      dot(x, y - 32, 4, green);
      dot(x, y - 32, 2, 0xffc646);
    }
    _birds(153, 13);
    poly([
      0,
      66,
      46,
      76,
      54,
      94,
      280,
      96,
      317,
      75,
      360,
      65,
      360,
      102,
      0,
      102,
    ], ink);
  }

  void _clover(num x, num y, num k, num a, Object tone) {
    at(x, y, k, () {
      stroke(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(0, 12, -10, 21),
        tone,
        2,
      );
      for (int i = -1; i <= 1; i++) {
        at(0, 0, 1, () {
          fill(
            Path()
              ..moveTo(0, 1)
              ..cubicTo(-24, -9, -10, -28, 0, -18)
              ..cubicTo(9, -28, 23, -9, 0, 1),
            tone,
          );
          stroke(
            Path()
              ..moveTo(-6, -11)
              ..lineTo(0, -6)
              ..lineTo(6, -11),
            fade(paper, .4),
            1.5,
          );
        }, 1.68 * i);
      }
    }, a);
  }

  void _fiddle() {
    const emerald = 0x087457,
        light = 0x68aa39,
        wood = 0x7a2f14,
        strings = 0xffeca0,
        sound = 0x372d20;
    wash(dark ? 0x286146 : 0xffd583);
    for (final (x, y, k, a) in [
      (12, 58, 1.25, .15),
      (46, 30, .8, -.52),
      (62, 68, 1.1, -.87),
      (70, 14, .41, .65),
      (244, 67, .82, .51),
      (293, 60, 1.14, .64),
      (340, 32, 1.3, -.6),
      (245, 14, .39, -.31),
    ]) {
      _clover(x, y, k, a + .19 * _seasonSwing, x.isEven ? emerald : light);
    }
    at(158, 49, 1, () {
      // Carved waist, purfling, fingerboard and the four pegs.
      final body = Path()
        ..moveTo(-59, 0)
        ..cubicTo(-57, -45, -17, -41, -9, -25)
        ..quadraticBezierTo(8, -11, 13, -27)
        ..cubicTo(39, -37, 53, -17, 52, 0)
        ..cubicTo(53, 18, 39, 37, 13, 27)
        ..quadraticBezierTo(8, 11, -9, 25)
        ..cubicTo(-17, 41, -57, 45, -59, 0);
      fill(body, wood);
      stroke(body, sound, 2);
      at(0, 0, .94, () {
        fill(body, 0xca5c19);
        stroke(body, 0xffb33a, 1);
      });
      box(49, -5, 79, 10, wood, 3);
      dot(128, 0, 8, wood);
      dot(128, 0, 4, 0xe78727);
      dot(128, 0, 2, wood);
      for (int i = 0; i < 4; i++) {
        final x = 100 + i * 6, s = i.isEven ? 1 : -1;
        line(x, 0, x, s * 11, sound, 1.7);
        oval(x, 11 * s, 3.5, 3, sound);
      }
      poly([-57, -4, -28, -8, -28, 8, -57, 4], sound);
      poly([16, -8, 99, -4, 99, 4, 16, 8], sound);
      for (final s in [-1.0, 1.0]) {
        stroke(
          Path()
            ..moveTo(-14, s * 11)
            ..cubicTo(-17, s * 21, 7, s * 8, 4, s * 18),
          sound,
          2,
        );
        dot(-14, s * 11, 2, sound);
        dot(4, 18 * s, 2, sound);
      }
      for (int j = -3; j < 4; j += 2) {
        line(-32, 1.6 * j, 98, .9 * j, strings, .65);
      }
      box(-7, -11, 2, 22, strings);
    }, -.185);
    at(165 + 17 * _seasonSwing, 46 + 5 * _seasonSwing, 1, () {
      line(-78, 0, 85, 0, sound, 2.6);
      line(-79, 4, 85, 4, paper, 1.5);
      box(-79, -1, 13, 7, sound, 1);
      box(82, -1, 4, 6, sound, 1);
    }, .48);
    for (int j = 0; j < 16; j++) {
      _clover(
        j * 25,
        97,
        j % 3 == 0 ? .72 : .44,
        j * .53,
        j % 2 == 0 ? emerald : ink,
      );
    }
    box(0, 96, 360, 6, ink);
  }

  void _moonRabbits() {
    const blue = 0x38376e, moon = 0xffdc83, cloud = 0x8574b8;
    wash(dark ? 0x30315e : 0x7a79b8);
    dot(188, 46, 43, fade(moon, .26));
    dot(188, 46, 39, moon);
    dot(192, 43, 33, 0xffe9ac);
    dot(203, 23, 5, 0xffdf8c);
    dot(212, 31, 3, 0xffdf8c);
    for (final (x, y, k) in [
      (58, 30, 1.05),
      (123, 51, .84),
      (245, 38, .55),
      (306, 58, 1.5),
    ]) {
      at(x + 10 * _seasonLift, y, k, () {
        box(-44, 0, 92, 4, cloud, 2);
        for (final (a, r) in [(-17, 7), (-7, 11), (5, 6), (12, 4)]) {
          dot(a, 0, r, cloud);
        }
        line(-21, 7, 51, 7, cloud, 1.4);
      });
    }
    // Osmanthus branch, with its four-petalled yellow blossoms.
    stroke(
      Path()
        ..moveTo(365, 0)
        ..quadraticBezierTo(321, 18, 256, 16),
      blue,
      4,
    );
    stroke(
      Path()
        ..moveTo(308, 14)
        ..quadraticBezierTo(311, 30, 267, 41),
      blue,
      2,
    );
    for (final (x, y, a) in [
      (265, 16, -.6),
      (292, 15, 1.24),
      (313, 8, -.12),
      (288, 35, .31),
      (344, 6, 1.7),
    ]) {
      at(x, y, 1, () {
        fill(
          Path()
            ..moveTo(0, 0)
            ..quadraticBezierTo(-5, 11, -27, 3)
            ..quadraticBezierTo(-9, -9, 0, 0),
          blue,
        );
        for (int i = 0; i < 4; i++) {
          dot(
            3 * math.sin(i * math.pi / 2),
            3 * math.cos(i * math.pi / 2),
            2.5,
            moon,
          );
        }
        dot(0, 0, 1.6, 0xdf662a);
      }, a + .08 * _seasonSwing);
    }
    fill(
      Path()
        ..moveTo(0, 63)
        ..quadraticBezierTo(94, 93, 194, 77)
        ..quadraticBezierTo(276, 60, 360, 69)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      blue,
    );
    for (final (x, y, k, s) in [(134, 80, 1.0, 1.0), (226, 77, .78, -1.0)]) {
      at(x, y, k, () {
        c.scale(s, 1);
        oval(-3, -13, 20, 14, paper);
        oval(-6, -12, 14, 12, 0xe3d6ec);
        dot(-23, -13, 6, paper);
        oval(14, -23, 13, 12, paper);
        dot(20, -26, 1.8, ink);
        dot(18, -21, 2.5, 0xf5aca2);
        oval(15, -2, 11, 3, paper);
        for (int j = 0; j < 2; j++) {
          at(9 + j * 6, -29, 1, () {
            oval(0, -10, 4.6, 15, paper);
            oval(0, -11, 2, 10, 0xf6b4b2);
          }, -.86 + j * .61 + .18 * _seasonSwing);
        }
      });
    }
    for (int i = 0; i < 17; i++) {
      final x = i * 22, y = 83 + 12 * math.sin(i * 3.62);
      line(x, 102, x + 7, y, ink, 2);
      oval(x + 8, y - 2, 2.3, 5, moon);
    }
    fill(
      Path()
        ..moveTo(0, 78)
        ..quadraticBezierTo(147, 111, 360, 71)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      ink,
    );
  }

  void _moonCakes() {
    const vermilion = 0xca3229,
        gold = 0xffbb31,
        shadow = 0x8a3815,
        dough = 0xea8019;
    wash(dark ? 0x832334 : 0xffb673);
    for (final (x, h, k) in [
      (45, 41, .95),
      (93, 21, .56),
      (284, 19, .53),
      (322, 36, .96),
    ]) {
      at(x, 0, k, () {
        line(0, 0, 0, h, shadow, 2);
        at(0, h, 1, () {
          box(-3, 17, 6, 26, vermilion, 2);
          dot(0, 26, 4, gold);
          oval(0, 0, 27, 22, 0x9c2334);
          oval(0, 0, 22, 22, vermilion);
          oval(0, 0, 14, 22, 0xf35320);
          for (final s in [-1.0, 1.0]) {
            stroke(
              Path()
                ..moveTo(3 * s, -20)
                ..quadraticBezierTo(14 * s, 0, 3 * s, 20),
              gold,
              1,
            );
            box(-11, s * 20 - 2, 22, 4, shadow, 1);
            line(-11, s * 18, 11, s * 18, gold, 2);
          }
        });
      }, _seasonSwing * .09 * (x.isEven ? 1 : -1));
    }
    box(0, 81, 360, 20, ink);
    oval(178, 83, 106, 13, 0x206061);
    oval(178, 81, 104, 11, paper);
    void cake(num x, num y, double k) {
      at(x, y, k, () {
        box(-42, 0, 84, 17, shadow);
        oval(0, 17, 42, 12, shadow);
        for (int i = 0; i < 9; i++) {
          final a = i * math.pi / 8;
          box(37 * math.cos(a) - 5, 12 * math.sin(a) - 4, 10, 19, dough, 4);
        }
        c.scale(1, .43);
        for (int i = 0; i < 24; i++) {
          final a = i * math.pi / 12;
          dot(38 * math.cos(a), 38 * math.sin(a), 6, 0xffbb4e);
        }
        dot(0, 0, 39, 0xffbb4e);
        dot(0, 0, 35, shadow);
        dot(0, 0, 32, dough);
        for (int i = 0; i < 8; i++) {
          at(0, 0, 1, () {
            oval(0, -19, 7, 12, 0xffcb65);
            oval(0, -19, 3, 7, shadow);
          }, i * math.pi / 4);
        }
        dot(0, 0, 9, shadow);
        dot(0, 0, 6, gold);
      });
    }

    cake(148, 46, .93);
    cake(148, 28, .93);
    cake(215, 53, 1.14);
    for (int j = 0; j < 4; j++) {
      oval(114 + 11 * j, 76 + 4 * math.sin(j * 7), 5, 2, 0xf59d3e);
    }
  }

  void _swans() {
    const rose = 0xc5415c, blush = 0xf7ad99;
    wash(dark ? 0x9d4268 : 0xf39090);
    dot(180, 49, 40, 0xffc07e);
    dot(180, 49, 33, 0xffe3a4);
    box(0, 58, 360, 43, dark ? 0x73446c : 0xc16e89);
    for (int j = 0; j < 44; j++) {
      final x = (j * 53) % 357 + 4 * _seasonSwing, y = 60 + (j * 7) % 34;
      line(
        x,
        y,
        x + 6 + j % 14,
        y,
        x > 130 && x < 218 ? 0xffbf87 : 0xe992a7,
        1.5,
      );
    }
    for (final s in [-1.0, 1.0]) {
      c.save();
      c.translate(180, 68);
      c.scale(s, 1);
      for (int j = 0; j < 3; j++) {
        final w = 37 - j * 9;
        oval(66, 7 + j * 5, w, 1.5, fade(paper, .59 - j * .13));
      }
      at(0, -1.5 * _seasonLift, 1, () {
        fill(
          Path()
            ..moveTo(12, 1)
            ..cubicTo(36, -25, 79, -13, 113, -27)
            ..quadraticBezierTo(99, 9, 30, 4),
          paper,
        );
        fill(
          Path()
            ..moveTo(38, -7)
            ..quadraticBezierTo(61, -5, 97, -35)
            ..quadraticBezierTo(92, -11, 73, -7)
            ..lineTo(86, -9)
            ..quadraticBezierTo(57, 9, 38, -7),
          0xffddd2,
        );
        stroke(
          Path()
            ..moveTo(41, -4)
            ..quadraticBezierTo(64, -5, 84, -22),
          paper,
          2,
        );
        // The facing necks enclose a heart.
        stroke(
          Path()
            ..moveTo(26, -4)
            ..cubicTo(24, -14, 51, -32, 41, -45)
            ..cubicTo(33, -56, 17, -49, 13, -39),
          paper,
          9,
        );
        oval(14, -39, 8, 6, paper);
        poly([9, -41, 0, -30, 12, -35], rose);
        dot(13, -40, 1.6, ink);
        line(7, -38, 9, -35, ink, 2);
      });
      c.translate(0, -68);
      for (int j = 0; j < 6; j++) {
        final x = 119.0 + j * 12, y = 28 + 31 * math.sin(j * 4.6).abs();
        stroke(
          Path()
            ..moveTo(x - 3, 96)
            ..quadraticBezierTo(x + 7, 75, x, y),
          ink,
          1.7,
        );
        oval(x, y, 3, 10, rose);
      }
      for (int j = 0; j < 4; j++) {
        final x = 103 + j * 21, y = 78 + j % 2 * 8;
        oval(x, y, 18, 4, ink);
        oval(x - 2, y - 5, 8, 4, blush);
        oval(x - 2, y - 9, 3, 6, paper);
      }
      c.restore();
    }
    fill(
      Path()
        ..moveTo(0, 74)
        ..quadraticBezierTo(180, 114, 360, 74)
        ..lineTo(360, 102)
        ..lineTo(0, 102),
      ink,
    );
  }

  void _airMail() {
    const scarlet = 0xd63246, blue = 0x32528b, wine = 0x851e42, pink = 0xf7747c;
    wash(dark ? 0x984757 : 0xffadb1);
    // Stitched flight path curls around the letter.
    final route = Path()
      ..moveTo(-10, 57)
      ..cubicTo(58, 120, 131, 21, 69, 24)
      ..cubicTo(33, 25, 86, 114, 193, 51)
      ..quadraticBezierTo(264, 8, 327, 43);
    for (final metric in route.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 10) {
        stroke(metric.extractPath(d, d + 4), dark ? paper : wine, 1.7);
      }
    }
    for (int j = 0; j < 11; j++) {
      final x = j * 37;
      dot(x, 104, 16 + (j * 17) % 18, 0xf88d92);
    }
    for (final (x, y, k, a) in [
      (64, 28, .48, -.43),
      (297, 25, .55, -.27),
      (305, 66, .35, .35),
    ]) {
      at(x + 18 * _seasonLift, y - 4 * _seasonSwing, k, () {
        poly([-44, -20, 48, 0, -36, 21, -18, 1], paper);
        poly([-18, 1, 48, 0, -22, 13], blue);
        poly([-18, 1, -44, -20, 48, 0], scarlet);
      }, a);
    }
    at(176 + 9 * _seasonLift, 48 - 6 * _seasonLift, 1, () {
      for (final s in [-1.0, 1.0]) {
        c.save();
        c.scale(s, 1);
        at(39, -3, 1, () {
          fill(
            Path()
              ..moveTo(0, 0)
              ..quadraticBezierTo(18, -2, 44, -28)
              ..quadraticBezierTo(47, -13, 31, -5)
              ..lineTo(44, -8)
              ..quadraticBezierTo(43, 4, 25, 7)
              ..lineTo(36, 8)
              ..quadraticBezierTo(23, 20, 0, 16),
            paper,
          );
        }, .23 * math.sin(t * math.pi * 4));
        c.restore();
      }
      box(-49, -27, 98, 56, wine, 3);
      box(-49, -29, 98, 56, paper, 3);
      for (int i = 0; i < 12; i++) {
        for (int s in [-1, 1]) {
          line(
            -45 + i * 8,
            25 * s,
            -43 + i * 8,
            22 * s,
            i.isEven ? scarlet : blue,
            3,
          );
        }
      }
      box(-44, -21, 88, 42, 0xf69693);
      poly([-44, -18, 0, 4, 44, -18, 44, 21, -44, 21], 0xffc3b0);
      poly([-44, 21, 0, -9, 44, 21], 0xffe7d1);
      poly([-44, -21, 0, 12, 44, -21], pink);
      poly([-44, -21, 0, 7, 44, -21], paper);
      dot(0, 5, 11, wine);
      dot(0, 4, 10, scarlet);
      fill(
        Path()
          ..moveTo(0, 10)
          ..cubicTo(-14, 1, -4, -4, 0, 1)
          ..cubicTo(4, -4, 14, 1, 0, 10),
        paper,
      );
    }, -.12 + .08 * _seasonSwing);
    for (int i = 0; i < 15; i++) {
      dot(i * 26, 112, 21 + (i * 5) % 9, ink);
    }
    box(0, 97, 360, 6, ink);
  }
}
