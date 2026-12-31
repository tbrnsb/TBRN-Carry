import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:provider/provider.dart';

import '../../providers/schedule_provider.dart';
import '../../models/purchase_planning.dart';
import '../../models/index.dart';
import '../../models/money_plan.dart';
import '../../models/payment_purpose.dart';
import '../../providers/transaction_provider.dart';
import '../budgets/money_plan_screen.dart';

/// A null result cancels the save. An explicit unresolved result saves
/// the purchase without silently drawing on any other category or pot.
typedef PurchaseDecision = ({ExpenseCover? cover});

class PurchasePreview extends StatelessWidget {
  const PurchasePreview({
    super.key,
    required this.snapshot,
    required this.category,
    required this.amount,
  });
  final MoneySnapshot snapshot;
  final String category;
  final int amount;
  @override
  Widget build(BuildContext context) {
    final s = snapshot;
    if (!s.active) return const SizedBox.shrink();
    String money(int n) => planMoney(s.plan.currency, n);
    final balance = s.availableFor(category);
    final after = balance - amount;
    final funds = s.categories[category];
    final reachesThreshold =
        funds != null &&
        funds.available > 0 &&
        funds.spent * 5 < funds.available * 4 &&
        (funds.spent + amount) * 5 >= funds.available * 4;
    final label = s.categories.containsKey(category)
        ? planCategory(category)
        : 'Unallocated';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        liveRegion: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('$label · ${money(balance)} remaining'),
            if (amount > 0) ...[
              Text('This purchase · ${money(amount)}'),
              Text(
                after < 0
                    ? 'Short by ${money(-after)}'
                    : 'After purchase · ${money(after)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: after < 0 ? Theme.of(context).colorScheme.error : null,
                ),
              ),
              if (s.plan.warnEmpty && after == 0 && funds != null)
                Text('This uses the rest of your $label budget.')
              else if (s.plan.warnNear && after > 0 && reachesThreshold)
                Text('You’ll have used at least 80% of your $label budget.'),
              if (amount > s.everyday && funds != null && after >= 0)
                Text(
                  'Everyday money is ${money(amount - math.max<int>(0, s.everyday))} short.',
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Use the final amount, category and cover, including any donor category.
/// A price or funding change in the editor can invalidate the first preview.
Future<bool> confirmBillUse(
  BuildContext context,
  TransactionProvider ledger,
  Expense row,
) async {
  if (!ledger.countsForPlan(row)) return true;
  final schedules = context.read<ScheduleProvider?>()?.schedules;
  if (schedules == null || schedules.isEmpty) return true;
  final now = DateTime.now();
  final unit = row.currencyOr(ledger.currency);
  final before = ledger.money(at: now, unit: unit);
  final forecast = SpendingForecast(before, schedules, now);
  if (forecast.bills == 0) return true;
  final after = MoneySnapshot(before.plan, [
    ...ledger.allLiveMyLedgerTransactions().where(
      (t) => t.currencyOr(ledger.currency) == unit,
    ),
    row,
  ], now);
  final used = forecast.displacedBy(SpendingForecast(after, schedules, now));
  if (used == 0) return true;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          title: const Text('Use money set aside for bills?'),
          content: Text(
            'This purchase uses ${planMoney(unit, used)} set aside for unpaid bills. You’ll still need to pay them.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Go back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save anyway'),
            ),
          ],
        ),
      ) ??
      false;
}

Future<PurchaseDecision?> chooseFunding(
  BuildContext context,
  TransactionProvider ledger,
  Expense row, {
  Expense? previous,
}) async {
  if (!ledger.countsForPlan(row)) return (cover: null);
  if (previous != null &&
      previous.categoryMeta.id == row.categoryMeta.id &&
      previous.amountInMinorUnits == row.amountInMinorUnits &&
      DateUtils.isSameDay(row.date, previous.date) &&
      ledger.countsForPlan(previous)) {
    return (cover: previous.cover);
  }
  final unit = row.currency ?? ledger.currency;
  final s = ledger.money(at: row.date, unit: unit, exclude: previous?.id);
  final id = row.categoryMeta.id;
  final amount = row.amountInMinorUnits;
  final now = DateTime.now();
  final today = !now.isBefore(s.window.start) && now.isBefore(s.window.end)
      ? s
      : ledger.money(unit: unit, exclude: previous?.id);
  if (!s.active && !today.active) return (cover: null);
  final gap = math.max(s.need(id, amount), today.need(id, amount));
  if (gap == 0) return (cover: null);
  final tracked = s.categories.containsKey(id);
  final spare = tracked
      ? math.min(gap, math.max(0, math.min(s.free, today.free)))
      : 0;
  // After using spare cash, show precisely what a second source would pay.
  final free = spare == gap ? 0 : spare;
  final draw = gap - free;
  String money(int n) => planMoney(unit, n);
  final category = tracked ? planCategory(id) : 'Everyday money';
  final options = <String, ExpenseCover>{};
  if (spare == gap) {
    options['Use unallocated money · ${money(gap)}'] = ExpenseCover(
      CoverSource.unallocated,
      gap,
    );
  }
  // Category transfers cannot replenish exhausted everyday cash.
  if (math.min(s.everyday, today.everyday) >= amount) {
    for (final e in s.categories.entries) {
      if (e.key != id &&
          math.min(e.value.left, today.categories[e.key]?.left ?? 0) >= draw) {
        options['Move ${money(draw)} from ${planCategory(e.key)}'] =
            ExpenseCover(CoverSource.category, gap, e.key, free);
      }
    }
  }
  for (final e in s.plan.pots.entries) {
    if (e.key == investmentPot) continue;
    if (math.min(s.pots[e.key] ?? 0, today.pots[e.key] ?? 0) >= draw) {
      options['Use ${money(draw)} from ${e.value.name}'] = ExpenseCover(
        CoverSource.savings,
        gap,
        e.key,
        free,
      );
    }
  }
  final result = await showModalBottomSheet<PurchaseDecision>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$category is ${money(gap)} short',
              style: Theme.of(ctx).textTheme.headlineSmall,
            ),
            if (free > 0 && draw > 0)
              Text(
                'Use ${money(free)} unallocated first. The rest needs ${money(draw)}.',
              ),
            if (draw > 0 && options.isEmpty)
              const Text(
                'No single category or savings pot covers the difference. Record it now and move money later.',
              ),
            for (final e in options.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(e.key),
                onTap: () => Navigator.pop(ctx, (cover: e.value)),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Record and resolve later'),
              onTap: () => Navigator.pop(ctx, (cover: null)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    ),
  );
  if (result == null || !context.mounted) return null;
  final cover = result.cover;
  if (cover?.source == CoverSource.savings) {
    final pot = s.plan.pots[cover!.from]!;
    final remaining = today.pots[cover.from]! - draw;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text('Use ${money(draw)} from ${pot.name}?'),
        content: Text(
          [
            if (remaining != today.protected - draw)
              '${pot.name} · ${money(remaining)} left',
            'Remaining savings · ${money(today.protected - draw)}',
          ].join('\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Use savings'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return null;
  }
  if (cover != null) {
    final fresh = ledger.money(unit: unit, exclude: previous?.id);
    final dated = identical(today, s)
        ? fresh
        : ledger.money(at: row.date, unit: unit, exclude: previous?.id);
    if (dated.free != s.free ||
        dated.pots[cover.from] != s.pots[cover.from] ||
        dated.categories[cover.from]?.left != s.categories[cover.from]?.left ||
        dated.availableFor(id) != s.availableFor(id) ||
        fresh.plan.revision != today.plan.revision ||
        fresh.free != today.free ||
        fresh.pots[cover.from] != today.pots[cover.from] ||
        fresh.categories[cover.from]?.left !=
            today.categories[cover.from]?.left ||
        fresh.availableFor(id) != today.availableFor(id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Your balance changed. Check the amount and try again.',
          ),
        ),
      );
      return null;
    }
  }
  return result;
}
