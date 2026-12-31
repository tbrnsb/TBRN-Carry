import 'dart:ui' show ColorFilter;

import 'package:flutter/material.dart'
    show Brightness, Color, ColorFiltered, Widget;

/// The one dark-theme treatment for the map's tiles.
///
/// OSM ships a single bright tile set. On Solitude's cold ink page a sheet of
/// cream road map reads as a light-mode hole punched through the screen. This
/// keeps the same tile server (no third-party dark tiles, no second dependency)
/// and maps brightness into the theme in three steps:
///
/// 1. **Greyscale**: every pixel collapses onto its luminance. This is what
///    removes the tint — the earlier filter mixed channels across the rows, so
///    the blue of a lake landed in the red channel and water came out maroon.
/// 2. **Invert**: paper becomes ink, and the dark place labels become the
///    lightest thing on the tile, which is what keeps a map legible in the
///    dark.
/// 3. **Dim**: a 0.93 scale plus a small cool-grey floor, chosen so the common
///    OSM land (#F2EFE9) lands on #1A1E21 and a place label (#333333) lands on
///    #C9CDD0, close to secondary text.
///
/// The rows hold the SAME luminance weights, so a neutral source grey comes out
/// neutral (within the three-channel floor): no hue is introduced anywhere.
/// The floor differs by channel only enough to keep the Solitude page's slight
/// cool cast, never to tint a region.
///
/// ONE LIMIT IS INHERENT TO A LINEAR INVERSION, and is accepted rather than
/// faked: water (lighter than land in OSM) cannot come out darker than land,
/// and the white road fill cannot come out lighter than land, while the dark
/// labels also have to become light. Only a per-feature recolour could do all
/// three, and that would mean inventing a hue this treatment refuses to add.
/// In practice the road casing and the labels still read against the land, so
/// the tile stays usable; water reads as a lighter shape, which is the price of
/// one honest matrix.
abstract final class MapTileTone {
  /// The dim scale. 0.93 is what puts land at #1A1E21 and a label at #C9CDD0.
  static const double dim = 0.93;

  /// The three luminance weights, applied identically to every output channel.
  static const double lumaRed = 0.299;
  static const double lumaGreen = 0.587;
  static const double lumaBlue = 0.114;

  /// The greyscale + invert + dim matrix for dark themes.
  ///
  /// Row-major RGBA; the translation column is in 0–255 space. Each channel
  /// coefficient is `-dim` times its luminance weight (0.27807 / 0.54591 /
  /// 0.10602), and the three translations are 255 * dim + a per-channel floor
  /// picked so OSM land (#F2EFE9) becomes #1A1E21.
  static const List<double> darkMatrix = <double>[
    -0.27807, -0.54591, -0.10602, 0, 248.25, //
    -0.27807, -0.54591, -0.10602, 0, 252.25, //
    -0.27807, -0.54591, -0.10602, 0, 255.25, //
    0, 0, 0, 1, 0, //
  ];

  /// The filter applied to each tile in dark themes.
  static const ColorFilter darkFilter = ColorFilter.matrix(darkMatrix);

  /// The filter for [brightness]: the neutral treatment in dark themes, none in
  /// light ones (the light page wants the real map).
  static ColorFilter? forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? darkFilter : null;

  /// Wraps ONE tile in the dark treatment, or null in light themes.
  ///
  /// flutter_map paints each tile as a `RawImage`, and a `ColorFiltered`
  /// wrapped around the whole tile layer made every tile invisible on
  /// web/CanvasKit. The filter is therefore applied per tile through
  /// `TileLayer.tileBuilder`; a null return means "leave the tile as it is".
  static Widget Function(Widget tile)? tileWrapperFor(Brightness brightness) {
    final filter = forBrightness(brightness);
    if (filter == null) return null;
    return (tile) => ColorFiltered(colorFilter: filter, child: tile);
  }

  /// Applies [darkMatrix] to one 8-bit sRGB triple, clamped like the GPU does.
  ///
  /// Lives here so the tone can be asserted as a value in tests instead of
  /// being eyeballed in a screenshot.
  static Color apply(int red, int green, int blue, {int alpha = 255}) {
    int channel(int row) {
      final value =
          darkMatrix[row * 5] * red +
          darkMatrix[row * 5 + 1] * green +
          darkMatrix[row * 5 + 2] * blue +
          darkMatrix[row * 5 + 4];
      return value.round().clamp(0, 255);
    }

    return Color.fromARGB(alpha, channel(0), channel(1), channel(2));
  }
}
