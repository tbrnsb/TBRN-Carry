// The design-final New journey screen, pinned at 412x915.
//
// Five variants cover both halves of each family the mock was drawn for, plus
// the 1.6x case: Solitude dark/light, Dot dark/light and Solitude dark at 1.6x.
// The world is invented on purpose — Home, Brindlecombe, Nella Ford and
// Ostervale, with invented amounts — so a baseline protects the layout without
// carrying anyone's real ledger.
//
// Regenerate deliberately:
//   flutter test --update-goldens test/design_final_new_journey_golden_test.dart
//
// Optional review copies go under build/tbrn-polish.
//   flutter test test/design_final_new_journey_golden_test.dart --run-skipped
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
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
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

class _FixedTransactions extends TransactionProvider {
  _FixedTransactions(this.rows);

  final List<Transaction> rows;

  @override
  List<Transaction> allLiveTransactions() => rows;
}

Location _place(String id, String name) => Location(
  id: id,
  name: name,
  latitude: 27.7,
  longitude: 85.3,
  description: '',
);

Expense _expense(String id, String place, DateTime date) => Expense(
  id: id,
  amount: 100,
  category: ExpenseCategory.food,
  description: id,
  locationId: place,
  date: date,
);

ThemeData _theme(String name) => switch (name) {
  'solitude_light' => AppTheme.forVariant(
    AppPalette.solitude,
    ThemeVariant.light,
  ),
  'dot_dark' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.dark),
  'dot_light' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.light),
  _ => AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
};

/// A draft whose start was never picked, so the Start control reads "Now".
Journey _draft() => Journey(
  id: 'golden-new-journey',
  origin: 'Home',
  destination: 'Brindlecombe',
  isDraft: true,
  startTime: _fixedNow,
  createdAt: _fixedNow,
  updatedAt: _fixedNow,
);

final List<Location> _places = [
  _place('home', 'Home'),
  _place('brindlecombe', 'Brindlecombe'),
  _place('nella-ford', 'Nella Ford'),
  _place('ostervale', 'Ostervale'),
];

final List<Transaction> _rows = [
  _expense('h1', 'home', DateTime(2026, 5, 12)),
  _expense('b1', 'brindlecombe', DateTime(2026, 5, 10)),
  _expense('n1', 'nella-ford', DateTime(2026, 4, 30)),
];

Widget _shell({
  required String themeName,
  required double textScale,
  Key? boundaryKey,
}) {
  final screen = MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider<LocationProvider>.value(
        value: _FixedLocations(_places),
      ),
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider<TransactionProvider>.value(
        value: _FixedTransactions(_rows),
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
      home: AddJourneyScreen(draft: _draft()),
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

Future<void> _pump(WidgetTester tester, String name, {Key? boundaryKey}) async {
  usePhoneLayout(tester, const Size(412, 915));
  final textScale = name.endsWith('1p6x') ? 1.6 : 1.0;
  await tester.pumpWidget(
    _shell(themeName: name, textScale: textScale, boundaryKey: boundaryKey),
  );
  await _settle(tester);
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
    testWidgets('new journey $name', (tester) async {
      await _pump(tester, name);
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/design_final/new_journey_$name.png'),
      );
    });
  }

  // Only an explicit capture run should replace the review images.
  testWidgets(
    'writes the five new-journey PNGs for review',
    (tester) async {
      const outDir = 'build/tbrn-polish/design-final/new-journey';
      Directory(outDir).createSync(recursive: true);

      for (final name in variants) {
        final boundaryKey = GlobalKey();
        await _pump(tester, name, boundaryKey: boundaryKey);
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        late ui.Image image;
        late ByteData? bytes;
        await tester.runAsync(() async {
          image = await boundary.toImage(pixelRatio: 1.0);
          bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        });
        expect(image.width, 412);
        expect(image.height, 915);
        final file = File('$outDir/new_journey_$name.png');
        file.writeAsBytesSync(bytes!.buffer.asUint8List());
        expect(file.existsSync(), isTrue);
        // ignore: avoid_print
        print('wrote ${file.path}');
        image.dispose();
      }
    },
    // Review artifact generator; run with --run-skipped.
    skip: true,
  );
}
