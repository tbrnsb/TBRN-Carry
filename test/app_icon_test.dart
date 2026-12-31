import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';

/// The launcher icon follows the in-app palette.
///
/// The backpack geometry lives in `tool/icon/*.svg` and is rasterised into
/// `android/app/src/main/res/mipmap-*/`. Four palettes, each with a COLOUR and
/// a MONO icon; Solitude is the manifest default. The SVGs are in the repo so
/// the icon can be regenerated rather than redrawn blind. Regenerate everything
/// with:
///
///   tool/icon/generate_icons.sh
///
/// (legacy 48/72/96/144/192 and foreground 108/162/216/324/432 for each of the
/// four palettes, colour and mono).

const _manifestPath = 'android/app/src/main/AndroidManifest.xml';
const _res = 'android/app/src/main/res';
const _assetIcons = 'assets/icons';

/// The exact colours each COLOUR icon is allowed to use: ground, roll/handle,
/// body, tabs, straps and pocket.
const _palettes = <String, Set<String>>{
  'solitude': {
    '#151921',
    '#A9BED7',
    '#44648A',
    '#243549',
    '#1E2D40',
    '#E7E6EC',
  },
  'catppuccin': {
    '#201E2D',
    '#BAC3FC',
    '#A9ADE6',
    '#6D8FC3',
    '#303249',
    '#995A76',
  },
  'gruvbox': {'#272727', '#FDEECE', '#F4DDA8', '#C8B48A', '#44413C', '#FC7E19'},
  'dot': {'#000000', '#D7D9D8', '#F7F7F7', '#979897', '#D31C28'},
  'nord': {'#2E3440', '#ECEFF4', '#D8DEE9', '#B9C4D3', '#434C5E', '#5E81AC'},
  'tokyonight': {
    '#1A1B26',
    '#D7DDF9',
    '#C0CAF5',
    '#A9B1D6',
    '#414868',
    '#3D59A1',
  },
  'everforest': {
    '#2D353B',
    '#E5DCC3',
    '#D3C6AA',
    '#B8AE93',
    '#475258',
    '#C05153',
  },
  'rosepine': {
    '#191724',
    '#EEECF9',
    '#E0DEF4',
    '#C4BEDC',
    '#403D52',
    '#EB6F92',
  },
};

/// Mono icons are exactly ground + one silhouette flat tone.
const _monoPalettes = <String, Set<String>>{
  'solitude': {'#1B1F29', '#7894AD'},
  'catppuccin': {'#21212E', '#B3BAF8'},
  'gruvbox': {'#292A2C', '#EAD9B1'},
  'dot': {'#0A0A0C', '#FDFDFD'},
  'nord': {'#2E3440', '#ECEFF4'},
  'tokyonight': {'#1A1B26', '#C0CAF5'},
  'everforest': {'#2D353B', '#D3C6AA'},
  'rosepine': {'#191724', '#E0DEF4'},
};

/// The ground colour behind each palette's mark, used to separate the artwork
/// from the full-bleed background when the icon is measured.
const _groundColours = <String, int>{
  'solitude': 0x151921,
  'catppuccin': 0x201E2D,
  'gruvbox': 0x272727,
  'dot': 0x000000,
  'nord': 0x2E3440,
  'tokyonight': 0x1A1B26,
  'everforest': 0x2D353B,
  'rosepine': 0x191724,
};

const _densitySizes = <String, List<int>>{
  'mdpi': [48, 108],
  'hdpi': [72, 162],
  'xhdpi': [96, 216],
  'xxhdpi': [144, 324],
  'xxxhdpi': [192, 432],
};

Set<String> _coloursIn(String path) {
  final svg = File(path).readAsStringSync();
  return RegExp(r'#[0-9A-Fa-f]{6}')
      .allMatches(svg)
      .map((m) => m.group(0)!.toUpperCase())
      .toSet();
}

/// Width and height from a PNG's IHDR chunk (bytes 16..23, big endian).
///
/// Reading the real pixel size catches an SVG rasterised at the wrong density,
/// which a mere `exists && length > 0` check cannot.
List<int> _pngSize(String path) {
  final bytes = File(path).readAsBytesSync();
  expect(bytes.length, greaterThan(24), reason: '$path is truncated');
  expect(bytes.sublist(1, 4), [0x50, 0x4E, 0x47], reason: '$path is not PNG');
  final data = ByteData.sublistView(Uint8List.fromList(bytes));
  return [data.getUint32(16), data.getUint32(20)];
}

String _read(String path) => File(path).readAsStringSync();

/// Raw RGBA pixels from a PNG, plus the image size used to index them.
Future<({ByteData bytes, int width, int height})> _pixels(String path) async {
  final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
  final frame = await codec.getNextFrame();
  final image = frame.image;
  final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final result = (bytes: bytes!, width: image.width, height: image.height);
  image.dispose();
  return result;
}

/// The bounding box of pixels that are not the full-bleed ground colour.
///
/// A preview's rounded corners are transparent and the ground fills the rest of
/// the canvas, so a plain alpha trim would measure the ground, not the mark.
/// Comparing against the palette's ground colour isolates the art.
Future<({double top, double bottom, double left, double right})> _markBBox(
  String path,
  int ground,
) async {
  final pixels = await _pixels(path);
  final gr = (ground >> 16) & 0xFF;
  final gg = (ground >> 8) & 0xFF;
  final gb = ground & 0xFF;
  var top = pixels.height.toDouble();
  var bottom = -1.0;
  var left = pixels.width.toDouble();
  var right = -1.0;
  for (var y = 0; y < pixels.height; y++) {
    for (var x = 0; x < pixels.width; x++) {
      final i = (y * pixels.width + x) * 4;
      // Fully painted pixels only: the rounded corner's antialiasing is a
      // dark, partially transparent edge that is neither ground nor mark.
      if (pixels.bytes.getUint8(i + 3) < 250) continue;
      final r = pixels.bytes.getUint8(i);
      final g = pixels.bytes.getUint8(i + 1);
      final b = pixels.bytes.getUint8(i + 2);
      if ((r - gr).abs() <= 24 &&
          (g - gg).abs() <= 24 &&
          (b - gb).abs() <= 24) {
        continue;
      }
      if (y < top) top = y.toDouble();
      if (y > bottom) bottom = y.toDouble();
      if (x < left) left = x.toDouble();
      if (x > right) right = x.toDouble();
    }
  }
  expect(bottom, greaterThanOrEqualTo(0), reason: 'no mark pixels in $path');
  return (top: top, bottom: bottom, left: left, right: right);
}

/// The highest alpha in a small square around [x], [y].
Future<int> _alphaNear(String path, int x, int y, {int radius = 1}) async {
  final pixels = await _pixels(path);
  var highest = 0;
  for (var dy = -radius; dy <= radius; dy++) {
    for (var dx = -radius; dx <= radius; dx++) {
      final px = x + dx;
      final py = y + dy;
      if (px < 0 || py < 0 || px >= pixels.width || py >= pixels.height) {
        continue;
      }
      final alpha = pixels.bytes.getUint8((py * pixels.width + px) * 4 + 3);
      if (alpha > highest) highest = alpha;
    }
  }
  return highest;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final manifest = _read(_manifestPath);

  group('the icon-bearing families', () {
    test('ten families, eight with launcher artwork and sixteen previews', () {
      expect(AppPalette.values, hasLength(10));
      expect(
        AppPalette.values.where((palette) => palette.hasLauncherIcon),
        hasLength(8),
      );
      expect(
        AppPalette.generic.hasLauncherIcon,
        isFalse,
        reason: 'Generic must never form a generic_colour.png path',
      );

      final previews =
          Directory(_assetIcons)
              .listSync()
              .whereType<File>()
              .map((file) => file.uri.pathSegments.last)
              .where((name) => name.endsWith('.png'))
              .toList()
            ..sort();
      // Eight families × colour and mono. No Generic preview: it has no art.
      expect(previews, hasLength(16));
      for (final palette in _palettes.keys) {
        expect(previews, contains('${palette}_colour.png'));
        expect(previews, contains('${palette}_mono.png'));
      }
      expect(
        previews.where((name) => name.contains('generic')),
        isEmpty,
        reason: 'no generic_* preview may exist',
      );
    });
  });

  group('the manifest defaults to the Gruvbox icon', () {
    test('application android:icon is the Gruvbox mipmap', () {
      final application =
          RegExp(r'<application\s[^>]*>').firstMatch(manifest)?.group(0) ?? '';
      expect(application, isNotEmpty);
      expect(
        application,
        contains('android:icon="@mipmap/ic_launcher_gruvbox"'),
      );
    });

    test('the enabled alias is Gruvbox and the other fifteen are disabled', () {
      for (final entry in const {
        'Solitude': 'false',
        'Catppuccin': 'false',
        'Gruvbox': 'true',
        'Dot': 'false',
        'SolitudeMono': 'false',
        'CatppuccinMono': 'false',
        'GruvboxMono': 'false',
        'DotMono': 'false',
        'Nord': 'false',
        'TokyoNight': 'false',
        'Everforest': 'false',
        'RosePine': 'false',
        'NordMono': 'false',
        'TokyoNightMono': 'false',
        'EverforestMono': 'false',
        'RosePineMono': 'false',
      }.entries) {
        final block = _aliasBlock(manifest, entry.key);
        expect(
          block,
          contains('android:enabled="${entry.value}"'),
          reason: '.${entry.key}Icon has the wrong enabled state',
        );
      }
    });
  });

  group('sixteen launcher aliases, colour and mono per palette', () {
    for (final palette in const [
      'Solitude',
      'Catppuccin',
      'Gruvbox',
      'Dot',
      'Nord',
      'TokyoNight',
      'Everforest',
      'RosePine',
    ]) {
      test('.${palette}Icon is complete and launcher-capable', () {
        final block = _aliasBlock(manifest, palette);
        final slug = palette.toLowerCase();
        expect(block, contains('android:name=".${palette}Icon"'));
        expect(block, contains('android:targetActivity=".MainActivity"'));
        expect(block, contains('android:exported="true"'));
        expect(block, contains('android:label="TBRN Carry"'));
        expect(block, contains('android:icon="@mipmap/ic_launcher_$slug"'));
        expect(block, contains('android.intent.action.MAIN'));
        expect(block, contains('android.intent.category.LAUNCHER'));
      });

      test('.${palette}MonoIcon is complete and launcher-capable', () {
        final block = _aliasBlock(manifest, '${palette}Mono');
        final slug = palette.toLowerCase();
        expect(block, contains('android:name=".${palette}MonoIcon"'));
        expect(block, contains('android:targetActivity=".MainActivity"'));
        expect(block, contains('android:exported="true"'));
        expect(block, contains('android:label="TBRN Carry"'));
        expect(
          block,
          contains('android:icon="@mipmap/ic_launcher_${slug}_mono"'),
        );
        expect(block, contains('android.intent.action.MAIN'));
        expect(block, contains('android.intent.category.LAUNCHER'));
      });
    }

    test('MainActivity has no launcher filter of its own', () {
      final activity = _mainActivityBlock(manifest);
      expect(activity, isNotEmpty, reason: 'MainActivity block not found');
      expect(
        activity,
        isNot(contains('android.intent.action.MAIN')),
        reason: 'a MAIN filter on MainActivity adds a ninth launcher entry',
      );
      expect(
        activity,
        isNot(contains('android.intent.category.LAUNCHER')),
        reason: 'a LAUNCHER filter on MainActivity adds a ninth entry',
      );
      expect(activity, contains('android:exported="true"'));
    });

    test('Android, iOS and Flutter show TBRN Carry', () {
      expect(manifest, contains('android:label="TBRN Carry"'));
      final plist = _read('ios/Runner/Info.plist');
      expect(
        plist,
        matches(
          RegExp(
            r'<key>CFBundleDisplayName</key>\s*<string>TBRN Carry</string>',
          ),
        ),
      );
      expect(manifest, isNot(contains('flutter_application_1"')));
      expect(_read('lib/main.dart'), contains("title: 'TBRN Carry'"));
    });
  });

  group('every palette COLOUR SVG uses only its own four colours', () {
    for (final entry in _palettes.entries) {
      test('${entry.key} legacy icon', () {
        final used = _coloursIn('tool/icon/backpack_${entry.key}.svg');
        expect(used, isNotEmpty);
        expect(
          used,
          entry.value,
          reason:
              '${entry.key} icon drifted: '
              '${used.difference(entry.value).join(', ')}',
        );
      });

      test('${entry.key} adaptive foreground', () {
        final used = _coloursIn(
          'tool/icon/backpack_${entry.key}_foreground.svg',
        );
        expect(used, isNotEmpty);
        expect(
          used.difference(entry.value),
          isEmpty,
          reason: 'foreground uses colours outside the ${entry.key} palette',
        );
        // The foreground is the mark; it cannot be only a background.
        expect(used.length, greaterThanOrEqualTo(3));
      });
    }
  });

  group('every palette MONO SVG is a flat silhouette', () {
    for (final entry in _monoPalettes.entries) {
      test('${entry.key} mono legacy icon uses ground + silhouette', () {
        final used = _coloursIn('tool/icon/backpack_${entry.key}_mono.svg');
        expect(
          used,
          entry.value,
          reason:
              '${entry.key} mono icon drifted: '
              '${used.difference(entry.value).join(', ')}',
        );
      });

      test('${entry.key} mono foreground is silhouette only on alpha', () {
        final used = _coloursIn(
          'tool/icon/backpack_${entry.key}_mono_foreground.svg',
        );
        expect(used, {
          _monoPalettes[entry.key]!.last,
        }, reason: 'the mono foreground must not paint a background colour');
      });
    }

    test('the mono pocket rect is true transparency, not a fill', () {
      for (final palette in _monoPalettes.keys) {
        for (final suffix in ['_mono', '_mono_foreground']) {
          final svg = _read('tool/icon/backpack_$palette$suffix.svg');
          final pockets = RegExp(r'<rect x="202" y="312"[^>]*>')
              .allMatches(svg)
              .map((m) => m.group(0)!);
          expect(pockets, isNotEmpty, reason: '$palette$suffix pocket missing');
          expect(
            pockets.any(
              (rect) =>
                  rect.contains('fill="none"') ||
                  rect.contains('fill-opacity="0"'),
            ),
            isTrue,
            reason: '$palette$suffix pocket must cut through to the ground',
          );
          // A transparent rect alone cannot erase what is behind it; the mono
          // art must also mask the silhouette out there.
          expect(
            svg,
            contains('<mask id="pocket-cutout">'),
            reason: '$palette$suffix needs a true cut-out mask',
          );
        }
      }
    });
  });

  group('every new family reuses the Gruvbox geometry', () {
    String geometry(String path, String slug) {
      var svg = _read(path).replaceAll(RegExp(r'#[0-9A-Fa-f]{6}'), '#HEX');
      svg = svg.replaceAll(slug, 'family');
      return svg;
    }

    for (final slug in ['nord', 'tokyonight', 'everforest', 'rosepine']) {
      for (final suffix in ['', '_foreground', '_mono', '_mono_foreground']) {
        test('$slug$suffix is the Gruvbox mark with new fills', () {
          expect(
            geometry('tool/icon/backpack_$slug$suffix.svg', slug),
            geometry('tool/icon/backpack_gruvbox$suffix.svg', 'gruvbox'),
          );
        });
      }
    }
  });

  group('MainActivity maps every icon-bearing family to its alias', () {
    test('the canonical arms and the eight alias bases are present', () {
      final kotlin = _read(
        'android/app/src/main/kotlin/com/tbrnsb/daily_companion/MainActivity.kt',
      );
      for (final (name, alias) in [
        ('nord', 'Nord'),
        ('tokyonight', 'TokyoNight'),
        ('everforest', 'Everforest'),
        ('rosepine', 'RosePine'),
      ]) {
        expect(
          kotlin,
          contains('"$name" -> "$alias"'),
          reason: '$name is not canonicalised',
        );
      }
      for (final alias in [
        'Solitude',
        'Catppuccin',
        'Gruvbox',
        'Dot',
        'Nord',
        'TokyoNight',
        'Everforest',
        'RosePine',
      ]) {
        expect(
          kotlin,
          contains('"$alias"'),
          reason: '$alias is missing from PALETTE_ALIASES',
        );
      }
      expect(
        kotlin,
        isNot(contains('"generic"')),
        reason: 'Generic has no alias and must never reach the native side',
      );
    });
  });

  group('generated icon assets exist at every density', () {
    for (final palette in _palettes.keys) {
      for (final density in _densitySizes.entries) {
        test('$palette/${density.key} PNGs are the right size', () {
          final dir = Directory('$_res/mipmap-${density.key}');
          expect(dir.existsSync(), isTrue);

          for (final entry in [
            ('ic_launcher_$palette.png', density.value[0]),
            ('ic_launcher_${palette}_foreground.png', density.value[1]),
            ('ic_launcher_${palette}_mono.png', density.value[0]),
            ('ic_launcher_${palette}_mono_foreground.png', density.value[1]),
          ]) {
            final file = File('${dir.path}/${entry.$1}');
            expect(file.existsSync(), isTrue, reason: 'missing ${entry.$1}');
            expect(_pngSize(file.path), [entry.$2, entry.$2]);
          }
        });
      }

      test('$palette has colour and mono adaptive icons for Android 8+', () {
        for (final entry in [
          (
            'ic_launcher_$palette.xml',
            '@color/ic_launcher_${palette}_background',
            '@mipmap/ic_launcher_${palette}_foreground',
          ),
          (
            'ic_launcher_${palette}_mono.xml',
            '@color/ic_launcher_${palette}_mono_background',
            '@mipmap/ic_launcher_${palette}_mono_foreground',
          ),
        ]) {
          final file = File('$_res/mipmap-anydpi-v26/${entry.$1}');
          expect(file.existsSync(), isTrue, reason: 'missing ${entry.$1}');
          final xml = file.readAsStringSync();
          expect(xml, contains(entry.$2));
          expect(xml, contains(entry.$3));
          expect(xml, contains('<monochrome'));
          // The monochrome layer is the mono foreground, never the colour one.
          expect(
            xml,
            contains('@mipmap/ic_launcher_${palette}_mono_foreground'),
          );
        }
      });

      test('$palette has 192x192 in-app preview assets', () {
        for (final entry in ['${palette}_colour.png', '${palette}_mono.png']) {
          final file = File('$_assetIcons/$entry');
          expect(file.existsSync(), isTrue, reason: 'missing $entry');
          expect(_pngSize(file.path), [192, 192]);
        }
      });
    }
  });

  group('the launcher mark is optically centred', () {
    for (final entry in _groundColours.entries) {
      test('${entry.key} 192px preview mark is centred vertically', () async {
        final box = await _markBBox(
          '$_assetIcons/${entry.key}_colour.png',
          entry.value,
        );
        // The preview is 192px for a 512px design. Convert the measured centre
        // back into the 512-space the owner measured, where the canvas centre
        // is 256.
        final centre = (box.top + box.bottom) / 2 * 512 / 192;
        expect(
          centre,
          closeTo(256, 2),
          reason:
              '${entry.key} mark centre sits at $centre in 512-space '
              '(bbox ${box.top}..${box.bottom} at 192px)',
        );
      });
    }
  });

  group('the mono foreground keeps true-alpha cut-outs', () {
    for (final palette in _monoPalettes.keys) {
      test('$palette pocket and straps are transparent after the shift', () async {
        final path =
            '$_res/mipmap-xxxhdpi/ic_launcher_${palette}_mono_foreground.png';
        // Pocket and both straps in the pre-shift 512-space, mapped through
        // the foreground's 0.43 scale and the 30px upward shift. Sampling the
        // middle of each shape avoids the antialiased edge.
        Offset toForeground(double x, double y) =>
            Offset(216 + (x - 256) * 0.43, 216 + (y - 30 - 256) * 0.43);
        final pocket = toForeground(256, 347);
        final leftStrap = toForeground(185, 249);
        final rightStrap = toForeground(327, 249);
        for (final entry in {
          'pocket': pocket,
          'left strap': leftStrap,
          'right strap': rightStrap,
        }.entries) {
          expect(
            await _alphaNear(
              path,
              entry.value.dx.round(),
              entry.value.dy.round(),
            ),
            0,
            reason: '${entry.key} must cut through to transparency',
          );
        }
        // A body point stays painted, so the test cannot pass on a blank file.
        final body = toForeground(256, 430);
        expect(
          await _alphaNear(path, body.dx.round(), body.dy.round()),
          greaterThan(200),
        );
      });
    }
  });

  group('the background colours are the palettes, not a default blue', () {
    final colours = _read('$_res/values/colors.xml').toLowerCase();

    test('all sixteen background colours are declared', () {
      for (final entry in _palettes.entries) {
        expect(
          colours,
          contains('ic_launcher_${entry.key}_background'),
          reason: 'missing ${entry.key} background colour',
        );
        expect(
          colours,
          contains('ic_launcher_${entry.key}_mono_background'),
          reason: 'missing ${entry.key} mono background colour',
        );
      }
      for (final ground in [
        '#151921',
        '#201e2d',
        '#272727',
        '#000000',
        '#1b1f29',
        '#21212e',
        '#292a2c',
        '#0a0a0c',
        '#2e3440',
        '#1a1b26',
        '#2d353b',
        '#191724',
      ]) {
        expect(colours, contains(ground), reason: 'missing ground $ground');
      }
    });

    test('no Android default-blue background', () {
      // 3f51b5 is the Material default blue that shows up when an adaptive
      // icon is missing a background; the icon must never fall back to it.
      expect(colours, isNot(contains('3f51b5')));
      expect(colours, isNot(contains('@android:color')));
    });
  });

  group('the preview folder is declared as a Flutter asset', () {
    test('pubspec declares assets/icons/', () {
      expect(_read('pubspec.yaml'), contains('assets/icons/'));
    });
  });
}

String _aliasBlock(String manifest, String alias) {
  final marker = 'android:name=".${alias}Icon"';
  for (final match in RegExp(
    r'<activity-alias\s[^>]*>[\s\S]*?</activity-alias>',
  ).allMatches(manifest)) {
    final block = match.group(0)!;
    if (block.contains(marker)) return block;
  }
  return '';
}

String _mainActivityBlock(String manifest) {
  final match = RegExp(
    r'<activity\s[^>]*android:name="\.MainActivity"[\s\S]*?</activity>',
  ).firstMatch(manifest);
  return match?.group(0) ?? '';
}
