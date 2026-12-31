import '../schedules_screen.dart';

import 'package:flutter/material.dart';

import 'package:daily_companion/services/app_haptics.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/tutorial/tutorial_controller.dart';
import 'package:daily_companion/tutorial/tutorial_target.dart';

import 'add_expense_sheet.dart';
import 'income_detail_screen.dart';

/// The single entry point for recording a transaction.
///
/// The user has to pick a direction first, because expenses and income are
/// different records with different fields: an expense carries a category, a
/// place, a journey and a checkpoint flow, while income carries a centralised
/// [IncomeCategory] and nothing else. Presenting one blank form for both meant
/// income could not be created from the UI at all.
///
/// Callers should use this rather than reaching for [AddExpenseSheet] or
/// [IncomeEditSheet] directly, so the choice stays explicit.
class AddTransactionSheet {
  const AddTransactionSheet._();

  /// Shows the Expense / Income chooser, then opens the sheet for the choice.
  ///
  /// Returns the id of a NEWLY saved expense, so the caller can print that row
  /// into its list. Income and a cancelled sheet return null: income has its
  /// own screen and the Transactions ledger does not show it as a new expense row.
  ///
  /// [initialJourneyId] is applied to a new expense; income has no journey
  /// field, so it is ignored on that path.
  static Future<String?> show(
    BuildContext context, {
    String? initialJourneyId,
  }) async {
    final choice = await showModalBottomSheet<_TransactionChoice>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => _AddTransactionChooser(
        onSelected: (choice) => Navigator.of(sheetContext).pop(choice),
      ),
    );
    if (!context.mounted) return null;
    switch (choice) {
      case _TransactionChoice.expense:
        // Only while the tour is ON the save step. The controller exists above
        // every screen, so an unguarded read would prefill every real expense
        // form with the practice coffee.
        final tutorial = TutorialController.maybeOf(context);
        return AddExpenseSheet.show(
          context,
          initialJourneyId: initialJourneyId,
          practicePrefill: tutorial?.currentStep?.id == 'money.save'
              ? tutorial?.expensePrefillForStep('money.save')
              : null,
        );
      case _TransactionChoice.income:
        await IncomeEditSheet.show(context: context);
        return null;
      case null:
        return null;
    }
  }

  /// Opens the expense form directly, skipping the "money out or in?" chooser.
  ///
  /// The home-screen Add action says "add expense"; asking the question again
  /// would be a second decision after a tap that already made it.
  static Future<String?> showExpense(BuildContext context) {
    return AddExpenseSheet.show(context);
  }
}

enum _TransactionChoice { expense, income }

class _AddTransactionChooser extends StatelessWidget {
  const _AddTransactionChooser({required this.onSelected});

  final ValueChanged<_TransactionChoice> onSelected;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final tokens = AppTokens.of(context);

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Add transaction', style: textTheme.headlineSmall),
            ),
            const PendingDebts(),
            const SizedBox(height: AppSpacing.sm),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TutorialTarget(
                    name: 'expense.out',
                    child: _TypeOption(
                      key: const ValueKey('add-transaction-out'),
                      sign: '-',
                      icon: Icons.remove_rounded,
                      label: 'Money out',
                      subtext: 'Expense',
                      tone: tokens.expense,
                      onTap: () {
                        TutorialController.maybeOf(context)
                            ?.signal('money.expenseChosen');
                        onSelected(_TransactionChoice.expense);
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TypeOption(
                    key: const ValueKey('add-transaction-in'),
                    sign: '+',
                    icon: Icons.add_rounded,
                    label: 'Money in',
                    subtext: 'Income',
                    tone: tokens.income,
                    onTap: () => onSelected(_TransactionChoice.income),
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

class _TypeOption extends StatelessWidget {
  const _TypeOption({
    super.key,
    required this.sign,
    required this.icon,
    required this.label,
    required this.subtext,
    required this.tone,
    required this.onTap,
  });

  final String sign;
  final IconData icon;
  final String label;
  final String subtext;
  final Color tone;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Semantics(
      button: true,
      label: '$label. $subtext',
      excludeSemantics: true,
      onTap: _activate,
      child: Material(
        color: Color.alphaBlend(tone.withValues(alpha: .09), scheme.surface),
        borderRadius: AppRadii.controlRadius,
        child: InkWell(
          borderRadius: AppRadii.controlRadius,
          onTap: _activate,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 6),
            child: Column(
              children: [
                CircleAvatar(
                  key: ValueKey('add-transaction-sign-$sign'),
                  backgroundColor: tone.withValues(alpha: .14),
                  foregroundColor: tone,
                  radius: 22,
                  child: Icon(icon),
                ),
                const SizedBox(height: 9),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                Text(
                  subtext,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _activate() {
    AppHaptics.select();
    onTap();
  }
}
