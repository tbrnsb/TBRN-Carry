import 'dart:io';
import 'dart:ui' as ui;

import 'package:daily_companion/models/widget_style.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/widgets/at_a_glance.dart';
import 'package:flutter/rendering.dart';
import 'package:daily_companion/services/commute_analysis.dart';
import 'package:daily_companion/models/commute.dart';
import 'package:daily_companion/widgets/planning_widget_preview.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/widget_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

// Render the Android system picker from the same sample cards as the
// gallery. Run explicitly with --dart-define=LAUNCHER_PREVIEWS=true.
Future<void> launcherPreview(
  WidgetTester tester,
  LauncherCard kind,
  Widget tile,
) async {
  if (!const bool.fromEnvironment('LAUNCHER_PREVIEWS')) return;
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      theme: const WidgetStyle().forCard(AppTheme.light(), kind),
      home: Scaffold(
        body: Center(
          child: RepaintBoundary(key: key, child: tile),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await File(
      'android/app/src/main/res/drawable-nodpi/widget_preview_${kind.name}.png',
    ).writeAsBytes(png!.buffer.asUint8List());
  });
}

Widget overviewSample(WidgetMiniatureSize size) => Builder(
  builder: (context) {
    final settings = SettingsProvider();
    final scheme = settings.islandScheme(
      Theme.of(context).colorScheme,
      widget: true,
    );
    return SizedBox(
      width: size.columns * 80.0,
      height: size.rows * 80.0,
      child: IslandTile(
        radius: 18,
        frame: IslandFrame(DateTime(2026, 4, 14), scheme, settings, const []),
        amount: 'Rs. 53,990.00',
      ),
    );
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await loader.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  for (final kind in WidgetMiniatureKind.values) {
    testWidgets('${kind.name} footprint matrix golden', (tester) async {
      const board = ValueKey('board');
      await tester.binding.setSurfaceSize(const Size(840, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkFor(AppPalette.everforest),
          home: Scaffold(
            body: RepaintBoundary(
              key: board,
              child: Column(
                children: [
                  for (var row = 1; row <= 4; row++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 8,
                        children: [
                          for (final size in WidgetMiniatureSize.values.where(
                            (size) => size.rows == row,
                          ))
                            if (kind == WidgetMiniatureKind.overview)
                              overviewSample(size)
                            else
                              WidgetMiniature(kind: kind, size: size),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(board),
        matchesGoldenFile('goldens/widgets_v7/${kind.name}.png'),
      );
      final size = kind == WidgetMiniatureKind.graph
          ? WidgetMiniatureSize.fourByTwo
          : WidgetMiniatureSize.twoByTwo;
      await launcherPreview(
        tester,
        LauncherCard.values.byName(kind.name),
        kind == WidgetMiniatureKind.overview
            ? overviewSample(size)
            : WidgetMiniature(kind: kind, size: size),
      );
    });
  }
  for (final budget in [true, false]) {
    testWidgets('${budget ? 'budget' : 'commute'} footprint matrix golden', (
      tester,
    ) async {
      const board = ValueKey('board');
      await tester.binding.setSurfaceSize(const Size(840, 840));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkFor(AppPalette.everforest),
          home: Scaffold(
            body: RepaintBoundary(
              key: board,
              child: Column(
                children: [
                  for (var row = 1; row <= 4; row++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 8,
                        children: [
                          for (final size in WidgetMiniatureSize.values.where(
                            (size) => size.rows == row,
                          ))
                            if (budget)
                              PlanningWidgetPreview.budget(
                                plan: const {
                                  'everyday': 15300.0,
                                  'unit': 'NPR',
                                  'until': '2027-01-01',
                                  'bills': 2450.0,
                                  'savings': 3500.0,
                                  'used': 57,
                                  'categories': [
                                    {'name': 'Food', 'left': 4500.0},
                                    {'name': 'Travel', 'left': -75.5},
                                    {'name': 'Shopping', 'left': 0.0},
                                    {'name': 'Family', 'left': 200.0},
                                  ],
                                },
                                size: size,
                                now: DateTime(2026, 12, 21),
                              )
                            else
                              PlanningWidgetPreview.commute(
                                prediction: const CommutePrediction(
                                  typical: Duration(minutes: 24),
                                  fastest: Duration(minutes: 16),
                                  previous: Duration(minutes: 22),
                                  usualDwell: Duration.zero,
                                  count: 4,
                                ),
                                route: CommuteRoute(
                                  originId: 'home',
                                  destinationId: 'college',
                                  originName: 'Home',
                                  destinationName: 'College',
                                  method: CommuteMethod.bicycle,
                                ),
                                size: size,
                              ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await expectLater(
        find.byKey(board),
        matchesGoldenFile(
          'goldens/widgets_v7/${budget ? 'budget' : 'commute'}.png',
        ),
      );
      final sample = find.byWidgetPredicate(
        (w) =>
            w is PlanningWidgetPreview &&
            w.size.columns == 3 &&
            w.size.rows == 3,
      );
      await launcherPreview(
        tester,
        budget ? LauncherCard.budget : LauncherCard.commute,
        tester.widget<PlanningWidgetPreview>(sample),
      );
    });
  }
}
