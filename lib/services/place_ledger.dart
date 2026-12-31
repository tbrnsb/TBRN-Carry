import 'package:daily_companion/models/index.dart';

/// What one saved place has on its ledger.
///
/// [count] is every live transaction filed against the place, both directions.
/// [spent] is only the expenses and [income] only the income, so the row can
/// say which direction dominates instead of calling money arriving at the place
/// money spent there. [lastDate] is the latest transaction date, which is when
/// the place was last used rather than when the row happened to be created.
class PlaceLedgerStat {
  const PlaceLedgerStat({
    required this.count,
    required this.spent,
    required this.income,
    required this.lastDate,
  });

  final int count;
  final double spent;
  final double income;
  final DateTime? lastDate;
}

/// Folds every transaction into one stat per saved place, in a single pass.
///
/// Rows that are deleted, or that carry no `locationId`, are skipped: the
/// `locationId` is the stored saved-place id and is the only link a row has to
/// a place. A row with coordinates but no id is not tied to any place and is
/// never matched by radius here.
Map<String, PlaceLedgerStat> buildPlaceLedger(Iterable<Transaction> rows) {
  final ledger = <String, PlaceLedgerStat>{};

  for (final row in rows) {
    if (row.isDeleted) continue;
    final placeId = row.locationId;
    if (placeId == null) continue;

    final current = ledger[placeId];
    final date = row.date;
    final last = current?.lastDate;
    ledger[placeId] = PlaceLedgerStat(
      count: (current?.count ?? 0) + 1,
      spent: (current?.spent ?? 0) + (row.isExpense ? row.amount : 0),
      income: (current?.income ?? 0) + (row.isIncome ? row.amount : 0),
      lastDate: last == null || date.isAfter(last) ? date : last,
    );
  }

  return ledger;
}
