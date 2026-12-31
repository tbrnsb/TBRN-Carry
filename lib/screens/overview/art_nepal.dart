part of 'festival_art.dart';

// Small plates from Nepal. A common set of wood, brass and textile pigments
// keeps distant architecture and close-up objects in the same family.
const _sayapatri = 0xffb735,
    _sindur = 0xd43636,
    _tile = 0xb44b38,
    _timber = 0x462634,
    _jade = 0x08786b,
    _brass = 0xe68732,
    _indigo = 0x383962;

extension _Nepal on _Art {
  double get sway => math.sin(math.pi * 2 * t) * (1 - t);
  double get rise => math.sin(math.pi * t);
  void nepal(Occasion o) {
    switch (o) {
      case Occasion.dashain:
        b ? _kites() : _ping();
      case Occasion.tihar:
        b ? _dog() : _diyas();
      case Occasion.chhath:
        _ghat();
      case Occasion.holi:
        b ? _jets() : _gulal();
      case Occasion.tamu:
        b ? _weave() : _village();
      case Occasion.sonam:
        b ? _tamangCourt() : _damphu();
      case Occasion.gyalpo:
        b ? _gompa() : _butter();
      case Occasion.shiva:
        b ? _trident() : _pashupati();
      case Occasion.buddha:
        b ? _lumbini() : _boudha();
      case Occasion.nepal:
        b ? _trail() : _square();
      case Occasion.indra:
        b ? _lakhe() : _chariot();
      case Occasion.bisket:
        b ? _axle() : _lingo();
      case Occasion.teej:
        b ? _teejCourt() : _bangles();
      case Occasion.janai:
        b ? _lake() : _threads();
      case Occasion.maghi:
        b ? _rivers() : _maghi();
      case Occasion.gai:
        b ? _procession() : _cow();
      default:
        throw StateError('Missing print for ${o.name}');
    }
  }

  void _land(double h, double a, double d, Object col) {
    fill(
      Path()
        ..moveTo(-1, h)
        ..cubicTo(104, a, 213, d, 361, h + 3)
        ..lineTo(361, 102)
        ..lineTo(-1, 102),
      col,
    );
  }

  void _water(double y, Object pigment, {double x = 165}) {
    box(0, y, 360, 102 - y, pigment);
    for (int i = 0; i < 36; i++) {
      final dy = y + (98 - y) * (i * 13 % 37) / 37;
      final dx = (i * 57 % 369 - 6) + sway * 6;
      line(dx, dy, dx + 8 + i % 15, dy, fade(paper, .33), .85);
    }
    for (int i = 0; i < 9; i++) {
      final dx = x + math.sin(i * 4 + t * 6.283) * 7;
      oval(
        dx,
        y + 1 + (94 - y) * i / 9,
        22 - i * 1.8,
        1.1,
        fade(0xffdf84, .9 - i * .07),
      );
    }
  }

  void _brassSun(num x, num y, num r) {
    dot(x, y, r + 7, fade(0xffc651, .25));
    dot(x, y, r, 0xffad37);
    dot(x, y - 1, r * .8, 0xffdf78);
  }

  void _birds(double x, double y) {
    for (int i = 0; i < 3; i++) {
      at(x + i * 19 + rise * 7, y + (i == 1 ? -7 : 1), 1, () {
        stroke(
          Path()
            ..moveTo(-5, -2)
            ..quadraticBezierTo(-1, -2, 0, 2)
            ..quadraticBezierTo(1, -2, 5, -2),
          dark ? paper : ink,
          1.4,
        );
      }, sway * .2);
    }
  }

  void _petal(num x, num y, num r, num a, Object col) {
    at(x, y, r, () {
      fill(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-.63, -.64, 0, -1)
          ..quadraticBezierTo(.62, -.6, 0, 0),
        col,
      );
    }, a);
  }

  void _garland(num x, num y, num r, [Object col = _sayapatri]) {
    at(x, y, r, () {
      for (int i = 0; i < 9; i++) {
        dot(.63 * math.cos(i * .698), .63 * math.sin(i * .698), .41, col);
      }
      dot(0, 0, .59, mix(col, _sindur, .4));
      dot(.1, -.12, .33, 0xffffae);
    });
  }

  // The cord follows the same parabola as the flower garland. Anchor each
  // visible end to a timber post in the street behind the procession.
  void _festoon(double left, double right, double depth) {
    for (final x in [left, right]) {
      if (x < 0 || x > 360) continue;
      line(x, 7, x, 65, _timber, 1.8);
      box(x - 2.5, 13, 5, 2, _brass);
    }
    stroke(
      Path()
        ..moveTo(left, 7)
        ..quadraticBezierTo((left + right) / 2, 7 + depth * 2, right, 7),
      _timber,
      1.2,
    );
    final count = ((right - left) / 10).ceil();
    for (int i = 0; i <= count; i++) {
      final u = i / count;
      _garland(
        left + (right - left) * u,
        4 * u * (1 - u) * depth + 7,
        5.8,
        i % 4 == 1 ? _sindur : _sayapatri,
      );
    }
  }

  void _facades(int seed, double h, {bool night = false}) {
    final random = math.Random(seed);
    for (double x = -5; x < 360;) {
      final w = 26 + random.nextDouble() * 26, y = h + random.nextDouble() * 25;
      final col = night
          ? mix(_indigo, ink, random.nextDouble() * .7)
          : mix(_tile, 0xf4b370, random.nextDouble() * .7);
      box(x, y, w, 100, col);
      box(x - 2, y, w + 4, 3, _timber);
      for (double j = y + 6; j < 97; j += 18) {
        for (double i = x + 6; i < x + w - 4; i += 9) {
          box(i, j, 5, 8, night && random.nextBool() ? 0xffcd69 : _timber, 1);
          line(i + 2.5, j, i + 2.5, j + 8, col, .8);
        }
        box(x, j + 10, w, 1, _timber);
      }
      x += w;
    }
  }

  void _pagoda(
    num x,
    num y,
    num k, {
    int levels = 3,
    Object wall = _tile,
    Object roof = _timber,
  }) {
    at(x, y, k, () {
      for (int i = 0; i < 3; i++) {
        box(-46 + i * 4, -3 - i * 3, 92 - i * 8, 3, i == 1 ? _brass : roof);
      }
      for (int i = 0; i < levels; i++) {
        final w = 38 - i * 7.0, top = -29 - i * 18.0;
        box(-w * .65, top, w * 1.3, 20, wall);
        for (int j = -2; j <= 2; j++) {
          box(j * w * .23 - 2.5, top + 3, 5, 14, roof);
          dot(j * w * .23, top + 7, 1.3, _sayapatri);
        }
        final path = Path()
          ..moveTo(-w - 3, top - 3)
          ..quadraticBezierTo(-w * .7, top, -w * .24, top - 13)
          ..lineTo(w * .24, top - 13)
          ..quadraticBezierTo(w * .7, top, w + 3, top - 3)
          ..lineTo(w, top + 1)
          ..lineTo(-w, top + 1)
          ..close();
        fill(path, roof);
        line(-w, top + 1, w, top + 1, _brass, 1.7);
        for (double a = -w + 5; a < w; a += 7) {
          line(a, top + 2, a * .82, top + 8, roof, 1.6);
        }
      }
      final fin = -24 - levels * 18;
      line(0, fin + 2, 0, fin - 10, _timber, 2);
      dot(0, fin - 4, 3, _sayapatri);
    });
  }

  void _kite(num x, num y, num k, Object col, double tilt) {
    at(x, y - 5 * rise, k, () {
      poly([0, -19, 18, 0, 0, 21, -18, 0], col);
      poly([0, -19, 18, 0, 0, 5], paper);
      poly([0, 5, 18, 0, 0, 21], _sayapatri);
      line(0, -18, 0, 21, _timber, .7);
      stroke(
        Path()
          ..moveTo(-18, 0)
          ..quadraticBezierTo(0, -8, 18, 0),
        _timber,
        .8,
      );
      stroke(
        Path()
          ..moveTo(0, -19)
          ..lineTo(18, 0)
          ..lineTo(0, 21)
          ..lineTo(-18, 0)
          ..close(),
        _timber,
        1.15,
      );
      poly([0, 20, 6, 28, -6, 28], col);
      line(-5, 27, 5, 27, _timber, .8);
    }, tilt + .24 * sway);
  }

  void _ping() {
    wash(dark ? 0x76585d : 0xffb957);
    _brassSun(88, 40, 24);
    _land(31, 17, 93, mix(sky, _jade, .43));
    _land(63, 103, 20, 0x41826d);
    for (int i = 0; i < 4; i++) {
      _land(
        53 + i * 9,
        13 + i * 12,
        119 - i * 7,
        i.isEven ? 0xc78b35 : 0xeabc52,
      );
    }
    _land(81, 99, 59, 0x246752);
    at(241, 13, 1, () {
      for (final x in [-53, -32, 36, 56]) {
        final frame = Path()
          ..moveTo(x.toDouble(), 76)
          ..quadraticBezierTo(x * .6, 22, 0, 0);
        stroke(frame, _timber, 3.3);
        stroke(frame, _brass, 1.3);
      }
      line(-13, 0, 12, 0, _timber, 4);
      at(0, 0, 1, () {
        for (final x in [-8, 8]) {
          line(x, 0, x, 48, _timber, 1.3);
        }
        box(-12, 47, 24, 4, _sindur, 2);
      }, .32 + .48 * sway);
      for (int i = 0; i < 3; i++) {
        line(-7, 2 + i * 2, 7, 2 + i * 2, _sayapatri);
      }
    });
    _kite(51, 24, .66, _sindur, .34);
    _kite(151, 15, .4, _indigo, .24);
    for (int i = 0; i < 32; i++) {
      final x = i * 12;
      _petal(x, 100, 10 + math.sin(i) * 7, .55, ink);
    }
    _land(81, 110, 72, ink);
  }

  void _kites() {
    wash(dark ? 0x604669 : 0xfab586);
    _facades(42, 54, night: dark);
    _pagoda(49, 99, .62);
    _birds(102, 33);
    _land(78, 84, 108, ink);
    for (final (x, y, k, col) in [
      (248.0, 33.0, 1.48, _sindur),
      (146.0, 24.0, .75, _jade),
      (317.0, 38.0, .84, _indigo),
    ]) {
      stroke(
        Path()
          ..moveTo(x, y - rise * 5)
          ..quadraticBezierTo(x - 12, 74, 85, 81),
        dark ? 0xffce85 : _timber,
        .9,
      );
      _kite(x, y, k, col, .64);
    }
    at(85, 81, 1, () {
      line(-53, 0, 55, 0, _timber, 5);
      box(-24, -11, 48, 22, _jade, 4);
      for (int i = -21; i < 22; i += 3) {
        line(i, -10, i + 3, 10, paper, .8);
      }
      for (final x in [-26, 26]) {
        box(x - 3, -17, 6, 34, _sindur, 3);
      }
    }, -.24 + sway * .3);
  }

  void _flame(num x, num y, num k) {
    at(x, y, k, () {
      dot(0, -8, 22, fade(0xffb43a, .12));
      dot(0, -8, 13, fade(0xffb43a, .18));
      fill(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-13, -3, 2 + sway * 5, -21 - rise * 3)
          ..quadraticBezierTo(11, -3, 0, 0),
        _sayapatri,
      );
      oval(0, -5, 3, 5, paper);
    });
  }

  void _diya(num x, num y, num k) {
    at(x, y, k, () {
      fill(
        Path()
          ..moveTo(-20, 0)
          ..cubicTo(-16, 19, 16, 19, 20, 0),
        _tile,
      );
      oval(0, 0, 20, 3, _sayapatri);
      for (int j = -3; j <= 3; j++) {
        dot(j * 4, 9 - j * j * .52, 1.2, 0xffd470);
      }
      _flame(0, -1, 1);
    });
  }

  void _diyas() {
    wash(0x4d2751);
    _facades(11, 31, night: true);
    for (int j = 0; j < 3; j++) {
      final x = j * 120.0;
      stroke(
        Path()
          ..moveTo(x, 2)
          ..quadraticBezierTo(x + 60, 59, x + 120, 2),
        _timber,
        1.2,
      );
      for (int i = 0; i <= 12; i++) {
        double y = 3 + 114 * i / 12 * (1 - i / 12);
        dot(x + 10 * i, y, 4 + rise * 2, fade(_sayapatri, .3));
        dot(x + 10 * i, y, 2, 0xffefaf);
      }
    }
    box(0, 70, 360, 31, ink);
    for (final x in [-2, -1, 0, 1, 2]) {
      _diya(180 + 71 * x, 68 + x.abs() * 6, 1.52 - x.abs() * .4);
    }
  }

  void _dog() {
    wash(dark ? 0x5e3655 : 0xf49b57);
    _festoon(-12, 144, 27);
    _festoon(217, 374, 27);
    _land(61, 37, 115, _tile);
    _land(87, 64, 83, ink);
    for (final x in [65, 295]) {
      _diya(x, 73, .99);
    }
    at(180, 54, 1, () {
      oval(0, 53, 51, 44, 0xb95f32);
      at(0, 0, 1, () {
        for (final side in [-1.0, 1.0]) {
          poly([
            side * 14,
            -24,
            side * 36,
            -49,
            side * 39,
            -14,
            side * 29,
            1,
          ], _timber);
          poly([side * 20, -23, side * 34, -40, side * 32, -12], _tile);
        }
        oval(0, -2, 34, 34, 0xe28b3e);
        poly([-7, -31, 7, -31, 3, -14, 11, 8, -11, 8, -3, -14], paper);
        for (final x in [-15, 15]) {
          oval(x, -2, 4, 4.8, _timber);
          dot(x - 1, -4, 1.4, paper);
          oval(x, 13, 16, 11, 0xffd792);
        }
        oval(0, 22, 6, 9, 0xea7267);
        oval(0, 13, 17, 11, paper);
        oval(0, 7, 7, 4.8, _timber);
        line(0, 10, 0, 15, _timber, 1.6);
        stroke(
          Path()
            ..moveTo(-9, 16)
            ..quadraticBezierTo(-4, 21, 0, 15)
            ..quadraticBezierTo(5, 21, 9, 16),
          _timber,
          1.6,
        );
        dot(0, -19, 5, _sindur);
        dot(-1, -21, 1.3, paper);
      }, .06 + .17 * sway);
      for (int i = -5; i <= 5; i++) {
        _garland(i * 7, 43 - i * i * .88, 7, i.isEven ? _sayapatri : _sindur);
      }
    });
    box(0, 97, 360, 4, ink);
  }

  void _ghat() {
    final x = b ? 82.0 : 221.0;
    wash(b ? (dark ? 0x5e3451 : 0xf6a25c) : (dark ? 0x883e47 : 0xfd8555));
    _brassSun(x, 48 - 5 * rise, b ? 19 : 33);
    _birds(b ? 126 : 265, 25);
    for (int i = 0; i < 6; i++) {
      final a = b ? 323 - i * 22.0 : i * 19.0;
      box(a, 42 + i * 3, 28, 30, _tile);
      oval(a + 14, 42 + i * 3, 14, 13, _tile);
      line(a + 14, 27 + i * 3, a + 14, 40 + i * 3, _timber, 2);
    }
    _water(56, dark ? 0x335260 : 0x428b8f, x: x);
    for (int i = 0; i < 5; i++) {
      final w = 75 + i * 13;
      box(b ? 360 - w : 0, 54 + i * 9, w, 12, _timber);
      box(b ? 360 - w : 0, 54 + i * 9, w, 2, _brass);
    }
    if (b) {
      at(220, 70, 1.48, () {
        for (int i = 0; i < 7; i++) {
          _petal(0, -3, 31 + i % 3 * 8, -1.05 + i * .35, _jade);
        }
        for (int i = -3; i <= 3; i++) {
          dot(i * 14, -5 - i.abs() * 3, 12, i.isEven ? _sayapatri : _sindur);
        }
        oval(0, -18, 14, 19, 0x86472a);
        poly([-66, -7, 66, -7, 44, 19, -44, 19], _brass);
        for (int j = 0; j < 4; j++) {
          line(-61 + j * 5, -3 + j * 6, 61 - j * 5, -3 + j * 6, _timber, 1.4);
        }
        for (int j = -5; j <= 5; j++) {
          line(j * 10, -5, j * 8, 18, 0xffd888, 1.7);
        }
      });
    } else {
      // Sugarcane arches above the copper offering pot on the steps.
      for (final x in [70, 95]) {
        at(x, 72, 1, () {
          line(0, 0, 0, -53, _jade, 4);
          for (int j = 1; j <= 5; j++) {
            line(-2, -j * 9, 2, -j * 9, 0xd6cf71, 1.6);
          }
          for (final a in [-1.1, -.54, .38, .95]) {
            _petal(0, -49, 22, a, 0x166a53);
          }
        }, (x == 70 ? -.26 : .28) + .035 * sway);
      }
      oval(83, 70, 17, 14, _brass);
      oval(83, 58, 13, 4, _timber);
      _garland(83, 57, 8, _sayapatri);
      _diya(123, 76, .8);
    }
    for (int i = 0; i < 3; i++) {
      _diya((b ? 28 : 228) + i * 42 + sway * 3, 77 + i % 2 * 9, .42);
    }
    _land(95, 89, 102, ink);
  }

  static const _dyes = [
    0xf55736,
    0xf19d1b,
    0xe1296d,
    0x743b9a,
    0x0089a3,
    0x17a485,
  ];
  void _gulal() {
    wash(dark ? _indigo : 0xffba8b);
    final rnd = math.Random(32);
    for (int i = 0; i < 7; i++) {
      final x = i * 60.0, col = _dyes[i % 6];
      final y = 40 + math.cos(i * 5) * 18;
      final mound = Path()
        ..moveTo(x - 55, 87)
        ..cubicTo(x - 8, 60, x - 20, y, x, y)
        ..cubicTo(x + 15, y, x + 28, 69, x + 55, 87);
      fill(mound, col);
      stroke(
        Path()
          ..moveTo(x - 29, 68)
          ..quadraticBezierTo(x - 8, y - 3, x + 3, y + 5),
        fade(paper, .38),
        3,
      );
      for (int j = 0; j < 31; j++) {
        final a = rnd.nextDouble() * 2 - 1;
        dot(
          x + 29 * a,
          y + 22 * a.abs() - rnd.nextDouble() * (20 + 18 * rise),
          .5 + rnd.nextDouble() * 1.7,
          col,
        );
      }
    }
    for (int i = 0; i < 4; i++) {
      final x = i * 104 + 24.0, y = 70 + (i % 2) * 9.0;
      oval(x, y, 49, 17, _timber);
      oval(x, y - 2, 47, 14, 0xf2b456);
      oval(x, y - 2, 43, 11, _dyes[5 - i]);
      fill(
        Path()
          ..moveTo(x - 42, y - 2)
          ..quadraticBezierTo(x - 9, y - 42, x, y - 41)
          ..lineTo(x + 42, y - 2),
        _dyes[5 - i],
      );
      poly([
        x,
        y - 41,
        x + 42,
        y - 2,
        x + 12,
        y + 5,
        x - 7,
        y - 2,
      ], fade(_timber, .21));
      for (int j = 0; j < 18; j++) {
        dot(
          x - 16 + rnd.nextDouble() * 15,
          y - rnd.nextDouble() * 20,
          1,
          fade(paper, .62),
        );
      }
    }
    _land(86, 109, 83, ink);
  }

  void _jets() {
    wash(dark ? 0x463160 : 0xffd6e5);
    final rnd = math.Random(81);
    for (int side = 0; side < 2; side++) {
      c.save();
      if (side == 1) {
        c.translate(360, 0);
        c.scale(-1, 1);
      }
      for (int i = 0; i < 3; i++) {
        final col = _dyes[i + side * 3];
        final y = 7 + i * 11.0, h = 13 * rise;
        final arc = Path()
          ..moveTo(81, 64)
          ..cubicTo(146, y - h, 187, y + 8 - h, 282, 81);
        stroke(arc, col, 6 - i * 1.7);
        for (int j = 0; j < 30; j++) {
          final u = rnd.nextDouble(), z = 1 - u;
          dot(
            81 + 202 * u + 14 * sway,
            64 * z * z * z +
                3 * u * z * (y - h + 8 * u) +
                81 * u * u * u -
                26 * rnd.nextDouble() +
                12,
            .6 + rnd.nextDouble() * 2,
            col,
          );
        }
      }
      at(32, 90, 1, () {
        box(-44, -5, 48, 10, _indigo);
        box(-7, -14, 56, 28, _dyes[2 + side * 2], 4);
        box(45, -16, 9, 32, _sayapatri, 2);
        box(54, -6, 12, 12, _indigo);
        for (int i = 0; i < 4; i++) {
          line(6 + i * 9, -12, 6 + i * 9, 12, paper, 2);
        }
      }, -.52);
      c.restore();
    }
    _land(95, 61, 114, ink);
  }

  void _peak(double x, double y, double k, Object col) {
    at(x, y, k, () {
      poly([
        -99,
        85,
        -34,
        30,
        -29,
        31,
        -8,
        6,
        0,
        0,
        13,
        14,
        20,
        13,
        40,
        37,
        45,
        36,
        101,
        85,
      ], col);
      poly([
        -42,
        38,
        -34,
        30,
        -29,
        31,
        -8,
        6,
        0,
        0,
        13,
        14,
        20,
        13,
        37,
        35,
        18,
        25,
        21,
        33,
        6,
        17,
        7,
        28,
        -3,
        15,
        -19,
        36,
        -16,
        25,
      ], dark ? 0x91accc : paper);
      poly([
        0,
        0,
        13,
        14,
        20,
        13,
        40,
        37,
        45,
        36,
        101,
        85,
        38,
        85,
        3,
        21,
      ], fade(ink, .25));
    });
  }

  void _cottage(num x, num y, num k, {bool white = true}) {
    at(x, y, k, () {
      box(-26, -26, 52, 26, white ? paper : _tile);
      box(-26, -6, 52, 6, _tile);
      box(-6, -16, 12, 16, _timber);
      for (int i in [-1, 1]) {
        box(17 * i - 4, -18, 8, 10, _timber);
        line(17 * i, -18, 17 * i, -9, _brass);
      }
      poly([-34, -23, -16, -38, 16, -38, 34, -23], _indigo);
      line(-32, -23, 32, -23, _timber, 3);
      for (int j = -3; j <= 3; j++) {
        line(j * 4, -37, j * 7, -25, fade(paper, .45));
      }
    });
  }

  void _village() {
    wash(dark ? 0x385876 : 0x93c3cf);
    _peak(195, 3, 1.17, 0x5782a2);
    _peak(272, 16, 1, 0x508596);
    _land(24, 26, 107, 0x2e7566);
    _land(63, 104, 35, 0x6d963e);
    for (int i = 0; i < 4; i++) {
      stroke(
        Path()
          ..moveTo(0, 51 + i * 9)
          ..cubicTo(129, 92 + i * 7, 145, 86 + i * 7, 360, 55 + i * 9),
        0xe2b54e,
        3,
      );
    }
    for (final (x, y, k) in [
      (31, 52, .62),
      (70, 65, .71),
      (295, 65, .73),
      (335, 75, .9),
      (128, 86, 1.13),
      (40, 93, 1.35),
    ]) {
      _cottage(x, y, k);
    }
    _birds(83, 17);
    _land(96, 72, 114, ink);
    // The last terrace sits in front of the ridge.
    _brassSun(322, 20, 11);
    for (int i = 0; i < 3; i++) {
      final x = 268.0 + i * 14 + 7 * sway;
      line(x, 20 - i * 4, x + 22, 20 - i * 4, fade(paper, .72), 2.3);
    }
  }

  void _textile(Object col, int rows) {
    box(0, 0, 360, rows * 17, col);
    for (int j = 0; j < rows; j++) {
      for (int i = -1; i < 19; i++) {
        final x = i * 22 + j % 2 * 11, y = j * 17 + 8;
        poly([
          x - 10,
          y,
          x,
          y - 7,
          x + 10,
          y,
          x,
          y + 7,
        ], j.isEven ? _sayapatri : paper);
        poly([x - 6, y, x, y - 4, x + 6, y, x, y + 4], col);
        dot(x, y, 1.4, paper);
      }
      line(0, j * 17, 360, j * 17, 0xfcb459);
    }
  }

  void _weave() {
    wash(dark ? _indigo : 0xf4ab79);
    at(-25, 67, 1.2, () {
      _textile(0xa12b43, 4);
    }, -.17);
    at(-31, 14, 1.2, () {
      _textile(0x15504e, 2);
    }, .16);
    at(230, 34, 1, () {
      for (int i = 0; i < 3; i++) {
        final r = 44 + i * 8.0;
        for (int j = 0; j < 29; j++) {
          final a = math.pi * j / 28;
          final x = r * math.cos(a), y = (r - 10) * math.sin(a);
          dot(x, y, 4.5, i == 1 ? _sindur : _sayapatri);
          dot(x - 1, y - 2, 1.4, paper);
        }
      }
      at(0, 47, 1, () {
        dot(0, 0, 16, _timber);
        dot(0, 0, 14, _sayapatri);
        for (int j = 0; j < 8; j++) {
          _petal(0, 0, 13, j * .785, _brass);
        }
        dot(0, 0, 6, _jade);
        dot(-1, -2, 2, paper);
      }, sway * .75);
    });
    box(0, 98, 360, 3, ink);
  }

  void _damphu() {
    wash(dark ? 0x454a70 : 0xf19755);
    _peak(49, 14, .94, dark ? 0x5e5572 : 0xca7663);
    _peak(311, 19, .92, dark ? 0x6b4e68 : 0xb15a5a);
    _land(38, 72, 29, dark ? 0x3a3c69 : 0x843c50);
    _land(44, 95, 63, _sindur);
    at(0, 82, 1, () {
      _textile(_indigo, 2);
    });
    at(184, 49, 1, () {
      box(-5, 30, 10, 56, _timber);
      dot(-4, 1, 44, _timber);
      dot(0, 0, 43, _tile);
      dot(0, 0, 38, 0xf2c581);
      dot(0, 0, 33, 0xffe0aa);
      for (int j = 0; j < 32; j++) {
        dot(math.cos(j * .19635) * 40, math.sin(j * .19635) * 40, 1.5, paper);
      }
      for (int j = 0; j < 3; j++) {
        final r = 12.0 + 8 * j + sway * 8;
        stroke(
          Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)),
          fade(_tile, .22),
          1.7,
        );
      }
      dot(0, 0, 6, _tile);
    }, -.26 + .09 * sway);
    for (int i = 0; i < 3; i++) {
      line(77 + i * 8, 48 - i * 5, 106 + i * 5, 55 - i * 9, _timber, 2);
      line(255 + i * 7, 40 + i * 9, 282 + i * 5, 36 + i * 11, _timber, 2);
    }
    box(0, 96, 360, 5, ink);
  }

  void _tamangCourt() {
    wash(dark ? 0x654877 : 0xffbd78);
    _brassSun(198, 49, 21);
    _land(47, 62, 71, _jade);
    for (int i = 0; i < 5; i++) {
      _cottage(i * 78 + 28, 79 + i % 2 * 7, .9, white: i.isEven);
    }
    _birds(103, 19);
    _land(77, 67, 97, ink);
    // Carved lintel and bells frame the houses below.
    for (final x in [23, 337]) {
      box(x - 8, 0, 16, 100, _timber);
      box(x - 4, 0, 4, 98, _tile);
      for (final y in [17, 23, 83, 89]) {
        box(x - 11, y, 22, 3, _brass);
      }
    }
    box(0, 0, 360, 7, _timber);
    box(0, 6, 360, 2, _brass);
    for (final x in [57, 303]) {
      at(x, 7, 1, () {
        line(0, 0, 0, 17, _timber, 2);
        dot(0, 17, 4, _brass);
        poly([-5, 18, 5, 18, 8, 32, 12, 36, -12, 36, -8, 32], _sayapatri);
        line(-10, 33, 10, 33, _tile, 2);
        dot(0, 38, 3, _brass);
      }, .16 * sway);
    }
    for (int j = 0; j < 3; j++) {
      _diya(151 + j * 29, 89, .53);
    }
    box(0, 96, 360, 4, _timber);
  }

  void _butter() {
    wash(0x522445);
    for (int i = 0; i < 17; i++) {
      final x = i * 23;
      _flame(x, 54, .66);
      box(x - 9, 54, 18, 19, _brass);
    }
    _land(63, 26, 83, _timber);
    for (int i = -2; i <= 2; i++) {
      at(180 + i * 78, 52 + i.abs() * 10, 1 - i.abs() * .19, () {
        box(-3, 10, 6, 30, _sayapatri);
        poly([-22, 42, -15, 36, 15, 36, 22, 42], _brass);
        poly([-34, 0, 34, 0, 16, 22, -16, 22], _brass);
        oval(0, 0, 34, 5, 0xffdd80);
        oval(0, 0, 30, 3.5, _timber);
        for (int j = -3; j <= 3; j++) {
          dot(j * 6, 9, 2, _sayapatri);
        }
        _flame(0, -1, 1.8);
      });
    }
    box(0, 94, 360, 7, ink);
  }

  void _gompa() {
    wash(dark ? _indigo : 0xf5c2ac);
    _peak(70, 16, 1.12, 0x8978a5);
    _peak(159, 5, 1.04, 0x507894);
    _land(70, 100, 17, _indigo);
    for (final (x, y, w) in [
      (208, 44, 76),
      (262, 28, 66),
      (290, 52, 60),
      (167, 63, 58),
      (241, 68, 57),
    ]) {
      box(x, y, w, 31, paper);
      box(x - 2, y - 6, w + 4, 12, _sindur);
      box(x - 2, y - 7, w + 4, 3, _timber);
      for (int i = x + 6; i < x + w - 5; i += 10) {
        box(i, y + 10, 5, 9, _timber);
      }
    }
    box(280, 11, 30, 10, _tile);
    poly([271, 12, 288, 6, 302, 6, 319, 12], _sayapatri);
    _land(74, 117, 82, ink);
    _birds(92, 18);
  }

  void _pashupati() {
    wash(dark ? 0x573664 : 0x776699);
    dot(218, 29, 22, paper);
    dot(226, 23, 19, mix(sky, 0x776699, .22));
    _land(54, 27, 55, _indigo);
    _pagoda(103, 72, 1, levels: 2, roof: _timber, wall: _brass);
    for (int i = 0; i < 5; i++) {
      final x = 240 + i * 30;
      box(x, 53, 26, 27, _timber);
      poly([x - 3, 53, x + 13, 34, x + 29, 53], _timber);
      box(x + 10, 58, 6, 12, _brass);
      dot(x + 13, 36, 2, _sayapatri);
    }
    _water(73, _indigo, x: 218);
    for (int i = 0; i < 4; i++) {
      box(0, 66 + i * 8, 169 + i * 8, 8, i.isEven ? _tile : _timber);
    }
    for (int i = 0; i < 7; i++) {
      _flame(13 + i * 25, 66, .47);
    }
    _land(95, 103, 92, ink);
  }

  void _trident() {
    wash(0x674567);
    _brassSun(246, 50, 34);
    at(245, 47, 1, () {
      line(0, 0, 0, 64, _timber, 5);
      line(0, -27, 0, 0, _timber, 4);
      poly([0, -43, -6, -24, 0, -27, 6, -24], _timber);
      stroke(
        Path()
          ..moveTo(-20, -21)
          ..quadraticBezierTo(-18, 14, 0, 8)
          ..quadraticBezierTo(18, 14, 20, -21),
        _timber,
        4,
      );
      for (int i in [-1, 1]) {
        poly([i * 23, -34, i * 15, -18, i * 25, -19], _timber);
      }
    });
    at(147, 59, 1, () {
      poly([-35, -27, 35, 27, 35, -27, -35, 27], _tile);
      for (int i in [-1, 1]) {
        oval(i * 35, 0, 6, 29, _sayapatri);
        oval(i * 35, 0, 4, 25, paper);
      }
      for (int j = -2; j <= 2; j++) {
        line(-32, 10 * j, 32, -10 * j, _sayapatri, 1.4);
      }
      box(-5, -9, 10, 18, _sindur);
      for (int i in [-1, 1]) {
        line(0, 0, 22 * i, -28 + sway * 8, _timber, 1.5);
        dot(22 * i, -28 + sway * 8, 4, _sindur);
      }
    }, -.29 + .13 * sway);
    for (int i = 0; i < 18; i++) {
      _petal(i * 22, 99, 19 + 13 * math.cos(i), i % 2 - .4, _jade);
    }
    _land(77, 108, 104, ink);
  }

  void _boudha() {
    wash(dark ? _indigo : 0xffb08c);
    _brassSun(92, 51, 25);
    _facades(17, 63, night: dark);
    oval(189, 97, 81, 52, 0xffe4c0);
    oval(180, 95, 74, 49, paper);
    box(160, 29, 58, 25, _brass);
    box(160, 29, 39, 25, paper);
    for (final x in [170.0, 189.0, 209.0]) {
      stroke(
        Path()
          ..moveTo(x - 7, 41)
          ..quadraticBezierTo(x, 36, x + 7, 41)
          ..quadraticBezierTo(x, 46, x - 7, 41),
        _indigo,
        1.2,
      );
      dot(x, 41, 2.5, _indigo);
      dot(x, 40, 1, paper);
      stroke(
        Path()
          ..moveTo(x - 7, 37)
          ..quadraticBezierTo(x - 1, 32, x + 7, 37),
        _indigo,
        1,
      );
    }
    dot(179, 36, 1.8, _sindur);
    stroke(
      Path()
        ..moveTo(177, 46)
        ..quadraticBezierTo(185, 44, 178, 51),
      _sindur,
      1.5,
    );
    poly([157, 29, 189, 1, 221, 29], _brass);
    for (int j = 1; j < 7; j++) {
      line(189 - j * 4, 4 + j * 4, 189 + j * 4, 4 + j * 4, _sayapatri, 2);
    }
    _birds(251, 21);
    box(77, 86, 220, 10, _tile);
    box(0, 94, 360, 7, ink);
  }

  void _lumbini() {
    wash(dark ? 0x59627c : 0xffd5ae);
    for (int i = 0; i < 33; i++) {
      dot(i * 12, 55, 9 + math.cos(i) * 4, 0x409072);
    }
    box(85, 36, 163, 31, paper);
    box(124, 28, 94, 17, paper);
    box(181, 18, 37, 17, paper);
    box(189, 12, 21, 12, paper);
    line(198, 9, 198, 2, _brass, 2);
    for (int i = 0; i < 9; i++) {
      box(98 + i * 17, 49, 6, 17, _timber);
    }
    box(76, 63, 188, 6, _tile);
    _water(69, 0x238678, x: 171);
    for (final i in [0, 1]) {
      c.save();
      if (i == 1) {
        c.translate(360, 4);
        c.scale(-1, 1);
      }
      stroke(
        Path()
          ..moveTo(27, 78)
          ..quadraticBezierTo(35, 30, 85, 18),
        _timber,
        10,
      );
      stroke(
        Path()
          ..moveTo(36, 58)
          ..lineTo(6, 29),
        _timber,
        6,
      );
      for (final (x, y, r) in [
        (6, 25, 22),
        (29, 32, 12),
        (48, 21, 16),
        (66, 15, 12),
        (79, 17, 11),
        (89, 23, 9),
      ]) {
        oval(x, y, r * 1.25, r, i == 0 ? _jade : 0x226256);
        oval(x - 3, y - 4, r * .93, r * .68, dark ? 0x418071 : 0x64a45c);
        for (int m = 0; m < 3; m++) {
          _petal(
            x + m * 4 - 6,
            y + r * .46,
            r * .73,
            .8 * m - 1 + sway * .3,
            0x295f45,
          );
        }
      }
      c.restore();
    }
    for (int i = 0; i < 5; i++) {
      final x = i * 73 + 20.0, y = 87 + 4 * math.sin(i + t * 6.28);
      oval(x, y, 19, 4, 0x174740);
      for (int j = -2; j <= 2; j++) {
        _petal(x, y, 14, j * .55, j.isEven ? 0xf77485 : paper);
      }
    }
    _land(95, 99, 102, ink);
  }

  void _square() {
    wash(dark ? 0x7e5a66 : 0xffb579);
    _brassSun(139, 33 - 4 * rise, 23);
    _facades(8, 49, night: dark);
    _pagoda(55, 95, .82);
    _pagoda(285, 98, 1.03);
    _pagoda(215, 95, .77, levels: 2);
    // Let the sun clear the eaves as the new year begins.
    _birds(181, 19);
    _land(88, 103, 77, ink);
  }

  void _trail() {
    wash(dark ? 0x53628c : 0xffdab3);
    _brassSun(76, 24 - 3 * rise, 15);
    _peak(224, 4, 1.08, 0x718bad);
    _peak(143, 17, .82, 0x91a7b8);
    _peak(309, 25, .92, 0x577795);
    _land(41, 92, 46, 0x57857e);
    _land(69, 32, 92, 0x416e60);
    _land(87, 66, 51, 0x91a360);
    for (final (x, y, k) in [
      (206, 70, .55),
      (244, 67, .66),
      (278, 73, .74),
      (120, 84, .83),
      (84, 88, 1.0),
    ]) {
      _cottage(x, y, k);
    }
    for (final x in [15, 34, 47, 157, 318, 341]) {
      final h = 23 + x % 19;
      poly([x - 9, 93, x, 93 - h, x + 9, 93], 0x214e46);
    }
    _birds(99, 14);
    _land(94, 82, 91, ink);
  }

  void _wheel(double x, double y, double r) {
    at(x, y, r / 36, () {
      dot(0, 0, 36, _timber);
      dot(0, 0, 33, _brass);
      dot(0, 0, 30, _tile);
      dot(0, 0, 25, _timber);
      for (int j = 0; j < 12; j++) {
        at(0, 0, 1, () {
          poly([-3, -27, 3, -27, 2, -5, -2, -5], _brass);
          dot(0, -30, 1.4, paper);
        }, j * math.pi / 6);
      }
      dot(0, 0, 11, _sindur);
      dot(0, 0, 7, _sayapatri);
      dot(0, 0, 4, _timber);
    }, rise * .54);
  }

  void _chariot() {
    wash(dark ? _indigo : 0xffbc7a);
    _facades(67, 28, night: dark);
    _land(79, 83, 76, ink);
    _festoon(-25, 139, 21);
    _festoon(229, 394, 25);
    at(172 + rise * 8, 73, 1, () {
      for (final s in [-1, 1]) {
        line(37 * s, 2, 170 * s, 17, _sayapatri, 2);
        line(37 * s, 5, 200 * s, 26, _brass, 2);
      }
      _pagoda(0, 0, .86, roof: _timber, wall: _sindur);
      box(-47, -3, 94, 8, _sindur);
      box(-45, -7, 90, 4, _sayapatri);
      for (final x in [-26.0, 26.0]) {
        _wheel(x, 10, 15);
        _garland(x, -15, 5);
      }
    });
    for (final x in [16, 46, 76, 284, 314, 344]) {
      _diya(x, 91, .56);
    }
    box(0, 97, 360, 5, ink);
  }

  void _lakhe() {
    wash(dark ? 0x681634 : 0xff9757);
    _land(76, 34, 107, _sindur);
    _land(90, 70, 73, ink);
    for (int j = 0; j < 2; j++) {
      c.save();
      if (j == 1) {
        c.translate(360, 0);
        c.scale(-1, 1);
      }
      for (int i = 0; i < 5; i++) {
        stroke(
          Path()
            ..moveTo(0, 11 + i * 11)
            ..quadraticBezierTo(56, 56 + i * 6, 128, 36 + i * 10),
          i.isEven ? _sayapatri : _timber,
          5,
        );
      }
      c.restore();
    }
    at(180, 54, 1, () {
      for (int i = 0; i < 44; i++) {
        _petal(
          0,
          0,
          58 + 8 * math.sin(i * 5) + 4 * sway,
          i * .143,
          i % 3 == 0 ? 0x792539 : _timber,
        );
      }
      oval(0, -1, 41, 42, _sindur);
      for (final side in [-1, 1]) {
        c.save();
        c.scale(side.toDouble(), 1);
        stroke(
          Path()
            ..moveTo(3, -9)
            ..quadraticBezierTo(18, -24, 33, -19),
          _timber,
          6,
        );
        oval(18, -4, 13, 11, _timber);
        oval(18, -4, 10, 9, paper);
        dot(16, -4, 6, _timber);
        dot(14, -6, 2, paper);
        _garland(40, 5, 7);
        poly([21, 27, 28, 28, 31, 9], paper);
        c.restore();
      }
      dot(0, -29, 8, _timber);
      dot(0, -29, 5, _sayapatri);
      dot(0, -29, 2, _sindur);
      oval(0, 22, 21, 11, _timber);
      for (int i = -3; i <= 3; i++) {
        box(i * 5 - 2, 15, 4, 5, paper, 1);
      }
      oval(0, 27, 8, 5, _sindur);
      oval(0, 7, 9, 5, _tile);
      line(-4, 6, 4, 6, _sayapatri, 2);
    }, sway * .12);
    box(0, 98, 360, 3, ink);
  }

  void _lingo() {
    wash(dark ? 0x595879 : 0xffd08c);
    _facades(5, 52, night: dark);
    _pagoda(63, 95, .76, levels: 4);
    _pagoda(317, 95, .64);
    _land(80, 102, 65, ink);
    at(198, 86, 1, () {
      for (final x in [-128, -89, 65, 119]) {
        line(x, -1, 0, -70, dark ? 0xffce85 : _timber, 1.15);
      }
      line(0, 10, 0, -82, _timber, 5);
      line(-1, 9, -1, -81, _brass, 1.4);
      line(-8, -77, 7, -77, _brass, 3);
      for (int j = 0; j < 5; j++) {
        _garland(0, -74 + 6 * j, 3.8, j.isEven ? _sayapatri : _sindur);
      }
    }, -.17 + sway * .13);
    for (final x in [22.0, 329.0]) {
      _wheel(x, 84, 19);
    }
    for (int i = 0; i < 6; i++) {
      box(110 + i * 8, 91 - i * 3, 153 - i * 16, 3, i.isEven ? _tile : _brass);
    }
    box(0, 94, 360, 7, ink);
  }

  void _axle() {
    wash(dark ? 0x853847 : 0xfbaf62);
    at(-4, 14, 1.1, () {
      _textile(0x9b2635, 2);
    }, -.04);
    box(0, 46, 360, 25, _timber);
    for (int i = 0; i < 7; i++) {
      _garland(4 + 60 * i, 55, 9);
    }
    _land(85, 56, 109, ink);
    for (final p in [23, 35, 64, 75]) {
      stroke(
        Path()
          ..moveTo(0, p + 17)
          ..quadraticBezierTo(120, p - 11, 360, p + 7),
        _sayapatri,
        3.5,
      );
    }
    _wheel(234, 57, 54);
    _wheel(89, 68, 32);
    box(0, 98, 360, 4, ink);
  }
}
