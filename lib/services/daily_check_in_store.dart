import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/daily_check_in.dart';
import '../tutorial/practice_mode.dart';

/// Stores civil days only, using the same preferences instance as app backup.
/// There are no links to transactions, places, trips, packs or identifiers.
class DailyCheckInStore {
  DailyCheckInStore(this._prefs);

  static const preferenceKey = 'daily_check_in.v1.days';
  static final _revision = ValueNotifier<int>(0);
  static ValueListenable<int> get revision => _revision;
  static bool _writing = false;

  final SharedPreferences _prefs;

  Set<int> _savedDays() {
    final values = _prefs.get(preferenceKey);
    if (values is! List) return {};
    return {
      for (final day in values.whereType<String>().map(int.tryParse).nonNulls)
        if (day >= DailyCheckIn.minDay && day <= DailyCheckIn.maxDay) day,
    };
  }

  DailyCheckIn read(DateTime now) =>
      DailyCheckIn(PracticeMode.active ? const [] : _savedDays(), now);

  /// Returns false for a repeated tap or practice action. Read the latest
  /// stored value at commit time so restore and day rollover stay coherent.
  Future<bool> checkIn(DateTime now) async {
    if (PracticeMode.active || _writing) return false;
    final day = DailyCheckIn.dayNumber(now);
    if (day < DailyCheckIn.minDay || day > DailyCheckIn.maxDay) return false;

    final days = _savedDays();
    if (!days.add(day)) return false;
    final encoded = (days.toList()..sort()).map((day) => '$day').toList();
    _writing = true;
    try {
      if (!await _prefs.setStringList(preferenceKey, encoded)) {
        throw StateError('Could not save check-in.');
      }
      _revision.value++;
      return true;
    } catch (_) {
      // SharedPreferences updates its in-memory cache before the write.
      await _prefs.reload();
      rethrow;
    } finally {
      _writing = false;
    }
  }
}
