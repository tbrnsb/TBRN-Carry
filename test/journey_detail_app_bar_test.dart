import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'visual_smoke_test.dart' show initTestStorage;

/// The Journey-detail AppBar says "Journey" — the route lives in the body —
/// and this file measures that title with the app's real face: the Ahem test
/// font makes every glyph a full em wide, so a title that "fits" in Ahem can
/// still ellipsise on a device.
Future<void> _pumpDetail(
  WidgetTester tester,
  Journey journey, {
  bool enableMap = false,
}) async {
  await tester.runAsync(() async {
    await StorageService().addJourney(journey);
  });
  final journeys = JourneyProvider();
  await tester.runAsync(journeys.loadJourneys);
  final transactions = TransactionProvider();
  await tester.runAsync(transactions.initialize);
  final locations = LocationProvider();
  await tester.runAsync(locations.initialize);
  final settings = (await tester.runAsync(() async {
    final s = SettingsProvider();
    await s.load();
    await s.setEnableMap(enableMap);
    return s;
  }))!;
  addTearDown(() {
    journeys.dispose();
    transactions.dispose();
    locations.dispose();
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider<TransactionProvider>.value(value: transactions),
        ChangeNotifierProvider<LocationProvider>.value(value: locations),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(),
        // A pushed detail screen, so the bar carries the back arrow it has in
        // the app: the arrow takes 56dp the title cannot use.
        initialRoute: '/detail',
        routes: {'/detail': (_) => JourneyDetailScreen(journey: journey)},
        home: const Scaffold(),
      ),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  for (final size in const [Size(412, 915), Size(360, 800)]) {
    testWidgets('the app bar says Journey at ${size.width.toInt()}dp', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final journey = Journey(
        id: 'trip-title-${size.width.toInt()}',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 11, 18, 6, 44),
      );
      await _pumpDetail(tester, journey);

      final title = find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Journey'),
      );
      expect(title, findsOneWidget);
      // The route is NOT repeated in the bar...
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Kathmandu to Pokhara'),
        ),
        findsNothing,
      );
      // ...and the body still states it, once.
      expect(find.text('Kathmandu to Pokhara'), findsWidgets);

      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason:
            'the title is ellipsised at ${size.width.toInt()}dp '
            '(${paragraph.size.width}px wide)',
      );

      // The actions the bar carries survive the smaller title.
      expect(find.byKey(const ValueKey('journey-complete')), findsOneWidget);
      expect(find.byKey(const ValueKey('journey-overflow')), findsOneWidget);
      // The map is OFF by default, so its icon is not in the bar.
      expect(find.byKey(const ValueKey('journey-map')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the map icon appears only when Map is enabled', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final journey = Journey(
      id: 'trip-map-on',
      destination: 'Pokhara',
      origin: 'Kathmandu',
      startTime: DateTime(2026, 11, 18, 6, 44),
    );
    await _pumpDetail(tester, journey, enableMap: true);

    expect(
      find.byKey(const ValueKey('journey-map')),
      findsOneWidget,
      reason: 'a turned-on Map needs its door',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a finished trip offers no Complete', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final journey = Journey(
      id: 'trip-finished',
      destination: 'Pokhara',
      origin: 'Kathmandu',
      startTime: DateTime(2026, 11, 18, 6, 44),
      endTime: DateTime(2026, 11, 18, 18, 44),
      completed: true,
    );
    await _pumpDetail(tester, journey);

    expect(find.byKey(const ValueKey('journey-complete')), findsNothing);
    expect(find.byKey(const ValueKey('journey-overflow')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
