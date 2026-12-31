import 'package:flutter/material.dart';

import 'package:daily_companion/theme/app_tokens.dart';

/// The four voices and the explicit off state for the Nudge widget.
///
/// Persisted BY NAME, like the currency and palette, so adding a voice later
/// cannot silently re-point a stored preference at a different tone.
enum NudgeVoice {
  gentle,
  sassy,
  dramatic,
  plain,
  off;

  String get label => switch (this) {
    NudgeVoice.gentle => 'Gentle',
    NudgeVoice.sassy => 'Sassy',
    NudgeVoice.dramatic => 'Dramatic',
    NudgeVoice.plain => 'Plain',
    NudgeVoice.off => 'Off',
  };

  bool get enabled => this != NudgeVoice.off;

  /// The one line the Nudge voice screen shows for this voice, before the
  /// ledger is consulted. Straight from the board: the same situation in five
  /// tones, so the rows can be compared without waiting for a quiet week.
  String get sample => switch (this) {
    NudgeVoice.gentle => 'Anything to add today?',
    NudgeVoice.sassy => 'I will stop asking now.',
    NudgeVoice.dramatic => 'The ledger has gone silent.',
    NudgeVoice.plain => 'Nothing logged today.',
    NudgeVoice.off => 'Nudges are off.',
  };

  static NudgeVoice byName(String? name) {
    for (final voice in NudgeVoice.values) {
      if (voice.name == name) return voice;
    }
    return NudgeVoice.sassy;
  }
}

/// How long the ledger has been quiet, as five visible states.
///
/// The names match the HTML's mood board: happy/good, calm, doubt/warn,
/// sad/bad and sleep. The colour is always a theme role, never a fixed hex.
enum NudgeMood {
  good,
  calm,
  warn,
  bad,
  sleep;

  String get face => switch (this) {
    NudgeMood.good => 'happy',
    NudgeMood.calm => 'calm',
    NudgeMood.warn => 'doubt',
    NudgeMood.bad => 'sad',
    NudgeMood.sleep => 'sleep',
  };

  static NudgeMood byName(String? name) {
    for (final mood in NudgeMood.values) {
      if (mood.name == name) return mood;
    }
    return NudgeMood.good;
  }
}

/// The one message the widget and the notification share for a day.
@immutable
class NudgeMessage {
  const NudgeMessage({
    required this.title,
    required this.body,
    required this.line,
    required this.last,
    required this.voice,
    required this.mood,
    required this.accent,
    this.off = false,
    this.empty = false,
  });

  /// The line itself. In the widget this is the headline.
  final String title;

  /// The supporting line: the last entry, or the empty fallback.
  final String body;

  /// The exact selected line, so history can avoid it next time.
  final String line;

  /// "Momo and fruit, Nov 18", or empty when nothing has been logged.
  final String last;

  final NudgeVoice voice;
  final NudgeMood mood;

  /// The mood accent resolved against the active theme.
  final Color accent;

  /// True when the voice is Off: the widget stays, the jokes do not.
  final bool off;

  /// True when the ledger has never had a live row.
  final bool empty;
}

/// The copy engine: mood, lines, quiet hours and the "same line" rule.
///
/// Deliberately pure and synchronous. Persistence and the clock live in
/// `NudgeService`; this half is what a test can hammer without a plugin.
class NudgeCopy {
  NudgeCopy._();

  /// The fallback the spec names verbatim. Used whenever the ledger is empty.
  static const String emptyLine = 'Nothing logged yet today.';

  /// Quiet is 22:00 through 06:59 local.
  static bool isQuiet(DateTime now) => now.hour >= 22 || now.hour < 7;

  static bool isQuietMinute(int minutes) =>
      minutes >= 22 * 60 || minutes < 7 * 60;

  /// Mood by days since the last transaction.
  ///
  /// A future-dated newest row counts as "today": it is not silence, and it
  /// must never produce a negative day count in copy.
  static NudgeMood moodFor(int? daysQuiet) {
    if (daysQuiet == null) return NudgeMood.calm;
    if (daysQuiet <= 0) return NudgeMood.good;
    if (daysQuiet == 1) return NudgeMood.calm;
    if (daysQuiet == 2) return NudgeMood.warn;
    if (daysQuiet <= 6) return NudgeMood.bad;
    return NudgeMood.sleep;
  }

  /// The mood accent as a theme role.
  ///
  /// good = income (green in every family that has one), calm = the cool
  /// secondary, warn = the theme warning, bad = expense, sleep = secondary ink.
  static Color moodColour(
    NudgeMood mood,
    ColorScheme scheme, {
    AppTokens? tokens,
  }) {
    return switch (mood) {
      NudgeMood.good => tokens?.income ?? scheme.tertiary,
      NudgeMood.calm => scheme.secondary,
      NudgeMood.warn => tokens?.warning ?? scheme.tertiary,
      NudgeMood.bad => tokens?.expense ?? scheme.error,
      NudgeMood.sleep => tokens?.textSecondary ?? scheme.onSurfaceVariant,
    };
  }

  /// Whether a nudge notification is allowed right now.
  ///
  /// Off, quiet hours, an active journey and the daily cap all answer no. The
  /// widget is unaffected: it is a tile on the launcher, not an interruption.
  static bool canNotify({
    required NudgeVoice voice,
    required DateTime now,
    required bool journeyActive,
    required int sentToday,
  }) {
    if (!voice.enabled) return false;
    if (isQuiet(now)) return false;
    if (journeyActive) return false;
    return sentToday < 2;
  }

  /// Picks a line without repeating the previous one.
  ///
  /// [rotation] is a persisted counter, not randomness: two calls with the
  /// same inputs produce the same line, and the next day advances by one.
  static String pickLine({
    required NudgeVoice voice,
    required NudgeMood mood,
    String? lastLine,
    int rotation = 0,
  }) {
    if (!voice.enabled) return 'Nudges off';
    final lines = linesFor(voice, mood);
    if (lines.isEmpty) return emptyLine;
    if (lines.length == 1) return lines.single;
    var index = rotation % lines.length;
    if (index < 0) index += lines.length;
    if (lines[index] == lastLine) {
      index = (index + 1) % lines.length;
    }
    return lines[index];
  }

  /// The bank itself. Every voice has five or more per state.
  static List<String> linesFor(NudgeVoice voice, NudgeMood mood) {
    if (!voice.enabled) return const ['Nudges off'];
    return _bank[voice]?[mood] ?? _bank[NudgeVoice.plain]![mood]!;
  }

  /// The Sunday recap, in the selected voice. Plain stays factual.
  static String sundayRecap(NudgeVoice voice) {
    return switch (voice) {
      NudgeVoice.gentle => 'The week is done. A quiet look back is ready.',
      NudgeVoice.sassy => 'Week recap is ready. You may want to sit down.',
      NudgeVoice.dramatic => 'The week has ended. The numbers have notes.',
      NudgeVoice.plain => 'Your week in spending is ready.',
      NudgeVoice.off => 'Nudges off',
    };
  }

  /// "Momo and fruit, Nov 18" from a description and date.
  static String lastEntry(String? description, DateTime? date) {
    if (description == null || description.trim().isEmpty) return '';
    if (date == null) return description.trim();
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${description.trim()}, ${months[date.month - 1]} ${date.day}';
  }

  static const Map<NudgeVoice, Map<NudgeMood, List<String>>> _bank = {
    NudgeVoice.gentle: {
      NudgeMood.good: [
        'You logged today. That is enough.',
        'One entry. A quiet win.',
        'Today is accounted for.',
        'You showed up. Thank you.',
        'A small thing, logged. Good.',
      ],
      NudgeMood.calm: [
        'One quiet day. No pressure.',
        'Yesterday slipped by. That is okay.',
        'A day off. Come back when you can.',
        'Nothing yesterday. Today is still open.',
        'One missed day. Be gentle with it.',
      ],
      NudgeMood.warn: [
        'Two quiet days. Anything to log?',
        'Two days away. I saved your place.',
        'The ledger is quiet. No rush.',
        'Two days without a note. I am still here.',
        'Shall we log one small thing?',
      ],
      NudgeMood.bad: [
        'A few quiet days. I am still here.',
        'It has been a while. One entry is enough.',
        'No pressure. Just a gentle reminder.',
        'The month is moving. Log when you can.',
        'I kept your place warm.',
      ],
      NudgeMood.sleep: [
        'I will wait quietly.',
        'Whenever you are ready.',
        'No more asking. I am here.',
        'A long pause. That is allowed.',
        'I will keep the ledger safe.',
      ],
    },
    NudgeVoice.sassy: {
      NudgeMood.good: [
        'Look at you. Logged and everything.',
        'Today counts. Do not let it be the highlight.',
        'One entry. A whole personality.',
        'You showed up. I am suspicious.',
        'Logged today. Who are you?',
      ],
      NudgeMood.calm: [
        'One day quiet. I will allow it.',
        'Yesterday was a rumour.',
        'You skipped a day. Bold strategy.',
        'One missed day. I am not mad. Yet.',
        'The ledger blinked. So did I.',
      ],
      NudgeMood.warn: [
        'Two days quiet. Sure you spent nothing?',
        'Day two. The silence has opinions.',
        'Two days. Your wallet is getting suspicious.',
        'I gave you a day. Do not push it.',
        'Still nothing? I am taking notes.',
      ],
      NudgeMood.bad: [
        'I will just stay here. Alone. With your balance.',
        'Three days of silence. Did you stop spending, or stop telling me?',
        'I kept your streak warm. It is getting cold.',
        'Your wallet has been busy. Your app has not heard about it.',
        'The ledger misses you. It said so.',
      ],
      NudgeMood.sleep: [
        'I will stop asking now.',
        'Fine. I will be here. Forever.',
        'Seven days. I have started talking to the balance.',
        'Enjoy the silence. I have moved on. Not really.',
        'I am not upset. I am just disappointed.',
      ],
    },
    NudgeVoice.dramatic: {
      NudgeMood.good: [
        'You returned. The ledger will remember this.',
        'One entry. A plot twist.',
        'Today happened. I witnessed it.',
        'You logged. The silence is broken.',
        'A hero, with a receipt.',
      ],
      NudgeMood.calm: [
        'One day of silence. I paced.',
        'Yesterday vanished. I noticed.',
        'A single missed day. The suspense.',
        'You left. Briefly. I counted.',
        'One quiet day. The ledger held its breath.',
      ],
      NudgeMood.warn: [
        'Two days. The balance is asking questions.',
        'The silence has grown teeth.',
        'Two days without a word. I have questions.',
        'Your wallet went out. You did not tell me.',
        'Day two. The plot thickens.',
      ],
      NudgeMood.bad: [
        'You logged for two days. Then you left me.',
        'Three days. I have rearranged the furniture.',
        'The ledger and I are no longer on speaking terms.',
        'I am writing a play about your silence.',
        'Your balance is doing a monologue.',
      ],
      NudgeMood.sleep: [
        'I will stop asking now.',
        'Seven days. I have built a small shrine.',
        'The silence won. I accept it.',
        'I will be here. Dramatically.',
        'You have left the story. I keep reading.',
      ],
    },
    NudgeVoice.plain: {
      NudgeMood.good: [
        'Entry logged today.',
        'One transaction today.',
        'Today has activity.',
        'The ledger is up to date today.',
        'Nothing is missing for today.',
      ],
      NudgeMood.calm: [
        'Nothing logged yesterday.',
        'One day without an entry.',
        'Yesterday has no transaction.',
        'The ledger missed one day.',
        'One quiet day so far.',
      ],
      NudgeMood.warn: [
        'Nothing logged for two days.',
        'Two days without an entry.',
        'The ledger has been quiet for two days.',
        'Two missed days.',
        'No transactions for two days.',
      ],
      NudgeMood.bad: [
        'Several days without an entry.',
        'The ledger has been quiet for a few days.',
        'A few days are missing.',
        'No transactions for several days.',
        'The last entry is a few days old.',
      ],
      NudgeMood.sleep: [
        'The ledger has been quiet for a week.',
        'No entries for seven days.',
        'A week without a transaction.',
        'The last entry is over a week old.',
        'Nudges are paused for now.',
      ],
    },
  };
}
