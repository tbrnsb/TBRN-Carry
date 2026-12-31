import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/services/appearance_setup_store.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

class _NoopHomeWidgetPlatform implements HomeWidgetPlatform {
  @override
  Future<void> saveSnapshot(String json) async {}

  @override
  Future<void> updateWidgets() async {}
}

/// The startup half of the setup gate: an install whose tour prompt was already
/// answered but whose appearance was never chosen gets the page on the next
/// launch (the kill-mid-tour recovery). The store's own test file covers the
/// marker and saved-palette cases; this one proves the host actually pushes.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'tutorial.v1.prompt_dismissed': true,
    });
    await StorageService().clear();
    await TutorialSession.end();

    // Home's post-frame widget refresh asks path_provider for its snapshot
    // file. Without a mock the test passes but logs a MissingPluginException,
    // which hides real failures in the output.
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final temp = Directory.systemTemp.createTempSync('main_setup_gate');
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => temp.path,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        null,
      );
    });
  });

  testWidgets('a prompt-only launch reaches Overview without a setup detour', (
    tester,
  ) async {
    useViewport(tester, TestViewports.phonePortrait);

    // The data still says "no palette chosen"; the host deliberately no longer
    // pushes the full setup. The chooser lives in Appearance.
    expect(await AppearanceSetupStore().shouldShow(), isTrue);

    final settings = (await tester.runAsync(() async {
      final provider = SettingsProvider();
      await provider.load();
      return provider;
    }))!;
    final budgets = (await tester.runAsync(() async {
      final provider = BudgetProvider();
      await provider.load();
      return provider;
    }))!;

    await tester.pumpWidget(
      MainApp(
        settings: settings,
        budgets: budgets,
        homeWidgetPlatform: _NoopHomeWidgetPlatform(),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();

    expect(find.byType(HomeScreen, skipOffstage: false), findsOneWidget);
    expect(
      find.byType(AppearanceSetupScreen, skipOffstage: false),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Overview'),
      ),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    await tester.runAsync(() => StorageService().clear());
  });
}
