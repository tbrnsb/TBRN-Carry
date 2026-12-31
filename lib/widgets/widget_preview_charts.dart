import 'dart:math' as math;

import 'package:flutter/material.dart';

enum WidgetMark { coinHappy, coinCalm, route, progress }

enum _Drawing { mark, bars, balance, heat, activity }

class WidgetDrawing extends CustomPainter {
  const WidgetDrawing.mark(this.mark, this.primary, {Color? line})
    : _kind = _Drawing.mark,
      line = line ?? primary,
      secondary = primary,
      values = const [],
      incoming = const [],
      maximum = null,
      labels = const [],
      format = null,
      offset = 0,
      grouped = false;
  const WidgetDrawing.bars(
    this.values,
    this.incoming,
    this.primary,
    this.secondary,
    this.line, {
    required this.grouped,
    this.maximum,
    this.labels = const [],
    this.format,
  }) : _kind = _Drawing.bars,
       mark = null,
       offset = 0;
  const WidgetDrawing.balance(
    this.values,
    this.primary,
    this.secondary,
    this.line,
    this.format,
  ) : _kind = _Drawing.balance,
      mark = null,
      grouped = false,
      offset = 0,
      labels = const [],
      incoming = const [],
      maximum = null;
  const WidgetDrawing.heat(
    this.values,
    this.offset,
    this.primary,
    this.secondary,
    this.labels,
    this.line,
  ) : _kind = _Drawing.heat,
      mark = null,
      grouped = false,
      incoming = const [],
      maximum = null,
      format = null;
  WidgetDrawing.activity(bool active, this.primary, this.line)
    : _kind = _Drawing.activity,
      mark = null,
      grouped = false,
      offset = 0,
      secondary = primary,
      values = [active ? 1 : 0],
      incoming = const [],
      maximum = null,
      labels = const [],
      format = null;

  final _Drawing _kind;
  final WidgetMark? mark;
  final Color primary;
  final Color secondary;
  final Color line;
  final List<double> values;
  final List<double> incoming;
  final double? maximum;
  final int offset;
  final bool grouped;
  final List<String> labels;
  final String Function(double)? format;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    switch (_kind) {
      case _Drawing.mark:
        _mark(canvas, size);
      case _Drawing.bars:
        _bars(canvas, size);
      case _Drawing.balance:
        _balance(canvas, size);
      case _Drawing.heat:
        _heat(canvas, size);
      case _Drawing.activity:
        _activity(canvas, size);
    }
  }

  void _mark(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (mark == WidgetMark.progress) {
      canvas.drawLine(
        Offset(15, size.height / 2),
        Offset(size.width - 15, size.height / 2),
        Paint()
          ..color = line
          ..strokeWidth = 2,
      );
      stroke.strokeWidth = 1.5;
      canvas.drawCircle(Offset(4, size.height / 2), 3.25, stroke);
      canvas.drawCircle(
        Offset(size.width - 4, size.height / 2),
        4,
        Paint()..color = primary,
      );
      return;
    }
    canvas.save();
    canvas.scale(size.width / 40, size.height / 40);
    if (mark == WidgetMark.route) {
      canvas.drawCircle(const Offset(9, 29), 4, stroke);
      canvas.drawCircle(const Offset(30, 10), 4, stroke);
      canvas.drawPath(
        Path()
          ..moveTo(13, 29)
          ..lineTo(20, 29)
          ..cubicTo(27, 29, 27, 19, 20, 19)
          ..lineTo(19, 19)
          ..cubicTo(12, 19, 12, 9, 19, 9)
          ..lineTo(26, 9),
        stroke,
      );
    } else {
      canvas.drawCircle(const Offset(20, 20), 17, stroke);
      canvas.drawLine(const Offset(14, 14), const Offset(14, 17), stroke);
      canvas.drawLine(const Offset(26, 14), const Offset(26, 17), stroke);
      if (mark == WidgetMark.coinHappy) {
        canvas.drawPath(
          Path()
            ..moveTo(13, 23)
            ..quadraticBezierTo(20, 31, 27, 23),
          stroke,
        );
      } else {
        canvas.drawLine(const Offset(14, 24), const Offset(26, 24), stroke);
      }
    }
    canvas.restore();
  }

  TextPainter _axisText(String value, Color color, {double size = 10}) =>
      TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontFamily: 'Bricolage',
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();

  void _drawAxisText(
    Canvas canvas,
    TextPainter text,
    double x,
    double y,
    double width, {
    bool centered = false,
  }) {
    final ratio = math.min(1.0, width / math.max(1, text.width));
    canvas.save();
    canvas.translate(
      centered ? x - text.width * ratio / 2 : x,
      y - text.height * ratio / 2,
    );
    canvas.scale(ratio);
    text.paint(canvas, Offset.zero);
    canvas.restore();
  }

  void _bars(Canvas canvas, Size size) {
    const gap = 6.0;
    final peak = math.max(
      1.0,
      maximum ?? [...values, ...incoming].fold<double>(0.0, math.max),
    );
    final withAxis =
        labels.isNotEmpty && size.width >= 120 && size.height >= 43;
    final peakText = _axisText(format?.call(peak) ?? peak.toString(), line);
    final axis = withAxis ? math.min(size.width * .4, peakText.width + 6) : 0.0;
    final withDates =
        labels.isNotEmpty && size.width >= 86 && size.height >= 28;
    final step = (size.width - axis + gap) / 7;
    final column = step - gap;
    final bottom = size.height - (withDates ? 15 : .5);
    final top = withAxis ? 7.0 : 0.0;
    if (column <= 0 || bottom <= top) {
      peakText.dispose();
      return;
    }
    final barWidth = math.min(27.0, column * (grouped ? .38 : .65));
    final paint = Paint();
    if (withAxis) {
      _drawAxisText(canvas, peakText, 0, 6.5, axis - 4);
      final zero = _axisText('0', line);
      _drawAxisText(canvas, zero, 0, bottom, axis - 4);
      zero.dispose();
      canvas.drawLine(
        Offset(axis, top),
        Offset(size.width, top),
        paint..color = line.withValues(alpha: .4),
      );
    }
    peakText.dispose();
    for (var index = 0; index < 7; index++) {
      final x = axis + index * step;
      canvas.drawLine(
        Offset(x, bottom),
        Offset(x + column, bottom),
        paint
          ..color = line
          ..strokeWidth = 1,
      );
      void bar(List<double> series, double center, Color color) {
        final value = index < series.length ? series[index] : 0.0;
        if (value <= 0) return;
        final tall = math.min(
          bottom - top,
          math.max(1.0, value / peak * (bottom - top)),
        );
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(center - barWidth / 2, bottom - tall, barWidth, tall),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          paint..color = color,
        );
      }

      final center = x + column / 2;
      final separation = grouped && values.isNotEmpty && incoming.isNotEmpty
          ? (barWidth + 2) / 2
          : 0.0;
      bar(values, center - separation, primary.withValues(alpha: .86));
      bar(incoming, center + separation, secondary);
      if (withDates) {
        final date = _axisText(labels[index], line);
        _drawAxisText(
          canvas,
          date,
          center,
          size.height - 6,
          column + 4,
          centered: true,
        );
        date.dispose();
      }
    }
  }

  void _balance(Canvas canvas, Size size) {
    if (values.length < 2 || size.height < 20) return;
    final low = values.reduce(math.min);
    final high = values.reduce(math.max);
    final range = high - low;
    double y(double value) => range == 0
        ? size.height / 2
        : 8 + (high - value) / range * (size.height - 16);
    final ticks = <double>[
      high,
      if (size.height >= 54 &&
          low < 0 &&
          high > 0 &&
          y(0) > 21 &&
          y(0) < size.height - 21)
        0,
      if (range != 0) low,
    ];
    final text = ticks
        .map((tick) => _axisText(format?.call(tick) ?? tick.toString(), line))
        .toList();
    final axis = math.min(
      size.width * .45,
      text.map((label) => label.width + 6).reduce(math.max),
    );
    final paint = Paint()..strokeWidth = 1;
    for (final (index, tick) in ticks.indexed) {
      _drawAxisText(canvas, text[index], 0, y(tick), axis - 4);
      text[index].dispose();
      canvas.drawLine(
        Offset(axis, y(tick)),
        Offset(size.width - 3, y(tick)),
        paint..color = line.withValues(alpha: .4),
      );
    }
    final path = Path()..moveTo(axis, y(values.first));
    for (var i = 1; i < values.length; i++) {
      path.lineTo(
        axis + i * (size.width - axis - 3) / (values.length - 1),
        y(values[i]),
      );
    }
    canvas.drawPath(
      path,
      paint
        ..color = values.last < 0 ? primary : secondary
        ..strokeWidth = 2.3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _heat(Canvas canvas, Size size) {
    final rows = (offset + values.length + 6) ~/ 7;
    if (rows <= 0) return;
    final width = (size.width - 18) / 7;
    final spacing = size.height >= 85 ? 3.0 : 2.0;
    final height = math.min(
      28.0,
      (size.height - 14 - (rows - 1) * spacing) / rows,
    );
    if (width <= 0 || height <= 0) return;
    final startY =
        (size.height - (rows * (height + spacing) - spacing) - 14) / 2 + 14;
    final peak = values.fold(0.0, math.max);
    final paint = Paint();
    const ramp = [0.0, .22, .45, .72, 1.0];
    for (final (index, day) in labels.indexed) {
      final caption = _axisText(width >= 23 ? day : day.characters.first, line);
      _drawAxisText(
        canvas,
        caption,
        index * (width + 3) + width / 2,
        startY - 8,
        width,
        centered: true,
      );
      caption.dispose();
    }
    for (final (day, value) in values.indexed) {
      final index = day + offset;
      final level = peak <= 0 || value <= 0
          ? 0
          : (value / peak * 4).ceil().clamp(1, 4);
      final fill = Color.lerp(secondary, primary, ramp[level])!;
      final x = index % 7 * (width + 3);
      final y = startY + index ~/ 7 * (height + spacing);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, width, height),
          const Radius.circular(3),
        ),
        paint..color = fill,
      );
      if (height >= 12 && width >= 13) {
        final caption = _axisText(
          '${day + 1}',
          fill.computeLuminance() > .179 ? Colors.black : Colors.white,
          size: math.min(10.0, height - 4),
        );
        _drawAxisText(
          canvas,
          caption,
          x + width / 2,
          y + height / 2,
          width,
          centered: true,
        );
        caption.dispose();
      }
    }
  }

  void _activity(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(values.first > 0 ? 0 : .5),
      const Radius.circular(5),
    );
    if (values.first > 0) {
      canvas.drawRRect(rect, Paint()..color = primary);
      return;
    }
    final paint = Paint()
      ..color = line
      ..style = PaintingStyle.stroke;
    for (final metric in (Path()..addRRect(rect)).computeMetrics()) {
      for (var point = 0.0; point < metric.length; point += 6) {
        canvas.drawPath(
          metric.extractPath(point, math.min(point + 3, metric.length)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(WidgetDrawing oldDelegate) => true;
}
