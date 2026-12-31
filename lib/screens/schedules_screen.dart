import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/calendar_event.dart';
import '../models/index.dart';
import '../models/schedule.dart';
import '../providers/schedule_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transaction_provider.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import '../utils/civil_calendar.dart';
import '../utils/format.dart';
import '../widgets/civil_picker.dart';
import 'transactions/purchase_plan.dart';
import 'budgets/money_plan_screen.dart';

String _amount(Occurrence item) => AppFormat.money(
  item.schedule.currency.fromMinorUnits(item.minor),
  symbol: item.schedule.currency.symbol,
);

int? _parse(String raw) {
  final parts = raw.trim().split('.');
  if (!RegExp(r'^\d{1,14}(\.\d{1,2})?$').hasMatch(raw.trim())) return null;
  final n =
      int.parse(parts.first) * 100 +
      (parts.length == 1 ? 0 : int.parse(parts.last.padRight(2, '0')));
  return n > 0 && n <= maxMoneyMinorUnits ? n : null;
}

/// A stable shortcut on both Ledger and Insights. The indicator alone changes.
class DebtShortcut extends StatelessWidget {
  const DebtShortcut({super.key});
  @override
  Widget build(BuildContext context) {
    final count = context.select<ScheduleProvider?, int?>(
      (p) => p?.pendingDebts.length,
    );
    if (count == null) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    const icon = Icon(Icons.handshake_outlined, size: 21);
    return IconButton(
      key: const ValueKey('transactions-debts'),
      tooltip: count == 0 ? 'Debts' : 'Debts · $count pending',
      onPressed: () => SchedulesScreen.open(context, debtsOnly: true),
      icon: count == 0
          ? icon
          : Badge.count(
              key: const ValueKey('debt-count'),
              count: count,
              maxCount: 99,
              backgroundColor: colors.primary,
              textColor: colors.onPrimary,
              offset: Offset(count > 9 ? 0 : 6, -6),
              child: icon,
            ),
    );
  }
}

class PendingDebts extends StatefulWidget {
  const PendingDebts({super.key});
  @override
  State<PendingDebts> createState() => _PendingDebtsState();
}

class _PendingDebtsState extends State<PendingDebts> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider?>();
    if (provider == null) return const SizedBox.shrink();
    final items = provider.pendingDebts;
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Pending',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (items.length > 2)
                TextButton(
                  onPressed: () => setState(() => expanded = !expanded),
                  child: Text(
                    expanded ? 'Show fewer' : 'View all ${items.length}',
                  ),
                ),
            ],
          ),
          for (final item in (expanded ? items : items.take(2)))
            OccurrenceTile(item: item, showDate: true),
        ],
      ),
    );
  }
}

String debtForecast(Occurrence item, TransactionProvider ledger) {
  final s = item.schedule;
  final amount = s.currency.fromMinorUnits(item.minor);
  final balance = ledger.actualBalancesByCurrency[s.currency] ?? 0;
  String cash(double n) => AppFormat.money(n, symbol: s.currency.symbol);
  if (s.payday) {
    return 'Collect ${cash(amount)} from ${s.name}. Your recorded balance would rise from ${cash(balance)} to ${cash(balance + amount)}.';
  }
  if (balance < amount) {
    return 'Repay ${s.name} ${cash(amount)}. You’re ${cash(amount - balance)} short based on your ledger.';
  }
  return 'Repay ${s.name} ${cash(amount)}? Your recorded balance would go from ${cash(balance)} to ${cash(balance - amount)}.';
}

class SchedulesScreen extends StatelessWidget {
  const SchedulesScreen({
    super.key,
    this.initial,
    this.focusKey,
    this.debtsOnly = false,
  });
  final bool debtsOnly;
  final DateTime? initial;
  final String? focusKey;
  static Future<void> open(
    BuildContext context, {
    DateTime? date,
    String? focusKey,
    bool debtsOnly = false,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SchedulesScreen(
        initial: date,
        focusKey: focusKey,
        debtsOnly: debtsOnly,
      ),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ScheduleProvider>();
    final now = dayOnly(DateTime.now());
    final appBar = AppBar(
      title: Text(debtsOnly ? 'Debts' : 'Bills & paydays'),
      actions: [
        MenuAnchor(
          builder: (_, controller, _) => TextButton(
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            child: const Text('Add debt'),
          ),
          menuChildren: [
            for (final collect in [false, true])
              MenuItemButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => _ScheduleEditor(
                      initial: shiftDay(now, 7),
                      payday: collect,
                      debt: true,
                    ),
                  ),
                ),
                child: Text(collect ? 'Owed to me' : 'I owe'),
              ),
          ],
        ),
      ],
    );
    if (debtsOnly) {
      final debts = provider.pendingDebts;
      final ledger = context.watch<TransactionProvider?>();
      // All visible forecasts share one pass over the ledger.
      late final balances = ledger?.actualBalancesByCurrency;
      String? hint(Occurrence item) {
        final s = item.schedule;
        if (ledger == null ||
            item.due.isAfter(shiftDay(now, s.leadDays ?? 1))) {
          return null;
        }
        final amount = s.currency.fromMinorUnits(item.minor);
        final balance = balances?[s.currency] ?? 0;
        String cash(double n) => AppFormat.money(n, symbol: s.currency.symbol);
        if (s.payday) return 'After collection · ${cash(balance + amount)}';
        if (balance < amount) return 'Short by ${cash(amount - balance)}';
        return 'After payment · ${cash(balance - amount)}';
      }

      return Scaffold(
        appBar: appBar,
        body: SafeArea(
          child: debts.isEmpty
              ? Center(
                  child: SingleChildScrollView(
                    padding: AppSpacing.screenPadding,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.handshake_outlined,
                          size: 42,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No pending debts',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Use Add debt to track a repayment or money someone owes you.',
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                )
              : _DebtBook(debts: debts, today: now, hint: hint),
        ),
      );
    }
    final pending = provider
        .between(null, shiftDay(now, 366))
        .where((e) => !e.handled)
        .toList();
    final paused = provider.schedules.where((e) => e.paused && !e.cancelled);
    final later = provider.schedules
        .where(
          (s) =>
              !s.paused && !s.cancelled && !pending.any((e) => e.schedule == s),
        )
        .map(
          (s) => s
              .through(DateTime(now.year + 101))
              .where((e) => !e.handled)
              .firstOrNull,
        )
        .nonNulls;
    final rows = [...pending, ...later];
    final index = rows.indexWhere((e) => e.key == focusKey);
    if (index > 0) rows.insert(0, rows.removeAt(index));
    return Scaffold(
      appBar: appBar,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                padding: AppSpacing.screenPadding,
                itemCount: 1 + rows.length + paused.length,
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        rows.isEmpty && paused.isEmpty
                            ? 'Add a bill or payday. Your balance changes only when you record a payment.'
                            : 'Next payments',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    );
                  }
                  if (i <= rows.length) {
                    final item = rows[i - 1];
                    final urgent = !dayOnly(item.due).isAfter(now);
                    final scheme = Theme.of(context).colorScheme;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: EdgeInsets.symmetric(
                        horizontal: urgent ? 12 : 0,
                      ),
                      decoration: BoxDecoration(
                        color: urgent
                            ? scheme.primaryContainer.withValues(alpha: .48)
                            : null,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: OccurrenceTile(item: item, showDate: true),
                    );
                  }
                  final s = paused.elementAt(i - rows.length - 1);
                  return ListTile(
                    title: Text(s.name),
                    subtitle: const Text('Paused'),
                    trailing: TextButton(
                      onPressed: () =>
                          _run(context, () => provider.pause(s, false)),
                      child: const Text('Resume'),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final pay in [false, true])
                    FilledButton.tonalIcon(
                      icon: Icon(
                        pay
                            ? Icons.payments_outlined
                            : Icons.receipt_long_outlined,
                      ),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => _ScheduleEditor(
                            payday: pay,
                            initial: initial ?? now,
                          ),
                        ),
                      ),
                      label: Text(pay ? 'Add payday' : 'Add bill'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Couldn’t save. Check the payment and try again.'),
        ),
      );
    }
  }
}

/// A pair of totals doubles as a filter. Keep each currency on its own line.
class _DebtBook extends StatefulWidget {
  const _DebtBook({
    required this.debts,
    required this.today,
    required this.hint,
  });
  final List<Occurrence> debts;
  final DateTime today;
  final String? Function(Occurrence) hint;
  @override
  State<_DebtBook> createState() => _DebtBookState();
}

class _DebtBookState extends State<_DebtBook> {
  bool? collecting;

  @override
  void didUpdateWidget(_DebtBook oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Settling the last visible debt returns to the full list. A new debt
    // shouldn't silently reactivate a filter the user can no longer see.
    if (collecting != null &&
        !widget.debts.any((item) => item.schedule.payday == collecting)) {
      collecting = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final counts = {false: 0, true: 0};
    final totals = <bool, Map<Currency, int>>{false: {}, true: {}};
    for (final item in widget.debts) {
      final s = item.schedule;
      counts[s.payday] = counts[s.payday]! + 1;
      final group = totals[s.payday]!;
      group[s.currency] = (group[s.currency] ?? 0) + item.minor;
    }
    final filter = collecting;
    final rows = filter == null
        ? widget.debts
        : widget.debts.where((d) => d.schedule.payday == filter).toList();

    Widget total(bool incoming) {
      final selected = filter == incoming;
      final amounts = totals[incoming]!;
      final ink = selected ? c.onPrimary : c.onPrimaryContainer;
      return Semantics(
        selected: selected,
        button: true,
        child: Material(
          color: selected ? c.primary : c.primaryContainer,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey(incoming ? 'debts-collect' : 'debts-repay'),
            onTap: amounts.isEmpty
                ? null
                : () => setState(() => collecting = selected ? null : incoming),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          incoming ? 'To collect' : 'To repay',
                          style: type.labelLarge?.copyWith(color: ink),
                        ),
                      ),
                      if (selected)
                        Icon(Icons.close, size: 18, color: ink)
                      else if (amounts.isNotEmpty)
                        Text(
                          '${counts[incoming]}',
                          style: type.labelMedium?.copyWith(
                            color: ink.withValues(alpha: .78),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (amounts.isEmpty)
                    Text('None', style: type.titleMedium?.copyWith(color: ink)),
                  for (final entry in amounts.entries)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        AppFormat.money(
                          entry.key.fromMinorUnits(entry.value),
                          symbol: entry.key.symbol,
                        ),
                        style: type.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    String group(Occurrence item) {
      if (item.due.isBefore(widget.today)) return 'Overdue';
      if (item.due == widget.today) return 'Due today';
      if (item.due == shiftDay(widget.today, 1)) return 'Tomorrow';
      return AppFormat.shortDate(item.due);
    }

    final vertical = MediaQuery.textScalerOf(context).scale(16) > 22;
    return ListView.builder(
      padding: AppSpacing.screenPadding,
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          if (vertical) {
            return Column(
              spacing: 6,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [total(false), total(true)],
            );
          }
          return Row(
            spacing: 6,
            children: [
              Expanded(child: total(false)),
              Expanded(child: total(true)),
            ],
          );
        }
        final item = rows[index - 1];
        final s = item.schedule;
        final heading = group(item);
        final forecast = widget.hint(item);
        final overdue = item.due.isBefore(widget.today);
        final amount = Text(
          _amount(item),
          maxLines: 1,
          style: type.titleMedium?.copyWith(fontWeight: FontWeight.w700),
        );
        final who = Text(
          s.payday ? 'Collect from ${s.name}' : 'Repay ${s.name}',
          style: type.titleMedium,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (index == 1 || group(rows[index - 2]) != heading) ...[
              const SizedBox(height: 24),
              Text(
                heading,
                style: type.labelLarge?.copyWith(
                  color: overdue ? c.error : c.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
            ],
            const Divider(height: 1),
            InkWell(
              key: ValueKey('debt-${item.key}'),
              onTap: () => OccurrenceTile.showActions(context, item),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (vertical) ...[
                            who,
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: amount,
                              ),
                            ),
                          ] else
                            Row(
                              children: [
                                Expanded(flex: 5, child: who),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 4,
                                  child: FittedBox(
                                    alignment: AlignmentDirectional.centerEnd,
                                    fit: BoxFit.scaleDown,
                                    child: amount,
                                  ),
                                ),
                              ],
                            ),
                          if (overdue || forecast != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              [
                                if (overdue) AppFormat.shortDate(item.due),
                                ?forecast,
                              ].join(' · '),
                              style: type.bodySmall?.copyWith(
                                color: c.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: c.onSurfaceVariant,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class OccurrenceTile extends StatelessWidget {
  const OccurrenceTile({
    super.key,
    required this.item,
    this.showDate = false,
    this.onChanged,
  });
  final Occurrence item;
  final Future<void> Function()? onChanged;
  final bool showDate;
  @override
  Widget build(BuildContext context) {
    final s = item.schedule;
    final today = dayOnly(DateTime.now());
    final details = [
      if (showDate &&
          CivilCalendar.display.parts(item.due).year !=
              CivilCalendar.display.parts(today).year)
        '${CivilCalendar.display.parts(item.due).year}',
      item.status(today),
      _amount(item),
    ];
    return Material(
      color: Colors.transparent,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: showDate
            ? SizedBox(
                width: 48,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        AppFormat.dayMonth(item.due),
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ),
                      Icon(
                        s.payday
                            ? Icons.south_west_rounded
                            : Icons.north_east_rounded,
                        size: 17,
                      ),
                    ],
                  ),
                ),
              )
            : Icon(
                item.handled
                    ? Icons.check_circle_outline
                    : s.debt
                    ? context.watch<SettingsProvider?>()?.eventIcon(
                            CalendarEvent.debt,
                          ) ??
                          Icons.handshake_outlined
                    : s.payday
                    ? context.watch<SettingsProvider?>()?.eventIcon(
                            CalendarEvent.payday,
                          ) ??
                          Icons.payments_rounded
                    : Icons.receipt_long_outlined,
              ),
        title: Text(s.name),
        subtitle: Text(details.join(' · ')),
        trailing: item.handled ? null : const Icon(Icons.chevron_right),
        onTap: item.handled
            ? null
            : () async {
                await showActions(context, item);
                if (context.mounted) await onChanged?.call();
              },
      ),
    );
  }

  static Future<void> showActions(BuildContext context, Occurrence item) async {
    final p = context.read<ScheduleProvider>();
    final ledger = context.read<TransactionProvider>();
    final s = item.schedule;
    final matches = p.matches(item, ledger);
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.screenPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.name, style: Theme.of(ctx).textTheme.headlineSmall),
              Text('${_amount(item)} · ${s.method.label}'),
              Text(
                '${AppFormat.shortDate(item.due)} · ${s.calendar.name.toUpperCase()} schedule',
              ),
              if (s.debt) ...[
                const SizedBox(height: 12),
                Text(
                  debtForecast(item, ledger),
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                const Text(
                  'Record only after money changes hands. Link an existing entry if it’s already in the ledger.',
                ),
              ] else
                Text(
                  s.every == 1
                      ? 'Every ${s.unit.name}'
                      : 'Every ${s.every} ${s.unit.name}s',
                ),
              if (!s.debt && s.end != null)
                Text('Ends ${AppFormat.shortDate(s.end!)}'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'pay'),
                child: Text(
                  s.payday ? 'Mark received today' : 'Mark paid today',
                ),
              ),
              for (final e in {
                'link': s.payday
                    ? 'Link existing income'
                    : 'Link existing expense',
                'amount': 'Change this amount',
                if (s.stoppedFrom == null) 'move': 'Postpone',
                'skip': s.debt ? 'Dismiss without payment' : 'Skip this date',
                if (!s.debt && !s.paused && !s.cancelled)
                  'pause': 'Pause schedule',
                if (!s.debt && !s.cancelled) 'cancel': 'Cancel future dates',
              }.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.value),
                  onTap: () => Navigator.pop(ctx, e.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    switch (choice) {
      case 'pay':
        final navigator = Navigator.of(context);
        final row = item.transaction(DateTime.now());
        final decision = row is Expense
            ? await chooseFunding(context, ledger, row)
            : (cover: null);
        if (decision == null || !context.mounted) return;
        await _run(context, () async {
          await p.pay(item, ledger, cover: decision.cover);
          if (!s.debt &&
              s.payday &&
              s.currency == ledger.currency &&
              navigator.mounted) {
            await navigator.push(
              MaterialPageRoute<void>(
                builder: (_) => const MoneyPlanScreen(payday: true),
              ),
            );
          }
        });
      case 'link':
        final link = await showModalBottomSheet<String>(
          context: context,
          useSafeArea: true,
          builder: (ctx) => SafeArea(
            child: matches.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No unlinked payments for ${_amount(item)}.'),
                  )
                : ListView.builder(
                    shrinkWrap: true,
                    itemCount: matches.length,
                    itemBuilder: (ctx, i) {
                      final t = matches[i];
                      return ListTile(
                        title: Text(
                          t.description.isEmpty
                              ? t.effectiveCategoryName
                              : t.description,
                        ),
                        subtitle: Text(
                          '${AppFormat.dateTime(t.date)} · ${_amount(item)}',
                        ),
                        onTap: () => Navigator.pop(ctx, t.id),
                      );
                    },
                  ),
          ),
        );
        if (link != null && context.mounted) {
          await _run(context, () => p.pay(item, ledger, link: link));
        }
      case 'move':
        final first = shiftDay(
          item.due.isAfter(DateTime.now()) ? item.due : DateTime.now(),
          1,
        );
        final due = await pickCivilDate(
          context: context,
          initialDate: first,
          firstDate: first,
          lastDate: DateTime(first.year + 10),
        );
        if (due != null && context.mounted) {
          await _run(context, () => p.change(item, postpone: due));
        }
      case 'amount':
        int? amount;
        final result = await showDialog<int>(
          context: context,
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, refresh) => AlertDialog(
              scrollable: true,
              title: const Text('Change this payment'),
              content: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  labelText: 'Amount (${s.currency.code})',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (value) => refresh(() => amount = _parse(value)),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: amount == null
                      ? null
                      : () => Navigator.pop(ctx, amount),
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
        );
        if (result != null && context.mounted) {
          await _run(context, () => p.change(item, minor: result));
        }
      case 'skip':
        await _run(context, () => p.change(item, skip: true));
      case 'pause':
        await _run(context, () => p.pause(s, true));
      case 'cancel':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text('Stop ${s.name}?'),
            content: const Text(
              'Past dates and recorded payments stay in your history.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Keep schedule'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Stop schedule'),
              ),
            ],
          ),
        );
        if (ok == true && context.mounted) {
          await _run(context, () => p.cancel(s));
        }
    }
  }
}

class _ScheduleEditor extends StatefulWidget {
  const _ScheduleEditor({
    required this.initial,
    required this.payday,
    this.debt = false,
  });
  final DateTime initial;
  final bool payday, debt;
  @override
  State<_ScheduleEditor> createState() => _ScheduleEditorState();
}

class _ScheduleEditorState extends State<_ScheduleEditor> {
  final form = GlobalKey<FormState>();
  String name = '', category = 'other';
  int? minor;
  late int? lead = widget.debt ? 1 : null;
  int every = 1;
  var unit = RepeatUnit.month;
  var method = PaymentMethod.online;
  late DateTime due = widget.initial;
  DateTime? end;
  late CivilCalendar calendar = CivilCalendar.display;
  late Currency currency = context.read<SettingsProvider>().currency;
  bool saving = false;
  Future<void> _save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() => saving = true);
    final provider = context.read<ScheduleProvider>();
    try {
      final schedule = Schedule(
        name: name.trim(),
        payday: widget.payday,
        first: due,
        minor: minor!,
        currency: currency,
        categoryId: category,
        calendar: calendar,
        method: method,
        every: every,
        unit: unit,
        debt: widget.debt,
        end: widget.debt ? due : end,
        leadDays: lead,
      );
      if (lead != null && !provider.storage.isPractice) {
        await NotificationService.ensurePermission();
      }
      if (!mounted) return;
      await provider.add(schedule);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Couldn’t save this schedule. Try again.'),
          ),
        );
      }
    }
  }

  Widget _choice<T>(
    String label,
    T value,
    Map<T, String> options,
    ValueChanged<T> onChanged,
  ) => DropdownButtonFormField<T>(
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final e in options.entries)
        DropdownMenuItem(
          value: e.key,
          child: Text(e.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) {
      if (v != null) setState(() => onChanged(v));
    },
  );
  @override
  Widget build(BuildContext context) {
    final pay = widget.payday;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.debt
              ? (pay ? 'Owed to me' : 'I owe')
              : pay
              ? 'Add payday'
              : 'Add bill',
        ),
      ),
      body: SafeArea(
        child: Form(
          key: form,
          child: SingleChildScrollView(
            padding: AppSpacing.screenPadding,
            child: Column(
              spacing: 16,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.debt)
                  Text(
                    pay
                        ? 'Track a collection. Recording it later adds income once.'
                        : 'Track a repayment. Recording it later adds an expense once.',
                  ),
                if (!widget.debt && pay)
                  const Text(
                    'Choose your pay cycle. Confirm each deposit when it arrives, then allocate it in Money plan.',
                  ),
                TextFormField(
                  decoration: InputDecoration(
                    labelText: widget.debt
                        ? 'Person or lender'
                        : pay
                        ? 'Income source'
                        : 'Bill name',
                  ),
                  textInputAction: TextInputAction.next,
                  onChanged: (v) => name = v,
                  validator: (v) => name.trim().isEmpty ? 'Enter a name' : null,
                ),
                TextFormField(
                  decoration: InputDecoration(
                    labelText: 'Amount (${currency.code})',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (v) => minor = _parse(v),
                  validator: (_) => minor == null
                      ? 'Enter a positive amount with up to two decimals'
                      : null,
                ),
                _choice('Currency', currency, {
                  for (final c in Currency.values) c: c.code,
                }, (v) => currency = v),
                if (!pay)
                  _choice('Category', category, {
                    for (final c in ExpenseCategory.values) c.name: c.meta.name,
                    for (final c in CategoryRegistry.customCategories)
                      if (c.kind == CategoryKind.expense) c.id: c.name,
                  }, (v) => category = v),
                _choice('Payment method', method, {
                  for (final m in PaymentMethod.values) m: m.label,
                }, (v) => method = v),
                _choice('Schedule calendar', calendar, {
                  for (final c in CivilCalendar.values) c: c.label,
                }, (v) => calendar = v),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    widget.debt
                        ? 'Due date'
                        : pay
                        ? 'First payday'
                        : 'First due date',
                  ),
                  subtitle: Text(calendar.format(due)),
                  trailing: const Icon(Icons.calendar_today_outlined),
                  onTap: () async {
                    final date = await pickCivilDate(
                      context: context,
                      calendar: calendar,
                      initialDate: due,
                      firstDate: DateTime(DateTime.now().year - 2),
                      lastDate: DateTime(DateTime.now().year + 50),
                    );
                    if (date != null && mounted) {
                      setState(() {
                        due = date;
                        if (end?.isBefore(due) ?? false) end = null;
                      });
                    }
                  },
                ),
                if (!widget.debt) ...[
                  if (pay)
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final preset in [
                          (1, RepeatUnit.week, 'Weekly'),
                          (2, RepeatUnit.week, 'Every 2 weeks'),
                          (1, RepeatUnit.month, 'Monthly'),
                        ])
                          ChoiceChip(
                            label: Text(preset.$3),
                            selected: every == preset.$1 && unit == preset.$2,
                            onSelected: (_) => setState(() {
                              every = preset.$1;
                              unit = preset.$2;
                            }),
                          ),
                      ],
                    ),
                  TextFormField(
                    key: ValueKey((unit, every)),
                    initialValue: every.toString(),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Repeat every',
                    ),
                    validator: (v) {
                      final parsed = int.tryParse(v ?? '');
                      if (parsed == null || parsed < 1 || parsed > 365) {
                        return 'Choose 1 to 365';
                      }
                      every = parsed;
                      return null;
                    },
                  ),
                  KeyedSubtree(
                    key: ValueKey(unit),
                    child: _choice('Interval', unit, {
                      for (final u in RepeatUnit.values)
                        u: '${u.name[0].toUpperCase()}${u.name.substring(1)}s',
                    }, (u) => unit = u),
                  ),
                ],
                _choice('Reminder', lead ?? -1, {
                  -1: 'Off',
                  0: 'On the day at 9 am',
                  for (final n in [1, 2, 3, 7, 14, 30])
                    n: '$n day${n == 1 ? '' : 's'} before at 9 am',
                }, (v) => lead = v < 0 ? null : v),
                if (!widget.debt)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('End date'),
                    subtitle: Text(
                      end == null ? 'No end date' : calendar.format(end!),
                    ),
                    trailing: end == null
                        ? const Icon(Icons.calendar_today_outlined)
                        : IconButton(
                            tooltip: 'Clear end date',
                            onPressed: () => setState(() => end = null),
                            icon: const Icon(Icons.close),
                          ),
                    onTap: () async {
                      final d = await pickCivilDate(
                        context: context,
                        calendar: calendar,
                        initialDate: end ?? due,
                        firstDate: due,
                        lastDate: DateTime(due.year + 50),
                      );
                      if (mounted && d != null) setState(() => end = d);
                    },
                  ),
                FilledButton(
                  onPressed: saving ? null : _save,
                  child: Text(
                    widget.debt
                        ? 'Save debt'
                        : pay
                        ? 'Save payday'
                        : 'Save bill',
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
