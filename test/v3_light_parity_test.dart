import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/amount_text.dart';

/// P6 light parity, measured.
///
/// The goldens (`v3_golden_test.dart`) prove the three hero screens DRAW at
/// three themes. This file proves the ROLES they draw with clear the floors in
/// the two Solitude brightnesses, where a light page must still
/// carry dark ink and a dark page must keep its pale marks readable.
///
/// Text (including metadata) is 4.5:1. Money and non-text marks are 3:1. The
/// slip inverts, so its ink is measured against the slip it is printed on, not
/// against the page.
double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la > lb ? la : lb;
  final darker = la > lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

const double _textFloor = 4.5;
const double _markFloor = 3.0;

/// The surfaces a role is actually painted on, per theme.
Map<String, Color> _surfaces(AppPalette palette, Brightness brightness) {
  final theme = brightness == Brightness.dark
      ? AppTheme.darkFor(palette)
      : AppTheme.lightFor(palette);
  final scheme = theme.colorScheme;
  final tokens = AppTokens.forSpec(
    AppPalettes.specFor(
      palette,
      brightness == Brightness.dark ? ThemeVariant.dark : ThemeVariant.light,
    ),
    scheme,
  );
  return {
    'page': theme.scaffoldBackgroundColor,
    'card': tokens.card,
    'field': tokens.field,
    'slip': tokens.slip,
  };
}

void main() {
  group('the type roles clear 4.5 in Solitude light and dark', () {
    for (final (name, palette, brightness) in [
      ('Solitude light', AppPalette.solitude, Brightness.light),
      ('Solitude dark', AppPalette.solitude, Brightness.dark),
    ]) {
      test(name, () {
        final theme = brightness == Brightness.dark
            ? AppTheme.darkFor(palette)
            : AppTheme.lightFor(palette);
        final scheme = theme.colorScheme;
        final tokens = _tokens(palette, brightness);
        // The two text tones the scale uses: `body`/`rowTitle` read onSurface,
        // `meta`/`label` read onSurfaceVariant.
        final primaries = {
          'body': AppType.body(scheme).color!,
          'rowTitle': AppType.rowTitle(scheme).color!,
          'screenTitle': AppType.screenTitle(scheme).color!,
          'displayFigure': AppType.displayFigure(scheme).color!,
        };
        final secondaries = {
          'meta': AppType.meta(scheme).color!,
          'label': AppType.label(scheme).color!,
          // `primary` is used as TEXT: TextButton labels, selected chip
          // labels, Tertiary actions. The light primary is the dark ink that
          // clears body copy on the page.
          'primary-as-text': scheme.primary,
        };
        final surfaces = _surfaces(palette, brightness);
        final failures = <String>[];
        for (final surface in [
          'page',
          'card',
          'field',
        ].map((k) => MapEntry(k, surfaces[k]!))) {
          for (final entry in {...primaries, ...secondaries}.entries) {
            final ratio = _contrast(entry.value, surface.value);
            if (ratio < _textFloor) {
              failures.add(
                '${entry.key} ${ratio.toStringAsFixed(2)} on ${surface.key}',
              );
            }
          }
        }
        expect(failures, isEmpty, reason: failures.join('; '));

        // The slip is its own surface: ink measured against it, not the page.
        expect(
          _contrast(tokens.slipInk, tokens.slip),
          greaterThanOrEqualTo(_textFloor),
          reason: '$name slip ink on slip',
        );
      });
    }
  });

  group('money and marks clear 3:1 on the page and the card', () {
    for (final (name, palette, brightness) in [
      ('Solitude light', AppPalette.solitude, Brightness.light),
      ('Solitude dark', AppPalette.solitude, Brightness.dark),
    ]) {
      test(name, () {
        final surfaces = _surfaces(palette, brightness);
        final tokens = _tokens(palette, brightness);
        final failures = <String>[];
        for (final surface in [
          'page',
          'card',
        ].map((k) => MapEntry(k, surfaces[k]!))) {
          for (final entry in {
            'vermilion': tokens.expense,
            'malachite': tokens.income,
            'thread': tokens.primary,
            'lapis': tokens.tertiary,
          }.entries) {
            final ratio = _contrast(entry.value, surface.value);
            if (ratio < _markFloor) {
              failures.add(
                '${entry.key} ${ratio.toStringAsFixed(2)} on ${surface.key}',
              );
            }
          }
        }
        expect(failures, isEmpty, reason: failures.join('; '));
      });
    }
  });

  group('every category colour clears 3:1 in Solitude light and dark', () {
    Iterable<(String, Color)> everyCategory() sync* {
      for (final meta in CategoryRegistry.expenseCategories()) {
        yield (meta.name, meta.color);
      }
      for (final meta in CategoryRegistry.suggestedExpenseTypes()) {
        yield (meta.name, meta.color);
      }
      for (final meta in CategoryRegistry.incomeCategories()) {
        yield (meta.name, meta.color);
      }
      yield ('Custom', CategoryRegistry.metaFor(ExpenseCategory.other).color);
    }

    for (final (name, palette, brightness) in [
      ('Solitude light', AppPalette.solitude, Brightness.light),
      ('Solitude dark', AppPalette.solitude, Brightness.dark),
    ]) {
      test(name, () {
        final theme = brightness == Brightness.dark
            ? AppTheme.darkFor(palette)
            : AppTheme.lightFor(palette);
        final metas = everyCategory().toList();
        final failures = <String>[];
        for (final surface in {
          'page': theme.scaffoldBackgroundColor,
          'card': _tokens(palette, brightness).card,
        }.entries) {
          final drawn = AppCategoryColour.resolveAll([
            for (final meta in metas) meta.$2,
          ], surface.value);
          for (var i = 0; i < metas.length; i++) {
            final ratio = _contrast(drawn[i], surface.value);
            if (ratio < _markFloor) {
              failures.add(
                '${metas[i].$1} ${ratio.toStringAsFixed(2)} on ${surface.key}',
              );
            }
          }
        }
        expect(failures, isEmpty, reason: failures.join('; '));
      });
    }
  });

  group('the slip inverts rather than inverting its meaning', () {
    testWidgets('light slip is dark, dark slip is pale, ink wins on both', (
      tester,
    ) async {
      for (final (name, theme) in [
        ('Solitude dark', AppTheme.darkFor(AppPalette.solitude)),
        ('Solitude light', AppTheme.lightFor(AppPalette.solitude)),
      ]) {
        late AppTokens tokens;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(name),
            theme: theme,
            home: Builder(
              builder: (context) {
                tokens = AppTokens.of(context);
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        if (name == 'Solitude dark') {
          expect(tokens.slip.computeLuminance(), greaterThan(0.5));
        } else {
          expect(tokens.slip.computeLuminance(), lessThan(0.1));
        }
        expect(
          _contrast(tokens.slipInk, tokens.slip),
          greaterThanOrEqualTo(_textFloor),
          reason: '$name slip ink',
        );
      }
    });

    testWidgets('the display amount on the slip uses slip ink in light mode', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightFor(AppPalette.solitude),
          home: Builder(
            builder: (context) {
              final tokens = AppTokens.of(context);
              return ColoredBox(
                color: tokens.slip,
                child: AmountText(
                  1250.50,
                  role: AmountRole.display,
                  tone: AmountTone.onSlip,
                ),
              );
            },
          ),
        ),
      );
      final style = tester.widget<Text>(find.byType(Text)).style!;
      final context = tester.element(find.byType(AmountText));
      final tokens = AppTokens.of(context);
      expect(style.color, tokens.slipInk);
      expect(
        _contrast(style.color!, tokens.slip),
        greaterThanOrEqualTo(_textFloor),
      );
      expect(tester.takeException(), isNull);
    });
  });
}

AppTokens _tokens(AppPalette palette, Brightness brightness) {
  final theme = brightness == Brightness.dark
      ? AppTheme.darkFor(palette)
      : AppTheme.lightFor(palette);
  final spec = AppPalettes.specFor(
    palette,
    brightness == Brightness.dark ? ThemeVariant.dark : ThemeVariant.light,
  );
  return AppTokens.forSpec(spec, theme.colorScheme);
}
