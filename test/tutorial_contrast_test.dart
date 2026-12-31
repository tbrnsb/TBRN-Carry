import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// The tour dims the page, never the bubble. Its body text has to stay readable
/// in every palette and brightness, so the scrim alpha is chosen around the
/// bubble surface, not by eye.
void main() {
  const palettes = [
    AppPalette.solitude,
    AppPalette.dot,
    AppPalette.catppuccin,
    AppPalette.gruvbox,
  ];
  const variants = [ThemeVariant.light, ThemeVariant.dark];

  for (final palette in palettes) {
    for (final variant in variants) {
      test('bubble body is AA in ${palette.name} ${variant.name}', () {
        final theme = AppTheme.forVariant(palette, variant);
        final scheme = theme.colorScheme;
        final tokens = theme.extension<AppTokens>()!;
        final dark = theme.brightness == Brightness.dark;
        // The overlay's own surface: `tokens.field` on a dark theme, else
        // `tokens.card` (see `_bubble` in tutorial_overlay.dart).
        final surface = dark ? tokens.field : tokens.card;
        // Both the title and the explanation are ordinary reading text on that
        // surface. Assert each style's own colour, not just the scheme default.
        final styles = {
          'title': AppType.rowTitle(scheme).color!,
          'body': AppType.body(scheme).color!,
        };

        for (final entry in styles.entries) {
          final ratio = _contrastRatio(entry.value, surface);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                'the bubble ${entry.key} text is '
                '${ratio.toStringAsFixed(2)}:1 on '
                '${palette.name} ${variant.name}; AA needs 4.5:1',
          );
        }
      });
    }
  }
}

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}
