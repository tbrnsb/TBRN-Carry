import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/island.dart';
import '../providers/settings_provider.dart';
import '../screens/overview/festival_art.dart';
import '../screens/overview/festival_calendar.dart';
import '../screens/overview/fieldbook_cover.dart';
import '../utils/civil_calendar.dart';

/// Only the illustration goes into the bitmap. Amounts and labels are drawn at
/// launcher resolution, so resizing or turning on privacy never stretches text.
class IslandFrame {
  IslandFrame(
    this.day,
    this.scheme,
    SettingsProvider settings,
    Iterable<String> events,
  ) {
    scenery = settings.landscapeOn(day);
    final active = settings.scenesFor(day, events).firstOrNull;
    event = active is Occasion ? active : null;
    schedule = active is IslandSchedule ? active : null;
    scene = schedule?.on(day);
    caption = active is IslandSchedule ? active.file.name : event?.label;
    second = event != null && settings.artB(event!, day);
  }
  IslandFrame.plain(this.day, this.scheme) {
    event = null;
    scene = null;
    caption = null;
    second = false;
  }
  String scenery = 'mountains';
  final DateTime day;
  final ColorScheme scheme;
  late final Occasion? event;
  late final String? caption;
  IslandSchedule? schedule;
  late final IslandScene? scene;
  late final bool second;
  late final sky = FieldbookCover.paper(scheme, event, second, scene);
  late final ink = FieldbookCover.lettering(scheme, event, second, scene);
  late final ridge =
      scene?.footerFor(scheme) ?? FieldbookCover.silhouette(scheme);
  late final weekday = DateFormat.E().format(day);
  late final month = CivilCalendar.display.range(day, year: false);
  late final date = CivilCalendar.display.format(day, year: false);
  late final number = CivilCalendar.display.parts(day).day.toString();
  late final painter = scene != null
      ? IslandPainter(scene!, scheme)
      : event != null
      ? stillArt(event!, second, sky, ridge)
      : PassPainter(
          sky,
          ridge,
          scheme.tertiary,
          scenery: scenery,
          hour: day.hour,
        );
  bool get followsClock =>
      scene == null && event == null && scenery != 'mountains';
  // A holiday replaces the backdrop. Valley has just two lighting states.
  // Share their bitmaps even when the default landscape rotates each day.
  late final key = (
    scheme,
    scene,
    event,
    second,
    scene == null && event == null ? scenery : null,
    !followsClock
        ? null
        : scenery == 'valley'
        ? PassPainter.isNight(day.hour)
        : day.hour,
  );

  Future<String> png() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(2);
    painter.paint(canvas, const Size(360, 100));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(720, 200);
      try {
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        return base64Encode(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}

class IslandForecast {
  final _cache = <Object, String>{};
  Future<Map<String, Object>> build(
    DateTime now,
    ColorScheme scheme,
    SettingsProvider settings,
    Iterable<String> Function(DateTime) events,
    String? amount,
  ) async {
    final days = <String, Object>{};
    final art = <String>[];
    final indices = <Object, int>{};
    Future<Map<String, int>> artwork(IslandFrame f) async {
      if (!indices.containsKey(f.key)) {
        indices[f.key] = art.length;
        art.add(_cache[f.key] ??= await f.png());
      }
      return {
        'sky': f.sky.toARGB32(),
        'ink': f.ink.toARGB32(),
        'art': indices[f.key]!,
      };
    }

    for (var i = 0; i < 8; i++) {
      final day = i == 0 ? now : shiftDay(now, i);
      final f = IslandFrame(
        day,
        settings.islandScheme(scheme, widget: true),
        settings,
        events(day),
      );
      final changes = settings.sceneChanges(day);
      if (changes.isNotEmpty && changes.first > 0) changes.insert(0, 0);
      final variants = <Map<String, Object>>[];
      final frames = <int, IslandFrame>{};
      IslandFrame at(int minute) {
        final time = DateTime(
          day.year,
          day.month,
          day.day,
          minute ~/ 60,
          minute % 60,
        );
        return IslandFrame(time, f.scheme, settings, events(time));
      }

      // Keep the imported timetable intact. In the gaps, the ordinary
      // landscape still needs its own sunrise, midday and evening frames.
      if (changes.length <= 24) {
        for (final minute in changes) {
          frames[minute] = at(minute);
        }
        if (f.followsClock ||
            (changes.isNotEmpty && f.scenery != 'mountains')) {
          for (final minute in const [
            0,
            PassPainter.sunriseHour * 60,
            720,
            PassPainter.sunsetHour * 60,
          ]) {
            if (frames.containsKey(minute)) continue;
            final frame = at(minute);
            if (frame.followsClock) frames[minute] = frame;
          }
          if (frames.length > 24) {
            frames.removeWhere((minute, _) => !changes.contains(minute));
          }
        }
      }

      // Check the full day before painting. Discarded partial timetables
      // mustn't use up the image budget for the remaining days.
      var current = f;
      final keys = {
        ...indices.keys,
        for (final frame in frames.values) frame.key,
      };
      if (frames.length > 1 && keys.length <= 24) {
        for (final start in frames.keys.toList()..sort()) {
          final other = frames[start]!;
          // Reuse Android's current slot for the fallback instead of
          // encoding another bitmap at the current hour.
          if (start <= day.hour * 60 + day.minute) current = other;
          variants.add({
            'from': start,
            ...await artwork(other),
            if (amount != null) 'caption': other.caption ?? '',
          });
        }
      }
      days[day.toIso8601String().substring(0, 10)] = {
        ...await artwork(current),
        if (variants.isNotEmpty) 'slots': variants,
        'date': f.date,
        'number': f.number,
        'month': f.month,
        'weekday': f.weekday,
        if (amount != null && f.caption != null) 'caption': f.caption!,
        if (amount != null && CivilCalendar.display.sameMonth(day, now))
          'amount': amount,
      };
    }
    // A phone that has been offline from the app for longer than the
    // forecast gets undated artwork, never a stale festival or balance.
    final plain = IslandFrame.plain(
      now,
      settings.islandScheme(scheme, widget: true),
    );
    if (!indices.containsKey(plain.key)) {
      indices[plain.key] = art.length;
      art.add(_cache[plain.key] ??= await plain.png());
    }
    _cache.removeWhere((key, _) => !indices.containsKey(key));
    return {
      'days': days,
      'art': art,
      'plain': {
        'art': indices[plain.key]!,
        'sky': plain.sky.toARGB32(),
        'ink': plain.ink.toARGB32(),
      },
    };
  }
}

class IslandTile extends StatelessWidget {
  const IslandTile({
    super.key,
    required this.frame,
    this.also = '',
    this.amountLabel = 'Monthly net',
    required this.amount,
    required this.radius,
  });
  final IslandFrame frame;
  final String? amount;
  final String also, amountLabel;
  final double radius;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final w = box.maxWidth, h = box.maxHeight;
      final pad = math.min(16.0, math.min(w, h) * .1);
      final small = w < 116 || h < 95;
      final showAmount = amount != null && w >= 100 && h >= 82;
      final strip = w / h > 2.25;
      final tall = h > w * 1.3 && h >= 135;
      final artLeft = strip ? w * (showAmount ? .45 : .31) : 0.0;
      final artHeight = strip
          ? math.min((w - artLeft) / 3.6, h)
          : math.min(w / 2.4, h * (showAmount ? .53 : .61));
      final artWidth = math.max(w - artLeft, artHeight * 3.6);
      final date = w < 86 ? frame.number : frame.date;
      final line = !small && w > 220 && amount != null && frame.caption != null
          ? '$date   ·   ${frame.caption}'
          : date;
      Widget text(String s, double size, FontWeight weight) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          s,
          maxLines: 1,
          style: TextStyle(
            fontSize: size,
            height: 1.16,
            color: frame.ink,
            fontWeight: weight,
          ),
        ),
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: frame.sky,
          child: Stack(
            children: [
              Positioned(
                bottom: 0,
                left: artLeft,
                right: 0,
                height: artHeight,
                child: ClipRRect(
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(strip ? 16 : 0),
                  ),
                  child: OverflowBox(
                    minWidth: artWidth,
                    maxWidth: artWidth,
                    child: CustomPaint(
                      size: Size(artWidth, artHeight),
                      painter: frame.painter,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: pad,
                right: strip ? w - artLeft + pad : pad,
                top: pad * .5,
                bottom: strip ? 0 : artHeight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (tall) ...[
                      Flexible(
                        flex: 2,
                        child: text(frame.weekday, 17, FontWeight.w600),
                      ),
                      Flexible(
                        flex: 5,
                        child: text(frame.number, 48, FontWeight.w800),
                      ),
                      Flexible(
                        flex: 2,
                        child: text(frame.month, 16, FontWeight.w600),
                      ),
                    ] else
                      Flexible(
                        flex: showAmount ? 2 : 3,
                        child: text(
                          line,
                          showAmount ? 16 : 26,
                          FontWeight.w700,
                        ),
                      ),
                    if (showAmount) ...[
                      Flexible(
                        flex: 4,
                        child: text(amount!, 32, FontWeight.w800),
                      ),
                      if (h >= 144)
                        Flexible(
                          flex: 2,
                          child: text(
                            also.isNotEmpty ? also : amountLabel,
                            13,
                            FontWeight.w500,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
