import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:daily_companion/tutorial/practice_seed.dart';

/// Opens and closes a practice session, and cleans one up after a crash.
///
/// The practice boxes are the second [StorageService] instance: a prefix on the
/// same Hive directory, never a second path. A temp path would move the real
/// boxes with it and rerun `LocationInsightService` over data the tour must not
/// touch.
///
/// The marker is written BEFORE any practice work. If the process dies mid-tour
/// the next launch sees it and empties the practice boxes; without it a stale
/// row could survive every future launch.
class TutorialSession {
  TutorialSession._();

  /// Present only while a session is open.
  static const String sessionOpenKey = 'tutorial.v1.session_open';

  static bool _active = false;
  static bool _ending = false;

  static bool get isActive => _active;

  /// Starts a session: marker, practice boxes, clear, seed, gate on.
  ///
  /// Idempotent. A second call while the session is open does nothing, so a
  /// double tap cannot clear the records the user is working with.
  static Future<void> start() async {
    if (_active) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(sessionOpenKey, true);

    final storage = StorageService.practice();
    await storage.initializePractice();
    await storage.clearPractice();
    await PracticeSeed.seed(storage);

    _active = true;
    PracticeMode.active = true;
  }

  /// Ends a session: gate off, practice data cleared, marker removed.
  ///
  /// Idempotent, and guarded against re-entry: a rapid double Skip runs the
  /// cleanup once. If neither the flag nor the marker says a session exists
  /// there is nothing to clear, but the static gate is still put back to false
  /// so a stale flag cannot outlive its session.
  static Future<void> end() async {
    if (_ending) return;
    final prefs = await SharedPreferences.getInstance();
    final marked = prefs.getBool(sessionOpenKey) == true;
    if (!_active && !marked) {
      PracticeMode.active = false;
      return;
    }

    _ending = true;
    try {
      _active = false;
      PracticeMode.active = false;
      final storage = StorageService.practice();
      if (storage.isInitialized) await storage.clearPractice();
      await prefs.remove(sessionOpenKey);
    } finally {
      _ending = false;
    }
  }

  /// Clears practice data left behind by a process that died mid-tour.
  ///
  /// Runs from `main()` after the real storage is open and before the first
  /// frame, so Home never renders a practice row and the prompt can tell a
  /// crashed run from a fresh install.
  static Future<void> cleanupOnLaunch() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(sessionOpenKey) != true) return;

    final storage = StorageService.practice();
    await storage.initializePractice();
    await storage.clearPractice();
    await prefs.remove(sessionOpenKey);
    _active = false;
    PracticeMode.active = false;
  }
}
