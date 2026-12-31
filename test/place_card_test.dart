import 'dart:convert';
import 'dart:io';

import 'package:daily_companion/models/place_card.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/locations/place_card_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final example = placeCardPrompt.split('\n')[1];
  String card(Map<String, Object?> changes) =>
      jsonEncode({...jsonDecode(example) as Map<String, dynamic>, ...changes});

  test(
    'offline cards have the same IDs as previously imported examples',
    () async {
      final bundled = await PlaceCardDesign.bundled;
      expect(bundled.map((d) => d.name), [
        'Stillwater',
        'Switchbacks',
        'Ginkgo',
      ]);
      for (final d in bundled) {
        final json = File('examples/${d.name}.card.json').readAsStringSync();
        expect(d.id, PlaceCardDesign.parse(json).id);
      }
    },
  );

  testWidgets('patterns move independently of text and honour reduced motion', (
    tester,
  ) async {
    const label = ValueKey('place-name');
    Widget frame(String artwork, {bool reduce = false}) => MediaQuery(
      data: MediaQueryData(disableAnimations: reduce),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: PlaceCardSurface(
            paper: Colors.black,
            ink: Colors.white,
            artwork: artwork,
            custom: null,
            mirror: false,
            strength: .24,
            child: const SizedBox(
              width: 360,
              height: 180,
              child: Text('Garden', key: label),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(frame('orbit'));
    final initial = tester.getRect(find.byKey(label));
    await tester.pumpWidget(frame('street'));
    await tester.pump(const Duration(milliseconds: 90));
    expect(find.byType(SlideTransition), findsNWidgets(2));
    expect(tester.getRect(find.byKey(label)), initial);
    await tester.pumpAndSettle();
    expect(find.byType(SlideTransition), findsOneWidget);
    await tester.pumpWidget(frame('field', reduce: true));
    expect(find.byType(SlideTransition), findsNothing);
    expect(tester.getRect(find.byKey(label)), initial);
  });

  test('the prompt and every example round-trip without changing identity', () {
    final files = Directory('examples')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.card.json'));
    final cards = PlaceCardDesign.readLibrary([
      example,
      for (final file in files) file.readAsStringSync(),
    ]);
    expect(
      cards.map((d) => d.name),
      containsAll(['Stillwater', 'Ginkgo', 'Switchbacks']),
    );
    for (final design in cards) {
      expect(PlaceCardDesign.parse(design.json).id, design.id);
      expect(design.layers, isNotEmpty);
    }
  });

  test('rejects malformed or oversized input and non-drawing data', () {
    for (final raw in [
      'null',
      '{}',
      'x' * 32769,
      example.replaceFirst('272', '1e999'),
      card({'name': '  '}),
      card({'type': 'island'}),
      card({'version': 2}),
      card({'paper': 'red'}),
      card({'script': 'alert()'}),
      card({'layers': []}),
      card({
        'layers': List.filled(25, {
          'circle': [0, 0, 1],
        }),
      }),
      for (final layer in [
        {'script': 'x'},
        {
          'path': [
            ['L', 1, 2],
            ['Z'],
          ],
        },
        {
          'path': [
            ['M', 0, 0],
            ['A', 1],
          ],
        },
        {
          'path': [
            ['M', 0, 0],
            ['C', 1, 2],
          ],
        },
        {
          'path': List.filled(65, ['M', 0, 0]),
        },
        {
          'circle': [0, 0, 1],
          'path': [],
        },
        {
          'circle': [0, 0, -1],
        },
        {
          'circle': [0, 0, 1],
          'stroke': 33,
        },
        {
          'circle': [0, 0, 1],
          'color': '#aaaa',
        },
      ])
        card({
          'layers': [layer],
        }),
    ]) {
      expect(() => PlaceCardDesign.parse(raw), throwsFormatException);
    }
    expect(
      () => PlaceCardDesign.readLibrary([example, example]),
      throwsFormatException,
    );
    expect(
      () => PlaceCardDesign.readLibrary(List.filled(33, example)),
      throwsFormatException,
    );
  });

  test('the library persists, rejects name collisions and removes only the chosen design', () async {
    final settings = SettingsProvider();
    final next = SettingsProvider();
    addTearDown(settings.dispose);
    addTearDown(next.dispose);
    await settings.load();
    final design = PlaceCardDesign.parse(example);
    final second = PlaceCardDesign.parse(card({'name': 'Another'}));
    await settings.addPlaceCard(design);
    await settings.addPlaceCard(design);
    await settings.addPlaceCard(second);
    await expectLater(
      settings.addPlaceCard(
        PlaceCardDesign.parse(card({'name': 'AFTER RAIN'})),
      ),
      throwsFormatException,
    );
    await next.load();
    expect(next.placeCards.map((c) => c.id), [second.id, design.id]);
    await next.removePlaceCard(second.id);
    final restored = SettingsProvider();
    addTearDown(restored.dispose);
    await restored.load();
    expect(restored.placeCards.single.id, design.id);
  });

  test(
    'custom paper follows brightness and every label has contrasting ink',
    () {
      final d = PlaceCardDesign.parse(example);
      for (final c in [const ColorScheme.light(), const ColorScheme.dark()]) {
        final (paper, _) = placeCardColors(c, 'original', d);
        expect(
          paper,
          c.brightness == Brightness.light ? d.paper : d.nightPaper,
        );
        for (final code in ['original', ...placePapers.keys]) {
          final (p, i) = placeCardColors(c, code, d);
          final levels = [p.computeLuminance(), i.computeLuminance()]..sort();
          expect(
            (levels.last + .05) / (levels.first + .05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    },
  );
}
