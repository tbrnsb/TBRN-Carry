import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/app_icon_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';

/// The Settings editor for the launcher icon.
///
/// Unlike the one-time setup, nothing here is staged: every tap is a provider
/// write. The provider is real, so a control that only redraws itself shows up
/// as a setting that did not move.
void main() {
  Future<SettingsProvider> freshSettings() async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    return settings;
  }

  Future<void> pumpScreen(
    WidgetTester tester,
    SettingsProvider settings,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settings,
        child: MaterialApp(
          theme: AppTheme.darkFor(settings.palette),
          home: const AppIconScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder fixedChip(AppPalette palette) =>
      find.byKey(ValueKey('fixed-icon-${palette.name}'));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('opens on follow-theme with no picker and no save step', (
    tester,
  ) async {
    final settings = await freshSettings();
    await settings.setPalette(AppPalette.solitude);
    await pumpScreen(tester, settings);

    expect(find.text('App icon'), findsOneWidget);
    expect(find.text('Yes, change it with my theme'), findsOneWidget);
    expect(find.text('No, keep one icon'), findsOneWidget);
    expect(
      find.text('The colour follows your theme. The icon style stays put.'),
      findsOneWidget,
    );
    expect(find.text('Icon preview'), findsOneWidget);
    expect(find.text('Solitude · Colour'), findsOneWidget);
    expect(
      find.text(
        'One colour, with the pocket cut out. Supported Android launchers '
        'can tint it.',
      ),
      findsOneWidget,
    );

    // The 64dp preview, not the Settings thumbnail.
    final preview = tester.widget<AppIconPreview>(find.byType(AppIconPreview));
    expect(preview.size, 64);
    expect(preview.palette, AppPalette.solitude);

    // Follow is on, so the fixed picker and its semantics are absent.
    expect(fixedChip(AppPalette.solitude), findsNothing);
    expect(find.text('Fixed icon'), findsNothing);

    // Changes apply immediately: there is no save step and no seen marker.
    expect(find.text('Save'), findsNothing);
    expect(find.byKey(const ValueKey('appearance-setup-save')), findsNothing);
  });

  testWidgets('following Generic shows the last applied icon and no mono '
      'switch', (tester) async {
    final settings = await freshSettings();
    await settings.setPalette(AppPalette.generic);
    await pumpScreen(tester, settings);

    expect(
      find.text('Generic has no launcher icon, so your icon stays as it is.'),
      findsOneWidget,
    );
    expect(find.text('Gruvbox · Colour'), findsOneWidget);
    expect(
      tester.widget<AppIconPreview>(find.byType(AppIconPreview)).palette,
      AppPalette.gruvbox,
    );
    expect(find.byKey(const ValueKey('icon-mono-block')), findsNothing);
    expect(
      find.text('Monochrome is kept for themes that have an icon.'),
      findsOneWidget,
    );

    // The fixed picker never lists Generic.
    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));
    expect(fixedChip(AppPalette.generic), findsNothing);
    for (final palette in AppPalette.values) {
      if (!palette.hasLauncherIcon) continue;
      expect(fixedChip(palette), findsOneWidget);
    }
  });

  testWidgets('turning follow off writes it and reveals the picker', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpScreen(tester, settings);

    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));

    expect(settings.iconFollowsTheme, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('app_icon_follows_theme'), isFalse);

    // The first No freezes the pack the user was looking at: Generic has no
    // artwork, so it is the last applied Gruvbox pack.
    expect(settings.iconFixedPalette, AppPalette.gruvbox);
    expect(prefs.getString('app_icon_fixed_palette'), 'gruvbox');

    for (final palette in AppPalette.values) {
      if (!palette.hasLauncherIcon) continue;
      expect(fixedChip(palette), findsOneWidget);
    }
    expect(find.text('Icon preview'), findsNothing);

    await tap(tester, find.byKey(const ValueKey('icon-follow-yes')));

    expect(settings.iconFollowsTheme, isTrue);
    expect(find.text('Icon preview'), findsOneWidget);
    expect(fixedChip(AppPalette.solitude), findsNothing);
  });

  testWidgets('picking a fixed palette persists and survives round-trips', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpScreen(tester, settings);

    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));
    await tap(tester, fixedChip(AppPalette.gruvbox));

    expect(settings.iconFixedPalette, AppPalette.gruvbox);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('app_icon_fixed_palette'), 'gruvbox');

    final semantics = tester.ensureSemantics();
    expect(
      tester
          .getSemantics(fixedChip(AppPalette.gruvbox))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    semantics.dispose();

    // Yes keeps the frozen choice; No shows it again unchanged.
    await tap(tester, find.byKey(const ValueKey('icon-follow-yes')));
    expect(find.text('Gruvbox · Colour'), findsOneWidget);

    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));
    expect(settings.iconFixedPalette, AppPalette.gruvbox);
    final semanticsAgain = tester.ensureSemantics();
    expect(
      tester
          .getSemantics(fixedChip(AppPalette.gruvbox))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    semanticsAgain.dispose();
  });

  testWidgets('at 1.5x a 360dp phone keeps the fixed labels whole', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    final settings = await freshSettings();
    await tester.pumpWidget(
      ChangeNotifierProvider<SettingsProvider>.value(
        value: settings,
        child: MaterialApp(
          theme: AppTheme.darkFor(settings.palette),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const AppIconScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));

    // Two columns at this width and scale, and the chip scales the whole name
    // rather than clipping it, so the longest palette never ends in an
    // ellipsis.
    final label = find.text('Catppuccin');
    expect(label, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(label);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('selected and unselected fixed chips are the same footprint', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpScreen(tester, settings);

    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));

    final previews = <AppPalette, Size>{};
    double? labelInset;
    for (final palette in AppPalette.values) {
      if (!palette.hasLauncherIcon) continue;
      final chip = fixedChip(palette);
      final preview = find.descendant(
        of: chip,
        matching: find.byType(AppIconPreview),
      );
      expect(preview, findsOneWidget);
      previews[palette] = tester.getSize(preview);

      final label = find.descendant(
        of: chip,
        matching: find.text(palette.label),
      );
      // The picker is now two rows at 4 columns, so compare the label's offset
      // INSIDE its chip rather than an absolute top across the whole grid.
      final inset = tester.getTopLeft(label).dy - tester.getTopLeft(chip).dy;
      labelInset ??= inset;
      expect(
        inset,
        closeTo(labelInset, 0.01),
        reason: '${palette.name} label moved when its ring appeared',
      );
    }

    final sizes = previews.values.toSet();
    expect(
      sizes,
      hasLength(1),
      reason: 'selected and unselected chips differ in footprint: $previews',
    );
    expect(sizes.single, const Size(78, 78));
  });

  testWidgets('the mono block is one toggled node and a label tap flips it', (
    tester,
  ) async {
    final settings = await freshSettings();
    await settings.setPalette(AppPalette.solitude);
    await pumpScreen(tester, settings);

    final handle = tester.ensureSemantics();
    final block = find.byKey(const ValueKey('icon-mono-block'));
    expect(block, findsOneWidget);

    var data = tester.getSemantics(block).getSemanticsData();
    expect(data.label, 'Monochrome icon');
    expect(data.flagsCollection.isToggled, Tristate.isFalse);
    expect(find.bySemanticsLabel('Monochrome icon'), findsOneWidget);

    await tester.tap(find.text('Monochrome icon'));
    await tester.pumpAndSettle();

    expect(settings.iconMono, isTrue);
    data = tester.getSemantics(block).getSemanticsData();
    expect(data.flagsCollection.isToggled, Tristate.isTrue);
    handle.dispose();
  });

  testWidgets('the mono switch persists and restyles the preview', (
    tester,
  ) async {
    final settings = await freshSettings();
    await settings.setPalette(AppPalette.solitude);
    await pumpScreen(tester, settings);

    await tap(tester, find.byKey(const ValueKey('icon-mono-block')));

    expect(settings.iconMono, isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('app_icon_mono'), isTrue);
    expect(find.text('Solitude · Monochrome'), findsOneWidget);
    expect(
      tester.widget<AppIconPreview>(find.byType(AppIconPreview)).mono,
      isTrue,
    );
  });

  testWidgets('the helper text switches with follow', (tester) async {
    final settings = await freshSettings();
    await settings.setPalette(AppPalette.solitude);
    await pumpScreen(tester, settings);

    expect(
      find.text('The colour follows your theme. The icon style stays put.'),
      findsOneWidget,
    );

    await tap(tester, find.byKey(const ValueKey('icon-follow-no')));

    expect(
      find.text('The colour follows your theme. The icon style stays put.'),
      findsNothing,
    );
    expect(
      find.text('This fixed icon will not change when your theme changes.'),
      findsOneWidget,
    );
  });

  testWidgets('provider changes made elsewhere refresh the previews', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpScreen(tester, settings);

    await settings.setPalette(AppPalette.catppuccin);
    await tester.pumpAndSettle();

    expect(find.text('Catppuccin · Colour'), findsOneWidget);
    expect(
      tester.widget<AppIconPreview>(find.byType(AppIconPreview)).palette,
      AppPalette.catppuccin,
    );

    await settings.setIconMono(true);
    await tester.pumpAndSettle();
    expect(find.text('Catppuccin · Monochrome'), findsOneWidget);
  });
}
