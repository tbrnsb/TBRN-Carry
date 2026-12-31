import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:daily_companion/screens/overview/festival_calendar.dart';
import 'package:daily_companion/screens/settings/festival_settings.dart';
import 'package:daily_companion/services/festival_dates.dart';
import 'package:daily_companion/services/festival_updates.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Artificial test dates, never a year table for the app.
final day = CivilCalendar.bs.date(2084, 6, 18);
String yearJson(DateTime date, {bool verified = true, bool published = true}) {
  final bs = CivilCalendar.bs.parts(date);
  return jsonEncode({
    'bsYear': bs.year,
    'verified': published,
    'events': [
      {
        'id': 'vijaya-dashami',
        'verified': verified,
        'ad': date.toIso8601String().substring(0, 10),
        'bs': {'year': bs.year, 'month': bs.month, 'day': bs.day},
      },
      {'id': 'unrecognized', 'verified': true},
      {'id': 'janai-purnima', 'verified': false},
    ],
  });
}

String calendar(List<(DateTime, String)> days) => [
  'BEGIN:VCALENDAR',
  'X-WR-CALNAME:Holidays in Nepal',
  for (final (eventDay, title) in days) ...[
    'BEGIN:VEVENT',
    'DTSTART;VALUE=DATE:${festivalDay(eventDay)}',
    'DTEND;VALUE=DATE:${festivalDay(shiftDay(eventDay, 1))}',
    'STATUS:CONFIRMED',
    'SUMMARY:$title',
    'END:VEVENT',
  ],
  'END:VCALENDAR',
].join('\r\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SharedPreferences prefs;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test(
    'unpublished, wrong year, unknown and mismatched dates are not used',
    () {
      expect(readNepalYear(yearJson(day, published: false), 2084), isNull);
      expect(
        () => readNepalYear(yearJson(day, verified: false), 2084),
        throwsFormatException,
      );
      expect(() => readNepalYear(yearJson(day), 2085), throwsFormatException);
      expect(
        () => readNepalYear(
          yearJson(day).replaceAll('"day":18', '"day":17'),
          2084,
        ),
        throwsFormatException,
      );
      expect(readNepalYear(yearJson(day), 2084), {
        Occasion.dashain: {festivalDay(day)},
      });
      expect(validFestivalDays(2083, Occasion.dashain, {20261019}), isFalse);
      expect(
        validFestivalDays(2084, Occasion.birthday, {festivalDay(day)}),
        isFalse,
      );
      expect(
        validFestivalDays(2084, Occasion.holi, {
          festivalDay(day),
          festivalDay(shiftDay(day, 3)),
        }),
        isFalse,
      );
    },
  );

  test('accept only named, confirmed all-day Nepal celebrations', () {
    final content = calendar([(day, 'Sonam Losar'), (day, 'Dashain shopping')]);
    expect(readNepalCalendar(content, {2084})[2084], {
      Occasion.sonam: {festivalDay(day)},
    });
    for (final invalid in [
      content.replaceAll('CONFIRMED', 'CANCELLED'),
      content.replaceAll('CONFIRMED', 'TENTATIVE'),
      content.replaceAll('DTSTART;VALUE=DATE', 'DTSTART'),
      content.replaceAll('SUMMARY:', 'DESCRIPTION:Estimated date\r\nSUMMARY:'),
    ]) {
      expect(readNepalCalendar(invalid, {2084}), isEmpty);
    }
    expect(
      () => readNepalCalendar(content.replaceAll('Nepal', 'India'), {2084}),
      throwsFormatException,
    );
    expect(readNepalCalendar(content, {2085}), isEmpty);
  });

  test(
    'weekly updates persist, replace corrections and survive offline restarts',
    () async {
      var now = day;
      var target = day;
      var offline = false;
      final calls = <Uri>[];
      final updates = FestivalUpdates((uri) async {
        calls.add(uri);
        if (offline) throw const SocketException('offline');
        return uri.host == 'trisambat.com'
            ? yearJson(target)
            : calendar([(day, 'Gai Jatra')]);
      })..load(prefs);
      await withClock(Clock(() => now), () async {
        await updates.refresh();
        expect(calls.map((u) => u.host), [
          'trisambat.com',
          'calendar.google.com',
        ]);
        expect(calls.first.path, '/api/v1/holidays/2084.json');
        expect(updates.onDay(day), {
          Occasion.dashain: DateSource.trisambat,
          Occasion.gai: DateSource.google,
        });
        expect(
          occasionsFor(
            day,
            events: ['Birthday'],
            updates: updates.onDay(day).keys,
          ).first,
          Occasion.birthday,
        );
        now = shiftDay(now, 6);
        await updates.refresh();
        expect(calls, hasLength(2));
        now = shiftDay(now, 1);
        target = shiftDay(day, 1);
        await updates.refresh();
        expect(updates.onDay(day), isNot(contains(Occasion.dashain)));
        expect(updates.onDay(target), contains(Occasion.dashain));
        final saved = updates.lastChecked;
        offline = true;
        now = shiftDay(now, 8);
        await updates.refresh();
        expect(updates.incomplete, isTrue);
        final restored = FestivalUpdates((uri) async {
          calls.add(uri);
          throw const SocketException('offline');
        })..load(prefs);
        expect(restored.onDay(target), contains(Occasion.dashain));
        expect(restored.lastChecked, saved);
        await restored.refresh();
        expect(calls, hasLength(6));
        now = shiftDay(now, 1);
        await restored.refresh();
        expect(calls, hasLength(8));
        await restored.setAutomatic(false);
        final paused = FestivalUpdates((uri) async {
          calls.add(uri);
          return '';
        })..load(prefs);
        now = shiftDay(now, 9);
        await paused.refresh();
        expect(calls, hasLength(8));
        await paused.refresh(manual: true);
        expect(calls, hasLength(10));
        expect(paused.onDay(target), contains(Occasion.dashain));
      });
    },
  );

  test('prefetches next BS year and checks again on New Year without copying a date', () async {
    var now = shiftDay(CivilCalendar.bs.date(2084, 1), -1);
    final calls = <Uri>[];
    final updates = FestivalUpdates((uri) async {
      calls.add(uri);
      return uri.host == 'trisambat.com'
          ? yearJson(day, published: calls.length > 2)
          : calendar([(DateTime(2026, 10, 5), 'Dashami (Dashain)')]);
    })..load(prefs);
    await withClock(Clock(() => now), () async {
      await updates.refresh();
      expect(updates.festivalCount(2084), 0);
      expect(updates.onDay(DateTime(2026, 10, 5)), isEmpty);
      now = shiftDay(now, 1);
      await updates.refresh();
      expect(calls, hasLength(4));
      expect(updates.onDay(day), contains(Occasion.dashain));
      expect(updates.onDay(CivilCalendar.bs.date(2085, 6, 18)), isEmpty);
    });
  });

  test('a failed or incomplete refresh keeps the last usable dates and source priority', () async {
    var pass = 0;
    final conflict = shiftDay(day, -1);
    final updates = FestivalUpdates((uri) async {
      if (uri.host == 'trisambat.com') {
        return switch (pass) {
          0 => yearJson(day),
          1 => yearJson(day, published: false),
          _ => 'not json',
        };
      }
      return pass == 0
          ? calendar([(conflict, 'Dashami (Dashain)')])
          : calendar([]);
    })..load(prefs);
    await withClock(Clock.fixed(day), () async {
      for (; pass < 3; pass++) {
        await updates.refresh(manual: true);
        expect(updates.onDay(conflict), isEmpty);
        expect(updates.onDay(day), {Occasion.dashain: DateSource.trisambat});
      }
    });
  });

  test(
    'concurrent calls coalesce and switching off ignores a late response',
    () async {
      final pending = Completer<String>();
      var calls = 0;
      final updates = FestivalUpdates((_) {
        calls++;
        return pending.future;
      })..load(prefs);
      await withClock(Clock.fixed(day), () async {
        final first = updates.refresh();
        await updates.refresh(manual: true);
        await updates.setAutomatic(false);
        pending.complete(yearJson(day));
        await first;
        expect(calls, 1);
        expect(updates.onDay(day), isEmpty);
        expect(updates.checking, isFalse);
      });
    },
  );

  testWidgets(
    'settings work on a narrow phone with large text and offline dates',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 600);
      addTearDown(tester.view.reset);
      final updates = FestivalUpdates(
        (uri) async => throw const SocketException('offline'),
      )..load(prefs);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(1.6)),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showFestivalSettings(context, updates),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Check now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();
      expect(find.textContaining('unavailable'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  const path = String.fromEnvironment('NEPAL_FEED_FIXTURES');
  if (path.isNotEmpty) {
    test('public feed snapshots agree with dates in the app', () {
      final source = readNepalYear(
        File('$path/tri-2083.json').readAsStringSync(),
        2083,
      )!;
      for (final item in source.entries) {
        for (final key in item.value) {
          expect(
            occasionsFor(DateTime(key ~/ 10000, key ~/ 100 % 100, key % 100)),
            contains(item.key),
          );
        }
      }
      expect(source.length, greaterThanOrEqualTo(9));
      expect(
        readNepalYear(File('$path/tri-2084.json').readAsStringSync(), 2084),
        isNull,
      );
      final google = readNepalCalendar(
        File('$path/source4').readAsStringSync(),
        {2082, 2083},
      );
      expect(google[2082]![Occasion.sonam], contains(20260119));
      expect(google[2083]![Occasion.dashain], contains(20261021));
    });
  }
}
