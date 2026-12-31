import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../providers/transaction_provider.dart';
import 'category_grid.dart';
import '../settings/category_management_screen.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// Searches all categories of one kind and returns the selected value.
Future<CategoryMeta?> showCategoryMoreSheet(
  BuildContext context, {
  required List<CategoryMeta> categories,
  String? selectedId,
  CategoryKind? createKind,
  bool showShortcuts = false,
}) {
  return showModalBottomSheet<CategoryMeta>(
    context: context,
    isScrollControlled: true,
    builder: (_) => CategoryMoreSheet(
      categories: categories,
      selectedId: selectedId,
      showShortcuts: showShortcuts,
      createKind: createKind,
    ),
  );
}

/// The sheet itself: a search field and the filtered category rows.
class CategoryMoreSheet extends StatefulWidget {
  const CategoryMoreSheet({
    super.key,
    required this.categories,
    this.selectedId,
    this.showShortcuts = false,
    this.createKind,
  });

  /// Every category the sheet may offer, in the picker's reading order.
  final List<CategoryMeta> categories;

  /// The id of the value currently chosen, so the sheet can mark it.
  final String? selectedId;
  final bool showShortcuts;
  final CategoryKind? createKind;

  @override
  State<CategoryMoreSheet> createState() => _CategoryMoreSheetState();
}

class _CategoryMoreSheetState extends State<CategoryMoreSheet> {
  String _query = '';
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = AppTokens.of(context);
    final needle = _query.trim().toLowerCase();
    final matches = [
      for (final meta in widget.categories)
        if (needle.isEmpty || meta.name.toLowerCase().contains(needle)) meta,
    ];

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.75,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.lg,
              AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.showShortcuts
                            ? 'Add category'
                            : 'All categories',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    Text('${matches.length}', style: AppType.label(scheme)),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  key: const ValueKey('category-search-field'),
                  autofocus: !widget.showShortcuts,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: const InputDecoration(
                    hintText: 'Search categories',
                    prefixIcon: Icon(Icons.search_rounded, size: 20),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (widget.createKind case final kind?)
                  TextButton.icon(
                    onPressed: () async {
                      FocusScope.of(context).unfocus();
                      final result = await editTransactionCategory(
                        context,
                        kind,
                      );
                      if (!context.mounted || result == null) return;
                      final existing = widget.categories
                          .where(
                            (m) =>
                                m.name.toLowerCase() ==
                                result.name.toLowerCase(),
                          )
                          .firstOrNull;
                      // A suggestion has no stored style. Persist the user's
                      // chosen icon and colour even if its name is suggested.
                      if (existing != null &&
                          !existing.id.startsWith('suggested:')) {
                        Navigator.pop(context, existing);
                        return;
                      }
                      final saved = await context
                          .read<TransactionProvider>()
                          .createTransactionCategory(result);
                      if (!context.mounted) return;
                      if (saved == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Couldn’t save this category. Try again.',
                            ),
                          ),
                        );
                        return;
                      }
                      Navigator.pop(context, saved);
                    },
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add a custom category'),
                  ),
                Flexible(
                  fit: widget.showShortcuts && needle.isEmpty && !_expanded
                      ? FlexFit.loose
                      : FlexFit.tight,
                  child: widget.showShortcuts && needle.isEmpty && !_expanded
                      ? SingleChildScrollView(
                          child: CategoryGrid(
                            recent: context
                                .read<TransactionProvider>()
                                .recentCategories
                                .where((c) => matches.any((m) => m.id == c.id))
                                .toList(),
                            all: matches,
                            selectedId: '',
                            includeCustom: true,
                            onPick: (m) => Navigator.pop(context, m),
                            onMore: () => setState(() => _expanded = true),
                          ),
                        )
                      : matches.isEmpty
                      ? Align(
                          alignment: Alignment.topLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.xs),
                            child: Text(
                              'No category matches "$_query".',
                              key: const ValueKey('category-search-empty'),
                              style: AppType.meta(scheme),
                            ),
                          ),
                        )
                      : ListView.builder(
                          key: const ValueKey('category-more-list'),
                          padding: EdgeInsets.zero,
                          itemCount: matches.length,
                          itemBuilder: (context, index) {
                            final meta = matches[index];
                            final isSelected = meta.id == widget.selectedId;
                            return _MoreCategoryRow(
                              key: ValueKey('category-more-${meta.id}'),
                              meta: meta,
                              selected: isSelected,
                              selectedTint: tokens.primary,
                              onTap: () => Navigator.pop(context, meta),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One row of the full list: its mark, its name, and a check when chosen.
class _MoreCategoryRow extends StatelessWidget {
  const _MoreCategoryRow({
    super.key,
    required this.meta,
    required this.selected,
    required this.selectedTint,
    required this.onTap,
  });

  final CategoryMeta meta;
  final bool selected;
  final Color selectedTint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = AppCategorySurfaces.on(meta, scheme, page: scheme.surface);

    return Semantics(
      button: true,
      selected: selected,
      label: 'Category ${meta.name}',
      child: InkWell(
        borderRadius: AppRadii.controlRadius,
        onTap: onTap,
        child: AnimatedContainer(
          duration: AppMotion.enabled(context) ? AppMotion.fast : Duration.zero,
          decoration: BoxDecoration(
            color: selected ? tint.withValues(alpha: .10) : Colors.transparent,
            borderRadius: AppRadii.controlRadius,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          constraints: const BoxConstraints(minHeight: 52),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tint.withValues(alpha: 0.16),
                  borderRadius: AppRadii.controlRadius,
                ),
                child: Icon(meta.icon, size: 18, color: tint),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  meta.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.body(scheme),
                ),
              ),
              if (selected)
                Icon(Icons.check_rounded, size: 20, color: selectedTint),
            ],
          ),
        ),
      ),
    );
  }
}
