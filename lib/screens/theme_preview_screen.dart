import 'overview/fieldbook_cover.dart';

import 'package:flutter/material.dart';

import 'package:daily_companion/models/expense_category_meta.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/app_button.dart';
import 'package:daily_companion/widgets/app_icon_controls.dart';
import 'package:daily_companion/widgets/app_motion.dart';

/// Where the preview was opened from.
///
/// The only visible difference is the `Use this theme` hint: setup STAGES the
/// family, Settings APPLIES it. Nothing else about the screen changes.
enum ThemePreviewSource { setup, settings }

/// A read-only, full-screen demonstration of a candidate theme family.
///
/// The screen is wrapped in the CANDIDATE palette's theme, not the app's, so a
/// user can see what a family looks like before committing to it. It reads the
/// current currency and the current brightness choice, writes nothing, and
/// returns the chosen family from `Use this theme` (or null from `Back`).
class ThemePreviewScreen extends StatefulWidget {
  const ThemePreviewScreen({
    super.key,
    required this.settings,
    required this.palette,
    this.source = ThemePreviewSource.setup,
  });

  final SettingsProvider settings;

  /// The family being previewed. `Try another` replaces this locally.
  final AppPalette palette;

  final ThemePreviewSource source;

  @override
  State<ThemePreviewScreen> createState() => _ThemePreviewScreenState();
}

class _ThemePreviewScreenState extends State<ThemePreviewScreen>
    with SingleTickerProviderStateMixin {
  late AppPalette _palette = widget.palette;
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: AppMotion.medium,
  );
  bool _slideStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_slideStarted) return;
    _slideStarted = true;
    if (AppMotion.enabled(context)) {
      _slide.forward();
    } else {
      _slide.value = 1;
    }
  }

  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  /// What the candidate family would resolve to RIGHT NOW.
  ///
  /// System follows the platform, Light asks the family (a dark-only family
  /// falls back to dark), Dark is dark. This is the same resolution the app
  /// performs for the stored family, read through the preview's own candidate.
  ThemeVariant get _variant => switch (widget.settings.themeMode) {
    ThemeMode.light =>
      AppPalettes.lightFor(_palette) != null
          ? ThemeVariant.light
          : ThemeVariant.dark,
    ThemeMode.dark => ThemeVariant.dark,
    ThemeMode.system =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark
          ? ThemeVariant.dark
          : ThemeVariant.light,
  };

  void _cycle() {
    final index = themeGridOrder.indexOf(_palette);
    setState(
      () => _palette = themeGridOrder[(index + 1) % themeGridOrder.length],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppTheme.forVariant(_palette, _variant);
    final motion = AppMotion.enabled(context) ? AppMotion.fast : Duration.zero;

    return Theme(
      data: theme,
      child: AnimatedTheme(
        duration: motion,
        curve: Curves.easeOutCubic,
        data: theme,
        child: Builder(
          builder: (context) {
            final scheme = Theme.of(context).colorScheme;
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final stacked = textScale >= 1.3;
            final panelHeight = stacked ? 180.0 : 128.0;

            return Scaffold(
              key: const ValueKey('theme-preview-demo'),
              backgroundColor: scheme.surface,
              // The demo bar continues behind the dock so the scroll clearance
              // in the spec (nav + 8 + panel + 16) lands the last row exactly
              // 16dp above the floating panel.
              extendBody: true,
              bottomNavigationBar: _DemoNav(scheme: scheme),
              body: Semantics(
                container: true,
                explicitChildNodes: true,
                label: 'Theme preview',
                value: 'Preview of the ${_palette.label} theme',
                child: SafeArea(
                  bottom: false,
                  child: Stack(
                    children: [
                      Column(
                        children: [
                          _DemoTopBar(scheme: scheme),
                          Expanded(
                            child: SingleChildScrollView(
                              key: const ValueKey('theme-preview-scroll'),
                              padding: EdgeInsets.fromLTRB(
                                AppSpacing.md,
                                0,
                                AppSpacing.md,
                                68 + 8 + panelHeight + AppSpacing.md,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 560,
                                  ),
                                  child: _DemoStack(
                                    settings: widget.settings,
                                    scheme: scheme,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      // Keep sample rows from peeking through the narrow gap
                      // between the floating controls and the bottom bar.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: 68 + 8 + panelHeight + 12,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  scheme.surface.withValues(alpha: 0),
                                  scheme.surface,
                                ],
                                stops: const [0, .14],
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: SafeArea(
                          top: false,
                          minimum: const EdgeInsets.only(bottom: 68 + 8),
                          child: AnimatedBuilder(
                            animation: _slide,
                            builder: (context, child) => Transform.translate(
                              key: const ValueKey('theme-preview-panel-slide'),
                              offset: Offset(0, (1 - _slide.value) * 16),
                              child: child,
                            ),
                            child: _panel(context, stacked, panelHeight),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _panel(BuildContext context, bool stacked, double height) {
    final scheme = Theme.of(context).colorScheme;

    final chip = _ThemeChip(scheme: scheme, label: _palette.label, onTap: null);
    final actions = Row(
      children: [
        _PanelButton(
          key: const ValueKey('theme-preview-back'),
          scheme: scheme,
          label: 'Back',
          icon: Icons.arrow_back_rounded,
          minWidth: 64,
          semanticHint: 'Returns without changing the theme',
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: AppSpacing.xs),
        _PanelButton(
          key: const ValueKey('theme-preview-try-another'),
          scheme: scheme,
          label: 'Try another',
          minWidth: 48,
          onPressed: _cycle,
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Container(
            key: const ValueKey('theme-preview-panel'),
            height: height,
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: AppRadii.surfaceRadius,
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: stacked
                  ? [
                      actions,
                      _useButton(context),
                      SizedBox(
                        height: 48,
                        child: Align(alignment: Alignment.center, child: chip),
                      ),
                    ]
                  : [
                      Row(
                        children: [
                          actions,
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerRight,
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxHeight: 48,
                                ),
                                child: chip,
                              ),
                            ),
                          ),
                        ],
                      ),
                      _useButton(context),
                    ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _useButton(BuildContext context) {
    final hint = widget.source == ThemePreviewSource.settings
        ? 'Applies this theme'
        : 'Selects this theme';

    return Semantics(
      hint: hint,
      child: AppButton.primary(
        key: const ValueKey('theme-preview-use'),
        label: 'Use this theme',
        height: 48,
        onPressed: () => Navigator.of(context).pop(_palette),
      ),
    );
  }
}

class _PanelButton extends StatelessWidget {
  const _PanelButton({
    super.key,
    required this.scheme,
    required this.label,
    required this.onPressed,
    required this.minWidth,
    this.icon,
    this.semanticHint,
  });

  final ColorScheme scheme;
  final String label;
  final VoidCallback onPressed;
  final double minWidth;
  final IconData? icon;
  final String? semanticHint;

  @override
  Widget build(BuildContext context) {
    final ink = AppTokens.of(context).textPrimary;
    return Semantics(
      hint: semanticHint,
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: ink,
          minimumSize: Size(minWidth, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadii.control),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 18, color: ink),
              const SizedBox(width: AppSpacing.xxs),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.body(scheme)
                    .copyWith(color: ink, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeChip extends StatelessWidget {
  const _ThemeChip({required this.scheme, required this.label, this.onTap});

  final ColorScheme scheme;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return Semantics(
      container: true,
      label: 'Preview theme, $label',
      hint: 'Opens the theme list',
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: const ValueKey('theme-preview-chip'),
            onTap: onTap,
            borderRadius: AppRadii.controlRadius,
            child: Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              decoration: BoxDecoration(
                borderRadius: AppRadii.controlRadius,
                border: Border.all(color: scheme.outline),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.meta(scheme)
                          .copyWith(color: tokens.textPrimary),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 18,
                    color: tokens.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DemoTopBar extends StatelessWidget {
  const _DemoTopBar({required this.scheme});

  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Overview',
                    style: AppType.screenTitle(
                      scheme,
                      family: tokens.displayFamily,
                    ).copyWith(fontSize: 30, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
              Text('Sample data', style: AppType.meta(scheme)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoStack extends StatelessWidget {
  const _DemoStack({required this.settings, required this.scheme});

  final SettingsProvider settings;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final symbol = settings.currency.symbol;
    final raised = AppSurfaces.specFor(AppSurfaceTier.raised, scheme).color;
    final breakdown = _breakdownRows();
    final recent = _recentRows();
    // Resolved per row against the fill the rows are actually drawn on: both
    // lists sit in a `raised` AppSurface below. The demo has to call the same
    // resolver the real screens call, with the same surface, or a preview can
    // show a category colour the app would never paint.
    final breakdownColours = [
      for (final row in breakdown)
        AppCategoryColour.forMeta(row.meta, raised, scheme: scheme),
    ];
    final recentColours = [
      for (final row in recent)
        AppCategoryColour.forMeta(row.meta, raised, scheme: scheme),
    ];
    String money(double value) => AppFormat.money(value, symbol: symbol);
    return StaggeredReveal(
      spacing: AppSpacing.xs,
      debugLabel: 'theme-preview-reveal',
      children: [
        _BalanceCard(scheme: scheme, money: money),
        _MonthCard(scheme: scheme, money: money),
        AppSurface(
          tier: AppSurfaceTier.raised,
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Last seven days', style: AppType.rowTitle(scheme)),
              ),
              const SizedBox(height: 12),
              _SevenDayChart(scheme: scheme),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Spending by category',
                  style: AppType.rowTitle(scheme),
                ),
              ),
              for (var i = 0; i < breakdown.length; i++)
                _BreakdownRow(
                  index: i,
                  name: breakdown[i].name,
                  amount: money(breakdown[i].amount),
                  colour: breakdownColours[i],
                  fraction: breakdown[i].amount / breakdown.first.amount,
                  scheme: scheme,
                ),
            ],
          ),
        ),
        // The demo rows are a FIXED 56dp, as the spec requires. At 1.5x a
        // title plus a meta line is taller than the row, so the list clamps to
        // 1.3x (the same device the app's own dock uses) and the labels stay
        // whole instead of being clipped.
        MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: AppSurface(
            tier: AppSurfaceTier.raised,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < recent.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: scheme.outlineVariant,
                    ),
                  _RecentRow(
                    key: ValueKey('theme-preview-recent-$i'),
                    index: i,
                    title: recent[i].title,
                    category: recent[i].category,
                    amount: money(recent[i].amount),
                    colour: recentColours[i],
                    icon: recent[i].meta.icon,
                    scheme: scheme,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<_Breakdown> _breakdownRows() => [
    _Breakdown(
      name: 'Food',
      meta: _expenseMeta(ExpenseCategory.food),
      amount: 14200,
    ),
    _Breakdown(
      name: 'Travel',
      meta: _expenseMeta(ExpenseCategory.travel),
      amount: 9600,
    ),
    _Breakdown(
      name: 'Home',
      meta: _expenseMeta(ExpenseCategory.housing),
      amount: 8400,
    ),
    _Breakdown(
      name: 'Other',
      meta: _expenseMeta(ExpenseCategory.other),
      amount: 9980,
    ),
  ];

  List<_Recent> _recentRows() {
    final food = _expenseMeta(ExpenseCategory.food);
    final travel = _expenseMeta(ExpenseCategory.travel);
    final income = CategoryRegistry.metaForIncome('salary');
    return [
      _Recent(
        title: 'Lakeside dinner',
        category: 'Food',
        meta: food,
        amount: -1250,
      ),
      _Recent(
        title: 'Morning coffee',
        category: 'Food',
        meta: food,
        amount: -220,
      ),
      _Recent(
        title: 'Salary',
        category: 'Income',
        meta: CategoryMeta(
          id: income.id,
          name: 'Income',
          icon: income.icon,
          color: income.color,
          popularity: income.popularity,
        ),
        amount: 45000,
      ),
      _Recent(
        title: 'Bus to Pokhara',
        category: 'Travel',
        meta: travel,
        amount: -1100,
      ),
    ];
  }

  static CategoryMeta _expenseMeta(ExpenseCategory category) =>
      CategoryRegistry.metaFor(category);
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.scheme, required this.money});

  final ColorScheme scheme;
  final String Function(double) money;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final ink = FieldbookCover.lettering(scheme, null, false);
    return FieldbookCover(
      footer: null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'This month’s net',
            style: AppType.label(scheme).copyWith(color: ink),
          ),
          const SizedBox(height: AppSpacing.xxs),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              money(96000 - 42180),
              maxLines: 1,
              style: AppType.displayFigure(
                scheme,
                family: tokens.displayFamily,
              ).copyWith(color: ink),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({required this.scheme, required this.money});

  final ColorScheme scheme;
  final String Function(double) money;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final figure = Theme.of(context).textTheme.headlineSmall
        ?.copyWith(fontFeatures: AppType.tabularFigures);
    return AppSurface(
      tier: AppSurfaceTier.raised,
      child: Row(
        children: [
          Expanded(
            child: _MonthFigure(
              label: 'Spent',
              amount: money(42180),
              colour: tokens.expense,
              style: figure,
              scheme: scheme,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: _MonthFigure(
              label: 'Income',
              amount: money(96000),
              colour: tokens.income,
              style: figure,
              scheme: scheme,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthFigure extends StatelessWidget {
  const _MonthFigure({
    required this.label,
    required this.amount,
    required this.colour,
    required this.style,
    required this.scheme,
  });

  final String label;
  final String amount;
  final Color colour;
  final TextStyle? style;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppType.meta(scheme)),
        const SizedBox(height: AppSpacing.xxs),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            amount,
            maxLines: 1,
            style: style?.copyWith(color: colour),
          ),
        ),
      ],
    );
  }
}

class _Breakdown {
  const _Breakdown({
    required this.name,
    required this.meta,
    required this.amount,
  });

  final String name;
  final CategoryMeta meta;
  final double amount;
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({
    required this.index,
    required this.name,
    required this.amount,
    required this.colour,
    required this.fraction,
    required this.scheme,
  });

  final int index;
  final String name;
  final String amount;
  final Color colour;
  final double fraction;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                key: ValueKey('theme-preview-breakdown-dot-$index'),
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: colour,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(child: Text(name, style: AppType.body(scheme))),
              const SizedBox(width: AppSpacing.xs),
              Text(amount, style: AppType.body(scheme)),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: AppRadii.pillRadius,
            child: LinearProgressIndicator(
              value: fraction.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: scheme.outlineVariant,
              valueColor: AlwaysStoppedAnimation<Color>(colour),
            ),
          ),
        ],
      ),
    );
  }
}

class _Recent {
  const _Recent({
    required this.title,
    required this.category,
    required this.meta,
    required this.amount,
  });

  final String title;
  final String category;
  final CategoryMeta meta;
  final double amount;
}

class _RecentRow extends StatelessWidget {
  const _RecentRow({
    super.key,
    required this.index,
    required this.title,
    required this.category,
    required this.amount,
    required this.colour,
    required this.icon,
    required this.scheme,
  });

  final int index;
  final String title;
  final String category;
  final String amount;
  final Color colour;
  final IconData icon;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    return SizedBox(
      height: 56,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Row(
          children: [
            Container(
              key: ValueKey('theme-preview-recent-dot-$index'),
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colour.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(AppRadii.control),
              ),
              child: Icon(icon, size: 20, color: colour),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.rowTitle(scheme),
                  ),
                  Text(category, style: AppType.meta(scheme)),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                amount,
                maxLines: 1,
                style: AppType.body(scheme).copyWith(
                  color: tokens.textPrimary,
                  fontFeatures: AppType.tabularFigures,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SevenDayChart extends StatelessWidget {
  const _SevenDayChart({required this.scheme});

  final ColorScheme scheme;

  static const List<double> _values = [4.2, 6.8, 3.1, 9.4, 5.5, 2.4, 7.1];
  static const double _max = 9.4;

  @override
  Widget build(BuildContext context) {
    final labels = _weekdayLabels();
    final values = _values
        .map((value) => '${value.toStringAsFixed(1)}k')
        .join(', ');
    return Semantics(
      key: const ValueKey('theme-preview-chart'),
      image: true,
      label: 'Seven-day spending',
      value: values,
      child: ExcludeSemantics(
        child: SizedBox(
          height: 96,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < _values.length; i++)
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: FractionallySizedBox(
                            heightFactor: (_values[i] / _max).clamp(0.0, 1.0),
                            child: Container(width: 6, color: scheme.primary),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Container(height: 1, color: scheme.outlineVariant),
              const SizedBox(height: AppSpacing.xxs),
              Row(
                children: [
                  for (final label in labels)
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        style: AppType.meta(scheme),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Row(
                children: [
                  for (var i = 0; i < _values.length; i++)
                    Expanded(
                      child: Center(
                        child: i == _values.length - 1
                            ? Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  color: scheme.tertiary,
                                  shape: BoxShape.circle,
                                ),
                              )
                            : const SizedBox(width: 4, height: 4),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  static List<String> _weekdayLabels() {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final now = DateTime.now();
    return [
      for (var back = 6; back >= 0; back--)
        names[now.subtract(Duration(days: back)).weekday - 1],
    ];
  }
}

/// The preview's replica of the app's dock.
///
/// A [NavigationBar] cannot be used here: its label is a plain [Text], so at
/// 1.5x on a 360dp phone "Transactions" wraps inside a 68dp bar and clips. The
/// demo is a picture of the app, and a clipped label in a theme preview reads
/// as a defect in the theme. Each slot is laid out by hand instead, with the
/// label in a [FittedBox] so all five stay whole at every scale.
///
/// The real dock in `home_screen.dart` is untouched: it clamps its own text
/// scale to 1.15 and never reads this widget.
class _DemoNav extends StatelessWidget {
  const _DemoNav({required this.scheme});

  final ColorScheme scheme;

  /// The same five slots, icons and labels the real dock uses.
  static const List<({IconData icon, String label})> _destinations = [
    (icon: Icons.receipt_long_outlined, label: 'Transactions'),
    (icon: Icons.route_outlined, label: 'Trips'),
    (icon: Icons.dashboard_rounded, label: 'Overview'),
    (icon: Icons.checklist_rounded, label: 'Pack'),
    (icon: Icons.place_outlined, label: 'Places'),
  ];

  /// The demo points at the middle tab, as the real dock's default does.
  static const int _selected = 2;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('theme-preview-nav'),
      height: 68,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outline)),
      ),
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: Row(
            children: [
              for (var i = 0; i < _destinations.length; i++)
                Expanded(
                  child: _DemoNavSlot(
                    key: ValueKey('theme-preview-nav-slot-$i'),
                    icon: _destinations[i].icon,
                    label: _destinations[i].label,
                    labelKey: ValueKey('theme-preview-nav-label-$i'),
                    selected: i == _selected,
                    scheme: scheme,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DemoNavSlot extends StatelessWidget {
  const _DemoNavSlot({
    super.key,
    required this.icon,
    required this.label,
    required this.labelKey,
    required this.selected,
    required this.scheme,
  });

  final IconData icon;
  final String label;
  final Key labelKey;
  final bool selected;
  final ColorScheme scheme;

  @override
  Widget build(BuildContext context) {
    final foreground = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    return SizedBox(
      height: 68,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 30,
            decoration: BoxDecoration(
              color: selected ? scheme.primaryContainer : Colors.transparent,
              borderRadius: AppRadii.pillRadius,
            ),
            child: Icon(icon, size: 20, color: foreground),
          ),
          const SizedBox(height: AppSpacing.xxs),
          // ONE line, scaled to fit rather than wrapped or elided. The label
          // keeps its whole string; only its size gives way.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                key: labelKey,
                maxLines: 1,
                softWrap: false,
                style: AppType.label(scheme)
                    .copyWith(fontSize: 11, color: foreground),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
