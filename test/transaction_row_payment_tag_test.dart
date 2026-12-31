import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

Expense _expense(PaymentMethod? method) {
  return Expense(
    amount: 120,
    category: ExpenseCategory.food,
    description: 'Lunch',
    paymentMethod: method,
    date: DateTime(2024, 5, 4, 18),
  );
}

Future<void> _pumpRow(WidgetTester tester, Expense expense) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: TransactionRow(
          transaction: expense,
          currencySymbol: 'Rs. ',
          title: 'Lunch',
          meta: 'Food, 6:00 PM, Home',
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets('an online row ends its meta line with Online', (tester) async {
    await _pumpRow(tester, _expense(PaymentMethod.online));

    expect(find.text('Food, 6:00 PM, Home, Online'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cash row says nothing about how it was paid', (tester) async {
    await _pumpRow(tester, _expense(PaymentMethod.cash));

    expect(find.text('Food, 6:00 PM, Home'), findsOneWidget);
    expect(find.textContaining('Online'), findsNothing);
    expect(find.textContaining('Cash'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a row with no method says nothing either', (tester) async {
    await _pumpRow(tester, _expense(null));

    expect(find.text('Food, 6:00 PM, Home'), findsOneWidget);
    expect(find.textContaining('Online'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
