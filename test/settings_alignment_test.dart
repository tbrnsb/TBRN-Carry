import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_switch.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// One label edge, one value edge, on the settings page.
///
/// The page is a single column of rows: the section heading, every row label
/// and the trailing control should sit on two vertical lines. A row that
/// brings its own inset or its own trailing glyph breaks the column even when
/// it is individually tidy.
void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Widget app() => MultiProvider(
    providers: [
      ChangeNotifierProvider(create: (_) => ChecklistProvider()),
      ChangeNotifierProvider(create: (_) => JourneyProvider()),
      ChangeNotifierProvider(create: (_) => LocationProvider()),
      ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ChangeNotifierProvider(create: (_) => BudgetProvider()),
      ChangeNotifierProvider(create: (_) => SavingsProvider()),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.darkFor(AppPalette.solitude),
      home: const SettingsScreen(showAllSettings: true),
    ),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The notifications probe is a bounded platform wait; drain it so no timer
    // outlives the test.
    await tester.pump(const Duration(seconds: 5));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder controlOf(String key, IconData icon) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.byIcon(icon),
  );

  Finder labelOf(String key, String label) => find.descendant(
    of: find.byKey(ValueKey(key)),
    matching: find.text(label),
  );

  /// Runs for 412 and 360: the two widths where a trailing control can fall
  /// off the page or a FittedBox can stop hugging its edge.
  for (final width in [412.0, 360.0]) {
    testWidgets('label and value edges hold at ${width.toInt()}dp', (
      tester,
    ) async {
      usePhoneLayout(tester, Size(width, 3200));
      await tester.pumpWidget(app());
      await settle(tester);

      final page = tester.getRect(find.byType(ListView));
      final labelEdge = page.left + AppSpacing.md;
      final valueEdge = page.right - AppSpacing.md;

      // The trailing thing in each row. Display's value has no chevron; the
      // option, the two navigation rows and the switch end at the same edge.
      final trailing = <String, Finder>{
        'Display value': find.descendant(
          of: find.byKey(const ValueKey('settings-display-scale')),
          matching: find.text('1.0×'),
        ),
        'Theme chevron': controlOf(
          'settings-row-theme',
          Icons.expand_more_rounded,
        ),
        'Widgets chevron': controlOf(
          'settings-row-widgets',
          Icons.chevron_right_rounded,
        ),
        'Nudge voice chevron': controlOf(
          'settings-row-nudge-voice',
          Icons.chevron_right_rounded,
        ),
        'Switch': find.descendant(
          of: find.byKey(const ValueKey('settings-row-hide-widget-amounts')),
          matching: find.byType(AppSwitch),
        ),
      };
      for (final entry in trailing.entries) {
        expect(entry.value, findsOneWidget, reason: '${entry.key} is missing');
        expect(
          tester.getRect(entry.value).right,
          closeTo(valueEdge, 1),
          reason: '${entry.key} does not end on the value edge',
        );
      }

      // The Notifications row's state is a value on the same column as the
      // Appearance values, not a word floating in the middle of the row.
      final notificationState = find.descendant(
        of: find.byKey(const ValueKey('settings-row-notifications')),
        matching: find.byKey(const ValueKey('settings-notifications-state')),
      );
      final themeValue = find.descendant(
        of: find.byKey(const ValueKey('settings-row-theme')),
        matching: find.text(AppTheme.defaultPalette.label),
      );
      expect(notificationState, findsOneWidget);
      expect(themeValue, findsOneWidget);
      expect(
        tester.getRect(notificationState).right,
        closeTo(tester.getRect(themeValue).right, 1),
        reason: 'the notification state does not end on the value edge',
      );

      // The labels all start on the section heading's edge.
      final labels = <String, Finder>{
        'Display section': find.text('Display'),
        'Appearance section': find.text('Appearance'),
        'Widgets section': find.text('Widgets').first,
        'Display row': find.descendant(
          of: find.byKey(const ValueKey('settings-display-scale')),
          matching: find.text('Display scale'),
        ),
        'Theme row': labelOf('settings-row-theme', 'Theme'),
        'Widgets row': labelOf('settings-row-widgets', 'Choose a preset'),
        'Nudge voice row': labelOf('settings-row-nudge-voice', 'Nudge voice'),
        'Switch row': labelOf(
          'settings-row-hide-widget-amounts',
          'Hide widget amounts',
        ),
      };
      for (final entry in labels.entries) {
        expect(entry.value, findsWidgets, reason: '${entry.key} is missing');
        expect(
          tester.getTopLeft(entry.value.first).dx,
          closeTo(labelEdge, 1),
          reason: '${entry.key} does not start on the label edge',
        );
      }

      // Every VALUE ends on the same line, including the App icon row: its
      // 24dp preview sits in the label row, so the value and chevron stay on
      // this column alongside Theme and Number format.
      final values = <String, Finder>{
        'Theme': labelOf('settings-row-theme', AppTheme.defaultPalette.label),
        'Brightness': labelOf('settings-row-brightness', 'System'),
        'App icon': labelOf('settings-row-app-icon', 'Stays as is'),
        'Number format': labelOf('settings-row-number-style', 'Auto'),
        'Currency': labelOf('settings-row-currency', 'Rs.'),
      };
      for (final entry in values.entries) {
        expect(
          entry.value,
          findsOneWidget,
          reason: '${entry.key} has no value',
        );
        expect(
          tester.getRect(entry.value).right,
          closeTo(tester.getRect(values['Theme']!).right, 0.5),
          reason: '${entry.key}\'s value does not end on the value column',
        );
      }

      // Two switches in DIFFERENT states, one size. Material's M3 switch grows
      // its thumb when it is on, which is what made Settings look like it had
      // two switch styles.
      Finder switchTrack(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byKey(AppSwitch.trackKey),
      );
      Finder switchThumb(String key) => find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byKey(AppSwitch.thumbKey),
      );
      const offRow = 'settings-row-hide-widget-amounts';
      const onRow = 'settings-row-record-path';
      expect(switchTrack(offRow), findsOneWidget);
      expect(switchTrack(onRow), findsOneWidget);
      expect(tester.getSize(switchTrack(offRow)), const Size(44, 26));
      expect(tester.getSize(switchTrack(onRow)), const Size(44, 26));
      expect(tester.getSize(switchThumb(offRow)), const Size(20, 20));
      expect(tester.getSize(switchThumb(onRow)), const Size(20, 20));

      // With no caption the switch shares the LABEL's centre line — the row's
      // own axis — rather than hanging from the label's box top. That is the
      // alignment the device showed as a switch floating above its words.
      final switchLabel = tester.getRect(
        labelOf(offRow, 'Hide widget amounts'),
      );
      final trackRect = tester.getRect(switchTrack(offRow));
      expect(
        (trackRect.center.dy - switchLabel.center.dy).abs(),
        lessThanOrEqualTo(0.5),
        reason: 'the switch is not on the label\'s centre line',
      );

      // 52dp rows. Display scale is taller because its slider is part of the
      // row; the nav and switch rows share the same band.
      for (final key in [
        'settings-row-theme',
        'settings-row-widgets',
        'settings-row-nudge-voice',
        'settings-row-hide-widget-amounts',
      ]) {
        expect(
          tester.getSize(find.byKey(ValueKey(key))).height,
          closeTo(key == 'settings-row-hide-widget-amounts' ? 56 : 52, 0.5),
          reason: '$key uses a different row height',
        );
      }

      // The Data expansion's built-in trailing arrow is a row control too.
      final dataArrow = find.descendant(
        of: find.byKey(const ValueKey('settings-data-toggle')),
        matching: find.byIcon(Icons.expand_more),
      );
      expect(dataArrow, findsOneWidget);
      expect(
        tester.getRect(dataArrow).right,
        closeTo(valueEdge, 1),
        reason: 'the Data expansion arrow does not end on the value edge',
      );

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the edges hold at 360dp and 1.5x text', (tester) async {
    usePhoneLayout(tester, const Size(360, 3400));
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(app());
    await settle(tester);

    // The same value column, on the cramped phone at large text: the App icon
    // row's value wraps to two lines there and still ends on Theme's edge.
    final values = <String, Finder>{
      'Theme': labelOf('settings-row-theme', AppTheme.defaultPalette.label),
      'App icon': labelOf('settings-row-app-icon', 'Stays as is'),
      'Number format': labelOf('settings-row-number-style', 'Auto'),
    };
    for (final entry in values.entries) {
      expect(entry.value, findsOneWidget, reason: '${entry.key} has no value');
      expect(
        tester.getRect(entry.value).right,
        closeTo(tester.getRect(values['Theme']!).right, 0.5),
        reason: '${entry.key}\'s value does not end on the value column',
      );
    }
    expect(
      tester
          .getRect(
            find.descendant(
              of: find.byKey(const ValueKey('settings-row-app-icon')),
              matching: find.byIcon(Icons.chevron_right_rounded),
            ),
          )
          .right,
      closeTo(tester.getRect(find.byType(ListView)).right - AppSpacing.md, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the edges hold at 1.6x text', (tester) async {
    usePhoneLayout(tester, const Size(412, 3200));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(app());
    await settle(tester);

    final page = tester.getRect(find.byType(ListView));
    final valueEdge = page.right - AppSpacing.md;
    for (final finder in [
      find.descendant(
        of: find.byKey(const ValueKey('settings-display-scale')),
        matching: find.text('1.0×'),
      ),
      controlOf('settings-row-theme', Icons.expand_more_rounded),
      controlOf('settings-row-widgets', Icons.chevron_right_rounded),
      controlOf('settings-row-nudge-voice', Icons.chevron_right_rounded),
    ]) {
      expect(tester.getRect(finder).right, closeTo(valueEdge, 1));
    }
    expect(tester.takeException(), isNull);
  });
}
