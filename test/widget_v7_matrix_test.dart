import 'package:daily_companion/widgets/widget_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final loader = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await loader.load();
  });
  test('the gallery offers every width and height from 1 through 4', () {
    expect(WidgetMiniatureSize.values.map((size) => size.label).toSet(), {
      for (var width = 1; width <= 4; width++)
        for (var height = 1; height <= 4; height++) '$width×$height',
    });
  });

  for (final size in WidgetMiniatureSize.values) {
    testWidgets('graph ${size.label} cycles all pages at each text scale', (
      tester,
    ) async {
      for (final scale in [1.0, 1.3, 1.6]) {
        const subject = ValueKey('graph-subject');
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(scale),
            theme: AppTheme.dark(),
            home: Scaffold(
              body: Center(
                child: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(scale)),
                  child: WidgetMiniature(
                    key: subject,
                    kind: WidgetMiniatureKind.graph,
                    size: size,
                  ),
                ),
              ),
            ),
          ),
        );
        final small =
            size.columns == 1 ||
            size.rows == 1 ||
            (scale > 1 && size.rows == 2);
        for (var page = 0; page < 4; page++) {
          final title = size.columns == 1
              ? ['Spend', 'Daily', 'Balance', 'Days'][page]
              : size.columns >= 3 && !small
              ? [
                  'Where did it go?',
                  'Daily in / out',
                  'Running balance',
                  'Spending days',
                ][page]
              : ['Categories', 'Daily in / out', 'Balance', 'Heatmap'][page];
          expect(find.text(title), findsOneWidget);
          if (!small) expect(find.text('${page + 1} of 4'), findsOneWidget);
          await tester.tap(
            small ? find.byKey(subject) : find.byIcon(Icons.chevron_right),
          );
          await tester.pump();
          expect(
            tester.takeException(),
            isNull,
            reason: '${size.label}, $scale, page $page',
          );
        }
      }
    });
  }

  testWidgets('graph filters change categories and previous wraps to heatmap', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Center(
            child: WidgetMiniature(
              kind: WidgetMiniatureKind.graph,
              size: WidgetMiniatureSize.fourByFour,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Utilities'), findsOneWidget);
    await tester.tap(find.text('Income'));
    await tester.pump();
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Utilities'), findsNothing);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pump();
    expect(find.text('Spending days'), findsOneWidget);
    expect(find.text('4 of 4'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final kind in WidgetMiniatureKind.values) {
    for (final footprint in WidgetMiniatureSize.values) {
      testWidgets(
        '${kind.name} ${footprint.label} fits in every reference state',
        (tester) async {
          for (final cell in [72.0, 80.0, 96.0]) {
            for (final scale in [1.0, 1.3, 1.6]) {
              for (final state in WidgetPreviewState.values) {
                final preview = WidgetMiniature(
                  key: const ValueKey('subject'),
                  kind: kind,
                  size: footprint,
                  cell: cell,
                  state: state,
                  onLog: () {},
                  onOpen: () {},
                );
                await tester.pumpWidget(
                  MaterialApp(
                    theme: AppTheme.dark(),
                    home: Scaffold(
                      body: Center(
                        child: MediaQuery(
                          data: MediaQueryData(
                            textScaler: TextScaler.linear(scale),
                          ),
                          child: preview,
                        ),
                      ),
                    ),
                  ),
                );
                final context =
                    '${kind.name} ${footprint.label}, $cell dp, $scale scale, ${state.name}';
                expect(tester.takeException(), isNull, reason: context);
                final rect = tester.getRect(find.byKey(preview.key!));
                expect(
                  rect.size,
                  Size(cell * footprint.columns, cell * footprint.rows),
                  reason: context,
                );
                final leaves = find.descendant(
                  of: find.byKey(preview.key!),
                  matching: find.byWidgetPredicate(
                    (widget) =>
                        widget is Text ||
                        (widget is CustomPaint && widget.painter != null),
                  ),
                );
                final bounds = <Rect>[];
                for (final element in leaves.evaluate()) {
                  final render = element.renderObject! as RenderBox;
                  final leaf = render.localToGlobal(Offset.zero) & render.size;
                  if (leaf.isEmpty) continue;
                  expect(
                    rect.inflate(.05).intersect(leaf),
                    leaf,
                    reason: context,
                  );
                  for (final earlier in bounds) {
                    expect(
                      leaf.deflate(.05).overlaps(earlier.deflate(.05)),
                      isFalse,
                      reason: '$context: ${element.widget} intersects $earlier',
                    );
                  }
                  bounds.add(leaf);
                  if (element.widget case Text(:final data) when data != null) {
                    if ((data == 'Per day' &&
                            footprint == WidgetMiniatureSize.twoByTwo &&
                            state == WidgetPreviewState.normal &&
                            scale == 1.6) ||
                        data.contains('•••') ||
                        RegExp(r'^[0-9−][0-9.,khms ]*$').hasMatch(data)) {
                      expect(
                        (render as RenderParagraph).didExceedMaxLines,
                        isFalse,
                        reason: '$context: $data',
                      );
                    }
                  }
                }
                for (final element
                    in find
                        .descendant(
                          of: find.byKey(preview.key!),
                          matching: find.byType(InkWell),
                        )
                        .evaluate()) {
                  final render = element.renderObject! as RenderBox;
                  final hit = render.localToGlobal(Offset.zero) & render.size;
                  expect(hit.height, greaterThanOrEqualTo(44), reason: context);
                  expect(hit.width, greaterThanOrEqualTo(44), reason: context);
                  expect(
                    rect.inflate(.05).intersect(hit),
                    hit,
                    reason: context,
                  );
                }
              }
            }
          }
        },
      );
    }
  }
}
