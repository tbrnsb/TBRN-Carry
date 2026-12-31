// Skipped artifact generator for the place-detail breakdown, used to capture
// "Other" (expense) and "Other Income" (income) before and after the fix that
// split them into two rows. Run with:
//
//   flutter test --run-skipped test/place_detail_other_shot_test.dart
//
// Writes .orchestrator/after/place_detail_other.png at 412x915.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const String _outPath = '.orchestrator/after/place_detail_other.png';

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
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Location place() => Location(
    id: 'home',
    name: 'Home',
    latitude: 27.7100,
    longitude: 85.3000,
    description: 'Where I live',
    icon: 'home',
  );

  testWidgets(
    'place detail splits Other from Other Income',
    (tester) async {
      final boundaryKey = GlobalKey();

      final tx = (await tester.runAsync(() async {
        final p = TransactionProvider();
        await p.initialize();
        await p.addTransaction(
          Expense(
            amount: 500,
            category: ExpenseCategory.other,
            description: 'Sundry',
            locationId: 'home',
            date: DateTime(2026, 10, 1),
          ),
        );
        await p.addTransaction(
          Income(
            amount: 700,
            category: 'other',
            description: 'Refund',
            locationId: 'home',
            date: DateTime(2026, 10, 2),
          ),
        );
        return p;
      }))!;

      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        await s.setPalette(AppPalette.dot);
        await s.setVariant(ThemeVariant.dark);
        return s;
      }))!;

      final locations = (await tester.runAsync(() async {
        await StorageService().addLocation(place());
        final l = LocationProvider();
        await l.initialize();
        return l;
      }))!;

      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MultiProvider(
            providers: [
              ChangeNotifierProvider<TransactionProvider>.value(value: tx),
              ChangeNotifierProvider<SettingsProvider>.value(value: settings),
              ChangeNotifierProvider<LocationProvider>.value(value: locations),
              ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ],
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.darkFor(AppPalette.dot),
              home: LocationDetailScreen(location: place()),
            ),
          ),
        ),
      );
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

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

      final file = File(_outPath);
      file.parent.createSync(recursive: true);
      file.writeAsBytesSync(bytes!.buffer.asUint8List());
      image.dispose();
      expect(file.existsSync(), isTrue);
      // ignore: avoid_print
      print('wrote ${file.path}');
    },
    // Review artifact generator; run with --run-skipped.
    skip: true,
  );
}
