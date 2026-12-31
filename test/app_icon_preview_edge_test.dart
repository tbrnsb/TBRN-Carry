import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/app_icon_preview.dart';

/// The unselected chip's edge has to be visible against the palette it sits on.
///
/// The old edge was `outlineSoft`, which measures 1.38:1 on Solitude's ground —
/// a line nobody can see. A chip whose boundary is invisible reads as artwork
/// floating in the row rather than a control you can pick.
void main() {
  /// WCAG relative luminance of an sRGB channel in 0..255.
  double linear(int channel) {
    final c = channel / 255.0;
    return c <= 0.04045
        ? c / 12.92
        : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  double luminance(Color color) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b);
  }

  double contrast(Color a, Color b) {
    final la = luminance(a);
    final lb = luminance(b);
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  Future<void> pump(
    WidgetTester tester,
    AppPalette palette,
    double size,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkFor(palette),
        home: Scaffold(
          body: Center(
            child: AppIconPreview(palette: palette, mono: false, size: size),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final palette in AppPalette.values) {
    if (!palette.hasLauncherIcon) continue;
    for (final size in [40.0, 64.0]) {
      testWidgets(
        '${palette.name} ${size.toInt()}dp unselected edge clears 3:1',
        (tester) async {
          await pump(tester, palette, size);

          final edge = tester.widget<DecoratedBox>(
            find.byKey(const ValueKey('app-icon-edge')),
          );
          final decoration = edge.decoration as BoxDecoration;
          final border = decoration.border! as Border;
          final color = border.top.color;

          final ground = AppPalettes.darkFor(palette).background;
          expect(
            contrast(color, ground),
            greaterThanOrEqualTo(3.0),
            reason:
                '${palette.name} edge $color on $ground is below the 3:1 '
                'non-text minimum',
          );
          expect(border.top.width, 1);
        },
      );
    }
  }
}
