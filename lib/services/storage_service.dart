import '../models/schedule.dart';
import '../models/money_plan.dart';
import '../utils/civil_calendar.dart';

import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_companion/services/location_insight_service.dart';
import 'package:daily_companion/models/index.dart';

/// The slice of storage a `SavingsProvider` needs, and nothing more.
///
/// Narrow on purpose. The provider only ever reads the goals, writes one, or
/// deletes one, so the widget tests can supply an in-memory implementation and
/// keep Hive out of the fake clock. A Hive write started inside a widget test
/// parks the box's background work in a zone that is gone by the next test, and
/// every later read then waits on it — a bug in the harness, not in the app, but
/// one that a small seam removes entirely. Persistence itself is still tested
/// against the real box in `savings_provider_test.dart` and `settings_data_test`.
abstract interface class SavingsGoalStore {
  Future<List<SavingsGoal>> getAllSavingsGoals();

  Future<void> updateSavingsGoal(SavingsGoal goal);

  Future<void> deleteSavingsGoal(String id);
}

class StorageService implements SavingsGoalStore {
  /// The LOGICAL box names. The real instance opens them as they are; the
  /// practice instance prefixes each one, so the two never share a file.
  static const String checklistsBox = 'checklists';
  static const String checklistItemsBox = 'checklist_items';
  static const String locationsBox = 'locations';
  static const String locationLogsBox = 'location_logs';
  static const String transactionsBox = 'transactions';
  static const String journeysBox = 'journeys';
  static const String expenseCategoriesBox = 'expense_categories';
  static const String plansBox = 'money_plans';
  static const String schedulesBox = 'schedules';
  static const String savingsGoalsBox = 'savings_goals';
  static const String journeyTracksBox = 'journey_tracks';

  /// The prefix the practice boxes carry.
  static const String practicePrefix = 'practice_';

  static final StorageService _instance = StorageService._internal();
  static StorageService? _practice;

  late Box<Map> _checklistsBox;
  late Box<Map> _checklistItemsBox;
  late Box<Map> _locationsBox;
  late Box<Map> _locationLogsBox;
  late Box<Map> _transactionsBox;
  late Box<Map> _journeysBox;
  late Box<String> _expenseCategoriesBox;
  late Box<Map> _plans;
  MoneyPlan planFor(Currency currency) {
    final row = isInitialized ? _plans.get(currency.code) : null;
    return row == null ? MoneyPlan(currency) : MoneyPlan.read(row);
  }

  Iterable<Currency> get plannedCurrencies =>
      isInitialized ? _plans.keys.map((k) => CurrencyX.fromCode(k)!) : const [];
  List<Currency> plansUsing(String id) => plannedCurrencies
      .where((unit) => planFor(unit).membership.containsKey(id))
      .toList();

  static const tripUnitPrefix = 'trip_limit_unit_';
  Future<bool> canRelabelTo(Currency next) async {
    for (final unit in plannedCurrencies) {
      if (unit == next) continue;
      final p = planFor(unit);
      if (p.membership.isNotEmpty ||
          p.savingChanges.isNotEmpty ||
          p.months.values.any((m) => m.groupChanges.isNotEmpty) ||
          p.pastAllocations.isNotEmpty ||
          p.months.values.any((month) => month.retired.isNotEmpty) ||
          p.principal.isNotEmpty ||
          p.pots.values.any((pot) => pot.base != 0)) {
        return false;
      }
    }
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where(
      (k) => k.startsWith(tripUnitPrefix),
    )) {
      final raw = key.substring(tripUnitPrefix.length);
      final id = BudgetKey.parse(raw)?.scope;
      // A deleted trip can leave preferences behind. Its limit is no longer
      // editable in Budgets and must not permanently prevent relabeling.
      if (id == null || !_journeysBox.containsKey(id)) continue;
      if (prefs.containsKey('budget_limit_$raw') &&
          prefs.get(key) != next.code) {
        return false;
      }
    }
    return true;
  }

  Future<void> savePlan(MoneyPlan plan) {
    if (planFor(plan.currency).revision != plan.revision - 1) {
      throw StateError('Plan changed. Please reopen it.');
    }
    final row = plan.toJson();
    return _plans.put(plan.currency.code, MoneyPlan.read(row).toJson());
  }

  late Box<Map> _schedules;
  List<Schedule> get schedules =>
      _schedules.values.map(Schedule.fromJson).toList();

  /// Includes archived and trashed receipts and early payments. The second
  /// write may have been interrupted after Hive accepted the ledger row.
  Map<String, Schedule> reconciledSchedules() {
    final items = {for (final s in schedules) s.id: s};
    if (items.isEmpty) return items;
    for (final key in _transactionsBox.keys.whereType<String>()) {
      if (!key.startsWith('schedule-')) continue;
      final split = key.lastIndexOf('-');
      if (split <= 9) continue;
      final s = items[key.substring(9, split)];
      final slot = int.tryParse(key.substring(split + 1));
      if (s == null || slot == null || slot < 0 || slot > 110000) continue;
      final item = s.occurrence(slot);
      if (item.handled ||
          item.key != key ||
          !CivilCalendar.supported(s.original(slot)) ||
          (s.end != null && s.original(slot).isAfter(s.end!))) {
        continue;
      }
      items[s.id] = s.update(
        changes: {
          ...s.changes,
          slot: OccurrenceChange(
            payment: key,
            due: item.due,
            minor: item.minor,
          ),
        },
      );
    }
    return items;
  }

  // A purchase may have reached the ledger just before the app closed.
  // Archived and trashed receipts still count as completed conversions.
  Future<void> recoverPurchases({Currency? unit}) async {
    for (final currency in unit == null ? plannedCurrencies.toList() : [unit]) {
      final p = planFor(currency);
      final before = p.ideas.length;
      p.ideas.removeWhere((_, idea) => containsTransaction(idea.receiptId));
      if (before != p.ideas.length) {
        p.revision++;
        await savePlan(p);
      }
    }
  }

  Future<void> recoverSchedulePayments() async {
    if (_schedules.isEmpty) return;
    for (final item in reconciledSchedules().values) {
      if ((_schedules.get(item.id)!['changes'] as Map).length !=
              item.changes.length ||
          item.changes.entries.any(
            (e) =>
                e.value.payment != null &&
                (_schedules.get(item.id)!['changes'] as Map)[e.key
                        .toString()]?['payment'] ==
                    null,
          )) {
        await saveSchedule(item);
      }
    }
  }

  Future<void> saveSchedule(Schedule schedule) =>
      _schedules.put(schedule.id, schedule.toJson());

  late Box<Map> _savingsGoalsBox;
  late Box<Map> _journeyTracksBox;
  late Box<Map> _journeyEdits;

  bool _initialized = false;

  /// Whether the boxes are open. Callers that may run before the app's own
  /// `initialize` can guard an optional storage-backed enhancement on this
  /// instead of catching a `LateInitializationError`.
  bool get isInitialized => _initialized;

  factory StorageService() {
    return _instance;
  }

  /// The second, isolated instance the tutorial writes through.
  ///
  /// A PREFIX rather than a second Hive directory: `Hive.init` is global, so a
  /// temp path would move the real boxes too and rerun
  /// `LocationInsightService` over the user's data.
  static StorageService practice() =>
      _practice ??= StorageService._internal(boxPrefix: practicePrefix);

  StorageService._internal({String boxPrefix = ''}) : _prefix = boxPrefix;

  final String _prefix;

  String _boxName(String logical) => '$_prefix$logical';

  /// Whether this instance is the practice one. The tutorials' writes have to
  /// stay out of the static `CategoryRegistry` and its migrations.
  bool get isPractice => _prefix.isNotEmpty;

  Future<void> initialize({String? hivePath}) async {
    if (hivePath != null) {
      Hive.init(hivePath);
    } else {
      await Hive.initFlutter();
    }

    _checklistsBox = await Hive.openBox<Map>(_boxName(checklistsBox));
    _checklistItemsBox = await Hive.openBox<Map>(_boxName(checklistItemsBox));
    _locationsBox = await Hive.openBox<Map>(_boxName(locationsBox));
    _locationLogsBox = await Hive.openBox<Map>(_boxName(locationLogsBox));
    _transactionsBox = await Hive.openBox<Map>(_boxName(transactionsBox));
    _journeysBox = await Hive.openBox<Map>(_boxName(journeysBox));
    _expenseCategoriesBox = await Hive.openBox<String>(
      _boxName(expenseCategoriesBox),
    );
    _plans = await Hive.openBox<Map>(_boxName(plansBox));
    _schedules = await Hive.openBox<Map>(_boxName(schedulesBox));
    _savingsGoalsBox = await Hive.openBox<Map>(_boxName(savingsGoalsBox));
    _journeyTracksBox = await Hive.openBox<Map>(_boxName(journeyTracksBox));
    _journeyEdits = await Hive.openBox<Map>(_boxName('journey_edits'));
    await _recoverJourneyEdit();
    await LocationInsightService.initialize();
    _initialized = true;
  }

  /// Opens only this instance's boxes.
  ///
  /// Never calls `Hive.init` and never runs `LocationInsightService`: the real
  /// instance did both, and the practice instance must not touch the global
  /// path or the user's place data.
  Future<void> initializePractice() async {
    assert(
      isPractice,
      'initializePractice() belongs to StorageService.practice()',
    );
    if (_initialized) return;
    assert(
      _instance.isInitialized,
      'initialize the real StorageService before the practice one',
    );
    _checklistsBox = await Hive.openBox<Map>(_boxName(checklistsBox));
    _checklistItemsBox = await Hive.openBox<Map>(_boxName(checklistItemsBox));
    _locationsBox = await Hive.openBox<Map>(_boxName(locationsBox));
    _locationLogsBox = await Hive.openBox<Map>(_boxName(locationLogsBox));
    _transactionsBox = await Hive.openBox<Map>(_boxName(transactionsBox));
    _journeysBox = await Hive.openBox<Map>(_boxName(journeysBox));
    _expenseCategoriesBox = await Hive.openBox<String>(
      _boxName(expenseCategoriesBox),
    );
    _plans = await Hive.openBox<Map>(_boxName(plansBox));
    _schedules = await Hive.openBox<Map>(_boxName(schedulesBox));
    _savingsGoalsBox = await Hive.openBox<Map>(_boxName(savingsGoalsBox));
    _journeyTracksBox = await Hive.openBox<Map>(_boxName(journeyTracksBox));
    _journeyEdits = await Hive.openBox<Map>(_boxName('journey_edits'));
    await _recoverJourneyEdit();
    _initialized = true;
  }

  /// Empties this practice instance's boxes. Call it on [practice], never on
  /// the real singleton.
  Future<void> clearPractice() async {
    assert(isPractice, 'clearPractice() belongs to StorageService.practice()');
    if (!_initialized) await initializePractice();
    await _checklistsBox.clear();
    await _checklistItemsBox.clear();
    await _locationsBox.clear();
    await _locationLogsBox.clear();
    await _transactionsBox.clear();
    await _journeysBox.clear();
    await _expenseCategoriesBox.clear();
    await _plans.clear();
    await _schedules.clear();
    await _savingsGoalsBox.clear();
    await _journeyTracksBox.clear();
  }

  // ===== CHECKLIST OPERATIONS =====

  Future<void> addChecklist(Checklist checklist) async {
    await _checklistsBox.put(
      checklist.id,
      Map<String, dynamic>.from(checklist.toJson()),
    );
  }

  Future<List<Checklist>> getAllChecklists() async {
    List<Checklist> checklists = [];
    for (var entry in _checklistsBox.values) {
      final checklistData = Map<String, dynamic>.from(entry);
      final items = _getChecklistItems(checklistData['id']);
      checklists.add(Checklist.fromJson(checklistData, items));
    }
    return checklists;
  }

  Future<Checklist?> getChecklist(String id) async {
    final data = _checklistsBox.get(id);
    if (data == null) return null;

    final checklistData = Map<String, dynamic>.from(data);
    final items = _getChecklistItems(id);
    return Checklist.fromJson(checklistData, items);
  }

  Future<void> updateChecklist(Checklist checklist) async {
    await _checklistsBox.put(
      checklist.id,
      Map<String, dynamic>.from(checklist.toJson()),
    );
  }

  Future<void> deleteChecklist(String id) async {
    await _checklistsBox.delete(id);
    // Delete associated items.
    //
    // The box *key* has to be what gets deleted, and it is not reachable from
    // the value: `_checklistItemsBox.values` yields each item's field map, whose
    // first key is 'id', not the key Hive stored it under. Deleting
    // `item.keys.first` therefore passed a field name to the box, deleted
    // nothing, and left every item of the deleted checklist in storage
    // forever. `_toMap()` gives the real key for each value.
    final orphanedKeys = _checklistItemsBox
        .toMap()
        .entries
        .where((entry) => entry.value['checklistId'] == id)
        .map((entry) => entry.key)
        .toList();
    for (final key in orphanedKeys) {
      await _checklistItemsBox.delete(key);
    }
  }

  List<ChecklistItem> _getChecklistItems(String checklistId) {
    // Order is stored on the item, but a pack written before groups existed
    // has no order at all. Reading it must keep the insertion order the user
    // saw, so the box iteration index is the final tie-breaker and a list whose
    // orders are all zero is NOT re-sorted by creation time.
    final found = <({int index, ChecklistItem item})>[];
    var index = 0;
    for (var entry in _checklistItemsBox.values) {
      final itemData = Map<String, dynamic>.from(entry);
      if (itemData['checklistId'] == checklistId) {
        found.add((index: index, item: ChecklistItem.fromJson(itemData)));
      }
      index++;
    }
    final legacy = found.every((entry) => entry.item.order == 0);
    found.sort((a, b) {
      if (!legacy) {
        final byOrder = a.item.order.compareTo(b.item.order);
        if (byOrder != 0) return byOrder;
        final byCreated = a.item.createdAt.compareTo(b.item.createdAt);
        if (byCreated != 0) return byCreated;
      }
      return a.index.compareTo(b.index);
    });
    return [for (final entry in found) entry.item];
  }

  // ===== CHECKLIST ITEM OPERATIONS =====

  Future<void> addChecklistItem(ChecklistItem item) async {
    await _checklistItemsBox.put(
      item.id,
      Map<String, dynamic>.from(item.toJson()),
    );
  }

  Future<void> updateChecklistItem(ChecklistItem item) async {
    await _checklistItemsBox.put(
      item.id,
      Map<String, dynamic>.from(item.toJson()),
    );
  }

  Future<void> deleteChecklistItem(String id) async {
    await _checklistItemsBox.delete(id);
  }

  // ===== LOCATION OPERATIONS =====

  Future<void> addLocation(Location location) async {
    await _locationsBox.put(
      location.id,
      Map<String, dynamic>.from(location.toJson()),
    );
  }

  Future<List<Location>> getAllLocations() async {
    List<Location> locations = [];
    for (var entry in _locationsBox.values) {
      final locationData = Map<String, dynamic>.from(entry);
      locations.add(Location.fromJson(locationData));
    }
    return locations;
  }

  /// The archived places, newest archive first.
  ///
  /// The one place read that deliberately does NOT hide archived rows: the
  /// Archived screen is where they are listed. [getAllLocations] still returns
  /// everything, so a transaction at an archived place can resolve its name.
  Future<List<Location>> getArchivedPlaces() async {
    final places = <Location>[];
    for (final entry in _locationsBox.values) {
      final location = Location.fromJson(Map<String, dynamic>.from(entry));
      if (location.isArchived) places.add(location);
    }
    // By when it was archived, not the place's own creation date: the newest
    // archive is the one a user just made and may want to take back.
    places.sort((a, b) {
      final aAt = a.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bAt = b.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bAt.compareTo(aAt);
    });
    return places;
  }

  Future<Location?> getLocation(String id) async {
    final data = _locationsBox.get(id);
    if (data == null) return null;
    return Location.fromJson(Map<String, dynamic>.from(data));
  }

  Future<void> updateLocation(Location location) async {
    await _locationsBox.put(
      location.id,
      Map<String, dynamic>.from(location.toJson()),
    );
  }

  Future<void> deleteLocation(String id) async {
    await _locationsBox.delete(id);
  }

  // ===== LOCATION LOG OPERATIONS =====

  Future<void> addLocationLog(LocationLog log) async {
    await _locationLogsBox.put(log.id, Map<String, dynamic>.from(log.toJson()));
  }

  Future<List<LocationLog>> getLocationLogs(String locationId) async {
    List<LocationLog> logs = [];
    for (var entry in _locationLogsBox.values) {
      final logData = Map<String, dynamic>.from(entry);
      if (logData['locationId'] == locationId) {
        logs.add(LocationLog.fromJson(logData));
      }
    }
    return logs;
  }

  Future<List<LocationLog>> getLocationLogsInDateRange(
    String locationId,
    DateTime startDate,
    DateTime endDate,
  ) async {
    List<LocationLog> logs = [];
    for (var entry in _locationLogsBox.values) {
      final logData = Map<String, dynamic>.from(entry);
      if (logData['locationId'] == locationId) {
        final log = LocationLog.fromJson(logData);
        if (log.arrivalTime.isAfter(startDate) &&
            log.arrivalTime.isBefore(endDate.add(const Duration(days: 1)))) {
          logs.add(log);
        }
      }
    }
    return logs;
  }

  Future<void> updateLocationLog(LocationLog log) async {
    await _locationLogsBox.put(log.id, Map<String, dynamic>.from(log.toJson()));
  }

  Future<void> deleteLocationLog(String id) async {
    await _locationLogsBox.delete(id);
  }

  Future<LocationLog?> getActiveLocationLog(String locationId) async {
    for (var entry in _locationLogsBox.values) {
      final logData = Map<String, dynamic>.from(entry);
      if (logData['locationId'] == locationId &&
          logData['departureTime'] == null) {
        return LocationLog.fromJson(logData);
      }
    }
    return null;
  }

  // ===== TRANSACTION OPERATIONS =====

  Future<void> addTransaction(Transaction transaction) async {
    await _transactionsBox.put(
      transaction.id,
      Map<String, dynamic>.from(transaction.toJson()),
    );
  }

  Transaction? getTransaction(String id) {
    final data = _transactionsBox.get(id);
    return data == null
        ? null
        : Transaction.fromJson(Map<String, dynamic>.from(data));
  }

  bool containsTransaction(String id) => _transactionsBox.containsKey(id);

  /// Import checks every box key, including rows in the archive or trash.
  Future<bool> addTransactionIfAbsent(Transaction transaction) async {
    if (containsTransaction(transaction.id)) return false;
    await addTransaction(transaction);
    return true;
  }

  Future<Transaction?> enrichTransactionLocation(
    String id, {
    required double latitude,
    required double longitude,
    required DateTime locationCapturedAt,
    String? expectedLocationId,
    String? locationId,
  }) async {
    final current = getTransaction(id);
    if (current == null || current.isDeleted || current.isArchived) return null;
    if (current.locationId != expectedLocationId) return null;
    if (current.hasCoordinates &&
        (current.latitude != latitude ||
            current.longitude != longitude ||
            current.locationCapturedAt != locationCapturedAt ||
            locationId == null)) {
      return null;
    }
    final replacement = switch (current) {
      Expense expense => expense.copyWith(
        latitude: latitude,
        longitude: longitude,
        locationCapturedAt: locationCapturedAt,
        locationId: locationId,
      ),
      Income income => income.copyWith(
        latitude: latitude,
        longitude: longitude,
        locationCapturedAt: locationCapturedAt,
        locationId: locationId,
      ),
    };
    await updateTransaction(replacement);
    return replacement;
  }

  /// Every LIVE transaction.
  ///
  /// Soft-deleted rows are excluded. Excluded HERE rather than at each caller, so
  /// there is no read path that can forget: the month query, the location query,
  /// the journey query and this one all filter, and a new query added later
  /// filters too. Filtering in the UI instead would be the same class of bug
  /// six screens deep.
  // Hive replaces record maps on write. Weak keys release old rows after
  // edits, restores and tutorial resets without a second retained ledger.
  final _decoded = Expando<Transaction>();
  static List<Transaction> _parseRows(List<Map> rows) => [
    for (final row in rows)
      Transaction.fromJson(Map<String, dynamic>.from(row)),
  ];
  Future<List<Transaction>> getAllTransactions() async {
    final missing = <Map>[];
    for (final row in _transactionsBox.values) {
      if (!_isTrashed(row) && !_isArchived(row) && _decoded[row] == null) {
        missing.add(row);
      }
    }
    if (missing.isNotEmpty) {
      final decoded = missing.length < 400
          ? _parseRows(missing)
          : await compute(_parseRows, missing, debugLabel: 'Read ledger');
      for (var i = 0; i < missing.length; i++) {
        _decoded[missing[i]] = decoded[i];
      }
    }
    // Read again after the worker completes so concurrent writes win.
    final transactions = <Transaction>[
      for (final row in _transactionsBox.values)
        if (!_isTrashed(row) && !_isArchived(row))
          _decoded[row] ??= Transaction.fromJson(
            Map<String, dynamic>.from(row),
          ),
    ];
    return transactions;
  }

  /// The archived rows, newest archive first.
  ///
  /// The one live-read counterpart that deliberately does NOT hide archived
  /// rows: the Archived screen is where they are listed, and it is the only
  /// caller allowed to want them. Trashed rows are excluded because deleting an
  /// archived record moves it to the trash, not to both places at once.
  Future<List<Transaction>> getArchivedTransactions() async {
    List<Transaction> transactions = [];
    for (var entry in _transactionsBox.values) {
      if (!_isArchived(entry) || _isTrashed(entry)) continue;
      final transactionData = Map<String, dynamic>.from(entry);
      transactions.add(Transaction.fromJson(transactionData));
    }
    // By when it was archived, not the date it happened: the newest archive is
    // the one a user just made and may want to take back, and sorting by the
    // transaction's own date would bury it under a row from last month.
    transactions.sort((a, b) {
      final aAt = a.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bAt = b.archivedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bAt.compareTo(aAt);
    });
    return transactions;
  }

  /// The trashed rows, newest deletion first.
  ///
  /// The one query that deliberately does NOT filter them out. A trash screen
  /// that could not see its own contents would be useless, and this is the only
  /// caller that is allowed to want them.
  Future<List<Transaction>> getTrashedTransactions() async {
    List<Transaction> transactions = [];
    for (var entry in _transactionsBox.values) {
      if (!_isTrashed(entry)) continue;
      final transactionData = Map<String, dynamic>.from(entry);
      transactions.add(Transaction.fromJson(transactionData));
    }
    // By when it was deleted, not by the date it happened: the newest deletion is
    // the one a user wants to undo, and sorting by the transaction's own date
    // would bury it under an expense from last month.
    transactions.sort((a, b) {
      final aAt = a.deletedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bAt = b.deletedAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bAt.compareTo(aAt);
    });
    return transactions;
  }

  /// Whether a stored record carries a trash flag.
  ///
  /// Reads the RAW key rather than a decoded [Transaction], because decoding
  /// every row to answer "is this trashed" would parse the whole box to then
  /// discard most of it. Null and empty both mean live, which is what makes
  /// every pre-trash record load unchanged.
  static bool _isTrashed(Map<dynamic, dynamic> entry) {
    final raw = entry['deletedAt'];
    if (raw == null) return false;
    if (raw is String) return raw.isNotEmpty;
    return true;
  }

  /// Whether a stored record carries an archive flag.
  ///
  /// Reads the RAW key, same reason as [_isTrashed]: answering "is this
  /// archived" by decoding every row would parse the whole box to discard most
  /// of it. Null and empty both mean live, which is what makes every pre-archive
  /// record load unchanged.
  static bool _isArchived(Map<dynamic, dynamic> entry) {
    final raw = entry['archivedAt'];
    if (raw == null) return false;
    if (raw is String) return raw.isNotEmpty;
    return true;
  }

  Future<List<Transaction>> getTransactionsForMonth(int year, int month) async {
    List<Transaction> transactions = [];
    final monthStr =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

    for (var entry in _transactionsBox.values) {
      if (_isTrashed(entry) || _isArchived(entry)) continue;
      final transactionData = Map<String, dynamic>.from(entry);
      final date = DateTime.parse(transactionData['date']);
      final dateMonthStr =
          '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}';

      if (dateMonthStr == monthStr) {
        transactions.add(Transaction.fromJson(transactionData));
      }
    }
    return transactions;
  }

  Future<List<Transaction>> getTransactionsByLocation(String locationId) async {
    List<Transaction> transactions = [];
    for (var entry in _transactionsBox.values) {
      if (_isTrashed(entry) || _isArchived(entry)) continue;
      final transactionData = Map<String, dynamic>.from(entry);
      if (transactionData['locationId'] == locationId) {
        transactions.add(Transaction.fromJson(transactionData));
      }
    }
    return transactions;
  }

  /// EVERY expense on [journeyId], including trashed ones.
  ///
  /// Deliberately UNFILTERED, and this is the important asymmetry in the trash
  /// feature. This is the settlement's data path: `equalShares`, the participant
  /// totals, the unattributed total and the snapshot export all read through it.
  /// Filtering trashed rows out of here would silently change settlement
  /// arithmetic the moment anyone deleted a trip expense — and settlement is the
  /// one figure that must not move for a reason the user never asked about. The
  /// money really was spent on the trip; deleting it from a personal ledger is
  /// not undoing it for the people splitting it.
  ///
  /// The trip's own UI list wants live rows only and uses
  /// [getLiveTransactionsByJourney] for that.
  Future<List<Transaction>> getTransactionsByJourney(String journeyId) async {
    List<Transaction> transactions = [];
    for (var entry in _transactionsBox.values) {
      final transactionData = Map<String, dynamic>.from(entry);
      if (transactionData['journeyId'] == journeyId) {
        transactions.add(Transaction.fromJson(transactionData));
      }
    }
    transactions.sort((a, b) => b.date.compareTo(a.date));
    return transactions;
  }

  /// Live expenses on [journeyId] — what the trip's expense list should show.
  ///
  /// The trashed-filtered twin of [getTransactionsByJourney]. Split into two
  /// named methods rather than a `bool includeDeleted` flag, because a flag makes
  /// "which one did this call site mean?" a question with no answer at the call
  /// site, and that question has to be answered correctly eleven times.
  Future<List<Transaction>> getLiveTransactionsByJourney(
    String journeyId,
  ) async {
    final all = await getTransactionsByJourney(journeyId);
    return all.where((t) => !t.isDeleted && !t.isArchived).toList();
  }

  Future<void> updateTransaction(Transaction transaction) async {
    await _transactionsBox.put(
      transaction.id,
      Map<String, dynamic>.from(transaction.toJson()),
    );
  }

  Future<void> deleteTransaction(String id) async {
    await _transactionsBox.delete(id);
  }

  /// Gives every legacy row a code and an integer amount. The previous currency
  /// is the fallback for rows written before per-record currency existed.
  ///
  /// With [relabelAs], the same numeric amount uses the requested currency.
  /// Archived and trashed rows participate in both operations.
  Future<void> migrateTransactionMoney(
    Currency fallback, {
    Currency? relabelAs,
    bool preserveLegacySymbols = false,
  }) async {
    if (relabelAs != null && !await canRelabelTo(relabelAs)) {
      throw StateError(
        'Relabeling would separate purchases from their money plan.',
      );
    }
    final updates = <dynamic, Map<String, dynamic>>{};
    for (final key in _transactionsBox.keys) {
      final stored = _transactionsBox.get(key);
      if (stored == null) continue;
      if (stored['amount'] is! num && stored['amountMinor'] == null) continue;

      final int minor;
      try {
        minor = readTransactionMinorUnits(stored);
      } on FormatException {
        continue;
      }
      final symbol = stored['displaySymbol'];
      final code = stored['currencyCode'];
      final currency =
          relabelAs ??
          CurrencyX.fromCode(code is String ? code : null) ??
          CurrencyX.fromSymbol(symbol is String ? symbol : null) ??
          fallback;
      if (relabelAs == null &&
          !preserveLegacySymbols &&
          code == currency.code &&
          stored['amountMinor'] == minor) {
        continue;
      }
      final data = Map<String, dynamic>.from(stored);
      data['currencyCode'] = currency.code;
      data['amountMinor'] = minor;
      if (relabelAs != null) {
        data.remove('displaySymbol');
      } else if (preserveLegacySymbols &&
          symbol == null &&
          currency == fallback) {
        data['displaySymbol'] = currency.symbol;
      }
      if (!mapEquals(data, stored)) updates[key] = data;
    }
    if (updates.isNotEmpty) await _transactionsBox.putAll(updates);
  }

  // ===== UTILITY OPERATIONS =====

  // ===== JOURNEY OPERATIONS =====

  Future<void> addJourney(Journey journey) async {
    await _journeysBox.put(
      journey.id,
      Map<String, dynamic>.from(journey.toJson()),
    );
  }

  Future<List<Journey>> getAllJourneys() async {
    final journeys = <Journey>[];
    var completionRewrites = 0;
    for (final entry in _journeysBox.values) {
      final data = Map<String, dynamic>.from(entry);
      // MIGRATION MARKER, checked BEFORE parsing: a 1.2.0 record has no
      // `stops` list at all. Parsing still seeds the endpoints from its legacy
      // strings, but those seeds MINT THEIR IDS FRESH — if that summary is not
      // written back, the next read mints different ones and any expense then
      // assigned a stop id points at a stop that no longer exists. First read
      // wins: seed, then SAVE, so the ids become stable facts.
      final rawStops = data['stops'];
      final needsStopSeeding = rawStops is! List || rawStops.isEmpty;
      var journey = Journey.fromJson(data);
      // MIGRATION MARKER: a 1.2.0 record could carry an end time without
      // `completed` — the old reader tolerated the contradiction, and the
      // status now treats an end as the fact of completion. Rewritten once,
      // silently: after this write `completed` is true and the check is false.
      final needsCompletionRewrite =
          !journey.completed && journey.endTime != null;
      if (needsCompletionRewrite) {
        journey = journey.copyWith(completed: true);
        completionRewrites++;
      }
      journeys.add(journey);
      if (needsStopSeeding || needsCompletionRewrite) {
        await _journeysBox.put(
          journey.id,
          Map<String, dynamic>.from(journey.toJson()),
        );
      }
    }
    if (kDebugMode && completionRewrites > 0) {
      debugPrint(
        'Journey migration: marked $completionRewrites record(s) completed '
        'because they carried an end time with completed = false.',
      );
    }
    journeys.sort((a, b) => b.startTime.compareTo(a.startTime));
    return journeys;
  }

  /// One journey by id, or null.
  ///
  /// A plain read. Used where a specific trip is being looked at — importing a
  /// snapshot into the trip it came from, say — where scanning the whole box for
  /// one record would be wasteful and slightly obscure about which record it
  /// meant.
  Future<Journey?> getJourney(String id) async {
    final data = _journeysBox.get(id);
    if (data == null) return null;
    final record = Map<String, dynamic>.from(data);
    // The single-read twin of the migration in [getAllJourneys]: a 1.2.0
    // record's seeded endpoints get SAVED here too, so a stop id a user picks
    // from this one record does not dangle on the next full load.
    final rawStops = record['stops'];
    final needsStopSeeding = rawStops is! List || rawStops.isEmpty;
    var journey = Journey.fromJson(record);
    // Same second marker as [getAllJourneys]: an actual end without the flag
    // is completed, written back so no later read has to decide again.
    final needsCompletionRewrite =
        !journey.completed && journey.endTime != null;
    if (needsCompletionRewrite) {
      journey = journey.copyWith(completed: true);
      if (kDebugMode) {
        debugPrint(
          'Journey migration: marked record $id completed because it carried '
          'an end time with completed = false.',
        );
      }
    }
    if (needsStopSeeding || needsCompletionRewrite) {
      await _journeysBox.put(
        journey.id,
        Map<String, dynamic>.from(journey.toJson()),
      );
    }
    return journey;
  }

  Future<void> updateJourney(Journey journey) async {
    await _journeysBox.put(
      journey.id,
      Map<String, dynamic>.from(journey.toJson()),
    );
  }

  // Hive has no cross-box transaction. Keep the affected rows until all
  // writes have flushed so a process death rolls back on the next launch.
  Future<void> _recoverJourneyEdit() async {
    final before = _journeyEdits.get('before');
    if (before == null) return;
    for (final entry in before.entries) {
      final box = Hive.box<Map>(_boxName(entry.key as String));
      await box.putAll(Map<String, Map>.from(entry.value as Map));
      await box.flush();
    }
    await _journeyEdits.delete('before');
    await _journeyEdits.flush();
  }

  bool _editingJourney = false;
  Future<void> commitJourneyEdit({
    required Journey original,
    required Journey? replacement,
    required JourneyTrack? track,
    required Iterable<Expense> detach,
  }) async {
    if (_editingJourney) throw StateError('Another journey is being saved.');
    _editingJourney = true;
    try {
      final id = original.id;
      final deleting = replacement == null;
      final changes = <String, Map<String, Map>>{
        journeysBox: {if (!deleting) id: replacement.toJson()},
        journeyTracksBox: {if (track != null) id: track.toJson()},
        transactionsBox: {
          for (final expense in detach)
            expense.id: expense
                .copyWith(
                  clearJourney: true,
                  clearJourneyStop: true,
                  clearPaidByParticipant: true,
                  detachedTripOnly:
                      expense.paidByParticipantId != null &&
                      expense.paidByParticipantId !=
                          original.localParticipantId,
                )
                .toJson(),
        },
        if (deleting)
          for (final name in [locationsBox, checklistsBox])
            name: {
              for (final entry in Hive.box<Map>(_boxName(name)).toMap().entries)
                if (entry.value['journeyId'] == id)
                  entry.key as String: {...entry.value, 'journeyId': null},
            },
      };
      // A single Hive row needs no cross-box rollback. This is the
      // common completion path when no GPS data has been recorded.
      if (!deleting && track == null && changes[transactionsBox]!.isEmpty) {
        await updateJourney(replacement);
        return;
      }
      final before = <String, Map<String, Map>>{};
      for (final entry in changes.entries) {
        final box = Hive.box<Map>(_boxName(entry.key));
        final keys = {...entry.value.keys};
        if (deleting &&
            (entry.key == journeysBox || entry.key == journeyTracksBox)) {
          keys.add(id);
        }
        if (keys.isEmpty) continue;
        before[entry.key] = {
          for (final key in keys)
            if (box.containsKey(key)) key: box.get(key)!,
        };
      }
      if (!before[journeysBox]!.containsKey(id)) {
        throw StateError('Journey was deleted.');
      }
      await _journeyEdits.put('before', before);
      await _journeyEdits.flush();
      try {
        for (final entry in changes.entries) {
          if (!before.containsKey(entry.key)) continue;
          final box = Hive.box<Map>(_boxName(entry.key));
          if (deleting &&
              (entry.key == journeysBox || entry.key == journeyTracksBox)) {
            await box.delete(id);
          } else if (entry.value.isNotEmpty) {
            await box.putAll(entry.value);
          }
          await box.flush();
        }
        await _journeyEdits.delete('before');
        await _journeyEdits.flush();
      } catch (_) {
        await _recoverJourneyEdit();
        rethrow;
      }
    } finally {
      _editingJourney = false;
    }
  }

  // ===== JOURNEY TRACKS =====

  Future<void> saveJourneyTrack(JourneyTrack track) async {
    await _journeyTracksBox.put(
      track.journeyId,
      Map<String, dynamic>.from(track.toJson()),
    );
    await _journeyTracksBox.flush();
  }

  Future<JourneyTrack?> getJourneyTrack(String journeyId) async {
    final data = _journeyTracksBox.get(journeyId);
    if (data == null) return null;
    return JourneyTrack.fromJson(journeyId, Map<String, dynamic>.from(data));
  }

  Future<List<JourneyTrack>> getAllJourneyTracks() async {
    final tracks = <JourneyTrack>[];
    for (final entry in _journeyTracksBox.toMap().entries) {
      final track = JourneyTrack.fromJson(entry.key.toString(), entry.value);
      if (track != null) tracks.add(track);
    }
    return tracks;
  }

  Future<void> deleteJourneyTrack(String journeyId) async {
    await _journeyTracksBox.delete(journeyId);
  }

  Future<void> deleteJourney(String id) async {
    await _journeysBox.delete(id);
  }

  // ===== SAVINGS GOAL OPERATIONS =====

  /// Writes a savings goal, replacing the record with the same id.
  Future<void> addSavingsGoal(SavingsGoal goal) async {
    await _savingsGoalsBox.put(
      goal.id,
      Map<String, dynamic>.from(goal.toJson()),
    );
  }

  @override
  Future<void> updateSavingsGoal(SavingsGoal goal) => addSavingsGoal(goal);

  @override
  Future<List<SavingsGoal>> getAllSavingsGoals() async {
    final goals = <SavingsGoal>[];
    for (final entry in _savingsGoalsBox.values) {
      final data = Map<String, dynamic>.from(entry);
      goals.add(SavingsGoal.fromJson(data));
    }
    // Oldest first: the list is a history of your targets, and a goal you have
    // just replaced should not jump above the active one in a future view.
    goals.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return goals;
  }

  @override
  Future<void> deleteSavingsGoal(String id) async {
    await _savingsGoalsBox.delete(id);
  }

  /// Every custom category, as full records.
  ///
  /// THE SAME BOX, holding richer values. A category used to be a bare name in a
  /// `Box<String>`, and a category now carries a kind, a colour and an emoji. A
  /// new box would have meant a migration that copies every user's categories
  /// across and a window where the two disagree; keeping one box means a legacy
  /// value and a new one are read by the same line of code, with
  /// [CustomCategory.fromStored] recognising which is which.
  ///
  /// Unreadable values are DROPPED rather than thrown on, and never deleted: a
  /// value this build cannot parse might be perfectly readable by the next one,
  /// so it is left where it is and simply not shown.
  Future<List<CustomCategory>> getCustomCategories() async {
    final out = <CustomCategory>[];
    for (final stored in _expenseCategoriesBox.values) {
      final parsed = CustomCategory.fromStored(stored);
      if (parsed != null) out.add(parsed);
    }
    return out;
  }

  /// The custom category NAMES, which is what the old accessor returned and what
  /// the pickers and CSV import still want.
  Future<List<String>> getExpenseCategories() async {
    final out = <String>[];
    for (final category in await getCustomCategories()) {
      out.add(category.name);
    }
    return out;
  }

  /// Creates a category, or does nothing if one of that name already exists.
  ///
  /// Matched case-INSENSITIVELY, because "Coffee" and "coffee" are one category
  /// to a person and two rows in the picker without it. [CustomCategory.id] is
  /// lowercased for the same reason, so the two spellings cannot end up stored
  /// under different ids and split a budget.
  Future<bool> addCustomCategory(CustomCategory category) async {
    final cleaned = category.name.trim();
    if (cleaned.isEmpty) {
      return false;
    }
    final existing = await getCustomCategories();
    final wanted = cleaned.toLowerCase();
    // Matched on name AND kind. Name alone collapsed the two halves together:
    // saving "Refund" as income after "Refund" as an expense was silently
    // refused, so the income side quietly kept the expense side's record and
    // every read of it was wrong. They are different categories that happen to
    // share a word -- they sit in different charts and must not collide.
    if (existing.any(
      (c) => c.name.trim().toLowerCase() == wanted && c.kind == category.kind,
    )) {
      return false;
    }
    // A record is WRITTEN WITH its id. Before it did not carry one, so its id was
    // re-derived from whatever name it happened to have; a rename then moved it
    // and every stored reference to the old id went stale. The derived value is
    // still what is written, so data already on disk keeps the same id.
    //
    // A REUSED NAME MUST NOT REUSE AN ID. Renaming "Coffee" to "Brew" keeps
    // `custom:coffee` alive for the old row; creating a new "Coffee" later would
    // otherwise collide with it and make the registry pick one record for both.
    final baseId = category.storedId ?? category.id;
    final taken = <String>{
      for (final c in existing)
        for (final id in c.identityIds) id.trim().toLowerCase(),
    };
    var storedId = baseId;
    if (taken.contains(baseId.trim().toLowerCase())) {
      var suffix = 2;
      while (taken.contains('${baseId.trim().toLowerCase()}-$suffix')) {
        suffix++;
      }
      storedId = '${baseId.trim()}-$suffix';
    }
    final record = category.copyWith(name: cleaned, storedId: storedId);
    await _expenseCategoriesBox.add(record.encode());
    return true;
  }

  Future<void> addExpenseCategory(String categoryName) async {
    await addCustomCategory(CustomCategory(name: categoryName));
  }

  /// Replaces a stored category, matched on its current name.
  ///
  /// RENAME KEEPS THE ID. The record's [CustomCategory.id] is written into the
  /// stored JSON the first time it is touched, and a rename carries the existing
  /// id forward, so transactions, budgets and filters that refer to the category
  /// by id keep pointing at the same record while the label changes. Old rows
  /// that only carry a name are still covered by the alias chain.
  Future<void> updateCustomCategory({
    required String currentName,
    required CustomCategory updated,
    CategoryKind kind = CategoryKind.expense,
  }) async {
    final wanted = currentName.trim().toLowerCase();
    // Matched on kind as well as name. The same word can be an expense category
    // and an income category, and renaming one must not rewrite the other --
    // which is what matching on the name alone did.
    bool matches(CustomCategory c) =>
        c.name.trim().toLowerCase() == wanted && c.kind == kind;

    for (final key in _expenseCategoriesBox.keys) {
      final stored = _expenseCategoriesBox.get(key);
      if (stored is! String) continue;
      final parsed = CustomCategory.fromStored(stored);
      if (parsed == null) continue;
      if (!matches(parsed)) continue;

      final sameName = wanted == updated.name.trim().toLowerCase();
      // CARRY THE OLD NAME FORWARD, because transactions written before stable
      // ids existed hold it as plain text. The ID is preserved so everything that
      // does hold an id -- budgets, newer rows -- does not move.
      final renamed = CustomCategory(
        name: updated.name,
        kind: updated.kind,
        colorValue: updated.colorValue,
        iconKey: updated.iconKey,
        storedId: parsed.id,
        aliases: sameName
            ? parsed.aliases
            : [parsed.name, ...parsed.aliases.where((a) => a != parsed.name)],
      );
      await _expenseCategoriesBox.put(key, renamed.encode());
      return;
    }
  }

  /// Removes a custom category by name, after moving its rows to Other.
  ///
  /// Returns how many transactions were moved. BUILT-INS ARE UNREACHABLE: this
  /// only ever scans the custom-category box, so "delete Food" is a no-op rather
  /// than a mutation of the app's own categories.
  ///
  /// DELETING IS NOT JUST REMOVING A LABEL. A live row filed under the category
  /// would otherwise keep the stored name and read as if the category still
  /// existed; a trashed row would resurrect it on restore. Every transaction,
  /// live or trashed, is rewritten to Other of the SAME type, with both the id
  /// and the name snapshot cleared. Budgets for the category are REMOVED rather
  /// than merged into Other: merging would silently enlarge an unrelated Other
  /// limit, while removing states exactly what was removed.
  Future<int> deleteCustomCategory(String name) async {
    final wanted = name.trim().toLowerCase();
    for (final key in _expenseCategoriesBox.keys.toList()) {
      final stored = _expenseCategoriesBox.get(key);
      if (stored is! String) continue;
      final parsed = CustomCategory.fromStored(stored);
      if (parsed == null) continue;
      if (parsed.name.trim().toLowerCase() != wanted) continue;

      if (plansUsing(parsed.id).isNotEmpty) {
        throw StateError('Remove this category from its money plans first.');
      }
      final moved = await _reassignTransactionsToOther(parsed);
      await _removeBudgetsFor(parsed);
      await _expenseCategoriesBox.delete(key);
      return moved;
    }
    return 0;
  }

  /// Rewrites every row filed under [category] to Other of its own direction.
  Future<int> _reassignTransactionsToOther(CustomCategory category) async {
    var moved = 0;
    for (final key in _transactionsBox.keys.toList()) {
      final stored = _transactionsBox.get(key);
      if (stored == null) continue;
      final data = Map<String, dynamic>.from(stored);
      final Transaction row;
      try {
        row = Transaction.fromJson(data);
      } catch (_) {
        // An unreadable row must not stop the delete; it is left untouched.
        continue;
      }

      final isMatch = switch (row) {
        Expense e => _expenseBelongsTo(e, category),
        Income i => _incomeBelongsTo(i, category),
      };
      if (!isMatch) continue;

      final Transaction replacement = switch (row) {
        Expense e => e.copyWith(
          category: ExpenseCategory.other,
          clearCustomCategory: true,
        ),
        Income i => i.copyWith(
          category: IncomeCategory.other.name,
          clearCustomCategory: true,
        ),
      };
      await _transactionsBox.put(
        key,
        Map<String, dynamic>.from(replacement.toJson()),
      );
      moved++;
    }
    return moved;
  }

  static bool _expenseBelongsTo(Expense expense, CustomCategory category) {
    if (expense.category != ExpenseCategory.other) return false;
    final id = expense.customCategoryId?.trim().toLowerCase();
    if (id != null && id.isNotEmpty && category.identityIds.contains(id)) {
      return true;
    }
    final name = expense.customCategoryName?.trim().toLowerCase();
    if (name != null && name.isNotEmpty) {
      return category.identityNames.contains(name);
    }
    return false;
  }

  static bool _incomeBelongsTo(Income income, CustomCategory category) {
    final id = income.customCategoryId?.trim().toLowerCase();
    if (id != null && id.isNotEmpty && category.identityIds.contains(id)) {
      return true;
    }
    final categoryId = income.category.trim().toLowerCase();
    if (category.identityIds.contains(categoryId)) return true;
    final name = income.customCategoryName?.trim().toLowerCase();
    if (name != null && name.isNotEmpty) {
      return category.identityNames.contains(name);
    }
    return false;
  }

  /// Removes every budget limit that refers to [category], in any period.
  ///
  /// Budgets live in `SharedPreferences` as `budget_limit_cat:<id>:<period>`,
  /// and a category can have been filed under its stable id, its name-derived id
  /// or an alias, so the match is against every identity rather than the current
  /// id alone.
  Future<void> _removeBudgetsFor(CustomCategory category) async {
    if (!_initialized) return;
    final prefs = await SharedPreferences.getInstance();
    const prefix = 'budget_limit_';
    for (final key in prefs.getKeys().toList()) {
      if (!key.startsWith(prefix)) continue;
      final parsed = BudgetKey.parse(key.substring(prefix.length));
      if (parsed == null || parsed.isJourneyLevel) continue;
      if (category.identityIds.contains(parsed.label.trim().toLowerCase())) {
        await prefs.remove(key);
      }
    }
  }

  /// One-time mapping of legacy category NAMES on transactions to stable ids.
  ///
  /// A row written before [Transaction.customCategoryId] existed has only the
  /// name snapshot. This maps that name -- or any alias it was renamed through --
  /// to the category's id and persists it, so a later rename no longer depends on
  /// the text. It ONLY touches rows that have a custom name and no id, so it is
  /// idempotent, cannot rewrite a built-in category, and a second run does
  /// nothing. Unknown names are left alone: a category the user has not saved is
  /// still a real row, and inventing an id for it would be worse than leaving it.
  Future<int> migrateTransactionCategoryIds([
    List<CustomCategory>? categories,
  ]) async {
    final records = categories ?? await getCustomCategories();
    if (records.isEmpty) return 0;

    final byName = <String, CustomCategory>{};
    // Aliases FIRST, then current names, so a name that has since been reused by
    // a new category maps to the new one. A historical row filed under the old
    // name was already moved by its stable id when that rename happened; if it
    // somehow was not, the alias is the fallback and only when the name is not
    // currently taken.
    for (final category in records) {
      for (final alias in category.aliases) {
        byName[alias.trim().toLowerCase()] = category;
      }
    }
    for (final category in records) {
      byName[category.name.trim().toLowerCase()] = category;
    }

    var migrated = 0;
    for (final key in _transactionsBox.keys.toList()) {
      final stored = _transactionsBox.get(key);
      if (stored == null) continue;
      final data = Map<String, dynamic>.from(stored);
      if (data['customCategoryId'] != null) continue;
      final name = data['customCategoryName'];
      if (name is! String || name.trim().isEmpty) continue;

      final category = byName[name.trim().toLowerCase()];
      if (category == null) continue;
      data['customCategoryId'] = category.id;
      await _transactionsBox.put(key, data);
      migrated++;
    }
    return migrated;
  }

  /// Moves budget keys written under a category's old name/id onto its stable id.
  ///
  /// Returning-by-id is what makes a rename visible everywhere; this is the one
  /// repair needed for data written by a build that still derived ids from names.
  Future<int> migrateBudgetCategoryLabels() async {
    if (!_initialized) return 0;
    final categories = await getCustomCategories();
    if (categories.isEmpty) return 0;

    final target = <String, String>{};
    for (final category in categories) {
      for (final id in category.identityIds) {
        if (id != category.id.trim().toLowerCase()) {
          target[id] = category.id;
        }
      }
    }
    if (target.isEmpty) return 0;

    final prefs = await SharedPreferences.getInstance();
    const prefix = 'budget_limit_';
    var migrated = 0;
    for (final key in prefs.getKeys().toList()) {
      if (!key.startsWith(prefix)) continue;
      final parsed = BudgetKey.parse(key.substring(prefix.length));
      if (parsed == null || parsed.isJourneyLevel) continue;
      final stableId = target[parsed.label.trim().toLowerCase()];
      if (stableId == null) continue;
      final value = prefs.getInt(key);
      if (value == null) continue;
      final replacement =
          '$prefix${BudgetKey.forCategory(stableId, parsed.period).raw}';
      if (!prefs.containsKey(replacement)) {
        await prefs.setInt(replacement, value);
      }
      await prefs.remove(key);
      migrated++;
    }
    return migrated;
  }

  Future<void> clear() async {
    await _checklistsBox.clear();
    await _checklistItemsBox.clear();
    await _locationsBox.clear();
    await _locationLogsBox.clear();
    await _transactionsBox.clear();
    await _journeysBox.clear();
    await _expenseCategoriesBox.clear();
    await _plans.clear();
    await _schedules.clear();
    await _savingsGoalsBox.clear();
    await _journeyTracksBox.clear();
  }

  /// Every Hive box, as JSON-safe data, for a full backup.
  ///
  /// RAW BOXES, not the typed models. A model's `toJson` is the format that
  /// model writes; the box is the format that was actually stored, including
  /// fields a later build added or a restore must keep. Backing up the boxes
  /// means a restore is a restore, not a re-import that silently drops a key.
  Future<Map<String, dynamic>> exportBackup() async {
    return {
      'version': 1,
      'exportedAt': DateTime.now().toIso8601String(),
      'boxes': {
        checklistsBox: _jsonMap(_checklistsBox.toMap()),
        checklistItemsBox: _jsonMap(_checklistItemsBox.toMap()),
        locationsBox: _jsonMap(_locationsBox.toMap()),
        locationLogsBox: _jsonMap(_locationLogsBox.toMap()),
        transactionsBox: _jsonMap(_transactionsBox.toMap()),
        journeysBox: _jsonMap(_journeysBox.toMap()),
        expenseCategoriesBox: {
          for (final entry in _expenseCategoriesBox.toMap().entries)
            entry.key.toString(): entry.value,
        },
        plansBox: _jsonMap(_plans.toMap()),
        schedulesBox: _jsonMap(_schedules.toMap()),
        savingsGoalsBox: _jsonMap(_savingsGoalsBox.toMap()),
        journeyTracksBox: _jsonMap(_journeyTracksBox.toMap()),
      },
    };
  }

  /// Replaces every box from [data], the payload [exportBackup] produced.
  ///
  /// A missing box is restored as empty rather than left alone: a backup is a
  /// statement about the whole device, and a partial file must not leave the
  /// old records of one box under the new records of another.
  Future<void> importBackup(
    Map<String, dynamic> data, {
    bool validateRecords = true,
  }) async {
    final boxes = _decodeBackup(data, validateRecords: validateRecords);
    await clear();
    await _checklistsBox.putAll(boxes.records[checklistsBox]!);
    await _checklistItemsBox.putAll(boxes.records[checklistItemsBox]!);
    await _locationsBox.putAll(boxes.records[locationsBox]!);
    await _locationLogsBox.putAll(boxes.records[locationLogsBox]!);
    await _transactionsBox.putAll(boxes.records[transactionsBox]!);
    await _journeysBox.putAll(boxes.records[journeysBox]!);
    await _expenseCategoriesBox.putAll(boxes.categories);
    await _plans.putAll(boxes.records[plansBox]!);
    await _schedules.putAll(boxes.records[schedulesBox]!);
    await recoverSchedulePayments();
    await recoverPurchases();
    await _savingsGoalsBox.putAll(boxes.records[savingsGoalsBox]!);
    await _journeyTracksBox.putAll(boxes.records[journeyTracksBox]!);
    await Future.wait([
      _checklistsBox.flush(),
      _checklistItemsBox.flush(),
      _locationsBox.flush(),
      _locationLogsBox.flush(),
      _transactionsBox.flush(),
      _journeysBox.flush(),
      _expenseCategoriesBox.flush(),
      _plans.flush(),
      _schedules.flush(),
      _savingsGoalsBox.flush(),
      _journeyTracksBox.flush(),
    ]);
  }

  /// Reads every record using its normal decoder before the user confirms.
  static Map<String, int> validateBackup(Map<String, dynamic> data) {
    final boxes = _decodeBackup(data);
    return {
      for (final entry in boxes.records.entries) entry.key: entry.value.length,
      expenseCategoriesBox: boxes.categories.length,
    };
  }

  static ({
    Map<String, Map<String, Map<String, dynamic>>> records,
    Map<String, String> categories,
  })
  _decodeBackup(Map<String, dynamic> data, {bool validateRecords = true}) {
    final boxes = data['boxes'];
    final decoders = <String, Object? Function(String, Map<String, dynamic>)>{
      checklistsBox: (_, row) => Checklist.fromJson(row, const []),
      checklistItemsBox: (_, row) => ChecklistItem.fromJson(row),
      locationsBox: (_, row) => Location.fromJson(row),
      locationLogsBox: (_, row) => LocationLog.fromJson(row),
      transactionsBox: (_, row) => Transaction.fromJson(row),
      journeysBox: (_, row) => Journey.fromJson(row),
      plansBox: (_, row) => MoneyPlan.read(row),
      schedulesBox: (_, row) => Schedule.fromJson(row),
      savingsGoalsBox: (_, row) => SavingsGoal.fromJson(row),
      journeyTracksBox: JourneyTrack.fromJson,
    };
    if (boxes is! Map ||
        !boxes.keys.any(
          (key) => decoders.containsKey(key) || key == expenseCategoriesBox,
        )) {
      throw const FormatException('Backup contains no recognized data tables.');
    }

    Map<String, T> readBox<T>(String name, T Function(String, Object?) read) {
      if (!boxes.containsKey(name)) return {};
      final source = boxes[name];
      if (source is! Map) throw FormatException('Invalid table: $name.');
      final records = <String, T>{};
      for (final entry in source.entries) {
        final id = entry.key;
        if (id is! String || id.trim().isEmpty) {
          throw FormatException('Invalid record ID in $name.');
        }
        try {
          records[id] = read(id, entry.value);
        } on Object {
          throw FormatException('Invalid record in $name.');
        }
      }
      return records;
    }

    return (
      records: {
        for (final decoder in decoders.entries)
          decoder.key: readBox(decoder.key, (id, raw) {
            final record = Map<String, dynamic>.from(raw as Map);
            if (!validateRecords) return record;
            // The model can generate IDs for new entries. A stored row needs
            // its existing identity so links and later edits reach that row.
            final field = decoder.key == journeyTracksBox ? 'journeyId' : 'id';
            final storedId = record[field];
            if (storedId != null && storedId != id) {
              throw const FormatException('Record ID does not match its key.');
            }
            record[field] = id;
            final decoded = decoder.value(id, record);
            if (decoded is MoneyPlan) return decoded.toJson();
            if (decoded is JourneyTrack) {
              if (decoded.points.length != (record['points'] as List).length ||
                  decoded.gaps.length !=
                      (record['gaps'] as List? ?? []).length) {
                throw const FormatException('Invalid GPS samples.');
              }
            }
            return record;
          }),
      },
      categories: readBox(expenseCategoriesBox, (_, raw) => raw as String),
    );
  }

  static Map<String, dynamic> _jsonMap(Map<dynamic, dynamic> values) => {
    for (final entry in values.entries)
      entry.key.toString(): _jsonValue(entry.value),
  };

  static dynamic _jsonValue(dynamic value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is DateTime) return value.toIso8601String();
    if (value is Map) return _jsonMap(value);
    if (value is Iterable) return [for (final item in value) _jsonValue(item)];
    return value.toString();
  }

  /// How many records each box holds, so the settings screen can show the user
  /// what a wipe is about to destroy before they confirm it.
  ///
  /// Read-only. Counts the records themselves rather than deserialising them,
  /// so this stays cheap enough to call while the screen is being built.
  Future<StorageCounts> getStorageCounts() async {
    var trash = 0, archived = 0;
    for (final row in _transactionsBox.values) {
      if (_isTrashed(row)) {
        trash++;
      } else if (_isArchived(row)) {
        archived++;
      }
    }
    return StorageCounts(
      checklists: _checklistsBox.length,
      checklistItems: _checklistItemsBox.length,
      locations: _locationsBox.length,
      archivedPlaces: _locationsBox.values
          .where(
            (e) =>
                _isArchived(e) &&
                DateTime.tryParse(e['archivedAt'].toString()) != null,
          )
          .length,
      locationLogs: _locationLogsBox.length,
      // The RAW box length, trashed rows included: "Remove all data" has to
      // count everything it would actually delete, and a trashed record is
      // still a record on disk. The live/trashed split is reported separately.
      transactions: _transactionsBox.length,
      trashedTransactions: trash,
      archivedTransactions: archived,
      journeys: _journeysBox.length,
      customCategories: _expenseCategoriesBox.length,
      plans: _plans.length,
      schedules: _schedules.length,
      savingsGoals: _savingsGoalsBox.length,
      journeyTracks: _journeyTracksBox.length,
    );
  }
}

/// Record counts for every box [StorageService] owns.
class StorageCounts {
  const StorageCounts({
    required this.checklists,
    required this.checklistItems,
    required this.locations,
    required this.archivedPlaces,
    required this.locationLogs,
    required this.transactions,
    required this.trashedTransactions,
    required this.archivedTransactions,
    required this.journeys,
    required this.customCategories,
    this.plans = 0,
    this.schedules = 0,
    required this.savingsGoals,
    required this.journeyTracks,
  });

  final int checklists;
  final int checklistItems;

  /// Every place row on disk, live and archived.
  final int locations;

  /// The archived subset of [locations]. Drives the Settings entry, which is
  /// hidden when both this and [archivedTransactions] are zero — an entry
  /// leading to an empty screen teaches people the screen is not worth opening.
  ///
  /// Reported separately while [locations] stays the RAW box count: "Remove all
  /// data" has to count everything it would actually delete.
  final int archivedPlaces;

  final int locationLogs;

  /// Every transaction row on disk, live and trashed.
  final int transactions;

  /// The trashed subset of [transactions]. Drives the settings entry, which is
  /// hidden when this is zero — an entry leading to an empty screen teaches
  /// people the screen is not worth opening.
  final int trashedTransactions;

  /// The archived subset of [transactions], excluding trashed rows. Drives the
  /// Settings entry, which is hidden when this is zero for the same reason as
  /// the trash entry: an entry leading to an empty screen teaches people the
  /// screen is not worth opening.
  final int archivedTransactions;

  final int journeys;
  final int customCategories;
  final int plans;
  final int schedules;
  final int savingsGoals;

  /// Every recorded path. The first-run rule counts it: a user who has only
  /// recorded a route is still a returning user.
  final int journeyTracks;

  /// Everything [StorageService.clear] would delete.
  int get total =>
      checklists +
      checklistItems +
      locations +
      locationLogs +
      transactions +
      journeys +
      customCategories +
      plans +
      schedules +
      savingsGoals +
      journeyTracks;

  /// True when there is nothing to lose, so a destructive action can be
  /// disabled instead of offering a wipe that does nothing.
  bool get isEmpty => total == 0;
}
