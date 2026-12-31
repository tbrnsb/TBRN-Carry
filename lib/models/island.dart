import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';

import '../screens/overview/festival_calendar.dart';
import '../utils/civil_calendar.dart';
import 'island_timing.dart';

part 'island_layers.dart';

enum IslandChoice {
  first('A'),
  second('B'),
  rotate('Alternate yearly');

  const IslandChoice(this.label);
  final String label;
}

IslandChoice defaultChoice(Occasion event) => switch (event) {
  Occasion.tihar ||
  Occasion.holi ||
  Occasion.indra ||
  Occasion.maghi ||
  Occasion.hanukkah ||
  Occasion.songkran ||
  Occasion.bloom => IslandChoice.first,
  Occasion.easter || Occasion.gai || Occasion.buddha => IslandChoice.second,
  _ => IslandChoice.rotate,
};

// The New Year scene on Dec 31 and Jan 1 belongs to one celebration.
int sceneYear(Occasion event, DateTime day) {
  if (event == Occasion.newYear && day.month == 12) return day.year + 1;
  if (event == Occasion.hanukkah && day.month == 1) return day.year - 1;
  if (event.index <= Occasion.gai.index && CivilCalendar.supported(day)) {
    return CivilCalendar.bs.parts(day).year - 57;
  }
  return day.year;
}

const islandPrompt = '''Create one downloadable my-design.island.json for the Overview card of TBRN Carry. Return UTF-8 JSON under 2 MB. Version 2 syntax example follows. Design new artwork for my brief.
{"version":2,"name":"Moonrise","palette":{"sky":{"light":"#F6D39D","dark":"#21314A"},"lake":"#193550"},"scenes":[{"sky":"@sky","footer":"@lake","seconds":8,"poster":0.25,"layers":[{"name":"Moon","shapes":[["circle","#FFF4C5",242,38,21]],"motion":{"frames":[[0,0,0,0,1,1],[0.5,0,-4,0,1,1],[1,0,0,0,1,1]]}},{"name":"Water","shapes":[["rect",{"linear":[0,62,0,100],"colors":["#50829B","@lake"]},0,62,360,38,0],["spline","#FBD585",2,224,70,230,69,252,71,261,70]]}]}]}

ART DIRECTION
Think like an illustrator making a small screen print. Sketch the silhouette first. Pick one recognisable object, tell me where it is through a few local details, and make the composition work in a still frame. Use a 360 × 100 landscape strip. Origin top left, y down. A regular phone displays it close to actual size and a widget can be half that. Keep essential details inside x 24–336 and y 6–92. The app draws the date above and money below. Match the top edge to sky and the bottom to footer. Extend background shapes past the edges. Keep the centre of interest off the exact centre when the subject faces a direction. Give it room to move.
Draw a distant environment, middle distance, main subject, ground contact and a restrained foreground. Separate planes by value. Keep the strongest light and darkest edges on the subject. Use overlapping shapes, reflected colour and a coherent light direction. Anchor objects with contact shadows. Make lines at least 1.2 units wide when practical. Inspect joints and tangents. Avoid stock mountain triangles, floating decorations, random particles, labels, faces, people, flags and logos. For a race draw a low open-wheel car, front and rear wings, halo and tyres on tarmac. Mount wheel pivots on the axles. Scroll the kerbs in the opposite direction to the car.
Use a small named palette. Aim for a few related tints, one accent, and distinct dark-mode colours for important details. Avoid washing everything with a single tint. Keep enough contrast to read the silhouette against the sky in both modes. Use gradients for light falloff, depth or a reflected surface. Give short names to layers so I can edit the file.

COMPOSE FOR THE ACTUAL CARD
Only paint the landscape strip. Immediately above it are a large balance aligned 18 units from the left edge and the day number, weekday and streak. Immediately below are two live columns of money. Never draw those controls, a second sun behind the balance, text, a top border, a card, an outline or corner rounding. Design one continuous scene flowing from the date paper to the bottom band.
At y=0 leave the sky completely clear. Use the same palette reference for the sky and any full-width background that starts there. Aim for a horizon at y=48–65. Keep main silhouette mass around x=210–300 to balance the amount on the left. If an object travels left to right, allow its full swept outline to fit. Bring quiet low shapes across the left. A small secondary object can echo the height of the subject, but keep one readable focal point. In the last 8 units blend or extend a solid ground shape using the exact footer paint, all the way across and beyond y=100. Keep that paint dark enough for light values or light enough for dark values. No abrupt edge, gaps, repeating stripes on money, or important detail in the bottom corners.
When no other time is requested, consider dawn 05:30, day 08:00, sunset 17:45 and night 19:30 as separate scenes. Keep the camera fixed, change the direction of shadows and windows with daylight. Dark theme is independent of clock time. For example, dark-theme noon still has daylight. Do not treat the animation cycle as a clock. Respect exact schedule requests. With multiple scenes use distinct from times, unless intentionally rotating alternatives.
Quality pass: check a static phone preview, the smallest home widget and also a wider tablet. Show distinct empty spaces at icon scale. Ensure near objects obscure far objects, roofs touch walls, boats meet water, tyres meet ground, and motion pivots sit at physical joints. Inspect the first, last and middle frames and the poster. Keep silhouettes recognizable if colours are removed. Remove any object that appears disconnected or would collide with the card's live labels.

FILE CONTRACT
Only these top-level keys exist. version is 2, name is 1–48 characters, palette and metadata are optional, scenes is a nonempty array. No code, text drawing, images, URLs or external files.
palette holds up to 64 names starting with a letter, then letters, digits, underscore or hyphen, up to 32 characters. Each value is "#RRGGBB" or {"light":"#RRGGBB","dark":"#RRGGBB"}. Reference with "@name".
Each scene needs sky (colour) and layers. Optional fields are from (local HH:mm), footer (colour), darkSky and darkFooter (literal hex), tint (0 to 1, default 0.08, blends the active theme), seconds (whole loop duration 1–60, default 8), poster (still frame time 0–1, default 0). Design the poster for widgets and reduced motion. Give scenes distinct from times for lighting changes. The latest start wins through midnight. Equal starts rotate on repeats.
Draw 1–32 layers back to front. Each has shapes and optionally name (up to 48 characters), opacity (0–1, applies per shape), clip [left,top,width,height,cornerRadius] in fixed canvas coordinates and motion. No nested layers. Limit 256 shapes per layer and 512 per scene. Use only these arrays, with actual numbers and a paint as the second item.
["circle",paint,cx,cy,radius]
["ellipse",paint,cx,cy,radiusX,radiusY]
["rect",paint,left,top,width,height,cornerRadius]
["polygon",paint,x1,y1,x2,y2,x3,y3,...] 3–64 points, closed
["curve",paint,x,y,c1x,c1y,c2x,c2y,endX,endY,...] 1–21 cubic segments, closed
["line",paint,width,x1,y1,x2,y2,...] 2–64 points, round caps
["spline",paint,width,x,y,c1x,c1y,c2x,c2y,endX,endY,...] 1–21 cubic segments, open
Use positive sizes, nonnegative corner radii, coordinates within ±720 and stroke widths 0.1–40. Paint is a hex colour, a palette reference, or a gradient object like {"linear":[0,0,0,100],"colors":["@sky","#FFE5A1"],"stops":[0,1]}. Replace linear with "radial":[cx,cy,radius] for a radial gradient. Use 2–8 colours. Optional stops strictly increase from 0 to 1 and match the colour count.

MOTION
Animate independent layers on one shared clock. Keep most geometry still. Prefer one focal movement and one subtle secondary movement. Keep moving parts together. A layer motion looks like {"pivot":[180,50],"cycles":1,"phase":0,"ease":"smooth","frames":[[0,0,0,0,1,1],[0.5,6,-2,3,1.02,0.85],[1,0,0,0,1,1]]}.
Each frame contains exactly [normalisedTime,dx,dy,clockwiseDegrees,scale,opacity]. Use 2–24 frames, first time 0, last 1, strictly increasing. Use absolute offsets from the original drawing. dx ±720, dy ±200, degrees ±1440, scale 0.05–4, opacity 0–1. Optional pivot defaults to [0,0]. Scale and rotate around it, then translate. cycles 1–12 integer repeats per scene loop, phase 0–1 initial cycle offset, ease smooth or linear. Use linear for rotating wheels and repeated scenery. Match first and last poses, rotate whole turns or tile moving strips beyond the clip for seamless loops. Avoid flashing or moving the entire card.

SCHEDULE
Omit metadata for manual scheduling. Otherwise use exactly "metadata":{"schedule":{"calendar":"ad","start":"2026-01-01","repeat":"weekly","weekdays":[6,7],"from":"12:00","to":"22:00"}}. Adapt to the brief. Dates are YYYY-MM-DD, calendar ad or bs, corresponding to 2000–2100 AD. Use once, daily, weekly or yearly. Only weekly takes weekdays (Monday 1 to Sunday 7). Repeating rules allow an inclusive until date.
For individual events replace the whole schedule with {"calendar":"ad","dates":[{"date":"2026-12-25","from":"13:30","to":"16:00","scene":1}]}. One window per start date. Optional scene numbers count from 1 and pin a drawing. Use local phone time HH:mm, end exclusive, earlier end wraps midnight. Omit times for all day. Ask for missing event dates and local time conversions before generating. Never invent a race calendar.
Before delivery parse the JSON, check every palette reference, index and shape length. If rendering is available inspect the poster and intermediate frames at 360 × 100 and 180 × 50 in both modes. Fix seams, clipping, floating parts and weak silhouettes. Output only the finished file.
My brief follows. ''';

const themePrompt = '''Make one downloadable my-theme.theme.json. Output only valid UTF-8 JSON. Keep these exact keys. Replace the sample name and colours with a distinct palette for my brief.
{"version":2,"name":"Apex","light":{"primary":"#B02A18","background":"#F5F1E7","surface":"#FFFCF5","text":"#20252C","accent":"#86500B","data":"#174F80","success":"#086747","error":"#B11F48","island":"#FFE1C4","receipt":"#FFF6E5"},"dark":{"primary":"#FF9375","background":"#101822","surface":"#1A2636","text":"#FFF5DF","accent":"#FFD265","data":"#96D7FC","success":"#81E7B7","error":"#FFA1B0","island":"#423029","receipt":"#342C29"}}
Choose a memorable name up to 48 characters. Use only #RRGGBB. Build both modes around the same source of inspiration. Use quiet tinted paper for background and a visibly distinct surface for cards. Keep relative luminance of both above 0.45 in light mode and below 0.11 in dark mode. Use primary for buttons, accent for secondary actions, data for amounts, success for income and error for spending. Keep amounts distinct from actions. Use island for the sky and selection fill. Use receipt for paper in matching mode. Keep both close to the surface in brightness. Separate gains and losses even in dim light. Check text at 7:1 and every other foreground at 4.5:1 against both surfaces. Adjust each mode independently and recheck. No gradients, links, scripts, extra keys or Markdown.
DESIGN THE APP AS A SYSTEM
This theme changes Overview, printed transactions, groups, categories, place cards, travel maps and the home widget. Pick a material and a lighting mood from the brief, such as warm ledger paper and indigo ink. Define a neutral paper pair, one recognizable action colour, two clearly different signed-money colours and a quiet secondary hue. Avoid mixing unrelated accents. Match light and dark by hue family and material, then tune contrast independently. Never swap success and error between modes.
Think through a large positive number, a negative amount beside it, a small receipt date, a selected tab against the background, a disabled action, a map pin on light streets and the skyline where the island meets the totals. The receipt should look like printed paper from the same family. Keep receipt and island distinct from each other and readable with text. Reserve vivid accents for small controls. Never use a whole page of bright chroma to make the theme feel distinctive.
Check relative luminance by converting sRGB channels to linear values and using 0.2126 red + 0.7152 green + 0.0722 blue. Compute contrast as (lighter + 0.05)/(darker + 0.05). Aim for at least 4.5:1 for text on receipt and island too. Ensure the selected button has a legible black or white foreground. Recheck all pairs after any correction. Verify both light and dark objects have precisely the keys shown in the example. Do not add textures, fonts, numeric alpha, metadata, illustration commands, colours with shorthand hex or a second wrapper. The app handles the paper pattern and layout.
My brief follows. ''';

Color _color(Object? raw) {
  if (raw is! String || !RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(raw)) {
    throw const FormatException('Expected a hex colour');
  }
  return Color(0xff000000 + int.parse(raw.substring(1), radix: 16));
}

class DesignFile {
  DesignFile._(
    this.json,
    this.name,
    this.scenes,
    this.light,
    this.dark, {
    this.timing,
    this.lightRoles = const {},
    this.darkRoles = const {},
  });
  final IslandTiming? timing;
  final Map<String, Color> lightRoles, darkRoles;
  Map<String, Color> roles(Brightness mode) =>
      mode == Brightness.light ? lightRoles : darkRoles;
  final String json, name;
  late final fingerprint = sha256.convert(utf8.encode(json)).toString();
  final List<IslandScene> scenes;
  final Color? light, dark;
  late final slots = () {
    final result = <int, List<IslandScene>>{};
    for (final scene in scenes) {
      (result[scene.from] ??= []).add(scene);
    }
    return result;
  }();
  late final timeSlots = slots.keys.toList()..sort();
  bool get theme => light != null;
  factory DesignFile.parse(String json) {
    if (utf8.encode(json).length > 2097152) {
      throw const FormatException('File exceeds 2 MB');
    }
    final item = jsonDecode(json);
    if (item is! Map ||
        !const [1, 2].contains(item['version']) ||
        item['name'] is! String) {
      throw const FormatException();
    }
    final name = (item['name'] as String).trim();
    if (name.isEmpty ||
        name.length > 48 ||
        RegExp(r'[\x00-\x1f\u202a-\u202e]').hasMatch(name)) {
      throw const FormatException();
    }
    if (item.length == 4 &&
        item.containsKey('light') &&
        item.containsKey('dark')) {
      Map<String, Color> readPalette(Object? input) {
        if (input is String && item['version'] == 1) {
          return {'primary': _color(input)};
        }
        const keys = {
          'primary',
          'accent',
          'background',
          'surface',
          'text',
          'data',
          'island',
          'receipt',
          'success',
          'error',
        };
        if (input is! Map ||
            !input.containsKey('primary') ||
            (item['version'] == 2 && !input.keys.toSet().containsAll(keys)) ||
            input.keys.any((k) => !keys.contains(k))) {
          throw const FormatException('Check the palette roles.');
        }
        return {
          for (final e in input.entries) e.key as String: _color(e.value),
        };
      }

      final day = readPalette(item['light']), night = readPalette(item['dark']);
      return DesignFile._(
        json,
        name,
        const [],
        day['primary'],
        night['primary'],
        lightRoles: item['light'] is String ? const {} : day,
        darkRoles: item['dark'] is String ? const {} : night,
      );
    }
    final list = item['scenes'];
    final layered = item['version'] == 2;
    final palette = layered ? _Palette(item['palette']) : null;
    if (item.keys.any(
          (k) => !{
            'version',
            'name',
            'scenes',
            'metadata',
            if (layered) 'palette',
          }.contains(k),
        ) ||
        list is! List ||
        list.isEmpty) {
      throw const FormatException();
    }
    final meta = item['metadata'];
    if (item.containsKey('metadata') &&
        (meta is! Map || meta.length != 1 || !meta.containsKey('schedule'))) {
      throw const FormatException('Add a schedule inside metadata.');
    }
    final timing = meta == null
        ? null
        : IslandTiming.parse(meta['schedule'], list.length);
    return DesignFile._(
      json,
      name,
      [for (final (i, scene) in list.indexed) _readScene(scene, i, palette)],
      null,
      null,
      timing: timing,
    );
  }
}

IslandScene _readScene(dynamic raw, int index, _Palette? palette) {
  try {
    return palette == null
        ? IslandScene.parse(raw)
        : IslandScene._layered(raw, palette);
  } on FormatException catch (e) {
    throw FormatException(
      'Scene ${index + 1} · ${e.message.isEmpty ? "Check drawing instructions." : e.message}',
    );
  }
}

Path _filledPath(List shape) {
  final path = Path();
  double number(int i) {
    final n = shape[i];
    if (n is! num || !n.isFinite || n.abs() > 720) {
      _invalid('Check shape type, coordinates and dimensions.');
    }
    return n.toDouble();
  }

  if (shape[0] == 'circle' && shape.length == 5 && number(4) > 0) {
    path.addOval(
      Rect.fromCircle(center: Offset(number(2), number(3)), radius: number(4)),
    );
  } else if (shape[0] == 'curve' &&
      shape.length >= 10 &&
      (shape.length - 4) % 6 == 0) {
    path.moveTo(number(2), number(3));
    for (int i = 4; i < shape.length; i += 6) {
      path.cubicTo(
        number(i),
        number(i + 1),
        number(i + 2),
        number(i + 3),
        number(i + 4),
        number(i + 5),
      );
    }
    path.close();
  } else if (shape[0] == 'rect' &&
      shape.length == 7 &&
      number(4) > 0 &&
      number(5) > 0 &&
      number(6) >= 0) {
    path.addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(number(2), number(3), number(4), number(5)),
        Radius.circular(number(6)),
      ),
    );
  } else if (shape[0] == 'polygon' &&
      shape.length >= 8 &&
      shape.length.isEven) {
    path.addPolygon([
      for (int i = 2; i < shape.length; i += 2)
        Offset(number(i), number(i + 1)),
    ], true);
  } else {
    _invalid('Check shape type, coordinates and dimensions.');
  }

  return path;
}

class IslandScene {
  IslandScene._(
    this.sky,
    this.layers, {
    this.from = 0,
    this.darkSky,
    this.footer,
    this.darkFooter,
    this.tint = .18,
    this.motion,
    this._drawings = const [],
    this.period,
    this.poster = 0,
  });
  final List<_Drawing> _drawings;
  final Duration? period;
  final double poster;
  Duration? get animationDuration => period ?? motion?.duration;
  factory IslandScene._layered(dynamic raw, _Palette palette) {
    final scene = _fields(raw, {
      'from',
      'sky',
      'darkSky',
      'footer',
      'darkFooter',
      'tint',
      'layers',
      'seconds',
      'poster',
    }, 'scene');
    final layers = scene['layers'];
    if (layers is! List || layers.isEmpty || layers.length > 32) {
      _invalid('Use 1 to 32 layers.');
    }
    final drawings = <_Drawing>[];
    var count = 0;
    for (final (i, layer) in layers.indexed) {
      try {
        final drawing = _Drawing.parse(layer, palette);
        count += drawing.shapes.length;
        if (count > 512) _invalid('Use up to 512 shapes per scene.');
        drawings.add(drawing);
      } on FormatException catch (e) {
        throw FormatException('Layer ${i + 1} · ${e.message}');
      }
    }
    final sky = palette.read(scene['sky']);
    final footer = scene.containsKey('footer')
        ? palette.read(scene['footer'])
        : null;
    final seconds = _bounded(scene['seconds'] ?? 8, 1, 60, 'Scene duration');
    return IslandScene._(
      sky.day,
      const [],
      drawings: drawings,
      darkSky: scene.containsKey('darkSky')
          ? _color(scene['darkSky'])
          : sky.night,
      footer: footer?.day,
      darkFooter: scene.containsKey('darkFooter')
          ? _color(scene['darkFooter'])
          : footer?.night,
      tint: _bounded(scene['tint'] ?? .08, 0, 1, 'Tint'),
      from: localMinute(scene['from'] ?? '00:00'),
      period: drawings.any((d) => d.track != null)
          ? Duration(milliseconds: (seconds * 1000).round())
          : null,
      poster: _bounded(scene['poster'] ?? 0, 0, 1, 'Poster time'),
    );
  }
  final int from;
  final Color? darkSky, footer, darkFooter;
  final double tint;
  final ({int layer, Offset delta, Duration duration})? motion;
  Color skyFor(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final base = dark
        ? (darkSky ?? Color.lerp(sky, scheme.surface, .81)!)
        : sky;
    return Color.lerp(base, scheme.primaryContainer, tint)!;
  }

  Color? footerFor(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final base = dark ? darkFooter ?? footer : footer;
    if (base == null) return null;
    return Color.lerp(
      base,
      dark ? scheme.surface : scheme.primary,
      dark && darkFooter == null ? .52 : tint,
    )!;
  }

  Color ink(Color c, ColorScheme scheme) {
    final pigment = Color.lerp(c, scheme.primary, tint)!;
    return scheme.brightness == Brightness.dark
        ? Color.lerp(pigment, scheme.surface, .38)!
        : pigment;
  }

  final Color sky;
  final List<(Color, Path)> layers;
  factory IslandScene.parse(dynamic data) {
    if (data is! Map ||
        data.keys.any(
          (k) => !const {
            'sky',
            'shapes',
            'from',
            'darkSky',
            'footer',
            'darkFooter',
            'tint',
            'motion',
          }.contains(k),
        ) ||
        data['shapes'] is! List) {
      throw const FormatException();
    }
    final shapes = data['shapes'] as List;
    if (shapes.isEmpty || shapes.length > 160) throw const FormatException();
    final layers = <(Color, Path)>[];
    for (final shape in shapes) {
      if (shape is! List || shape.length < 5 || shape.length > 130) {
        throw const FormatException();
      }
      final path = _filledPath(shape);
      layers.add((_color(shape[1]), path));
    }
    final from = data['from'] ?? '00:00';
    final tint = data['tint'] ?? .18;
    if (from is! String ||
        !RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(from) ||
        tint is! num ||
        !tint.isFinite ||
        tint < 0 ||
        tint > 1) {
      throw const FormatException();
    }
    final m = data['motion'];
    ({int layer, Offset delta, Duration duration})? motion;
    if (m != null) {
      if (m is! Map || m.length != 4) throw const FormatException();
      final layer = m['layer'],
          dx = m['dx'],
          dy = m['dy'],
          seconds = m['seconds'];
      if (layer is! int ||
          layer < 0 ||
          layer >= layers.length ||
          dx is! num ||
          dy is! num ||
          dx.abs() > 36 ||
          dy.abs() > 36 ||
          seconds is! num ||
          seconds < 2 ||
          seconds > 60) {
        throw const FormatException();
      }
      motion = (
        layer: layer,
        delta: Offset(dx.toDouble(), dy.toDouble()),
        duration: Duration(milliseconds: (seconds * 1000).round()),
      );
    }
    Color? optional(String k) => data[k] == null ? null : _color(data[k]);
    return IslandScene._(
      _color(data['sky']),
      layers,
      from: int.parse(from.substring(0, 2)) * 60 + int.parse(from.substring(3)),
      darkSky: optional('darkSky'),
      footer: optional('footer'),
      darkFooter: optional('darkFooter'),
      tint: tint.toDouble(),
      motion: motion,
    );
  }
}

class IslandPainter extends CustomPainter {
  IslandPainter(this.scene, [this.scheme, this.animation])
    : super(repaint: animation);
  final ColorScheme? scheme;
  final Animation<double>? animation;
  final IslandScene scene;
  late final _paints = [
    for (final group in scene._drawings)
      [
        for (final (fill, _, width) in group.shapes)
          fill.paint(scene, scheme, width),
      ],
  ];
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 360, size.height / 100);
    for (final (i, group) in scene._drawings.indexed) {
      group.draw(canvas, _paints[i], animation?.value ?? scene.poster);
    }
    if (scene.layers.isEmpty) {
      canvas.restore();
      return;
    }
    final paint = Paint();
    for (final (i, (color, path)) in scene.layers.indexed) {
      final m = scene.motion;
      if (m != null && i == m.layer) {
        final offset =
            m.delta * Curves.easeInOut.transform(animation?.value ?? 0);
        canvas.save();
        canvas.translate(offset.dx, offset.dy);
      }
      canvas.drawPath(
        path,
        paint..color = scheme == null ? color : scene.ink(color, scheme!),
      );
      if (i == m?.layer) canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(IslandPainter old) =>
      scene != old.scene || scheme != old.scheme || animation != old.animation;
}

class IslandArtwork extends StatefulWidget {
  const IslandArtwork(this.scene, {super.key});
  final IslandScene scene;
  @override
  State<IslandArtwork> createState() => _ArtworkState();
}

class _ArtworkState extends State<IslandArtwork>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this);
  @override
  void didUpdateWidget(IslandArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scene != widget.scene) {
      _clock.reset();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.scene.animationDuration;
    final animate =
        duration != null &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (animate) {
      if (!_clock.isAnimating || _clock.duration != duration) {
        _clock.duration = duration;
        _clock.repeat(reverse: widget.scene.motion != null);
      }
    } else if (_clock.isAnimating) {
      _clock.stop();
    }
    return RepaintBoundary(
      child: CustomPaint(
        painter: IslandPainter(
          widget.scene,
          Theme.of(context).colorScheme,
          animate ? _clock : null,
        ),
      ),
    );
  }
}

class IslandSchedule {
  const IslandSchedule(
    this.file,
    this.start,
    this.calendar,
    this.repeat,
    this.enabled,
  );
  final DesignFile file;
  final DateTime start;
  final CivilCalendar calendar;
  final String repeat;
  final bool enabled;
  IslandSchedule toggle(bool value) =>
      IslandSchedule(file, start, calendar, repeat, value);
  IslandTiming? get timing => repeat == 'file' ? file.timing : null;
  Iterable<int> changes(DateTime day) sync* {
    if (!enabled) return;
    final schedule = timing;
    if (schedule == null) {
      if (file.timeSlots.length > 1 && on(dayOnly(day)) != null) {
        yield* file.timeSlots;
      }
      return;
    }
    final edges = schedule.boundaries(day).toList();
    yield* edges;
    if (edges.isEmpty || file.timeSlots.length < 2) return;
    // Artwork inside a file can change independently of its schedule.
    // Ignore those changes outside the event or when it pins one scene.
    for (final minute in file.timeSlots) {
      final at = DateTime(
        day.year,
        day.month,
        day.day,
        minute ~/ 60,
        minute % 60,
      );
      final active = schedule.match(at);
      if (active != null && active.scene == null) yield minute;
    }
  }

  IslandScene? on(DateTime date) {
    if (!enabled || dayOnly(date).isBefore(start)) return null;
    final match = timing?.match(date);
    if (repeat == 'file' && match == null) return null;
    if (match?.scene case final index?) return file.scenes[index - 1];
    final effective = match?.day ?? date;
    final target = calendar.parts(start);
    final d = calendar.parts(effective);
    if (repeat == 'once' && start != dayOnly(date)) return null;
    if (repeat == 'yearly' &&
        (d.day != target.day || d.month != target.month)) {
      return null;
    }
    final step = switch (timing?.repeat ?? repeat) {
      'daily' => daysBetween(start, effective),
      'weekly' => (daysBetween(start, effective) + start.weekday - 1) ~/ 7,
      'dates' => timing!.dateIndices[effective]!,
      _ => d.year - target.year,
    };
    final minutes = date.hour * 60 + date.minute;
    final starts = file.timeSlots;
    final slot = starts.lastWhere(
      (v) => v <= minutes,
      orElse: () => starts.last,
    );
    final variants = file.slots[slot]!;
    return variants[step % variants.length];
  }

  String encode() => jsonEncode([
    file.json,
    start.toIso8601String(),
    calendar.name,
    repeat,
    enabled,
  ]);
  factory IslandSchedule.decode(String s) {
    final list = jsonDecode(s);
    final file = DesignFile.parse(list[0]);
    if (file.theme ||
        ![
          'once',
          'yearly',
          'daily',
          if (file.timing != null) 'file',
        ].contains(list[3])) {
      throw const FormatException();
    }
    return IslandSchedule(
      file,
      DateTime.parse(list[1]),
      CivilCalendar.values.byName(list[2]),
      list[3],
      list[4],
    );
  }
}
