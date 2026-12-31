import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

class ReceiptPrinter extends StatefulWidget {
  const ReceiptPrinter({
    super.key,
    required this.recorded,
    required this.active,
    required this.child,
    this.idleDays = 0,
    this.housing,
  });
  final Color? housing;
  final int idleDays;
  final ValueListenable<int> recorded;
  final bool active;
  final Widget child;
  @override
  State<ReceiptPrinter> createState() => _ReceiptPrinterState();
}

class _ReceiptPrinterState extends State<ReceiptPrinter>
    with SingleTickerProviderStateMixin {
  late final _feed = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1120),
    value: 1,
  );

  @override
  void initState() {
    super.initState();
    widget.recorded.addListener(_print);
  }

  // Start on the write itself, never on a tab, month or route transition.
  // Scrolling a recycled printer back into view must not replay a save.
  void _print() {
    if (!widget.active || _reducedMotion) return;
    _feed.forward(from: 0);
  }

  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_reducedMotion && _feed.isAnimating) _feed.value = 1;
  }

  @override
  void didUpdateWidget(ReceiptPrinter old) {
    super.didUpdateWidget(old);
    if (old.recorded != widget.recorded) {
      old.recorded.removeListener(_print);
      widget.recorded.addListener(_print);
    }
    if (!widget.active || old.recorded != widget.recorded) _feed.value = 1;
  }

  @override
  void dispose() {
    widget.recorded.removeListener(_print);
    _feed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wear = widget.idleDays < 7
        ? 0.0
        : (.36 + (widget.idleDays - 7) / 54).clamp(0.0, 1.0);
    final metal = Color.lerp(
      widget.housing ?? scheme.primary,
      const Color(0xff985331),
      wear * .38,
    )!;
    final deep = Color.lerp(metal, Colors.black, .53)!;
    return RepaintBoundary(
      child: Stack(
        children: [
          Container(
            height: 59,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color.lerp(metal, Colors.white, .32)!, metal, deep],
                stops: const [0, .1, 1],
              ),
            ),
            child: Stack(
              children: [
                if (wear > 0)
                  Positioned.fill(child: CustomPaint(painter: _Patina(wear))),
                Positioned(
                  left: 23,
                  right: 62,
                  top: 7,
                  height: 16,
                  child: ExcludeSemantics(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'Property of TBRN',
                          textScaler: TextScaler.noScaling,
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .7,
                            height: 1,
                            // A shallow cut with a hairline of reflected light
                            // along its lower edge, in the casing material.
                            color: Color.lerp(metal, Colors.black, .53),
                            shadows: [
                              Shadow(
                                color: Colors.white.withValues(
                                  alpha: metal.computeLuminance() < .14
                                      ? .30
                                      : .48,
                                ),
                                offset: const Offset(0, .65),
                                blurRadius: .3,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 19,
                  child: AnimatedBuilder(
                    animation: _feed,
                    builder: (ctx, _) {
                      final t = _feed.value;
                      // Three short motor pulses followed by a steady ready light.
                      final running = t < 1;
                      final lit = running && t < .9 && (t % .30) < .19;
                      final ready = wear > .5
                          ? const Color(0xffffca72)
                          : const Color(0xffb7f4cc);
                      return Row(
                        children: [
                          for (final motor in [true, false])
                            Container(
                              key: ValueKey(
                                motor ? 'printer-motor' : 'printer-ready',
                              ),
                              width: 7,
                              height: 7,
                              margin: const EdgeInsets.only(left: 7),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: motor && !lit
                                    ? deep
                                    : running
                                    ? const Color(0xff64f397)
                                    : ready,
                                boxShadow: motor && lit
                                    ? const [
                                        BoxShadow(
                                          color: Color(0x8864f397),
                                          blurRadius: 5,
                                          offset: Offset(0, .5),
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                Positioned(
                  top: 27,
                  left: 10,
                  right: 10,
                  height: 14,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.lerp(deep, Colors.black, .58),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(19, 33, 19, 8),
            child: ClipRect(
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, -1),
                  end: Offset.zero,
                ).animate(_feed.drive(CurveTween(curve: const _FeedCurve()))),
                child: RepaintBoundary(
                  child: PhysicalShape(
                    color: Theme.of(context).colorScheme.surface,
                    clipBehavior: Clip.antiAlias,
                    elevation: 3,
                    shadowColor: const Color(0x66553719),
                    clipper: const _Tear(),
                    child: DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x492b2010), Color(0x002b2010)],
                          stops: [0, .12],
                        ),
                      ),
                      child: widget.child,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// A short motor start, eight feed strokes, and a slow final release.
class _FeedCurve extends Curve {
  const _FeedCurve();
  @override
  double transformInternal(double t) {
    final phase = ((t - .045) / .92).clamp(0.0, 1.0) * 8;
    final step = phase.floor();
    final f = phase - step;
    return (step + .74 * f + .26 * Curves.easeInOut.transform(f)) / 8;
  }
}

class _Patina extends CustomPainter {
  const _Patina(this.wear);
  final double wear;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint();
    // The lip and fasteners weather first, before the scattered pitting.
    for (final x in [9.0, size.width - 9]) {
      final center = Offset(x, 17);
      canvas.drawCircle(
        center,
        4 + wear * 2,
        Paint()
          ..color = const Color(0xff994421).withValues(alpha: .2 + wear * .54),
      );
      canvas.drawCircle(
        center,
        2,
        Paint()..color = const Color(0xffefac69).withValues(alpha: .55),
      );
    }
    canvas.drawLine(
      Offset(23, 23),
      Offset(23 + size.width * wear * .24, 23),
      Paint()
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xffcc713c).withValues(alpha: .36 + wear * .46),
    );
    for (int i = 0; i < 160 * wear; i++) {
      final k = i * 137;
      final x = i.isEven ? (k % 61).toDouble() : size.width - (k % 47);
      final y = 4.0 + (k % 54);
      if (x > 20 && x < 128 && y > 7 && y < 22) continue;
      canvas.drawCircle(
        Offset(x, y),
        .45 + (k % 11) * .18,
        p
          ..color =
              (i % 3 == 0 ? const Color(0xffffba76) : const Color(0xff532715))
                  .withValues(alpha: wear * .6),
      );
    }
  }

  @override
  bool shouldRepaint(_Patina old) => old.wear != wear;
}

class _Tear extends CustomClipper<Path> {
  const _Tear();

  // All rolls pass through the same cutter, including custom and Classic paper.
  @override
  Path getClip(Size size) {
    final teeth = (size.width / 13).round().clamp(1, 100);
    final pitch = size.width / teeth;
    final path = Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 7);
    for (int n = teeth; n > 0; n--) {
      path
        ..lineTo((n - .5) * pitch, size.height)
        ..lineTo((n - 1) * pitch, size.height - 7);
    }
    return path..close();
  }

  @override
  bool shouldReclip(_Tear old) => false;
}
