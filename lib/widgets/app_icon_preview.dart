import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_palettes.dart';

/// One launcher icon, as a squircle.
///
/// Shared by the one-time setup and Settings, so the preview cannot disagree
/// with the chip next to it. Two sizes: 64 (setup) and 40 (Settings), each with
/// its own corner. [selected] draws the primary outer ring and the check; the
/// caller supplies the tap target and the semantics label.
///
/// The image is the real PNG the Android alias points at
/// (`assets/icons/<palette>_colour.png` / `_mono.png`), never a redraw, so mono
/// is the actual cut-out artwork rather than a greyed copy.
class AppIconPreview extends StatelessWidget {
  const AppIconPreview({
    super.key,
    required this.palette,
    required this.mono,
    this.size = 64,
    this.selected = false,
    this.reserveRing = false,
  });

  final AppPalette palette;
  final bool mono;

  /// The artwork's edge in logical pixels: 64 in setup, 40 in Settings.
  final double size;

  /// Whether the primary ring and the 20dp check are drawn.
  final bool selected;

  /// Reserves the selected ring's footprint whether or not it is drawn.
  ///
  /// Off by default, so the 40dp Settings thumbnail and the shared current-icon
  /// row keep their exact size. The fixed picker turns it on so a selected chip
  /// and an unselected one are the same size and their labels share a baseline:
  /// without it, only the selected cell grew by 14dp and the whole row of names
  /// stepped.
  final bool reserveRing;

  /// The corner the design states: 18 at 64, 12 at 40.
  static double radiusFor(double size) => size >= 64 ? 18 : 12;

  /// The ring's inset: a 2dp primary line with 3dp of separation.
  static const double _ringWidth = 2;
  static const double _separation = 3;

  /// The unselected edge's alpha over the palette ground.
  ///
  /// `outlineSoft` is a 1.38:1 line on Solitude — invisible. A neutral half-way
  /// between the ink and the ground clears 3:1 on every palette's dark ground
  /// without adding a palette field.
  static const double _edgeAlpha = 0.5;

  /// The 1dp edge drawn around an unselected chip.
  static Color edgeColorFor(AppPalette palette) {
    assert(
      palette.hasLauncherIcon,
      '${palette.name} has no launcher artwork; do not build an icon edge',
    );
    final spec = AppPalettes.darkFor(palette);
    return Color.alphaBlend(
      spec.onSurface.withValues(alpha: _edgeAlpha),
      spec.background,
    );
  }

  String get assetPath {
    assert(
      palette.hasLauncherIcon,
      '${palette.name} has no launcher artwork; do not form its asset path',
    );
    return 'assets/icons/${palette.name}_${mono ? 'mono' : 'colour'}.png';
  }

  @override
  Widget build(BuildContext context) {
    assert(
      palette.hasLauncherIcon,
      'AppIconPreview cannot draw ${palette.name}: it has no launcher artwork',
    );
    final scheme = Theme.of(context).colorScheme;
    final spec = AppPalettes.darkFor(palette);
    final radius = radiusFor(size);
    final ringInset = _ringWidth + _separation;
    final ringReserved = selected || reserveRing;

    final artwork = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.asset(
              assetPath,
              fit: BoxFit.cover,
              // A missing or undecodable asset is a preview, not a crash: the
              // palette's own ground and a neutral mark still say "an icon".
              errorBuilder: (context, error, stackTrace) => ColoredBox(
                color: spec.background,
                child: Icon(
                  Icons.backpack_rounded,
                  size: size * 0.5,
                  color: spec.onSurface,
                ),
              ),
            ),
            if (!selected)
              DecoratedBox(
                key: const ValueKey('app-icon-edge'),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  border: Border.all(color: edgeColorFor(palette)),
                ),
              ),
          ],
        ),
      ),
    );

    final animated = (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
        ? Duration.zero
        : const Duration(milliseconds: 120);

    final body = AnimatedContainer(
      duration: animated,
      padding: EdgeInsets.all(ringReserved ? ringInset : 0),
      decoration: BoxDecoration(
        color: Colors.transparent,
        border: selected
            ? Border.all(color: scheme.primary, width: _ringWidth)
            : null,
        borderRadius: BorderRadius.circular(radius + ringInset),
      ),
      child: artwork,
    );

    final footprint = ringReserved ? size + (ringInset + _ringWidth) * 2 : size;

    return ExcludeSemantics(
      child: SizedBox(
        width: footprint,
        height: footprint,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            body,
            if (selected)
              Positioned(
                right: 0,
                top: 0,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.check, size: 13, color: scheme.onPrimary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
