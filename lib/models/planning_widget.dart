import 'index.dart';
import 'money_plan.dart';
import 'purchase_planning.dart';
import 'schedule.dart';

/// A launcher projection of the same ledger and bill totals used by Money plan.
/// No private amounts, names or bill descriptions leave the app in hidden mode.
Map<String, Object> planningWidget({
  required MoneySnapshot money,
  required Iterable<Schedule> schedules,
  required DateTime now,
  required bool hidden,
  String? pinned,
}) {
  if (hidden) return const {};
  final forecast = SpendingForecast(money, schedules, now);
  final unit = money.plan.currency;
  final categories = money.categories.entries.toList();
  categories.sort((a, b) {
    if (a.key == b.key) return 0;
    if (a.key == pinned) return -1;
    if (b.key == pinned) return 1;
    return b.value.spent.compareTo(a.value.spent);
  });
  final available = categories.fold(0, (n, e) => n + e.value.available);
  final spent = categories.fold(0, (n, e) => n + e.value.spent);
  return {
    'everyday': unit.fromMinorUnits(money.everyday),
    'unit': unit.code,
    'until': money.window.end.toIso8601String().substring(0, 10),
    'bills': unit.fromMinorUnits(forecast.bills),
    'savings': unit.fromMinorUnits(money.protected),
    'used': available > 0 ? (100 * spent / available).round() : -1,
    'categories': [
      for (final e in categories.take(4))
        {
          'name': CategoryRegistry.metaById(e.key)?.name ?? e.key,
          'left': unit.fromMinorUnits(e.value.left),
        },
    ],
  };
}
