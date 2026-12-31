import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/theme/design_roles.dart';

/// Draws the home-widget charts without a widget tree.
///
/// `fl_chart` needs a laid-out tree, a `BuildContext` and an animation ticker;
/// none of those exist when the app is refreshing a widget from a provider
/// change. These are plain `Canvas` calls, so they work in the app process, in a
/// test, and inside a background isolate if one is ever added.
class ChartImageRenderer {
  ChartImageRenderer._();

  /// A donut of [values], one [colours] entry each, on [background].
  ///
  /// The image is opaque: a PNG with a transparent background looks black in
  /// some launchers and shows through whatever is behind the widget in others.
  static Future<Uint8List> renderDonut({
    required List<double> values,
    required List<Color> colours,
    required Color background,
    int size = 160,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final side = size.toDouble();
    canvas.drawRect(
      Rect.fromLTWH(0, 0, side, side),
      Paint()..color = background,
    );

    final centre = Offset(side / 2, side / 2);
    final radius = side / 2 - 8;
    final stroke = radius * 0.34;
    final ring = Rect.fromCircle(center: centre, radius: radius - stroke / 2);

    final total = values.fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) {
      // A month with nothing in it still needs the shape of a donut, or the
      // widget looks broken rather than empty.
      canvas.drawArc(
        ring,
        0,
        math.pi * 2,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = Color.lerp(
            background,
            colours.firstOrNull ?? background,
            0.25,
          )!,
      );
    } else {
      var start = -math.pi / 2;
      for (var i = 0; i < values.length; i++) {
        if (values[i] <= 0) continue;
        final sweep = math.pi * 2 * values[i] / total;
        // A hair of background between slices so two similar colours do not
        // merge into one arc.
        final gap = values.length > 1 ? 0.02 : 0.0;
        canvas.drawArc(
          ring,
          start + gap,
          math.max(0, sweep - gap * 2),
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke
            ..strokeCap = StrokeCap.butt
            ..color = colours[i],
        );
        start += sweep;
      }
    }

    return _encode(recorder, size, size);
  }

  /// A running-balance line for [points], oldest first.
  static Future<Uint8List> renderSparkline({
    required List<double> points,
    required Color colour,
    required Color background,
    int width = 360,
    int height = 96,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble();
    final h = height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);

    const padding = 10.0;
    if (points.isEmpty) {
      canvas.drawLine(
        Offset(padding, h / 2),
        Offset(w - padding, h / 2),
        Paint()
          ..color = colour.withValues(alpha: 0.4)
          ..strokeWidth = 2,
      );
    } else {
      final rawMin = points.reduce(math.min);
      final rawMax = points.reduce(math.max);
      // A flat line has no range to normalise against. Give it a symmetric one
      // AND skip the filled area: a path with zero height is a degenerate fill,
      // and the point is to draw a line through the middle, not a band at the
      // bottom.
      final flat = (rawMax - rawMin).abs() < 0.0001;
      final minValue = flat ? rawMin - 0.5 : rawMin;
      final maxValue = flat ? rawMax + 0.5 : rawMax;
      final range = maxValue - minValue;
      final step = points.length == 1
          ? 0.0
          : (w - padding * 2) / (points.length - 1);

      Offset at(int index) {
        final x = padding + step * index;
        final y =
            h -
            padding -
            ((points[index] - minValue) / range) * (h - padding * 2);
        return Offset(x, y);
      }

      final line = Path()..moveTo(at(0).dx, at(0).dy);
      for (var i = 1; i < points.length; i++) {
        line.lineTo(at(i).dx, at(i).dy);
      }

      if (!flat) {
        final area = Path.from(line)
          ..lineTo(at(points.length - 1).dx, h - padding)
          ..lineTo(at(0).dx, h - padding)
          ..close();
        canvas.drawPath(area, Paint()..color = colour.withValues(alpha: 0.14));
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = colour
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    return _encode(recorder, width, height);
  }

  /// Seven activity bars, oldest first: a filled pill in [accent] on a day with
  /// any entry, a dashed outline on a quiet day.
  ///
  /// The 4x2 card renders 132x20 dp (396x60 at 3x) with no letters; the 4x4
  /// renders 300x34 dp (900x102 at 3x) with an M T W T F S S row beneath the
  /// bars. [background] should be the card's 8% mood tint, so the bitmap has no
  /// seam against the tile.
  static Future<Uint8List> renderNudgeActivity({
    required List<double> values,
    required Color accent,
    required Color foreground,
    required Color background,
    int width = 396,
    int height = 60,
    bool showLetters = false,
    Color? letterColor,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble();
    final h = height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);

    const count = 7;
    final scale = w / (showLetters ? 300.0 : 132.0);
    final gap = (showLetters ? 8.0 : 5.0) * scale;
    final slot = (w - gap * (count - 1)) / count;
    final radius = Radius.circular((showLetters ? 8.0 : 5.0) * scale);

    final letterSize = 11.0 * scale;
    final letterHeight = showLetters ? letterSize * 1.2 : 0.0;
    final base = h - letterHeight;

    for (var i = 0; i < count; i++) {
      final active = i < values.length && values[i] > 0;
      final barHeight = active ? base : base * 0.18;
      final left = i * (slot + gap);
      final rect = Rect.fromLTWH(left, base - barHeight, slot, barHeight);
      if (active) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, radius),
          Paint()..color = accent,
        );
      } else {
        _drawDashedRoundRect(
          canvas,
          rect,
          radius,
          Paint()
            ..color = foreground.withValues(alpha: 0.55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5 * scale,
        );
      }
    }

    if (showLetters) {
      const letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
      final ink = letterColor ?? foreground;
      for (var i = 0; i < count; i++) {
        _paintText(
          canvas,
          letters[i],
          TextStyle(
            color: ink,
            fontSize: letterSize,
            fontFamily: 'Bricolage',
            fontWeight: FontWeight.w500,
          ),
          Offset(i * (slot + gap), base + (letterHeight - letterSize) / 2),
          maxWidth: slot,
          align: TextAlign.center,
        );
      }
    }

    return _encode(recorder, width, height);
  }

  /// A coin with one of the five faces, in [colour] on transparency.
  ///
  /// Mirrors the HTML's 40-unit viewBox: circle plus two eyes and a mouth.
  static Future<Uint8List> renderNudgeCoin({
    required NudgeMood mood,
    required Color colour,
    int size = 192,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final side = size.toDouble();
    final scale = side / 40;
    canvas.scale(scale, scale);

    final stroke = Paint()
      ..color = colour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawCircle(const Offset(20, 20), 18, stroke);

    final face = Path();
    switch (mood) {
      case NudgeMood.good:
        face
          ..moveTo(13, 24)
          ..quadraticBezierTo(20, 31, 27, 24)
          ..moveTo(14, 15)
          ..lineTo(14, 17)
          ..moveTo(26, 15)
          ..lineTo(26, 17);
      case NudgeMood.calm:
        face
          ..moveTo(14, 26)
          ..lineTo(26, 26)
          ..moveTo(14, 15)
          ..lineTo(14, 17)
          ..moveTo(26, 15)
          ..lineTo(26, 17);
      case NudgeMood.warn:
        face
          ..moveTo(11, 15)
          ..lineTo(18, 15)
          ..moveTo(23, 15)
          ..lineTo(30, 15)
          ..moveTo(13, 28)
          ..quadraticBezierTo(20, 25, 27, 28);
      case NudgeMood.bad:
        face
          ..moveTo(13, 29)
          ..quadraticBezierTo(20, 22, 27, 29)
          ..moveTo(13, 15)
          ..lineTo(13, 17)
          ..moveTo(27, 15)
          ..lineTo(27, 17);
      case NudgeMood.sleep:
        face
          ..moveTo(11, 16)
          ..lineTo(17, 16)
          ..moveTo(23, 16)
          ..lineTo(29, 16)
          ..moveTo(17, 27)
          ..lineTo(23, 27);
    }
    canvas.drawPath(face, stroke);

    return _encode(recorder, size, size);
  }

  /// The Graph widget's ranked page: total, then one coloured bar per
  /// category, largest first. At the large size the All/Expenses/Income pill
  /// row is drawn here too, because a RemoteViews page cannot tint a rounded
  /// pill per theme and a PNG can.
  static Future<Uint8List> renderGraphRank({
    required List<String> labels,
    required List<double> amounts,
    required List<Color> colours,
    required double total,
    required Color background,
    required Color text,
    required Color sub,
    required Color line,
    required Color primary,
    required Color onPrimary,
    required String Function(double) formatMoney,
    required bool hideAmounts,
    bool showFilter = false,
    String selectedFilter = 'all',
    int width = 876,
    int height = 138,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble();
    final h = height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);

    var top = h * 0.03;
    final scale = h / 138; // 1.0 at the 4x2 body, 4.13 at the 4x4 body.
    if (showFilter) {
      top += _drawFilterPills(
        canvas,
        width: w,
        top: top,
        scale: scale,
        selected: selectedFilter,
        primary: primary,
        onPrimary: onPrimary,
        line: line,
        sub: sub,
      );
    }

    final count = amounts.length.clamp(1, 4);
    final rowsHeight = h - top - h * 0.04;
    // The total line is a caption, not a row: at the short 4x2 body it is the
    // first thing to go, so the bars keep their height.
    final showTotal = rowsHeight > 150;
    final totalHeight = showTotal ? rowsHeight * 0.18 : 0.0;
    final rowHeight = (rowsHeight - totalHeight) / count;
    final labelWidth = w * 0.17;
    final amountWidth = w * 0.27;
    final barLeft = w * 0.02 + labelWidth + w * 0.02;
    final barRight = w - w * 0.02 - amountWidth - w * 0.02;
    final barWidth = (barRight - barLeft).clamp(1.0, w);
    final barHeight = math.max(3.0, h * 0.014);

    if (showTotal) {
      _paintText(
        canvas,
        'Total',
        _font(sub, 13 * scale),
        Offset(w * 0.02, top),
        maxWidth: w * 0.5,
      );
      _paintText(
        canvas,
        hideAmounts ? '••••' : formatMoney(total),
        _font(text, 13 * scale, weight: FontWeight.w600),
        Offset(0, top),
        maxWidth: w - w * 0.02,
        align: TextAlign.right,
      );
      top += totalHeight;
    }

    final maxAmount = amounts.isEmpty ? 0.0 : amounts.reduce(math.max);
    for (var i = 0; i < count; i++) {
      final amount = i < amounts.length ? amounts[i] : 0.0;
      final label = i < labels.length ? labels[i] : '';
      final colour = i < colours.length ? colours[i] : sub;
      final centreY = top + rowHeight * (i + 0.5);
      _paintText(
        canvas,
        label,
        _font(text, 12 * scale),
        Offset(w * 0.02, centreY - 12 * scale * 0.7),
        maxWidth: labelWidth,
      );

      final track = Rect.fromLTWH(
        barLeft,
        centreY - barHeight / 2,
        barWidth,
        barHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(track, Radius.circular(barHeight / 2)),
        Paint()..color = line,
      );
      if (maxAmount > 0 && amount > 0) {
        final fraction = (amount / maxAmount).clamp(0.0, 1.0);
        final fill = Rect.fromLTWH(
          barLeft,
          centreY - barHeight / 2,
          math.max(barHeight, barWidth * fraction),
          barHeight,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(fill, Radius.circular(barHeight / 2)),
          Paint()..color = colour,
        );
      }

      final percent = total > 0 ? (amount / total * 100).round() : 0;
      final value = hideAmounts ? '••••' : formatMoney(amount);
      final valueWidth = amountWidth * 0.62;
      _paintText(
        canvas,
        '$percent%',
        _font(sub, 11 * scale),
        Offset(w - w * 0.02 - amountWidth, centreY - 11 * scale * 0.7),
        maxWidth: amountWidth * 0.34,
        align: TextAlign.right,
      );
      _paintText(
        canvas,
        value,
        _font(text, 12 * scale, weight: FontWeight.w600),
        Offset(w - w * 0.02 - valueWidth, centreY - 12 * scale * 0.7),
        maxWidth: valueWidth,
        align: TextAlign.right,
      );
    }

    return _encode(recorder, width, height);
  }

  /// In and out per day as thin paired bars, oldest first. Both series start
  /// at the page's zero baseline; out is the data colour, in the sub colour,
  /// matching the app's legend.
  static Future<Uint8List> renderGraphDaily({
    required List<double> income,
    required List<double> expenses,
    required Color background,
    required Color line,
    required Color sub,
    required Color data,
    required Color primary,
    required Color onPrimary,
    required String Function(double) formatMoney,
    required bool hideAmounts,
    bool showFilter = false,
    String selectedFilter = 'all',
    int width = 876,
    int height = 138,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble();
    final h = height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);

    final scale = h / 138;
    var pillsBottom = h * 0.02;
    if (showFilter) {
      pillsBottom += _drawFilterPills(
        canvas,
        width: w,
        top: pillsBottom,
        scale: scale,
        selected: selectedFilter,
        primary: primary,
        onPrimary: onPrimary,
        line: line,
        sub: sub,
      );
    }

    final count = math.max(income.length, expenses.length);
    if (count == 0) {
      canvas.drawLine(
        Offset(0, h * 0.9),
        Offset(w, h * 0.9),
        Paint()..color = line,
      );
      return _encode(recorder, width, height);
    }

    final chartTop = math.max(pillsBottom, h * 0.16);
    final baseline = h * 0.9;
    final peak = [0.0, ...income, ...expenses].reduce(math.max);
    final usable = peak > 0 ? baseline - chartTop : 0.0;
    final slot = w / count;
    final barWidth = math.max(1.5, slot * 0.29);

    for (var i = 0; i < count; i++) {
      final inValue = i < income.length ? income[i] : 0.0;
      final outValue = i < expenses.length ? expenses[i] : 0.0;
      if (inValue > 0 && peak > 0) {
        final barHeight = usable * (inValue / peak);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              i * slot + slot * 0.18,
              baseline - barHeight,
              barWidth,
              barHeight,
            ),
            const Radius.circular(1.5),
          ),
          Paint()..color = sub,
        );
      }
      if (outValue > 0 && peak > 0) {
        final barHeight = usable * (outValue / peak);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(
              i * slot + slot * 0.52,
              baseline - barHeight,
              barWidth,
              barHeight,
            ),
            const Radius.circular(1.5),
          ),
          Paint()..color = data,
        );
      }
    }

    canvas.drawLine(
      Offset(0, baseline),
      Offset(w, baseline),
      Paint()
        ..color = line
        ..strokeWidth = math.max(1, scale),
    );

    if (peak > 0 && h > 150) {
      _paintText(
        canvas,
        hideAmounts ? '••••' : formatMoney(peak),
        _font(sub, 11 * scale),
        // Below the filter row when there is one, so the two do not overlap.
        Offset(0, showFilter ? chartTop : chartTop * 0.35),
        maxWidth: w - 2 * scale,
        align: TextAlign.right,
      );
    }

    return _encode(recorder, width, height);
  }

  /// The running balance as one line with a dot on today. The domain includes
  /// zero, so the page's axis starts at 0 and a balance that crosses it reads
  /// as a crossing.
  static Future<Uint8List> renderGraphBalance({
    required List<double> values,
    required Color background,
    required Color line,
    required Color data,
    required Color sub,
    required Color primary,
    required Color onPrimary,
    bool showFilter = false,
    String selectedFilter = 'all',
    int width = 876,
    int height = 138,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble();
    final h = height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);

    final scale = h / 138;
    var top = 8 * scale;
    if (showFilter) {
      top += _drawFilterPills(
        canvas,
        width: w,
        top: h * 0.02,
        scale: scale,
        selected: selectedFilter,
        primary: primary,
        onPrimary: onPrimary,
        line: line,
        sub: sub,
      );
    }
    final left = 6 * scale;
    final right = w - 6 * scale;
    final bottom = h - 8 * scale;

    double low = 0;
    double high = 0;
    if (values.isNotEmpty) {
      low = values.reduce(math.min);
      high = values.reduce(math.max);
      if (low > 0) low = 0;
      if (high < 0) high = 0;
    }
    if ((high - low).abs() < 0.0001) high = low + 1;

    double yFor(double value) =>
        bottom - (value - low) / (high - low) * (bottom - top);

    final zeroY = yFor(0);
    if (low < 0 && zeroY >= top && zeroY <= bottom) {
      canvas.drawLine(
        Offset(left, zeroY),
        Offset(right, zeroY),
        Paint()
          ..color = line
          ..strokeWidth = math.max(1, scale),
      );
    }

    if (values.length > 1) {
      final step = (right - left) / (values.length - 1);
      final path = Path()..moveTo(left, yFor(values.first));
      for (var i = 1; i < values.length; i++) {
        path.lineTo(left + step * i, yFor(values[i]));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = data
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(2, 2.4 * scale)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      final x = left + step * (values.length - 1);
      final y = yFor(values.last);
      canvas.drawCircle(
        Offset(x, y),
        math.max(3, 4 * scale),
        Paint()..color = data,
      );
    } else if (values.length == 1) {
      canvas.drawCircle(
        Offset((left + right) / 2, yFor(values.first)),
        math.max(3, 4 * scale),
        Paint()..color = data,
      );
    }

    canvas.drawLine(
      Offset(left, bottom),
      Offset(right, bottom),
      Paint()
        ..color = line
        ..strokeWidth = math.max(1, scale),
    );

    return _encode(recorder, width, height);
  }

  /// Spending by day as the app's calendar heatmap: seven columns, five rows
  /// at the short 4x2 body and six at 4x4. Levels are the quartiles of the
  /// month's non-zero days, drawn on the same ramp as [HeatmapCard].
  static Future<Uint8List> renderGraphHeatmap({
    required List<double> values,
    required int firstWeekday,
    required int daysInMonth,
    required Color background,
    required Color surface2,
    required Color data,
    required Color line,
    required Color sub,
    required Color text,
    required Color primary,
    required Color onPrimary,
    required String Function(double) formatMoney,
    required bool hideAmounts,
    bool showFilter = false,
    String selectedFilter = 'all',
    int width = 876,
    int height = 138,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final w = width.toDouble();
    final h = height.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = background);

    final scale = h / 138;
    final large = h >= 300;
    final rows = large ? 6 : 5;
    final gap = math.max(2.0, 4 * scale);

    var top = large ? h * 0.08 : h * 0.03;
    var bottom = h * 0.03;
    if (showFilter) {
      top += _drawFilterPills(
        canvas,
        width: w,
        top: h * 0.02,
        scale: scale,
        selected: selectedFilter,
        primary: primary,
        onPrimary: onPrimary,
        line: line,
        sub: sub,
      );
    }
    if (large) {
      // The weekday initials and the heaviest-day footnote are chrome; at the
      // short body they are dropped rather than clipped.
      final letters = const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
      final cellWidth = (w - gap * 6) / 7;
      for (var column = 0; column < 7; column++) {
        _paintText(
          canvas,
          letters[column],
          _font(sub, 11 * scale),
          Offset(column * (cellWidth + gap), top),
          maxWidth: cellWidth,
          align: TextAlign.center,
        );
      }
      top += 11 * scale * 1.5;
      bottom += 13 * scale * 1.8;
    }

    final double cell = math
        .min((w - gap * 6) / 7, (h - top - bottom - gap * (rows - 1)) / rows)
        .toDouble();
    final gridWidth = cell * 7 + gap * 6;
    final gridLeft = (w - gridWidth) / 2;
    final radius = math.max(2.0, cell * 0.22);

    double level1 = 0;
    double level2 = 0;
    double level3 = 0;
    final nonZero = [
      for (final value in values)
        if (value > 0) value,
    ]..sort();
    if (nonZero.isNotEmpty) {
      level3 = _percentile(nonZero, 0.75);
      level2 = _percentile(nonZero, 0.50);
      level1 = _percentile(nonZero, 0.25);
    }

    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < 7; column++) {
        final index = row * 7 + column;
        final day = index - firstWeekday + 1;
        final inside = day >= 1 && day <= daysInMonth;
        final value = inside && day <= values.length ? values[day - 1] : 0.0;
        final level = _heatLevel(value, nonZero, level1, level2, level3);
        final fill = level == 0
            ? surface2
            : Color.lerp(
                background,
                data,
                <double>[0, 0.22, 0.45, 0.72, 1.0][level],
              )!;
        final rect = Rect.fromLTWH(
          gridLeft + column.toDouble() * (cell + gap),
          top + row.toDouble() * (cell + gap),
          cell,
          cell,
        );
        if (!inside) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(radius)),
            Paint()
              ..color = line
              ..style = PaintingStyle.stroke
              ..strokeWidth = math.max(1, scale),
          );
          continue;
        }
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius)),
          Paint()..color = fill,
        );
        if (cell >= 12 * scale) {
          _paintText(
            canvas,
            '$day',
            _font(_inkFor(fill, text), 10 * scale),
            Offset(rect.left, rect.center.dy - 10 * scale * 0.6),
            maxWidth: cell,
            align: TextAlign.center,
          );
        }
      }
    }

    if (large) {
      final heaviest = nonZero.isEmpty ? 0.0 : nonZero.last;
      _paintText(
        canvas,
        hideAmounts
            ? 'Heaviest day ••••'
            : 'Heaviest day ${formatMoney(heaviest)}',
        _font(sub, 12 * scale),
        Offset(0, h - 12 * scale * 1.6),
        maxWidth: w,
      );
    }

    return _encode(recorder, width, height);
  }

  static int _heatLevel(
    double value,
    List<double> nonZero,
    double q1,
    double q2,
    double q3,
  ) {
    if (value <= 0 || nonZero.isEmpty) return 0;
    if (nonZero.length == 1 || value >= nonZero.last) return 4;
    if (value > q3) return 4;
    if (value > q2) return 3;
    if (value > q1) return 2;
    return 1;
  }

  static double _percentile(List<double> sorted, double p) {
    if (sorted.isEmpty) return 0;
    if (sorted.length == 1) return sorted.first;
    final position = (sorted.length - 1) * p;
    final lower = position.floor();
    final upper = position.ceil();
    if (lower == upper) return sorted[lower];
    final fraction = position - lower;
    return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction;
  }

  /// The ink for a heat cell at 4.5:1, from the page's own inks.
  static Color _inkFor(Color fill, Color text) {
    bool readable(Color ink) {
      final a = ink.computeLuminance();
      final b = fill.computeLuminance();
      final lighter = math.max(a, b);
      final darker = math.min(a, b);
      return (lighter + 0.05) / (darker + 0.05) >= 4.5;
    }

    if (readable(text)) return text;
    return readable(DesignRoles.pureWhite)
        ? DesignRoles.pureWhite
        : DesignRoles.pureBlack;
  }

  /// The All/Expenses/Income pills. Returns the vertical space consumed.
  static double _drawFilterPills(
    Canvas canvas, {
    required double width,
    required double top,
    required double scale,
    required String selected,
    required Color primary,
    required Color onPrimary,
    required Color line,
    required Color sub,
  }) {
    const labels = ['All', 'Expenses', 'Income'];
    final height = 16 * scale;
    final gap = 6 * scale;
    var x = 0.0;
    for (final label in labels) {
      final isSelected = label.toLowerCase() == selected.toLowerCase();
      final textWidth = 15.0 * scale + label.length * 5.4 * scale;
      final rect = Rect.fromLTWH(x, top, textWidth, height);
      final radius = Radius.circular(height / 2);
      if (isSelected) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, radius),
          Paint()..color = primary,
        );
      } else {
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, radius),
          Paint()
            ..color = line
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1, scale),
        );
      }
      _paintText(
        canvas,
        label,
        _font(
          isSelected ? onPrimary : sub,
          11 * scale,
          weight: isSelected ? FontWeight.w600 : FontWeight.w500,
        ),
        Offset(x, top + (height - 11 * scale * 1.2) / 2),
        maxWidth: textWidth,
        align: TextAlign.center,
      );
      x += textWidth + gap;
    }
    return height + 6 * scale;
  }

  static TextStyle _font(
    Color colour,
    double size, {
    FontWeight weight = FontWeight.w500,
  }) {
    final weightValue = weight == FontWeight.w600 ? 600.0 : 500.0;
    return TextStyle(
      color: colour,
      fontSize: size,
      fontFamily: 'Bricolage',
      fontWeight: weight,
      fontVariations: [FontVariation('wght', weightValue)],
      height: 1.2,
    );
  }

  static void _paintText(
    Canvas canvas,
    String text,
    TextStyle style,
    Offset at, {
    required double maxWidth,
    TextAlign align = TextAlign.left,
  }) {
    if (text.isEmpty || maxWidth <= 0) return;
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth);
    final dx = switch (align) {
      TextAlign.center => at.dx + (maxWidth - painter.width) / 2,
      TextAlign.right => at.dx + maxWidth - painter.width,
      _ => at.dx,
    };
    painter.paint(canvas, Offset(dx, at.dy));
    painter.dispose();
  }

  static void _drawDashedRoundRect(
    Canvas canvas,
    Rect rect,
    Radius radius,
    Paint paint,
  ) {
    final path = Path()..addRRect(RRect.fromRectAndRadius(rect, radius));
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      const dash = 5.0;
      const gap = 4.0;
      while (distance < metric.length) {
        final end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  static Future<Uint8List> _encode(
    ui.PictureRecorder recorder,
    int width,
    int height,
  ) async {
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) {
      throw StateError('Could not encode the widget chart as PNG');
    }
    return bytes.buffer.asUint8List();
  }
}

/// Parses the `#AARRGGBB` strings the snapshot stores.
Color homeWidgetColor(String hex) {
  final value = hex.startsWith('#') ? hex.substring(1) : hex;
  return Color(int.parse(value, radix: 16));
}
