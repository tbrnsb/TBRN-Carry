import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// The token layer, measured: Solitude's two specs, the derived component
/// vocabulary for every palette, and the guarantee that no family's private
/// hex survives in `AppTokens`.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

AppTokens _tokens(AppPaletteSpec spec, Brightness brightness) {
  final theme = brightness == Brightness.dark
      ? AppTheme.darkFor(spec.palette)
      : AppTheme.lightFor(spec.palette);
  return AppTokens.forSpec(spec, theme.colorScheme);
}

/// Every palette in every brightness it can produce.
List<({String name, AppPalette palette, ThemeVariant variant})> _matrix() {
  final result = <({String name, AppPalette palette, ThemeVariant variant})>[];
  for (final palette in AppPalette.values) {
    for (final variant in palette.variants) {
      result.add((
        name: '${palette.name}/${variant.name}',
        palette: palette,
        variant: variant,
      ));
    }
  }
  return result;
}

void main() {
  group('the Solitude family', () {
    test('is not the default palette for a fresh install', () {
      // Generic is the fresh-install default; Solitude stays the first family
      // in AppPalette.values but no longer leads the app.
      expect(AppTheme.defaultPalette, AppPalette.generic);
    });

    test('offers all three variants', () {
      expect(AppPalette.solitude.variants, const [
        ThemeVariant.system,
        ThemeVariant.light,
        ThemeVariant.dark,
      ]);
      expect(AppPalette.solitude.label, 'Solitude');
      expect(AppPalette.solitude.description, 'Cold grey, steel and ink');
      expect(AppPalette.solitude.labelForVariant(ThemeVariant.light), 'Light');
    });

    test('resolves a spec in both brightnesses', () {
      expect(
        AppPalettes.darkFor(AppPalette.solitude),
        same(AppPalettes.solitudeDark),
      );
      expect(
        AppPalettes.lightFor(AppPalette.solitude),
        same(AppPalettes.solitudeLight),
      );
      expect(
        AppPalettes.specFor(AppPalette.solitude, ThemeVariant.system),
        same(AppPalettes.solitudeDark),
      );
    });

    test('the light page and its ink clear AA', () {
      final light = AppPalettes.solitudeLight;
      expect(light.background, const Color(0xFFEEF1F3));
      expect(
        _contrast(light.onSurface, light.background),
        greaterThanOrEqualTo(7.0),
      );
      expect(
        _contrast(light.secondary, light.background),
        greaterThanOrEqualTo(4.5),
      );
      // The primary is TEXT on the page (TextButton labels, selected chips).
      expect(
        _contrast(light.primary, light.background),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('the steel and money pigments clear the mark floor', () {
      for (final spec in [
        AppPalettes.solitudeLight,
        AppPalettes.solitudeDark,
      ]) {
        for (final surface in [
          spec.background,
          spec.surfaceLowest,
          spec.surfaceHighest,
          spec.container,
        ]) {
          for (final colour in [spec.tertiary!, spec.expense!, spec.income!]) {
            expect(
              _contrast(colour, surface),
              greaterThanOrEqualTo(3.0),
              reason: '${spec.palette.name} pigment on $surface',
            );
          }
        }
      }
    });

    test('a saved `dusk` name migrates to Solitude and is rewritten', () async {
      SharedPreferences.setMockInitialValues({'theme_palette_name': 'dusk'});
      final provider = SettingsProvider();
      await provider.load();
      expect(provider.palette, AppPalette.solitude);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme_palette_name'), 'solitude');
    });
  });

  group('AppTokens are derived from the scheme and spec', () {
    test('every palette and variant maps every token to a real role', () {
      for (final entry in _matrix()) {
        final spec = AppPalettes.specFor(entry.palette, entry.variant);
        final theme = AppTheme.forVariant(entry.palette, entry.variant);
        final scheme = theme.colorScheme;
        final tokens = AppTokens.forSpec(spec, scheme);

        expect(tokens.primary, scheme.primary, reason: entry.name);
        expect(
          tokens.tertiary,
          spec.tertiary ?? scheme.tertiary,
          reason: entry.name,
        );
        expect(
          tokens.expense,
          spec.expense ?? scheme.error,
          reason: entry.name,
        );
        expect(tokens.income, spec.income ?? spec.success, reason: entry.name);
        expect(tokens.warning, spec.warning, reason: entry.name);
        expect(tokens.outline, scheme.outline, reason: entry.name);
        expect(tokens.card, scheme.surfaceContainerLow, reason: entry.name);
        expect(tokens.field, scheme.surfaceContainerHigh, reason: entry.name);
        expect(tokens.cardBorder, scheme.outlineVariant, reason: entry.name);
        expect(
          tokens.disabledFill,
          scheme.surfaceContainerHighest,
          reason: entry.name,
        );
        expect(tokens.textPrimary, scheme.onSurface, reason: entry.name);
        expect(
          tokens.textSecondary,
          scheme.onSurfaceVariant,
          reason: entry.name,
        );
        if (spec.palette == AppPalette.dot) {
          expect(
            tokens.slip,
            scheme.brightness == Brightness.dark
                ? const Color(0xFF0A0A0A)
                : const Color(0xFFFFFFFF),
            reason: entry.name,
          );
          expect(tokens.slipInk, scheme.onSurface, reason: entry.name);
        } else {
          expect(tokens.slip, scheme.inverseSurface, reason: entry.name);
          expect(tokens.slipInk, scheme.onInverseSurface, reason: entry.name);
        }
      }
    });

    test('the slip inverts in light and dark, and its ink clears AA', () {
      for (final entry in _matrix()) {
        final spec = AppPalettes.specFor(entry.palette, entry.variant);
        final brightness = AppTheme.forVariant(
          entry.palette,
          entry.variant,
        ).colorScheme.brightness;
        final tokens = _tokens(spec, brightness);

        if (spec.palette == AppPalette.dot) {
          // Dot keeps the slip in the same family as the page.
          if (brightness == Brightness.dark) {
            expect(
              tokens.slip.computeLuminance(),
              lessThan(0.1),
              reason: '${entry.name}: Dot dark puts a near-black slip on black',
            );
          } else {
            expect(
              tokens.slip.computeLuminance(),
              greaterThan(0.5),
              reason: '${entry.name}: Dot light puts a white slip on off-white',
            );
          }
        } else if (brightness == Brightness.dark) {
          expect(
            tokens.slip.computeLuminance(),
            greaterThan(0.5),
            reason: '${entry.name}: dark themes put a pale slip on the page',
          );
        } else {
          expect(
            tokens.slip.computeLuminance(),
            lessThan(0.1),
            reason: '${entry.name}: light themes put an ink slip on the page',
          );
        }
        expect(
          _contrast(tokens.slipInk, tokens.slip),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.name}: slip ink on slip',
        );
      }
    });

    test('the slip money pigments are re-graded to 4.5 on the slip', () {
      for (final entry in _matrix()) {
        final spec = AppPalettes.specFor(entry.palette, entry.variant);
        final brightness = AppTheme.forVariant(
          entry.palette,
          entry.variant,
        ).colorScheme.brightness;
        final tokens = _tokens(spec, brightness);
        expect(
          _contrast(tokens.slipNegative, tokens.slip),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.name}: money out on the slip',
        );
        expect(
          _contrast(tokens.slipPositive, tokens.slip),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.name}: money in on the slip',
        );
      }
    });

    test('the dark slip keeps money pigments, not a muted maroon', () {
      final tokens = _tokens(AppPalettes.solitudeDark, Brightness.dark);

      // The slip is pale in dark mode, so money out must DARKEN without losing
      // its red. Mixing toward the ink cleared 4.5 but arrived at #784841, a
      // muted maroon; moving lightness alone lands on a saturated dark red
      // near #9B2B19 and still clears AA.
      expect(
        _contrast(tokens.slipNegative, tokens.slip),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        tokens.slipNegative.computeLuminance(),
        lessThan(tokens.slip.computeLuminance()),
      );
      final red = HSLColor.fromColor(tokens.slipNegative);
      expect(
        red.hue,
        closeTo(HSLColor.fromColor(const Color(0xFFE8806F)).hue, 1.0),
        reason: 'the expense hue is kept, not greyed toward ink',
      );
      expect(red.saturation, greaterThan(0.5));
      expect(tokens.slipNegative.r, greaterThan(tokens.slipNegative.g));
      expect(tokens.slipNegative.r, greaterThan(tokens.slipNegative.b));

      // The income green gets the same treatment.
      expect(
        _contrast(tokens.slipPositive, tokens.slip),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        tokens.slipPositive.computeLuminance(),
        lessThan(tokens.slip.computeLuminance()),
      );
      expect(
        HSLColor.fromColor(tokens.slipPositive).hue,
        closeTo(HSLColor.fromColor(const Color(0xFF5FBF9F)).hue, 1.0),
      );
      expect(tokens.slipPositive.g, greaterThan(tokens.slipPositive.r));
      expect(tokens.slipPositive.g, greaterThan(tokens.slipPositive.b));
    });

    test('Solitude dark carries the stated steel and money pigments', () {
      final tokens = _tokens(AppPalettes.solitudeDark, Brightness.dark);
      expect(tokens.tertiary, const Color(0xFF8DA9C4));
      expect(tokens.expense, const Color(0xFFE8806F));
      expect(tokens.income, const Color(0xFF5FBF9F));
    });

    test('Solitude light carries its own steel and money pigments', () {
      final tokens = _tokens(AppPalettes.solitudeLight, Brightness.light);
      expect(tokens.tertiary, const Color(0xFF3E6A8A));
      expect(tokens.expense, const Color(0xFFB23A2A));
      expect(tokens.income, const Color(0xFF1F7A5E));
    });
  });

  group('the role radii', () {
    test('are slip 6, control 12, surface 16, sheet 28', () {
      expect(AppRadii.slip, 6);
      expect(AppRadii.control, 12);
      expect(AppRadii.surface, 16);
      expect(AppRadii.sheet, 28);
      expect(AppRadii.slipRadius, BorderRadius.circular(6));
      expect(AppRadii.controlRadius, BorderRadius.circular(12));
      expect(AppRadii.surfaceRadius, BorderRadius.circular(16));
      expect(AppRadii.sheetRadius, BorderRadius.circular(28));
    });

    test('AppTokens carries the same numbers', () {
      final tokens = _tokens(AppPalettes.solitudeDark, Brightness.dark);
      expect(tokens.slipRadius, 6);
      expect(tokens.cardRadius, 16);
      expect(tokens.controlRadius, 12);
      expect(tokens.sheetRadius, 28);
      expect(tokens.perforationPitch, 8);
      expect(tokens.leaderPitch, 4);
    });

    test('every colour participates in equality and hashCode', () {
      final tokens = _tokens(AppPalettes.solitudeDark, Brightness.dark);
      const variants = [
        Color(0xFF000101),
        Color(0xFF000102),
        Color(0xFF000103),
        Color(0xFF000104),
        Color(0xFF000105),
        Color(0xFF000106),
        Color(0xFF000107),
        Color(0xFF000108),
        Color(0xFF000109),
        Color(0xFF00010A),
        Color(0xFF00010B),
        Color(0xFF00010C),
        Color(0xFF00010D),
        Color(0xFF00010E),
        Color(0xFF00010F),
        Color(0xFF000110),
      ];
      final swapped = [
        tokens.copyWith(slip: variants[0]),
        tokens.copyWith(slipInk: variants[1]),
        tokens.copyWith(slipNegative: variants[2]),
        tokens.copyWith(slipPositive: variants[3]),
        tokens.copyWith(primary: variants[4]),
        tokens.copyWith(tertiary: variants[5]),
        tokens.copyWith(expense: variants[6]),
        tokens.copyWith(income: variants[7]),
        tokens.copyWith(outline: variants[8]),
        tokens.copyWith(card: variants[9]),
        tokens.copyWith(field: variants[10]),
        tokens.copyWith(cardBorder: variants[11]),
        tokens.copyWith(disabledFill: variants[12]),
        tokens.copyWith(textPrimary: variants[13]),
        tokens.copyWith(textSecondary: variants[14]),
        tokens.copyWith(warning: variants[15]),
      ];
      for (final variant in swapped) {
        expect(variant, isNot(tokens));
        expect(variant.hashCode, isNot(tokens.hashCode));
      }
    });
  });

  group('the type layer', () {
    testWidgets('the global TextTheme is Bricolage', (tester) async {
      late ThemeData theme;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkFor(AppPalette.solitude),
          home: Builder(
            builder: (context) {
              theme = Theme.of(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(theme.textTheme.bodyMedium!.fontFamily, 'Bricolage');
      expect(theme.textTheme.titleMedium!.fontFamily, 'Bricolage');
      expect(theme.textTheme.labelLarge!.fontFamily, 'Bricolage');
    });

    test('displayFigure states wght 700 and wdth 85', () {
      final style = AppType.displayFigure(
        AppTheme.darkFor(AppPalette.solitude).colorScheme,
      );
      final wght = style.fontVariations!.firstWhere((v) => v.axis == 'wght');
      final wdth = style.fontVariations!.firstWhere((v) => v.axis == 'wdth');
      expect(wght.value, 700);
      expect(wdth.value, 85);
      expect(style.fontFeatures, contains(FontFeature.tabularFigures()));
    });
  });

  test('no removed-family name or private hex survives in lib', () {
    // Split so this assertion does not itself trip a text grep for the names
    // it forbids.
    final forbidden = [
      'Du'
          'sk',
      'Thr'
          'ead',
      'mari'
          'gold',
      '#'
          'EBA'
          '93A',
      '#'
          '111'
          '52A',
    ];
    final hits = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      for (final needle in forbidden) {
        if (text.contains(needle)) {
          hits.add('${entity.path}: $needle');
        }
      }
    }
    expect(hits, isEmpty, reason: hits.join('; '));
  });
}
