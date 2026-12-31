part of 'money_plan_screen.dart';

int? _parseAmount(String text) {
  final raw = text.trim();
  if (!RegExp(r'^\d{1,14}(\.\d{1,2})?$').hasMatch(raw)) return null;
  final parts = raw.split('.');
  final n =
      int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return n <= maxMoneyMinorUnits ? n : null;
}

String _amountText(int n) =>
    n == 0 ? '' : '${n ~/ 100}.${(n % 100).toString().padLeft(2, '0')}';
const _numeric = TextInputType.numberWithOptions(decimal: true);

extension _PlanActions on _MoneyPlanScreenState {
  Future<String?> _menu(
    String title,
    Map<String, String> options, {
    String? detail,
    Widget? summary,
  }) async {
    if (!mounted) return null;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(ctx).textTheme.headlineSmall),
              if (detail != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(detail),
                ),
              ?summary,
              for (final e in options.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: switch (e.key) {
                    'fund' || 'add' => const Icon(Icons.add_circle_outline),
                    'release' ||
                    'group-out' ||
                    'out' => const Icon(Icons.undo_rounded),
                    'purchases' => const Icon(Icons.receipt_long_outlined),
                    'target' ||
                    'adjust' ||
                    'edit' ||
                    'rename' => const Icon(Icons.edit_outlined),
                    'move' => const Icon(Icons.swap_horiz_rounded),
                    'group' => const Icon(Icons.drive_file_move_outline),
                    'review' => const Icon(Icons.auto_stories_outlined),
                    'tree' => const Icon(Icons.account_tree_outlined),
                    'categories' => const Icon(Icons.category_outlined),
                    'warnings' => const Icon(Icons.notifications_outlined),
                    'remove' || 'delete' => Icon(
                      Icons.remove_circle_outline,
                      color: Theme.of(ctx).colorScheme.error,
                    ),
                    'up' => const Icon(Icons.arrow_upward),
                    'down' => const Icon(Icons.arrow_downward),
                    _ => null,
                  },
                  title: Text(e.value),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 18),
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _input(
    String title, {
    String initial = '',
    String? hint,
    int? limit,
    bool zero = false,
  }) async {
    if (!mounted) return null;
    var value = initial;
    final form = GlobalKey<FormState>();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (hint != null) Text(hint),
              if (limit != null) Text('Available · ${money(limit)}'),
              const SizedBox(height: 14),
              TextFormField(
                initialValue: initial,
                autofocus: true,
                keyboardType: limit == null ? TextInputType.text : _numeric,
                decoration: InputDecoration(
                  labelText: limit == null ? 'Name' : 'Amount',
                  hintText: limit == null ? null : '0.00',
                  errorMaxLines: 3,
                ),
                onChanged: (v) => value = v.trim(),
                validator: (v) {
                  if (limit == null) {
                    return value.isEmpty ? 'Enter a name' : null;
                  }
                  if (zero && value.isEmpty && initial.isEmpty) return null;
                  final parsed = _parseAmount(value);
                  if (parsed == null || (!zero && parsed == 0)) {
                    return 'Enter a valid amount';
                  }
                  if (parsed > limit) return 'Choose a smaller amount';
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(ctx, value);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Future<int?> _amount(
    String title,
    int limit, {
    int? initial,
    String? hint,
  }) async {
    if (limit <= 0 && initial == null) {
      message(
        'No unallocated money. Add income or move money out of a group first.',
      );
      return null;
    }
    final result = await _input(
      title,
      limit: math.max<int>(0, limit),
      initial: initial == null ? '' : _amountText(initial),
      zero: initial != null,
      hint: hint,
    );
    return result == null
        ? null
        : _parseAmount(result.isEmpty && initial == 0 ? '0' : result);
  }

  Future<void> _newGroup(MoneySnapshot s, {String? id}) async {
    final p = s.plan;
    if (id != null) {
      final name = await _input('Rename group', initial: p.groups[id]!);
      if (name == null) return;
      if (p.groups.entries.any(
        (e) => e.key != id && e.value.toLowerCase() == name.toLowerCase(),
      )) {
        message('That group already exists.');
        return;
      }
      await change(s, (draft) => draft.groups[id] = name);
      return;
    }

    const presets = {
      'Home': ['housing', 'utilities', 'food'],
      'Going out': ['travel', 'entertainment'],
      'Personal': ['health', 'shopping', 'gear'],
    };
    final form = GlobalKey<FormState>();
    var name = '', raw = '', preset = '';
    var ids = <String>[];
    Map<String, int>? custom;
    final accepted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final theme = Theme.of(ctx);
          final amount = _parseAmount(raw) ?? 0;
          final split = custom ?? splitGroupFunds(amount, ids);
          final cost = s.newGroupCost(amount, split);
          final remainder = cost.undivided;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 12,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.only(top: 20),
                      child: Form(
                        key: form,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Add group',
                              style: theme.textTheme.headlineSmall,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Choose a preset or start with an empty group.',
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final label in ['', ...presets.keys])
                                  ChoiceChip(
                                    label: Text(
                                      label.isEmpty ? 'Custom' : label,
                                    ),
                                    selected: preset == label,
                                    onSelected: (_) => refresh(() {
                                      if (label == preset) return;
                                      custom = null;
                                      preset = label;
                                      name = label;
                                      if (name.isNotEmpty) {
                                        var index = 2;
                                        while (p.groups.values.any(
                                          (e) =>
                                              e.toLowerCase() ==
                                              name.toLowerCase(),
                                        )) {
                                          name = '$label ${index++}';
                                        }
                                      }
                                      ids = (presets[label] ?? const <String>[])
                                          .where(
                                            (id) =>
                                                !p.membership.containsKey(id),
                                          )
                                          .toList();
                                    }),
                                  ),
                              ],
                            ),
                            if (p.presets.isNotEmpty)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  icon: const Icon(Icons.bookmarks_outlined),
                                  label: const Text('Use a saved plan'),
                                  onPressed: () => Navigator.pop(ctx, false),
                                ),
                              ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: ValueKey('group-name-$preset'),
                              initialValue: name,
                              textInputAction: TextInputAction.next,
                              textCapitalization: TextCapitalization.sentences,
                              decoration: const InputDecoration(
                                labelText: 'Group name',
                                hintText: 'Household',
                              ),
                              onChanged: (v) => name = v.trim(),
                              validator: (_) => name.isEmpty
                                  ? 'Enter a name'
                                  : p.groups.values.any(
                                      (e) =>
                                          e.toLowerCase() == name.toLowerCase(),
                                    )
                                  ? 'That group already exists'
                                  : null,
                            ),
                            const SizedBox(height: 14),
                            TextFormField(
                              key: const ValueKey('group-amount'),
                              keyboardType: _numeric,
                              decoration: InputDecoration(
                                labelText: 'Amount for this group',
                                hintText: '0.00',
                                helperText:
                                    'Available · ${money(math.max(0, s.free))}',
                                errorMaxLines: 3,
                              ),
                              onChanged: (v) => refresh(() => raw = v.trim()),
                              validator: (_) {
                                if (_parseAmount(raw) == null) {
                                  return 'Enter an amount or 0 to fund later';
                                }
                                if (cost.requiredCash > math.max(0, s.free)) {
                                  return 'Use less or add income first';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            if (split.isNotEmpty) ...[
                              if (remainder >= 0)
                                _Pair('Left to divide', money(remainder)),
                              if (remainder >= 0 &&
                                  (cost.alreadySpent > 0 ||
                                      cost.overspent > 0)) ...[
                                _Pair(
                                  'Already spent',
                                  money(cost.alreadySpent),
                                ),
                                _Pair(
                                  'From unallocated',
                                  money(cost.requiredCash),
                                ),
                                if (cost.overspent > 0)
                                  Text(
                                    '${money(cost.overspent)} over budget',
                                    style: TextStyle(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                              ],
                              if (custom == null) ...[
                                for (final e in split.entries)
                                  _Pair(planCategory(e.key), money(e.value)),
                                TextButton(
                                  onPressed: () =>
                                      refresh(() => custom = Map.of(split)),
                                  child: const Text('Change split'),
                                ),
                              ] else ...[
                                for (final e in split.entries)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 12),
                                    child: TextFormField(
                                      key: ValueKey('split-${e.key}'),
                                      initialValue: _amountText(e.value),
                                      keyboardType: _numeric,
                                      decoration: InputDecoration(
                                        labelText: planCategory(e.key),
                                        hintText: '0.00',
                                      ),
                                      onChanged: (v) => refresh(
                                        () => custom![e.key] =
                                            _parseAmount(v) ?? 0,
                                      ),
                                      validator: (v) =>
                                          (v ?? '').trim().isNotEmpty &&
                                              _parseAmount(v!) == null
                                          ? 'Check the amount'
                                          : null,
                                    ),
                                  ),
                                if (remainder < 0)
                                  Text(
                                    'Reduce the split by ${money(-remainder)}',
                                    style: TextStyle(
                                      color: theme.colorScheme.error,
                                    ),
                                  ),
                                TextButton(
                                  onPressed: () => refresh(() => custom = null),
                                  child: const Text('Split equally'),
                                ),
                              ],
                            ] else
                              const Text(
                                'Add categories after saving. Your money stays in this group until you divide it.',
                              ),
                            if (preset.isNotEmpty &&
                                ids.length < presets[preset]!.length)
                              const Text(
                                'Categories already in another group stay there.',
                              ),
                            const SizedBox(height: 8),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () {
                      if (form.currentState!.validate() && remainder >= 0) {
                        Navigator.pop(ctx, true);
                      }
                    },
                    child: const Text('Save group'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || accepted == null) return;
    if (!accepted) {
      final name = await _menu(
        'Choose a saved preset',
        {for (final key in p.presets.keys) key: key},
        detail: 'A saved plan updates the amounts in its original groups. Review the split before saving.',
      );
      if (name == null || !mounted) return;
      final started = s.month.applied || s.month.targets.isNotEmpty;
      await _preview(
        s,
        Map.of(p.presets[name]!),
        editing: started,
        adjusting: started,
      );
      return;
    }
    final group = const Uuid().v4();
    final amount = _parseAmount(raw)!;
    await change(s, (draft) {
      draft.groups[group] = name;
      draft.changeGroup(group, s.window.start, amount);
      for (final e in (custom ?? splitGroupFunds(amount, ids)).entries) {
        draft.fundCategory(e.key, group, s.window.start, e.value);
      }
    }, confirmation: '$name saved');
  }

  Future<void> _groupMoney(
    MoneySnapshot s,
    String group, {
    bool release = false,
  }) async {
    final n = await _amount(
      release
          ? 'Return to unallocated'
          : 'Add money to ${s.plan.groups[group]}',
      release ? (s.groupFunds[group] ?? 0) : s.free,
      hint: release
          ? 'This releases only the amount you haven’t divided yet.'
          : 'Move money from unallocated funds. Your total stays the same.',
    );
    if (n == null) return;
    await change(
      s,
      (draft) => draft.changeGroup(group, s.window.start, release ? -n : n),
      confirmation:
          '${money(n)} moved to ${release ? 'unallocated' : s.plan.groups[group]}',
      undo: (draft) =>
          draft.changeGroup(group, s.window.start, release ? n : -n),
    );
  }

  Future<void> _groupMenu(MoneySnapshot s, String id) async {
    final p = s.plan;
    final visible = p.groups.keys.where((key) => key != _standalone).toList();
    final i = visible.indexOf(id);
    final result = await _menu(p.groups[id]!, {
      'fund': 'Add money',
      if ((s.groupFunds[id] ?? 0) > 0) 'release': 'Return to unallocated',
      'add': 'Add category',
      if (p.membership.containsValue(id)) 'edit': 'Edit group amounts',
      'rename': 'Rename group',
      if (i > 0) 'up': 'Move group up',
      if (i < visible.length - 1) 'down': 'Move group down',
      if (!p.membership.containsValue(id) && (s.groupFunds[id] ?? 0) == 0)
        'delete': 'Remove empty group',
    });
    if (result == null || !mounted) return;
    switch (result) {
      case 'fund':
        await _groupMoney(s, id);
      case 'release':
        await _groupMoney(s, id, release: true);
      case 'add':
        await _chooseCategory(s, id);
      case 'edit':
        await _preview(
          s,
          {
            for (final e in p.membership.entries)
              if (e.value == id) e.key: s.categories[e.key]!.target,
          },
          editing: true,
          group: id,
        );
      case 'rename':
        await _newGroup(s, id: id);
      case 'delete':
        await change(s, (p) => p.removeEmptyGroup(id, s.window.start));
      default:
        await change(
          s,
          (p) => p.reorderGroup(
            id,
            p.groups.keys.toList().indexOf(
              visible[i + (result == 'up' ? -1 : 1)],
            ),
          ),
        );
    }
  }

  Future<void> _combine(MoneySnapshot s) async {
    final chosen = <String>{};
    final all = s.plan.membership.keys.where(
      (id) => s.plan.membership[id] == _standalone,
    );
    final target = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => SafeArea(
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Group categories',
                  style: Theme.of(ctx).textTheme.titleLarge,
                ),
                const Text('Keep the amounts and purchase history together.'),
                for (final id in all)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(planCategory(id)),
                    subtitle: Text('${money(s.categories[id]!.left)} left'),
                    value: chosen.contains(id),
                    onChanged: (v) => refresh(() {
                      if (v == true) {
                        chosen.add(id);
                      } else {
                        chosen.remove(id);
                      }
                    }),
                  ),
                const Divider(),
                for (final entry in s.plan.groups.entries)
                  if (entry.key != _standalone)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(entry.value),
                      enabled: chosen.isNotEmpty,
                      onTap: () => Navigator.pop(ctx, entry.key),
                    ),
                FilledButton.icon(
                  icon: const Icon(Icons.create_new_folder_outlined),
                  label: const Text('New group'),
                  onPressed: chosen.isEmpty
                      ? null
                      : () => Navigator.pop(ctx, ''),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (target == null || !mounted || chosen.isEmpty) return;
    final name = target.isEmpty
        ? await _input('Name this group')
        : s.plan.groups[target];
    if (!mounted || name == null) return;
    if (target.isEmpty &&
        s.plan.groups.values.any(
          (e) => e.toLowerCase() == name.toLowerCase(),
        )) {
      message('That group already exists. Choose it from the list.');
      return;
    }
    final key = target.isEmpty ? const Uuid().v4() : target;
    await change(s, (p) {
      p.groups[key] = name;
      for (final id in chosen) {
        p.reorder(id, key, p.membership.length);
      }
    }, confirmation: 'Moved to $name');
  }

  Future<void> _chooseCategory(MoneySnapshot s, String group) async {
    final ledger = context.read<TransactionProvider>();
    final categories = [
      for (final m in CategoryRegistry.expenseCategories())
        if (m.id != CategoryRegistry.otherId &&
            !s.plan.membership.containsKey(m.id))
          m,
      for (final c in CategoryRegistry.customCategories)
        if (c.kind == CategoryKind.expense &&
            !s.plan.membership.containsKey(c.id))
          CategoryRegistry.metaForCustom(c),
      for (final m in CategoryRegistry.suggestedExpenseTypes())
        if (CategoryRegistry.customByName(m.name) == null) m,
    ];
    final picked = await showCategoryMoreSheet(
      context,
      categories: categories,
      showShortcuts: true,
      createKind: CategoryKind.expense,
    );
    if (!mounted || picked == null) return;
    final meta = picked.id.startsWith('suggested:')
        ? await ledger.createTransactionCategory(
            CustomCategory(name: picked.name, kind: CategoryKind.expense),
          )
        : picked;
    if (!mounted) return;
    if (meta == null) {
      message('Couldn’t save this category. Try again.');
      return;
    }
    final key = meta.id;
    if (s.plan.membership.containsKey(key)) {
      message('That category already has a group.');
      return;
    }
    final previous = s.unplannedSpent(key);
    final reserved = s.groupFunds[group] ?? 0;
    final standalone = group == _standalone;
    final n = await _amount(
      'Plan for ${meta.name}',
      s.maxCategoryTopUp(key, group),
      initial: 0,
      hint: [
        if (!standalone)
          '${s.plan.groups[group]} · ${money(reserved)} left to divide',
        if (!standalone && reserved > 0)
          'Use the group balance first, then unallocated money.',
        if (previous > 0)
          'You spent ${money(previous)} this month. Include it in your target.',
        'Enter a monthly target or leave it blank to track spending.',
      ].join('\n'),
    );
    if (n == null || !mounted) return;
    await change(
      s,
      (p) {
        if (standalone) p.groups.putIfAbsent(_standalone, () => 'Ungrouped');
        p.fundCategory(key, group, s.window.start, n);
      },
      confirmation: standalone
          ? '${meta.name} added to your plan'
          : '${meta.name} added to ${s.plan.groups[group]}',
    );
  }

  Future<void> _categoryMenu(MoneySnapshot s, String id) async {
    final p = s.plan;
    final c = s.categories[id]!;
    final group = p.membership[id]!;
    final siblings = p.membership.keys
        .where((k) => p.membership[k] == group)
        .toList();
    final index = siblings.indexOf(id);
    final r = await _menu(
      planCategory(id),
      {
        'purchases': 'View purchases',
        if (c.left < 0) 'cover': 'Cover ${money(-c.left)} already spent',
        'fund': 'Add money',
        'target': 'Edit allocation',
        'move': 'Move money',
        'group': 'Move to group',
        if (index > 0) 'up': 'Move up',
        if (index < siblings.length - 1) 'down': 'Move down',
        'remove': 'Remove from plan',
      },
      summary: Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Pair(
              group == _standalone ? 'This category' : p.groups[group]!,
              c.left < 0 ? '${money(-c.left)} short' : '${money(c.left)} left',
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: c.available <= 0
                  ? (c.spent > 0 ? 1 : 0)
                  : (c.spent / c.available).clamp(0, 1),
            ),
            const SizedBox(height: 8),
            _Pair('Spent this month', money(c.spent)),
            _Pair('Allocated', money(c.target)),
            if (c.carried != 0) _Pair('From last month', money(c.carried)),
            if (c.moved != 0) _Pair('Transfers', money(c.moved)),
            if (s.month.original[id] != null &&
                s.month.original[id] != c.target)
              _Pair('Original target', money(s.month.original[id]!)),
            const Divider(),
          ],
        ),
      ),
    );
    if (!mounted || r == null) return;
    switch (r) {
      case 'cover':
        await change(
          s,
          (p) => p.fundCategory(id, group, s.window.start, -c.left),
          confirmation: 'Budget updated. No new purchase recorded.',
        );
      case 'fund':
        final reserved = s.groupFunds[group] ?? 0;
        final extra = await _amount(
          'Add money to ${planCategory(id)}',
          s.maxCategoryTopUp(id, group),
          hint: group == _standalone
              ? 'Use unallocated money for this category.'
              : '${p.groups[group]} · ${money(reserved)} left to divide. Use this first, then unallocated money.',
        );
        if (extra != null) {
          await change(
            s,
            (draft) => draft.fundCategory(id, group, s.window.start, extra),
          );
        }
      case 'target':
        final n = await _amount(
          'Monthly allocation',
          c.target + s.maxCategoryTopUp(id, group),
          initial: c.target,
          hint: group == _standalone
              ? 'Reducing the amount returns money to unallocated funds.'
              : '${p.groups[group]} · ${money(s.groupFunds[group] ?? 0)} left to divide\nUnallocated · ${money(s.free)}\nReducing the allocation returns money to unallocated funds.',
        );
        if (n != null) {
          await change(
            s,
            (draft) => draft.setAllocation(id, s.window.start, n),
          );
        }
      case 'move':
        await _move(s, id);
      case 'group':
        final next = await _menu('Move to group', {
          if (group != _standalone) _standalone: 'No group',
          for (final e in p.groups.entries)
            if (e.key != group && e.key != _standalone) e.key: e.value,
          '': 'New group',
        });
        if (next == null || !mounted) return;
        final name = next.isEmpty ? await _input('Name this group') : null;
        if (!mounted || (next.isEmpty && name == null)) return;
        if (name != null &&
            p.groups.values.any((e) => e.toLowerCase() == name.toLowerCase())) {
          message('That group already exists.');
          return;
        }
        await change(s, (draft) {
          final key = next.isEmpty ? const Uuid().v4() : next;
          draft.groups.putIfAbsent(key, () => name ?? 'Ungrouped');
          draft.reorder(id, key, draft.membership.length);
        });
      case 'up':
      case 'down':
        await change(
          s,
          (p) => p.reorder(id, group, index + (r == 'up' ? -1 : 1)),
        );
      case 'remove':
        final confirm = await _menu(
          'Remove ${planCategory(id)}?',
          {'yes': 'Remove from plan', 'no': 'Cancel'},
          detail:
              'This releases the balance and removes this category from active allocations and presets in ${s.plan.currency.code}. Purchases stay in the ledger.',
        );
        if (confirm == 'yes') {
          await change(
            s,
            (draft) => draft.removeCategory(id, effectiveMonth: s.window.start),
          );
        }
      case 'purchases':
        await _openPurchases(s, id);
    }
  }

  Future<void> _openPurchases(MoneySnapshot s, String id) async {
    final rows = s.purchases.where((e) => e.categoryMeta.id == id).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final selected = await _menu(
      planCategory(id),
      {
        for (final e in rows)
          e.id:
              '${e.description.trim().isEmpty ? planCategory(id) : e.description} · ${money(e.amountInMinorUnits)}\n${AppFormat.shortDate(e.date)}',
      },
      detail: rows.isEmpty
          ? 'No purchases this month.'
          : 'Open a purchase for its place and journey.',
    );
    if (selected != null && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ExpenseDetailScreen(
            expense: rows.firstWhere((e) => e.id == selected),
          ),
        ),
      );
    }
  }

  Future<void> _move(MoneySnapshot s, String id) async {
    final from = s.categories[id]!;
    final group = s.plan.membership[id]!;
    final groupName = s.plan.groups[group]!;
    final reserve = s.groupFunds[group] ?? 0;
    final options = {
      if (reserve > 0)
        'group-in': 'From group · $groupName · ${money(reserve)}',
      if (group != _standalone && from.left > 0)
        'group-out': 'Return to group · $groupName',
      if (s.free > 0) 'in': 'From unallocated · ${money(s.free)}',
      if (from.left > 0) 'out': 'Return to unallocated · ${money(from.left)}',
      for (final e in s.categories.entries)
        if (e.key != id && e.value.left > 0)
          'from:${e.key}':
              'From ${planCategory(e.key)} · ${money(e.value.left)}',
      if (from.left > 0)
        for (final other in s.categories.keys)
          if (other != id) 'to:$other': 'To ${planCategory(other)}',
    };
    if (options.isEmpty) {
      message(
        'No money available to move. Add income or release money from Savings.',
      );
      return;
    }
    final result = await _menu(
      'Move money',
      options,
      detail:
          '${planCategory(id)} · ${from.left < 0 ? "${money(-from.left)} short" : "${money(from.left)} left"}',
    );
    if (result == null || !mounted) return;
    if (result == 'group-in' || result == 'group-out') {
      final intoCategory = result == 'group-in';
      final n = await _amount(
        intoCategory
            ? 'From $groupName to ${planCategory(id)}'
            : 'Return to $groupName',
        intoCategory ? reserve : from.left,
        hint: 'Move an existing balance. The monthly target stays the same.',
      );
      if (n == null) return;
      await change(
        s,
        (p) {
          final transfer = intoCategory ? n : -n;
          p.changeGroup(group, s.window.start, -transfer);
          p.month(s.window.start).move(id, transfer);
        },
        undo: (p) {
          final transfer = intoCategory ? n : -n;
          p.changeGroup(group, s.window.start, transfer);
          p.month(s.window.start).move(id, -transfer);
        },
        confirmation:
            'Moved ${money(n)} to ${intoCategory ? planCategory(id) : groupName}',
      );
      return;
    }
    final source = result == 'in'
        ? null
        : result.startsWith('from:')
        ? result.substring(5)
        : id;
    final dest = result == 'out'
        ? null
        : result.startsWith('to:')
        ? result.substring(3)
        : id;
    final n = await _amount(
      'Move money',
      source == null ? s.free : s.categories[source]!.left,
    );
    if (n == null) return;
    await change(
      s,
      (p) {
        final m = p.month(s.window.start);
        if (source != null) m.move(source, -n);
        if (dest != null) m.move(dest, n);
      },
      confirmation:
          'Moved ${money(n)} to ${dest == null ? 'unallocated' : planCategory(dest)}',
      undo: (p) {
        final m = p.month(s.window.start);
        if (source != null) m.move(source, n);
        if (dest != null) m.move(dest, -n);
      },
    );
  }

  Future<void> _savePreset(MoneySnapshot s) async {
    final name = await _input(
      'Save preset',
      hint: 'Remember this month’s category amounts for another payday. Your balances and purchases stay where they are.',
    );
    if (name == null) return;
    if (s.plan.presets.containsKey(name)) {
      message('A preset already has this name.');
      return;
    }
    await change(
      s,
      (p) => p.presets[name] = Map.of(s.month.targets),
      confirmation: 'Preset saved. Reuse it in Payday options.',
    );
  }

  Future<void> _payday(MoneySnapshot s) async {
    final already = s.month.applied || s.month.targets.isNotEmpty;
    final hint = s.everyday < 0 && !s.active
        ? _MoneyPlanScreenState._checkBalance
        : already
        ? 'Adjust the amounts already assigned this month or save them as a preset.'
        : s.plan.hasNamedGroups
        ? 'Unused money carries forward. Use the money in each group first, then unallocated money.'
        : 'Start with a category or divide a group amount between categories. Unused money carries forward.';
    final r = await _menu('Plan this money', {
      if (!already && s.lastTargets.isNotEmpty) ...{
        'last': "Use last month’s plan",
        'edit': "Edit last month’s plan",
      },
      if (s.plan.presets.isNotEmpty) 'preset': 'Choose a saved preset',
      if (s.plan.membership.isEmpty) ...{
        'add': 'Add a category',
        'group': 'Create a spending group',
      },
      if (s.plan.membership.isNotEmpty || s.plan.hasNamedGroups)
        'fresh': already ? 'Adjust this month’s plan' : 'Set category amounts',
      if (s.month.targets.isNotEmpty) 'save': 'Save preset',
    }, detail: '${_availableLabel(s.free, s.everyday)}\n$hint');
    if (r == null || !mounted) return;
    if (r == 'add') return _chooseCategory(s, _standalone);
    if (r == 'group') return _newGroup(s);
    if (r == 'fresh') {
      if (s.plan.membership.isNotEmpty) {
        await _adjust(s);
      } else {
        final groups = Map.of(s.plan.groups)..remove(_standalone);
        final group = groups.length == 1
            ? groups.keys.single
            : await _menu('Choose a group', groups);
        if (group != null && mounted) await _chooseCategory(s, group);
      }
      return;
    }
    if (r == 'save') {
      await _savePreset(s);
      return;
    }
    Map<String, int> split = Map.of(s.lastTargets);
    if (r == 'preset') {
      final name = await _menu('Choose a saved preset', {
        for (final k in s.plan.presets.keys) k: k,
      });
      if (name == null || !mounted) return;
      split = Map.of(s.plan.presets[name]!);
    }
    if (!mounted) return;
    await _preview(
      s,
      split,
      editing: r == 'edit' || already,
      adjusting: already,
    );
  }

  Future<void> _adjust(MoneySnapshot s) => _preview(
    s,
    {
      for (final id in s.plan.membership.keys)
        if (s.categories.containsKey(id)) id: s.categories[id]!.target,
    },
    editing: true,
    adjusting: true,
  );

  Future<void> _preview(
    MoneySnapshot s,
    Map<String, int> split, {
    required bool editing,
    bool adjusting = false,
    String? group,
  }) async {
    final form = GlobalKey<FormState>();
    if (split.keys.any((id) => !s.categories.containsKey(id))) {
      message(
        'A category in this plan isn’t available this month. Check your spending groups.',
      );
      return;
    }
    final original = Map<String, int>.of(split);
    final topUps = s.topUpTargets(original);
    final canTopUp =
        !adjusting &&
        group == null &&
        original.keys.any((id) => topUps[id] != original[id]);
    var topUp = false;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) {
          final blocked = s.blockedReduction(split);
          final cost = s.allocationCost(split);
          final rest = s.free - cost.unallocated;
          return AlertDialog(
            scrollable: true,
            title: Text(
              adjusting
                  ? 'Edit this month’s plan'
                  : group == null
                  ? 'Preview plan'
                  : s.plan.groups[group]!,
            ),
            content: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canTopUp && !editing)
                    CheckboxListTile(
                      key: const ValueKey('top-up-carried'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: topUp,
                      title: const Text('Top up to targets'),
                      subtitle: const Text(
                        'Subtract what carried over before adding money.',
                      ),
                      onChanged: (checked) => refresh(() {
                        topUp = checked ?? false;
                        split = Map.of(topUp ? topUps : original);
                      }),
                    ),
                  if (blocked != null)
                    Text(
                      'Keep enough in ${planCategory(blocked)} to cover earlier spending.',
                      style: TextStyle(color: Theme.of(ctx).colorScheme.error),
                    ),
                  if (editing)
                    const Text(
                      'Set this month’s amounts. Unused money carries over. Enter 0 to stop adding money this month.',
                    ),
                  if (topUp) const Text('Amounts to add after carryover'),
                  if (group != null)
                    Text(
                      'Group allocation · ${money(split.values.fold<int>(0, (a, b) => a + b))}',
                    ),
                  for (final id in split.keys)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: editing
                          ? TextFormField(
                              key: ValueKey(id),
                              keyboardType: _numeric,
                              initialValue: _amountText(split[id]!),
                              decoration: InputDecoration(
                                labelText: planCategory(id),
                                hintText: '0.00',
                              ),
                              validator: (v) =>
                                  (v ?? '').trim().isEmpty &&
                                      (s.categories[id]?.target ?? 0) == 0
                                  ? null
                                  : _parseAmount(v ?? '') == null
                                  ? 'Check the amount'
                                  : null,
                              onChanged: (v) => refresh(
                                () => split[id] = _parseAmount(v) ?? 0,
                              ),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _Pair(planCategory(id), money(split[id]!)),
                                if (s.categories[id]!.carried > 0)
                                  Text(
                                    'Carried over · ${money(s.categories[id]!.carried)}',
                                    style: Theme.of(ctx).textTheme.bodySmall,
                                  ),
                              ],
                            ),
                    ),
                  if (!editing)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        onPressed: () => refresh(() => editing = true),
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit amounts'),
                      ),
                    ),
                  const Divider(height: 20),
                  if (cost.groups > 0) _Pair('From groups', money(cost.groups)),
                  if (cost.unallocated != 0)
                    _Pair(
                      cost.unallocated > 0
                          ? 'From unallocated'
                          : 'Back to unallocated',
                      money(cost.unallocated.abs()),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    rest < 0
                        ? 'Short by ${money(-rest)}'
                        : 'Left over · ${money(rest)}',
                    style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      color: rest < 0 ? Theme.of(ctx).colorScheme.error : null,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: blocked != null || rest < math.min(s.free, 0)
                    ? null
                    : () {
                        if (form.currentState!.validate()) {
                          Navigator.pop(ctx, true);
                        }
                      },
                child: Text(
                  group == null && !adjusting ? 'Apply plan' : 'Save',
                ),
              ),
            ],
          );
        },
      ),
    );
    if (accepted == true) {
      await change(s, (p) {
        if (group == null && !adjusting) {
          p.apply(s.window.start, split);
          return;
        }
        for (final e in split.entries) {
          if (e.value != s.categories[e.key]!.target) {
            p.setAllocation(e.key, s.window.start, e.value);
          }
        }
      }, confirmation: 'Plan saved');
    }
  }

  Future<void> _potMenu(MoneySnapshot s, String id, SavingPot pot) async {
    final n = s.pots[id]!;
    final action = await _menu(pot.name, {
      'add': 'Add money',
      if (n > 0) 'release': 'Release to everyday money',
      'edit': 'Edit pot',
    }, detail: 'Protected · ${money(n)}\nUnallocated · ${money(s.free)}');
    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _editPot(s, id: id);
      return;
    }
    await _adjustPot(s, id, pot, add: action == 'add');
  }

  Future<void> _adjustPot(
    MoneySnapshot s,
    String id,
    SavingPot pot, {
    required bool add,
  }) async {
    final amount = await _amount(
      add ? 'Add money to ${pot.name}' : 'Release from ${pot.name}',
      add
          ? math.max(0, s.free) + math.max(0, -(s.pots[id] ?? 0))
          : s.pots[id] ?? 0,
    );
    if (amount == null) return;
    final day = DateTime.now();
    await change(
      s,
      (p) => p.adjustSavings(id, add ? amount : -amount, day),
      undo: (p) => p.adjustSavings(id, add ? -amount : amount, day),
      confirmation: add
          ? '${money(amount)} saved in ${pot.name}'
          : '${money(amount)} returned to everyday money',
    );
  }

  Future<void> _editPot(MoneySnapshot s, {String? id}) async {
    final old = s.plan.pots[id];
    var name = old?.name ?? '';
    var raw = old?.target == null ? '' : _amountText(old!.target!);
    var date = old?.deadline;
    final form = GlobalKey<FormState>();
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          title: Text(id == null ? 'Add savings pot' : 'Edit savings pot'),
          scrollable: true,
          content: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  initialValue: name,
                  decoration: const InputDecoration(labelText: 'Pot name'),
                  onChanged: (v) => name = v.trim(),
                  validator: (_) => name.isEmpty
                      ? 'Enter a name'
                      : s.plan.pots.entries.any(
                          (e) =>
                              e.key != id &&
                              e.value.name.toLowerCase() == name.toLowerCase(),
                        )
                      ? 'Name already used'
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  initialValue: raw,
                  keyboardType: _numeric,
                  decoration: const InputDecoration(
                    labelText: 'Target (optional)',
                    hintText: '0.00',
                  ),
                  onChanged: (v) => raw = v.trim(),
                  validator: (_) =>
                      raw.isNotEmpty && (_parseAmount(raw) ?? 0) < 1
                      ? 'Check your target'
                      : null,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    date == null ? 'Set deadline' : AppFormat.shortDate(date!),
                  ),
                  onTap: () async {
                    final now = DateTime.now();
                    final d = await pickCivilDate(
                      context: ctx,
                      firstDate: now,
                      initialDate: date == null || date!.isBefore(now)
                          ? now
                          : date!,
                      lastDate: DateTime(now.year + 50),
                    );
                    if (d != null && ctx.mounted) refresh(() => date = d);
                  },
                  trailing: date == null
                      ? null
                      : IconButton(
                          tooltip: 'Clear deadline',
                          onPressed: () => refresh(() => date = null),
                          icon: const Icon(Icons.close),
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (form.currentState!.validate()) Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (accepted == true) {
      await change(
        s,
        (p) => p.pots[id ?? const Uuid().v4()] = SavingPot(
          name,
          base: old?.base ?? 0,
          target: _parseAmount(raw),
          deadline: date,
        ),
      );
    }
  }

  Future<void> _releaseReserve(MoneySnapshot s) async {
    final amount = await _amount(
      'Release reserve',
      s.pots[investmentPot] ?? 0,
      hint: 'Return this amount to everyday money. Your original income stays in the ledger.',
    );
    if (amount == null) return;
    await change(
      s,
      (p) => p.pots[investmentPot] = p.pots[investmentPot]!.adjust(-amount),
      confirmation: 'Reserve released',
    );
  }

  Future<void> _withdraw(MoneySnapshot s) async {
    final amount = await _amount(
      'Withdraw principal',
      s.principal,
      hint: 'Only record money you have already received back.',
    );
    if (amount == null || !mounted) return;
    final method = await _menu('How did it arrive?', {
      for (final m in PaymentMethod.values) m.name: m.label,
    });
    if (method == null || !mounted) return;
    await change(
      s,
      (p) => p.invest(
        -amount,
        DateTime.now(),
        PaymentMethod.values.byName(method),
        '',
      ),
      confirmation: 'Withdrawal recorded',
    );
  }

  Future<void> _warnings(MoneySnapshot s) async {
    var near = s.plan.warnNear,
        empty = s.plan.warnEmpty,
        savings = s.plan.warnSavings;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, refresh) => AlertDialog(
          scrollable: true,
          title: const Text('Plan warnings'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Once per category and budget month, including everyday money.',
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('80% spent'),
                value: near,
                onChanged: (v) => refresh(() => near = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Budget exhausted'),
                value: empty,
                onChanged: (v) => refresh(() => empty = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('First use of savings'),
                value: savings,
                onChanged: (v) => refresh(() => savings = v),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (result == true) {
      await change(s, (p) {
        p.warnNear = near;
        p.warnEmpty = empty;
        p.warnSavings = savings;
      });
    }
  }
}
