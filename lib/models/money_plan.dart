import 'dart:math' as math;

import '../utils/civil_calendar.dart';
import 'index.dart';
import 'payment_purpose.dart';

const savingsPot = 'savings';
const investmentPot = 'investing';

/// The change to usable savings on a given day. A null receipt denotes a
/// manual deposit or release. All amounts stay in minor currency units.
typedef SavingsMovement = ({
  String pot,
  DateTime date,
  int amount,
  Transaction? receipt,
});

int _money(int n, {bool signed = false}) {
  if (n.abs() > maxMoneyMinorUnits || (!signed && n < 0)) {
    throw const FormatException('Invalid plan amount');
  }
  return n;
}

String _name(String value) {
  if (value.trim().isEmpty) throw const FormatException('Missing plan name');
  return value;
}

DateTime _readDate(String s) {
  final d = DateTime.parse(s);
  if (!CivilCalendar.supported(d) ||
      d != dayOnly(d) ||
      d.toIso8601String() != s) {
    throw const FormatException('Invalid plan date');
  }
  return d;
}

Map<String, int> _amounts(Map rows, {bool signed = false}) => {
  for (final e in rows.entries) _name(e.key): _money(e.value, signed: signed),
};

/// The first target is immutable for later comparisons. Changes to this
/// month's allocation and transfers between categories stay distinct.
class PlanMonth {
  final original = <String, int>{};
  final retired = <String, int>{};
  final targets = <String, int>{};
  final transfers = <String, int>{};
  // Funds still waiting to be divided among a group's categories.
  final groupChanges = <String, int>{};
  bool applied = false;
  void setTarget(String id, int amount) {
    targets[id] = _money(amount);
    original.putIfAbsent(id, () => retired.remove(id) ?? amount);
  }

  void move(String id, int delta) {
    transfers[id] = _money((transfers[id] ?? 0) + delta, signed: true);
  }

  Map<String, dynamic> toJson() => {
    'targets': targets,
    'original': original,
    if (retired.isNotEmpty) 'retired': retired,
    'transfers': transfers,
    if (groupChanges.isNotEmpty) 'groupChanges': groupChanges,
    'applied': applied,
  };
  PlanMonth();
  factory PlanMonth.read(Map row) {
    final m = PlanMonth()
      ..original.addAll(_amounts(row['original']))
      ..retired.addAll(_amounts(row['retired'] ?? const {}))
      ..targets.addAll(_amounts(row['targets']))
      ..transfers.addAll(_amounts(row['transfers'], signed: true))
      ..groupChanges.addAll(
        _amounts(row['groupChanges'] ?? const {}, signed: true),
      )
      ..applied = row['applied'] as bool;
    if (m.targets.length != m.original.length ||
        !m.targets.keys.every(m.original.containsKey)) {
      throw const FormatException('Missing original targets');
    }
    return m;
  }
}

class SavingPot {
  const SavingPot(this.name, {this.base = 0, this.target, this.deadline});
  final String name;
  // Manual deposits minus releases. Income allocations and receipt-linked
  // draws are read from the live ledger and never copied into this value.
  final int base;
  final int? target;
  final DateTime? deadline;
  SavingPot adjust(int by) => SavingPot(
    name,
    base: _money(base + by, signed: true),
    target: target,
    deadline: deadline,
  );
  int? monthly(int balance, DateTime today) {
    if (target == null || deadline == null) return null;
    var count = 1;
    var end = BudgetCalendar.current.window(today).end;
    while (!end.isAfter(deadline!)) {
      count++;
      end = BudgetCalendar.current.window(end).end;
    }
    return (math.max<int>(0, target! - balance) + count - 1) ~/ count;
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'base': base,
    'target': target,
    'deadline': deadline?.toIso8601String(),
  };
  factory SavingPot.read(Map row) => SavingPot(
    _name(row['name']),
    base: _money(row['base'], signed: true),
    target: row['target'] == null ? null : _money(row['target']),
    deadline: row['deadline'] == null ? null : _readDate(row['deadline']),
  );
}

class PrincipalEntry {
  const PrincipalEntry(this.date, this.amount, this.method, this.note);
  final DateTime date;
  final int amount;
  final PaymentMethod method;
  final String note;
  Map<String, dynamic> toJson() => {
    'date': date.toIso8601String(),
    'amount': amount,
    'method': method.name,
    'note': note,
  };
  factory PrincipalEntry.read(Map row) => PrincipalEntry(
    _readDate(row['date']),
    _money(row['amount'], signed: true),
    PaymentMethod.values.byName(row['method']),
    row['note'],
  );
}

/// Saving a quote has no effect on cash or allocations.
class PurchaseIdea {
  const PurchaseIdea(
    this.id,
    this.name,
    this.minor, {
    this.review,
    this.categoryId,
  });

  /// A preference only. Never reserves funds or bypasses the expense review.
  final String? categoryId;
  final String id, name;
  final int minor;
  final DateTime? review;
  String get receiptId => 'purchase-$id';
  Map<String, dynamic> toJson() => {
    'name': name,
    'minor': minor,
    if (review != null) 'review': review!.toIso8601String(),
    if (categoryId != null) 'categoryId': categoryId,
  };
  factory PurchaseIdea.read(String id, Map row) {
    final n = _money(row['minor']);
    if (n == 0) throw const FormatException('Invalid purchase amount');
    return PurchaseIdea(
      _name(id),
      _name(row['name']),
      n,
      review: row['review'] == null ? null : _readDate(row['review']),
      categoryId: row['categoryId'] == null ? null : _name(row['categoryId']),
    );
  }
}

/// One local record per currency. Map insertion order is the user's order.
/// Each group holds undivided funds plus the balances of its categories.
class MoneyPlan {
  MoneyPlan(this.currency);
  final Currency currency;
  int revision = 0;
  bool budgeting = false, showDaily = false;
  final ideas = <String, PurchaseIdea>{};
  void makeGoal(String id, {DateTime? deadline}) {
    final idea = ideas[id];
    if (idea == null) throw StateError('Reopen this purchase.');
    if (pots.containsKey(idea.receiptId) ||
        pots.values.any(
          (p) => p.name.toLowerCase() == idea.name.toLowerCase(),
        )) {
      throw StateError('A pot already has that name. Rename the idea first.');
    }
    pots[idea.receiptId] = SavingPot(
      idea.name,
      target: idea.minor,
      deadline: deadline,
    );
    ideas.remove(id);
  }

  // Older backups need a group ID for every planned category. This is
  // storage for categories the user hasn't put into a named group.
  static const standaloneGroup = 'money-plan-standalone-v1';
  bool get hasNamedGroups => groups.keys.any((id) => id != standaloneGroup);

  final groups = <String, String>{};
  final membership = <String, String>{};
  // Only manual changes need dates. Income and purchase draws have their own.
  // Old pot balances have no date, so we never charge them to a new month.
  final savingChanges = <DateTime, Map<String, int>>{};

  /// The stored base includes all dated manual changes and any older,
  /// undated balance. Reverse later changes to reconstruct an earlier cutoff.
  Map<String, int> manualBalancesBefore(DateTime cutoff) {
    final result = {for (final e in pots.entries) e.key: e.value.base};
    for (final day in savingChanges.entries) {
      if (day.key.isBefore(cutoff)) continue;
      for (final e in day.value.entries) {
        result[e.key] = result[e.key]! - e.value;
      }
    }
    return result;
  }

  // The receipt, Overview and widgets only need one pass and a pair of
  // balances per pot. Only detailed reports request individual records.
  ({Map<String, int> opening, Map<String, int> delta}) _savingsInterval(
    DateWindow window,
    Iterable<Transaction> personalLedger,
    Currency fallback, {
    List<SavingsMovement>? changes,
  }) {
    final balances = manualBalancesBefore(window.start);
    final delta = <String, int>{};
    for (final day in savingChanges.entries) {
      if (day.key.isBefore(window.start) || !day.key.isBefore(window.end)) {
        continue;
      }
      for (final move in day.value.entries) {
        delta[move.key] = (delta[move.key] ?? 0) + move.value;
        changes?.add((
          pot: move.key,
          date: day.key,
          amount: move.value,
          receipt: null,
        ));
      }
    }
    for (final t in personalLedger) {
      if (t.isArchived ||
          t.isDeleted ||
          t.currencyOr(fallback) != currency ||
          !t.date.isBefore(window.end)) {
        continue;
      }
      final String pot;
      final int amount;
      if (t is Income && t.savingsAmount != 0) {
        pot = savingsPot;
        amount = t.savingsAmount;
      } else if (t is Expense &&
          t.cover?.source == CoverSource.savings &&
          t.cover?.from != investmentPot) {
        pot = t.cover!.from!;
        amount = -t.cover!.draw;
      } else {
        continue;
      }
      if (t.date.isBefore(window.start)) {
        balances[pot] = (balances[pot] ?? 0) + amount;
      } else {
        delta[pot] = (delta[pot] ?? 0) + amount;
        changes?.add((pot: pot, date: t.date, amount: amount, receipt: t));
      }
    }
    return (opening: balances, delta: delta);
  }

  /// Pass the whole personal ledger, including earlier months. A release
  /// can only return money that was actually protected. For example,
  /// archiving a salary after spending its savings must not make the
  /// original purchase appear free. Keep the deficit in MoneySnapshot so
  /// restoring the salary repairs it without rewriting either record.
  Iterable<SavingsMovement> savingsMovements(
    DateWindow window,
    Iterable<Transaction> personalLedger,
    Currency fallback,
  ) sync* {
    final changes = <SavingsMovement>[];
    final balances = _savingsInterval(
      window,
      personalLedger,
      fallback,
      changes: changes,
    ).opening;
    // Manual transfers are dated to a day, so credit that day's deposits
    // before releases. Ties must be independent of database iteration order.
    changes.sort((a, b) {
      final byDay = dayOnly(a.date.toLocal())
          .compareTo(dayOnly(b.date.toLocal()));
      if (byDay != 0) return byDay;
      final bySign = b.amount.sign.compareTo(a.amount.sign);
      if (bySign != 0) return bySign;
      final byTime = a.date.compareTo(b.date);
      if (byTime != 0) return byTime;
      return (a.receipt?.id ?? '').compareTo(b.receipt?.id ?? '');
    });
    for (final move in changes) {
      final before = balances[move.pot] ?? 0;
      final after = before + move.amount;
      balances[move.pot] = after;
      final effective = math.max<int>(0, after) - math.max<int>(0, before);
      if (effective != 0) {
        yield (
          pot: move.pot,
          date: move.date,
          amount: effective,
          receipt: move.receipt,
        );
      }
    }
  }

  int savedDuring(
    DateWindow window,
    Iterable<Transaction> personalLedger,
    Currency fallback,
  ) {
    final (:opening, :delta) = _savingsInterval(
      window,
      personalLedger,
      fallback,
    );
    var net = 0;
    for (final e in delta.entries) {
      final before = opening[e.key] ?? 0;
      net += math.max<int>(0, before + e.value) - math.max<int>(0, before);
    }
    return net;
  }

  void adjustSavings(String id, int amount, DateTime date) {
    final pot = pots[id];
    if (pot == null || id == investmentPot) {
      throw StateError('Choose a savings pot.');
    }
    final day = dayOnly(date);
    final amounts = savingChanges[day] ?? <String, int>{};
    final delta = _money((amounts[id] ?? 0) + amount, signed: true);
    pots[id] = pot.adjust(amount);
    amounts[id] = delta;
    if (delta == 0) amounts.remove(id);
    if (amounts.isEmpty) {
      savingChanges.remove(day);
    } else {
      savingChanges[day] = amounts;
    }
  }

  int groupAvailable(String group, DateTime start) => months.entries
      .where((entry) => !entry.key.isAfter(start))
      .fold<int>(0, (n, entry) => n + (entry.value.groupChanges[group] ?? 0));

  void changeGroup(String group, DateTime start, int delta) {
    if (!groups.containsKey(group)) throw StateError('Choose a group.');
    if (groupAvailable(group, start) + delta < 0) {
      throw StateError('Check the group balance.');
    }
    final changes = month(start).groupChanges;
    changes[group] = _money((changes[group] ?? 0) + delta, signed: true);
    if (changes[group] == 0) changes.remove(group);
  }

  void fundCategory(String id, String group, DateTime start, int amount) {
    if (membership.containsKey(id) && membership[id] != group) {
      throw StateError('That category already belongs to a group.');
    }
    _money(amount);
    assign(id, group, start);
    if (amount == 0) return;
    final m = month(start);
    final use = math.min(amount, groupAvailable(group, start));
    if (use > 0) changeGroup(group, start, -use);
    m.setTarget(id, (m.targets[id] ?? 0) + amount);
  }

  void setAllocation(String id, DateTime start, int target) {
    final group = membership[id];
    if (group == null) throw StateError('Choose a group first.');
    final old = month(start).targets[id] ?? 0;
    if (target > old) {
      fundCategory(id, group, start, target - old);
    } else {
      month(start).setTarget(id, target);
    }
  }

  void removeEmptyGroup(String group, DateTime start) {
    if (membership.containsValue(group) || groupAvailable(group, start) != 0) {
      throw StateError(
        'Move the categories and money out of this group first.',
      );
    }
    groups.remove(group);
    for (final m in months.values) {
      m.groupChanges.remove(group);
    }
  }

  final enrolled = <String, DateTime>{};
  final months = <DateTime, PlanMonth>{};
  // Read only by reports. Removed targets never enter the active balance,
  // even when this category is enrolled again later.
  final pastAllocations = <PastAllocation>[];
  final presets = <String, Map<String, int>>{};
  final pots = <String, SavingPot>{
    savingsPot: const SavingPot('Savings'),
    investmentPot: const SavingPot('Reserved for investing'),
  };
  final principal = <PrincipalEntry>[];
  bool warnNear = true, warnEmpty = true, warnSavings = true;
  int invested({DateTime? before, PaymentMethod? method}) => principal
      .where(
        (p) =>
            (before == null || p.date.isBefore(before)) &&
            (method == null || method == p.method),
      )
      .fold(0, (n, p) => n + p.amount);
  PlanMonth month(DateTime start) => months.putIfAbsent(start, PlanMonth.new);
  void assign(String id, String group, DateTime start) {
    if (!groups.containsKey(group)) throw StateError('Choose a group.');
    membership[id] = group;
    enrolled.putIfAbsent(id, () => start);
  }

  void removeCategory(String id, {DateTime? effectiveMonth}) {
    final from = enrolled[id];
    final until =
        effectiveMonth ?? BudgetCalendar.current.window(DateTime.now()).start;
    if (from != null && until.isAfter(from)) {
      final past = PastAllocation(id, from, until);
      for (final entry in months.entries) {
        if (entry.key.isBefore(from) || !entry.key.isBefore(until)) continue;
        final m = entry.value;
        if (!m.targets.containsKey(id) && !m.transfers.containsKey(id)) {
          continue;
        }
        final row = PlanMonth();
        if (m.targets[id] case final target?) {
          row.setTarget(id, m.original[id] ?? target);
          row.setTarget(id, target);
        }
        if (m.transfers[id] case final amount?) row.move(id, amount);
        past.months[entry.key] = row;
      }
      pastAllocations.add(past);
    }
    membership.remove(id);
    enrolled.remove(id);
    for (final m in months.values) {
      m.targets.remove(id);
      final first = m.original.remove(id);
      if (first != null) m.retired[id] = first;
      m.transfers.remove(id);
    }
    for (final split in presets.values) {
      split.remove(id);
    }
    presets.removeWhere((_, split) => split.isEmpty);
  }

  void reorder(String id, String group, int index) {
    if (!groups.containsKey(group) || !membership.containsKey(id)) {
      throw StateError('Group changed.');
    }
    final rows = membership.entries.where((e) => e.key != id).toList();
    final peers = rows.where((e) => e.value == group).toList();
    final at = index < peers.length
        ? rows.indexOf(peers[index])
        : peers.isEmpty
        ? rows.length
        : rows.indexOf(peers.last) + 1;
    rows.insert(at, MapEntry(id, group));
    membership
      ..clear()
      ..addEntries(rows);
  }

  void reorderGroup(String id, int index) {
    final rows = groups.entries.toList();
    final e = rows.removeAt(rows.indexWhere((e) => e.key == id));
    rows.insert(index, e);
    groups
      ..clear()
      ..addEntries(rows);
  }

  void apply(DateTime start, Map<String, int> split) {
    final m = month(start);
    if (m.applied || m.targets.isNotEmpty) {
      throw StateError(
        'This month already has a plan. Edit individual amounts instead.',
      );
    }
    for (final e in split.entries) {
      if (!membership.containsKey(e.key)) {
        throw StateError('A category has changed.');
      }
      setAllocation(e.key, start, e.value);
    }
    m.applied = true;
  }

  void invest(
    int delta,
    DateTime day,
    PaymentMethod method,
    String note, {
    String? pot,
  }) {
    if (delta == 0 || invested() + delta < 0) {
      throw StateError('Check the principal amount.');
    }
    if (pot != null) {
      if (delta < 0 || !pots.containsKey(pot)) {
        throw StateError('Choose a reserve.');
      }
      pots[pot] = pots[pot]!.adjust(-delta);
    }
    principal.add(
      PrincipalEntry(dayOnly(day), _money(delta, signed: true), method, note),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': currency.code,
    'revision': revision,
    'budgeting': budgeting,
    'showDaily': showDaily,
    'ideas': ideas.map((k, v) => MapEntry(k, v.toJson())),
    'groups': groups,
    if (savingChanges.isNotEmpty)
      'savingChanges': {
        for (final e in savingChanges.entries) e.key.toIso8601String(): e.value,
      },
    'membership': membership,
    if (pastAllocations.isNotEmpty)
      'pastAllocations': [for (final p in pastAllocations) p.toJson()],
    'enrolled': enrolled.map((k, v) => MapEntry(k, v.toIso8601String())),
    'months': {
      for (final e in months.entries) e.key.toIso8601String(): e.value.toJson(),
    },
    'presets': presets,
    'pots': pots.map((k, v) => MapEntry(k, v.toJson())),
    'principal': principal.map((e) => e.toJson()).toList(),
    'near': warnNear,
    'empty': warnEmpty,
    'savings': warnSavings,
  };
  factory MoneyPlan.read(Map raw) {
    final unit = CurrencyX.fromCode(raw['id']);
    if (unit == null || unit.code != raw['id']) {
      throw const FormatException('Invalid plan currency');
    }
    final p = MoneyPlan(unit)
      ..revision = _money(raw['revision'])
      ..warnNear = raw['near']
      ..warnEmpty = raw['empty']
      ..warnSavings = raw['savings'];
    p.budgeting = raw['budgeting'] ?? (p.revision > 0);
    p.showDaily = raw['showDaily'] ?? false;
    for (final e in (raw['ideas'] as Map? ?? const {}).entries) {
      p.ideas[e.key] = PurchaseIdea.read(e.key, e.value);
    }
    for (final e in (raw['groups'] as Map).entries) {
      p.groups[_name(e.key)] = _name(e.value);
    }
    for (final entry in raw['pastAllocations'] as List? ?? const []) {
      p.pastAllocations.add(PastAllocation.read(entry));
    }
    for (final e in (raw['membership'] as Map).entries) {
      p.assign(_name(e.key), e.value, _readDate(raw['enrolled'][e.key]));
    }
    for (final e in (raw['months'] as Map).entries) {
      final m = PlanMonth.read(e.value);
      final start = _readDate(e.key);
      for (final id in {...m.targets.keys, ...m.transfers.keys}) {
        if (!p.enrolled.containsKey(id) || p.enrolled[id]!.isAfter(start)) {
          throw const FormatException('Unknown plan category');
        }
      }
      p.months[start] = m;
    }
    final reserves = <String, int>{};
    for (final start in p.months.keys.toList()..sort()) {
      for (final e in p.months[start]!.groupChanges.entries) {
        if (!p.groups.containsKey(e.key)) {
          throw const FormatException('Unknown group');
        }
        reserves[e.key] = _money((reserves[e.key] ?? 0) + e.value);
      }
    }
    for (final e in (raw['presets'] as Map).entries) {
      final split = _amounts(e.value);
      if (!split.keys.every(p.membership.containsKey)) {
        throw const FormatException('Unknown preset category');
      }
      p.presets[_name(e.key)] = split;
    }
    for (final e in (raw['pots'] as Map).entries) {
      p.pots[_name(e.key)] = SavingPot.read(e.value);
    }
    var total = 0;
    for (final e in (raw['savingChanges'] as Map? ?? const {}).entries) {
      final amounts = _amounts(e.value, signed: true);
      if (amounts.containsKey(investmentPot) ||
          !amounts.keys.every(p.pots.containsKey)) {
        throw const FormatException('Invalid savings pot');
      }
      p.savingChanges[_readDate(e.key)] = amounts;
    }
    for (final rawEntry in raw['principal'] as List) {
      final entry = PrincipalEntry.read(rawEntry);
      total = _money(total + entry.amount);
      if (entry.amount == 0) throw const FormatException('Invalid investment');
      p.principal.add(entry);
    }
    return p;
  }
}

/// Keep every cent when a preset doesn't divide evenly.
Map<String, int> splitGroupFunds(int amount, List<String> ids) => {
  for (final (index, id) in ids.indexed)
    id: amount ~/ ids.length + (index < amount % ids.length ? 1 : 0),
};

class CategoryFunds {
  int carried = 0, target = 0, moved = 0, spent = 0;
  int get available => carried + target + moved;
  int get left => available - spent;
}

/// Rebuild from personal, live receipts so edits, backdating, archive,
/// trash, restore and recurring payments all have identical accounting.
class MoneySnapshot {
  MoneySnapshot(this.plan, Iterable<Transaction> ledger, DateTime anchor)
    : window = BudgetCalendar.current.window(anchor) {
    for (final id in plan.membership.keys) {
      if (plan.enrolled[id]!.isBefore(window.end)) {
        categories[id] = CategoryFunds();
      }
    }
    for (final entry in plan.months.entries) {
      if (!entry.key.isBefore(window.end)) continue;
      final m = entry.value;
      for (final g in m.groupChanges.entries) {
        groupFunds[g.key] = (groupFunds[g.key] ?? 0) + g.value;
      }
      for (final id in {...m.targets.keys, ...m.transfers.keys}) {
        final c = categories[id]!;
        if (entry.key.isBefore(window.start)) {
          c.carried += (m.targets[id] ?? 0) + (m.transfers[id] ?? 0);
        } else {
          c.target += m.targets[id] ?? 0;
          c.moved += m.transfers[id] ?? 0;
        }
      }
    }
    pots.addAll(plan.manualBalancesBefore(window.end));
    for (final t in ledger) {
      if (t.currencyOr(plan.currency) != plan.currency ||
          t.isDeleted ||
          t.isArchived ||
          !t.date.isBefore(window.end)) {
        continue;
      }
      final n = t.amountInMinorUnits;
      final prior = t.date.isBefore(window.start);
      if (t is Income) {
        total += n;
        if (t.purpose != IncomePurpose.later) _participating = true;
        if (t.purpose == IncomePurpose.savings) {
          pots[savingsPot] = pots[savingsPot]! + t.savingsAmount;
        }
        if (t.purpose == IncomePurpose.investing) {
          pots[investmentPot] = pots[investmentPot]! + n;
        }
        if (!prior && t.category == 'investment') earnings += n;
        continue;
      }
      final expense = t as Expense;
      total -= n;
      if (!prior) spent += n;
      final id = expense.categoryMeta.id;
      final dest = categories[id];
      final amount = expense.cover?.minor ?? 0;
      if (dest != null && !expense.date.isBefore(plan.enrolled[id]!)) {
        if (prior) {
          dest.carried += amount - n;
        } else {
          dest.spent += n;
          dest.moved += amount;
          purchases.add(expense);
        }
      } else if (!prior && dest == null) {
        // Enrolling midway through the month counts purchases from the
        // period start, less the portion already covered by other funds.
        _unplanned[id] = (_unplanned[id] ?? 0) + n - amount;
      }
      final cover = expense.cover;
      if (cover == null) continue;
      _participating = true;
      if (cover.source == CoverSource.savings) {
        pots[cover.from!] = (pots[cover.from] ?? 0) - cover.draw;
        if (!prior) savingsUsed += cover.draw;
      } else if (cover.source == CoverSource.category) {
        final source = categories[cover.from];
        if (source != null &&
            !expense.date.isBefore(plan.enrolled[cover.from]!)) {
          if (prior) {
            source.carried -= cover.draw;
          } else {
            source.moved -= cover.draw;
          }
        } else if (!prior && source == null) {
          // Re-enrolling a donor category also restores its outgoing draws.
          final donor = cover.from!;
          _unplanned[donor] = (_unplanned[donor] ?? 0) + cover.draw;
        }
      }
    }
    principal = plan.invested(before: window.end);
  }
  final MoneyPlan plan;
  final DateWindow window;
  final groupFunds = <String, int>{};
  final categories = <String, CategoryFunds>{};
  final pots = <String, int>{};
  final purchases = <Expense>[];
  final _unplanned = <String, int>{};
  int total = 0, principal = 0, spent = 0, savingsUsed = 0, earnings = 0;
  int get cash => total - principal;
  int get protected => pots.values.fold(0, (n, x) => n + math.max<int>(0, x));
  int get everyday => cash - protected;
  int get free =>
      everyday -
      groupFunds.values.fold<int>(0, (n, amount) => n + amount) -
      categories.values.fold(0, (n, c) => n + math.max<int>(0, c.left));

  /// Overspending has already reduced cash and free. Don't also subtract
  /// it from money held in the same group for other categories.
  int groupHeld(String group) => categories.entries.fold<int>(
    groupFunds[group] ?? 0,
    (total, e) => plan.membership[e.key] == group
        ? total + math.max<int>(0, e.value.left)
        : total,
  );
  int get categoryDeficit =>
      categories.values.fold<int>(0, (n, c) => n + math.max<int>(0, -c.left));
  int get potDeficit =>
      pots.values.fold<int>(0, (n, c) => n + math.max<int>(0, -c));
  int get shortfall => math.max<int>(-free, categoryDeficit + potDeficit);

  /// The amount that would count against a new allocation this month.
  int unplannedSpent(String id) => _unplanned[id] ?? 0;

  /// A new group can include purchases already paid this month. Only
  /// its unspent balance needs fresh cash. Spending beyond a category's
  /// share cannot pay for another category or the undivided reserve.
  ({int undivided, int alreadySpent, int requiredCash, int overspent})
  newGroupCost(int amount, Map<String, int> split) {
    var undivided = amount;
    var alreadySpent = 0;
    var overspent = 0;
    for (final e in split.entries) {
      final spent = unplannedSpent(e.key);
      undivided -= e.value;
      alreadySpent += math.min<int>(spent, e.value);
      overspent += math.max<int>(0, spent - e.value);
    }
    return (
      undivided: undivided,
      alreadySpent: alreadySpent,
      requiredCash: amount - alreadySpent,
      overspent: overspent,
    );
  }

  int maxCategoryTopUp(String id, String group) {
    final funds = categories[id];
    final deficit = funds == null
        ? unplannedSpent(id)
        : math.max<int>(0, -funds.left);
    final room = maxMoneyMinorUnits - (funds?.target ?? 0);
    return math.min<int>(
      room,
      (groupFunds[group] ?? 0) + math.max<int>(0, free) + deficit,
    );
  }

  /// Match the write guard: editing a target cannot take back money
  /// already spent or make an existing deficit larger.
  String? blockedReduction(Map<String, int> split) {
    for (final e in split.entries) {
      final c = categories[e.key];
      if (c == null || c.target - e.value > math.max<int>(0, c.left)) {
        return e.key;
      }
    }
    return null;
  }

  /// A receipt edit can change funds with no change to plan.revision.
  /// Cosmetic edits such as renaming a category can still finish safely.
  bool hasSameBalances(MoneySnapshot other) =>
      cash == other.cash &&
      principal == other.principal &&
      _unplanned.length == other._unplanned.length &&
      _unplanned.entries.every((e) => other._unplanned[e.key] == e.value) &&
      pots.length == other.pots.length &&
      pots.entries.every((e) => other.pots[e.key] == e.value) &&
      groupFunds.length == other.groupFunds.length &&
      groupFunds.entries.every((e) => other.groupFunds[e.key] == e.value) &&
      categories.length == other.categories.length &&
      categories.entries.every((e) {
        final c = other.categories[e.key];
        return c != null &&
            c.spent == e.value.spent &&
            c.carried == e.value.carried &&
            c.target == e.value.target &&
            c.moved == e.value.moved;
      });
  bool _participating = false;
  bool get active =>
      plan.budgeting || _participating || pots.values.any((n) => n != 0);
  PlanMonth get month => plan.months[window.start] ?? PlanMonth();
  int need(String id, int cost) => math.max<int>(
    0,
    cost - math.max<int>(0, math.min(everyday, availableFor(id))),
  );
  int availableFor(String id) => categories[id]?.left ?? free;
  Map<String, int> get lastTargets =>
      plan
          .months[BudgetCalendar.current
              .window(shiftDay(window.start, -1))
              .start]
          ?.targets ??
      const {};

  /// Apply a new month's targets after counting positive carry only. This
  /// month's spending still counts against the target. Never erase a deficit
  /// or withdraw money already in a category that exceeds its target.
  Map<String, int> topUpTargets(Map<String, int> targets) => {
    for (final entry in targets.entries)
      entry.key: math.max(
        0,
        entry.value - math.max(0, categories[entry.key]!.carried),
      ),
  };

  int extraCost(Map<String, int> targets) =>
      allocationCost(targets).unallocated;

  ({int unallocated, int groups}) allocationCost(Map<String, int> targets) {
    final remaining = Map.of(groupFunds);
    var change = 0;
    var used = 0;
    for (final e in targets.entries) {
      final c = categories[e.key]!;
      final delta = e.value - c.target;
      final group = plan.membership[e.key]!;
      final fromGroup = math.min(remaining[group] ?? 0, math.max(0, delta));
      used += fromGroup;
      remaining[group] = (remaining[group] ?? 0) - fromGroup;
      change +=
          math.max<int>(0, c.left + delta) -
          math.max<int>(0, c.left) -
          fromGroup;
    }
    return (unallocated: change, groups: used);
  }
}

/// One closed interval of enrollment, with its allocations but no copy of the
/// receipts. Backdating, deleting or restoring a receipt still updates history.
class PastAllocation {
  PastAllocation(this.id, this.start, this.end);
  final String id;
  final DateTime start, end;
  final months = <DateTime, PlanMonth>{};
  Map<String, dynamic> toJson() => {
    'id': id,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'months': {
      for (final e in months.entries) e.key.toIso8601String(): e.value.toJson(),
    },
  };
  factory PastAllocation.read(Map raw) {
    final p = PastAllocation(
      _name(raw['id']),
      _readDate(raw['start']),
      _readDate(raw['end']),
    );
    if (!p.start.isBefore(p.end)) {
      throw const FormatException('Invalid allocation period');
    }
    for (final e in (raw['months'] as Map).entries) {
      final date = _readDate(e.key);
      final m = PlanMonth.read(e.value);
      if (date.isBefore(p.start) ||
          !date.isBefore(p.end) ||
          {...m.targets.keys, ...m.transfers.keys}.any((id) => id != p.id)) {
        throw const FormatException('Invalid past allocation');
      }
      p.months[date] = m;
    }
    return p;
  }
}
