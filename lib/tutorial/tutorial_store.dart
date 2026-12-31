import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/tutorial_session.dart';

/// The tutorial's preferences and the first-run rule.
///
/// Persists whether the first-run tour started, which missions finished, a
/// diagnostics hint and the crash marker.
/// Step progress is deliberately absent, so a killed app never resumes in the
/// middle of a mission with stale practice data.
class TutorialKeys {
  TutorialKeys._();

  /// Written when first-run practice starts. Retains the legacy preference
  /// name so users who answered the old prompt are recognised.
  static const String promptDismissed = 'tutorial.v1.prompt_dismissed';

  /// Mission ids that reached the complete card.
  static const String completed = 'tutorial.v1.completed';

  /// Present only while a practice session is open.
  static const String sessionOpen = TutorialSession.sessionOpenKey;

  /// The last mission started or finished. Diagnostics only.
  static const String lastMission = 'tutorial.v1.last_mission';
}

class TutorialStore {
  TutorialStore._();

  /// The user settings that mean "this install has been used".
  ///
  /// Explicit rather than prefix-matched. [notificationPermissionAsked] and the
  /// scheduled-reminder keys are written by the app itself on a fresh install,
  /// so treating either as intent would suppress the prompt for the one user it
  /// exists for.
  static const Set<String> userSettingKeys = {
    'currency_name',
    'currency',
    'theme_mode',
    'theme_palette_name',
    'theme_palette',
    'number_style',
    'hide_widget_amounts',
    'enable_map',
    'record_trip_path',
    'auto_save_stops',
    'saved_place_notice_dismissed',
    'reminder_transaction_enabled',
    'reminder_transaction_minutes',
    'reminder_transaction_times',
    'reminder_journey_enabled',
    'reminder_journey_minutes',
    'reminder_journey_times',
  };

  /// Reminder times the settings provider writes on a first launch.
  ///
  /// `SettingsProvider.load()` persists the default times before the first
  /// frame, so their mere presence is not user intent. They count only when the
  /// stored list differs from the default the provider itself wrote.
  static const String _transactionReminderTimesKey =
      'reminder_transaction_times';
  static const String _journeyReminderTimesKey = 'reminder_journey_times';
  static const String _defaultTransactionReminder = '1200';
  static const String _defaultJourneyReminder = '480';

  static bool _isUntouchedReminderTimes(
    SharedPreferences prefs,
    String key,
    String defaultValue,
  ) {
    final value = prefs.get(key);
    return value is List &&
        value.length == 1 &&
        value.first.toString() == defaultValue;
  }

  /// Whether the first-run tour may start.
  ///
  /// A returning install is any install with a record of any kind — including a
  /// recorded path, which [StorageCounts.journeyTracks] now counts — or any
  /// saved user setting. An open session marker also answers false: the run is
  /// not fresh, and the launch cleanup is what removes the marker.
  static Future<bool> shouldPrompt() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(TutorialKeys.promptDismissed) == true) return false;
    if (prefs.containsKey(TutorialKeys.sessionOpen)) return false;
    for (final key in userSettingKeys) {
      if (!prefs.containsKey(key)) continue;
      // The provider writes these two defaults on a genuinely fresh install.
      if (key == _transactionReminderTimesKey &&
          _isUntouchedReminderTimes(prefs, key, _defaultTransactionReminder)) {
        continue;
      }
      if (key == _journeyReminderTimesKey &&
          _isUntouchedReminderTimes(prefs, key, _defaultJourneyReminder)) {
        continue;
      }
      return false;
    }
    if (prefs.getKeys().any((key) => key.startsWith('budget_limit_'))) {
      return false;
    }

    final counts = await StorageService().getStorageCounts();
    return counts.isEmpty;
  }

  /// Opting out leaves no completion or last-mission history.
  static Future<void> dismiss() async {
    await (await SharedPreferences.getInstance()).setBool(
      TutorialKeys.promptDismissed,
      true,
    );
  }

  /// The user started a mission.
  static Future<void> markStarted(String missionId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(TutorialKeys.promptDismissed, true);
    await prefs.setString(TutorialKeys.lastMission, missionId);
  }

  /// A mission reached its complete card.
  static Future<void> markCompleted(String missionId) async {
    final prefs = await SharedPreferences.getInstance();
    final done =
        prefs.getStringList(TutorialKeys.completed) ?? const <String>[];
    if (!done.contains(missionId)) {
      await prefs.setStringList(TutorialKeys.completed, [...done, missionId]);
    }
    await prefs.setString(TutorialKeys.lastMission, missionId);
  }

  /// Mission ids that have been completed at least once.
  static Future<List<String>> completedMissions() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(TutorialKeys.completed) ?? const <String>[];
  }

  /// Clears only the tutorial's own markers.
  ///
  /// Only the tour's decisions are removed: the dismissed flag, the mission
  /// history and the last-mission hint. Records, user settings, the appearance
  /// setup marker and an open practice session are deliberately untouched — a
  /// reset is about the tour's memory, not the user's data.
  static Future<void> resetTour() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(TutorialKeys.promptDismissed);
    await prefs.remove(TutorialKeys.completed);
    await prefs.remove(TutorialKeys.lastMission);
  }
}
