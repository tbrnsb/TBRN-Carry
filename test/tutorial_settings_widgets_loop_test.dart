import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_gear.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// Permanent regression for the reported tour loop after the Widgets
/// explanation (Phase 6.1).
///
/// The owner's path: the tour reaches `settings.widgets` in Settings, the user
/// taps the spotlit Widgets row (the bubble says only "Widgets"), the row pushes
/// the Widgets screen. The step was next-only but declared Overview as its
/// recovery tab, so it claimed a Settings row was on Overview and Show me
/// re-armed the same step forever.
///
/// The fix is step data: `settings.widgets` now rewinds to `settings.open` (the
/// gear that opened Settings). The test asserts the rewind happens before an
/// Overview fallback can be drawn for the Widgets step, that Show me then
/// reaches the real gear, and that the rest of the mission still walks.
class _NoopHomeWidgetPlatform implements HomeWidgetPlatform {
  @override
  Future<void> saveSnapshot(String json) async {}

  @override
  Future<void> updateWidgets() async {}
}

/// Real async for the Hive writes a real tap starts, then frames for the UI.
Future<void> _settle(WidgetTester tester, {int ms = 400}) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late Directory hiveDir;

  setUpAll(() async {
    hiveDir = Directory.systemTemp.createTempSync('tutorial_widgets_loop');
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'tutorial.v1.prompt_dismissed': true,
      'appearance_setup_seen': true,
    });
    TutorialRegistry.reset();
    await StorageService().clear();
    await StorageService.practice().initializePractice();
    await StorageService.practice().clearPractice();
    await TutorialSession.end();
    PracticeMode.active = false;

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => switch (call.method) {
        'getApplicationSupportDirectory' ||
        'getTemporaryDirectory' => hiveDir.path,
        _ => null,
      },
    );
  });

  tearDown(() async {
    TutorialRegistry.reset();
    await TutorialSession.end();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          null,
        );
  });

  testWidgets(
    'settings.widgets recovers to settings.open instead of looping on the '
    'Overview fallback after the Widgets row pushes its page',
    (tester) async {
      useViewport(tester, TestViewports.phonePortrait);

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
      await _settle(tester);
      await _settle(tester);

      final controller = TutorialController.maybeOf(
        tester.element(find.byType(HomeScreen)),
      )!;

      // Drop straight into the Settings mission; the Widgets explanation is
      // step 1 and the step that triggers the loop.
      controller.debugBegin(TutorialMissions.settings);
      await _settle(tester);
      expect(controller.currentStep?.id, 'settings.open');

      // 1. The gear emits settings.open and pushes the Settings page. The tap
      // lands on the tutorial proxy over the gear, which forwards it.
      await tester.tapAt(tester.getCenter(find.byKey(AppGearButton.buttonKey)));
      await _settle(tester);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(controller.currentStep?.id, 'settings.widgets');

      // The overlay scrolls the Widgets row into view; all rows are built.
      await _settle(tester);
      expect(TutorialRegistry.rectOfCurrent('settings.widgets'), isNotNull);

      // 2. The user taps the spotlit Widgets row. It is a next-only step, so
      // the tap cannot advance it; the row pushes the Widgets page and takes
      // the step's target with it.
      await tester.tapAt(
        tester.getCenter(find.byKey(const ValueKey('settings-row-widgets'))),
      );
      await _settle(tester);
      expect(find.byType(WidgetsScreen), findsOneWidget);
      expect(TutorialRegistry.rectOfCurrent('settings.widgets'), isNull);

      // 3. The route grace expires and the step rewinds to the gear that
      // opened Settings. Stop before the reopened step's own retry window can
      // draw its legitimate Overview fallback: this is the window in which the
      // old code showed the Widgets step on Overview.
      for (var i = 0; i < 8; i++) {
        await tester.pump();
      }
      expect(
        controller.currentStep?.id,
        'settings.open',
        reason:
            'settings.widgets must rewind to the gear that opened Settings '
            'instead of staying on a step whose target left with the route',
      );
      expect(
        find.text('This step is on Overview.'),
        findsNothing,
        reason:
            'the Widgets row is on the pushed Settings route, not on Overview; '
            'the step must rewind before any tab fallback is drawn for it',
      );

      // Watch the whole retry window so a fallback can only ever belong to the
      // reopened gear step. Before the fix this text appeared while the current
      // step was still settings.widgets: the false Overview claim.
      for (var i = 0; i < 40; i++) {
        await tester.pump();
        if (find.text('This step is on Overview.').evaluate().isNotEmpty) {
          expect(
            controller.currentStep?.id,
            'settings.open',
            reason:
                'an Overview fallback is legitimate only for the gear on '
                'Home, never for settings.widgets',
          );
        }
      }
      expect(controller.currentStep?.id, 'settings.open');

      // 4. The owner's recovery path: Show me now returns to Home with the
      // gear spotlit instead of re-arming the same Widgets step forever.
      expect(find.text('Show me'), findsOneWidget);
      await tester.tap(find.text('Show me'));
      await _settle(tester);
      for (var i = 0; i < 30; i++) {
        await tester.pump();
      }
      expect(controller.currentStep?.id, 'settings.open');
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.byType(WidgetsScreen), findsNothing);
      expect(
        TutorialRegistry.rectOfCurrent('settings.open'),
        isNotNull,
        reason: 'Show me must reveal the gear the reopened step names',
      );

      // 5. The rest of the mission still walks: the gear advances to Widgets
      // and Next reaches Categories on the same Settings route.
      await tester.tapAt(tester.getCenter(find.byKey(AppGearButton.buttonKey)));
      await _settle(tester);
      expect(controller.currentStep?.id, 'settings.widgets');
      expect(find.byType(SettingsScreen), findsOneWidget);

      await controller.next();
      await tester.pump();
      expect(controller.currentStep?.id, 'settings.categories');
    },
  );

  testWidgets(
    'around.overview is a Home dock step: its target resolves and Next '
    'advances it without a fallback',
    (tester) async {
      useViewport(tester, TestViewports.phonePortrait);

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
      await _settle(tester);
      await _settle(tester);

      final controller = TutorialController.maybeOf(
        tester.element(find.byType(HomeScreen)),
      )!;

      controller.debugBegin(TutorialMissions.around);
      await _settle(tester);

      // Walk the warm-up to its third step: Transactions, Trips, Overview.
      await controller.next();
      await tester.pump();
      await controller.next();
      await tester.pump();
      expect(controller.currentStep?.id, 'around.overview');
      await _settle(tester);

      // The Overview dock tab lives on Home, so the step has a live target and
      // never falls back to a tab it would have to switch to.
      expect(
        TutorialRegistry.rectOfCurrent('nav.overview'),
        isNotNull,
        reason: 'the Overview dock destination is on the current Home route',
      );
      expect(find.text('This step is on Overview.'), findsNothing);

      await controller.next();
      await tester.pump();
      expect(controller.stepIndex, 3);
      expect(controller.currentStep?.id, 'around.pack');
    },
  );
}
