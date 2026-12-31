import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/nudge_copy.dart';
import 'package:daily_companion/services/nudge_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('the line bank', () {
    test('every voice has five or more lines per mood', () {
      for (final voice in NudgeVoice.values) {
        if (!voice.enabled) continue;
        for (final mood in NudgeMood.values) {
          expect(
            NudgeCopy.linesFor(voice, mood).length,
            greaterThanOrEqualTo(5),
            reason: '${voice.name}/${mood.name} needs 5+ lines',
          );
          expect(
            NudgeCopy.linesFor(voice, mood).toSet().length,
            NudgeCopy.linesFor(voice, mood).length,
            reason: '${voice.name}/${mood.name} repeats a line',
          );
        }
      }
    });

    test('a line never repeats twice in a row', () {
      final lines = NudgeCopy.linesFor(NudgeVoice.sassy, NudgeMood.bad);
      var last = lines.first;
      for (var rotation = 0; rotation < 50; rotation++) {
        final next = NudgeCopy.pickLine(
          voice: NudgeVoice.sassy,
          mood: NudgeMood.bad,
          lastLine: last,
          rotation: rotation,
        );
        expect(next, isNot(last));
        last = next;
      }
    });

    test('Off has no joke and no notification', () {
      expect(
        NudgeCopy.pickLine(voice: NudgeVoice.off, mood: NudgeMood.bad),
        'Nudges off',
      );
      expect(
        NudgeCopy.canNotify(
          voice: NudgeVoice.off,
          now: DateTime(2026, 12, 8, 12),
          journeyActive: false,
          sentToday: 0,
        ),
        isFalse,
      );
    });

    test('quiet hours and an active journey suppress the notification', () {
      final noon = DateTime(2026, 12, 8, 12);
      expect(
        NudgeCopy.canNotify(
          voice: NudgeVoice.sassy,
          now: noon,
          journeyActive: false,
          sentToday: 0,
        ),
        isTrue,
      );
      expect(
        NudgeCopy.canNotify(
          voice: NudgeVoice.sassy,
          now: DateTime(2026, 12, 8, 23),
          journeyActive: false,
          sentToday: 0,
        ),
        isFalse,
      );
      expect(
        NudgeCopy.canNotify(
          voice: NudgeVoice.sassy,
          now: noon,
          journeyActive: true,
          sentToday: 0,
        ),
        isFalse,
      );
      expect(
        NudgeCopy.canNotify(
          voice: NudgeVoice.sassy,
          now: noon,
          journeyActive: false,
          sentToday: 2,
        ),
        isFalse,
      );
    });

    test('quiet minute boundary is 22:00 through 06:59', () {
      expect(NudgeCopy.isQuietMinute(22 * 60), isTrue);
      expect(NudgeCopy.isQuietMinute(6 * 60 + 59), isTrue);
      expect(NudgeCopy.isQuietMinute(7 * 60), isFalse);
      expect(NudgeCopy.isQuietMinute(21 * 60 + 59), isFalse);
    });
  });

  group('mood by days missed', () {
    test('today is good and the thresholds match the spec', () {
      expect(NudgeCopy.moodFor(0), NudgeMood.good);
      expect(NudgeCopy.moodFor(-1), NudgeMood.good);
      expect(NudgeCopy.moodFor(1), NudgeMood.calm);
      expect(NudgeCopy.moodFor(2), NudgeMood.warn);
      expect(NudgeCopy.moodFor(3), NudgeMood.bad);
      expect(NudgeCopy.moodFor(6), NudgeMood.bad);
      expect(NudgeCopy.moodFor(7), NudgeMood.sleep);
      expect(NudgeCopy.moodFor(30), NudgeMood.sleep);
    });
  });

  group('the resolver', () {
    Future<SettingsProvider> settings() async {
      final provider = SettingsProvider();
      await provider.load();
      return provider;
    }

    test('an empty ledger uses the exact fallback', () async {
      final message = await NudgeService.resolve(
        settings: await settings(),
        daysQuiet: null,
        lastEntry: null,
        hasLedger: false,
        now: DateTime(2026, 12, 8, 12),
      );

      expect(message.title, 'Nothing logged yet today.');
      expect(message.body, 'Nothing logged yet today.');
      expect(message.empty, isTrue);
    });

    test('Off keeps the widget but shows the sleep coin and no joke', () async {
      final provider = await settings();
      await provider.setNudgeVoice(NudgeVoice.off);

      final message = await NudgeService.resolve(
        settings: provider,
        daysQuiet: 3,
        lastEntry: (
          label: 'Momo and fruit, Nov 18',
          date: DateTime(2026, 11, 18),
        ),
        hasLedger: true,
        now: DateTime(2026, 12, 8, 12),
      );

      expect(message.title, 'Nudges off');
      expect(message.mood, NudgeMood.sleep);
      expect(message.off, isTrue);
    });

    test(
      'the widget and the notification share one line for the day',
      () async {
        final provider = await settings();
        final now = DateTime(2026, 12, 8, 12);
        final entry = (
          label: 'Momo and fruit, Nov 18',
          date: DateTime(2026, 11, 18),
        );

        final widget = await NudgeService.resolve(
          settings: provider,
          daysQuiet: 3,
          lastEntry: entry,
          hasLedger: true,
          now: now,
        );
        final notification = await NudgeService.forNotification(
          settings: provider,
          daysQuiet: 3,
          lastEntry: entry,
          hasLedger: true,
          journeyActive: false,
          sentToday: 0,
          now: now,
        );

        expect(notification, isNotNull);
        expect(notification!.title, widget.title);
        expect(notification.body, widget.body);
      },
    );

    test('the notification is suppressed by quiet, journey and Off', () async {
      final provider = await settings();
      final entry = (
        label: 'Momo and fruit, Nov 18',
        date: DateTime(2026, 11, 18),
      );

      expect(
        await NudgeService.forNotification(
          settings: provider,
          daysQuiet: 3,
          lastEntry: entry,
          hasLedger: true,
          journeyActive: true,
          sentToday: 0,
          now: DateTime(2026, 12, 8, 12),
        ),
        isNull,
      );
      expect(
        await NudgeService.forNotification(
          settings: provider,
          daysQuiet: 3,
          lastEntry: entry,
          hasLedger: true,
          journeyActive: false,
          sentToday: 0,
          now: DateTime(2026, 12, 8, 23),
        ),
        isNull,
      );

      await provider.setNudgeVoice(NudgeVoice.off);
      expect(
        await NudgeService.forNotification(
          settings: provider,
          daysQuiet: 3,
          lastEntry: entry,
          hasLedger: true,
          journeyActive: false,
          sentToday: 0,
          now: DateTime(2026, 12, 8, 12),
        ),
        isNull,
      );
    });

    test('a new day can advance the line while never repeating', () async {
      final provider = await settings();
      final entry = (
        label: 'Momo and fruit, Nov 18',
        date: DateTime(2026, 11, 18),
      );
      final first = await NudgeService.resolve(
        settings: provider,
        daysQuiet: 3,
        lastEntry: entry,
        hasLedger: true,
        now: DateTime(2026, 12, 8, 12),
      );
      final second = await NudgeService.resolve(
        settings: provider,
        daysQuiet: 3,
        lastEntry: entry,
        hasLedger: true,
        now: DateTime(2026, 12, 9, 12),
      );

      expect(second.line, isNot(first.line));
    });

    test('the Sunday recap has a line in every voice', () {
      for (final voice in NudgeVoice.values) {
        expect(NudgeCopy.sundayRecap(voice), isNotEmpty);
      }
    });
  });

  group('the voice setting', () {
    test('defaults to Sassy and survives a reload by name', () async {
      final settings = SettingsProvider();
      await settings.load();
      expect(settings.nudgeVoice, NudgeVoice.sassy);

      await settings.setNudgeVoice(NudgeVoice.dramatic);
      final reloaded = SettingsProvider();
      await reloaded.load();
      expect(reloaded.nudgeVoice, NudgeVoice.dramatic);
    });

    test('an unknown stored name falls back to Sassy', () async {
      SharedPreferences.setMockInitialValues({'flutter.nudge_voice': 'shouty'});
      final settings = SettingsProvider();
      await settings.load();
      expect(settings.nudgeVoice, NudgeVoice.sassy);
    });
  });
}
