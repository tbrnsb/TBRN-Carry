import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/widgets/app_gear.dart';

import 'test_viewports.dart';

Future<void> initTestStorage() async {
  final dir = Directory.systemTemp.createTempSync('hive_test');
  await StorageService().initialize(hivePath: dir.path);
}

Widget _testApp() {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
      ChangeNotifierProvider<SettingsProvider>(
        create: (_) => SettingsProvider(),
      ),
    ],
    child: MaterialApp(
      title: 'TBRN Carry',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.dark,
      home: const HomeScreen(),
    ),
  );
}

void main() {
  setUpAll(() async {
    // The app's own face, not Ahem: under the test font every glyph is a full
    // em, which makes "Transactions" wider than a real dock slot and turns the
    // one-line assertion into a measurement of the test font.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  testWidgets('main app shows home screen without debug banner', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);

    await tester.pumpWidget(_testApp());
    await tester.pump();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byType(Scaffold), findsWidgets);

    // Debug banner must not be visible.
    expect(find.text('debug'), findsNothing);
  });

  testWidgets('navigation taps work', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);

    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    // The app opens on Overview, the home tab in the middle of the dock.
    expect(find.byType(OverviewScreen), findsOneWidget);

    // Scoped to the nav bar. "Transactions" is also the app bar title of that
    // screen, so a bare find.text would match twice once the tab is open and
    // tester.tap would throw on the ambiguity.
    Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );

    // The gear remains available on all five tabs.
    for (final label in [
      'Transactions',
      'Trips',
      'Overview',
      'Pack',
      'Places',
    ]) {
      expect(tab(label), findsOneWidget, reason: 'no "$label" tab');
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
      // Every tab has to keep a way into Settings, or losing the fifth dock
      // slot would have quietly removed a screen.
      expect(find.byKey(AppGearButton.buttonKey), findsOneWidget);
    }
  });

  testWidgets('the dock is Transactions, Trips, Overview, Pack, Places', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);

    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    final labels = tester
        .widgetList<NavigationDestination>(
          find.descendant(
            of: find.byType(NavigationBar),
            matching: find.byType(NavigationDestination),
          ),
        )
        .map((d) => d.label)
        .toList();

    expect(labels, ['Transactions', 'Trips', 'Overview', 'Pack', 'Places']);
  });

  testWidgets('1.3x text keeps every dock label on one line at 360dp', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(360, 800));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(_testApp());
    await tester.pumpAndSettle();

    final bar = find.byType(NavigationBar);
    for (final label in [
      'Transactions',
      'Trips',
      'Overview',
      'Pack',
      'Places',
    ]) {
      final finder = find.descendant(of: bar, matching: find.text(label));
      final paragraph = tester.renderObject<RenderParagraph>(finder);
      // Re-lay the label's own span at the width it was given: a wrapped label
      // comes back as two line metrics, which is exactly what the dock did to
      // "Overview" before the bar was clamped to 1.15.
      final painter = TextPainter(
        text: paragraph.text,
        textAlign: paragraph.textAlign,
        textDirection: paragraph.textDirection,
        textScaler: paragraph.textScaler,
        locale: paragraph.locale,
      )..layout(maxWidth: paragraph.size.width + 1);
      expect(
        painter.computeLineMetrics().length,
        1,
        reason: '"$label" wrapped onto a second line in the dock',
      );
    }

    final money = tester.widget<Text>(
      find.descendant(of: bar, matching: find.text('Transactions')),
    );
    expect(money.style?.fontSize, closeTo(360 / 34, .01));

    // The clamp belongs to the DOCK only: the screen content still honours the
    // 1.3 the user asked for.
    final content = MediaQuery.textScalerOf(
      tester.element(find.text(DateFormat.yMMMM().format(DateTime.now()))),
    );
    expect(content.scale(10), closeTo(13, 0.01));
    expect(tester.takeException(), isNull);
  });
}
