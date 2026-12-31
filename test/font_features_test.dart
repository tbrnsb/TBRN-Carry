import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_theme.dart';

/// Whether [features] switches [tag] off explicitly.
bool _disables(List<FontFeature>? features, String tag) =>
    features != null &&
    features.any((feature) => feature.feature == tag && feature.value == 0);

/// Whether [features] asks for fixed-width digits.
bool _hasTabularFigures(List<FontFeature>? features) =>
    features != null &&
    features.any((feature) => feature.feature == 'tnum' && feature.value == 1);

void main() {
  const tags = ['liga', 'clig', 'calt'];

  group('the Material text theme', () {
    final theme = AppTheme.light();
    final styles = <String, TextStyle?>{
      'displayLarge': theme.textTheme.displayLarge,
      'headlineSmall': theme.textTheme.headlineSmall,
      'titleMedium': theme.textTheme.titleMedium,
      'bodyMedium': theme.textTheme.bodyMedium,
      'bodySmall': theme.textTheme.bodySmall,
      'labelLarge': theme.textTheme.labelLarge,
    };

    test('every slot disables ligatures and contextual alternates', () {
      for (final entry in styles.entries) {
        for (final tag in tags) {
          expect(
            _disables(entry.value?.fontFeatures, tag),
            isTrue,
            reason: '${entry.key} still allows $tag',
          );
        }
      }
    });
  });

  group('the named app styles', () {
    final scheme = AppTheme.light().colorScheme;
    final styles = <String, TextStyle>{
      'displayFigure': AppType.displayFigure(scheme),
      'screenTitle': AppType.screenTitle(scheme),
      'rowTitle': AppType.rowTitle(scheme),
      'body': AppType.body(scheme),
      'meta': AppType.meta(scheme),
      'label': AppType.label(scheme),
    };

    test('all disable the glyph substitutions', () {
      for (final entry in styles.entries) {
        for (final tag in tags) {
          expect(
            _disables(entry.value.fontFeatures, tag),
            isTrue,
            reason: '${entry.key} still allows $tag',
          );
        }
      }
    });

    test('money keeps tabular figures', () {
      for (final name in ['displayFigure', 'rowTitle', 'meta']) {
        expect(
          _hasTabularFigures(styles[name]!.fontFeatures),
          isTrue,
          reason: '$name lost its fixed-width digits',
        );
      }
      expect(AppType.tabularFigures, isNotEmpty);
    });
  });
}
