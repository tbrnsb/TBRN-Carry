import 'currency.dart';

enum IncomePurpose { later, plan, savings, investing }

enum CoverSource { unallocated, category, savings }

/// Funding lives on the same Hive row as the purchase. Removing or restoring
/// a receipt also removes or restores its transfer, with no second write.
class ExpenseCover {
  const ExpenseCover(
    this.source,
    this.minor, [
    this.from,
    this.unallocated = 0,
  ]);
  final CoverSource source;
  final int minor, unallocated;
  int get draw => minor - unallocated;
  final String? from;
  Map<String, dynamic> toJson() => {
    'source': source.name,
    'minor': minor,
    'from': from,
    'unallocated': unallocated,
  };
  factory ExpenseCover.fromJson(Map row, int amount) {
    final source = CoverSource.values.byName(row['source']);
    final minor = row['minor'] as int;
    final from = row['from'] as String?;
    final free = row['unallocated'] as int? ?? 0;
    if (free < 0 ||
        free >= minor ||
        minor < 1 ||
        minor > amount ||
        minor > maxMoneyMinorUnits ||
        (source == CoverSource.unallocated
            ? from != null
            : from == null || from.isEmpty)) {
      throw const FormatException('Invalid purchase funding');
    }
    return ExpenseCover(source, minor, from, free);
  }
}
