import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// Generic is the deliberately plain fifth family: warm neutrals, paper and
/// ink, and no launcher icon of its own.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

Color _page(ThemeData theme) => theme.scaffoldBackgroundColor;

Color _tier(ThemeData theme, AppSurfaceTier tier) =>
    AppSurfaces.specFor(tier, theme.colorScheme).color;

void main() {
  group('Generic resolves in every variant', () {
    test('it is the fifth family, with Solitude first and Fieldbook last', () {
      expect(AppPalette.values, hasLength(10));
      expect(AppPalette.values.first, AppPalette.solitude);
      expect(AppPalette.values[4], AppPalette.generic);
      expect(AppPalette.values.last, AppPalette.fieldbook);
      expect(AppPalette.generic.label, 'Generic');
      expect(AppPalette.generic.description, 'Plain warm grey, paper and ink');
      expect(
        AppPalette.generic.variants,
        containsAll([
          ThemeVariant.system,
          ThemeVariant.light,
          ThemeVariant.dark,
        ]),
      );
    });

    test('System, Light and Dark each produce a theme', () {
      for (final variant in AppPalette.generic.variants) {
        expect(
          AppTheme.forVariant(AppPalette.generic, variant),
          isA<ThemeData>(),
          reason: 'Generic / ${variant.name} has no theme',
        );
      }
      expect(
        AppTheme.lightFor(AppPalette.generic).colorScheme.brightness,
        Brightness.light,
      );
      expect(
        AppTheme.darkFor(AppPalette.generic).colorScheme.brightness,
        Brightness.dark,
      );
    });

    test('Fieldbook and Generic have no launcher icon', () {
      for (final palette in AppPalette.values) {
        expect(
          palette.hasLauncherIcon,
          palette != AppPalette.generic && palette != AppPalette.fieldbook,
          reason: '${palette.name} hasLauncherIcon is wrong',
        );
      }
    });
  });

  group("Generic's dark ladder and tiers hold up", () {
    test('the six levels are distinct and the page is not one of them', () {
      final theme = AppTheme.darkFor(AppPalette.generic);
      final scheme = theme.colorScheme;
      final ladder = [
        scheme.surfaceContainerLowest,
        scheme.surfaceContainerLow,
        scheme.surfaceContainer,
        scheme.surfaceContainerHigh,
        scheme.surfaceContainerHighest,
      ];
      final seen = <int>{};
      for (final colour in ladder) {
        expect(seen.add(colour.toARGB32()), isTrue);
        expect(
          colour.toARGB32(),
          isNot(theme.scaffoldBackgroundColor.toARGB32()),
        );
      }
    });

    test('the flat, raised and accent tiers are three surfaces', () {
      final theme = AppTheme.darkFor(AppPalette.generic);
      final flat = _tier(theme, AppSurfaceTier.flat);
      final raised = _tier(theme, AppSurfaceTier.raised);
      final accent = _tier(theme, AppSurfaceTier.accent);
      expect(flat, isNot(raised));
      expect(raised, isNot(accent));
      expect(flat, isNot(accent));
    });

    test('secondary text clears 4.5:1 on every surface it lands on', () {
      final theme = AppTheme.darkFor(AppPalette.generic);
      final scheme = theme.colorScheme;
      for (final surface in [
        scheme.surface,
        scheme.surfaceContainerLow,
        scheme.surfaceContainer,
        scheme.surfaceContainerHigh,
        scheme.primaryContainer,
      ]) {
        expect(
          _contrast(scheme.onSurfaceVariant, surface),
          greaterThanOrEqualTo(4.5),
          reason: 'secondary ink on ${surface.toARGB32()}',
        );
      }
    });
  });

  group('Generic contrast', () {
    for (final brightness in [Brightness.dark, Brightness.light]) {
      final theme = brightness == Brightness.dark
          ? AppTheme.darkFor(AppPalette.generic)
          : AppTheme.lightFor(AppPalette.generic);
      final scheme = theme.colorScheme;
      final surfaces = <String, Color>{
        'page': _page(theme),
        'raised': _tier(theme, AppSurfaceTier.raised),
        'flat': _tier(theme, AppSurfaceTier.flat),
        'accent': _tier(theme, AppSurfaceTier.accent),
      };

      test('${brightness.name}: ink and primary are legible', () {
        for (final entry in surfaces.entries) {
          expect(
            _contrast(scheme.onSurface, entry.value),
            greaterThanOrEqualTo(4.5),
            reason: 'onSurface on ${entry.key}',
          );
          expect(
            _contrast(scheme.primary, entry.value),
            greaterThanOrEqualTo(4.5),
            reason: 'primary on ${entry.key}',
          );
        }
      });

      test('${brightness.name}: money and status colours clear 4.5', () {
        final tokens = theme.extension<AppTokens>()!;
        final spec = brightness == Brightness.dark
            ? AppPalettes.genericDark
            : AppPalettes.genericLight;
        for (final entry in surfaces.entries) {
          for (final (name, colour) in [
            ('expense', tokens.expense),
            ('income', tokens.income),
            ('error', scheme.error),
            ('success', spec.success),
          ]) {
            expect(
              _contrast(colour, entry.value),
              greaterThanOrEqualTo(4.5),
              reason: '$name on ${entry.key}',
            );
          }
        }
      });

      test('${brightness.name}: the outline is a visible edge', () {
        for (final surface in [_page(theme), surfaces['raised']!]) {
          expect(_contrast(scheme.outline, surface), greaterThanOrEqualTo(3.0));
        }
      });
    }
  });

  group('iconLastAppliedPalette', () {
    Future<SettingsProvider> settingsFrom(Map<String, Object> stored) async {
      SharedPreferences.setMockInitialValues(stored);
      final settings = SettingsProvider();
      await settings.load();
      return settings;
    }

    test('defaults to the current palette when it has an icon', () async {
      final settings = await settingsFrom({'theme_palette_name': 'dot'});
      expect(settings.iconLastAppliedPalette, AppPalette.dot);
    });

    test('defaults to Gruvbox when the current palette has no icon', () async {
      final settings = await settingsFrom({'theme_palette_name': 'generic'});
      expect(settings.palette, AppPalette.generic);
      expect(settings.iconLastAppliedPalette, AppPalette.gruvbox);
    });

    test('an explicit stored pack wins', () async {
      final settings = await settingsFrom({
        'theme_palette_name': 'generic',
        'app_icon_last_applied_palette': 'gruvbox',
      });
      expect(settings.iconLastAppliedPalette, AppPalette.gruvbox);
    });

    test('an icon-bearing setPalette updates it, Generic does not', () async {
      final settings = await settingsFrom({});
      expect(settings.iconLastAppliedPalette, AppPalette.gruvbox);

      await settings.setPalette(AppPalette.catppuccin);
      expect(settings.iconLastAppliedPalette, AppPalette.catppuccin);

      await settings.setPalette(AppPalette.generic);
      expect(settings.iconLastAppliedPalette, AppPalette.catppuccin);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('app_icon_last_applied_palette'), 'catppuccin');
    });

    test('a fixed pick and a freeze both update it', () async {
      final settings = await settingsFrom({});
      await settings.setIconFixedPalette(AppPalette.dot);
      expect(settings.iconLastAppliedPalette, AppPalette.dot);

      await settings.setIconFollowsTheme(true);
      await settings.setPalette(AppPalette.generic);
      await settings.setIconFollowsTheme(false);
      expect(settings.iconFixedPalette, AppPalette.dot);
      expect(settings.iconLastAppliedPalette, AppPalette.dot);
    });
  });
}
