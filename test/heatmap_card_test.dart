// The heatmap's level maths and the number ink's contrast floor.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/heatmap_card.dart';

void main() {
  group('quartile levels', () {
    test('four ordered non-zero days use all four levels', () {
      const nonZero = [10.0, 20.0, 30.0, 40.0];
      expect(HeatmapCard.levelFor(10, nonZero), 1);
      expect(HeatmapCard.levelFor(20, nonZero), 2);
      expect(HeatmapCard.levelFor(30, nonZero), 3);
      expect(HeatmapCard.levelFor(40, nonZero), 4);
    });

    test('zero is the empty level, and a one-day month is the top level', () {
      expect(HeatmapCard.levelFor(0, const [100, 200]), 0);
      expect(HeatmapCard.levelFor(500, const [500]), 4);
    });

    test('duplicate top values all read as the fullest level', () {
      const nonZero = [10.0, 10.0, 10.0, 10.0];
      expect(HeatmapCard.levelFor(10, nonZero), 4);
    });

    test('a value between quartiles falls in the lower bucket', () {
      const nonZero = [10.0, 20.0, 30.0, 40.0];
      expect(HeatmapCard.levelFor(35, nonZero), 4); // above Q3
      expect(HeatmapCard.levelFor(26, nonZero), 3); // above Q2
      expect(HeatmapCard.levelFor(18, nonZero), 2); // above Q1
      expect(HeatmapCard.levelFor(12, nonZero), 1);
    });
  });

  group('level colours', () {
    test('L0 is surface2 and L4 is the full chart blue', () {
      final roles = DesignRoles.forPalette(
        AppPalette.solitude,
        Brightness.dark,
      );
      expect(HeatmapCard.levelColor(roles, 0), roles.surface2);
      expect(HeatmapCard.levelColor(roles, 4), roles.data);
    });

    test('L1..L3 blend the chart blue over the surface at 22/45/72%', () {
      final roles = DesignRoles.forPalette(
        AppPalette.solitude,
        Brightness.dark,
      );
      for (final (level, alpha) in [(1, 0.22), (2, 0.45), (3, 0.72)]) {
        expect(
          HeatmapCard.levelColor(roles, level),
          Color.lerp(roles.surface, roles.data, alpha),
          reason: 'L$level must not drift from its stated blend',
        );
      }
    });

    test('every family states the chart blue and the five-level ramp', () {
      for (final palette in AppPalette.values) {
        for (final brightness in Brightness.values) {
          final roles = DesignRoles.forPalette(palette, brightness);
          expect(roles.heat0, roles.surface2);
          expect(roles.heat4, roles.data);
          expect(roles.heat1, Color.lerp(roles.surface, roles.data, 0.22));
          expect(roles.heat2, Color.lerp(roles.surface, roles.data, 0.45));
          expect(roles.heat3, Color.lerp(roles.surface, roles.data, 0.72));
        }
      }
    });
  });

  group('primary action contrast', () {
    for (final palette in AppPalette.values) {
      for (final brightness in Brightness.values) {
        test('${palette.label} $brightness keeps onPrimary at 4.5:1 on '
            'primary', () {
          final roles = DesignRoles.forPalette(palette, brightness);
          final ratio = HeatmapCard.contrastRatio(
            roles.onPrimary,
            roles.primary,
          );
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '${palette.label} $brightness onPrimary/primary is '
                '${ratio.toStringAsFixed(2)}:1',
          );
        });
      }
    }
  });

  group('number contrast', () {
    // Every role set the app can show: four families, both brightnesses.
    for (final palette in AppPalette.values) {
      for (final brightness in Brightness.values) {
        test('${palette.label} $brightness reaches 4.5:1 on every level', () {
          final roles = DesignRoles.forPalette(palette, brightness);
          for (var level = 0; level <= 4; level++) {
            final background = HeatmapCard.levelColor(roles, level);
            final ink = HeatmapCard.numberColorFor(roles, background);
            final ratio = HeatmapCard.contrastRatio(ink, background);
            expect(
              ratio,
              greaterThanOrEqualTo(4.5),
              reason:
                  '${palette.label} $brightness L$level number is only '
                  '${ratio.toStringAsFixed(2)}:1',
            );
          }
        });
      }
    }
  });
}
