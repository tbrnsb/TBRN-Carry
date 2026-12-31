import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/savings_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/home_screen.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Widget _providers(Widget child) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
    ],
    child: child,
  );
}

/// A page with one button that posts a snackbar through the root messenger.
Widget _showBarApp({Duration duration = AppSnackBar.duration}) {
  return _providers(
    MaterialApp(
      theme: AppTheme.light(),
      navigatorObservers: [AppSnackBarObserver()],
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ElevatedButton(
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('A message'),
                      duration: duration,
                    ),
                  ),
                  child: const Text('Show'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const Scaffold(body: Center(child: Text('Next'))),
                    ),
                  ),
                  child: const Text('Push'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  test('the action snackbar lasts four seconds', () {
    expect(AppSnackBar.duration, const Duration(seconds: 4));
  });

  testWidgets('a snackbar leaves by itself after four seconds', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_showBarApp());

    await tester.tap(find.text('Show'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A message'), findsOneWidget);

    // Still readable with one second to go.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('A message'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1, milliseconds: 100));
    await tester.pumpAndSettle();
    expect(
      find.text('A message'),
      findsNothing,
      reason: 'a stale action message must not outlive its four seconds',
    );
  });

  testWidgets('pushing a route clears the snackbar from the screen left', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(_showBarApp(duration: const Duration(seconds: 30)));

    await tester.tap(find.text('Show'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A message'), findsOneWidget);

    await tester.tap(find.text('Push'));
    await tester.pumpAndSettle();

    expect(find.text('Next'), findsOneWidget);
    expect(
      find.text('A message'),
      findsNothing,
      reason: 'the message belonged to the route the user left',
    );
  });

  testWidgets('a floating snackbar clears the 68dp dock and the 56dp FAB', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    const navKey = ValueKey('test-dock');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Above everything'),
                    duration: Duration(seconds: 30),
                  ),
                ),
                child: const Text('Show'),
              ),
            ),
          ),
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
          bottomNavigationBar: const SizedBox(
            key: navKey,
            height: 68,
            child: ColoredBox(color: Colors.white),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Show'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final snack = tester.getRect(find.byType(SnackBar));
    final dock = tester.getRect(find.byKey(navKey));
    final fab = tester.getRect(find.byType(FloatingActionButton));
    expect(
      snack.bottom,
      lessThanOrEqualTo(dock.top + 0.5),
      reason: 'the message must not sit in the 68dp navigation bar',
    );
    expect(
      snack.bottom,
      lessThanOrEqualTo(fab.top + 0.5),
      reason: 'the message must not cover the 56dp action button',
    );
  });

  testWidgets('changing tab hides the previous tab\'s snackbar', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    await tester.pumpWidget(
      _providers(
        MaterialApp(theme: AppTheme.light(), home: const HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final messenger = tester.state<ScaffoldMessengerState>(
      find.byType(ScaffoldMessenger),
    );
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Moved to trash'),
        // Long on purpose: leaving is the tab's doing, not the timer's.
        duration: Duration(seconds: 30),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Moved to trash'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Places'),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Moved to trash'),
      findsNothing,
      reason: 'a message from the Transactions tab cannot follow the user',
    );
  });
}
