import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/utils/iterable_ext.dart';

import 'add_expense_sheet.dart';
import 'transaction_detail_view.dart';

class ExpenseDetailScreen extends StatelessWidget {
  const ExpenseDetailScreen({super.key, required this.expense});

  final Expense expense;

  @override
  Widget build(BuildContext context) {
    // Selected rather than watched: this screen draws ONE expense, so watching
    // the provider rebuilt it whenever any other transaction in the app moved.
    final current =
        context.select<TransactionProvider, Expense?>(
          (p) => p
              .allLiveTransactions()
              .where((t) => t.id == expense.id)
              .whereType<Expense>()
              .firstOrNull,
        ) ??
        expense;

    return Scaffold(
      appBar: AppBar(title: const Text('Transaction')),
      body: TransactionDetailView(
        transaction: current,
        onEdit: () => AddExpenseSheet.show(context, existing: current),
      ),
    );
  }
}
