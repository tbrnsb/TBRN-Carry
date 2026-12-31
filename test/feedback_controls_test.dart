import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/printer_audio.dart';
import 'package:flutter/services.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/widgets/feedback_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('detect disabled Android touch feedback and recheck on resume', (
    t,
  ) async {
    const channel = MethodChannel('companion/touch');
    final messenger = t.binding.defaultBinaryMessenger;
    var blocked = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') {
        return blocked
            ? 'Android touch feedback is off · Media volume 8/15'
            : 'Motor detected';
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    addTearDown(settings.dispose);
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: const MaterialApp(home: Scaffold(body: FeedbackControls())),
      ),
    );
    await t.tap(find.text('Vibration and volume'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Android touch feedback is off'),
      findsOneWidget,
    );
    expect(
      t
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Test two pulses'),
          )
          .onPressed,
      isNull,
    );
    blocked = false;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.textContaining('Android touch feedback is off'), findsNothing);
    expect(
      t
          .widget<TextButton>(
            find.widgetWithText(TextButton, 'Test two pulses'),
          )
          .onPressed,
      isNotNull,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets(
    'Android defaults to touch pulses and respects an explicit switch back',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      final reloaded = SettingsProvider();
      addTearDown(settings.dispose);
      addTearDown(reloaded.dispose);
      final previous = AppHaptics.direct;
      addTearDown(() => AppHaptics.direct = previous);
      await settings.load();
      expect(settings.directHaptics, isTrue);
      await settings.setDirectHaptics(false);
      AppHaptics.direct = true;
      await reloaded.load();
      expect(reloaded.directHaptics, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'sliders sample on release, persist levels and mute both platform calls at zero',
    (tester) async {
      SharedPreferences.setMockInitialValues({'haptic_direct': false});
      final messenger = tester.binding.defaultBinaryMessenger;
      const touch = MethodChannel('companion/touch');
      const receipt = MethodChannel('companion/receipt');
      final pulses = <MethodCall>[], sounds = <MethodCall>[];
      final bridge = AppHaptics.androidBridge;
      AppHaptics.androidBridge = true;
      messenger.setMockMethodCallHandler(touch, (call) async {
        if (call.method == 'status') return 'Adjustable vibration';
        pulses.add(call);
        return call.method == 'preview' ? 'Testing pulse' : true;
      });
      messenger.setMockMethodCallHandler(receipt, (call) async {
        sounds.add(call);
        return call.method == 'preview' ? 'Testing audio' : null;
      });
      addTearDown(() {
        AppHaptics.androidBridge = bridge;
        AppHaptics.direct = false;
        AppHaptics.intensity = AppHaptics.defaultIntensity;
        PrinterAudio.volume = PrinterAudio.defaultVolume;
        messenger.setMockMethodCallHandler(touch, null);
        messenger.setMockMethodCallHandler(receipt, null);
      });
      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await settings.load();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: settings,
          child: const MaterialApp(home: Scaffold(body: FeedbackControls())),
        ),
      );
      await tester.tap(find.text('Vibration and volume'));
      await tester.pumpAndSettle();
      Future<void> selectLevel(String label, double target) async {
        final slider = find.byKey(ValueKey('feedback-$label'));
        if (slider.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            slider,
            label == 'Volume' ? -120 : 120,
            scrollable: find.byType(Scrollable).first,
            maxScrolls: 8,
          );
        }
        await Scrollable.ensureVisible(tester.element(slider), alignment: .5);
        await tester.pumpAndSettle();
        final control = tester.widget<Slider>(slider);
        control.onChanged!(target);
        await tester.pump();
        expect(find.text('${target.round()}%'), findsWidgets);
        control.onChangeEnd!(target);
        await tester.pumpAndSettle();
      }

      await selectLevel('Volume', 55);
      expect(sounds.single.arguments, 55);
      expect(sounds.single.method, 'preview');
      await selectLevel('Intensity', 85);
      expect(pulses.single.arguments, {'kind': 'tap', 'intensity': 85});
      expect(pulses.single.method, 'preview');
      final reloaded = SettingsProvider();
      addTearDown(reloaded.dispose);
      await reloaded.load();
      expect(reloaded.printerVolume, 55);
      expect(reloaded.hapticIntensity, 85);
      AppHaptics.success();
      await PrinterAudio.play();
      await tester.pumpAndSettle();
      expect(sounds.last.method, 'feed');
      expect(sounds.last.arguments, 55);
      expect(pulses.last.method, 'pulse');
      expect(pulses.last.arguments, {'kind': 'success', 'intensity': 85});
      await tester.tap(find.text('Test two pulses'));
      await tester.pumpAndSettle();
      expect(pulses.last.arguments, {'kind': 'motor', 'intensity': 85});
      await tester.tap(find.byKey(const ValueKey('direct-haptics')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Test two pulses'));
      await tester.pumpAndSettle();
      expect(pulses.last.arguments, {
        'kind': 'motor',
        'intensity': 85,
        'direct': true,
      });
      expect(
        (await SharedPreferences.getInstance()).getBool('haptic_direct'),
        true,
      );
      AppHaptics.direct = false;
      await reloaded.load();
      AppHaptics.select();
      await tester.pumpAndSettle();
      expect(pulses.last.method, 'pulse');
      expect(pulses.last.arguments, {
        'kind': 'select',
        'intensity': 85,
        'direct': true,
      });
      await selectLevel('Intensity', 0);
      await selectLevel('Volume', 0);
      AppHaptics.tap();
      await PrinterAudio.play();
      await tester.pumpAndSettle();
      expect(pulses, hasLength(5));
      expect(sounds, hasLength(2));
      expect(tester.takeException(), isNull);
    },
  );
}
