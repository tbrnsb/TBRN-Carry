// Test-only artifact generator for the "When it changed" heatmap page.
//
// This is NOT a golden comparison. It pumps the real TransactionChartArea at a
// 412x915 phone surface, opens the When tab and the Heatmap pager dot, then
// writes the rendered RepaintBoundary to a PNG with RenderRepaintBoundary's
// toImage/toByteData. Run it with:
//
//   flutter test test/heatmap_page_shot_test.dart \
//     --dart-define=HEATMAP_STAGE=before
//
// The stage name only selects the output folder and the file prefix, so the
// same generator produces the before and after evidence for the fill-page fix.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/category_bar.dart';
import 'package:daily_companion/widgets/spend_trend_cards.dart' show DayTotal;
import 'package:daily_companion/widgets/transaction_chart_area.dart';

import 'test_viewports.dart';

/// Review artifacts, not assertions: skipped in the normal suite so the full
/// test run does not overwrite the before/after evidence or starve timing
/// tests. Run explicitly with `flutter test --run-skipped <file>`.
void _artifactTest(String description, WidgetTesterCallback callback) {
  testWidgets(
    description,
    callback,
    // Review artifact generator; run with --run-skipped.
    skip: true,
  );
}

/// Each capture stage has its own directory under build/tbrn-polish.
const String _stage = String.fromEnvironment(
  'HEATMAP_STAGE',
  defaultValue: 'before',
);
final String _outDir = 'build/tbrn-polish/heatmap/$_stage';

/// One invented month: November 2026, 30 days and six week-rows.
///
/// Deterministic invented amounts, a handful of quiet days, and no real place
/// names anywhere in the review data.
List<DayTotal> _november2026() {
  const expenses = <int, double>{
    2: 640,
    4: 1250,
    6: 180,
    7: 3200,
    11: 90,
    13: 760,
    15: 415,
    18: 2200,
    21: 128,
    23: 540,
    26: 980,
    29: 1500,
    30: 75,
  };
  return [
    for (var day = 1; day <= 30; day++)
      DayTotal(
        date: DateTime(2026, 11, day),
        income: day == 1 ? 18000 : (day == 15 ? 4000 : 0),
        expenses: expenses[day] ?? 0,
      ),
  ];
}

CategoryMeta _meta(String id, String name, IconData icon, Color color) =>
    CategoryMeta(id: id, name: name, icon: icon, color: color, popularity: 1);

List<CategoryBarSegment> _expenseSegments() => [
  CategoryBarSegment(
    meta: _meta(
      'demo-groceries',
      'Groceries',
      Icons.shopping_basket_outlined,
      const Color(0xFF6B7F6B),
    ),
    amount: 2400,
  ),
  CategoryBarSegment(
    meta: _meta(
      'demo-transit',
      'Commute',
      Icons.directions_bus_outlined,
      const Color(0xFF5B6C8F),
    ),
    amount: 1320,
  ),
  CategoryBarSegment(
    meta: _meta(
      'demo-home',
      'Household',
      Icons.chair_outlined,
      const Color(0xFF8A6A5B),
    ),
    amount: 860,
  ),
];

List<CategoryBarSegment> _incomeSegments() => [
  CategoryBarSegment(
    meta: _meta(
      'demo-salary',
      'Salary',
      Icons.work_outline,
      const Color(0xFF4F7A63),
    ),
    amount: 18000,
  ),
  CategoryBarSegment(
    meta: _meta(
      'demo-extra',
      'Side work',
      Icons.draw_outlined,
      const Color(0xFF75648F),
    ),
    amount: 4000,
  ),
];

Widget _app(ThemeData theme, GlobalKey boundaryKey) {
  return RepaintBoundary(
    key: boundaryKey,
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      home: Scaffold(
        body: SafeArea(
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: TransactionChartArea(
              expenseSegments: _expenseSegments(),
              incomeSegments: _incomeSegments(),
              currencySymbol: 'Rs. ',
              dailyTotals: _november2026(),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _writePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: 1.0);
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  expect(image.width, 412, reason: '$name is not 412 wide');
  expect(image.height, 915, reason: '$name is not 915 tall');
  final file = File('$_outDir/$name');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
  expect(file.existsSync(), isTrue, reason: '$name was not written');
  // ignore: avoid_print
  print('wrote ${file.path} (${image.width}x${image.height})');
}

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

  tearDown(TransactionChartArea.resetLastTab);

  for (final (variant, theme) in [
    ('dark', AppTheme.darkFor(AppPalette.solitude)),
    ('light', AppTheme.lightFor(AppPalette.solitude)),
  ]) {
    for (final scale in [1.0, 1.6]) {
      _artifactTest('writes the $variant ${scale}x heatmap page', (
        tester,
      ) async {
        usePhoneLayout(tester, const Size(412, 915));
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        TransactionChartArea.resetLastTab();

        final boundaryKey = GlobalKey();
        await tester.pumpWidget(_app(theme, boundaryKey));
        await _settle(tester);

        // Open the time-series tab, then the Heatmap page (dot 2, page 3).
        await tester.tap(find.text('When it changed'));
        await _settle(tester);
        await tester.tap(find.byKey(const ValueKey('chart-dot-2')));
        await _settle(tester);

        expect(tester.takeException(), isNull);
        await _writePng(
          tester,
          boundaryKey,
          '$_stage-$variant-${scale == 1.0 ? '1x' : '1.6x'}.png',
        );
      });
    }
  }
}
