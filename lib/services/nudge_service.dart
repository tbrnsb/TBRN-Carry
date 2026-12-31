import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/home_widget_snapshot.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/theme/app_tokens.dart';

/// Resolves today's nudge line once and reuses it.
///
/// The widget and the notification have to say the same thing, and a line must
/// never appear twice in a row. Both facts need storage, because the widget
/// refresh and the reminder sync are separate calls. This service is the single
/// place that reads and writes that state.
class NudgeService {
  NudgeService._();

  static const String _cacheKey = 'nudge_message_cache';
  static const String _lastLineKey = 'nudge_last_line';
  static const String _rotationKey = 'nudge_rotation';

  /// How many days ago the newest live row was. Null when there is no row,
  /// and clamped at 0 for a future-dated row.
  static int? daysQuietFor(TransactionProvider transactions, DateTime now) {
    final ledger = transactions.allLiveMyLedgerTransactions();
    if (ledger.isEmpty) return null;
    final newest = ledger
        .map((row) => row.date)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    final today = DateTime(now.year, now.month, now.day);
    final lastDay = DateTime(newest.year, newest.month, newest.day);
    final days = today.difference(lastDay).inDays;
    return days < 0 ? 0 : days;
  }

  /// The newest live row's description and date, or null when absent.
  static ({String label, DateTime date})? lastEntryFor(
    TransactionProvider transactions,
  ) {
    final ledger = transactions.allLiveMyLedgerTransactions();
    if (ledger.isEmpty) return null;
    final newest = ledger.reduce((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate >= 0 ? a : b;
      return a.createdAt.isAfter(b.createdAt) ? a : b;
    });
    return (
      label: NudgeCopy.lastEntry(newest.description, newest.date),
      date: newest.date,
    );
  }

  /// The message for [now]'s calendar day, cached until the inputs change.
  ///
  /// [hasLedger] false selects the spec's literal fallback. Off selects the
  /// sleep mood and the "Nudges off" line but keeps the widget alive.
  static Future<NudgeMessage> resolve({
    required SettingsProvider settings,
    required int? daysQuiet,
    required ({String label, DateTime date})? lastEntry,
    required bool hasLedger,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final voice = settings.nudgeVoice;
    final mood = voice.enabled ? NudgeCopy.moodFor(daysQuiet) : NudgeMood.sleep;
    final last = lastEntry?.label ?? '';
    final accent = _accent(settings, mood);

    if (!voice.enabled) {
      return NudgeMessage(
        title: 'Nudges off',
        body: last.isEmpty ? NudgeCopy.emptyLine : 'Last entry $last',
        line: 'Nudges off',
        last: last,
        voice: voice,
        mood: mood,
        accent: accent,
        off: true,
        empty: !hasLedger,
      );
    }

    if (!hasLedger) {
      return NudgeMessage(
        title: NudgeCopy.emptyLine,
        body: NudgeCopy.emptyLine,
        line: NudgeCopy.emptyLine,
        last: '',
        voice: voice,
        mood: mood,
        accent: accent,
        empty: true,
      );
    }

    final dayKey = '${at.year}-${at.month}-${at.day}';
    final cacheKey = '$dayKey|${voice.name}|${mood.name}|$last';
    final prefs = await SharedPreferences.getInstance();
    final cached = _readCache(prefs);
    if (cached != null && cached.cacheKey == cacheKey) {
      return NudgeMessage(
        title: cached.title,
        body: cached.body,
        line: cached.line,
        last: last,
        voice: voice,
        mood: mood,
        accent: accent,
      );
    }

    final previous = prefs.getString(_lastLineKey);
    final rotation = prefs.getInt(_rotationKey) ?? 0;
    final line = NudgeCopy.pickLine(
      voice: voice,
      mood: mood,
      lastLine: previous,
      rotation: rotation,
    );
    final body = last.isEmpty ? NudgeCopy.emptyLine : 'Last entry $last';
    await prefs.setString(_lastLineKey, line);
    await prefs.setInt(_rotationKey, rotation + 1);
    await prefs.setString(
      _cacheKey,
      jsonEncode({'key': cacheKey, 'title': line, 'body': body, 'line': line}),
    );

    return NudgeMessage(
      title: line,
      body: body,
      line: line,
      last: last,
      voice: voice,
      mood: mood,
      accent: accent,
    );
  }

  /// The same line, for a notification that fires today.
  ///
  /// Returns null when the voice is off, the clock is quiet, a journey is
  /// active, or the two-a-day cap has already been reached.
  static Future<NudgeMessage?> forNotification({
    required SettingsProvider settings,
    required int? daysQuiet,
    required ({String label, DateTime date})? lastEntry,
    required bool hasLedger,
    required bool journeyActive,
    required int sentToday,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    if (!NudgeCopy.canNotify(
      voice: settings.nudgeVoice,
      now: at,
      journeyActive: journeyActive,
      sentToday: sentToday,
    )) {
      return null;
    }
    return resolve(
      settings: settings,
      daysQuiet: daysQuiet,
      lastEntry: lastEntry,
      hasLedger: hasLedger,
      now: at,
    );
  }

  /// The mood accent as `#AARRGGBB` for the snapshot and the native coin.
  static String accentHex(SettingsProvider settings, NudgeMood mood) =>
      homeWidgetHex(_accent(settings, mood));

  static _CachedNudge? _readCache(SharedPreferences prefs) {
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final key = json['key'] as String?;
      final title = json['title'] as String?;
      final body = json['body'] as String?;
      final line = json['line'] as String?;
      if (key == null || title == null || body == null || line == null) {
        return null;
      }
      return _CachedNudge(key, title, body, line);
    } catch (_) {
      return null;
    }
  }

  static Color _accent(SettingsProvider settings, NudgeMood mood) {
    final theme = settings.activeTheme;
    return NudgeCopy.moodColour(
      mood,
      theme.colorScheme,
      tokens: theme.extension<AppTokens>(),
    );
  }
}

class _CachedNudge {
  const _CachedNudge(this.cacheKey, this.title, this.body, this.line);

  final String cacheKey;
  final String title;
  final String body;
  final String line;
}
