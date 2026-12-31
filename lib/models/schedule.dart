import 'package:uuid/uuid.dart';

import '../utils/civil_calendar.dart';
import 'index.dart';

enum RepeatUnit { day, week, month, year }

/// Exceptions belong to the original slot, even when the due date moves.
class OccurrenceChange {
  const OccurrenceChange({
    this.due,
    this.minor,
    this.payment,
    this.skipped = false,
    this.dismissed = false,
  });
  final DateTime? due;
  final int? minor;
  final String? payment;
  final bool skipped, dismissed;
  Map<String, dynamic> toJson() => {
    if (due != null) 'due': due!.toIso8601String(),
    if (minor != null) 'minor': minor,
    if (payment != null) 'payment': payment,
    if (skipped) 'skipped': true,
    if (dismissed) 'dismissed': true,
  };
  factory OccurrenceChange.read(Map row) {
    final minor = row['minor'] as int?;
    final payment = row['payment'] as String?;
    if ((minor != null && minor <= 0) ||
        (payment != null && (payment.isEmpty || row['skipped'] == true))) {
      throw const FormatException('Invalid payment');
    }
    return OccurrenceChange(
      due: row['due'] == null ? null : _day(row['due']),
      minor: minor,
      payment: payment,
      skipped: row['skipped'] as bool? ?? false,
      dismissed: row['dismissed'] as bool? ?? false,
    );
  }
}

DateTime _day(String value) {
  final d = DateTime.parse(value);
  if (!CivilCalendar.supported(d) ||
      d != dayOnly(d) ||
      d.toIso8601String() != value) {
    throw const FormatException('Invalid schedule date');
  }
  return d;
}

class Schedule {
  Schedule({
    String? id,
    required this.name,
    required this.first,
    required this.minor,
    required this.currency,
    this.unit = RepeatUnit.month,
    this.every = 1,
    this.calendar = CivilCalendar.ad,
    this.categoryId = 'other',
    this.method = PaymentMethod.online,
    this.leadDays,
    this.end,
    this.payday = false,
    this.debt = false,
    this.paused = false,
    this.stoppedFrom,
    this.cancelled = false,
    this.changes = const {},
  }) : id = id ?? const Uuid().v4() {
    if (debt && (end != first || changes.keys.any((slot) => slot != 0))) {
      throw const FormatException('Debts have one due date.');
    }
    if ((paused || cancelled) != (stoppedFrom != null) ||
        (paused && cancelled)) {
      throw const FormatException('Invalid pause');
    }
    if (this.id.isEmpty ||
        this.id.length > 120 ||
        name.trim().isEmpty ||
        categoryId.isEmpty ||
        minor <= 0 ||
        minor > maxMoneyMinorUnits ||
        every < 1 ||
        every > 365 ||
        !CivilCalendar.supported(first) ||
        first != dayOnly(first) ||
        (end != null &&
            (end!.isBefore(first) ||
                end != dayOnly(end!) ||
                !CivilCalendar.supported(end!))) ||
        (leadDays != null && (leadDays! < 0 || leadDays! > 365))) {
      throw const FormatException('Invalid schedule');
    }
    for (final e in changes.entries) {
      final due = e.value.due;
      final amount = e.value.minor ?? minor;
      if (e.key < 0 ||
          e.key > 110000 ||
          amount < 1 ||
          amount > maxMoneyMinorUnits ||
          !CivilCalendar.supported(original(e.key)) ||
          (end != null && original(e.key).isAfter(end!)) ||
          (due != null &&
              (!CivilCalendar.supported(due) ||
                  due != dayOnly(due) ||
                  due.isBefore(original(e.key))))) {
        throw const FormatException('Invalid occurrence');
      }
    }
  }
  final String id, name, categoryId;
  final DateTime first;
  final DateTime? end, stoppedFrom;
  final int minor, every;
  final int? leadDays;
  final Currency currency;
  final CivilCalendar calendar;
  final RepeatUnit unit;
  final PaymentMethod method;
  final bool payday, paused, cancelled, debt;
  final Map<int, OccurrenceChange> changes;

  DateTime original(int slot) {
    final n = slot * every;
    if (unit == RepeatUnit.day || unit == RepeatUnit.week) {
      return shiftDay(first, n * (unit == RepeatUnit.week ? 7 : 1));
    }
    final months = n * (unit == RepeatUnit.year ? 12 : 1);
    if (first.year + months ~/ 12 > 2191) return DateTime(2192);
    return calendar.addMonths(first, months);
  }

  Occurrence occurrence(int slot) =>
      Occurrence(this, slot, changes[slot] ?? const OccurrenceChange());
  Iterable<Occurrence> through(DateTime last) sync* {
    for (var i = 0; ; i++) {
      final day = original(i);
      if (day.isAfter(last) ||
          (end != null && day.isAfter(end!)) ||
          !CivilCalendar.supported(day)) {
        break;
      }
      final item = occurrence(i);
      if (!item.due.isAfter(last) && isVisible(item)) yield item;
    }
  }

  bool isVisible(Occurrence item) =>
      item.handled || stoppedFrom == null || item.due.isBefore(stoppedFrom!);
  Schedule update({
    bool? paused,
    bool? cancelled,
    DateTime? stop,
    Map<int, OccurrenceChange>? changes,
  }) => Schedule(
    stoppedFrom: paused == false && cancelled != true
        ? null
        : stop ?? stoppedFrom,
    id: id,
    name: name,
    first: first,
    minor: minor,
    currency: currency,
    unit: unit,
    every: every,
    calendar: calendar,
    categoryId: categoryId,
    method: method,
    leadDays: leadDays,
    end: end,
    payday: payday,
    debt: debt,
    paused: paused ?? this.paused,
    cancelled: cancelled ?? this.cancelled,
    changes: changes ?? this.changes,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'first': first.toIso8601String(),
    'minor': minor,
    'currency': currency.code,
    'unit': unit.name,
    'every': every,
    'calendar': calendar.name,
    'category': categoryId,
    'method': method.name,
    'lead': leadDays,
    'end': end?.toIso8601String(),
    'payday': payday,
    if (debt) 'debt': true,
    'paused': paused,
    'cancelled': cancelled,
    'stop': stoppedFrom?.toIso8601String(),
    'changes': {
      for (final e in changes.entries) e.key.toString(): e.value.toJson(),
    },
  };
  factory Schedule.fromJson(Map row) => Schedule(
    id: row['id'] as String,
    name: row['name'],
    first: _day(row['first']),
    minor: row['minor'],
    currency: CurrencyX.fromCode(row['currency'])!,
    unit: RepeatUnit.values.byName(row['unit']),
    every: row['every'],
    calendar: CivilCalendar.values.byName(row['calendar']),
    categoryId: row['category'],
    method: PaymentMethod.values.byName(row['method']),
    leadDays: row['lead'],
    end: row['end'] == null ? null : _day(row['end']),
    payday: row['payday'],
    debt: row['debt'] as bool? ?? false,
    paused: row['paused'],
    cancelled: row['cancelled'],
    stoppedFrom: row['stop'] == null ? null : _day(row['stop']),
    changes: {
      for (final e in (row['changes'] as Map).entries)
        int.parse(e.key): OccurrenceChange.read(e.value),
    },
  );
}

class Occurrence {
  const Occurrence(this.schedule, this.slot, this.change);
  final Schedule schedule;
  final int slot;
  final OccurrenceChange change;
  String get key => 'schedule-${schedule.id}-$slot';
  DateTime get due => change.due ?? schedule.original(slot);
  int get minor => change.minor ?? schedule.minor;
  bool get handled => change.skipped || change.payment != null;
  DateTime? get remindAt {
    final days = schedule.leadDays;
    if (days == null ||
        change.dismissed ||
        handled ||
        schedule.paused ||
        schedule.cancelled) {
      return null;
    }
    return DateTime(due.year, due.month, due.day - days, 9);
  }

  String status(DateTime now) {
    if (change.skipped) return 'Skipped';
    if (change.payment != null) return schedule.payday ? 'Received' : 'Paid';
    if (schedule.debt) {
      return due.isBefore(dayOnly(now))
          ? 'Overdue'
          : schedule.payday
          ? 'To collect'
          : 'To repay';
    }
    if (due.isBefore(dayOnly(now))) {
      return schedule.payday ? 'Expected earlier' : 'Overdue';
    }
    if (due == dayOnly(now)) return schedule.payday ? 'Payday' : 'Due today';
    return schedule.payday ? 'Expected payday' : 'Upcoming';
  }

  Transaction transaction(DateTime now) {
    final s = schedule;
    final amount = s.currency.fromMinorUnits(minor);
    if (s.payday) {
      return Income(
        id: key,
        amount: amount,
        amountInMinorUnits: minor,
        currency: s.currency,
        category: s.debt ? 'other' : 'salary',
        description: s.name,
        date: now,
        paymentMethod: s.method,
      );
    }
    final custom = CategoryRegistry.customById(s.categoryId);
    final builtIn = ExpenseCategory.values
        .where((e) => e.name == s.categoryId)
        .firstOrNull;
    return Expense(
      id: key,
      amount: amount,
      amountInMinorUnits: minor,
      currency: s.currency,
      category: builtIn ?? ExpenseCategory.other,
      customCategoryId: custom?.id,
      customCategoryName: custom?.name,
      description: s.name,
      date: now,
      paymentMethod: s.method,
    );
  }
}
