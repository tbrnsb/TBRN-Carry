import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/settings/nudge_voice_screen.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';

import 'test_viewports.dart';

/// The Nudge voice screen: one 170dp preview, five rows, one persisted
/// preference.
void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  Widget app(SettingsProvider settings) =>
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settings,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.dark(),
          home: const NudgeVoiceScreen(),
        ),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder inPreview(String text) => find.descendant(
    of: find.byKey(const ValueKey('nudge-voice-preview')),
    matching: find.text(text),
  );

  testWidgets('the preview and all five voices are on the screen', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = SettingsProvider();
    await settings.load();

    await tester.pumpWidget(app(settings));
    await settle(tester);

    expect(find.text('Nudge voice'), findsOneWidget);
    expect(find.byKey(const ValueKey('nudge-voice-preview')), findsOneWidget);
    expect(find.byKey(const ValueKey('nudge-voice-log')), findsOneWidget);

    for (final voice in NudgeVoice.values) {
      expect(
        find.byKey(ValueKey('nudge-voice-${voice.name}')),
        findsOneWidget,
        reason: '${voice.label} is missing',
      );
      expect(find.text(voice.label), findsOneWidget);
    }

    // The board's five lines, verbatim.
    expect(NudgeVoice.gentle.sample, 'Anything to add today?');
    expect(NudgeVoice.sassy.sample, 'I will stop asking now.');
    expect(NudgeVoice.dramatic.sample, 'The ledger has gone silent.');
    expect(NudgeVoice.plain.sample, 'Nothing logged today.');
    expect(NudgeVoice.off.sample, 'Nudges are off.');

    // Default is Sassy, in both the preview and its row.
    expect(inPreview(NudgeVoice.sassy.sample), findsOneWidget);
    expect(find.text(NudgeVoice.sassy.sample), findsNWidgets(2));
    // Off has no supporting line under its name, so its sample is not drawn
    // until the voice is selected.
    expect(find.text(NudgeVoice.off.sample), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the rows are 68dp, Off is 56dp, and the radio fills', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = SettingsProvider();
    await settings.load();

    await tester.pumpWidget(app(settings));
    await settle(tester);

    for (final voice in NudgeVoice.values) {
      expect(
        tester
            .getSize(find.byKey(ValueKey('nudge-voice-${voice.name}')))
            .height,
        voice.enabled ? 68 : 56,
        reason: '${voice.label} has the wrong row height',
      );
    }

    final roles = DesignRoles.of(
      tester.element(find.byKey(const ValueKey('nudge-voice-gentle'))),
    );
    // The selected Sassy square is the 6dp primary stop, not a 2dp outline.
    final squares = tester.widgetList<Container>(
      find.descendant(
        of: find.byKey(const ValueKey('nudge-voice-sassy')),
        matching: find.byType(Container),
      ),
    );
    expect(squares, isNotEmpty);
    final selected = squares.firstWhere(
      (container) =>
          container.decoration is BoxDecoration &&
          (container.decoration! as BoxDecoration).borderRadius ==
              BorderRadius.circular(10),
    );
    final border =
        ((selected.decoration! as BoxDecoration).border! as Border).top;
    expect(border.width, 6);
    expect(border.color, roles.primary);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap persists the voice and updates the preview', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = SettingsProvider();
    await settings.load();

    await tester.pumpWidget(app(settings));
    await settle(tester);

    expect(inPreview(NudgeVoice.sassy.sample), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nudge-voice-dramatic')));
    await settle(tester);

    expect(settings.nudgeVoice, NudgeVoice.dramatic);
    expect(inPreview(NudgeVoice.dramatic.sample), findsOneWidget);
    expect(inPreview(NudgeVoice.sassy.sample), findsNothing);

    final reloaded = SettingsProvider();
    await reloaded.load();
    expect(reloaded.nudgeVoice, NudgeVoice.dramatic);

    await tester.tap(find.byKey(const ValueKey('nudge-voice-off')));
    await settle(tester);
    expect(settings.nudgeVoice, NudgeVoice.off);
    expect(inPreview(NudgeVoice.off.sample), findsOneWidget);

    final offAgain = SettingsProvider();
    await offAgain.load();
    expect(offAgain.nudgeVoice, NudgeVoice.off);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Log now opens the add-transaction chooser', (tester) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = SettingsProvider();
    await settings.load();

    await tester.pumpWidget(app(settings));
    await settle(tester);

    await tester.tap(find.byKey(const ValueKey('nudge-voice-log')));
    await tester.pumpAndSettle();

    expect(find.text('Add transaction'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('360dp at 1.6x text holds', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final settings = SettingsProvider();
    await settings.load();

    await tester.pumpWidget(app(settings));
    await settle(tester);

    expect(find.byKey(const ValueKey('nudge-voice-preview')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
