import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Decorative vectors only. The app always supplies place details and icons.
/// All coordinates use a 360 by 200 page, independent of device pixel ratio.
class PlaceCardDesign {
  PlaceCardDesign._(
    this.name,
    this.paper,
    this.nightPaper,
    this.layers,
    this.json,
  );

  // Load the bundled designs only when a place first needs them. The
  // exported examples are the assets, so a previous import has the same ID.
  static final Future<List<PlaceCardDesign>> bundled = Future.wait(
    ['Stillwater', 'Switchbacks', 'Ginkgo'].map(
      (name) async => PlaceCardDesign.parse(
        await rootBundle.loadString('examples/$name.card.json'),
      ),
    ),
  );

  static const storageKey = 'place_card_library';
  static const maxBytes = 32768;
  static const maxCards = 32;
  final String name, json;
  final Color? paper, nightPaper;
  final List<CardDrawing> layers;
  late final id = 'card:${sha256.convert(utf8.encode(json))}';

  static List<PlaceCardDesign> readLibrary(List<String> raw) {
    if (raw.length > maxCards) {
      throw const FormatException('Too many place cards.');
    }
    final items = raw.map(PlaceCardDesign.parse).toList(growable: false);
    if (items.map((e) => e.name.toLowerCase()).toSet().length != items.length) {
      throw const FormatException('Duplicate card name.');
    }
    return items;
  }

  factory PlaceCardDesign.parse(String raw) {
    if (raw.length > maxBytes || utf8.encode(raw).length > maxBytes) {
      throw const FormatException('Use a JSON file under 32 KB.');
    }
    dynamic value;
    try {
      value = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Check the JSON syntax in your card file.');
    }
    if (value is! Map<String, dynamic> ||
        value['type'] != 'place-card' ||
        value['version'] != 1 ||
        value.keys.any(
          (k) => !const {
            'version',
            'type',
            'name',
            'paper',
            'nightPaper',
            'layers',
          }.contains(k),
        )) {
      throw const FormatException(
        'Choose a TBRN Carry place card. Use the card prompt for the format.',
      );
    }
    final name = value['name'];
    if (name is! String ||
        name.trim().isEmpty ||
        name.length > 40 ||
        RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]').hasMatch(name)) {
      throw const FormatException(
        'Give the card a name of 1 to 40 characters.',
      );
    }
    final drawings = value['layers'];
    if (drawings is! List || drawings.isEmpty || drawings.length > 24) {
      throw const FormatException('Use 1 to 24 drawing layers.');
    }
    final paper = value.containsKey('paper') ? _hex(value['paper']) : null;
    final night = value.containsKey('nightPaper')
        ? _hex(value['nightPaper'])
        : null;
    final layers = <CardDrawing>[];
    for (final layer in drawings) {
      layers.add(CardDrawing._read(layer));
    }
    value['name'] = name.trim();
    final json = jsonEncode(value);
    if (utf8.encode(json).length > maxBytes) {
      throw const FormatException('Simplify the drawing to fit in 32 KB.');
    }
    return PlaceCardDesign._(
      name.trim(),
      paper,
      night,
      List.unmodifiable(layers),
      json,
    );
  }
}

Color _hex(Object? value) {
  if (value is! String || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(value)) {
    throw const FormatException('Write colours like #20474A.');
  }
  return Color(0xff000000 | int.parse(value.substring(1), radix: 16));
}

/// Paths are parsed once when a file is opened, never in an animation frame.
class CardDrawing {
  CardDrawing._(this.path, this.color, this.width);
  final Path path;
  final Color? color;
  final double width;

  factory CardDrawing._read(Object? data) {
    if (data is! Map<String, dynamic> ||
        data.keys.any(
          (k) => !const {'path', 'circle', 'color', 'stroke'}.contains(k),
        ) ||
        data.containsKey('path') == data.containsKey('circle')) {
      throw const FormatException('Each layer needs one path or one circle.');
    }
    double number(Object? n, [double min = -720, double max = 720]) {
      if (n is! num || !n.isFinite || n < min || n > max) {
        throw const FormatException('A size or coordinate is out of range.');
      }
      return n.toDouble();
    }

    final shape = Path();
    if (data.containsKey('circle')) {
      final v = data['circle'];
      if (v is! List || v.length != 3) {
        throw const FormatException('Use [x, y, radius] for a circle.');
      }
      shape.addOval(
        Rect.fromCircle(
          center: Offset(number(v[0]), number(v[1])),
          radius: number(v[2], .1),
        ),
      );
    } else {
      final commands = data['path'];
      if (commands is! List || commands.length < 2 || commands.length > 64) {
        throw const FormatException('A path needs 2 to 64 commands.');
      }
      const counts = {'M': 2, 'L': 2, 'Q': 4, 'C': 6, 'Z': 0};
      for (var i = 0; i < commands.length; i++) {
        final op = commands[i];
        if (op is! List ||
            op.isEmpty ||
            counts[op.first] != op.length - 1 ||
            (i == 0 && op.first != 'M')) {
          throw const FormatException(
            'Begin with M and check each path command.',
          );
        }
        double n(int index) => number(op[index]);
        switch (op.first) {
          case 'M':
            shape.moveTo(n(1), n(2));
          case 'L':
            shape.lineTo(n(1), n(2));
          case 'Q':
            shape.quadraticBezierTo(n(1), n(2), n(3), n(4));
          case 'C':
            shape.cubicTo(n(1), n(2), n(3), n(4), n(5), n(6));
          case 'Z':
            shape.close();
        }
      }
    }
    return CardDrawing._(
      shape,
      !data.containsKey('color') || data['color'] == 'ink'
          ? null
          : _hex(data['color']),
      data.containsKey('stroke') ? number(data['stroke'], .5, 32) : 0,
    );
  }
}

const placeCardPrompt = '''Make a downloadable my-place.card.json for TBRN Carry. Output only valid UTF-8 JSON under 32 KB. Here is a working example.
{"type":"place-card","version":1,"name":"After rain","paper":"#214F51","nightPaper":"#182F38","layers":[{"circle":[272,45,25],"color":"#FFD282"},{"path":[["M",96,193],["C",192,88,264,184,366,70]],"stroke":3},{"path":[["M",110,216],["C",218,113,264,203,366,98]],"stroke":2}]}
Design a fresh, minimal drawing for my brief on a 360 by 200 canvas. Place the main motif around x=255 y=110. Keep the left half quiet for the app's place details and the top right clear for the place icon. Work with a strong silhouette and precise curves. No lettering or location data.
Name 1 to 40 characters. Omit paper and nightPaper to follow the app theme or use #RRGGBB. Use 1 to 24 layers in paint order. Each layer has either circle:[x,y,radius] or path with 2 to 64 commands. Start with ["M",x,y]. Then use ["L",x,y], ["Q",cx,cy,x,y], ["C",cx1,cy1,cx2,cy2,x,y] or ["Z"]. Coordinates between -720 and 720. Optional color is "ink" for automatic contrast or #RRGGBB. Optional stroke is a number from 0.5 to 32. Omit stroke for a solid fill. The app adjusts the strength of the finished drawing. No scripts, URLs or extra keys.
My brief follows. ''';
