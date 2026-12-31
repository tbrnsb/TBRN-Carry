import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/appearance_setup_screen.dart';
import 'package:daily_companion/screens/theme_preview_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_controls.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';

import 'test_viewports.dart';

/// The one-time setup page: staged choices, live previews, and the two exits.
///
/// Every test starts on a fresh install (empty preferences), because that is the
/// only user this page is for. The provider is real — no mocked settings — so a
/// test that forgets to save shows up as a provider that still holds the
/// defaults.
void main() {
  Future<SettingsProvider> freshSettings() async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    return settings;
  }

  Future<void> pumpSetup(
    WidgetTester tester,
    SettingsProvider settings, {
    double textScale = 1.0,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkFor(settings.palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: _SetupLauncher(settings: settings),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-setup')));
    await tester.pumpAndSettle();
  }

  Finder themeCard(AppPalette palette) =>
      find.byKey(ValueKey('theme-card-${palette.name}'));

  Finder fixedChip(AppPalette palette) =>
      find.byKey(ValueKey('fixed-icon-${palette.name}'));

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('theme selection updates the live current icon', (tester) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    expect(find.text('Gruvbox · Colour'), findsOneWidget);

    await tapVisible(tester, themeCard(AppPalette.catppuccin));

    expect(find.text('Catppuccin · Colour'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppIconPreview &&
            widget.palette == AppPalette.catppuccin &&
            !widget.mono,
      ),
      findsOneWidget,
    );
    // Staged only: the provider is untouched until Save.
    expect(settings.palette, AppPalette.generic);
  });

  testWidgets('mono sticks when the theme changes', (tester) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    // Generic hides the mono switch, so stage a family that has artwork.
    await tapVisible(tester, themeCard(AppPalette.solitude));
    await tapVisible(tester, find.byKey(const ValueKey('icon-mono-block')));
    expect(find.text('Solitude · Monochrome'), findsOneWidget);

    await tapVisible(tester, themeCard(AppPalette.gruvbox));
    expect(find.text('Gruvbox · Monochrome'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppIconPreview && widget.palette == AppPalette.gruvbox,
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<AppIconPreview>(find.byType(AppIconPreview)).mono,
      isTrue,
    );
  });

  testWidgets('Save persists all four choices and the seen marker', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    await tapVisible(tester, themeCard(AppPalette.catppuccin));
    await tapVisible(tester, find.byKey(const ValueKey('icon-follow-no')));
    await tapVisible(tester, fixedChip(AppPalette.gruvbox));
    await tapVisible(tester, find.byKey(const ValueKey('icon-mono-block')));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-save')),
    );

    expect(settings.palette, AppPalette.catppuccin);
    expect(settings.iconFollowsTheme, isFalse);
    expect(settings.iconFixedPalette, AppPalette.gruvbox);
    expect(settings.iconMono, isTrue);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_palette_name'), 'catppuccin');
    expect(prefs.getBool('app_icon_follows_theme'), isFalse);
    expect(prefs.getString('app_icon_fixed_palette'), 'gruvbox');
    expect(prefs.getBool('app_icon_mono'), isTrue);
    expect(prefs.getBool('appearance_setup_seen'), isTrue);

    expect(find.byType(AppearanceSetupScreen), findsNothing);
  });

  testWidgets('Keep defaults writes only the seen marker', (tester) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    await tapVisible(tester, themeCard(AppPalette.gruvbox));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-keep-defaults')),
    );

    // Staged edits die with the page; nothing about the theme was persisted.
    expect(settings.palette, AppPalette.generic);
    expect(settings.iconFollowsTheme, isTrue);
    expect(settings.iconMono, isFalse);
    // Generic has no artwork, so the effective fixed icon is the Gruvbox pack.
    expect(settings.iconFixedPalette, AppPalette.gruvbox);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('appearance_setup_seen'), isTrue);
    expect(prefs.containsKey('theme_palette_name'), isFalse);
    expect(prefs.containsKey('theme_palette'), isFalse);
    expect(prefs.containsKey('app_icon_follows_theme'), isFalse);
    expect(prefs.containsKey('app_icon_fixed_palette'), isFalse);
    expect(prefs.containsKey('app_icon_mono'), isFalse);

    expect(find.byType(AppearanceSetupScreen), findsNothing);
  });

  testWidgets('the second exit says Skip for now until a choice is staged', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    expect(find.text('Skip for now'), findsOneWidget);
    expect(find.text('Discard changes'), findsNothing);
    expect(
      find.text(
        'You can change the theme and launcher icon later in Settings.',
      ),
      findsOneWidget,
    );

    // Generic has no icon, so the mono control is not offered until a family
    // with artwork is staged.
    await tapVisible(tester, themeCard(AppPalette.solitude));
    expect(
      find.text(
        'One colour, with the pocket cut out. Supported Android launchers '
        'can tint it.',
      ),
      findsOneWidget,
    );

    await tapVisible(tester, themeCard(AppPalette.gruvbox));
    expect(find.text('Discard changes'), findsOneWidget);
    expect(find.text('Skip for now'), findsNothing);

    // It still writes only the seen marker and leaves the staged edits alone.
    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-keep-defaults')),
    );
    expect(settings.palette, AppPalette.generic);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('appearance_setup_seen'), isTrue);
    expect(prefs.containsKey('theme_palette_name'), isFalse);
    expect(find.byType(AppearanceSetupScreen), findsNothing);
  });

  testWidgets('No reveals the picker and defaults it to the staged theme', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    expect(fixedChip(AppPalette.solitude), findsNothing);

    await tapVisible(tester, themeCard(AppPalette.catppuccin));
    await tapVisible(tester, find.byKey(const ValueKey('icon-follow-no')));

    expect(fixedChip(AppPalette.solitude), findsOneWidget);
    expect(fixedChip(AppPalette.catppuccin), findsOneWidget);
    expect(fixedChip(AppPalette.gruvbox), findsOneWidget);
    expect(fixedChip(AppPalette.dot), findsOneWidget);

    final semantics = tester.ensureSemantics();
    expect(
      tester
          .getSemantics(fixedChip(AppPalette.catppuccin))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
      reason: 'the first No freezes the theme currently staged',
    );
    semantics.dispose();
  });

  testWidgets('a fixed choice survives Yes to No round-trips', (tester) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    await tapVisible(tester, find.byKey(const ValueKey('icon-follow-no')));
    await tapVisible(tester, fixedChip(AppPalette.gruvbox));

    await tapVisible(tester, find.byKey(const ValueKey('icon-follow-yes')));
    expect(fixedChip(AppPalette.gruvbox), findsNothing);

    // A theme change while following never moves the frozen choice.
    await tapVisible(tester, themeCard(AppPalette.dot));
    await tapVisible(tester, find.byKey(const ValueKey('icon-follow-no')));

    final semantics = tester.ensureSemantics();
    expect(
      tester
          .getSemantics(fixedChip(AppPalette.gruvbox))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(
      tester
          .getSemantics(fixedChip(AppPalette.dot))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isFalse,
    );
    semantics.dispose();
  });

  testWidgets('Generic shows the no-icon note and keeps the mono value', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    await tapVisible(tester, themeCard(AppPalette.generic));

    expect(
      find.text('Generic has no launcher icon, so your icon stays as it is.'),
      findsOneWidget,
    );
    // The preview keeps showing the last pack that actually has artwork.
    expect(find.text('Gruvbox · Colour'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is AppIconPreview &&
            widget.palette == AppPalette.gruvbox &&
            !widget.mono,
      ),
      findsOneWidget,
    );
    // The mono switch is omitted, with its note; storage is untouched.
    expect(find.byKey(const ValueKey('icon-mono-block')), findsNothing);
    expect(
      find.text('Monochrome is kept for themes that have an icon.'),
      findsOneWidget,
    );
    expect(settings.iconMono, isFalse);
    expect(settings.palette, AppPalette.generic);
  });

  testWidgets('saving Generic leaves the launcher icon alone', (tester) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    await tapVisible(tester, themeCard(AppPalette.generic));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-save')),
    );

    expect(settings.palette, AppPalette.generic);
    expect(settings.iconFollowsTheme, isTrue);
    expect(settings.iconFixedPalette, AppPalette.gruvbox);
    expect(settings.iconLastAppliedPalette, AppPalette.gruvbox);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_palette_name'), 'generic');
    expect(prefs.getString('app_icon_last_applied_palette'), 'gruvbox');
    expect(prefs.containsKey('app_icon_follows_theme'), isFalse);
    expect(prefs.containsKey('app_icon_fixed_palette'), isFalse);
    expect(prefs.containsKey('app_icon_mono'), isFalse);
  });

  testWidgets(
    'first No while Generic is staged freezes the last applied pack',
    (tester) async {
      final settings = await freshSettings();
      await pumpSetup(tester, settings);

      await tapVisible(tester, themeCard(AppPalette.generic));
      await tapVisible(tester, find.byKey(const ValueKey('icon-follow-no')));

      // Generic is never offered as a fixed icon.
      expect(fixedChip(AppPalette.generic), findsNothing);
      final semantics = tester.ensureSemantics();
      expect(
        tester
            .getSemantics(fixedChip(AppPalette.gruvbox))
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
        reason: 'the first No freezes the last applied pack, not Generic',
      );
      semantics.dispose();

      await tapVisible(
        tester,
        find.byKey(const ValueKey('appearance-setup-save')),
      );
      expect(settings.iconFixedPalette, AppPalette.gruvbox);
      expect(settings.iconLastAppliedPalette, AppPalette.gruvbox);
    },
  );

  testWidgets('1.5x on a 360dp phone scrolls without overflow', (tester) async {
    usePhoneLayout(
      tester,
      TestViewports.phoneSmall,
      because: 'the setup page at 1.5x text',
    );
    final settings = await freshSettings();
    await pumpSetup(tester, settings, textScale: 1.5);

    await tester.drag(
      find.byKey(const ValueKey('appearance-setup-scroll')),
      const Offset(0, -3600),
    );
    await tester.pumpAndSettle();

    // The footer stays pinned, so both exits are reachable at the end of the
    // scroll without being part of it.
    expect(find.byKey(const ValueKey('appearance-setup-save')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('appearance-setup-keep-defaults')),
      findsOneWidget,
    );
  });

  testWidgets('360dp shows all ten theme cards without overflow', (
    tester,
  ) async {
    usePhoneLayout(
      tester,
      const Size(360, 800),
      because: 'the setup theme grid at its ten-card size',
    );
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    // The page is a SingleChildScrollView, so every card exists even below the
    // fold; the five Wrap runs are not clipped.
    expect(themeGridOrder, hasLength(10));
    for (final palette in themeGridOrder) {
      expect(themeCard(palette), findsOneWidget, reason: palette.name);
    }
    expect(tester.takeException(), isNull);

    // The last card is reachable after scrolling, and still no overflow.
    await tester.ensureVisible(themeCard(AppPalette.rosepine));
    await tester.pumpAndSettle();
    expect(themeCard(AppPalette.rosepine), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Preview opens the candidate without selecting the card', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    expect(
      tester
          .getSize(
            find.byKey(const ValueKey('theme-preview-action-catppuccin')),
          )
          .height,
      greaterThanOrEqualTo(48),
      reason: 'the card Preview action is a 48dp target',
    );

    await tapVisible(
      tester,
      find.byKey(const ValueKey('theme-preview-action-catppuccin')),
    );

    expect(find.byType(ThemePreviewScreen), findsOneWidget);
    expect(
      tester
          .widget<ThemePreviewScreen>(find.byType(ThemePreviewScreen))
          .palette,
      AppPalette.catppuccin,
    );

    // Back returns to setup with nothing staged. Save therefore keeps Generic.
    await tapVisible(tester, find.byKey(const ValueKey('theme-preview-back')));
    expect(find.byType(ThemePreviewScreen), findsNothing);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-save')),
    );
    expect(settings.palette, AppPalette.generic);
  });

  testWidgets('Use this theme stages the previewed family', (tester) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('theme-preview-action-catppuccin')),
    );
    await tapVisible(tester, find.byKey(const ValueKey('theme-preview-use')));

    expect(find.byType(ThemePreviewScreen), findsNothing);

    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-save')),
    );
    expect(settings.palette, AppPalette.catppuccin);
  });

  testWidgets('Back from Preview keeps the previously staged family', (
    tester,
  ) async {
    final settings = await freshSettings();
    await pumpSetup(tester, settings);

    // Stage Gruvbox by tapping its card, then look at Catppuccin and back out.
    await tapVisible(tester, themeCard(AppPalette.gruvbox));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('theme-preview-action-catppuccin')),
    );
    await tapVisible(tester, find.byKey(const ValueKey('theme-preview-back')));

    await tapVisible(
      tester,
      find.byKey(const ValueKey('appearance-setup-save')),
    );
    expect(settings.palette, AppPalette.gruvbox);
  });
  testWidgets('reduced motion lands the setup entrance at rest immediately', (
    tester,
  ) async {
    final settings = await freshSettings();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkFor(settings.palette),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: AppearanceSetupScreen(settings: settings),
          ),
        ),
      ),
    );
    await tester.pump();

    for (var i = 0; i < 2; i++) {
      expect(_revealOpacity(tester, 'appearance-setup-reveal-$i'), 1);
      expect(_revealOffset(tester, 'appearance-setup-reveal-$i'), 0);
    }
  });
}

double _revealOpacity(WidgetTester tester, String key) =>
    tester.widget<Opacity>(find.byKey(ValueKey(key))).opacity;

double _revealOffset(WidgetTester tester, String key) {
  final transform = tester.widget<Transform>(
    find
        .descendant(
          of: find.byKey(ValueKey(key)),
          matching: find.byType(Transform),
        )
        .first,
  );
  return transform.transform.getTranslation().y;
}

class _SetupLauncher extends StatelessWidget {
  const _SetupLauncher({required this.settings});

  final SettingsProvider settings;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: TextButton(
          key: const ValueKey('open-setup'),
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => AppearanceSetupScreen(settings: settings),
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    );
  }
}
