part of 'festival_art.dart';

extension _Valley on _Art {
  void _bangles() {
    wash(dark ? 0x69364d : 0xfa996f);
    // Gold buta motifs and a woven border on the shop cloth.
    for (int j = 0; j < 3; j++) {
      for (int i = 0; i < 13; i++) {
        final x = i * 31 + 15 * (j % 2), y = j * 24 + 11;
        _petal(x, y + 4, 9, 0, fade(_brass, .52));
        _petal(x - 1, y + 4, 7, -1.18, fade(_brass, .52));
        _petal(x + 1, y + 4, 7, 1.18, fade(_brass, .52));
      }
    }
    box(0, 76, 360, 25, _sindur);
    box(0, 89, 360, 13, ink);
    for (int i = 0; i < 34; i++) {
      poly([
        i * 11,
        82,
        i * 11 + 5,
        77,
        i * 11 + 10,
        82,
        i * 11 + 5,
        87,
      ], _sayapatri);
      dot(i * 11 + 5, 82, 1.4, _sindur);
    }
    void stack(num x, num y, num k, num angle, int count) {
      at(x, y, k, () {
        for (int j = count - 1; j >= 0; j--) {
          final u = 6.0 * j;
          final col = const [
            _jade,
            _jade,
            _sayapatri,
            _sindur,
            _sindur,
            0xbf1936,
            _sayapatri,
          ][j % 7];
          final ring = Path()
            ..addOval(
              Rect.fromCenter(center: Offset(u, 0), width: 36, height: 64),
            );
          stroke(ring, mix(col, _timber, .37), 5.6);
          stroke(ring, col, 3.9);
          stroke(
            Path()
              ..moveTo(u - 11, -25)
              ..quadraticBezierTo(u - 1, -37, u + 11, -26),
            fade(paper, .8),
            1.6,
          );
          if (col == _sayapatri) {
            for (int i = -3; i <= 3; i++) {
              final a = i * .35;
              dot(u + 18 * math.cos(a), 32 * math.sin(a), 1.6, paper);
            }
          } else {
            line(u + 17, -7, u + 17.6, -3, paper, 1.3);
          }
        }
      }, angle);
    }

    stack(55, 59, .75, -.25, 13);
    stack(252, 39, .94, .21, 11);
    stack(139, 57, 1.13, -.15 + sway * .075, 13);
    for (final (x, y, k) in [
      (82, 75, 10),
      (100, 79, 8),
      (275, 76, 11),
      (287, 69, 7),
    ]) {
      _garland(x, y, k);
    }
  }

  void _teejCourt() {
    wash(dark ? 0x7d3847 : 0xffb574);
    // Carved posts at the sides of a courtyard.
    for (final x in [19, 341]) {
      box(x - 7, 0, 14, 88, _timber);
      box(x - 3, 0, 4, 88, _tile);
      for (final y in [18, 23, 75, 82]) {
        box(x - 11, y, 22, 3, _brass);
      }
      poly([x - 32, 0, x + 33, 0, x, 25], _timber);
    }
    _festoon(18, 342, 24);
    _land(82, 75, 96, _tile);
    // Brass oil lamps and red glass beads beneath the carved lintel.
    for (final x in [65, 120, 180, 240, 295]) {
      final h = x == 180 ? 1.32 : (x == 120 || x == 240 ? .93 : .68);
      at(x, 87, h, () {
        poly([-17, 0, 17, 0, 7, -6, -7, -6], _brass);
        box(-3, -26, 6, 22, _sayapatri);
        dot(0, -13, 6, _brass);
        _diya(0, -28, .89);
      });
    }
    for (int i = 0; i < 38; i++) {
      _garland(
        i * 10,
        95 + 4 * math.cos(i * .37),
        6,
        i % 3 == 1 ? _sindur : _sayapatri,
      );
    }
    box(0, 98, 360, 3, ink);
  }

  void _threads() {
    wash(dark ? 0x663138 : 0xf0a34e);
    box(0, 59, 360, 42, 0xa62b33);
    for (int i = 0; i < 48; i++) {
      line(i * 8, 60, i * 8 - 17, 100, fade(_brass, .5), 2);
    }
    oval(183, 71, 140, 25, _timber);
    oval(183, 67, 140, 25, _sayapatri);
    oval(183, 66, 133, 21, _brass);
    oval(183, 66, 127, 18, 0xba542a);
    // Copper lota. The six strands are gathered into two groups of three.
    at(85, 44, 1, () {
      oval(0, 2, 25, 22, _timber);
      oval(4, 1, 21, 21, _brass);
      oval(11, -4, 9, 12, _sayapatri);
      box(-14, -22, 28, 12, _tile);
      oval(0, -22, 20, 5, _sayapatri);
      oval(0, -23, 16, 3, _timber);
      line(-22, 4, 23, 4, _tile, 2);
      line(-19, 12, 20, 12, _tile, 2);
    });
    for (int i = 0; i < 6; i++) {
      final u = i * 1.8;
      final thread = Path()
        ..moveTo(130, 49)
        ..cubicTo(104 - u, 5 + u, 209, 4 + u, 231 - u, 25)
        ..cubicTo(265 - u, 62, 145 + u, 84 - u, 130, 49);
      stroke(thread, i % 3 == 0 ? 0xd5aa70 : paper, 2.2);
    }
    for (final x in [129, 133]) {
      oval(x, 50, 4, 5, paper);
    }
    // Red and yellow doro, wound into a hank on the offering tray.
    for (int i = 0; i < 9; i++) {
      final y = 65.0 + i * 1.6;
      stroke(
        Path()
          ..moveTo(161, y)
          ..cubicTo(132, y - 17, 251, y - 21, 246, y - 6)
          ..quadraticBezierTo(218, y + 6, 161, y),
        i.isOdd ? _sindur : _sayapatri,
        2,
      );
    }
    line(187, 53, 190, 80, _sindur, 5);
    line(190, 53, 193, 80, _sayapatri, 2);
    for (final (x, y, r) in [
      (99, 71, 10),
      (116, 65, 8),
      (128, 76, 8),
      (268, 73, 13),
    ]) {
      _garland(x, y, r);
    }
    _diya(284, 50, 1.15);
    _land(91, 101, 96, ink);
  }

  void _lake() {
    const granite = 0x4c5470, water = 0x2b8d99;
    wash(dark ? 0x6e80a6 : 0xffc89c);
    dot(213, 23, 17, 0xfff1c3);
    // Steep glacial basin at Gosaikunda.
    poly([
      0,
      4,
      52,
      21,
      75,
      17,
      114,
      36,
      147,
      21,
      160,
      26,
      176,
      22,
      207,
      43,
      257,
      16,
      283,
      32,
      306,
      11,
      360,
      24,
      360,
      66,
      0,
      66,
    ], 0x8e90aa);
    poly([
      109,
      40,
      147,
      21,
      160,
      26,
      176,
      22,
      201,
      39,
      175,
      30,
      181,
      38,
      149,
      26,
      145,
      40,
      138,
      31,
    ], paper);
    poly([
      224,
      38,
      257,
      16,
      279,
      30,
      257,
      23,
      265,
      34,
      251,
      26,
      247,
      34,
    ], paper);
    poly([
      0,
      21,
      33,
      28,
      84,
      56,
      156,
      45,
      198,
      50,
      224,
      43,
      247,
      48,
      309,
      29,
      360,
      4,
      360,
      64,
      0,
      64,
    ], granite);
    _water(55, water, x: 213);
    fill(
      Path()
        ..moveTo(0, 23)
        ..lineTo(74, 54)
        ..lineTo(155, 65)
        ..quadraticBezierTo(96, 65, 57, 75)
        ..lineTo(0, 83),
      _indigo,
    );
    poly([237, 61, 323, 45, 360, 34, 360, 73], _indigo);
    _birds(105, 16);
    for (final x in [265, 297, 321]) {
      at(x, 87, x == 265 ? 1 : (x == 297 ? .7 : .57), () {
        line(0, 0, 0, -59, _timber, 2.8);
        poly([0, -71, 4, -59, 0, -55, -4, -59], _brass);
        stroke(
          Path()
            ..moveTo(-13, -62)
            ..cubicTo(-12, -30, 12, -30, 13, -62),
          _brass,
          3.2,
        );
        for (final s in [-1, 1]) {
          poly([s * 13, -67, s * 9, -57, s * 16, -58], _brass);
        }
        stroke(
          Path()
            ..moveTo(0, -34)
            ..quadraticBezierTo(-13, -21, -25, -28 + sway * 8),
          _sindur,
          4,
        );
      });
    }
    poly([
      0,
      73,
      39,
      78,
      53,
      85,
      94,
      84,
      121,
      93,
      222,
      96,
      267,
      75,
      284,
      78,
      309,
      69,
      360,
      79,
      360,
      101,
      0,
      101,
    ], ink);
  }

  void _maghi() {
    wash(dark ? 0x655151 : 0xffb865);
    // Food laid out on a sewn leaf plate, with ghee and a cut yam.
    box(0, 62, 360, 40, _timber);
    for (int j = 0; j < 4; j++) {
      line(0, 69 + 8 * j, 360, 69 + 8 * j, _tile, 1.4);
    }
    oval(172, 78, 142, 18, ink);
    for (int j = 0; j < 6; j++) {
      final a = j * math.pi / 3;
      at(178 + 84 * math.cos(a), 68 + 14 * math.sin(a), 1, () {
        oval(0, 0, 58, 14, j.isEven ? _jade : 0x538445);
        line(-45, 0, 46, 0, 0xa9b963, 1.5);
        for (int i = -2; i <= 2; i++) {
          line(i * 13, 0, i * 13 + 10, 10, 0xa9b963);
        }
      }, .08 * math.cos(a));
    }
    at(77, 50, 1, () {
      fill(
        Path()
          ..moveTo(-33, 0)
          ..quadraticBezierTo(-31, 26, 0, 26)
          ..quadraticBezierTo(31, 26, 33, 0),
        _brass,
      );
      oval(0, 0, 33, 9, _sayapatri);
      oval(0, 0, 29, 6, 0xffe990);
      oval(0, -4, 13, 6, paper);
      line(6, -4, 33, -33 + sway * 6, _timber, 4);
    });
    for (int j = 0; j < 3; j++) {
      at(217, 72 - j * 9, 1, () {
        box(-24, -7, 48, 12, _timber, 4);
        oval(0, 0, 24, 8, _timber);
        oval(0, -6, 24, 8, 0x873e24);
        oval(-2, -7, 18, 5, 0xbb652f);
      }, .06 * j);
    }
    for (final (x, y, k) in [(281, 53, 1.0), (267, 69, .82), (293, 69, .72)]) {
      at(x, y, k, () {
        box(-17, -10, 34, 21, _tile, 5);
        oval(0, 9, 17, 8, _tile);
        oval(0, -8, 17, 10, 0xffd27a);
        oval(0, -8, 11, 7, paper);
        for (int i = -1; i <= 1; i++) {
          line(i * 8, 6, i * 8 - 1, 9, _timber, 1.5);
        }
      }, .19);
    }
    for (final (x, y) in [
      (138, 53),
      (166, 52),
      (153, 30),
      (125, 68),
      (178, 66),
      (151, 68),
    ]) {
      final black = x == 138 || x == 178 || x == 153;
      dot(x, y, 15, black ? _timber : 0xc76d30);
      dot(x - 2, y - 2, 13, black ? 0x453541 : _sayapatri);
      for (int j = 0; j < 31; j++) {
        final a = 2.4 * j, r = 2.37 * math.sqrt(j);
        at(x + r * math.cos(a), y + r * math.sin(a), 1, () {
          oval(0, 0, 1.7, .88, black ? 0xa6846b : paper);
        }, a);
      }
    }
    box(0, 96, 360, 6, ink);
  }

  void _rivers() {
    wash(dark ? 0x855c5e : 0xf7a750);
    _brassSun(110, 27, 16);
    _birds(220, 17);
    _land(23, 14, 53, 0x73856b);
    // Aerial view. The two currents meet at the tip of Devghat.
    _water(39, 0x388c8f, x: 108);
    fill(
      Path()
        ..moveTo(208, 37)
        ..lineTo(360, 37)
        ..lineTo(360, 86)
        ..cubicTo(268, 65, 217, 66, 132, 101)
        ..lineTo(104, 101)
        ..quadraticBezierTo(164, 68, 208, 37),
      0x8bc3aa,
    );
    for (int i = 0; i < 4; i++) {
      stroke(
        Path()
          ..moveTo(353, 46.0 + 5 * i)
          ..quadraticBezierTo(
            225,
            37.0 + i * 4,
            142 + i * 6.0 + sway * 7,
            84.0 + i * 4,
          ),
        fade(paper, .57),
        1.2,
      );
    }
    fill(
      Path()
        ..moveTo(103, 33)
        ..quadraticBezierTo(179, 42, 180, 77)
        ..quadraticBezierTo(251, 44, 299, 34)
        ..lineTo(229, 31),
      0xffd278,
    );
    poly([114, 33, 156, 40, 181, 67, 216, 49, 270, 35, 215, 30], _jade);
    for (int j = 0; j < 8; j++) {
      final x = 136 + j * 14, y = 30 + math.sin(j * 3.4) * 6;
      dot(x, y, 9, 0x296553);
      dot(x + 4, y - 3, 6, 0x5a8f55);
    }
    for (final (x, y, k) in [(175, 49, .64), (199, 51, 1.0), (216, 44, .69)]) {
      at(x, y, k, () {
        box(-9, -13, 18, 15, paper);
        box(-3, -8, 6, 10, _tile, 3);
        fill(
          Path()
            ..moveTo(-11, -12)
            ..quadraticBezierTo(-9, -24, 0, -32)
            ..quadraticBezierTo(9, -24, 11, -12),
          _sindur,
        );
        dot(0, -33, 2, _sayapatri);
        poly([-2, -33, 0, -42, 2, -33], _brass);
      });
    }
    for (int i = 0; i < 4; i++) {
      box(173 + i * 2, 53 + i * 3, 28 - i * 4, 3, i.isOdd ? _brass : _timber);
    }
    for (int i = 0; i < 3; i++) {
      _diya(213 + 26 * i + sway * 4, 78 - i * 6, .44);
    }
    poly([
      0,
      47,
      42,
      59,
      87,
      92,
      134,
      96,
      264,
      94,
      325,
      75,
      360,
      53,
      360,
      101,
      0,
      101,
    ], ink);
  }

  void _cow() {
    wash(dark ? 0x814456 : 0xffac63);
    _facades(36, 50, night: dark);
    _pagoda(300, 89, .84, levels: 3);
    _land(80, 82, 103, ink);
    // Painted cloth behind a three-quarter portrait.
    fill(
      Path()
        ..moveTo(144, 89)
        ..quadraticBezierTo(181, 42, 238, 59)
        ..quadraticBezierTo(270, 69, 275, 97)
        ..lineTo(144, 97),
      paper,
    );
    fill(
      Path()
        ..moveTo(205, 57)
        ..quadraticBezierTo(265, 47, 276, 100)
        ..lineTo(217, 100),
      _sindur,
    );
    for (int i = 0; i < 5; i++) {
      final x = 222 + 9 * i;
      poly([x, 71, x + 4, 78, x, 85, x - 4, 78], _sayapatri);
      dot(x, 78, 1.5, _sindur);
    }
    line(215, 93, 270, 93, _sayapatri, 3);
    at(149, 49, 1.03, () {
      fill(
        Path()
          ..moveTo(-18, 4)
          ..lineTo(2, 47)
          ..lineTo(56, 47)
          ..lineTo(21, -13),
        0xe5a959,
      );
      for (final s in [-1.0, 1.0]) {
        c.save();
        c.scale(s, 1);
        fill(
          Path()
            ..moveTo(13, -16)
            ..quadraticBezierTo(35, -19, 29, -42)
            ..quadraticBezierTo(23, -26, 10, -25),
          _timber,
        );
        line(18, -23, 21, -19, _brass, 2);
        at(20, -14, 1, () {
          fill(
            Path()
              ..moveTo(0, 0)
              ..quadraticBezierTo(13, -10, 37, 5)
              ..quadraticBezierTo(20, 21, 0, 8),
            paper,
          );
          fill(
            Path()
              ..moveTo(6, 3)
              ..quadraticBezierTo(19, -3, 31, 6)
              ..quadraticBezierTo(18, 14, 6, 3),
            0xdc8766,
          );
          dot(26, 10, 3, _sayapatri);
        }, s * .18 * sway);
        c.restore();
      }
      fill(
        Path()
          ..moveTo(-21, -21)
          ..quadraticBezierTo(0, -36, 22, -19)
          ..quadraticBezierTo(32, 2, 9, 24)
          ..lineTo(-18, 25)
          ..quadraticBezierTo(-36, -7, -21, -21),
        paper,
      );
      fill(
        Path()
          ..moveTo(4, -28)
          ..quadraticBezierTo(29, -25, 24, -5)
          ..quadraticBezierTo(20, 8, 5, -3)
          ..lineTo(10, -14),
        0xba6236,
      );
      for (final x in [-17, 13]) {
        oval(x, -5, 4, 5, _timber);
        dot(x - 1, -7, 1.5, paper);
        stroke(
          Path()
            ..moveTo(x - 3.0, -12)
            ..quadraticBezierTo(x + 1.0, -14, x + 4.0, -12),
          _timber,
          1.3,
        );
      }
      dot(-3, -16, 5, _sindur);
      dot(-4, -18, 1.3, _sayapatri);
      oval(-6, 21, 17, 11, 0xe29072);
      for (final x in [-15, 3]) {
        oval(x, 19, 2.7, 2, _timber);
      }
      stroke(
        Path()
          ..moveTo(-11, 26)
          ..quadraticBezierTo(-5, 28, 1, 25),
        _timber,
        1.4,
      );
    }, -.13 + .16 * sway);
    for (int i = 0; i < 8; i++) {
      _garland(
        158 + 6 * i,
        92 - .76 * i * i,
        6,
        i % 3 == 2 ? _sindur : _sayapatri,
      );
    }
    _birds(56, 20);
    box(0, 97, 360, 5, ink);
  }

  void _procession() {
    wash(dark ? 0x91423f : 0xffbf79);
    _facades(59, 44, night: dark);
    _pagoda(67, 82, .6, levels: 5);
    box(0, 75, 360, 26, ink);
    // Bamboo frames, straw horns and a flower under each cow face.
    void tower(num x, num y, num k, Object cloth) {
      at(x, y, k, () {
        line(-44, 0, 44, 0, _timber, 5);
        line(-44, -1, 44, -1, _brass, 2);
        at(0, 0, 1, () {
          poly([-17, 0, -11, -60, 11, -60, 17, 0], cloth);
          for (final s in [-1.0, 1.0]) {
            line(16 * s, -1, 10 * s, -59, _sindur, 4);
            line(12 * s, -1, 7 * s, -59, _sayapatri, 1);
            stroke(
              Path()
                ..moveTo(6 * s, -58)
                ..quadraticBezierTo(18 * s, -62, 11 * s, -75),
              _brass,
              4,
            );
            stroke(
              Path()
                ..moveTo(6 * s, -58)
                ..quadraticBezierTo(18 * s, -62, 11 * s, -75),
              _sayapatri,
              1.4,
            );
            for (int j = 0; j < 6; j++) {
              _garland(
                (11 + j) * s,
                -49 + 7 * j,
                3.1,
                j.isEven ? _sayapatri : _sindur,
              );
            }
            _petal(0, -61, 17, .31 * s, _jade);
            dot(s * 4, -74, 2.2, _indigo);
          }
          poly([-11, -61, 11, -61, 6, -46, -6, -46], paper);
          for (final s in [-1, 1]) {
            dot(s * 4, -56, 1.7, _timber);
          }
          oval(0, -48, 5, 3, _tile);
          _garland(0, -64, 5);
          box(-9, -40, 18, 20, _sayapatri);
          box(-7, -38, 14, 16, 0xabe1d7);
          _garland(0, -30, 7, _sindur);
          for (int j = 0; j < 3; j++) {
            line(
              -13,
              -5 - j * 4,
              13,
              -5 - j * 4,
              j == 1 ? _sayapatri : _sindur,
              2,
            );
          }
        }, .06 * sway);
      });
    }

    tower(282 + 8 * rise, 76, .72, paper);
    tower(168 + 10 * rise, 79, .96, 0x271d32);
    for (int i = 0; i < 7; i++) {
      final x = 5.0 + i * 60;
      line(x, 86, x + 31, 86, _brass, 1.4);
      for (int j = 0; j < 3; j++) {
        _garland(
          x + j * 9,
          86 + 4 * math.sin(j * 1.55),
          4.8,
          j.isEven ? _sayapatri : _sindur,
        );
      }
    }
    box(0, 98, 360, 3, ink);
  }
}
