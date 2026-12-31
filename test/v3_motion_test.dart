import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_motion.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// P6 motion: one unprompted pulse, everything else answers an action, and
/// `MediaQuery.disableAnimations` turns all of it off without changing state.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Widget _app(Widget child, {bool reduceMotion = false}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.darkFor(AppPalette.solitude),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: child!,
  ),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  group('AppMotion.enabled follows the platform switch', () {
    testWidgets('true by default, false when animations are disabled', (
      tester,
    ) async {
      late bool enabled;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              enabled = AppMotion.enabled(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );
      expect(enabled, isTrue);

      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) {
              enabled = AppMotion.enabled(context);
              return const SizedBox.shrink();
            },
          ),
          reduceMotion: true,
        ),
      );
      expect(enabled, isFalse);
    });
  });

  group('the progress bar', () {
    testWidgets('eases toward its value when motion is allowed', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const AppProgressBar(value: 1, minHeight: 6)),
      );
      await tester.pump(const Duration(milliseconds: 60));
      final mid = tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .value!;
      expect(mid, greaterThan(0));
      expect(mid, lessThan(1));
      await _settle(tester);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        1,
      );
    });

    testWidgets('lands on the value in one frame with reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const AppProgressBar(value: 1, minHeight: 6), reduceMotion: true),
      );
      await tester.pump();
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        1,
      );
    });
  });

  group('the checkable label', () {
    testWidgets('fades and strikes through, and jumps with reduced motion', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(const AppCheckableLabel(text: 'Boots', checked: false)),
      );
      await tester.pumpWidget(
        _app(const AppCheckableLabel(text: 'Boots', checked: true)),
      );
      // The style is animating, so it is not the checked style yet.
      final opacity = tester.widget<AnimatedOpacity>(
        find.byType(AnimatedOpacity),
      );
      expect(opacity.duration, AppMotion.fast);

      await tester.pumpWidget(
        _app(
          const AppCheckableLabel(text: 'Boots', checked: true),
          reduceMotion: true,
        ),
      );
      expect(
        tester.widget<AnimatedOpacity>(find.byType(AnimatedOpacity)).duration,
        Duration.zero,
      );
    });
  });

  group('the pulsing dot', () {
    testWidgets('pulses when motion is allowed', (tester) async {
      await tester.pumpWidget(_app(const PulsingDot()));
      await tester.pump();
      final fade = find.descendant(
        of: find.byType(PulsingDot),
        matching: find.byType(FadeTransition),
      );
      expect(fade, findsOneWidget);
      final before = tester.widget<FadeTransition>(fade).opacity.value;
      await tester.pump(const Duration(milliseconds: 700));
      final after = tester.widget<FadeTransition>(fade).opacity.value;
      expect(after, isNot(before), reason: 'the live mark is breathing');
    });

    testWidgets('is a static dot with reduced motion', (tester) async {
      await tester.pumpWidget(_app(const PulsingDot(), reduceMotion: true));
      await tester.pump();
      expect(
        find.descendant(
          of: find.byType(PulsingDot),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      expect(find.byType(PulsingDot), findsOneWidget);
      // And nothing is still scheduling frames: a pump-and-settle returns.
      await tester.pumpAndSettle();
    });

    testWidgets('marks the running trip on Trips with exactly one dot', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = JourneyProvider();
      addTearDown(journeys.dispose);
      await tester.runAsync(() async {
        await journeys.initialize();
        await journeys.startJourney(
          origin: 'Kathmandu',
          destination: 'Pokhara',
          plannedStart: DateTime.now().subtract(const Duration(hours: 3)),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkFor(AppPalette.solitude),
            home: const JourneysScreen(),
          ),
        ),
      );
      await _settle(tester);

      expect(
        find.byKey(const ValueKey('active-journey-dot')),
        findsOneWidget,
        reason: 'one dot, on the one running card',
      );
      expect(find.byType(PulsingDot), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('print-in', () {
    testWidgets('slides in and reports completion', (tester) async {
      var finished = 0;
      await tester.pumpWidget(
        _app(
          PrintInRow(
            onFinished: () => finished++,
            child: const SizedBox(width: 100, height: 20),
          ),
        ),
      );
      await tester.pump();
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, lessThan(1));
      await _settle(tester);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      expect(finished, 1);
    });

    testWidgets('is simply present, and finishes, with reduced motion', (
      tester,
    ) async {
      var finished = 0;
      await tester.pumpWidget(
        _app(
          PrintInRow(
            onFinished: () => finished++,
            child: const SizedBox(width: 100, height: 20),
          ),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(find.byType(Opacity), findsNothing);
      await tester.pump();
      expect(finished, 1);
    });
  });

  group('the balance count-up', () {
    testWidgets('counts between two values, and prints with reduced motion', (
      tester,
    ) async {
      Widget at(double value, {bool reduce = false}) => _app(
        AppCountUp(value: value, builder: (v) => Text(v.toStringAsFixed(2))),
        reduceMotion: reduce,
      );

      await tester.pumpWidget(at(0));
      await tester.pumpWidget(at(100));
      await tester.pump(const Duration(milliseconds: 80));
      final mid = tester.widget<Text>(find.byType(Text)).data;
      expect(mid, isNot('100.00'));

      await _settle(tester);
      expect(tester.widget<Text>(find.byType(Text)).data, '100.00');

      await tester.pumpWidget(at(250, reduce: true));
      await tester.pump();
      expect(tester.widget<Text>(find.byType(Text)).data, '250.00');
    });
  });

  group('the Money screen prints a saved row in', () {
    testWidgets('a save wraps the new row in PrintInRow', (tester) async {
      // Tall enough that the sticky Save bar and the amount field are both
      // laid out at once, the way add_expense_sheet_test drives the form.
      useViewport(tester, const Size(412, 2600));
      final money = TransactionProvider();
      await tester.runAsync(money.initialize);
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(value: money),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkFor(AppPalette.solitude),
            home: const TransactionsScreen(),
          ),
        ),
      );
      await _settle(tester);

      tester
          .state<TransactionsScreenState>(find.byType(TransactionsScreen))
          .openAddExpense();
      await _settle(tester);
      expect(find.byType(AddExpenseSheet), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, '250');
      // The Save button enables on the amount's frame.
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 900));
      });
      // One frame for the sheet's route to finish and the screen's id to be
      // recorded; the entrance is 220ms, so it is still on screen.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      // The sheet's own exit animation is still running at this point; the
      // print-in starts on the pop, so this is the frame both are true.
      expect(
        find.byType(PrintInRow),
        findsOneWidget,
        reason: 'the row that was just written is the one that prints in',
      );
      await _settle(tester);
      expect(find.byType(AddExpenseSheet), findsNothing);
      expect(find.text('Expense saved'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('the save seam returns the row it wrote', () {
    testWidgets('AddExpenseSheet.show resolves with the saved id', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final transactions = TransactionProvider();
      await tester.runAsync(transactions.initialize);
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;

      String? savedId;
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.darkFor(AppPalette.solitude),
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () async {
                      savedId = await AddExpenseSheet.show(context);
                    },
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('open'));
      await _settle(tester);

      await tester.enterText(find.byType(TextFormField).first, '250');
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await _settle(tester);

      expect(savedId, isNotNull);
      expect(
        transactions.allLiveMyLedgerTransactions().map((t) => t.id),
        contains(savedId),
        reason: 'the returned id is the row the provider actually wrote',
      );
      expect(tester.takeException(), isNull);
    });
  });
}
