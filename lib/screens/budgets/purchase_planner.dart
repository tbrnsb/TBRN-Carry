part of 'money_plan_screen.dart';

class DailySpendingRow extends StatelessWidget {
  const DailySpendingRow({
    required this.snapshot,
    required this.now,
    super.key,
  });
  final MoneySnapshot snapshot;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final f = SpendingForecast(
      snapshot,
      context.watch<ScheduleProvider?>()?.schedules ?? const [],
      now,
    );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    String money(int value) => planMoney(snapshot.plan.currency, value);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Material(
        color: Color.alphaBlend(
          scheme.primary.withValues(alpha: .075),
          scheme.surface,
        ),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => MoneyPlanScreen.open(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Safe to spend today',
                      style: theme.textTheme.titleSmall,
                    ),
                    Text(
                      money(f.perDay),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  f.flexible == 0
                      ? 'No unallocated money left after bills.'
                      : '${money(f.flexible)} after bills · ${f.days} ${f.days == 1 ? "day" : "days"} left',
                  style: AppType.meta(scheme),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DailySuggestion extends StatelessWidget {
  const DailySuggestion({
    super.key,
    required this.snapshot,
    required this.now,
    this.details = false,
  });
  final MoneySnapshot snapshot;
  final DateTime now;
  final bool details;
  @override
  Widget build(BuildContext context) {
    final f = SpendingForecast(
      snapshot,
      context.watch<ScheduleProvider?>()?.schedules ?? const [],
      now,
    );
    String money(int n) => planMoney(snapshot.plan.currency, n);
    if (!details) {
      return Text(
        '${money(f.perDay)} · ${f.days} ${f.days == 1 ? 'day' : 'days'} left',
      );
    }
    return Text(
      '${money(f.perDay)} today\n${money(f.flexible)} unallocated after bills, divided over ${f.days} ${f.days == 1 ? 'day' : 'days'} including today.',
    );
  }
}

class PurchasePlanner extends StatefulWidget {
  const PurchasePlanner({super.key});
  @override
  State<PurchasePlanner> createState() => _PurchasePlannerState();
}

class _PurchasePlannerState extends State<PurchasePlanner> {
  final name = TextEditingController(), price = TextEditingController();
  final scroll = ScrollController();
  PurchaseIdea? original;
  String? category;
  bool busy = false;
  late final Currency unit = context.read<TransactionProvider>().currency;
  @override
  void dispose() {
    name.dispose();
    price.dispose();
    scroll.dispose();
    super.dispose();
  }

  void load(PurchaseIdea? idea) {
    FocusScope.of(context).unfocus();
    setState(() {
      original = idea;
      name.text = idea?.name ?? '';
      price.text = idea == null ? '' : _amountText(idea.minor);
      category = idea?.categoryId;
    });
    scroll.jumpTo(0);
  }

  String money(int n) => planMoney(unit, n);
  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> act(MoneySnapshot s, String action) async {
    if (busy) return;
    final ledger = context.read<TransactionProvider>();
    if (ledger.currency != unit) {
      message('Currency changed. Reopen the planner.');
      return;
    }
    final amount = _parseAmount(price.text);
    if (action != 'delete' &&
        (amount == null || amount <= 0 || name.text.trim().isEmpty)) {
      message('Enter a purchase name and a positive price.');
      return;
    }
    final old = original;
    final idea = action == 'delete'
        ? old!
        : PurchaseIdea(
            old?.id ?? const Uuid().v4(),
            name.text.trim(),
            amount!,
            review: old?.review,
            categoryId: category,
          );
    if (old != null &&
        (s.plan.ideas[old.id]?.name != old.name ||
            s.plan.ideas[old.id]?.minor != old.minor ||
            s.plan.ideas[old.id]?.review != old.review ||
            s.plan.ideas[old.id]?.categoryId != old.categoryId ||
            ledger.hasReceipt(old))) {
      message('This idea changed. Open it again.');
      return;
    }
    setState(() => busy = true);
    FocusScope.of(context).unfocus();
    try {
      DateTime? day;
      if (action == 'postpone') {
        final tomorrow = shiftDay(DateTime.now(), 1);
        day = await pickCivilDate(
          context: context,
          helpText: 'Review this purchase on',
          firstDate: tomorrow,
          initialDate: idea.review != null && !idea.review!.isBefore(tomorrow)
              ? idea.review!
              : shiftDay(tomorrow, 6),
          lastDate: DateTime(tomorrow.year + 50),
        );
        if (day == null || !mounted) return;
      }
      if (action == 'delete' || action == 'goal') {
        final remove = action == 'delete';
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(remove ? 'Delete this idea?' : 'Make a savings goal?'),
            content: Text(
              remove
                  ? idea.name
                  : 'Replace ${idea.name} with a savings pot targeting ${money(idea.minor)}. You can set a deadline in Savings. No money moves now.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(remove ? 'Delete' : 'Create goal'),
              ),
            ],
          ),
        );
        if (ok != true || !mounted) return;
      }
      if (action == 'expense') {
        final fresh = SpendingForecast(
          ledger.money(unit: unit),
          context.read<ScheduleProvider?>()?.schedules ?? const [],
          DateTime.now(),
        );
        if (category != null && (fresh.funds[category] ?? 0) < idea.minor) {
          message(
            'That category no longer covers the price. Choose a source and review the amount again.',
          );
          return;
        }
        final meta = category == null
            ? null
            : CategoryRegistry.customById(category!);
        final expense = Expense(
          id: idea.receiptId,
          amount: unit.fromMinorUnits(idea.minor),
          amountInMinorUnits: idea.minor,
          currency: unit,
          category:
              ExpenseCategory.values
                  .where((e) => e.name == category)
                  .firstOrNull ??
              ExpenseCategory.other,
          customCategoryId: meta?.id,
          customCategoryName:
              meta?.name ??
              (category?.startsWith('suggested:') == true ||
                      category?.startsWith('custom:') == true
                  ? CategoryRegistry.metaById(category!)?.name
                  : null),
          description: idea.name,
        );
        final saved = await AddExpenseSheet.show(context, draft: expense);
        if (!mounted || saved == null) return;
        load(null);
        return;
      }
      await ledger.editPlan(s, (plan) {
        if (action == 'delete') {
          plan.ideas.remove(idea.id);
        } else {
          plan.ideas[idea.id] = day == null
              ? idea
              : PurchaseIdea(
                  idea.id,
                  idea.name,
                  idea.minor,
                  review: day,
                  categoryId: idea.categoryId,
                );
          if (action == 'goal') plan.makeGoal(idea.id);
        }
      }, planningOnly: action != 'goal');
      if (!mounted) return;
      load(null);
      message(switch (action) {
        'delete' => 'Idea deleted',
        'postpone' => 'Review date saved',
        'goal' => 'Goal created in Savings',
        _ => 'Idea saved',
      });
    } on StateError catch (e) {
      message(e.message);
    } catch (_) {
      message('Couldn’t update this idea. Check your saved purchases.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = context.watch<TransactionProvider>();
    final now = DateTime.now();
    final snapshot = ledger.money(at: now, unit: unit);
    final f = SpendingForecast(
      snapshot,
      context.watch<ScheduleProvider?>()?.schedules ?? const [],
      now,
    );
    final ideas =
        snapshot.plan.ideas.values
            .where((idea) => !ledger.hasReceipt(idea))
            .toList()
          ..sort(
            (a, b) =>
                (a.review ?? dayOnly(now)).compareTo(b.review ?? dayOnly(now)),
          );
    final amount = _parseAmount(price.text);
    final theme = Theme.of(context);
    final editing = original != null;
    VoidCallback? run(String action) =>
        busy ? null : () => act(snapshot, action);
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Review purchase' : 'Plan a purchase'),
      ),
      body: SafeArea(
        child: ListView(
          controller: scroll,
          padding: AppSpacing.screenPadding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: [
            Text(
              'Check the price against your bills. Save an idea or review an expense before you pay.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 18),
            TextField(
              controller: name,
              enabled: !busy,
              decoration: const InputDecoration(
                labelText: 'Purchase',
                hintText: 'Headphones',
              ),
              textInputAction: TextInputAction.next,
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: price,
              enabled: !busy,
              keyboardType: _numeric,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Price · ${unit.code}',
                prefixText: unit.symbol,
                hintText: '0.00',
                errorText:
                    price.text.isNotEmpty && (amount == null || amount <= 0)
                    ? 'Enter a positive price with up to two decimals'
                    : null,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 20),
            if (amount != null && amount > 0) ...[
              ..._assessment(f, amount),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: run('save'),
                child: Text(editing ? 'Save changes' : 'Save idea'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: run('expense'),
                child: const Text('Review expense'),
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: run('postpone'),
                    child: const Text('Postpone'),
                  ),
                  TextButton(
                    onPressed: run('goal'),
                    child: const Text('Make a savings goal'),
                  ),
                ],
              ),
            ] else ...[
              _Pair('Everyday money', money(snapshot.everyday)),
              _Pair('Upcoming bills', money(f.bills)),
            ],
            if (editing)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => load(null),
                    child: const Text('New idea'),
                  ),
                  TextButton(
                    onPressed: run('delete'),
                    child: const Text('Delete idea'),
                  ),
                ],
              ),
            const Divider(height: 32),
            Text('Saved ideas', style: theme.textTheme.titleMedium),
            if (ideas.isEmpty)
              const Text('Saved ideas won’t change your balance.'),
            for (final idea in ideas)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(idea.name),
                subtitle: Text(
                  [
                    money(idea.minor),
                    if (idea.categoryId case final id?
                        when snapshot.categories.containsKey(id))
                      planCategory(id),
                    if (idea.review != null)
                      idea.review!.isAfter(dayOnly(now))
                          ? 'Review on ${AppFormat.shortDate(idea.review!)}'
                          : 'Ready to review',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: busy ? null : () => load(idea),
              ),
            const SizedBox(height: 28),
          ],
        ),
      ),
    );
  }

  List<Widget> _assessment(SpendingForecast f, int n) {
    final s = f.money;
    final gap = f.needed(n);
    final style = Theme.of(context).textTheme;
    final sources = f.funds.entries.where((e) => e.value > 0).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final selected = sources
        .where((e) => e.key == category && e.value >= n)
        .firstOrNull;
    final remaining = selected == null ? f.flexible - n : selected.value - n;
    final label = selected == null ? 'Unallocated' : planCategory(selected.key);
    final inCategory = selected == null
        ? null
        : s.categories[selected.key]!.left - n;
    final limitedByCash = inCategory != null && inCategory > f.after(n);
    final reserved = inCategory == null ? 0 : inCategory - remaining;
    final scheme = Theme.of(context).colorScheme;
    final warning = gap > 0 || remaining < 0;
    void selectSource(String? id) {
      FocusScope.of(context).unfocus();
      setState(() => category = id);
    }

    return [
      Semantics(
        liveRegion: true,
        child: Text(
          gap > 0
              ? '${money(gap)} more needed'
              : remaining < 0
              ? '${money(-remaining)} over unallocated money'
              : limitedByCash && f.bills == 0
              ? '${money(remaining)} available'
              : reserved > 0
              ? '${money(remaining)} safe after bills'
              : '${money(remaining)} left · $label',
          style: style.titleLarge?.copyWith(
            color: warning ? scheme.error : scheme.primary,
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(
        gap > 0
            ? f.bills == 0
                  ? 'This costs more than you have available. Save the idea for later.'
                  : 'You would fall short on bills. Try a lower price or pick a later date.'
            : remaining < 0
            ? 'You have enough cash, but you’d use money set aside for other spending. Check your categories below.'
            : limitedByCash
            ? 'Your $label allocation exceeds your everyday balance. Check your allocations before buying.'
            : reserved > 0
            ? 'You’d have ${money(inCategory!)} left in $label.\nKeep ${money(reserved)} of that for bills.'
            : selected != null
            ? 'After bills, you’d have ${money(f.perDay)} per day outside your spending plan.'
            : 'You’d have ${money(remaining ~/ f.days)} per day for the rest of this budget period.',
        style: style.bodyMedium,
      ),
      const SizedBox(height: 12),
      _Pair('Everyday money', money(s.everyday)),
      _Pair('After purchase', money(f.after(n))),
      _Pair('Upcoming bills', money(f.bills)),
      const Divider(),
      _Pair('Left after bills', money(f.after(n) - f.bills)),
      if (f.commitments.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(
            'Bills through ${AppFormat.shortDate(shiftDay(s.window.end, -1))}',
          ),
          children: [
            for (final bill in f.commitments)
              _Pair(
                '${bill.schedule.name} · ${AppFormat.shortDate(bill.due)}',
                money(bill.minor),
              ),
          ],
        ),
      const Divider(height: 28),
      Text('Pay from', style: style.titleMedium),
      if (category != null && selected == null)
        Text(
          'The selected category no longer covers this price. Choose where to pay from.',
          style: style.bodyMedium?.copyWith(color: scheme.error),
        ),
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Unallocated after bills'),
        subtitle: Text(money(f.flexible)),
        trailing: Icon(
          category == null
              ? Icons.radio_button_checked
              : Icons.radio_button_off,
        ),
        onTap: busy ? null : () => selectSource(null),
      ),
      if (sources.isNotEmpty) ...[
        if (!sources.any((e) => e.value >= n))
          const Text('No single category covers this price after bills.'),
        for (final e in sources)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(planCategory(e.key)),
            subtitle: Text(
              '${money(e.value)} · ${e.value >= n ? 'Covers it' : 'Partial'}',
            ),
            selected: selected?.key == e.key,
            trailing: e.value < n
                ? null
                : Icon(
                    category == e.key
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
            onTap: busy || e.value < n
                ? null
                : () => selectSource(category == e.key ? null : e.key),
          ),
      ] else
        const Text('No category has money available after bills.'),
      if (s.shortfall > 0 && !limitedByCash)
        Text(
          s.everyday < 0
              ? 'Check your transactions. Your everyday balance is below zero.'
              : 'Your existing plan is ${money(s.shortfall)} short. Check your allocations before buying.',
        ),
    ];
  }
}
