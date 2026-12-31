import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/main.dart';
import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/services/appearance_setup_store.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_store.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

class _NoopHomeWidgetPlatform implements HomeWidgetPlatform {
  @override
  Future<void> saveSnapshot(String json) async {}

  @override
  Future<void> updateWidgets() async {}
}

/// §4.1: a fresh install is EVERY real box empty and NO saved user setting.
/// Anything else is a returning user, and the prompt must not appear.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TutorialSession.end();
    await StorageService().clear();
    await StorageService.practice().clearPractice();
    PracticeMode.active = false;
  });

  tearDown(() async {
    await TutorialSession.end();
  });

  Future<void> expectFalseAfter(Future<void> Function() seed) async {
    await seed();
    expect(await TutorialStore.shouldPrompt(), isFalse);
  }

  test('a fully empty install is fresh', () async {
    expect(await TutorialStore.shouldPrompt(), isTrue);
  });

  test('every real box makes the install a returning one', () async {
    final seeds = <String, Future<void> Function()>{
      'a transaction': () => StorageService().addTransaction(
        Expense(
          amount: 12,
          category: ExpenseCategory.food,
          description: 'Fixture row',
          date: DateTime.now(),
        ),
      ),
      'a trashed transaction': () => StorageService().addTransaction(
        Expense(
          amount: 12,
          category: ExpenseCategory.food,
          description: 'Trashed row',
          date: DateTime.now(),
          deletedAt: DateTime.now(),
        ),
      ),
      'a journey': () => StorageService().addJourney(
        Journey(destination: 'Goa', origin: 'Home'),
      ),
      'a checklist item': () => StorageService().addChecklistItem(
        ChecklistItem(checklistId: 'missing-list', name: 'Passport'),
      ),
      'a place': () => StorageService().addLocation(
        Location(
          name: 'Home',
          latitude: 27.7,
          longitude: 85.3,
          description: 'Fixture place',
        ),
      ),
      'a location log': () => StorageService().addLocationLog(
        LocationLog(locationId: 'missing-place', arrivalTime: DateTime.now()),
      ),
      'a savings goal': () => StorageService().addSavingsGoal(
        SavingsGoal(
          name: 'Fixture goal',
          period: SavingsPeriod.month,
          targetAmount: 1000,
        ),
      ),
      'a custom category': () => StorageService().addCustomCategory(
        const CustomCategory(name: 'Fixture Coffee'),
      ),
      'a journey track': () => StorageService().saveJourneyTrack(
        JourneyTrack(
          journeyId: 'missing-trip',
          points: const [],
          updatedAt: DateTime.now(),
        ),
      ),
    };

    for (final entry in seeds.entries) {
      await StorageService().clear();
      await expectFalseAfter(entry.value);
    }
  });

  test('a saved user setting makes the install a returning one', () async {
    for (final key in TutorialStore.userSettingKeys) {
      SharedPreferences.setMockInitialValues({key: true});
      expect(
        await TutorialStore.shouldPrompt(),
        isFalse,
        reason: 'the prompt survived the user setting $key',
      );
    }

    SharedPreferences.setMockInitialValues({'budget_limit_food_month': 500});
    expect(await TutorialStore.shouldPrompt(), isFalse);
  });

  test('permission and scheduled-reminder keys are not intent', () async {
    SharedPreferences.setMockInitialValues({
      'notification_permission_asked': true,
      'reminder_scheduled_transaction': true,
      'reminder_scheduled_journey': true,
    });
    expect(await TutorialStore.shouldPrompt(), isTrue);
  });

  test('the default reminder times written by load are not intent', () async {
    SharedPreferences.setMockInitialValues({
      'reminder_transaction_times': <String>['1200'],
      'reminder_journey_times': <String>['480'],
    });
    expect(await TutorialStore.shouldPrompt(), isTrue);

    SharedPreferences.setMockInitialValues({
      'reminder_transaction_times': <String>['0600'],
    });
    expect(await TutorialStore.shouldPrompt(), isFalse);
  });

  test('a dismissed prompt stays dismissed', () async {
    SharedPreferences.setMockInitialValues({
      TutorialKeys.promptDismissed: true,
    });
    expect(await TutorialStore.shouldPrompt(), isFalse);
  });

  test('an open session marker suppresses the prompt and is cleaned', () async {
    await TutorialSession.start();
    expect(TutorialSession.isActive, isTrue);

    expect(await TutorialStore.shouldPrompt(), isFalse);
    await TutorialSession.cleanupOnLaunch();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(TutorialSession.sessionOpenKey), isNull);
    expect((await StorageService.practice().getStorageCounts()).total, 0);
    // A crash leaves no marker and no practice data; the install still looks
    // like one that has been used, because the marker was the only tutorial key.
    expect(await TutorialStore.shouldPrompt(), isTrue);
  });

  test('a legacy dismissed prompt suppresses first-run setup', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(TutorialKeys.promptDismissed, true);
    expect(prefs.getBool(TutorialKeys.promptDismissed), isTrue);
    expect(prefs.getStringList(TutorialKeys.completed), isNull);
    expect(await TutorialStore.shouldPrompt(), isFalse);
  });

  test('completion is recorded once per mission', () async {
    await TutorialStore.markStarted('money');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(TutorialKeys.promptDismissed), isTrue);
    expect(prefs.getString(TutorialKeys.lastMission), 'money');

    await TutorialStore.markCompleted('money');
    await TutorialStore.markCompleted('money');
    expect(await TutorialStore.completedMissions(), ['money']);

    await TutorialStore.markCompleted('journey');
    expect(await TutorialStore.completedMissions(), ['money', 'journey']);
  });

  test('resetTour clears the tour memory and nothing else', () async {
    SharedPreferences.setMockInitialValues({
      TutorialKeys.promptDismissed: true,
      TutorialKeys.completed: <String>['money'],
      TutorialKeys.lastMission: 'money',
      'appearance_setup_seen': true,
      'currency_name': 'NPR',
    });
    await StorageService().addTransaction(
      Expense(
        amount: 12,
        category: ExpenseCategory.food,
        description: 'Real row',
        date: DateTime.now(),
      ),
    );

    await TutorialStore.resetTour();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(TutorialKeys.promptDismissed), isNull);
    expect(prefs.getStringList(TutorialKeys.completed), isNull);
    expect(prefs.getString(TutorialKeys.lastMission), isNull);
    // Not tutorial memory: the appearance setup and user settings survive.
    expect(prefs.getBool('appearance_setup_seen'), isTrue);
    expect(prefs.getString('currency_name'), 'NPR');
    // Real records survive too, so the install is still a returning one.
    expect((await StorageService().getStorageCounts()).transactions, 1);
    expect(await TutorialStore.shouldPrompt(), isFalse);
  });

  test(
    'resetTour brings the first-run invitation back on a fresh install',
    () async {
      SharedPreferences.setMockInitialValues({
        TutorialKeys.promptDismissed: true,
      });

      await TutorialStore.resetTour();

      expect(await TutorialStore.shouldPrompt(), isTrue);
    },
  );

  for (final practice in [true, false]) {
    testWidgets(
      practice
          ? 'theme setup opens the tutorial with section and full skip actions'
          : 'opting out skips practice without recording a completed lesson',
      (tester) async {
        usePhoneLayout(tester, const Size(412, 915));
        final hiveDir = Directory.systemTemp.createTempSync('tutorial_prompt');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => hiveDir.path,
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
        });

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

        expect(await tester.runAsync(TutorialStore.shouldPrompt), isTrue);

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
        await tester.pumpAndSettle();

        final controller = TutorialController.maybeOf(
          tester.element(find.byType(HomeScreen, skipOffstage: false)),
        )!;
        expect(controller.phase, TutorialPhase.idle);
        expect(find.byType(AppearanceSetupScreen), findsOneWidget);
        expect(find.text('Take a quick tour'), findsNothing);

        // Opening, clearing and seeding the practice Hive boxes is real disk IO,
        // not fake-clock work. A fixed 30x30ms real-time window runs out under
        // parallel suite load before those boxes finish; poll on a bounded
        // wall-clock deadline (the pattern pack_detail_v3_test uses for Hive
        // writes) while still advancing frames for route transitions and UI.
        Future<void> settleUntil(bool Function() ready) async {
          final deadline = DateTime.now().add(const Duration(seconds: 15));
          while (!ready() && DateTime.now().isBefore(deadline)) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 50)),
            );
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(ready(), isTrue);
          await tester.pumpAndSettle();
        }

        if (!practice) {
          await tester.tap(find.byKey(const ValueKey('setup-practice')));
          await tester.pumpAndSettle();
        }
        await tester.tap(find.byKey(const ValueKey('appearance-setup-save')));
        if (!practice) {
          await settleUntil(
            () => find.byType(AppearanceSetupScreen).evaluate().isEmpty,
          );
          final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
          expect(controller.phase, TutorialPhase.idle);
          expect(TutorialSession.isActive, isFalse);
          expect(prefs.getBool(TutorialKeys.promptDismissed), isTrue);
          expect(prefs.getStringList(TutorialKeys.completed), isNull);
          expect(prefs.getString(TutorialKeys.lastMission), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          return;
        }
        await settleUntil(
          () => controller.mission?.id == TutorialMissions.aroundId,
        );
        expect(find.byType(AppearanceSetupScreen), findsNothing);
        expect(find.text('Take a quick tour'), findsNothing);
        expect(controller.currentStep?.id, 'around.transactions');

        final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
        expect(prefs.getBool(AppearanceSetupStore.seenKey), isTrue);
        expect(prefs.getBool(TutorialKeys.promptDismissed), isTrue);
        expect(find.text('Skip section'), findsOneWidget);
        // Starting another section clears and seeds real Hive boxes.
        await tester.runAsync(() => tester.tap(find.text('Skip section')));
        await settleUntil(
          () => controller.mission?.id == TutorialMissions.moneyId,
        );
        expect(controller.currentStep?.id, 'money.tab');
        expect(prefs.getStringList(TutorialKeys.completed), isNull);

        await tester.runAsync(() => tester.tap(find.text('Skip tutorial')));
        await settleUntil(() => controller.phase == TutorialPhase.idle);
        expect(find.text('Overview'), findsWidgets);
        expect(find.text('Skip tutorial'), findsNothing);
        expect(TutorialSession.isActive, isFalse);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }
}
