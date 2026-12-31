import 'package:flutter/foundation.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/storage_service.dart';

/// The savings targets the user has set, and which one is active per period.
///
/// Holds NO money figures. Progress is measured from the ledger by
/// [TransactionProvider.netForWindow], so a target cannot disagree with the
/// transactions it is measured against.
///
/// Like budgets there is one active target per period. Unlike budgets the
/// replaced record is kept, inactive, rather than overwritten: a savings target
/// is a longer-lived intention than a monthly cap, and losing last month's
/// wording because this month's was typed is worse than one extra row on disk.
class SavingsProvider extends ChangeNotifier {
  SavingsProvider({SavingsGoalStore? storage})
    : _storage = storage ?? StorageService();

  final SavingsGoalStore _storage;
  final List<SavingsGoal> _goals = [];

  bool _isLoading = false;
  bool _loaded = false;
  bool get isInitialized => _loaded;
  String? _error;

  List<SavingsGoal> get goals => List.unmodifiable(_goals);
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// The one goal currently tracked for [period], or null when none is set.
  SavingsGoal? activeGoalFor(SavingsPeriod period) {
    for (final goal in _goals) {
      if (goal.period == period && goal.isActive) return goal;
    }
    return null;
  }

  Future<void> load() async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final stored = await _storage.getAllSavingsGoals();
      _goals
        ..clear()
        ..addAll(stored);
      _normaliseActives(stored);
      _loaded = true;
    } catch (e) {
      _error = 'Failed to load savings goals: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Saves [goal], making it the active target for its period.
  ///
  /// Any other active goal in the same period is DEACTIVATED, not deleted. A
  /// new active goal is written FIRST: if the process stops between the two
  /// writes, the worst case is two active goals that the next save repairs,
  /// rather than none.
  ///
  /// Returns whether the write reached storage, so the sheet can stay open on a
  /// failure instead of dismissing over a lost target.
  Future<bool> saveGoal(SavingsGoal goal) async {
    try {
      final index = _goals.indexWhere((g) => g.id == goal.id);
      if (index >= 0) {
        _goals[index] = goal;
      } else {
        _goals.add(goal);
      }
      await _storage.updateSavingsGoal(goal);

      if (goal.isActive) {
        for (var i = 0; i < _goals.length; i++) {
          final other = _goals[i];
          if (other.id == goal.id ||
              other.period != goal.period ||
              !other.isActive) {
            continue;
          }
          final replaced = other.copyWith(
            isActive: false,
            updatedAt: DateTime.now(),
          );
          _goals[i] = replaced;
          await _storage.updateSavingsGoal(replaced);
        }
      }

      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to save savings goal: $e';
      notifyListeners();
      return false;
    }
  }

  Future<bool> deleteGoal(String id) async {
    try {
      await _storage.deleteSavingsGoal(id);
      _goals.removeWhere((g) => g.id == id);
      notifyListeners();
      return true;
    } catch (e) {
      _error = 'Failed to delete savings goal: $e';
      notifyListeners();
      return false;
    }
  }

  /// Repairs a box that holds two active goals for one period.
  ///
  /// Only reachable from data written outside [saveGoal] — an interrupted
  /// replacement, or a future build. The most recently updated goal wins,
  /// matching what a replacement intended.
  void _normaliseActives(List<SavingsGoal> stored) {
    for (final period in SavingsPeriod.values) {
      final active =
          stored.where((g) => g.period == period && g.isActive).toList()
            ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      if (active.length < 2) continue;

      for (final extra in active.skip(1)) {
        final repaired = extra.copyWith(isActive: false);
        final index = _goals.indexWhere((g) => g.id == extra.id);
        if (index >= 0) _goals[index] = repaired;
        // Best-effort: a failed repair must not hide the goals that loaded.
        _storage.updateSavingsGoal(repaired).ignore();
      }
    }
  }
}
