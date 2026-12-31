// Skipped artifact generator: one PNG strip per chart draw-in, plus the
// header underline and ledger filter pill that were already captured.
//
// Run with:
//   flutter test --run-skipped test/design_final_motion_shot_test.dart
//
// Writes build/tbrn-polish/design-final/motion/ at 412px wide:
//   underline-{0,60,120,180,240}.png   header underline slide
//   pill-{0,60,120,180,240}.png        All/Expenses/Income indicator slide
//   bars-{0,60,...,360}.png            Expenses bar grow, 30ms row stagger
//   donut-{0,60,...,360}.png           Income ring sweep
//   balance-{0,60,...,360}.png         Running-balance line draw
//   heatmap-{0,48,...,240}.png         Heatmap cell diagonal fade
// The GIF is assembled by the mastermind.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/expense_category_meta.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/breakdown_pager.dart';
import 'package:daily_companion/widgets/category_bar.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';
import 'package:daily_companion/widgets/slide_segmented.dart';
import 'package:daily_companion/widgets/sliding_underline_tabs.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart';

const String _outDir = 'build/tbrn-polish/design-final/motion';

Widget _host(Widget control, {double height = 48}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.dark(),
  home: Scaffold(
    backgroundColor: Colors.black,
    body: Center(
      child: Container(
        width: 412,
        height: height,
        color: const Color(0xFF0F1418),
        child: control,
      ),
    ),
  ),
);

/// Captures one frame at 1:1 and returns the PNG bytes, so a test can prove
/// that the first and last frames of a strip really differ.
Future<List<int>> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name, {
  required int expectedHeight,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: 1.0);
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  expect(image.width, 412);
  expect(image.height, expectedHeight);
  final png = bytes!.buffer.asUint8List();
  // A real frame carries text, grid fills and the chart; a blank widget would
  // compress to a few hundred bytes.
  expect(png.length, greaterThan(800), reason: '$name looks blank');
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(png);
  // ignore: avoid_print
  print('wrote ${file.path}');
  image.dispose();
  return png;
}

/// The three invented expense categories the bar strip grows.
List<CategoryBarSegment> get _expenseSegments => [
  for (var i = 0; i < 3; i++)
    CategoryBarSegment(
      meta: CategoryRegistry.expenseCategories()[i],
      amount: 1200.0 - i * 300,
    ),
];

/// The three invented income categories the ring strip sweeps.
List<CategoryBarSegment> get _incomeSegments => [
  for (var i = 0; i < 3; i++)
    CategoryBarSegment(
      meta: CategoryRegistry.incomeCategories()[i],
      amount: 5000.0 - i * 1200,
    ),
];

/// A month with a saw-tooth balance so the line has shape to draw.
List<DayTotal> get _monthDays => [
  for (var day = 1; day <= 19; day++)
    DayTotal(
      date: DateTime(2026, 11, day),
      income: day == 1 ? 24000 : 0,
      expenses: 900 + (day % 4) * 350,
    ),
];

void main() {
  setUpAll(() async {
    Directory(_outDir).createSync(recursive: true);
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  testWidgets('writes underline motion frames', (tester) async {
    tester.view.physicalSize = const Size(412, 120);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var selected = 0;
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: _host(
          StatefulBuilder(
            builder: (context, setState) => SlidingUnderlineTabs(
              labels: const ['Where it went', 'When it changed'],
              selectedIndex: selected,
              tabKeys: const [
                ValueKey('motion-tab-0'),
                ValueKey('motion-tab-1'),
              ],
              onChanged: (index) => setState(() => selected = index),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('motion-tab-1')));
    var elapsed = 0;
    await tester.pump();
    await _capture(tester, boundaryKey, 'underline-0', expectedHeight: 120);
    for (final step in [60, 60, 60, 60]) {
      await tester.pump(Duration(milliseconds: step));
      elapsed += step;
      await _capture(
        tester,
        boundaryKey,
        'underline-$elapsed',
        expectedHeight: 120,
      );
    }
  }, skip: true);

  testWidgets('writes filter pill motion frames', (tester) async {
    tester.view.physicalSize = const Size(412, 120);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    var selected = 0;
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: _host(
          StatefulBuilder(
            builder: (context, setState) => SlideSegmented(
              labels: const ['All', 'Expenses', 'Income'],
              selectedIndex: selected,
              height: 48,
              labelSize: 14,
              outerRadius: 16,
              indicatorRadius: 12,
              segmentKeys: const [
                ValueKey('motion-seg-0'),
                ValueKey('motion-seg-1'),
                ValueKey('motion-seg-2'),
              ],
              onChanged: (index) => setState(() => selected = index),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('motion-seg-2')));
    var elapsed = 0;
    await tester.pump();
    await _capture(tester, boundaryKey, 'pill-0', expectedHeight: 120);
    for (final step in [60, 60, 60, 60]) {
      await tester.pump(Duration(milliseconds: step));
      elapsed += step;
      await _capture(tester, boundaryKey, 'pill-$elapsed', expectedHeight: 120);
    }
  }, skip: true);

  testWidgets('writes expense bar grow frames', (tester) async {
    // heightForPage(3 categories, bar view, 1.0) = 48 + 3*44 + 44.
    const height = 224;
    tester.view.physicalSize = Size(412, height.toDouble());
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: _host(
          BreakdownPager(
            expenseSegments: _expenseSegments,
            incomeSegments: _incomeSegments,
            currencySymbol: 'Rs. ',
            showTitle: false,
            contentHeight: height.toDouble(),
          ),
          height: height.toDouble(),
        ),
      ),
    );

    var elapsed = 0;
    await _capture(tester, boundaryKey, 'bars-0', expectedHeight: height);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      elapsed += 60;
      await _capture(
        tester,
        boundaryKey,
        'bars-$elapsed',
        expectedHeight: height,
      );
    }
    // The strip is only proof if the bars actually moved between frames.
    expect(
      File('$_outDir/bars-0.png').readAsBytesSync(),
      isNot(equals(File('$_outDir/bars-360.png').readAsBytesSync())),
      reason: 'the bar strip did not change between 0ms and 360ms',
    );
  }, skip: true);

  testWidgets('writes income donut sweep frames', (tester) async {
    // heightForPage(3 categories, donut view, 1.0) = 48 + max(150, 90) + 44.
    const height = 242;
    tester.view.physicalSize = Size(412, height.toDouble());
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: _host(
          BreakdownPager(
            expenseSegments: _expenseSegments,
            incomeSegments: _incomeSegments,
            currencySymbol: 'Rs. ',
            showTitle: false,
            contentHeight: height.toDouble(),
          ),
          height: height.toDouble(),
        ),
      ),
    );
    await tester.pump();

    // Expenses opens first; Income builds the ring, whose sweep starts with it.
    await tester.tap(find.byKey(const ValueKey('breakdown-tab-income')));
    await tester.pump();

    var elapsed = 0;
    await _capture(tester, boundaryKey, 'donut-0', expectedHeight: height);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      elapsed += 60;
      await _capture(
        tester,
        boundaryKey,
        'donut-$elapsed',
        expectedHeight: height,
      );
    }
    expect(
      File('$_outDir/donut-0.png').readAsBytesSync(),
      isNot(equals(File('$_outDir/donut-360.png').readAsBytesSync())),
      reason: 'the ring did not sweep between 0ms and 360ms',
    );
  }, skip: true);

  testWidgets('writes running balance line draw frames', (tester) async {
    // CumulativeBalanceChart.heightFor(1.0) = 214.
    const height = 214;
    tester.view.physicalSize = Size(412, height.toDouble());
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: _host(
          CumulativeBalanceChart(days: _monthDays, currencySymbol: 'Rs. '),
          height: height.toDouble(),
        ),
      ),
    );

    var elapsed = 0;
    await _capture(tester, boundaryKey, 'balance-0', expectedHeight: height);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      elapsed += 60;
      await _capture(
        tester,
        boundaryKey,
        'balance-$elapsed',
        expectedHeight: height,
      );
    }
    expect(
      File('$_outDir/balance-0.png').readAsBytesSync(),
      isNot(equals(File('$_outDir/balance-360.png').readAsBytesSync())),
      reason: 'the line did not draw between 0ms and 360ms',
    );
  }, skip: true);

  testWidgets('writes heatmap cell fade frames', (tester) async {
    // The card is width-derived; measure its height the way the page does.
    final viewHeight = HeatmapCard.heightFor(
      412,
      TextScaler.noScaling,
    ).ceilToDouble();
    tester.view.physicalSize = Size(412, viewHeight);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: _host(HeatmapCard(days: _monthDays), height: viewHeight),
      ),
    );

    var elapsed = 0;
    await _capture(
      tester,
      boundaryKey,
      'heatmap-0',
      expectedHeight: viewHeight.toInt(),
    );
    // 240ms cells with an 8ms diagonal stagger; sample to the first fade end.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 48));
      elapsed += 48;
      await _capture(
        tester,
        boundaryKey,
        'heatmap-$elapsed',
        expectedHeight: viewHeight.toInt(),
      );
    }
    expect(
      File('$_outDir/heatmap-0.png').readAsBytesSync(),
      isNot(equals(File('$_outDir/heatmap-240.png').readAsBytesSync())),
      reason: 'the heatmap did not fade in between 0ms and 240ms',
    );
  }, skip: true);
}
