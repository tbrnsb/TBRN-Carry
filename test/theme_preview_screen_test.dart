import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/theme_preview_screen.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

/// The full-screen theme preview: a read-only demo of a candidate family.
///
/// The screen writes nothing. Everything below is asserted against the real
/// [SettingsProvider], so a preview that quietly changed a setting shows up as
/// a provider disagreement rather than a widget that merely looks right.
void main() {
  setUpAll(() async {
    // The app's face, not Ahem: at 1.5x Ahem's full-em glyphs are roughly twice
    // the width of Bricolage's and would report overflows no phone produces.
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
  });

  Future<SettingsProvider> freshSettings({
    ThemeMode mode = ThemeMode.dark,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    await settings.setThemeMode(mode);
    return settings;
  }

  testWidgets('opens in the candidate palette, not the current one', (
    tester,
  ) async {
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.catppuccin);

    final context = tester.element(
      find.byKey(const ValueKey('theme-preview-demo')),
    );
    final scheme = Theme.of(context).colorScheme;
    final candidate = AppTheme.forVariant(
      AppPalette.catppuccin,
      ThemeVariant.dark,
    ).colorScheme;
    final current = AppTheme.darkFor(AppTheme.defaultPalette).colorScheme;

    expect(scheme.primary, candidate.primary);
    expect(scheme.primary, isNot(current.primary));
    expect(settings.palette, AppPalette.generic);
  });

  testWidgets('Back returns null and leaves the settings alone', (
    tester,
  ) async {
    final settings = await freshSettings();
    final result = ValueNotifier<AppPalette?>(AppPalette.gruvbox);
    await _openPreview(tester, settings, AppPalette.catppuccin, result: result);

    await tester.tap(find.byKey(const ValueKey('theme-preview-back')));
    await tester.pumpAndSettle();

    expect(find.byType(ThemePreviewScreen), findsNothing);
    expect(result.value, isNull);
    expect(settings.palette, AppPalette.generic);
  });

  testWidgets(
    'Use this theme returns the selected palette and writes nothing',
    (tester) async {
      final settings = await freshSettings();
      final result = ValueNotifier<AppPalette?>(null);
      await _openPreview(tester, settings, AppPalette.generic, result: result);

      await tester.tap(find.byKey(const ValueKey('theme-preview-use')));
      await tester.pumpAndSettle();

      expect(find.byType(ThemePreviewScreen), findsNothing);
      expect(result.value, AppPalette.generic);
      // The screen itself never persists; the caller does.
      expect(settings.palette, AppPalette.generic);
    },
  );

  testWidgets('Try another cycles themeGridOrder and wraps', (tester) async {
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.generic);

    expect(
      _chipLabel(tester),
      'Generic',
      reason: 'the chip names the family being previewed',
    );

    await tester.tap(find.byKey(const ValueKey('theme-preview-try-another')));
    await tester.pumpAndSettle();

    expect(_chipLabel(tester), 'Fieldbook');
    final context = tester.element(
      find.byKey(const ValueKey('theme-preview-demo')),
    );
    expect(
      Theme.of(context).colorScheme.primary,
      AppTheme.darkFor(AppPalette.fieldbook).colorScheme.primary,
    );

    // Visit each remaining theme and wrap to Generic.
    for (var i = 0; i < AppPalette.values.length - 1; i++) {
      await tester.tap(find.byKey(const ValueKey('theme-preview-try-another')));
      await tester.pumpAndSettle();
    }
    expect(_chipLabel(tester), 'Generic');
  });

  testWidgets('the re-theme uses AnimatedTheme at AppMotion.fast', (
    tester,
  ) async {
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.solitude);

    final animated = tester.widget<AnimatedTheme>(
      find
          .descendant(
            of: find.byType(ThemePreviewScreen),
            matching: find.byType(AnimatedTheme),
          )
          .first,
    );
    expect(animated.duration, AppMotion.fast);
  });

  testWidgets('every amount uses the user currency', (tester) async {
    final settings = await freshSettings();
    await settings.setCurrency(Currency.usd);
    await _openPreview(tester, settings, AppPalette.solitude);

    expect(find.text('53,820.00 \$'), findsOneWidget);
    expect(find.text('42,180.00 \$'), findsOneWidget);
    expect(find.text('96,000.00 \$'), findsOneWidget);
  });

  testWidgets('the chart exposes one image label and the nav is excluded', (
    tester,
  ) async {
    final settings = await freshSettings();
    final semantics = tester.ensureSemantics();
    await _openPreview(tester, settings, AppPalette.solitude);

    expect(find.bySemanticsLabel('Seven-day spending'), findsOneWidget);
    final chart = tester.getSemantics(
      find.byKey(const ValueKey('theme-preview-chart')),
    );
    expect(chart.flagsCollection.isImage, isTrue);
    expect(find.bySemanticsLabel('Transactions'), findsNothing);
    expect(find.bySemanticsLabel('Trips'), findsNothing);

    semantics.dispose();
  });

  testWidgets('the floating panel never covers the last demo row', (
    tester,
  ) async {
    useViewport(tester, TestViewports.phonePortrait);
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.solitude);

    await tester.drag(
      find.byKey(const ValueKey('theme-preview-scroll')),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();

    final lastRow = find.byKey(const ValueKey('theme-preview-recent-3'));
    final panel = find.byKey(const ValueKey('theme-preview-panel'));
    expect(
      tester.getBottomLeft(lastRow).dy,
      lessThan(tester.getTopLeft(panel).dy),
    );
    expect(
      tester.getTopLeft(panel).dy - tester.getBottomLeft(lastRow).dy,
      greaterThanOrEqualTo(16),
    );
  });

  testWidgets('1.5x on a 360dp phone has no overflow and 48dp controls', (
    tester,
  ) async {
    useViewport(tester, TestViewports.phoneSmall);
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.catppuccin, textScale: 1.5);

    expect(
      tester.getSize(find.byKey(const ValueKey('theme-preview-panel'))).height,
      180,
      reason: 'the chip drops to its own row at 1.3x',
    );
    for (final key in [
      'theme-preview-back',
      'theme-preview-try-another',
      'theme-preview-chip',
      'theme-preview-use',
    ]) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        greaterThanOrEqualTo(48),
        reason: '$key is below the 48dp target',
      );
    }
    // The commit stays on screen without scrolling the demo.
    expect(
      tester.getRect(find.byKey(const ValueKey('theme-preview-use'))).bottom,
      lessThanOrEqualTo(TestViewports.phoneSmall.height),
    );
  });

  testWidgets('360dp at 1.0x keeps the panel on one row', (tester) async {
    useViewport(tester, TestViewports.phoneSmall);
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.catppuccin);

    expect(
      tester.getSize(find.byKey(const ValueKey('theme-preview-panel'))).height,
      128,
    );
    expect(_chipLabel(tester), 'Catppuccin');
    for (final key in [
      'theme-preview-back',
      'theme-preview-try-another',
      'theme-preview-chip',
      'theme-preview-use',
    ]) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        greaterThanOrEqualTo(48),
      );
    }
  });

  testWidgets('the demo category dots are the resolver\'s own colours', (
    tester,
  ) async {
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.catppuccin);

    final scheme = Theme.of(
      tester.element(find.byKey(const ValueKey('theme-preview-demo'))),
    ).colorScheme;
    // The fill the demo rows are drawn on. A dot resolved against the page
    // would be a colour the rows never sit on.
    final fill = AppSurfaces.specFor(AppSurfaceTier.raised, scheme).color;

    final breakdownMetas = [
      ExpenseCategory.food,
      ExpenseCategory.travel,
      ExpenseCategory.housing,
      ExpenseCategory.other,
    ].map(CategoryRegistry.metaFor).toList();
    for (var i = 0; i < breakdownMetas.length; i++) {
      final dot = tester.widget<Container>(
        find.byKey(ValueKey('theme-preview-breakdown-dot-$i')),
      );
      expect(
        (dot.decoration! as BoxDecoration).color,
        AppCategoryColour.forMeta(breakdownMetas[i], fill, scheme: scheme),
        reason:
            'dot $i must be the colour the app would paint for '
            '${breakdownMetas[i].name} on this card, not the registry hex',
      );
    }

    final food = CategoryRegistry.metaFor(ExpenseCategory.food);
    final travel = CategoryRegistry.metaFor(ExpenseCategory.travel);
    final salary = CategoryRegistry.metaForIncome('salary');
    // The demo labels income by its role rather than by its category name, so
    // the meta it hands the row is the same copy the screen builds.
    final income = CategoryMeta(
      id: salary.id,
      name: 'Income',
      icon: salary.icon,
      color: salary.color,
      popularity: salary.popularity,
    );
    final recentMetas = [food, food, income, travel];
    for (var i = 0; i < recentMetas.length; i++) {
      final tile = tester.widget<Container>(
        find.byKey(ValueKey('theme-preview-recent-dot-$i')),
      );
      expect(
        (tile.decoration! as BoxDecoration).color,
        AppCategoryColour.forMeta(
          recentMetas[i],
          fill,
          scheme: scheme,
        ).withValues(alpha: 0.16),
        reason: 'recent tile $i must use the resolved category colour',
      );
    }
  });

  testWidgets('1.5x on 360x800 keeps all five nav labels whole', (
    tester,
  ) async {
    useViewport(tester, const Size(360, 800));
    final settings = await freshSettings();
    await _openPreview(tester, settings, AppPalette.catppuccin, textScale: 1.5);

    expect(
      tester.takeException(),
      isNull,
      reason: 'the demo overflowed at 1.5x on a 360dp phone',
    );

    expect(
      tester.getSize(find.byKey(const ValueKey('theme-preview-nav'))).height,
      68,
      reason: 'the bar keeps its 68dp height',
    );

    const labels = ['Transactions', 'Trips', 'Overview', 'Pack', 'Places'];
    for (var i = 0; i < labels.length; i++) {
      final slot = find.byKey(ValueKey('theme-preview-nav-slot-$i'));
      final slotRect = tester.getRect(slot);
      expect(
        slotRect.height,
        greaterThanOrEqualTo(48),
        reason: 'a nav slot must still be a 48dp target',
      );
      expect(
        slotRect.width,
        greaterThanOrEqualTo(48),
        reason: 'a nav slot must still be a 48dp target',
      );

      final labelFinder = find.byKey(ValueKey('theme-preview-nav-label-$i'));
      final text = tester.widget<Text>(labelFinder);
      expect(text.data, labels[i]);
      expect(text.maxLines, 1, reason: '${labels[i]} must not wrap');
      expect(text.softWrap, isFalse);

      final paragraph = tester.renderObject<RenderParagraph>(labelFinder);
      expect(
        paragraph.didExceedMaxLines,
        isFalse,
        reason: '${labels[i]} was trimmed instead of fitted',
      );
      // One laid-out line: selecting the whole label yields a single line box.
      expect(
        paragraph
            .getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: labels[i].length),
            )
            .length,
        1,
        reason: '${labels[i]} still occupies more than one line',
      );
      // Fitted, not clipped: the label paints entirely inside its slot.
      final painted = tester.getRect(labelFinder);
      expect(painted.left, greaterThanOrEqualTo(slotRect.left - 0.01));
      expect(painted.right, lessThanOrEqualTo(slotRect.right + 0.01));
      expect(painted.top, greaterThanOrEqualTo(slotRect.top - 0.01));
      expect(painted.bottom, lessThanOrEqualTo(slotRect.bottom + 0.01));
    }
  });

  testWidgets('reduced motion lays the panel at rest immediately', (
    tester,
  ) async {
    useViewport(tester, TestViewports.phonePortrait);
    final settings = await freshSettings();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkFor(AppPalette.solitude),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: ThemePreviewScreen(
              settings: settings,
              palette: AppPalette.catppuccin,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final slide = tester.widget<Transform>(
      find.byKey(const ValueKey('theme-preview-panel-slide')),
    );
    expect(
      slide.transform.getTranslation().y,
      0,
      reason: 'reduced motion removes the 16dp slide',
    );

    final animated = tester.widget<AnimatedTheme>(
      find
          .descendant(
            of: find.byType(ThemePreviewScreen),
            matching: find.byType(AnimatedTheme),
          )
          .first,
    );
    expect(
      animated.duration,
      Duration.zero,
      reason: 'the theme cross-fade is off too',
    );
  });

  testWidgets('the four demo cards reveal once with a 40ms stagger', (
    tester,
  ) async {
    useViewport(tester, TestViewports.phonePortrait);
    final settings = await freshSettings();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkFor(AppPalette.solitude),
        home: ThemePreviewScreen(
          settings: settings,
          palette: AppPalette.catppuccin,
        ),
      ),
    );
    await tester.pump();

    for (var i = 0; i < 4; i++) {
      expect(_revealOpacity(tester, 'theme-preview-reveal-$i'), 0);
      expect(
        _revealOffset(tester, 'theme-preview-reveal-$i'),
        8,
        reason: 'each card starts 8dp below its resting place',
      );
    }

    await tester.pump(const Duration(milliseconds: 40));
    expect(
      _revealOpacity(tester, 'theme-preview-reveal-0'),
      greaterThan(_revealOpacity(tester, 'theme-preview-reveal-1')),
      reason: 'a 40ms stagger keeps the first card ahead of the second',
    );

    await tester.pump(const Duration(milliseconds: 300));
    for (var i = 0; i < 4; i++) {
      expect(_revealOpacity(tester, 'theme-preview-reveal-$i'), 1);
      expect(_revealOffset(tester, 'theme-preview-reveal-$i'), 0);
    }

    // One-shot: time after the entrance cannot replay it.
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 4; i++) {
      expect(_revealOpacity(tester, 'theme-preview-reveal-$i'), 1);
    }
  });

  testWidgets('reduced motion lands the demo cards at rest immediately', (
    tester,
  ) async {
    useViewport(tester, TestViewports.phonePortrait);
    final settings = await freshSettings();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.darkFor(AppPalette.solitude),
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: ThemePreviewScreen(
              settings: settings,
              palette: AppPalette.catppuccin,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    for (var i = 0; i < 4; i++) {
      expect(_revealOpacity(tester, 'theme-preview-reveal-$i'), 1);
      expect(_revealOffset(tester, 'theme-preview-reveal-$i'), 0);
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

String _chipLabel(WidgetTester tester) {
  final chip = find.byKey(const ValueKey('theme-preview-chip'));
  final label = find.descendant(of: chip, matching: find.byType(Text));
  return tester.widget<Text>(label).data!;
}

Future<void> _openPreview(
  WidgetTester tester,
  SettingsProvider settings,
  AppPalette palette, {
  ValueNotifier<AppPalette?>? result,
  double textScale = 1.0,
}) async {
  await tester.pumpWidget(
    _PreviewHost(
      settings: settings,
      palette: palette,
      result: result,
      textScale: textScale,
    ),
  );
  await tester.tap(find.byKey(const ValueKey('open-preview')));
  await tester.pumpAndSettle();
}

class _PreviewHost extends StatelessWidget {
  const _PreviewHost({
    required this.settings,
    required this.palette,
    this.result,
    this.textScale = 1.0,
  });

  final SettingsProvider settings;
  final AppPalette palette;
  final ValueNotifier<AppPalette?>? result;
  final double textScale;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: AppTheme.darkFor(AppPalette.solitude),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              key: const ValueKey('open-preview'),
              onPressed: () async {
                final chosen = await Navigator.of(context).push<AppPalette>(
                  MaterialPageRoute<AppPalette>(
                    builder: (_) => ThemePreviewScreen(
                      settings: settings,
                      palette: palette,
                    ),
                  ),
                );
                result?.value = chosen;
              },
              child: const Text('Open preview'),
            ),
          ),
        ),
      ),
    );
  }
}
