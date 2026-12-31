import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// The money surface: the pale slip with a perforated bottom edge.
///
/// The ONE light surface in the dark app — where money gets totaled. The
/// perforation is a `CustomClipper` scallop along the bottom edge, cached per
/// width so a narrower slip does not rebuild its path. No shadow anywhere: the
/// slip reads by contrast, not by elevation.
///
/// BOTH the corner radius and the cut live in the CLIPPER, not only in the
/// decoration. The clip is what paints the shape, so rounding the `Ink`'s
/// decoration while clipping to a square path is invisible — the clip wins
/// and the slip renders as a hard rectangle.
///
/// The child paints on [AppTokens.slip]; text the child asks for must resolve
/// to [AppTokens.slipInk] (e.g. `AmountText(tone: onSlip)` or a
/// `DefaultTextStyle` merge).
class ReceiptSlip extends StatefulWidget {
  const ReceiptSlip({super.key, required this.child, this.padding});

  final Widget child;

  /// Defaults to a slip's own roominess: 20dp all round. Every row inside is
  /// flushed to that same left edge (an on-slip [LeaderRow] adds no padding of
  /// its own), so the balance and the leaders start on one line.
  final EdgeInsetsGeometry? padding;

  /// The slip's content padding, stated once for callers and tests.
  static const double contentPadding = 20;

  @override
  State<ReceiptSlip> createState() => _ReceiptSlipState();
}

class _ReceiptSlipState extends State<ReceiptSlip> {
  /// The clipper is cached, not rebuilt.
  ///
  /// `ClipPath` asks its clipper for the path whenever the clipper INSTANCE
  /// changes (`RenderCustomClip` nulls its cached path on assignment), so a
  /// fresh `PerforationClipper` per build re-clips and re-walks the scallop
  /// loop on every animation frame and text-scale change. Holding one instance
  /// and replacing it only when pitch or radius actually changes keeps the
  /// framework's path cache warm. `shouldReclip` is still the fallback for a
  /// caller that builds one by hand.
  PerforationClipper? _clipper;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final tokens = AppTokens.of(context);
    final current = _clipper;
    if (current == null ||
        current.pitch != tokens.perforationPitch ||
        current.radius != tokens.slipRadius) {
      _clipper = PerforationClipper(
        pitch: tokens.perforationPitch,
        radius: tokens.slipRadius,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return ClipPath(
      clipper: _clipper!,
      // A MATERIAL INSIDE THE CLIP. `Ink` paints its decoration as an ink
      // FEATURE on the nearest Material, not as a child render object — so an
      // Ink directly under a ClipPath, with the page's Material above it,
      // paints its fill in the page's layer and the clip never touches it.
      // That is why the slip rendered as a plain rounded rectangle while the
      // clipper's path was correctly scalloped. This transparent Material is
      // inside the clip, so the paper is painted (and cut) with it.
      child: Material(
        type: MaterialType.transparency,
        child: Ink(
          decoration: BoxDecoration(
            color: tokens.slip,
            borderRadius: BorderRadius.circular(tokens.slipRadius),
            border: tokens.isDot
                ? Border.all(
                    color: tokens.cardBorder,
                    width: tokens.outlineWidth,
                  )
                : null,
          ),
          child: Padding(
            padding:
                widget.padding ??
                const EdgeInsets.all(ReceiptSlip.contentPadding),
            // The slip is a different surface, so its DEFAULT ink is the
            // slip's own: anything that does not state a colour (a caption, a
            // future child) reads on bone paper instead of inheriting the
            // page's light text. Widgets that must resolve ink explicitly use
            // `onSlip`.
            child: DefaultTextStyle.merge(
              style: TextStyle(color: tokens.slipInk),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The scallop: half-circles bitten out of the bottom edge, [pitch] apart,
/// with the two top corners rounded by [radius].
///
/// The path is built to the width the clipper is handed (cached by the
/// framework against the clipper instance — a new clipper per build would
/// defeat that, so the pitch and radius are the only state and the size comes
/// in).
class PerforationClipper extends CustomClipper<Path> {
  const PerforationClipper({required this.pitch, this.radius = AppRadii.slip});

  final double pitch;

  /// The top corners' rounding. Defaults to the slip's radius.
  final double radius;

  @override
  Path getClip(Size size) {
    final path = Path()
      // The top edge, rounded: the clip decides the visible corner, so this
      // has to be in the path rather than only in the decoration.
      ..moveTo(0, radius)
      ..arcToPoint(
        Offset(radius, 0),
        radius: Radius.circular(radius),
        clockwise: true,
      )
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(
        Offset(size.width, radius),
        radius: Radius.circular(radius),
        clockwise: true,
      )
      ..lineTo(size.width, size.height);

    // Scallops RIGHT to LEFT along the bottom: a half-circle of radius
    // pitch/2 bites UP into the paper at every pitch, so the edge reads as a
    // torn ticket stub.
    //
    // The sweep flag is NOT a style choice: this path runs clockwise around
    // the paper (top-left, across, down the right edge), and in that
    // orientation `clockwise: false` is what puts each arc ABOVE the bottom
    // edge. The previous path ran counter-clockwise with the same flag, which
    // put the bumps BELOW a straight edge — a plain rectangle with a fringe,
    // which is exactly how the slip rendered.
    final bite = pitch / 2;
    var x = size.width;
    while (x - pitch >= 0) {
      path.arcToPoint(
        Offset(x - pitch, size.height),
        radius: Radius.circular(bite),
        clockwise: false,
      );
      x -= pitch;
    }

    // The leftover at the left end, if the width is not a whole number of
    // pitches: a straight run so the path still closes on the origin.
    path
      ..lineTo(0, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(PerforationClipper oldClipper) =>
      oldClipper.pitch != pitch || oldClipper.radius != radius;
}
