// The design-final New pack screen, pinned at 412x915.
//
// Five variants cover both halves of each family the mock was drawn for, plus
// the 1.6x case: Solitude dark/light, Dot dark/light and Solitude dark at 1.6x.
// The world is invented on purpose — Brindlecombe, Nella Ford and Ostervale,
// with two invented templates — so a baseline protects the layout without
// carrying anyone's real packs.
//
// Regenerate deliberately:
//   flutter test --update-goldens test/design_final_new_pack_golden_test.dart
//
// Optional review copies go under build/tbrn-polish.
//   flutter test test/design_final_new_pack_golden_test.dart --run-skipped
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

final DateTime _fixedNow = DateTime(2026, 5, 15, 18, 25);

class _FixedLocations extends LocationProvider {
  _FixedLocations(this.places);

  final List<Location> places;

  @override
  List<Location> get locations => places;
}

class _FixedJourneys extends JourneyProvider {
  _FixedJourneys(this.items);

  final List<Journey> items;

  @override
  List<Journey> get journeys => items;
}

class _FixedChecklists extends ChecklistProvider {
  _FixedChecklists(this.presetList);

  final List<Checklist> presetList;

  @override
  List<Checklist> get presets => presetList;
}

final List<Location> _places = [
  Location(
    id: 'nella-ford',
    name: 'Nella Ford',
    latitude: 27.7,
    longitude: 85.3,
    description: '',
  ),
];

final List<Journey> _journeys = [
  Journey(
    id: 'ostervale',
    origin: 'Home',
    destination: 'Ostervale',
    startTime: _fixedNow,
    createdAt: _fixedNow,
    updatedAt: _fixedNow,
  ),
];

Checklist _preset(String id, String name, int count) => Checklist(
  id: id,
  name: name,
  description: '',
  isPreset: true,
  items: [
    for (var i = 0; i < count; i++)
      ChecklistItem(checklistId: id, name: '$name item ${i + 1}'),
  ],
);

final List<Checklist> _presets = [
  _preset('preset-overnight', 'Nella Ford overnight', 6),
  _preset('preset-weekend', 'Home weekend', 4),
];

const List<String> _packItems = ['Passport', 'Charger', 'Trail shoes'];

ThemeData _theme(String name) => switch (name) {
  'solitude_light' => AppTheme.forVariant(
    AppPalette.solitude,
    ThemeVariant.light,
  ),
  'dot_dark' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.dark),
  'dot_light' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.light),
  _ => AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
};

Widget _shell({
  required String themeName,
  required double textScale,
  Key? boundaryKey,
}) {
  final screen = MultiProvider(
    providers: [
      ChangeNotifierProvider<ChecklistProvider>.value(
        value: _FixedChecklists(_presets),
      ),
      ChangeNotifierProvider<JourneyProvider>.value(
        value: _FixedJourneys(_journeys),
      ),
      ChangeNotifierProvider<LocationProvider>.value(
        value: _FixedLocations(_places),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: _theme(themeName),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: const AddChecklistScreen(),
    ),
  );
  return boundaryKey == null
      ? screen
      : RepaintBoundary(key: boundaryKey, child: screen);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Fills the NEW pack through the form itself: a name, three items and both
/// links. The screen keeps its new-pack identity (New pack / Create pack); the
/// data is what makes the golden show a form in use rather than an empty one.
Future<void> _fill(WidgetTester tester) async {
  await tester.enterText(
    find.byKey(const ValueKey('pack-name')),
    'Brindlecombe',
  );
  await _settle(tester);

  for (final item in _packItems) {
    await tester.enterText(find.byKey(const ValueKey('pack-item-field')), item);
    await tester.tap(find.byKey(const ValueKey('pack-add-item')));
    await tester.pump();
  }
  await _settle(tester);

  await tester.ensureVisible(find.text('Journey'));
  await tester.pump();
  await tester.tap(find.text('Journey'));
  await _settle(tester);
  await tester.tap(find.widgetWithText(ListTile, 'Ostervale'));
  await _settle(tester);

  await tester.ensureVisible(find.text('Place'));
  await tester.pump();
  await tester.tap(find.text('Place'));
  await _settle(tester);
  await tester.tap(find.widgetWithText(ListTile, 'Nella Ford'));
  await _settle(tester);

  // Leave the add field; a blinking caret is not part of the drawing.
  FocusManager.instance.primaryFocus?.unfocus();
  await _settle(tester);
}

Future<void> _pump(
  WidgetTester tester,
  String name, {
  Key? boundaryKey,
  Size size = const Size(412, 915),
}) async {
  usePhoneLayout(tester, size);
  final textScale = name.endsWith('1p6x') ? 1.6 : 1.0;
  await tester.pumpWidget(
    _shell(themeName: name, textScale: textScale, boundaryKey: boundaryKey),
  );
  await _settle(tester);
  await _fill(tester);
  expect(tester.takeException(), isNull);
}

void main() {
  setUpAll(() async {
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

  const variants = [
    'solitude_dark',
    'solitude_light',
    'dot_dark',
    'dot_light',
    'solitude_dark_1p6x',
  ];

  for (final name in variants) {
    testWidgets('new pack $name', (tester) async {
      await _pump(tester, name);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/design_final/new_pack_$name.png'),
      );
    });
  }

  // Only an explicit capture run should replace the review images.
  testWidgets(
    'writes the new-pack PNGs for review',
    (tester) async {
      const outDir = 'build/tbrn-polish/design-final/new-pack';
      Directory(outDir).createSync(recursive: true);

      Future<void> capture(
        String name,
        String fileName, {
        required Size size,
      }) async {
        final boundaryKey = GlobalKey();
        await _pump(tester, name, boundaryKey: boundaryKey, size: size);
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        late ui.Image image;
        late ByteData? bytes;
        await tester.runAsync(() async {
          image = await boundary.toImage(pixelRatio: 1.0);
          bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        });
        expect(image.width, size.width);
        expect(image.height, size.height);
        final file = File('$outDir/$fileName');
        file.writeAsBytesSync(bytes!.buffer.asUint8List());
        expect(file.existsSync(), isTrue);
        // ignore: avoid_print
        print('wrote ${file.path}');
        image.dispose();
      }

      for (final name in variants) {
        await capture(name, 'new_pack_$name.png', size: const Size(412, 915));
      }

      // The narrow-phone check the five goldens do not cover.
      await capture(
        'solitude_dark_1p6x',
        'new_pack_solitude_dark_1p6x_320.png',
        size: const Size(320, 900),
      );
    },
    // Review artifact generator; run with --run-skipped.
    skip: true,
  );
}
