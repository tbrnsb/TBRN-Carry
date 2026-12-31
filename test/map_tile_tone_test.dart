import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/screens/map/map_tile_tone.dart';

/// The dark map tile tone, asserted as a value rather than eyeballed.
///
/// The tile is a photograph, but the filter over it is arithmetic: land,
/// water, a place label and a road have known OSM colours, so the matrix can be
/// asked what it does to each. That is the only way to prove the treatment is
/// neutral greyscale and not a tint.
void main() {
  // OSM Standard's own colours.
  const land = (242, 239, 233); // #F2EFE9
  const water = (170, 211, 223); // #AAD3DF
  const label = (51, 51, 51); // #333333
  const road = (255, 255, 255); // residential fill

  int channel(Color colour, String name) => switch (name) {
    'r' => (colour.toARGB32() >> 16) & 0xFF,
    'g' => (colour.toARGB32() >> 8) & 0xFF,
    _ => colour.toARGB32() & 0xFF,
  };

  test('land becomes the page ink #1A1E21', () {
    final out = MapTileTone.apply(land.$1, land.$2, land.$3);
    expect(channel(out, 'r'), closeTo(0x1A, 1));
    expect(channel(out, 'g'), closeTo(0x1E, 1));
    expect(channel(out, 'b'), closeTo(0x21, 1));
  });

  test('a place label becomes light grey, near #C9CDD0', () {
    final out = MapTileTone.apply(label.$1, label.$2, label.$3);
    expect(channel(out, 'r'), closeTo(0xC9, 2));
    expect(channel(out, 'g'), closeTo(0xCD, 2));
    expect(channel(out, 'b'), closeTo(0xD0, 2));
  });

  test('the treatment is neutral: no purple or maroon anywhere', () {
    // The old filter mixed channels between rows, so water's blue landed in
    // red and a lake came out maroon (#372925). Every sample must stay grey to
    // within the cool floor's three-channel offset.
    for (final sample in [land, water, label, road, (200, 200, 200)]) {
      final out = MapTileTone.apply(sample.$1, sample.$2, sample.$3);
      final r = channel(out, 'r');
      final g = channel(out, 'g');
      final b = channel(out, 'b');
      expect(
        (r - b).abs(),
        lessThanOrEqualTo(8),
        reason: 'a $sample tile must not gain a hue',
      );
      expect(g, inInclusiveRange(r, b));
    }
  });

  test('the three rows hold one set of luminance weights', () {
    // Equal weights are what makes the result greyscale. A different weight per
    // channel is how a tint gets in.
    for (var row = 1; row < 3; row++) {
      for (var column = 0; column < 3; column++) {
        expect(
          MapTileTone.darkMatrix[row * 5 + column],
          MapTileTone.darkMatrix[column],
          reason: 'row $row must weigh luminance like row 0',
        );
      }
    }
  });

  test('light themes get no filter at all', () {
    expect(MapTileTone.forBrightness(Brightness.light), isNull);
    expect(MapTileTone.forBrightness(Brightness.dark), MapTileTone.darkFilter);
  });

  test('the dark tile wrapper filters ONE tile, not the whole layer', () {
    // A ColorFiltered around the layer makes every tile a RawImage that the
    // web/CanvasKit backend does not paint; the filter must wrap each tile.
    final wrap = MapTileTone.tileWrapperFor(Brightness.dark);
    expect(wrap, isNotNull);
    const tile = SizedBox.shrink();
    final filtered = wrap!(tile);
    expect(filtered, isA<ColorFiltered>());
    expect((filtered as ColorFiltered).colorFilter, MapTileTone.darkFilter);
    expect(filtered.child, same(tile));
  });

  test('light tiles are passed through untouched', () {
    // Null means flutter_map keeps its own tile widget: identity, no wrapper.
    expect(MapTileTone.tileWrapperFor(Brightness.light), isNull);
  });
}
