import 'package:flutter/widgets.dart';

/// Applies the owner's app-wide display scale to an entire subtree.
///
/// WHY A MEDIAQUERY AND A FITTEDBOX INSTEAD OF A TEXT SCALE. The setting is a
/// DPI-style zoom: every logical pixel — padding, controls, glyphs, route
/// transitions — should grow or shrink together. `textScaler` cannot do that
/// (it moves type only, so a row's label and its fixed 56dp height stop
/// agreeing), and wrapping the tree in `Transform.scale` would scale painting
/// but leave the layout at the old size, which reintroduces the same disagreement
/// one layer lower.
///
/// So the subtree is told the screen is `1 / scale` of its real size and is
/// laid out at that size, then a [FittedBox] blows the result back up to the
/// real screen. Layout and paint agree, hit testing goes through the same paint
/// transform, and a dialog, sheet or overlay opened anywhere inside inherits
/// the same [MediaQuery] because it is inserted above the Navigator.
///
/// TEXT SCALE IS DELIBERATELY UNTOUCHED. `textScaler` is copied through from the
/// system, so this scales geometry and leaves the user's font-size preference
/// intact — changing both would double-scale every glyph.
class DisplayScale extends StatelessWidget {
  const DisplayScale({super.key, required this.scale, required this.child});

  /// The zoom. `1.0` means the plain subtree, with no extra layout widgets.
  final double scale;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    // The old path EXACTLY at 1.0: no MediaQuery, no FittedBox, no ClipRect.
    // Every golden and every widget test that has never touched the setting
    // therefore builds the same tree it did before this widget existed.
    if (scale == 1.0 || !scale.isFinite || scale <= 0) return child;

    final media = MediaQuery.of(context);
    // The size the subtree BELIEVES it has. FittedBox then paints that logical
    // surface at the real screen's size, which is the scale factor.
    final logicalSize = media.size / scale;

    return SizedBox(
      // Exactly the real screen, so a loose parent (a widget test that centres
      // this widget, for instance) still gets a scaled FittedBox rather than
      // one that shrink-wraps its logical child. Under the app's tight root the
      // constraints win and this is the same size.
      width: media.size.width,
      height: media.size.height,
      child: ClipRect(
        child: FittedBox(
          fit: BoxFit.fill,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: logicalSize.width,
            height: logicalSize.height,
            child: MediaQuery(
              data: media.copyWith(
                size: logicalSize,
                padding: media.padding / scale,
                viewPadding: media.viewPadding / scale,
                viewInsets: media.viewInsets / scale,
              ),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
