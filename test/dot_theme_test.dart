import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  group('Dot', () {
    test('is the fourth icon-bearing family and offers both brightnesses', () {
      expect(AppPalette.values, contains(AppPalette.generic));
      expect(AppPalette.values[3], AppPalette.dot);
      expect(AppPalette.dot.label, 'Dot');
      expect(AppPalette.dot.description, 'Black, white and one red');
      expect(AppPalette.dot.supportsLight, isTrue);
      expect(
        AppPalette.dot.variants,
        containsAll([
          ThemeVariant.system,
          ThemeVariant.light,
          ThemeVariant.dark,
        ]),
      );
    });

    test('light and dark use their stated grounds and one red', () {
      final light = AppTheme.lightFor(AppPalette.dot);
      final dark = AppTheme.darkFor(AppPalette.dot);
      expect(light.scaffoldBackgroundColor, const Color(0xFFF4F4F4));
      expect(dark.scaffoldBackgroundColor, const Color(0xFF000000));
      expect(light.colorScheme.primary, const Color(0xFFD32F2F));
      expect(dark.colorScheme.primary, const Color(0xFFD32F2F));
      expect(light.colorScheme.onPrimary, Colors.white);
      expect(dark.colorScheme.onPrimary, Colors.white);
      expect(light.colorScheme.onSurface, Colors.black);
      expect(dark.colorScheme.onSurface, Colors.white);
    });

    test('expense is ordinary ink, income is green, destructive is red', () {
      for (final theme in [
        AppTheme.lightFor(AppPalette.dot),
        AppTheme.darkFor(AppPalette.dot),
      ]) {
        final tokens = theme.extension<AppTokens>()!;
        expect(tokens.expense, theme.colorScheme.onSurface);
        expect(tokens.income, isNot(theme.colorScheme.onSurface));
        expect(theme.colorScheme.error, isNot(tokens.expense));
      }
    });

    test('controls are pills with 1dp outlines and no shadows', () {
      final theme = AppTheme.lightFor(AppPalette.dot);
      final tokens = theme.extension<AppTokens>()!;
      expect(tokens.controlRadius, 999);
      expect(tokens.displayFamily, 'Doto');
      expect(tokens.outlineWidth, 1);
      expect(theme.floatingActionButtonTheme.shape, isA<StadiumBorder>());
      expect(
        theme.filledButtonTheme.style!.shape!.resolve({}),
        isA<StadiumBorder>(),
      );
      expect(
        theme.outlinedButtonTheme.style!.shape!.resolve({}),
        isA<StadiumBorder>(),
      );
      expect(theme.chipTheme.shape, isA<StadiumBorder>());
      expect(theme.chipTheme.selectedColor, theme.colorScheme.primary);
      expect(
        theme.navigationBarTheme.indicatorColor,
        theme.colorScheme.primary,
      );
      expect(theme.floatingActionButtonTheme.elevation, 0);
      expect(theme.cardTheme.elevation, 0);
    });

    test('Doto is the display face and Bricolage stays the body face', () {
      final theme = AppTheme.darkFor(AppPalette.dot);
      final tokens = theme.extension<AppTokens>()!;
      final scheme = theme.colorScheme;
      expect(
        AppType.screenTitle(scheme, family: tokens.displayFamily).fontFamily,
        'Doto',
      );
      expect(
        AppType.displayFigure(scheme, family: tokens.displayFamily).fontFamily,
        'Doto',
      );
      expect(AppType.body(scheme).fontFamily, 'Bricolage');
      expect(AppType.rowTitle(scheme).fontFamily, 'Bricolage');
    });

    test('text and marks clear their contrast floors on every surface', () {
      for (final theme in [
        AppTheme.lightFor(AppPalette.dot),
        AppTheme.darkFor(AppPalette.dot),
      ]) {
        final scheme = theme.colorScheme;
        final tokens = theme.extension<AppTokens>()!;
        final surfaces = [
          theme.scaffoldBackgroundColor,
          scheme.surface,
          scheme.surfaceContainerLowest,
          scheme.surfaceContainer,
          scheme.surfaceContainerHigh,
          scheme.surfaceContainerHighest,
          tokens.card,
          tokens.field,
        ];
        for (final surface in surfaces) {
          expect(
            _contrast(scheme.onSurface, surface),
            greaterThanOrEqualTo(4.5),
            reason: 'ink on ${surface.toARGB32()}',
          );
          expect(
            _contrast(scheme.onSurfaceVariant, surface),
            greaterThanOrEqualTo(4.5),
            reason: 'secondary ink on ${surface.toARGB32()}',
          );
        }
        expect(
          _contrast(scheme.onPrimary, scheme.primary),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(scheme.error, theme.scaffoldBackgroundColor),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          _contrast(tokens.income, theme.scaffoldBackgroundColor),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });
}
