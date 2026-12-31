import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/journey_replay_screen.dart';
import 'package:daily_companion/screens/overview/daily_check_in_screen.dart';
import 'package:daily_companion/screens/transactions/add_expense_sheet.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/daily_check_in_store.dart';
import 'package:daily_companion/services/journey_replay.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/settings_controls.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const _tap = 'HapticFeedbackType.lightImpact';
const _select = 'HapticFeedbackType.selectionClick';
const _success = 'HapticFeedbackType.successNotification';
const _warning = 'HapticFeedbackType.warningNotification';
const _error = 'HapticFeedbackType.errorNotification';
const _destructive = 'HapticFeedbackType.heavyImpact';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _flushMessages() async {
  await Future<void>.delayed(Duration.zero);
  await Future<void>.delayed(Duration.zero);
}

Widget _wrap(Widget home, {bool disableAnimations = false}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: AppTheme.light(),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: disableAnimations),
    child: child!,
  ),
  home: home,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<MethodCall> vibrates;

  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
    AppHaptics.setEnabled(true);
    vibrates = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'HapticFeedback.vibrate') vibrates.add(call);
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    AppHaptics.setEnabled(true);
  });

  List<Object?> args() => [for (final call in vibrates) call.arguments];

  testWidgets(
    'Android consumes a gesture once and falls back only if unavailable',
    (tester) async {
      const channel = MethodChannel('companion/touch');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final events = <String>[];
      AppHaptics.androidBridge = true;
      addTearDown(() {
        AppHaptics.androidBridge = false;
        messenger.setMockMethodCallHandler(channel, null);
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'pulse');
        final args = call.arguments as Map;
        expect(args['intensity'], AppHaptics.defaultIntensity);
        events.add(args['kind'] as String);
        return args['kind'] != 'warning';
      });
      AppHaptics.select();
      AppHaptics.success();
      AppHaptics.warning();
      await tester.pump();
      expect(events, ['select', 'success', 'warning']);
      expect(args(), [_warning]);
      AppHaptics.setEnabled(false);
      AppHaptics.tap();
      expect(events, hasLength(3));
    },
  );
  group('semantic mapping', () {
    test('each method sends its one platform haptic', () async {
      AppHaptics.tap();
      await _flushMessages();
      expect(args(), [_tap]);

      vibrates.clear();
      AppHaptics.select();
      await _flushMessages();
      expect(args(), [_select]);

      vibrates.clear();
      AppHaptics.toggle();
      await _flushMessages();
      expect(args(), [_select]);

      vibrates.clear();
      AppHaptics.success();
      await _flushMessages();
      expect(args(), [_success]);

      vibrates.clear();
      AppHaptics.warning();
      await _flushMessages();
      expect(args(), [_warning]);

      vibrates.clear();
      AppHaptics.error();
      await _flushMessages();
      expect(args(), [_error]);

      vibrates.clear();
      AppHaptics.destructive();
      await _flushMessages();
      expect(args(), [_destructive]);
    });

    test('disabled mode silences every semantic method', () async {
      AppHaptics.setEnabled(false);
      AppHaptics.tap();
      AppHaptics.select();
      AppHaptics.toggle();
      AppHaptics.success();
      AppHaptics.warning();
      AppHaptics.error();
      AppHaptics.destructive();
      await _flushMessages();
      expect(vibrates, isEmpty);

      AppHaptics.setEnabled(true);
      AppHaptics.tap();
      await _flushMessages();
      expect(args(), [_tap]);
    });

    test('SettingsProvider persists the flag and applies it on load', () async {
      final settings = SettingsProvider();
      await settings.load();
      expect(settings.hapticFeedbackEnabled, isTrue);
      expect(AppHaptics.enabled, isTrue);

      await settings.setHapticFeedback(false);
      expect(settings.hapticFeedbackEnabled, isFalse);
      expect(AppHaptics.enabled, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('haptic_feedback'), isFalse);

      // A fresh provider reading the same store applies it to AppHaptics.
      AppHaptics.setEnabled(true);
      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.hapticFeedbackEnabled, isFalse);
      expect(AppHaptics.enabled, isFalse);

      // Enabling confirms itself with one light tap.
      vibrates.clear();
      await reloaded.setHapticFeedback(true);
      await _flushMessages();
      expect(reloaded.hapticFeedbackEnabled, isTrue);
      expect(AppHaptics.enabled, isTrue);
      expect(prefs.getBool('haptic_feedback'), isTrue);
      expect(args(), [_tap]);
    });
  });

  group('shared widgets', () {
    testWidgets('AppButton taps once when enabled and is silent disabled', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: Column(
              children: [
                AppButton.primary(label: 'Go', onPressed: () => taps++),
                const AppButton.primary(label: 'Off', onPressed: null),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      vibrates.clear();
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(args(), [_tap]);

      vibrates.clear();
      await tester.tap(find.text('Off'));
      await tester.pumpAndSettle();
      expect(vibrates, isEmpty);
    });

    testWidgets('AppSwitch and its settings row fire one selectionClick', (
      tester,
    ) async {
      useViewport(tester, const Size(412, 800));
      var changes = 0;
      var rowChanges = 0;
      await tester.pumpWidget(
        _wrap(
          Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppSwitch(value: false, onChanged: (_) => changes++),
                  SizedBox(
                    width: 412,
                    child: SettingsSwitchRow(
                      label: 'Setting',
                      value: false,
                      onChanged: (_) => rowChanges++,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      vibrates.clear();
      await tester.tap(find.byType(AppSwitch).first);
      await tester.pumpAndSettle();
      expect(changes, 1);
      expect(args(), [_select]);

      // Tapping the row text uses the row's InkWell: one buzz.
      vibrates.clear();
      await tester.tap(find.text('Setting'));
      await tester.pumpAndSettle();
      expect(rowChanges, 1);
      expect(args(), [_select]);

      // Tapping the inner switch does not double-buzz through the row.
      vibrates.clear();
      await tester.tap(find.byType(AppSwitch).last);
      await tester.pumpAndSettle();
      expect(rowChanges, 2);
      expect(args(), [_select]);
    });

    testWidgets('AppSnackBar announces its message as a live region', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => AppSnackBar.show(context, 'Saved'),
                  child: const Text('show'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('show'));
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
      final semantics = tester.widgetList<Semantics>(
        find.ancestor(of: find.text('Saved'), matching: find.byType(Semantics)),
      );
      expect(
        semantics.any(
          (node) => node.container && node.properties.liveRegion == true,
        ),
        isTrue,
      );
      await tester.pump(const Duration(seconds: 5));
    });
  });

  group('task completion', () {
    testWidgets('Save expense fires tap then success', (tester) async {
      useViewport(tester, const Size(360, 1733));
      final transactions = await tester.runAsync(() async {
        final provider = TransactionProvider();
        await provider.initialize();
        return provider;
      });
      final settings = await tester.runAsync(() async {
        final provider = SettingsProvider();
        await provider.load();
        return provider;
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions!,
            ),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings!),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: ThemeMode.dark,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => AddExpenseSheet.show(context),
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
      expect(find.byType(AddExpenseSheet), findsOneWidget);

      vibrates.clear();
      await tester.enterText(find.byType(TextFormField).first, '250');
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Save expense'));
        await Future<void>.delayed(const Duration(milliseconds: 700));
      });
      await _settle(tester);

      expect(find.byType(AddExpenseSheet), findsNothing);
      expect(args(), [_tap, _success]);
      expect(find.text('Expense saved'), findsOneWidget);
      final semantics = tester.widgetList<Semantics>(
        find.ancestor(
          of: find.text('Expense saved'),
          matching: find.byType(Semantics),
        ),
      );
      expect(
        semantics.any(
          (node) => node.container && node.properties.liveRegion == true,
        ),
        isTrue,
      );
    });

    testWidgets(
      'Daily check-in fires one success, announces the line, and clears it '
      'when the day changes',
      (tester) async {
        final day = DateTime(2026, 12, 22);
        final clockValue = ValueNotifier(day);
        addTearDown(clockValue.dispose);
        final prefs = await SharedPreferences.getInstance();
        final store = DailyCheckInStore(prefs);
        await store.checkIn(shiftDay(day, -2));
        await store.checkIn(shiftDay(day, -1));
        useViewport(tester, const Size(360, 800));

        await withClock(Clock.fixed(day), () async {
          await tester.pumpWidget(
            _wrap(DailyCheckInScreen(store: store, day: clockValue)),
          );
          await _settle(tester);
          vibrates.clear();

          await tester.tap(find.byKey(const ValueKey('check-in-today')));
          await tester.pump();
          await tester.pump();
          await _settle(tester);

          expect(find.text('Checked in today'), findsOneWidget);
          expect(
            args().where((value) => value == _success).length,
            1,
            reason: 'a milestone still fires one success per tap',
          );
          expect(args(), [_tap, _success]);

          final semantics = tester.widgetList<Semantics>(
            find.ancestor(
              of: find.text('Checked in today'),
              matching: find.byType(Semantics),
            ),
          );
          expect(
            semantics.any(
              (node) => node.container && node.properties.liveRegion == true,
            ),
            isTrue,
          );

          clockValue.value = shiftDay(day, 1);
          await tester.pump();
          expect(find.text('Checked in today'), findsNothing);
        });
      },
    );

    testWidgets('Journey replay transport uses tap for play and select for '
        'speed and steps', (tester) async {
      final start = DateTime(2026, 12, 20, 9);
      TrackPoint point(int seconds, double x) => TrackPoint(
        latitude: 20,
        longitude: 70 + x,
        at: start.add(Duration(seconds: seconds)),
      );
      final points = [
        point(0, 0),
        point(60, .01),
        point(3600, 1),
        point(3660, 1.01),
      ];
      final trip = Journey(
        id: 'trip',
        origin: 'Home',
        destination: 'Town',
        startTime: start,
        endTime: points.last.at,
        completed: true,
      );
      final replay = JourneyReplay.from(
        trip,
        JourneyTrack(
          journeyId: trip.id,
          points: points,
          updatedAt: points.last.at,
        ),
      )!;
      useViewport(tester, const Size(360, 640));

      await tester.pumpWidget(
        _wrap(JourneyReplayScreen(replay: replay, title: 'Town')),
      );
      await tester.pumpAndSettle();
      vibrates.clear();

      // Pressing Play fires one tap. Finishing playback adds nothing: no
      // per-frame or playback-end haptics.
      await tester.tap(find.byTooltip('Play'));
      await tester.pumpAndSettle();
      expect(args(), [_tap]);

      vibrates.clear();
      await tester.tap(find.text('1×'));
      await tester.pump();
      expect(args(), [_select]);

      vibrates.clear();
      await tester.tap(find.byTooltip('Fit route'));
      await tester.pump();
      expect(args(), [_tap]);

      // Reduced motion exposes the step buttons instead of Play.
      await tester.pumpWidget(
        _wrap(
          JourneyReplayScreen(
            key: const ValueKey('replay-reduced'),
            replay: replay,
            title: 'Town',
          ),
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      vibrates.clear();
      await tester.tap(find.byTooltip('Step forward'));
      await tester.pump();
      expect(args(), [_select]);
    });
  });

  group('settings switch', () {
    testWidgets('OFF silences the next control and persists false', (
      tester,
    ) async {
      final settings = SettingsProvider();
      await settings.load();
      useViewport(tester, const Size(412, 800));
      var taps = 0;

      await tester.pumpWidget(
        ChangeNotifierProvider<SettingsProvider>.value(
          value: settings,
          child: _wrap(
            Scaffold(
              body: Center(
                child: SizedBox(
                  width: 412,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Consumer<SettingsProvider>(
                        builder: (context, value, _) => SettingsSwitchRow(
                          key: const ValueKey('settings-row-haptic-feedback'),
                          label: 'Haptic feedback',
                          supporting:
                              'Light vibration on taps, selections and saves',
                          value: value.hapticFeedbackEnabled,
                          onChanged: value.setHapticFeedback,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AppButton.primary(
                        label: 'Tap me',
                        onPressed: () => taps++,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      vibrates.clear();
      await tester.tap(find.byType(AppSwitch));
      await tester.pumpAndSettle();
      expect(settings.hapticFeedbackEnabled, isFalse);
      expect(args(), [_select]);

      vibrates.clear();
      await tester.tap(find.text('Tap me'));
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(vibrates, isEmpty);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('haptic_feedback'), isFalse);
      expect(AppHaptics.enabled, isFalse);
    });
  });
}
