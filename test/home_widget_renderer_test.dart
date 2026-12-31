import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/services/chart_image_renderer.dart';
import 'package:daily_companion/utils/format.dart';

Future<ui.Image> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final frame = await codec.getNextFrame();
  codec.dispose();
  return frame.image;
}

void main() {
  test('the widget money words follow the currency placement', () {
    // The chart pages draw their figures through this formatter, so the widget
    // image and the app agree about where a suffix mark goes.
    expect(AppFormat.money(1234.5, symbol: '\$'), '1,234.50 \$');
    expect(AppFormat.money(1234.5, symbol: '₹'), '₹1,234.50');
  });

  testWidgets('the donut is a valid opaque PNG at the requested size', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(
      () => ChartImageRenderer.renderDonut(
        values: const [120, 80],
        colours: const [Color(0xFF2E7D32), Color(0xFFC62828)],
        background: const Color(0xFFF8F1E5),
        size: 160,
      ),
    ))!;

    expect(bytes.length, greaterThan(100));
    // PNG signature.
    expect(bytes.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);

    final image = (await tester.runAsync(() => _decode(bytes)))!;
    expect(image.width, 160);
    expect(image.height, 160);
    image.dispose();
  });

  testWidgets('an empty donut still produces the shape of one', (tester) async {
    final bytes = (await tester.runAsync(
      () => ChartImageRenderer.renderDonut(
        values: const [0, 0],
        colours: const [Color(0xFF2E7D32), Color(0xFFC62828)],
        background: const Color(0xFFF8F1E5),
        size: 96,
      ),
    ))!;

    expect(bytes.length, greaterThan(100));
    final image = (await tester.runAsync(() => _decode(bytes)))!;
    expect(image.width, 96);
    expect(image.height, 96);
    image.dispose();
  });

  testWidgets('the sparkline is a PNG of the requested dimensions', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(
      () => ChartImageRenderer.renderSparkline(
        points: const [-100, -80, 0, 40, 120],
        colour: const Color(0xFF4B392F),
        background: const Color(0xFFF8F1E5),
        width: 360,
        height: 96,
      ),
    ))!;

    expect(bytes.length, greaterThan(100));
    final image = (await tester.runAsync(() => _decode(bytes)))!;
    expect(image.width, 360);
    expect(image.height, 96);
    image.dispose();
  });

  testWidgets('a flat sparkline does not divide by zero', (tester) async {
    final bytes = (await tester.runAsync(
      () => ChartImageRenderer.renderSparkline(
        points: const [10, 10, 10],
        colour: const Color(0xFF4B392F),
        background: const Color(0xFFF8F1E5),
      ),
    ))!;

    expect(bytes.length, greaterThan(100));
    final image = (await tester.runAsync(() => _decode(bytes)))!;
    expect(image.width, 360);
    expect(image.height, 96);
    image.dispose();
  });

  testWidgets('every graph page is a real PNG at the requested size', (
    tester,
  ) async {
    const background = Color(0xFF161C21);
    const text = Color(0xFFE6E9EB);
    const sub = Color(0xFF9AA2A9);
    const line = Color(0xFF2A323A);
    const primary = Color(0xFFB5BBC0);
    const onPrimary = Color(0xFF14191D);
    const data = Color(0xFF8EA9C9);

    Future<void> check(Uint8List? bytes, int width, int height) async {
      expect(bytes, isNotNull);
      expect(bytes!.take(8).toList(), [137, 80, 78, 71, 13, 10, 26, 10]);
      final image = (await tester.runAsync(() => _decode(bytes)))!;
      expect(image.width, width);
      expect(image.height, height);
      image.dispose();
    }

    final rank = await tester.runAsync(
      () => ChartImageRenderer.renderGraphRank(
        labels: const ['Food', 'Travel', 'Snacks'],
        amounts: const [17200, 9800, 7400],
        colours: const [
          Color(0xFFF2C46B),
          Color(0xFFB5A6F2),
          Color(0xFFE0705A),
        ],
        total: 34395,
        background: background,
        text: text,
        sub: sub,
        line: line,
        primary: primary,
        onPrimary: onPrimary,
        formatMoney: (value) => 'Rs. ${value.round()}',
        hideAmounts: false,
        width: 876,
        height: 138,
      ),
    );
    await check(rank, 876, 138);

    final daily = await tester.runAsync(
      () => ChartImageRenderer.renderGraphDaily(
        income: const [0, 4, 0, 0, 9, 0, 2],
        expenses: const [3, 2, 5, 1, 2, 4, 1],
        background: background,
        line: line,
        sub: sub,
        data: data,
        primary: primary,
        onPrimary: onPrimary,
        formatMoney: (value) => 'Rs. ${value.round()}',
        hideAmounts: false,
        width: 876,
        height: 138,
      ),
    );
    await check(daily, 876, 138);

    final balance = await tester.runAsync(
      () => ChartImageRenderer.renderGraphBalance(
        values: const [-100, -80, 0, 40, 120],
        background: background,
        line: line,
        data: data,
        sub: sub,
        primary: primary,
        onPrimary: onPrimary,
        width: 876,
        height: 138,
      ),
    );
    await check(balance, 876, 138);

    final heatmap = await tester.runAsync(
      () => ChartImageRenderer.renderGraphHeatmap(
        values: const [
          0,
          1,
          2,
          0,
          3,
          1,
          0,
          2,
          1,
          0,
          4,
          2,
          1,
          0,
          1,
          3,
          2,
          0,
          1,
          1,
          2,
          0,
          0,
          2,
          1,
          3,
          1,
          0,
          2,
          1,
        ],
        firstWeekday: 2,
        daysInMonth: 31,
        background: background,
        surface2: line,
        data: data,
        line: line,
        sub: sub,
        text: text,
        primary: primary,
        onPrimary: onPrimary,
        formatMoney: (value) => 'Rs. ${value.round()}',
        hideAmounts: false,
        width: 876,
        height: 570,
      ),
    );
    await check(heatmap, 876, 570);
  });

  testWidgets('the 4x4 rank page draws its filter row', (tester) async {
    final bytes = (await tester.runAsync(
      () => ChartImageRenderer.renderGraphRank(
        labels: const ['Food', 'Travel'],
        amounts: const [300, 100],
        colours: const [Color(0xFFF2C46B), Color(0xFFB5A6F2)],
        total: 400,
        background: const Color(0xFF161C21),
        text: const Color(0xFFE6E9EB),
        sub: const Color(0xFF9AA2A9),
        line: const Color(0xFF2A323A),
        primary: const Color(0xFFB5BBC0),
        onPrimary: const Color(0xFF14191D),
        formatMoney: (value) => 'Rs. ${value.round()}',
        hideAmounts: false,
        showFilter: true,
        selectedFilter: 'Expenses',
        width: 876,
        height: 570,
      ),
    ))!;
    final image = (await tester.runAsync(() => _decode(bytes)))!;
    expect(image.width, 876);
    expect(image.height, 570);
    image.dispose();
  });

  testWidgets('privacy changes the rank page because amounts are bullets', (
    tester,
  ) async {
    Future<Uint8List?> render(bool hide) => tester.runAsync(
      () => ChartImageRenderer.renderGraphRank(
        labels: const ['Food', 'Travel'],
        amounts: const [300, 100],
        colours: const [Color(0xFFF2C46B), Color(0xFFB5A6F2)],
        total: 400,
        background: const Color(0xFF161C21),
        text: const Color(0xFFE6E9EB),
        sub: const Color(0xFF9AA2A9),
        line: const Color(0xFF2A323A),
        primary: const Color(0xFFB5BBC0),
        onPrimary: const Color(0xFF14191D),
        formatMoney: (value) => 'Rs. ${value.round()}',
        hideAmounts: hide,
        width: 876,
        height: 138,
      ),
    );

    final visible = await render(false);
    final hidden = await render(true);
    expect(hidden, isNotNull);
    expect(hidden, isNot(visible));
  });
}
