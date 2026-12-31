import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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
import 'package:daily_companion/screens/app_icon_screen.dart';
import 'package:daily_companion/screens/settings_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The App icon row on the quiet Settings page: where it sits, what it says,
/// and that it opens the editor.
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

  Future<SettingsProvider> loadedSettings() async {
    final settings = SettingsProvider();
    await settings.load();
    return settings;
  }

  Widget app(SettingsProvider settings, {double textScale = 1.0}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ChangeNotifierProvider(create: (_) => BudgetProvider()),
        ChangeNotifierProvider(create: (_) => SavingsProvider()),
        ChangeNotifierProvider<SettingsProvider>.value(value: settings),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.darkFor(AppPalette.solitude),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: const SettingsScreen(showAllSettings: true),
      ),
    );
  }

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

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      120,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 60,
    );
    await settle(tester);
  }

  const rowKey = ValueKey('settings-row-app-icon');
  final appRow = find.byKey(rowKey);
  final brightnessRow = find.byKey(const ValueKey('settings-row-brightness'));
  final themeRow = find.byKey(const ValueKey('settings-row-theme'));

  Finder valueIn(Key row, String text) =>
      find.descendant(of: find.byKey(row), matching: find.text(text));

  testWidgets('the row sits after Brightness and shares Theme\'s height', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = await loadedSettings();
    // Solitude has an icon, so the row carries no Generic supporting line and
    // sits on Theme's 52dp band.
    await settings.setPalette(AppPalette.solitude);
    await tester.pumpWidget(app(settings));
    await settle(tester);

    expect(appRow, findsOneWidget);
    expect(brightnessRow, findsOneWidget);
    expect(
      tester.getTopLeft(appRow).dy - tester.getRect(brightnessRow).bottom,
      closeTo(1, 1),
      reason: 'App icon is not the row directly after Brightness',
    );

    // The 24dp preview lives in the label row, so it cannot make this row
    // taller than the ones above it or move the value off their column.
    final preview = find.descendant(
      of: appRow,
      matching: find.byType(AppIconPreview),
    );
    expect(preview, findsOneWidget);
    expect(tester.widget<AppIconPreview>(preview).size, 24);
    expect(tester.widget<AppIconPreview>(preview).palette, AppPalette.solitude);
    expect(
      tester.getSize(appRow).height,
      closeTo(tester.getSize(themeRow).height, 0.5),
      reason: 'the App icon row is not on Theme\'s 52dp band',
    );
  });

  testWidgets('the value ends on Number format\'s edge', (tester) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = await loadedSettings();
    await settings.setPalette(AppPalette.solitude);
    await tester.pumpWidget(app(settings));
    await settle(tester);
    await scrollTo(tester, appRow);

    final appValue = valueIn(rowKey, 'Follow theme');
    final numberValue = valueIn(
      const ValueKey('settings-row-number-style'),
      'Auto',
    );
    expect(appValue, findsOneWidget);
    expect(numberValue, findsOneWidget);
    expect(
      tester.getRect(appValue).right,
      closeTo(tester.getRect(numberValue).right, 0.5),
      reason: 'the App icon value does not end where the other values do',
    );
  });

  testWidgets('the label lines up with Theme and the value leads the chevron', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = await loadedSettings();
    await settings.setPalette(AppPalette.solitude);
    await tester.pumpWidget(app(settings));
    await settle(tester);
    await scrollTo(tester, appRow);

    final appLabel = find.descendant(
      of: appRow,
      matching: find.text('App icon'),
    );
    final themeLabel = find.descendant(
      of: find.byKey(const ValueKey('settings-row-theme')),
      matching: find.text('Theme'),
    );
    expect(
      tester.getTopLeft(appLabel).dx,
      closeTo(tester.getTopLeft(themeLabel).dx, 0.5),
      reason: 'the App icon label is still inset by a leading slot',
    );

    // The preview follows the label, before the trailing value and chevron.
    final preview = find.descendant(
      of: appRow,
      matching: find.byType(AppIconPreview),
    );
    expect(
      tester.getTopLeft(preview).dx,
      greaterThan(tester.getRect(appLabel).right),
      reason: 'the preview is not immediately after the label',
    );

    final value = find.descendant(
      of: appRow,
      matching: find.text('Follow theme'),
    );
    final chevron = find.descendant(
      of: appRow,
      matching: find.byIcon(Icons.chevron_right_rounded),
    );
    expect(
      tester.getRect(value).right,
      lessThan(tester.getRect(chevron).left),
      reason: 'the value is not before the chevron',
    );
    expect(
      tester.getRect(preview).right,
      lessThan(tester.getRect(value).left),
      reason: 'the preview pushed into the trailing value column',
    );
    // The four-state value and the chevron are what the row keeps.
    expect(value, findsOneWidget);
    expect(chevron, findsOneWidget);
    expect(
      tester.getRect(chevron).right,
      closeTo(tester.getRect(appRow).right, 0.5),
      reason: 'the chevron is not on the row\'s right edge',
    );
  });

  testWidgets('the value states follow the provider', (tester) async {
    usePhoneLayout(tester, const Size(412, 2600));

    const cases =
        <
          String,
          ({bool follow, bool mono, AppPalette? fixed, AppPalette preview})
        >{
          'Follow theme': (
            follow: true,
            mono: false,
            fixed: null,
            preview: AppPalette.solitude,
          ),
          'Follow theme · Monochrome': (
            follow: true,
            mono: true,
            fixed: null,
            preview: AppPalette.solitude,
          ),
          'Catppuccin': (
            follow: false,
            mono: false,
            fixed: AppPalette.catppuccin,
            preview: AppPalette.catppuccin,
          ),
          'Gruvbox · Monochrome': (
            follow: false,
            mono: true,
            fixed: AppPalette.gruvbox,
            preview: AppPalette.gruvbox,
          ),
        };

    for (final entry in cases.entries) {
      SharedPreferences.setMockInitialValues({});
      final settings = await loadedSettings();
      if (entry.value.follow) {
        // Follow + Generic reads "Stays as is"; a palette with artwork is the
        // state that reads "Follow theme".
        await settings.setPalette(AppPalette.solitude);
      }
      if (entry.value.fixed != null) {
        await settings.setIconFixedPalette(entry.value.fixed!);
      }
      if (!entry.value.follow) {
        await settings.setIconFollowsTheme(false);
      }
      if (entry.value.mono) {
        await settings.setIconMono(true);
      }

      await tester.pumpWidget(app(settings));
      await settle(tester);
      await scrollTo(tester, appRow);

      expect(
        find.descendant(of: appRow, matching: find.text(entry.key)),
        findsOneWidget,
        reason: 'expected the row value "${entry.key}"',
      );
      final preview = find.descendant(
        of: appRow,
        matching: find.byType(AppIconPreview),
      );
      expect(
        preview,
        findsOneWidget,
        reason: 'the row drew no preview for "${entry.key}"',
      );
      final widget = tester.widget<AppIconPreview>(preview);
      expect(widget.size, 24);
      expect(
        widget.palette,
        entry.value.preview,
        reason: 'the preview does not show the effective pack',
      );
      expect(widget.mono, entry.value.mono);
    }
  });

  testWidgets('following Generic reads Stays as is and explains why', (
    tester,
  ) async {
    for (final mono in [false, true]) {
      usePhoneLayout(tester, const Size(412, 3000));
      SharedPreferences.setMockInitialValues({});
      final settings = await loadedSettings();
      await settings.setPalette(AppPalette.generic);
      if (mono) await settings.setIconMono(true);

      await tester.pumpWidget(app(settings));
      await settle(tester);
      await scrollTo(tester, appRow);

      final value = mono ? 'Stays as is · Monochrome' : 'Stays as is';
      expect(
        find.descendant(of: appRow, matching: find.text(value)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: appRow,
          matching: find.text('Generic keeps your current icon.'),
        ),
        findsOneWidget,
      );
      final preview = find.descendant(
        of: appRow,
        matching: find.byType(AppIconPreview),
      );
      expect(preview, findsOneWidget);
      expect(
        tester.widget<AppIconPreview>(preview).palette,
        AppPalette.gruvbox,
        reason: 'following Generic shows the last applied pack',
      );
      expect(tester.widget<AppIconPreview>(preview).mono, mono);
    }
  });

  testWidgets('tapping the row opens the App icon screen', (tester) async {
    usePhoneLayout(tester, const Size(412, 2600));
    final settings = await loadedSettings();
    await tester.pumpWidget(app(settings));
    await settle(tester);
    await scrollTo(tester, appRow);

    await tester.tap(appRow);
    await settle(tester);

    expect(find.byType(AppIconScreen), findsOneWidget);
    expect(find.text('Yes, change it with my theme'), findsOneWidget);
    expect(find.text('No, keep one icon'), findsOneWidget);
  });

  testWidgets('360dp at 1.5x wraps the value instead of shrinking it', (
    tester,
  ) async {
    usePhoneLayout(
      tester,
      TestViewports.phoneSmall,
      because: 'the App icon Settings row at 1.5x text',
    );

    const cases = <String, ({bool follow, AppPalette fixed})>{
      'Follow theme · Monochrome': (follow: true, fixed: AppPalette.solitude),
      'Catppuccin · Monochrome': (follow: false, fixed: AppPalette.catppuccin),
    };

    for (final entry in cases.entries) {
      SharedPreferences.setMockInitialValues({});
      final settings = await loadedSettings();
      await settings.setPalette(entry.value.fixed);
      await settings.setIconFixedPalette(entry.value.fixed);
      if (!entry.value.follow) {
        await settings.setIconFollowsTheme(false);
      }
      await settings.setIconMono(true);

      await tester.pumpWidget(app(settings, textScale: 1.5));
      await settle(tester);
      await scrollTo(tester, appRow);

      final value = find.descendant(of: appRow, matching: find.text(entry.key));
      expect(
        value,
        findsOneWidget,
        reason: 'expected the value "${entry.key}"',
      );

      // The bug was a FittedBox shrinking the whole value below the 13sp floor.
      expect(
        find.ancestor(of: value, matching: find.byType(FittedBox)),
        findsNothing,
        reason: 'the value is still being scaled by a FittedBox',
      );
      expect(
        tester.widget<Text>(value).style!.fontSize,
        greaterThanOrEqualTo(13),
      );

      // It wraps to at most two lines and does not ellipsize.
      final paragraph = tester.renderObject<RenderParagraph>(value);
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '"${entry.key}" was ellipsized instead of wrapping',
      );
      expect(tester.takeException(), isNull);
    }
  });
}
