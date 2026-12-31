part of 'festival_art.dart';

extension _World on _Art {
  void world(Occasion o) {
    switch (o) {
      case Occasion.newYear:
        b ? _midnightClock() : _riverLights();
      case Occasion.lunar:
        b ? _plumBranch() : _dragonParade();
      case Occasion.nowruz:
        b ? _hyacinths() : _haftSin();
      case Occasion.songkran:
        b ? _waterParade() : _silverBowl();
      case Occasion.bloom:
        b ? _mimosa() : _tulips();
      case Occasion.earth:
        b ? _rainforest() : _sanctuary();
      case Occasion.workers:
        b ? _workbench() : _builders();
      case Occasion.birthday:
        b ? _balloons() : _wish();
      default:
        throw StateError('Missing print for ${o.name}');
    }
  }

  double _flutter(double offset) => math.sin(2 * math.pi * t + offset) * rise;

  void _riverLights() {
    wash(dark ? 0x414586 : 0x7665ac);
    const blue = 0x233563, gold = 0xffca4d;
    for (final (x, y, r, col) in [
      (49, 32, 29, 0xe34160),
      (133, 18, 17, 0x066fa3),
      (223, 38, 35, 0xe13e59),
      (298, 25, 22, 0x118d87),
    ]) {
      final k = .53 + .47 * Curves.easeOutBack.transform(t);
      at(x, y, k, () {
        for (int i = 0; i < 18; i++) {
          at(0, 0, 1, () {
            line(
              0,
              -r * .28,
              0,
              -r * (i.isEven ? .93 : .73),
              i.isEven ? col : gold,
              1.7,
            );
            dot(0, -r * 1.02, 1.5, paper);
            if (i % 3 == 0) {
              dot(0, -r * 1.2, 1.5, col);
            }
          }, i * math.pi / 9 + .14 * rise);
        }
        dot(0, 0, 4, gold);
      });
    }
    for (int i = 0; i < 27; i++) {
      final x = i * 14, y = 48 + (i * 11) % 19;
      box(x, y, 14, 28, i % 3 == 1 ? blue : 0x4a4776);
      for (int j = 0; j < 6; j++) {
        box(
          x + 3 + 5 * (j % 2),
          y + 4 + 6 * (j ~/ 2),
          3,
          3,
          (i + j) % 3 == 0 ? gold : 0x7975ad,
        );
      }
    }
    for (final x in [91, 265]) {
      box(x - 4, 33, 8, 48, ink);
      box(x - 6, 32, 12, 4, ink);
      dot(x, 30, 2, gold);
    }
    stroke(
      Path()
        ..moveTo(0, 61)
        ..quadraticBezierTo(50, 60, 91, 34)
        ..quadraticBezierTo(178, 99, 265, 34)
        ..quadraticBezierTo(310, 59, 360, 61),
      ink,
      2,
    );
    for (int i = 0; i < 15; i++) {
      final u = i / 14;
      line(91 + 174 * u, 34 + 130 * u * (1 - u), 91 + 174 * u, 70, ink);
    }
    box(0, 68, 360, 5, ink);
    box(0, 74, 360, 28, blue);
    for (int i = 0; i < 47; i++) {
      final x = i * 83 % 354, y = 75 + i * 7 % 22;
      line(
        x,
        y,
        x + 4 + i % 10 + 3 * _flutter(i * .8),
        y,
        [gold, 0xb66695, 0x7797cb][i % 3],
        1.4,
      );
    }
    at(168 + 29 * t, 87, 1, () {
      box(-16, -11, 29, 9, paper);
      for (int i = 0; i < 5; i++) {
        box(-14 + 5 * i, -9, 3, 4, blue);
      }
      box(-8, -16, 5, 5, 0xdd3937);
      box(-20, -12, 37, 2, ink);
      poly([-27, -4, 28, -6, 19, 3, -20, 3], 0xe13e3a);
    });
    box(0, 96, 360, 6, ink);
  }

  void _midnightClock() {
    wash(dark ? 0x814366 : 0xffb25e);
    const red = 0xba293b, darkRed = 0x822540, gold = 0xffab26, navy = 0x213664;
    // Deco wings and rays, brass chimes and a stepped plinth.
    for (final d in [-1.0, 1.0]) {
      c.save();
      c.translate(180, 0);
      c.scale(d, 1);
      for (int i = 0; i < 7; i++) {
        final a = 38.0 + i * 6;
        poly([
          29,
          77,
          a,
          76,
          a + 72,
          14 + i * 9,
          a + 43,
          23 + i * 8,
        ], i.isEven ? gold : paper);
      }
      at(88, 48, .74, () {
        dot(0, -26, 6, darkRed);
        dot(0, 22, 7, navy);
        fill(
          Path()
            ..moveTo(-26, 20)
            ..cubicTo(-10, 10, -29, -25, 0, -25)
            ..cubicTo(29, -25, 10, 10, 26, 20),
          red,
        );
        fill(
          Path()
            ..moveTo(0, -25)
            ..quadraticBezierTo(16, -26, 18, 5)
            ..lineTo(4, 5),
          darkRed,
        );
        box(-26, 14, 52, 8, gold, 3);
        line(-14, 6, 15, 6, paper, 3);
      }, .35 + .45 * _flutter(0));
      for (int i = 0; i < 3; i++) {
        box(42, 76 + 7 * i, 64 + i * 33, 8, i == 1 ? red : navy);
        box(42, 76 + 7 * i, 64 + i * 33, 2, gold);
      }
      c.restore();
    }
    dot(180, 51, 47, navy);
    dot(180, 51, 42, gold);
    dot(180, 51, 39, paper);
    for (int i = 0; i < 60; i++) {
      at(180, 51, 1, () {
        line(
          0,
          -35,
          0,
          i % 5 == 0 ? -29 : -34,
          i % 5 == 0 ? navy : gold,
          i % 5 == 0 ? 2.7 : 1,
        );
      }, i * math.pi / 30);
    }
    line(180, 53, 180, 31, navy, 5);
    at(
      180,
      51,
      1,
      () => line(0, 5, 0, -31, red, 2.4),
      -.72 * (1 - Curves.easeOutBack.transform(t)),
    );
    dot(180, 51, 5, navy);
    dot(180, 51, 2, gold);
    box(0, 95, 360, 6, ink);
    box(132, 89, 96, 7, ink, 2);
  }

  void _dragonParade() {
    wash(dark ? 0x803348 : 0xffb460);
    const red = 0xd7262b, plum = 0x86243a, yellow = 0xffcb41, jade = 0x08796a;
    // Red silk lanterns above a dragon carried on poles.
    for (final (x, y, k) in [
      (29, 28, .87),
      (83, 18, .61),
      (143, 22, .73),
      (194, 15, .51),
      (333, 31, .97),
    ]) {
      at(x, 0, 1, () {
        line(0, 0, 0, y, plum, 1.4);
        at(0, y, k, () {
          box(-2, 16, 4, 13, red);
          box(-7, -21, 14, 40, plum);
          oval(0, 0, 19, 17, red);
          oval(0, 0, 12, 17, 0xf05a26);
          oval(0, 0, 5, 17, 0xff9130);
          for (final i in [-1, 1]) {
            box(-9, i * 16 - 2, 18, 4, yellow, 1);
          }
        });
      }, .13 * _flutter(x * .5));
    }
    for (int i = 0; i < 28; i++) {
      final x = i * 8.5, y = 62 + 12 * math.sin(i * .42 + rise * .85);
      final r = math.min(13.0, 4 + i * 1.7);
      if (i % 6 == 3) {
        line(x, y, x - 5, 100, plum, 2);
        dot(x - 14, 89, 6, ink);
        box(x - 21, 95, 15, 10, ink, 4);
        line(x - 9, 97, x - 3, 85, ink, 3);
      }
      poly([x - 6, y - r + 3, x - 8, y - r - 7, x + 6, y - r], jade);
      dot(x, y, r, yellow);
      dot(x, y - 2, r * .81, red);
      dot(x, y - 3, r * .42, plum);
    }
    at(259, 44 - 6 * rise, 1, () {
      for (final y in [-10.0, -19.0]) {
        stroke(
          Path()
            ..moveTo(-13, y)
            ..lineTo(-35, y - 4)
            ..lineTo(-42, y - 16),
          yellow,
          5,
        );
        line(-36, y - 6, -51, y - 2, yellow, 4);
      }
      for (int i = 0; i < 7; i++) {
        poly([-28, -25 + 8 * i, -49, -17 + 8 * i, -22, -11 + 8 * i], plum);
      }
      dot(-12, 0, 29, red);
      box(0, 4, 43, 23, plum, 9);
      box(-2, 17, 47, 7, red, 3);
      box(-6, -9, 55, 16, red, 6);
      for (int i = 0; i < 4; i++) {
        poly([9 + i * 8, 6, 15 + i * 8, 6, 10 + i * 8, 14], paper);
      }
      dot(38, -8, 8, jade);
      dot(41, -10, 3, ink);
      dot(-7, -5, 15, yellow);
      dot(-7, -5, 12, paper);
      dot(-4, -5, 8, ink);
      dot(-1, -8, 2, paper);
      stroke(
        Path()
          ..moveTo(-28, -22)
          ..quadraticBezierTo(-10, -32, 5, -17),
        jade,
        6,
      );
      stroke(
        Path()
          ..moveTo(36, 2)
          ..cubicTo(8, 24, 30, 50, 53, 33),
        yellow,
        2.5,
      );
      for (int j = 0; j < 5; j++) {
        line(8 + 6 * j, 24, 6 + 5 * j, 38 - 2 * j, j.isEven ? red : yellow, 3);
      }
    }, .1 * _flutter(1));
    fill(
      Path()
        ..moveTo(0, 89)
        ..quadraticBezierTo(180, 103, 360, 85)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }

  void _plumBranch() {
    wash(dark ? 0x735064 : 0xffb49e);
    dot(226, 43, 36, 0xef634f);
    const bark = 0x532f38, rose = 0xdd3151;
    fill(
      Path()
        ..moveTo(-2, 54)
        ..lineTo(56, 71)
        ..lineTo(116, 64)
        ..lineTo(163, 75)
        ..lineTo(233, 63)
        ..lineTo(366, 85)
        ..lineTo(359, 98)
        ..lineTo(233, 68)
        ..lineTo(164, 81)
        ..lineTo(113, 74)
        ..lineTo(53, 87)
        ..lineTo(-2, 78),
      bark,
    );
    for (final (x, y, tip, h) in [
      (41, 74, 106, 20),
      (108, 70, 147, 39),
      (335, 84, 292, 14),
      (293, 80, 258, 43),
    ]) {
      final a = (x + tip) * .5;
      stroke(
        Path()
          ..moveTo(x.toDouble(), y.toDouble())
          ..lineTo(a, h + 9)
          ..lineTo(tip.toDouble(), h.toDouble()),
        bark,
        3,
      );
      line(a, h + 10, a - 16, h - 5, bark, 1.8);
      for (int i = 0; i < 5; i++) {
        at(
          [a - 16, a, tip, tip + 12, a - 9][i],
          [h - 5, h + 10, h, h + 12, h + 22][i],
          i == 1 ? 1 : .73,
          () {
            for (int j = 0; j < 5; j++) {
              at(0, 0, 1, () {
                oval(0, -6, 5, 7, i.isEven ? rose : paper);
                line(0, 0, 0, -6, 0xffb82f, 1.2);
              }, j * math.pi * .4);
            }
            dot(0, 0, 3, 0xffb326);
          },
          .4 * _flutter(a),
        );
      }
    }
    for (final x in [195, 208]) {
      line(x, 54, x - 3, 69, bark, 2);
    }
    poly([186, 44, 137, 51, 153, 56, 189, 57], 0x465544);
    oval(196, 48, 26, 17, 0x758b43);
    oval(204, 53, 17, 11, 0xffe9ab);
    fill(
      Path()
        ..moveTo(160, 51)
        ..quadraticBezierTo(200, 23, 201, 48)
        ..quadraticBezierTo(192, 61, 160, 51),
      0x405744,
    );
    at(213, 35, 1, () {
      dot(0, 0, 14, 0x94a238);
      poly([12, -2, 24, 2, 12, 4], ink);
      dot(5, -2, 5, paper);
      dot(5, -2, 3, ink);
    }, .4 * _flutter(1));
    for (int i = 0; i < 8; i++) {
      _petal(
        35 + i * 44 + 8 * rise,
        23 + i * 37 % 45 + 23 * t,
        9,
        i + 3 * t,
        rose,
      );
    }
    poly([0, 89, 116, 96, 302, 88, 360, 91, 360, 101, 0, 101], ink);
  }

  void _haftSin() {
    wash(dark ? 0x31646c : 0x76c6b0);
    const teal = 0x006475, red = 0xd63c2c, gold = 0xffb532;
    box(0, 65, 360, 36, teal);
    box(0, 87, 360, 14, ink);
    box(0, 88, 360, 2, gold);
    for (int i = 0; i < 25; i++) {
      final x = i * 15;
      poly([x - 6, 95, x, 91, x + 6, 95, x, 99], i.isEven ? gold : red);
    }
    void dish(int x, int y, double scale) {
      at(x, y, scale, () {
        fill(
          Path()
            ..moveTo(-23, 0)
            ..quadraticBezierTo(0, 30, 23, 0),
          paper,
        );
        box(-24, -2, 48, 4, gold, 2);
        for (int i = -2; i <= 2; i++) {
          dot(6 * i, 6, 2, teal);
        }
      });
    }

    // Fresh wheat sprouts tied with a red ribbon.
    for (int i = 0; i < 25; i++) {
      final x = 148 + i * 2.7;
      _petal(
        x,
        64,
        31 + i * 11 % 26,
        (i - 12) * .039 + .12 * _flutter(i * .19),
        i.isEven ? 0x197c4e : 0x60a634,
      );
    }
    box(145, 47, 71, 8, red);
    poly([181, 51, 195, 41, 195, 60, 181, 51, 166, 41, 166, 60], 0x9a202c);
    dot(181, 51, 4, gold);
    dish(181, 61, 1.55);
    // Vinegar, apple, garlic, sumac, wheat pudding and dried oleaster fruit.
    box(255, 16, 15, 29, paper);
    box(253, 15, 19, 5, 0x803f35);
    box(241, 33, 43, 40, paper, 15);
    box(244, 39, 37, 31, 0xa13e26, 11);
    box(249, 42, 4, 17, 0xe48844, 2);
    line(244, 62, 281, 62, gold, 2);
    dot(78, 49, 16, red);
    dot(94, 49, 16, 0xb12328);
    oval(75, 44, 4, 6, 0xff9560);
    line(86, 37, 88, 23, ink, 2);
    _petal(87, 31, 22, 1.27, 0x24734a);
    dish(86, 62, 1.08);
    for (final i in [-1, 0, 1]) {
      oval(43 + 9 * i, 63, 8, 11, i == 0 ? paper : 0xf7d5ab);
    }
    poly([37, 58, 46, 35, 49, 58], paper);
    dish(43, 71, .86);
    poly([101, 75, 122, 60, 142, 75], 0x952435);
    dish(122, 74, .87);
    oval(230, 73, 20, 6, 0x99512f);
    oval(230, 71, 9, 2, 0xc58143);
    dish(230, 75, .92);
    for (int i = 0; i < 9; i++) {
      oval(
        293 + i % 4 * 9,
        69 - (i ~/ 4) * 7,
        6,
        5,
        i.isEven ? 0x9e3e2d : 0xcd5b32,
      );
    }
    dish(307, 72, 1);
  }

  void _hyacinths() {
    wash(dark ? 0x61547b : 0xbab2e8);
    for (int i = 0; i < 18; i++) {
      final x = i * 21, y = 28 + i * 17 % 42;
      box(x - 1, y, 3, 80, 0x679475);
      oval(x, y, 10, 23, mix(sky, 0x7662ad, .37));
    }
    for (final (x, y, s, base, tint) in [
      (21, 64, .87, 0x384682, 0x738fe2),
      (80, 41, 1.0, 0x633d9f, 0xab76e2),
      (137, 64, .82, 0xcf3261, 0xff9aae),
      (236, 48, 1.12, 0x354fa6, 0x7999eb),
      (311, 57, .93, 0x89408e, 0xe397da),
    ]) {
      line(x, y, x, 100, 0x237567, 5);
      for (final a in [-.68, -.32, .51, .96]) {
        _petal(x, 106, 42 + x % 21, a, a < 0 ? 0x278a72 : 0x126352);
      }
      at(x, y, s, () {
        oval(0, 0, 15, 28, base);
        for (int i = 0; i < 11; i++) {
          final a = i * 2.22, dx = 11 * math.cos(a), dy = 19 - i * 4;
          for (int j = 0; j < 5; j++) {
            dot(
              dx + 4.6 * math.cos(j * 1.257 + a),
              dy + 4.6 * math.sin(j * 1.257 + a),
              3.9,
              i % 3 == 1 ? mix(tint, paper, .42) : tint,
            );
          }
          dot(dx, dy, 2.6, base);
          dot(dx, dy, 1.1, paper);
        }
      }, .12 * _flutter(x * .03));
    }
    at(177 + 14 * rise, 37 - 9 * rise, 1, () {
      for (final d in [-1.0, 1.0]) {
        c.save();
        c.scale(d * (1 - .44 * rise), 1);
        fill(
          Path()
            ..moveTo(0, 0)
            ..cubicTo(28, -42, 32, 2, 10, 2)
            ..cubicTo(28, 14, 7, 27, 0, 0),
          ink,
        );
        oval(14, -8, 6, 7, 0xff9735);
        dot(9, 8, 4, 0xffb331);
        dot(21, -12, 1.5, paper);
        line(0, -4, 4, -12, ink, 1.4);
        c.restore();
      }
      oval(0, 1, 2.4, 10, ink);
    }, .44 + .37 * _flutter(0));
    fill(
      Path()
        ..moveTo(0, 82)
        ..quadraticBezierTo(107, 108, 218, 87)
        ..lineTo(360, 93)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }

  void _silverBowl() {
    wash(dark ? 0x206486 : 0x7bcdd8);
    const deep = 0x176282, aqua = 0x23abca, silver = 0xdbeaed, blue = 0x496c91;
    _water(76, deep, x: 105);
    for (final x in [12, 44, 313, 347]) {
      for (int i = 0; i < 5; i++) {
        _petal(
          x,
          90,
          46 + i * 8,
          (i - 2) * .54,
          i.isEven ? 0x098379 : 0x095f58,
        );
      }
    }
    // Repoussé bowl and a lifted crown of water.
    final rim = Path()
      ..moveTo(103, 48)
      ..cubicTo(112, 105, 248, 105, 257, 48)
      ..close();
    fill(rim, blue);
    c.save();
    c.clipPath(rim);
    oval(166, 51, 63, 39, silver);
    oval(151, 45, 22, 49, paper);
    for (int i = -5; i <= 5; i++) {
      final x = 180 + i * 14, y = 73 - i * i * .39;
      poly([x - 7, y, x, y - 9, x + 7, y, x, y + 9], blue);
      poly([x - 4, y, x, y - 5, x + 4, y, x, y + 5], silver);
    }
    c.restore();
    oval(180, 49, 78, 11, paper);
    oval(180, 49, 73, 8, deep);
    oval(180, 51, 70, 5, aqua);
    at(180, 50, 1, () {
      c.scale(1, 1 + .29 * rise);
      fill(
        Path()
          ..moveTo(-48, 1)
          ..quadraticBezierTo(-41, -13, -77, -22)
          ..quadraticBezierTo(-49, -29, -26, -11)
          ..lineTo(-33, -36)
          ..quadraticBezierTo(-13, -13, 0, -17)
          ..quadraticBezierTo(8, -18, 18, -32)
          ..quadraticBezierTo(20, -10, 35, -14)
          ..quadraticBezierTo(60, -37, 72, -24)
          ..quadraticBezierTo(47, -19, 44, 1),
        aqua,
      );
      fill(
        Path()
          ..moveTo(-36, 0)
          ..quadraticBezierTo(-40, -13, -57, -17)
          ..quadraticBezierTo(-22, -9, -17, -6)
          ..lineTo(-20, -20)
          ..quadraticBezierTo(-3, -3, 13, -16)
          ..quadraticBezierTo(12, -3, 40, -13)
          ..lineTo(32, 0),
        0x91e6f2,
      );
    });
    for (int i = 0; i < 14; i++) {
      final x = 180 + (i.isEven ? 1 : -1) * (46 + i * 6 + 18 * rise),
          y = 12 + i * 13 % 33 - 8 * rise;
      oval(x, y, 2 + i % 3, 4 + i % 3, aqua);
      dot(x - 1, y - 2, 1, paper);
    }
    for (final (x, y) in [
      (61, 75),
      (109, 86),
      (147, 47),
      (208, 50),
      (272, 79),
      (305, 86),
    ]) {
      for (int i = 0; i < 5; i++) {
        _petal(x, y, 12, i * 1.257 + rise * .52, paper);
      }
      dot(x, y, 3, 0xffaa31);
    }
    box(0, 96, 360, 5, ink);
  }

  void _waterParade() {
    wash(dark ? 0x375d72 : 0x8ddada);
    const blue = 0x13518e, spray = 0x189ece, coral = 0xe53e38, mango = 0xffbf28;
    for (int i = 0; i < 14; i++) {
      final x = i * 28, y = 38 + i * 17 % 20;
      box(x, y, 29, 48, i.isEven ? 0xfe9a61 : 0xffd57b);
      poly([x - 3, y, x + 14, y - 10, x + 30, y], 0xaa4844);
      for (int j = 0; j < 3; j++) {
        box(x + 4 + j * 8, y + 5, 5, 11, 0x536179);
      }
    }
    box(0, 75, 360, 26, ink);
    for (int i = 0; i < 9; i++) {
      box(40 * i - 16 * t, 87, 25, 2, paper);
    }
    // A three-wheeler loaded with a water barrel.
    at(162 + 24 * t, 0, 1, () {
      for (final x in [-53, 53]) {
        dot(x, 77, 14, ink);
        dot(x, 77, 9, paper);
        dot(x, 77, 5, blue);
        at(x, 77, 1, () => line(-7, 0, 7, 0, mango, 2.5), t * math.pi * 2);
      }
      box(-8, 50, 47, 22, blue);
      box(-72, 41, 61, 28, blue, 5);
      oval(-40, 42, 25, 6, spray);
      for (final x in [-71, -13, 26]) {
        box(x, 26, 3, 42, ink);
      }
      line(30, 25, 53, 57, ink, 4);
      line(43, 55, 53, 76, coral, 5);
      poly([-78, 20, 27, 20, 41, 28, -85, 28], blue);
      box(-82, 27, 121, 5, mango, 2);
      box(-74, 58, 99, 15, coral, 3);
      box(-74, 64, 100, 4, mango);
      dot(54, 56, 7, mango);
      dot(55, 55, 4, paper);
      // A blue windshield reflects the morning sky.
      box(-10, 32, 36, 24, 0x3994ae);
      poly([-9, 32, 6, 32, 23, 55, 9, 55], 0x91d8d9);
      line(10, 32, 25, 51, paper, 1.4);
      box(-10, 55, 38, 4, blue);
      for (int i = 0; i < 6; i++) {
        _garland(-65 + 10 * i, 51, 5, i.isEven ? mango : paper);
      }
    });
    for (final x in [0, 360]) {
      c.save();
      c.translate(x.toDouble(), 0);
      if (x != 0) c.scale(-1, 1);
      fill(
        Path()
          ..moveTo(0, 64)
          ..quadraticBezierTo(63, -8, 119, 45)
          ..quadraticBezierTo(65, -39, 0, 38),
        spray,
      );
      stroke(
        Path()
          ..moveTo(0, 49)
          ..quadraticBezierTo(51, -12, 102, 28),
        paper,
        3,
      );
      for (int i = 0; i < 15; i++) {
        dot(
          20 + i * 7 + 10 * rise,
          7 + i * 29 % 53 + 6 * _flutter(i * .8),
          2 + i % 3,
          spray,
        );
      }
      c.restore();
    }
    box(0, 96, 360, 5, ink);
  }

  void _mimosa() {
    wash(dark ? 0x663655 : 0xf5bca0);
    const stem = 0x115541, golden = 0xf59216;
    // Two sprays bound at the crossing of the stems. Fine bipinnate leaves.
    for (final d in [-1.0, 1.0]) {
      at(179, 77, 1, () {
        c.scale(d, 1);
        stroke(
          Path()
            ..moveTo(-65, 28)
            ..quadraticBezierTo(50, -29, 155, -37),
          stem,
          4,
        );
        for (final (x, y, a) in [
          (18, -7, -.35),
          (56, -21, 2.1),
          (79, -26, .25),
          (111, -32, 1.94),
          (139, -36, .86),
        ]) {
          at(x, y, 1, () {
            line(0, 3, 0, -35, stem, 1.1);
            for (int j = 0; j < 9; j++) {
              for (final e in [-1, 1]) {
                _petal(
                  0,
                  -4 * j,
                  13 - j * .84,
                  e * 1.09,
                  j % 3 == 0 ? 0x28845c : stem,
                );
              }
            }
          }, a);
        }
        for (final (x, y, a, k) in [
          (25, -10, .29, 1.0),
          (62, -21, -.24, .84),
          (88, -27, 1.32, .85),
          (101, -31, .38, .69),
          (118, -34, 2.21, .97),
        ]) {
          at(x, y, k, () {
            line(0, 2, 0, -39, stem, 1.6);
            for (int j = 0; j < 9; j++) {
              final u = (j.isEven ? 1 : -1) * (12 - j), v = -13 - j * 4;
              line(0, v + 10, u, v, stem, 1.3);
              dot(u, v, 5.4, golden);
              dot(u - 1, v - 1, 4.5, 0xffc426);
              dot(u - 2, v - 3, 1.5, 0xfff4aa);
            }
          }, a + .12 * _flutter(x * .05));
        }
      }, .07 * d);
    }
    for (final x in [-1.0, 1.0]) {
      c.save();
      c.translate(180, 75);
      c.scale(x, 1);
      poly([0, 0, 23, 24, 31, 18, 43, 20, 4, -7], 0x7c2d65);
      fill(
        Path()
          ..moveTo(0, 0)
          ..cubicTo(43, -52, 60, 23, 0, 1),
        0xce3365,
      );
      oval(22, -4, 11, 4, 0x8a224e);
      c.restore();
    }
    dot(180, 74, 9, 0xe35368);
    poly([0, 80, 181, 98, 360, 80, 360, 101, 0, 101], ink);
  }

  void _tulips() {
    wash(dark ? 0x63324e : 0xef9ba0);
    final random = math.Random(118);
    final leaf = dark ? 0x329984 : 0x23786b;
    c.save();
    c.scale(1, 100 / 84);
    for (int i = 0; i < 14; i++) {
      final x = i * 28.0, y = 15 + random.nextDouble() * 45;
      c.save();
      c.translate(x + 4 * _flutter(i * .52) * rise, y);
      c.rotate(.46 * math.sin(i * 4) + .08 * _flutter(i * .52) * rise);
      stroke(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-7, 24, 3, 88),
        leaf,
        2,
      );
      fill(
        Path()
          ..moveTo(-3, 39)
          ..quadraticBezierTo(1, 17, 16, 17)
          ..quadraticBezierTo(19, 33, -3, 39),
        leaf,
      );
      fill(
        Path()
          ..moveTo(-2, 54)
          ..quadraticBezierTo(-24, 44, -19, 30)
          ..quadraticBezierTo(-4, 34, -2, 54),
        ink,
      );
      final tone = [0xda4986, 0xb85538, 0x7550b1, 0xd9462f][i % 4];
      fill(
        Path()
          ..moveTo(-13, -6)
          ..quadraticBezierTo(-9, -4, -7, 0)
          ..quadraticBezierTo(0, -20, 7, 0)
          ..lineTo(14, -7)
          ..cubicTo(13, 27, -12, 26, -13, -6),
        tone,
      );
      fill(
        Path()
          ..moveTo(-12, -2)
          ..quadraticBezierTo(4, 6, 1, 18)
          ..quadraticBezierTo(-10, 16, -12, -2),
        fade(paper, .34),
      );
      c.restore();
    }
    c.restore();
    _land(90, 65, 115, ink);
  }

  void _sanctuary() {
    wash(dark ? 0x16668a : 0x1287b3);
    for (int i = 0; i < 5; i++) {
      final x = 43 + i * 76;
      poly([x, 0, x + 11, 0, x - 30, 100, x - 72, 100], fade(paper, .16));
    }
    for (int i = 0; i < 23; i++) {
      final x = (i * 83) % 350 + 4, y = (i * 19) % 80 + 8 - 6 * rise;
      dot(x, y, 1 + i % 3, fade(paper, .6));
      dot(x, y, .6 + i % 3, 0x7dcdde);
    }
    void whale(num x, num y, double s, Object back) {
      at(x, y, s, () {
        // Tapering peduncle and separate flukes, pleated throat, long flipper.
        at(86, -6, 1, () {
          fill(
            Path()
              ..moveTo(0, 6)
              ..cubicTo(-1, -17, -26, -8, -27, -34)
              ..quadraticBezierTo(-3, -34, 5, -19)
              ..quadraticBezierTo(25, -34, 46, -24)
              ..quadraticBezierTo(29, -6, 12, -8)
              ..lineTo(6, 6),
            back,
          );
        }, .33 * _flutter(s));
        fill(
          Path()
            ..moveTo(-83, -1)
            ..cubicTo(-81, -23, -29, -30, 19, -19)
            ..lineTo(32, -25)
            ..lineTo(35, -16)
            ..quadraticBezierTo(80, 4, 89, -14)
            ..lineTo(97, -9)
            ..cubicTo(69, 21, -66, 52, -83, -1),
          back,
        );
        fill(
          Path()
            ..moveTo(-83, -1)
            ..quadraticBezierTo(-24, 13, 39, 7)
            ..cubicTo(-6, 32, -65, 42, -83, -1),
          0xb0e1df,
        );
        for (int i = 0; i < 6; i++) {
          stroke(
            Path()
              ..moveTo(-79 + i * 6, 2 + i * .9)
              ..quadraticBezierTo(-64 + i * 8, 17, -37 + i * 7, 23),
            0x3e7c98,
            1.3,
          );
        }
        fill(
          Path()
            ..moveTo(-28, 5)
            ..quadraticBezierTo(-6, 4, 28, 31)
            ..quadraticBezierTo(-18, 31, -28, 5),
          0x17406b,
        );
        dot(-44, -5, 3.3, paper);
        dot(-45, -5, 2.3, ink);
        for (int i = 0; i < 4; i++) {
          dot(-63 + i * 7, -12 - i, 1.6, 0x719fb8);
        }
      }, .045 * _flutter(s * 4));
    }

    whale(126 - 12 * t, 48, 1.04, dark ? 0x101f43 : 0x183158);
    whale(268 - 16 * t, 72, .47, dark ? 0x142951 : 0x215082);
    for (int i = 0; i < 8; i++) {
      final x = 253 + i * 12 - 10 * t, y = 28 + i * 13 % 21;
      oval(x, y, 5, 2.4, 0xffb134);
      poly([x + 3, y, x + 8, y - 3, x + 8, y + 3], 0xf26827);
    }
    for (final x in [5, 22, 44, 317, 334, 351]) {
      for (int i = -1; i < 2; i++) {
        _petal(
          x,
          101,
          25 + x % 28,
          i * .53 + .14 * _flutter(x * .12),
          i == 0 ? 0x07646f : ink,
        );
      }
    }
    fill(
      Path()
        ..moveTo(0, 76)
        ..quadraticBezierTo(174, 112, 360, 69)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }

  void _rainforest() {
    wash(dark ? 0x28655f : 0x56b496);
    for (int i = 0; i < 17; i++) {
      dot(i * 23, 43 + i * 17 % 36, 22, mix(sky, 0x156b59, .48));
    }
    box(0, 69, 360, 32, 0x177364);
    poly([68, 43, 102, 43, 112, 100, 58, 100], 0x64cfe1);
    for (int i = 0; i < 6; i++) {
      final x = 70 + 6 * i;
      line(x, 43, x + 1, 69 + i % 4 * 6 + 5 * rise, paper, 1.5);
      dot(x, 88 + i % 3, 6, 0xa2ede8);
    }
    for (final x in [0, 27, 52, 102, 132, 266, 319, 357]) {
      for (int i = 0; i < 4; i++) {
        _petal(
          x,
          98,
          42 + i * 12,
          i * .61 - 1.02 + .12 * _flutter(x * .1),
          i.isEven ? 0x086753 : 0x278654,
        );
      }
    }
    stroke(
      Path()
        ..moveTo(128, 100)
        ..quadraticBezierTo(228, 61, 366, 72),
      0x4c3930,
      9,
    );
    // A keel-billed toucan, its beak cut into four distinct colour fields.
    for (final x in [205, 222]) {
      line(x, 66, x - 5, 80, 0xdf8030, 3);
    }
    poly([205, 63, 145, 92, 157, 95, 226, 68], ink);
    oval(214, 53, 25, 24, ink);
    dot(229, 32, 19, ink);
    oval(227, 45, 13, 20, 0xffdc49);
    fill(
      Path()
        ..moveTo(213, 36)
        ..quadraticBezierTo(215, 62, 177, 73)
        ..quadraticBezierTo(185, 39, 213, 36),
      0x12475a,
    );
    at(230, 34, 1, () {
      dot(0, -2, 8, 0xffdb4c);
      dot(0, -2, 5, 0x279fa2);
      dot(0, -2, 3, ink);
      fill(
        Path()
          ..moveTo(12, -9)
          ..quadraticBezierTo(70, -24, 68, 11)
          ..lineTo(16, 10),
        0xff9321,
      );
      poly([12, -9, 36, -12, 31, 2, 15, 5], 0x7bc94c);
      fill(
        Path()
          ..moveTo(50, -10)
          ..quadraticBezierTo(69, -6, 68, 11)
          ..lineTo(55, 10),
        0xd7352c,
      );
      line(15, 5, 63, 3, ink, 1.5);
    }, .27 * _flutter(1));
    for (final x in [12, 43, 321, 349]) {
      for (int j = -1; j < 2; j++) {
        _petal(x, 105, 64 + j * 17, j * .56, ink);
      }
      for (int j = 0; j < 4; j++) {
        _petal(x, 58 + j * 6, 18, j.isEven ? .93 : -.93, 0xf16a27);
      }
    }
    poly([0, 82, 70, 95, 151, 92, 268, 95, 360, 78, 360, 101, 0, 101], ink);
  }

  void _builders() {
    wash(dark ? 0xa05149 : 0xf9a659);
    const red = 0xb83528, steel = 0x374d65, yellow = 0xffba22;
    dot(259, 35, 29, 0xffefad);
    for (int i = 0; i < 23; i++) {
      final x = i * 16, y = 44 + i * 17 % 27;
      box(x, y, 17, 60, i.isEven ? 0xc37652 : 0xe48d50);
      for (int j = 0; j < 3; j++) {
        box(x + 3 + j * 4, y + 6, 2, 16, 0x9f5752);
      }
    }
    // Lattice tower crane lifting a steel beam into place.
    for (final x in [81, 93]) {
      box(x, 17, 3, 75, red);
    }
    for (int i = 0; i < 6; i++) {
      line(83, 20 + i * 12, 94, 32 + i * 12, red, 1.8);
      line(94, 20 + i * 12, 83, 32 + i * 12, red, 1.8);
    }
    for (final y in [14, 22]) {
      box(29, y, 187, 3, red);
    }
    for (int i = 0; i < 23; i++) {
      line(30 + i * 8, 23, 38 + i * 8, 15, red, 1.8);
    }
    poly([78, 16, 88, 3, 97, 16], red);
    line(30, 15, 88, 4, red);
    line(88, 4, 209, 15, red);
    box(29, 23, 25, 13, steel);
    box(94, 24, 18, 18, yellow);
    box(96, 25, 14, 11, steel);
    at(179 + 13 * t, 23, 1, () {
      line(0, 0, 0, 20 - 9 * rise, ink, 1.4);
      dot(0, 20 - 9 * rise, 4, ink);
      for (final x in [-19, 19]) {
        line(0, 20 - 9 * rise, x, 32 - 9 * rise, ink);
      }
      box(-35, 32 - 9 * rise, 70, 8, steel);
      box(-35, 34 - 9 * rise, 70, 2, ink);
    });
    for (final x in [7, 124, 261]) {
      final y = x == 261 ? 38 : 70;
      for (int i = 0; i < 4; i++) {
        box(x + 24 * i, y - 8, 5, 76, ink);
      }
      for (int i = 0; i < 3; i++) {
        box(x - 6, y + i * 21, 90, 6, steel);
        box(x - 6, y + i * 21, 90, 2, paper);
      }
    }
    for (final x in [229, 293]) {
      box(x - 8, 84, 30, 7, red);
      poly([x, 85, x + 5, 61, x + 9, 61, x + 15, 85], yellow);
      box(x + 2, 72, 10, 5, paper);
    }
    box(0, 91, 360, 10, ink);
    box(0, 92, 360, 2, red);
  }

  void _workbench() {
    wash(dark ? 0x30415c : 0x8ba7ba);
    const metal = 0x486179, red = 0xdc4933, tangerine = 0xe4791f;
    box(0, 74, 360, 27, ink);
    // A striped folding ruler behind a carpenter's claw hammer.
    at(56, 88, 1, () {
      box(-6, -80, 12, 80, 0xffbd35, 3);
      for (int i = 0; i < 16; i++) {
        box(-6, -76 + i * 5, i % 2 == 0 ? 8 : 5, 1, ink);
      }
    }, -.38);
    at(99, 85, 1, () {
      box(-5, -61, 10, 61, 0xaf512b, 3);
      box(-3, -61, 4, 54, 0xffaf56);
      fill(
        Path()
          ..moveTo(-23, -69)
          ..lineTo(6, -69)
          ..quadraticBezierTo(24, -68, 28, -51)
          ..quadraticBezierTo(13, -60, 4, -55)
          ..lineTo(-23, -55),
        metal,
      );
      box(-24, -71, 9, 19, ink, 2);
      line(-14, -67, 9, -66, paper, 2);
    }, -.49 + .24 * _flutter(0));
    at(272, 88, 1, () {
      box(-6, -59, 12, 57, metal, 5);
      box(-3, -47, 6, 37, 0x8ca4b8, 3);
      dot(0, -5, 10, metal);
      dot(0, -5, 5, ink);
      fill(
        Path()
          ..moveTo(-8, -74)
          ..cubicTo(-35, -37, 31, -34, 8, -74)
          ..lineTo(6, -60)
          ..lineTo(-5, -60),
        metal,
      );
    }, .28);
    at(315, 85, 1, () {
      box(-5, -56, 10, 56, red, 4);
      box(-11, -54, 22, 20, metal);
      box(-11, -49, 22, 4, paper);
      poly([-11, -53, -13, -74, 13, -74, 11, -53], 0xe6a75c);
      box(-13, -74, 26, 9, red);
      box(-7, -73, 6, 16, red, 3);
    }, .31);
    // Safety helmet in three curved panels.
    oval(183, 85, 73, 6, 0x111f34);
    fill(
      Path()
        ..moveTo(124, 76)
        ..cubicTo(122, -4, 236, -4, 236, 76),
      tangerine,
    );
    fill(
      Path()
        ..moveTo(133, 74)
        ..cubicTo(133, 4, 217, 5, 220, 74),
      0xffbf2d,
    );
    fill(
      Path()
        ..moveTo(155, 59)
        ..quadraticBezierTo(164, 7, 184, 17)
        ..quadraticBezierTo(167, 36, 167, 59),
      0xffe487,
    );
    for (int i = 0; i < 3; i++) {
      box(198 + i * 8, 52, 5, 10, 0xb95c21, 2);
    }
    box(121, 68, 120, 11, tangerine, 4);
    box(111, 75, 139, 8, 0xffb12c, 4);
    line(119, 78, 196, 78, 0xffeb9a, 2);
  }

  void _confetti() {
    for (int i = 0; i < 38; i++) {
      at(
        i * 71 % 361 + 6 * _flutter(i * .34),
        (i * 47 % 81 + 25 * t) % 83,
        1,
        () {
          box(
            -1,
            -3,
            2.6,
            6,
            [0xdb344a, 0x008e83, 0xffb12c, 0x824598][i % 4],
            1,
          );
        },
        i * .62 + t * 3,
      );
    }
  }

  void _wish() {
    wash(dark ? 0x90425f : 0xf7a78b);
    const caramel = 0xe88e42, pink = 0xd7325a, cocoa = 0x702e34;
    _confetti();
    for (final x in [15, 77, 280, 344]) {
      final s = x % 4 == 0 ? 1.0 : .72;
      at(x, 92, s, () {
        box(-25, -36, 50, 40, 0x007872);
        box(-28, -45, 56, 12, 0x13a798);
        box(-5, -45, 10, 49, 0xffbf29);
        for (final j in [-1, 1]) {
          at(0, -45, 1, () {
            oval(0, -11, 7, 14, 0xffbf29);
            oval(0, -12, 3, 8, 0xb85a28);
          }, j * 1.05);
        }
      });
    }
    box(0, 88, 360, 13, ink);
    oval(180, 87, 90, 9, 0x267e90);
    oval(180, 85, 90, 7, paper);
    box(118, 45, 124, 41, caramel, 5);
    box(118, 59, 124, 9, cocoa);
    box(118, 64, 124, 4, pink);
    box(118, 74, 124, 4, paper);
    box(115, 41, 130, 10, paper, 5);
    for (int i = 0; i < 11; i++) {
      final x = 120 + i * 12;
      box(x - 4, 44, 8, 9 + 8 * (i % 2), paper, 4);
      dot(x, 41, 4, pink);
    }
    for (int i = 0; i < 5; i++) {
      at(132 + i * 24, 40, 1, () {
        final v = i.isEven ? pink : 0x067e89;
        box(-4, -18, 8, 19, v, 1);
        for (int j = 0; j < 3; j++) {
          line(-3, -12 + j * 5, 3, -16 + j * 5, paper, 2);
        }
        line(0, -21, 0, -18, cocoa, 1.5);
        at(0, -20, 1, () {
          fill(
            Path()
              ..moveTo(0, 0)
              ..cubicTo(-11, -1, 0, -13, 1, -17)
              ..quadraticBezierTo(12, -1, 0, 0),
            0xf3761a,
          );
          oval(0, -5, 3, 5, 0xffe34f);
        }, .28 * _flutter(i * .41));
      });
    }
  }

  void _balloons() {
    wash(dark ? 0x435789 : 0x85c5ef);
    for (final (x, y, s) in [
      (35, 37, .85),
      (130, 78, .66),
      (269, 70, 1.13),
      (332, 29, .69),
    ]) {
      at(x - 9 * t, y, s, () {
        box(-39, -7, 78, 14, paper, 7);
        dot(-5, -9, 16, paper);
        dot(12, -7, 10, paper);
      });
    }
    _confetti();
    // A ribboned parcel lifts with a bunch of helium balloons.
    at(176 + 12 * _flutter(0), 84 - 5 * rise, 1, () {
      for (final (x, y, s, v) in [
        (-84.0, -38.0, .81, 0x0d9181),
        (77.0, -33.0, .73, 0x7860c2),
        (-39.0, -54.0, .92, 0xe13c53),
        (39.0, -55.0, .94, 0xff991a),
        (0.0, -46.0, 1.1, 0xbd346e),
      ]) {
        final a = x + 6 * _flutter(x * .02);
        stroke(
          Path()
            ..moveTo(0, -7)
            ..quadraticBezierTo(a * .62, -7, a, y + 21 * s),
          ink,
          1,
        );
        at(a, y, s, () {
          poly([-4, 27, 0, 19, 4, 27], v);
          fill(
            Path()
              ..moveTo(0, 22)
              ..cubicTo(-15, 20, -34, -21, 0, -23)
              ..cubicTo(34, -21, 15, 20, 0, 22),
            v,
          );
          oval(-3, -5, 13, 15, mix(v, paper, .16));
          at(-9, -11, 1, () => oval(0, 0, 2.7, 5, paper), .57);
        }, -.001 * x);
      }
      box(-22, -8, 44, 19, 0x037265);
      box(-24, -12, 48, 7, 0x069d8c);
      box(-4, -12, 8, 23, 0xffd152);
      poly([0, -12, 14, -21, 15, -12, -15, -12, -14, -21], 0xffd152);
    });
    fill(
      Path()
        ..moveTo(0, 71)
        ..quadraticBezierTo(152, 118, 360, 77)
        ..lineTo(360, 101)
        ..lineTo(0, 101),
      ink,
    );
  }
}
