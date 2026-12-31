import 'package:flutter/material.dart';

import '../../models/index.dart';
import '../../models/money_plan.dart';
import '../../models/payment_purpose.dart';
import '../../models/purchase_planning.dart';
import '../../models/schedule.dart';
import '../../theme/app_theme.dart';
import '../../utils/civil_calendar.dart';
import '../../widgets/app_button.dart';
import '../budgets/money_plan_screen.dart' show planMoney;

/// A self-contained example using the same forecast as the real planner.
/// There are no providers, persisted receipts, alarms or edits in this sheet.
class PracticePurchase extends StatefulWidget {
  const PracticePurchase({super.key});

  static Future<void> open(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => const PracticePurchase(),
  );

  @override
  State<PracticePurchase> createState() => _PracticePurchaseState();
}

class _PracticePurchaseState extends State<PracticePurchase> {
  bool cheaper = false, paid = false;

  @override
  Widget build(BuildContext context) {
    const currency = Currency.rs;
    final today = dayOnly(DateTime.now());
    final rent = Schedule(
      name: 'Rent',
      first: today,
      minor: 200000,
      currency: currency,
    );
    final snapshot = MoneySnapshot(MoneyPlan(currency), [
      Income(
        description: 'Everyday money',
        amount: 6200,
        category: 'salary',
        currency: currency,
        date: today,
      ),
      Income(
        description: 'Savings',
        amount: 10000,
        category: 'salary',
        currency: currency,
        date: today,
        purpose: IncomePurpose.savings,
      ),
      if (paid)
        Expense(
          description: 'Rent',
          amount: 2000,
          category: ExpenseCategory.other,
          currency: currency,
          date: today,
        ),
    ], today);
    final forecast = SpendingForecast(snapshot, [if (!paid) rent], today);
    final cost = cheaper ? 390000 : 450000;
    final left = forecast.after(cost) - forecast.bills;
    String amount(int n) => planMoney(currency, n);
    final theme = Theme.of(context);
    Widget line(String label, int n) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 12,
        children: [
          Text(label),
          Text(amount(n), style: theme.textTheme.titleMedium),
        ],
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: AppSpacing.screenPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Can you cover rent?', style: theme.textTheme.headlineSmall),
            const SizedBox(height: 8),
            const Text(
              'Practice with sample money. Nothing here changes your records.',
            ),
            const SizedBox(height: 16),
            line('Everyday money', snapshot.everyday),
            line('Protected savings', snapshot.protected),
            line('Rent still due', forecast.bills),
            const Divider(),
            const Text('Choose a price for headphones'),
            Wrap(
              spacing: 8,
              children: [
                for (final price in [450000, 390000])
                  ChoiceChip(
                    label: Text(amount(price)),
                    selected: price == cost,
                    onSelected: (_) =>
                        setState(() => cheaper = price == 390000),
                  ),
              ],
            ),
            Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  left < 0
                      ? '${amount(-left)} short after rent'
                      : '${amount(left)} left after rent',
                  style: theme.textTheme.titleLarge,
                ),
              ),
            ),
            Text(
              paid
                  ? 'Rent is already in spending. The planner no longer sets it aside.'
                  : 'Try paying rent. Watch the bill and your everyday balance change together.',
            ),
            AppButton.tertiary(
              label: paid ? 'Undo rent payment' : 'Pay rent in this example',
              onPressed: () => setState(() => paid = !paid),
            ),
            AppButton.primary(
              label: 'Done',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}
