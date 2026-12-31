import 'package:flutter/material.dart';

import '../../models/index.dart';
import '../../theme/app_chart_colors.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_motion.dart';

/// Use the V2 intrinsic chip sizes. A long label can take a whole line.
class CategoryGrid extends StatelessWidget {
  const CategoryGrid({
    super.key,
    required this.recent,
    required this.all,
    required this.selectedId,
    required this.onPick,
    required this.onMore,
    this.income = false,
    this.includeCustom = false,
    this.planned = const {},
  });
  final List<CategoryMeta> recent, all;
  final String selectedId;
  final ValueChanged<CategoryMeta> onPick;
  final VoidCallback onMore;
  final bool income;
  final bool includeCustom;
  final Set<String> planned;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final byId = {for (final m in all) m.id: m};
    final fromPlan = [for (final id in planned) ?byId[id]];
    final seen = <String>{...planned};
    final shortcuts = recent
        .where((item) => seen.add(item.id))
        .take(4)
        .toList();
    final visible = all
        .where(
          (m) => income
              ? IncomeCategory.values.any((c) => c.meta.id == m.id)
              : ExpenseCategory.values.any((c) => c.name == m.id) ||
                    (includeCustom && m.id.startsWith('custom:')),
        )
        .toList();
    visible.removeWhere(
      (m) =>
          planned.contains(m.id) ||
          (includeCustom && shortcuts.any((c) => c.id == m.id)),
    );
    final chosen = all.where((m) => m.id == selectedId).firstOrNull;
    if (chosen != null &&
        !planned.contains(selectedId) &&
        !visible.any((m) => m.id == selectedId)) {
      visible.insert(0, chosen);
    }
    final plainOther = !income && selectedId == ExpenseCategory.other.name;
    final prefix = income ? 'income-' : '';
    Widget chip(CategoryMeta? m, {bool recent = false}) {
      final active = m != null && m.id == selectedId;
      final name = m?.name ?? (income || includeCustom ? 'More' : 'Other');
      final base = m == null
          ? scheme.onSurfaceVariant
          : AppCategorySurfaces.on(m, scheme, page: scheme.surface);
      final fill = base.withValues(alpha: income ? .15 : .22);
      final tint = active
          ? _labelInk(
              base,
              Color.alphaBlend(fill, scheme.surface),
              scheme.onSurface,
            )
          : base;
      final callback = m == null || (plainOther && active)
          ? onMore
          : () => onPick(m);
      final key = m == null || (plainOther && active && !recent)
          ? '${prefix}category-more'
          : recent
          ? 'recent-${m.id}'
          : active
          ? '${prefix}category-selected-${m.id}'
          : 'tile-${m.id}';
      final icon = Icon(
        m?.icon ?? Icons.more_horiz_rounded,
        size: 18,
        color: active ? tint : scheme.onSurfaceVariant,
      );
      if (income) {
        return ChoiceChip(
          key: ValueKey(key),
          label: Text(name),
          avatar: icon,
          showCheckmark: false,
          backgroundColor: Colors.transparent,
          selected: active,
          onSelected: (_) => callback(),
          selectedColor: fill,
          labelStyle: AppType.label(scheme).copyWith(
            color: active ? tint : scheme.onSurface,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
          ),
          side: BorderSide(
            color: active ? tint : scheme.outlineVariant,
            width: active ? 1.5 : 1,
          ),
        );
      }
      return AnimatedSelectionScale(
        key: ValueKey('${recent ? "recent" : "main"}-${m?.id}'),
        selected: active,
        child: Semantics(
          key: ValueKey(key),
          button: true,
          selected: active,
          label: m == null ? 'Other, search categories' : 'Category $name',
          onTap: callback,
          excludeSemantics: true,
          child: InkWell(
            borderRadius: AppRadii.controlRadius,
            onTap: callback,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AnimatedContainer(
                    duration: AppMotion.enabled(context)
                        ? AppMotion.chip
                        : Duration.zero,
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: active ? fill : Colors.transparent,
                      borderRadius: AppRadii.controlRadius,
                      border: Border.all(
                        color: active ? tint : scheme.outlineVariant,
                        width: active ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        icon,
                        const SizedBox(width: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            name,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: active ? tint : scheme.onSurface,
                              fontWeight: active
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        if (active || m == null) ...[
                          const SizedBox(width: AppSpacing.xxs),
                          Icon(
                            active
                                ? Icons.check_rounded
                                : Icons.chevron_right_rounded,
                            size: active ? 16 : 18,
                            color: tint,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget group(String label, List<Widget> chips) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: income ? AppSpacing.xs : 0,
          children: chips,
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (shortcuts.isNotEmpty) ...[
          group('Recent categories', [
            for (final m in shortcuts) chip(m, recent: true),
          ]),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (fromPlan.isNotEmpty) ...[
          group('From Money plan', [for (final m in fromPlan) chip(m)]),
          const SizedBox(height: AppSpacing.sm),
        ],
        group('All categories', [
          for (final m in visible) chip(m),
          if (!plainOther) chip(null),
        ]),
      ],
    );
  }
}

/// The chart palette targets marks. Small labels need extra contrast on a tint.
Color _labelInk(Color base, Color background, Color ink) {
  final bg = background.computeLuminance() + .05;
  for (var i = 0; i < 20; i++) {
    final candidate = Color.lerp(base, ink, i / 20)!;
    final fg = candidate.computeLuminance() + .05;
    if (fg / bg >= 4.55 || bg / fg >= 4.55) return candidate;
  }
  return ink;
}
