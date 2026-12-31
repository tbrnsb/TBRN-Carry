import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/display_scale.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The app's three persistent shells, each inside the same DisplayScale the
/// real `MaterialApp.builder` installs.
///
/// The 1.5x run is the hard one: the subtree is laid out in roughly 275dp of
/// logical width, so a row that only fits a 412dp phone shows up here as an
/// overflow instead of on someone's screen.
Widget _app(Widget screen, double scale) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // Same position as main.dart: above the Navigator, so every route
      // inherits the scale.
      builder: (context, child) =>
          DisplayScale(scale: scale, child: child ?? const SizedBox.shrink()),
      home: screen,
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
    HomeWidgetService.resetDeepLinksForTest();
  });

  const shells = <String, Widget>{
    'Home': HomeScreen(),
    'Settings': SettingsScreen(),
    'Transactions': TransactionsScreen(),
  };

  for (final scale in [0.5, 1.5]) {
    for (final entry in shells.entries) {
      testWidgets('${entry.key} shell at ${scale}x has no overflow', (
        tester,
      ) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        await tester.pumpWidget(_app(entry.value, scale));
        await settleUi(tester);
        // The Settings notification probe holds a bounded timer; let it finish
        // so a pending timer is not reported as the failure instead of layout.
        await tester.pump(const Duration(seconds: 5));
        await settleUi(tester);

        expect(tester.takeException(), isNull);
      });
    }
  }
}
