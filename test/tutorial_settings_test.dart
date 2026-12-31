import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_steps.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';
import 'package:daily_companion/widgets/app_gear.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The real Settings screen and the real gear, with the providers the app
/// supplies at its root.
Widget _harness(TutorialController controller) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => JourneyTrackProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
    ],
    child: TutorialScope(
      controller: controller,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: Scaffold(
          appBar: AppBar(actions: const [AppGearButton()]),
          body: const Center(child: Text('Home placeholder')),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    TutorialRegistry.reset();
  });

  tearDown(TutorialRegistry.reset);

  testWidgets('the gear opens Settings and signals the tour', (tester) async {
    usePhoneLayout(tester, const Size(412, 915));
    final controller = TutorialController();
    addTearDown(controller.dispose);
    controller.debugBegin(TutorialMissions.settings);

    await tester.pumpWidget(_harness(controller));
    await _settle(tester);
    expect(controller.stepIndex, 0);
    expect(find.byKey(AppGearButton.buttonKey), findsOneWidget);

    await tester.tap(find.byKey(AppGearButton.buttonKey));
    await _settle(tester);

    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(
      controller.stepIndex,
      1,
      reason: 'the gear emits settings.open before pushing the route',
    );

    // The Widgets row is the next step's target, on the current route.
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings-row-widgets')),
      120,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 60,
    );
    await _settle(tester);
    expect(TutorialRegistry.rectOfCurrent('settings.widgets'), isNotNull);

    // Next-only advances to Categories.
    await controller.next();
    await tester.pump();
    expect(controller.stepIndex, 2);

    final categoriesRow = find.text('Categories');
    await tester.scrollUntilVisible(
      categoriesRow,
      120,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 60,
    );
    await _settle(tester);
    expect(TutorialRegistry.rectOfCurrent('settings.categories'), isNotNull);

    await tester.tap(categoriesRow);
    await _settle(tester);

    expect(controller.stepIndex, 3);
    expect(
      controller.phase,
      TutorialPhase.complete,
      reason: 'the Categories row emits settings.categories before pushing',
    );
  });
}
