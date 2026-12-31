import '../../services/app_haptics.dart';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../../models/index.dart';
import '../../models/money_plan.dart';
import '../../models/payment_purpose.dart';
import '../../providers/transaction_provider.dart';
import '../../theme/app_theme.dart';
import '../../utils/civil_calendar.dart';
import '../../utils/format.dart';
import '../../widgets/civil_picker.dart';
import '../../widgets/slide_segmented.dart';
import '../reviews/reviews_screen.dart';
import '../settings/category_management_screen.dart';
import '../transactions/expense_detail_screen.dart';
import '../transactions/category_more_sheet.dart';
import '../transactions/income_detail_screen.dart';

import '../../providers/schedule_provider.dart';
import '../../models/purchase_planning.dart';
import '../transactions/add_expense_sheet.dart';

part 'plan_actions.dart';
part 'purchase_planner.dart';

String planMoney(Currency unit, int minor) =>
    AppFormat.money(unit.fromMinorUnits(minor), symbol: unit.symbol);
String planCategory(String id) => CategoryRegistry.metaById(id)?.name ?? id;

class MoneyPlanScreen extends StatefulWidget {
  const MoneyPlanScreen({super.key, this.payday = false, this.tab = 0});
  final bool payday;
  final int tab;
  static Future<void> open(
    BuildContext context, {
    bool payday = false,
    int tab = 0,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => MoneyPlanScreen(payday: payday, tab: tab),
    ),
  );
  @override
  State<MoneyPlanScreen> createState() => _MoneyPlanScreenState();
}

const _standalone = MoneyPlan.standaloneGroup;

class _MoneyPlanScreenState extends State<MoneyPlanScreen> {
  bool slidingForward = true;

  late int tab = widget.tab == 0 ? 0 : 1;
  bool tree = false;
  final collapsed = <String>{};
  final scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    if (widget.payday) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _payday(context.read<TransactionProvider>().money());
      });
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  String money(int n) =>
      planMoney(context.read<TransactionProvider>().currency, n);
  String _availableLabel(int free, int everyday) {
    if (free >= 0) return 'Unallocated · ${money(free)}';
    final label = everyday < 0 ? 'Shortfall' : 'Overallocated';
    return '$label · ${money(-free)}';
  }

  static const _checkBalance =
      'Check Transactions for missing income or duplicate expenses before you plan more spending.';

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }
  }

  bool saving = false;
  Future<void> change(
    MoneySnapshot s,
    void Function(MoneyPlan) edit, {
    String? confirmation,
    bool planningOnly = false,
    void Function(MoneyPlan)? undo,
  }) async {
    if (!mounted || saving) return;
    setState(() => saving = true);
    try {
      final ledger = context.read<TransactionProvider>();
      await ledger.editPlan(s, edit, planningOnly: planningOnly);
      AppHaptics.success();
      if (confirmation != null && mounted) {
        if (undo == null) {
          message(confirmation);
        } else {
          final updated = ledger.money();
          ScaffoldMessenger.of(context)
            ..clearSnackBars()
            ..showSnackBar(
              SnackBar(
                content: Text(confirmation),
                action: SnackBarAction(
                  label: 'Undo',
                  onPressed: () {
                    if (mounted) {
                      change(updated, undo, confirmation: 'Transfer undone');
                    }
                  },
                ),
              ),
            );
        }
      }
    } on StateError catch (e) {
      AppHaptics.error();
      message(e.message);
    } catch (_) {
      AppHaptics.error();
      message('Couldn’t update the plan. Check the amounts and try again.');
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<TransactionProvider>().money();
    final p = s.plan;
    final ledger = context.read<TransactionProvider>();
    final ideaCount = p.ideas.values.where((i) => !ledger.hasReceipt(i)).length;
    final theme = Theme.of(context);
    final investmentActivity = [...p.principal]
      ..sort((a, b) => b.date.compareTo(a.date));
    final scheme = theme.colorScheme;
    final pots = p.pots.entries
        .where((entry) => entry.key != investmentPot)
        .toList();
    final saved = pots.fold(
      0,
      (sum, e) => sum + math.max(0, s.pots[e.key] ?? 0),
    );
    final month = BudgetCalendar.current.monthLabel(s.window);
    final free = s.free;
    final held = s.everyday - free;
    final canEdit = s.month.targets.isNotEmpty && p.membership.isNotEmpty;
    final emptyPlan = p.membership.isEmpty && !p.hasNamedGroups;
    final noFunds = !s.active && s.everyday <= 0 && emptyPlan;
    final latest = <String, Expense>{};
    for (final e in s.purchases) {
      final key = e.categoryMeta.id;
      if (latest[key] == null || e.date.isAfter(latest[key]!.date)) {
        latest[key] = e;
      }
    }
    final routes = SlideSegmented(
      labels: const ['Spending', 'Savings'],
      selectedIndex: tab,
      onChanged: (index) {
        if (index == tab) return;
        slidingForward = index > tab;
        tree = false;
        if (scroll.hasClients) scroll.jumpTo(0);
        setState(() => tab = index);
      },
    );
    final addIncome = FilledButton.icon(
      icon: const Icon(Icons.add_rounded),
      label: const Text('Add money'),
      onPressed: saving
          ? null
          : () => IncomeEditSheet.show(
              context: context,
              onPlanned: (purpose) {
                if (!mounted) return;
                if (purpose == IncomePurpose.savings) {
                  if (scroll.hasClients) scroll.jumpTo(0);
                  setState(() => tab = 1);
                } else if (purpose == IncomePurpose.plan) {
                  _payday(context.read<TransactionProvider>().money());
                }
              },
            ),
    );

    Widget tool(
      String title,
      IconData icon,
      VoidCallback tap, {
      String? hint,
    }) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(title),
      subtitle: hint == null ? null : Text(hint),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: tap,
    );
    return Scaffold(
      appBar: AppBar(
        bottom: saving
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(
                  minHeight: 2,
                  semanticsLabel: 'Saving money plan',
                ),
              )
            : null,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: const Text('Money plan'),
        ),
        actions: [
          if (tree)
            IconButton(
              icon: const Icon(Icons.done_rounded),
              tooltip: 'Done organising',
              onPressed: () => setState(() => tree = false),
            ),
          IconButton(
            tooltip: 'Plan tools',
            icon: const Icon(Icons.more_horiz),
            onPressed: () async {
              final action = await _menu('Plan tools', {
                if (canEdit) 'adjust': 'Edit this month’s plan',
                if (!emptyPlan && tab == 0)
                  'tree': tree ? 'Done organising' : 'Organise categories',
                'categories': 'Manage categories',
                'warnings': 'Plan warnings',
                'review': 'Monthly review',
              });
              if (!context.mounted) return;
              switch (action) {
                case 'tree':
                  setState(() => tree = !tree);
                case 'categories':
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const CategoryManagementScreen(),
                    ),
                  );
                case 'warnings':
                  await _warnings(ledger.money());
                case 'review':
                  ReviewsScreen.open(context);
                case 'adjust':
                  await _adjust(ledger.money());
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: TweenAnimationBuilder<double>(
                key: ValueKey(tab),
                tween: Tween(begin: 0, end: 1),
                duration: AppMotion.enabled(context)
                    ? const Duration(milliseconds: 195)
                    : Duration.zero,
                curve: Curves.easeOutCubic,
                builder: (_, value, child) => Transform.translate(
                  offset: Offset((slidingForward ? 12 : -12) * (1 - value), 0),
                  child: child,
                ),
                child: ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
                  children: [
                    InkWell(
                      key: const ValueKey('plan-breakdown'),
                      onTap: () => _explainBalance(s),
                      borderRadius: BorderRadius.circular(12),
                      child: Semantics(
                        button: true,
                        label: 'Balance breakdown',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 12,
                              runSpacing: 4,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  tab == 0 ? 'Everyday money' : 'Saved in pots',
                                  style: theme.textTheme.titleMedium,
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        month,
                                        style: AppType.meta(scheme),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.info_outline_rounded,
                                      size: 18,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                money(tab == 0 ? s.everyday : saved),
                                style: theme.textTheme.displaySmall?.copyWith(
                                  fontFeatures: AppType.tabularFigures,
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            if (tab == 0 && held > 0 && s.everyday > 0) ...[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  minHeight: 7,
                                  value: (held / s.everyday).clamp(0, 1),
                                  semanticsLabel:
                                      'Everyday money set aside for spending',
                                  backgroundColor:
                                      scheme.surfaceContainerHighest,
                                ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            Wrap(
                              spacing: 10,
                              runSpacing: 4,
                              alignment: WrapAlignment.spaceBetween,
                              children: [
                                if (tab == 0 && held > 0)
                                  Text(
                                    'Planned · ${money(held)}',
                                    style: AppType.label(scheme),
                                  ),
                                Text(
                                  _availableLabel(free, s.everyday),
                                  style: AppType.label(scheme).copyWith(
                                    color: free < 0
                                        ? scheme.error
                                        : scheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                            if (s.potDeficit > 0 || s.categoryDeficit > 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  'Check ${money(s.potDeficit + s.categoryDeficit)} over budget. Tap for details.',
                                  style: AppType.label(scheme)
                                      .copyWith(color: scheme.error),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (tab == 0) ...[
                      if (noFunds)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            s.everyday < 0 ? _checkBalance : 'Add income here only if you haven’t recorded it in Transactions.',
                          ),
                        ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        children: [
                          addIncome,
                          TextButton.icon(
                            onPressed: saving ? null : () => _payday(s),
                            icon: const Icon(
                              Icons.calendar_today_outlined,
                              size: 18,
                            ),
                            label: const Text('Payday options'),
                          ),
                        ],
                      ),
                      const Divider(height: 28),
                      _PlanHeader(
                        'Categories',
                        'Add category',
                        saving ? null : () => _chooseCategory(s, _standalone),
                      ),
                      if (emptyPlan)
                        Text(
                          'Choose what to budget for, then enter an amount. You can group categories later.',
                          style: AppType.meta(scheme),
                        ),
                      if (s.groupHeld(_standalone) > 0 &&
                          (s.groupFunds[_standalone] ?? 0) > 0)
                        TextButton(
                          onPressed: () =>
                              _groupMoney(s, _standalone, release: true),
                          child: Text(
                            'Unassigned in categories · ${money(s.groupFunds[_standalone]!)}',
                          ),
                        ),
                      for (final (index, id)
                          in p.membership.keys
                              .where((id) => p.membership[id] == _standalone)
                              .indexed)
                        _category(s, id, _standalone, index, latest[id]),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: saving ? null : () => _newGroup(s),
                            icon: const Icon(Icons.create_new_folder_outlined),
                            label: const Text('Add group'),
                          ),
                          if (p.membership.containsValue(_standalone))
                            TextButton(
                              onPressed: saving ? null : () => _combine(s),
                              child: const Text('Group categories'),
                            ),
                        ],
                      ),
                      if (tree) ...[
                        const Text(
                          'Hold a category and drag it into position, or tap it to choose a group.',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Left in categories · ${money(s.categories.values.fold<int>(0, (n, c) => n + math.max(0, c.left)))}',
                          style: theme.textTheme.titleMedium,
                        ),
                      ],
                      for (final group in p.groups.entries)
                        if (group.key != _standalone)
                          _group(s, group.key, latest),
                      const Divider(height: 24),
                      tool(
                        'Plan a purchase',
                        Icons.shopping_bag_outlined,
                        () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const PurchasePlanner(),
                          ),
                        ),
                        hint: ideaCount == 0
                            ? 'Check a price against upcoming bills.'
                            : '$ideaCount saved ${ideaCount == 1 ? "idea" : "ideas"}',
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        secondary: const Icon(Icons.today_outlined),
                        title: const Text('Safe to spend today'),
                        subtitle: p.showDaily
                            ? DailySuggestion(
                                snapshot: s,
                                now: DateTime.now(),
                                details: true,
                              )
                            : const Text('Show on Overview'),
                        value: p.showDaily,
                        onChanged: saving
                            ? null
                            : (v) => change(
                                s,
                                (plan) => plan.showDaily = v,
                                planningOnly: true,
                              ),
                      ),
                    ] else ...[
                      if (s.savingsUsed > 0)
                        _Pair('Used for purchases', money(s.savingsUsed)),
                      const Divider(height: 24),
                      _PlanHeader(
                        'Savings pots',
                        'Add savings pot',
                        saving ? null : () => _editPot(s),
                      ),
                      Text(
                        'Money here stays out of your everyday balance. Release it to spend it again.',
                        style: AppType.meta(scheme),
                      ),
                      for (final entry in pots)
                        _potRow(s, entry.key, entry.value),
                      if (investmentActivity.isNotEmpty ||
                          (s.pots[investmentPot] ?? 0) > 0)
                        ExpansionTile(
                          title: const Text('Earlier investments'),
                          subtitle: const Text(
                            'Review old records or return funds to everyday money.',
                          ),
                          children: [
                            if ((s.pots[investmentPot] ?? 0) > 0)
                              TextButton(
                                onPressed: () => _releaseReserve(s),
                                child: Text(
                                  'Release reserve · ${money(s.pots[investmentPot]!)}',
                                ),
                              ),
                            if (s.principal > 0)
                              TextButton(
                                onPressed: () => _withdraw(s),
                                child: Text(
                                  'Withdraw principal · ${money(s.principal)}',
                                ),
                              ),
                            for (final entry in investmentActivity)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  entry.amount > 0
                                      ? 'Contribution'
                                      : 'Withdrawal',
                                ),
                                subtitle: Text(
                                  [
                                    AppFormat.shortDate(entry.date),
                                    entry.method.label,
                                    if (entry.note.isNotEmpty) entry.note,
                                  ].join(' · '),
                                ),
                                trailing: Text(money(entry.amount)),
                              ),
                          ],
                        ),
                    ],
                    const SizedBox(height: 16),
                  ],
                ),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: routes,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _explainBalance(MoneySnapshot s) async {
    final held = s.groupFunds.values.fold<int>(0, (sum, n) => sum + n);
    final reserved = math.max(0, s.pots[investmentPot] ?? 0);
    final assigned = s.categories.values.fold<int>(
      0,
      (sum, c) => sum + math.max(0, c.left),
    );
    final theme = Theme.of(context);
    final heading = theme.textTheme.titleMedium;
    await _menu(
      'Balance breakdown',
      const {},
      summary: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Text(
            'Your balance includes earlier months. The receipt shows the change during the selected period.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 20),
          Text('Everyday money', style: heading),
          const SizedBox(height: 4),
          _Pair('Income less spending', money(s.total)),
          if (s.principal != 0)
            _Pair('Invested elsewhere', money(-s.principal)),
          if (reserved != 0) _Pair('Investment reserve', money(-reserved)),
          _Pair('In savings pots', money(-(s.protected - reserved))),
          const Divider(),
          _Pair('Available for spending', money(s.everyday)),
          const SizedBox(height: 22),
          Text('Where it sits', style: heading),
          const SizedBox(height: 4),
          if (s.plan.hasNamedGroups || held != 0)
            _Pair('Left to divide in groups', money(held)),
          _Pair('Held in categories', money(assigned)),
          _Pair('Unallocated', money(s.free)),
          const Divider(),
          _Pair('Everyday money', money(s.everyday)),
          const SizedBox(height: 10),
          Text(
            s.plan.hasNamedGroups
                ? 'A category uses money from its group first, then unallocated money. Recording an expense counts it as spent.'
                : 'Setting money aside for a category keeps it in your balance. Recording an expense counts it as spent.',
          ),
          if (s.categoryDeficit > 0)
            _Pair('Over category budgets', money(s.categoryDeficit)),
          if (s.potDeficit > 0)
            _Pair('Missing from savings', money(s.potDeficit)),
          if (s.free < 0) ...[
            const SizedBox(height: 10),
            Text(
              s.everyday < 0
                  ? (s.protected > 0
                        ? 'Check your transactions or release money from Savings to cover the shortfall.'
                        : _checkBalance)
                  : 'You assigned ${money(-s.free)} more than you have. Reduce an allocation or release savings.',
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _group(MoneySnapshot s, String group, Map<String, Expense> latest) {
    final p = s.plan;
    final ids = p.membership.keys
        .where((k) => p.membership[k] == group)
        .toList();
    final reserve = s.groupFunds[group] ?? 0;
    final left = s.groupHeld(group);
    final over = ids.fold<int>(
      0,
      (n, id) => n + math.max(0, -s.categories[id]!.left),
    );
    final assigned = ids.fold<int>(
      reserve,
      (n, id) => n + s.categories[id]!.available,
    );
    final open = !collapsed.contains(group);
    final scheme = Theme.of(context).colorScheme;
    final header = ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(open ? Icons.expand_more : Icons.chevron_right),
      title: Text(
        p.groups[group]!,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        over > 0
            ? '${money(left)} left · ${money(over)} over budget'
            : '${money(left)} left of ${money(assigned)}',
      ),
      trailing: IconButton(
        tooltip: 'Edit ${p.groups[group]}',
        icon: const Icon(Icons.more_horiz),
        onPressed: () => _groupMenu(s, group),
      ),
      onTap: () => setState(() {
        if (open) {
          collapsed.add(group);
        } else {
          collapsed.remove(group);
        }
      }),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        if (tree)
          DragTarget<String>(
            onAcceptWithDetails: (d) =>
                change(s, (draft) => draft.reorder(d.data, group, ids.length)),
            builder: (_, candidate, _) => ColoredBox(
              color: candidate.isEmpty
                  ? Colors.transparent
                  : scheme.secondaryContainer,
              child: header,
            ),
          )
        else
          header,
        if (open)
          Container(
            margin: EdgeInsets.only(left: tree ? 20 : 0),
            padding: EdgeInsets.only(left: tree ? 12 : 0),
            decoration: tree
                ? BoxDecoration(
                    border: Border(
                      left: BorderSide(color: scheme.outlineVariant, width: 2),
                    ),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (reserve > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      '${money(reserve)} left to divide',
                      style: AppType.label(scheme)
                          .copyWith(color: scheme.primary),
                    ),
                  ),
                for (final (index, id) in ids.indexed)
                  _category(s, id, group, index, latest[id]),
                Wrap(
                  spacing: 4,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.add),
                      onPressed: saving
                          ? null
                          : () => _chooseCategory(s, group),
                      label: Text('Add category to ${p.groups[group]}'),
                    ),
                    if (ids.isEmpty && reserve == 0)
                      TextButton.icon(
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        onPressed: saving ? null : () => _groupMoney(s, group),
                        label: const Text('Fund group'),
                      ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _category(
    MoneySnapshot s,
    String id,
    String group,
    int index,
    Expense? latest,
  ) {
    final c = s.categories[id]!;
    final scheme = Theme.of(context).colorScheme;
    final name = planCategory(id);
    final meta = CategoryRegistry.metaById(id);
    final description = latest?.description.trim() ?? '';
    final ink = meta?.color ?? scheme.primary;
    final row = InkWell(
      onTap: () => _categoryMenu(s, id),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            if (tree)
              const Icon(Icons.drag_indicator)
            else
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: ink.withValues(alpha: .16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  meta?.icon ?? Icons.category_outlined,
                  size: 21,
                  color: Color.lerp(ink, scheme.onSurface, .46),
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text(name, style: AppType.rowTitle(scheme)),
                      Text(
                        c.left < 0
                            ? '${money(-c.left)} over'
                            : '${money(c.left)} left',
                        style: AppType.label(scheme).copyWith(
                          color: c.left < 0 ? scheme.error : scheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  if (!tree) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${money(c.spent)} spent of ${money(c.available)}',
                      style: AppType.meta(scheme),
                    ),
                    if (description.isNotEmpty &&
                        description.toLowerCase() != name.toLowerCase())
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.meta(scheme),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!tree) return row;
    return DragTarget<String>(
      onWillAcceptWithDetails: (d) => d.data != id,
      onAcceptWithDetails: (d) =>
          change(s, (draft) => draft.reorder(d.data, group, index)),
      builder: (_, candidate, _) => ColoredBox(
        color: candidate.isEmpty
            ? Colors.transparent
            : scheme.secondaryContainer,
        child: LongPressDraggable<String>(
          data: id,
          feedback: Material(
            color: scheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(name),
            ),
          ),
          child: row,
        ),
      ),
    );
  }

  Widget _potRow(MoneySnapshot s, String id, SavingPot pot) {
    final balance = s.pots[id] ?? 0;
    final now = dayOnly(DateTime.now());
    final monthly = pot.monthly(balance, now);
    final deadline = pot.deadline;
    final overdue =
        deadline != null &&
        deadline.isBefore(now) &&
        monthly != null &&
        monthly > 0;
    final target = pot.target;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 28),
        InkWell(
          onTap: () => _potMenu(s, id, pot),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.savings_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(pot.name, style: theme.textTheme.titleMedium),
                ),
                const Icon(Icons.more_horiz),
              ],
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              balance < 0 ? '${money(-balance)} short' : money(balance),
              style: theme.textTheme.headlineSmall?.copyWith(
                color: balance < 0 ? scheme.error : null,
                fontFeatures: AppType.tabularFigures,
              ),
            ),
            TextButton(
              onPressed: () => _editPot(s, id: id),
              child: Text(target == null ? 'Set target' : 'Edit pot'),
            ),
          ],
        ),
        if (balance < 0)
          const Text(
            'Restore the original income or add the missing amount to this pot.',
          ),
        if (target != null && target > 0) ...[
          LinearProgressIndicator(
            value: (balance / target).clamp(0, 1),
            semanticsLabel: '${pot.name} target progress',
          ),
          const SizedBox(height: 8),
          _Pair('Target', money(target)),
        ],
        if (deadline != null)
          Text(
            '${overdue ? 'Past due' : 'Due'} ${AppFormat.shortDate(deadline)}',
            style: overdue ? TextStyle(color: scheme.error) : null,
          ),
        if (monthly != null)
          Text(
            monthly == 0
                ? 'Target reached'
                : overdue
                ? '${money(monthly)} to go'
                : 'Save ${money(monthly)} per month',
          ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: () => _adjustPot(s, id, pot, add: true),
              icon: const Icon(Icons.add),
              label: const Text('Add money'),
            ),
            if (balance > 0)
              TextButton(
                onPressed: () => _adjustPot(s, id, pot, add: false),
                child: const Text('Release to everyday money'),
              ),
          ],
        ),
      ],
    );
  }
}

class _PlanHeader extends StatelessWidget {
  const _PlanHeader(this.title, this.action, this.onTap);
  final String title, action;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge),
      TextButton.icon(
        onPressed: onTap,
        icon: const Icon(Icons.add),
        label: Text(action),
      ),
    ],
  );
}

class _Pair extends StatelessWidget {
  const _Pair(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [
        Text(label),
        Text(
          value,
          style: Theme.of(context).textTheme.titleSmall
              ?.copyWith(fontFeatures: AppType.tabularFigures),
        ),
      ],
    ),
  );
}
