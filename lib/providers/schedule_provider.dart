import 'package:flutter/foundation.dart';

import '../models/index.dart';
import '../models/schedule.dart';
import '../models/payment_purpose.dart';
import '../services/storage_service.dart';

import '../utils/civil_calendar.dart';
import 'transaction_provider.dart';

class ScheduleProvider extends ChangeNotifier {
  ScheduleProvider(this.storage) {
    reload();
  }
  final StorageService storage;
  final _items = <String, Schedule>{};
  bool _busy = false;
  Iterable<Schedule> get schedules => _items.values;

  // Reuse the last few date ranges while a user selects days, scrolls
  // through the agenda or revisits a month. Never retain large histories.
  final _windows = <(DateTime?, DateTime), List<Occurrence>>{};
  List<Occurrence>? _pending;
  List<Occurrence> get pendingDebts => _pending ??= _collectDebts();

  List<Occurrence> _collectDebts() {
    final rows = [
      for (final s in schedules)
        if (s.debt && !s.cancelled && !s.paused && !s.occurrence(0).handled)
          s.occurrence(0),
    ];
    rows.sort((a, b) => a.due.compareTo(b.due));
    return List.unmodifiable(rows);
  }

  int generation = 0;
  void reload() {
    generation++;
    _pending = null;
    _windows.clear();
    _items
      ..clear()
      ..addAll(storage.reconciledSchedules());
    notifyListeners();
  }

  List<Occurrence> between(DateTime? first, DateTime last) {
    final key = (first, last);
    final cached = _windows[key];
    if (cached != null) return cached;
    final list = [
      for (final schedule in schedules)
        for (final item in schedule.through(last))
          if (first == null || !item.due.isBefore(first)) item,
    ];
    list.sort((a, b) => a.due.compareTo(b.due));
    if (list.length > 512) return List<Occurrence>.unmodifiable(list);
    if (_windows.length >= 3) _windows.remove(_windows.keys.first);
    return _windows[key] = List<Occurrence>.unmodifiable(list);
  }

  Future<void> _mutate(
    Schedule? previous,
    Future<Schedule> Function() make,
  ) async {
    if (_busy ||
        (previous != null && !identical(previous, _items[previous.id]))) {
      throw StateError('Schedule changed');
    }
    _busy = true;
    try {
      final s = await make();
      if (!identical(previous, _items[s.id])) {
        throw StateError('Schedule changed');
      }
      try {
        await storage.saveSchedule(s);
      } catch (_) {
        reload();
        rethrow;
      }
      _items[s.id] = s;
      _pending = null;
      _windows.clear();
      notifyListeners();
    } finally {
      _busy = false;
    }
  }

  Future<void> add(Schedule s) => _mutate(null, () async => s);
  Future<void> pause(Schedule s, bool value, {DateTime? now}) =>
      _mutate(s, () async {
        final day = dayOnly(now ?? DateTime.now());
        if (s.cancelled || s.paused == value) {
          throw StateError('Schedule changed');
        }
        if (value) return s.update(paused: true, stop: day);
        final resumed = s.update(paused: false);
        final changes = Map.of(s.changes);
        for (final item in resumed.through(shiftDay(day, -1))) {
          if (!item.handled && !item.due.isBefore(s.stoppedFrom!)) {
            changes[item.slot] = OccurrenceChange(
              due: item.due,
              minor: item.minor,
              skipped: true,
            );
          }
        }
        return resumed.update(changes: changes);
      });
  Future<void> cancel(Schedule s, {DateTime? now}) => _mutate(
    s,
    () async => s.update(
      paused: false,
      cancelled: true,
      stop: s.stoppedFrom ?? dayOnly(now ?? DateTime.now()),
    ),
  );

  Schedule _changed(Occurrence item, OccurrenceChange change) => item.schedule
      .update(changes: {...item.schedule.changes, item.slot: change});
  Future<void> change(
    Occurrence item, {
    DateTime? postpone,
    int? minor,
    bool skip = false,
    bool dismiss = false,
  }) => _mutate(item.schedule, () async {
    if (item.handled ||
        !item.schedule.isVisible(item) ||
        (postpone != null && item.schedule.stoppedFrom != null) ||
        (postpone != null && !postpone.isAfter(item.due)) ||
        (minor != null && minor < 1)) {
      throw StateError('Invalid change');
    }
    return _changed(
      item,
      OccurrenceChange(
        due: postpone ?? item.due,
        minor: minor ?? item.minor,
        skipped: skip,
        dismissed: dismiss || (postpone == null && item.change.dismissed),
      ),
    );
  });

  List<Transaction> matches(Occurrence item, TransactionProvider ledger) {
    final used = {
      for (final s in schedules)
        for (final change in s.changes.values) change.payment,
    };
    return transactionsNewestFirst(
      ledger
          .allLiveMyLedgerTransactions()
          .where(
            (t) =>
                t.isIncome == item.schedule.payday &&
                !t.isArchived &&
                !t.isDeleted &&
                (t.currency ?? ledger.currency) == item.schedule.currency &&
                t.amountInMinorUnits == item.minor &&
                !t.date.isAfter(DateTime.now()) &&
                !used.contains(t.id) &&
                !t.id.startsWith('schedule-'),
          )
          .toList(),
    );
  }

  Future<void> pay(
    Occurrence item,
    TransactionProvider ledger, {
    String? link,
    ExpenseCover? cover,
  }) => _mutate(item.schedule, () async {
    final s = item.schedule;
    if (!s.isVisible(item) ||
        item.handled ||
        (s.end != null && s.original(item.slot).isAfter(s.end!))) {
      throw StateError('Unavailable payment');
    }
    if (storage.containsTransaction(item.key)) {
      link = item.key;
    } else if (link != null) {
      if (!matches(item, ledger).any((t) => t.id == link)) {
        throw StateError('Payment unavailable');
      }
    } else {
      // Record at confirmation, including early or late payments. No
      // scheduled date is ever written as a future ledger timestamp.
      final row = item.transaction(DateTime.now());
      final written = await ledger.addTransactionsInBulk([
        row is Expense ? row.copyWith(cover: cover) : row,
      ]);
      if (written.isEmpty && !storage.containsTransaction(item.key)) {
        throw StateError('Payment failed');
      }
    }
    return _changed(
      item,
      OccurrenceChange(
        payment: link ?? item.key,
        due: item.due,
        minor: item.minor,
      ),
    );
  });
}
