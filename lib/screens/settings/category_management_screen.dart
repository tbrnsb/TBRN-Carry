import 'package:flutter/material.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/budget_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_chart_colors.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'package:daily_companion/utils/format.dart';
import 'package:daily_companion/widgets/app_snack_bar.dart';
import 'package:daily_companion/widgets/edition.dart';

import '../budgets/budgets_screen.dart';
import '../transactions/category_transactions_screen.dart';
part 'category_fan.dart';

/// Add, rename, recolour and re-kind the user's own categories.
///
/// ITS OWN SCREEN, not a dropdown, because there is no list to choose from here:
/// a category is not a setting you pick, it is a thing you create. A sheet
/// behind a row would say "choose one of these" and then open a blank form, and
/// a chevron that opens a form is a promise the row does not keep.
///
/// The BUILT-IN categories are listed and not editable. They are the ones the
/// app reasons about — a budget can be set against them, a transaction stores
/// their id, and the CSV export writes their names — so renaming or recolouring
/// one here would either be silently ignored or would break what is already
/// filed under it. They are shown so the list is honest about what exists, and
/// marked, rather than being hidden and leaving the user to wonder where
/// Housing went.
class CategoryManagementScreen extends StatefulWidget {
  const CategoryManagementScreen({super.key});

  @override
  State<CategoryManagementScreen> createState() =>
      _CategoryManagementScreenState();
}

class _CategoryManagementScreenState extends State<CategoryManagementScreen> {
  List<CustomCategory> _custom = const [];
  bool _loading = true;
  bool _usedOnly = false, _searching = false;
  int _page = 0;
  String? _added;
  CategoryKind _kind = CategoryKind.expense;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final loaded = await StorageService().getCustomCategories();
    if (!mounted) return;
    setState(() {
      _custom = loaded;
      _loading = false;
    });
  }

  /// Republishes the categories to the rest of the app.
  ///
  /// Writing to the box is not enough. The pickers read the transaction
  /// provider's cache and the registry's copy, and both are filled at startup --
  /// so a category added on this screen was invisible everywhere else until the
  /// app was restarted. One call after every write, in one place, so no path can
  /// forget it.
  Future<void> _publish() async {
    final transactions = context.read<TransactionProvider>();
    // Budgets hold category ids, so a delete removes their keys from storage; the
    // in-memory limits have to be re-read too or the screen would keep showing a
    // removed limit until the app restarted. Optional because this screen's
    // widget tests mount only what the screen itself needs.
    final budgets = context.read<BudgetProvider?>();
    await transactions.loadRecentCustomCategories();
    // A DELETE rewrites every transaction filed under the category to Other,
    // and a rename changes the label those rows resolve to. Both happen in
    // storage, outside the provider, so its month and all-transactions caches
    // have to be re-read — otherwise the Transactions tab (and any open
    // category/budget view) keeps the old label until a month switch.
    await transactions.refreshTransactions();
    if (budgets != null) await budgets.load();
  }

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<TransactionProvider>();
    final budgets = context.watch<BudgetProvider?>();
    final now = DateTime.now();
    final (:start, :end) = CivilCalendar.display.window(now);
    final isIncome = _kind == CategoryKind.income;
    final activity = <String, _CategoryActivity>{};
    for (final row in ledger.allLiveMyLedgerTransactions()) {
      if (row.isIncome != isIncome ||
          row.date.isBefore(start) ||
          !row.date.isBefore(end)) {
        continue;
      }
      final current = activity.putIfAbsent(
        row.categoryMeta.id,
        _CategoryActivity.new,
      );
      final unit = row.currencyOr(ledger.currency);
      current.count++;
      current.totals.update(
        unit,
        (amount) => amount + row.amountInMinorUnits,
        ifAbsent: () => row.amountInMinorUnits,
      );
    }

    final query = _search.text.trim().toLowerCase();
    bool matches(String name) => name.toLowerCase().contains(query);
    final custom = _custom
        .where((category) => category.kind == _kind && matches(category.name))
        .toList();
    final builtIns =
        (isIncome
                ? CategoryRegistry.incomeCategories()
                : CategoryRegistry.expenseCategories())
            .where((category) => matches(category.name))
            .toList();

    if (_usedOnly) {
      custom.removeWhere((e) => !activity.containsKey(e.id));
      builtIns.removeWhere((e) => !activity.containsKey(e.id));
    }
    Future<void> showHistory(CategoryMeta meta) {
      FocusScope.of(context).unfocus();
      return Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CategoryTransactionsScreen(
            meta: meta,
            isIncome: isIncome,
            initialMonth: now,
            personalLedgerOnly: true,
          ),
        ),
      );
    }

    VoidCallback? limitAction(CategoryMeta meta) {
      if (isIncome || budgets == null) return null;
      return () {
        AppHaptics.tap();
        BudgetsScreen.editCategoryLimit(context, meta: meta);
      };
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final create = FilledButton.icon(
      key: const ValueKey('category-create'),
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
      onPressed: _loading ? null : _editNew,
      icon: const Icon(Icons.add_rounded),
      label: const Text('New category'),
    );
    final search = TextField(
      key: const ValueKey('category-search'),
      autofocus: true,
      controller: _search,
      onChanged: (_) => setState(() {
        _page = 0;
      }),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Search categories',
        prefixIcon: const Icon(Icons.search_rounded),
        suffixIcon: _search.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: () {
                  _search.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.close_rounded),
              ),
      ),
    );
    final kinds = Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant),
        color: scheme.surfaceContainerLowest,
      ),
      child: Row(
        children: [
          for (final kind in CategoryKind.values)
            Expanded(
              child: Semantics(
                selected: kind == _kind,
                child: TextButton(
                  key: ValueKey('category-kind-${kind.name}'),
                  style: TextButton.styleFrom(
                    backgroundColor: kind == _kind
                        ? scheme.primary
                        : Colors.transparent,
                    foregroundColor: kind == _kind
                        ? scheme.onPrimary
                        : scheme.onSurface,
                    minimumSize: const Size(0, 46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => setState(() {
                    _kind = kind;
                    _page = 0;
                    _added = null;
                  }),
                  child: Text(
                    kind == CategoryKind.expense ? 'Expenses' : 'Income',
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    int sum(CustomCategory c) => activity[c.id]?.totals[ledger.currency] ?? 0;
    final order = {for (final (i, c) in _custom.indexed) c.id: i};
    custom.sort((a, b) {
      final diff = sum(b).compareTo(sum(a));
      return diff == 0 ? order[a.id]!.compareTo(order[b.id]!) : diff;
    });
    final pages = (custom.length / 8).ceil();
    final requested = _page == -1
        ? custom.indexWhere((c) => c.id == _added) ~/ 8
        : _page;
    final page = requested.clamp(0, pages > 0 ? pages - 1 : 0);
    final shown = query.isEmpty ? custom.skip(page * 8).take(8) : custom;
    Widget row(CustomCategory c, {bool sheet = false}) {
      void close() {
        if (sheet) Navigator.of(context).pop();
      }

      final meta = CategoryRegistry.metaForCustom(c);
      final limit = limitAction(meta);
      return Material(
        color: c.id == _added
            ? scheme.surfaceContainerHigh
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: _CustomRow(
          category: c,
          activity: activity[c.id],
          onEdit: () {
            close();
            _edit(c);
          },
          onTap: () {
            close();
            showHistory(meta);
          },
          onLimit: limit == null
              ? null
              : () {
                  close();
                  limit();
                },
          onDelete: () {
            close();
            _confirmDelete(c);
          },
        ),
      );
    }

    void all() {
      var term = '';
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, refresh) {
            final results = custom
                .where((c) => c.name.toLowerCase().contains(term))
                .toList();
            return FractionallySizedBox(
              heightFactor: .9,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  14,
                  18,
                  MediaQuery.viewInsetsOf(ctx).bottom,
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Your categories',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        CloseButton(onPressed: () => Navigator.pop(ctx)),
                      ],
                    ),
                    TextField(
                      decoration: const InputDecoration(
                        hintText: 'Find a category',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onChanged: (s) =>
                          refresh(() => term = s.trim().toLowerCase()),
                    ),
                    Expanded(
                      child: results.isEmpty
                          ? const Center(child: Text('No matching categories'))
                          : ListView.separated(
                              itemCount: results.length,
                              itemBuilder: (_, i) =>
                                  row(results[i], sheet: true),
                              separatorBuilder: (_, i) =>
                                  const Divider(height: 1),
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }

    void turn(int index) {
      AppHaptics.select();
      setState(() => _page = (index + pages) % pages);
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Categories'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Close search' : 'Search categories',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              _search.clear();
            }),
          ),
          IconButton(
            tooltip: _usedOnly
                ? 'Show all categories'
                : 'Only categories used this month',
            isSelected: _usedOnly,
            icon: const Icon(Icons.tune_rounded),
            selectedIcon: Icon(Icons.filter_alt, color: scheme.primary),
            onPressed: () => setState(() {
              _usedOnly = !_usedOnly;
              _page = 0;
            }),
          ),
        ],
      ),
      bottomNavigationBar: isDaypass
          ? SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Align(
                heightFactor: 1,
                alignment: Alignment.centerRight,
                child: create,
              ),
            )
          : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              child: ListView(
                padding: AppSpacing.screenPadding,
                children: [
                  kinds,
                  if (_searching) ...[const SizedBox(height: 12), search],
                  if (_usedOnly)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: InputChip(
                        label: const Text('Used this month'),
                        onDeleted: () => setState(() => _usedOnly = false),
                      ),
                    ),
                  if (custom.isEmpty && builtIns.isEmpty)
                    const Text('No matching categories'),
                  if (custom.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Yours',
                            style: theme.textTheme.titleLarge,
                          ),
                        ),
                        if (query.isEmpty)
                          TextButton(
                            onPressed: all,
                            child: Text('View all ${custom.length} ›'),
                          ),
                      ],
                    ),
                    if (query.isEmpty)
                      _MonthFan(
                        custom,
                        activity,
                        ledger.currency,
                        page,
                        pages,
                        turn,
                        (i) => showHistory(
                          CategoryRegistry.metaForCustom(custom[page * 8 + i]),
                        ),
                      ),
                    for (final category in shown) ...[
                      const Divider(height: 1),
                      row(category),
                    ],
                  ],
                  if (builtIns.isNotEmpty) ...[
                    const SizedBox(height: AppSpacing.sm),
                    _Group(
                      title: 'Built in',
                      children: [
                        for (final category in builtIns)
                          _BuiltInRow(
                            category: category,
                            activity: activity[category.id],
                            onTap: () => showHistory(category),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Future<void> _editNew() async {
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<CustomCategory>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _CategoryEditor(allCategories: _custom, initialKind: _kind),
    );
    if (result == null || !mounted) return;
    await StorageService().addCustomCategory(result);
    if (!mounted) return;
    setState(() {
      _kind = result.kind;
      _added = result.id;
      _usedOnly = false;
      _searching = false;
      _search.clear();
    });
    await _publish();
    await _load();
    if (!mounted) return;
    setState(() => _page = -1);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Added ${result.name}'),
        duration: AppSnackBar.duration,
      ),
    );
  }

  Future<void> _edit(CustomCategory existing) async {
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<CustomCategory>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          _CategoryEditor(existing: existing, allCategories: _custom),
    );
    if (result == null || !mounted) return;
    await StorageService().updateCustomCategory(
      currentName: existing.name,
      updated: result,
      kind: existing.kind,
    );
    await _publish();
    await _load();
  }

  Future<void> _confirmDelete(CustomCategory category) async {
    final plans = StorageService().plansUsing(category.id);
    if (plans.isNotEmpty) {
      final codes = plans.map((unit) => unit.code).join(', ');
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: Text('Keep ${category.name} in your plan?'),
          content: Text(
            'To delete this category, first open Money plan in $codes. Tap ${category.name} and choose Remove from plan.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete ${category.name}?'),
        // Says what actually happens. The records themselves are NOT deleted;
        // every transaction filed under the category is moved to Other of the
        // same type, and any budget set for the category is removed.
        content: const Text(
          'The category is removed. Transactions already filed under it keep '
          'their amounts and move to Other. Any budget for it is removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await StorageService().deleteCustomCategory(category.name);
    await _publish();
    await _load();
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Semantics(
      header: true,
      child: Text(title, style: theme.textTheme.titleMedium),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [heading],
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final child in children) ...[const Divider(height: 1), child],
      ],
    );
  }
}

class _CategoryActivity {
  int count = 0;
  final totals = <Currency, int>{};
}

enum _CategoryAction { limit, edit, delete }

class _CustomRow extends StatelessWidget {
  const _CustomRow({
    required this.category,
    required this.activity,
    required this.onTap,
    required this.onEdit,
    required this.onLimit,
    required this.onDelete,
  });

  final CustomCategory category;
  final _CategoryActivity? activity;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback? onLimit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return _CategoryRow(
      key: ValueKey('custom-category-${category.id}'),
      tileKey: ValueKey('category-tile-${category.id}'),
      icon: category.icon,
      color: category.resolvedColor,
      name: category.name,
      activity: activity,
      onTap: onTap,
      menu: PopupMenuButton<_CategoryAction>(
        key: ValueKey('delete-${category.id}'),
        tooltip: '${category.name} options',
        icon: const Icon(Icons.more_vert_rounded, size: 20),
        iconSize: 20,
        onSelected: (action) => switch (action) {
          _CategoryAction.limit => onLimit?.call(),
          _CategoryAction.edit => onEdit(),
          _CategoryAction.delete => onDelete(),
        },
        itemBuilder: (_) => [
          if (onLimit != null)
            const PopupMenuItem(
              value: _CategoryAction.limit,
              child: Text('Monthly limit'),
            ),
          const PopupMenuItem(value: _CategoryAction.edit, child: Text('Edit')),
          const PopupMenuItem(
            value: _CategoryAction.delete,
            child: Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class _BuiltInRow extends StatelessWidget {
  const _BuiltInRow({
    required this.category,
    required this.activity,
    required this.onTap,
  });

  final CategoryMeta category;
  final _CategoryActivity? activity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _CategoryRow(
      key: ValueKey('built-in-row-${category.id}'),
      tileKey: ValueKey('built-in-tile-${category.id}'),
      icon: category.icon,
      // The colour is resolved for the PAGE and the active palette; the raw
      // `category.color` hex was the last widget use that kept one palette's
      // tuning on every other theme.
      color: AppCategorySurfaces.on(
        category,
        theme.colorScheme,
        page: theme.scaffoldBackgroundColor,
      ),
      name: category.name,
      activity: activity,
      onTap: onTap,
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    super.key,
    required this.tileKey,
    required this.icon,
    required this.color,
    required this.name,
    required this.activity,
    required this.onTap,
    this.menu,
  });

  final Key tileKey;
  final IconData icon;
  final Color color;
  final String name;
  final _CategoryActivity? activity;
  final VoidCallback onTap;
  final Widget? menu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = activity?.count ?? 0;
    final amounts = activity?.totals.entries;
    final stackAmounts =
        MediaQuery.textScalerOf(context).scale(14) > 18 ||
        MediaQuery.sizeOf(context).width < 350;
    final totals = [
      if (amounts != null)
        for (final MapEntry(key: unit, value: sum) in amounts)
          Text(
            AppFormat.money(unit.fromMinorUnits(sum), symbol: unit.symbol),
            textAlign: stackAmounts ? TextAlign.start : TextAlign.end,
            style: AppType.meta(scheme).copyWith(
              color: scheme.onSurface,
              fontFeatures: AppType.tabularFigures,
            ),
          ),
    ];
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
                child: Row(
                  children: [
                    _CategoryTile(key: tileKey, icon: icon, color: color),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      flex: 5,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.rowTitle(scheme),
                          ),
                          Text(switch (count) {
                            0 => 'No entries',
                            1 => '1 entry',
                            _ => '$count entries',
                          }, style: AppType.meta(scheme)),
                          if (stackAmounts) ...totals,
                        ],
                      ),
                    ),
                    if (!stackAmounts && totals.isNotEmpty) ...[
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        flex: 4,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: totals,
                        ),
                      ),
                    ],
                    if (menu == null)
                      const SizedBox(
                        width: 48,
                        child: Icon(Icons.chevron_right_rounded, size: 20),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (menu != null) SizedBox(width: 48, child: menu),
      ],
    );
  }
}

/// The row's mark: the category glyph, tinted onto a 36dp well.
///
/// ONE tile for both groups. Size, tint and icon are stated once so they cannot
/// drift apart again. The tile is filled and borderless; the glyph carries the
/// colour at full strength.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({super.key, required this.icon, required this.color});

  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 36,
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 18, color: color),
      ),
    );
  }
}

/// The add/edit form, as a sheet.
/// Keep the type fixed when creating a category inside a transaction.
Future<CustomCategory?> editTransactionCategory(
  BuildContext context,
  CategoryKind kind,
) {
  return showModalBottomSheet<CustomCategory>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _CategoryEditor(
      initialKind: kind,
      lockKind: true,
      allCategories: CategoryRegistry.customCategories.toList(),
    ),
  );
}

class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({
    this.existing,
    this.allCategories = const [],
    this.lockKind = false,
    this.initialKind = CategoryKind.expense,
  });

  final CustomCategory? existing;
  final bool lockKind;
  final CategoryKind initialKind;

  /// Every category the user has, so a colour already in use is not offered
  /// again. Passed in rather than read from the registry: the registry is static
  /// and repopulated asynchronously, so a sheet opened the instant Settings
  /// loads would see an empty list and offer everything.
  final List<CustomCategory> allCategories;

  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  // Assigned in initState rather than in the field initialisers: a `late final`
  // field cannot read `widget` in its initialiser, and a `final` one cannot be
  // seeded from a constructor argument's default at all.
  late final TextEditingController _name;
  late CategoryKind _kind;
  late int? _colour;
  String? _iconKey;
  bool _manualIcon = false;
  bool _moreIcons = false;
  bool _moreColours = false;
  String _findIcon = '';

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _name = TextEditingController(text: existing?.name ?? '');
    _kind = existing?.kind ?? widget.initialKind;
    // A NEW category opens on a colour from its own family, rather than on the
    // generic warm taupe an income category must not wear. An existing category
    // keeps exactly the colour it was saved with, including one written before
    // the family rule existed, so opening and saving never recolours it.
    _colour = existing != null
        ? existing.colorValue
        : CategoryColours.defaultFor(
            kind: _kind,
            existing: widget.allCategories,
          );
    _iconKey = existing?.iconKey;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final trimmed = _name.text.trim();
    final choices = CategoryColours.availableFor(
      kind: _kind,
      existing: widget.allCategories,
      keepColour: widget.existing?.colorValue,
    );
    final fan = [
      ...choices.where((v) => v != _colour).take(3),
      _colour ?? 0xff9c8b7a,
    ];
    final recommended = _suggestIcon(trimmed);
    final quick = {
      ?_iconKey,
      ?recommended,
      'cafe',
      'repair',
      'garden',
      'redeem',
      'book',
      'fitness',
      'restaurant',
      'car',
      'music',
      'heart',
      'camera',
      'bike',
      'home',
      'pharmacy',
      'art',
      'movie',
      'pizza',
      'laptop',
      'shop',
      'tree',
      'train',
      'wallet',
      'receipt',
      'flight',
      'store',
    }.where(CategoryIcons.isKnown).take(24);
    final canSave = trimmed.isNotEmpty;

    final kindSelector = SegmentedButton<CategoryKind>(
      segments: const [
        ButtonSegment(
          value: CategoryKind.expense,
          label: Text('Expense'),
          icon: Icon(Icons.trending_down_rounded),
        ),
        ButtonSegment(
          value: CategoryKind.income,
          label: Text('Income'),
          icon: Icon(Icons.trending_up_rounded),
        ),
      ],
      selected: {_kind},
      onSelectionChanged: (s) {
        final next = s.first;
        setState(() {
          _kind = next;
          // Only a category that has not been saved yet follows the
          // kind. A new one cannot keep a warm colour on the income
          // side (the picker no longer offers it), so it moves to the
          // first colour of its new family. An existing record is never
          // recoloured by merely changing the Kind control.
          if (widget.existing == null &&
              (_colour == null || !CategoryColours.belongsTo(_colour!, next))) {
            _colour = CategoryColours.defaultFor(
              kind: next,
              existing: widget.allCategories,
            );
          }
        });
      },
    );
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md,
        right: AppSpacing.md,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.md,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.existing == null
                          ? 'New category'
                          : 'Edit category',
                      style: theme.textTheme.titleLarge,
                    ),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Fan([
                          for (final (i, v) in fan.indexed)
                            (
                              color: Color(v),
                              text: i == fan.length - 1
                                  ? (trimmed.isEmpty ? 'Name' : trimmed)
                                  : CategoryColours.nameOf(v),
                              share: 1 - i * .12,
                              icon: i == fan.length - 1
                                  ? CategoryIcons.resolve(_iconKey)
                                  : Icons.add_rounded,
                            ),
                        ], onTap: (i) => setState(() => _colour = fan[i])),
                        TextButton.icon(
                          key: const ValueKey('choose-colour'),
                          icon: const Icon(Icons.palette_outlined),
                          label: Text(
                            _colour == null
                                ? 'Default'
                                : CategoryColours.nameOf(_colour!),
                            key: const ValueKey('category-colour-name'),
                          ),
                          onPressed: () =>
                              setState(() => _moreColours = !_moreColours),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (isDaypass && !widget.lockKind) ...[
                      kindSelector,
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      key: const ValueKey('category-name-field'),
                      controller: _name,
                      autofocus: widget.existing == null,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Name',
                        hintText: 'Coffee',
                      ),
                      onChanged: (text) => setState(() {
                        if (!_manualIcon && widget.existing == null) {
                          _iconKey = _suggestIcon(text);
                        }
                      }),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    if (!isDaypass && !widget.lockKind) ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Kind',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          Text(
                            _kind == CategoryKind.expense
                                ? 'Outgoing'
                                : 'Incoming',
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      kindSelector,
                      const Divider(height: 24),
                    ],
                    if (_moreColours) ...[
                      Text('Colour', style: theme.textTheme.labelLarge),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: [
                          for (final value in CategoryColours.availableFor(
                            kind: _kind,
                            existing: widget.allCategories,
                            // The category being edited keeps its own colour available, or
                            // opening it and saving would quietly move it.
                            keepColour: widget.existing?.colorValue,
                          ))
                            _SwatchChoice(
                              value: value,
                              selected: _colour == value,
                              onTap: () => setState(
                                () => _colour = _colour == value ? null : value,
                              ),
                            ),
                          _SwatchChoice(
                            value: null,
                            selected: _colour == null,
                            onTap: () => setState(() => _colour = null),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xs),
                    ],
                    Wrap(
                      spacing: 12,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          recommended == null ||
                                  _manualIcon ||
                                  widget.existing != null
                              ? 'Icon'
                              : 'Suggested · ${recommended[0].toUpperCase()}${recommended.substring(1)}',
                          style: theme.textTheme.labelLarge,
                        ),
                        TextButton(
                          onPressed: () =>
                              setState(() => _moreIcons = !_moreIcons),
                          child: Text(
                            _moreIcons ? 'Fewer icons' : 'More icons',
                          ),
                        ),
                      ],
                    ),
                    if (!_moreIcons)
                      GridView.count(
                        shrinkWrap: true,
                        padding: EdgeInsets.zero,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisCount: 6,
                        mainAxisSpacing: 2,
                        crossAxisSpacing: 3,
                        children: [
                          for (final key in quick)
                            _IconChoice(
                              iconKey: key,
                              color: scheme.onSurface,
                              selected: _iconKey == key,
                              onTap: () => setState(() {
                                _manualIcon = true;
                                _iconKey = _iconKey == key ? null : key;
                              }),
                            ),
                        ],
                      )
                    else ...[
                      TextField(
                        decoration: const InputDecoration(
                          labelText: 'Search icons',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (v) =>
                            setState(() => _findIcon = v.trim().toLowerCase()),
                      ),
                      for (final group in CategoryIcons.groups.entries)
                        if (group.value.any(
                          (k) => ('${group.key} $k').toLowerCase().contains(
                            _findIcon,
                          ),
                        )) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: Text(
                              group.key,
                              key: ValueKey('category-icon-group-${group.key}'),
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 12,
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          GridView.count(
                            key: ValueKey('category-icon-grid-${group.key}'),
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            // SIX ACROSS, the same 44dp-plus target as the rest of the
                            // pickers: seven columns on a 360dp phone produced cramped 43dp
                            // tiles and a glyph that touched its neighbour's corner.
                            crossAxisCount: 6,
                            mainAxisSpacing: 6,
                            crossAxisSpacing: 6,
                            children: [
                              for (final key in group.value)
                                if (('${group.key} $key')
                                    .toLowerCase()
                                    .contains(_findIcon))
                                  _IconChoice(
                                    iconKey: key,
                                    color: scheme.onSurface,
                                    selected: _iconKey == key,
                                    onTap: () => setState(() {
                                      _manualIcon = true;
                                      _iconKey = _iconKey == key ? null : key;
                                    }),
                                  ),
                            ],
                          ),
                        ],
                      if (!CategoryIcons.groups.entries.any(
                        (g) => g.value.any(
                          (k) =>
                              ('${g.key} $k').toLowerCase().contains(_findIcon),
                        ),
                      ))
                        const Text('No matching icons'),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('category-save'),
                    onPressed: canSave
                        ? () => Navigator.of(context).pop(
                            CustomCategory(
                              name: trimmed,
                              kind: _kind,
                              colorValue: _colour,
                              iconKey: _iconKey,
                            ),
                          )
                        : null,
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SwatchChoice extends StatelessWidget {
  const _SwatchChoice({
    required this.value,
    required this.selected,
    required this.onTap,
  });

  /// The packed colour, or null for "leave it to the app's default".
  final int? value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // AT FULL STRENGTH WHEN SELECTED AND MUTED WHEN NOT. Every swatch used to be
    // drawn at 55% alpha, so the whole palette looked like the same dusty shade
    // and the one you had chosen was the only vivid thing on the screen. These
    // are the colours the legend will actually be, so they are shown as they are.
    final colour = value == null ? scheme.onSurfaceVariant : Color(value!);
    return Semantics(
      key: ValueKey(value == null ? 'swatch-default' : 'swatch-$value'),
      button: true,
      selected: selected,
      label: value == null ? 'Default colour' : CategoryColours.nameOf(value!),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.controlRadius,
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: value == null ? Colors.transparent : colour,
            borderRadius: AppRadii.controlRadius,
            // Unselected swatches are a FILLED COLOUR WITH NO OUTLINE. The old
            // grey ring made every choice look like an empty slot waiting to be
            // filled; the ring now belongs to the selection alone.
            border: selected
                ? Border.all(color: scheme.onSurface, width: 2.5)
                : null,
          ),
          // The default is a DIAGONALLY STRUCK box, not a blank one: an empty
          // swatch next to a grid of colours reads as a colour that failed to
          // load rather than as "no colour chosen".
          child: value == null
              ? Icon(
                  Icons.block_rounded,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                )
              : null,
        ),
      ),
    );
  }
}

/// One glyph in the icon grid.
class _IconChoice extends StatelessWidget {
  const _IconChoice({
    required this.iconKey,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String iconKey;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      key: ValueKey('category-icon-$iconKey'),
      button: true,
      selected: selected,
      label: iconKey.replaceAll('_', ' '),
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadii.controlRadius,
        child: Container(
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: AppRadii.controlRadius,
            border: Border.all(
              color: selected ? scheme.primary : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: Icon(CategoryIcons.resolve(iconKey), size: 20, color: color),
        ),
      ),
    );
  }
}
