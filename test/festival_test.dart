import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/overview/festival_art.dart';
import 'package:daily_companion/screens/overview/fieldbook_cover.dart';
import 'package:daily_companion/screens/overview/occasion.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'every sample belongs to its date, even when several festivals coincide',
    () {
      for (final o in Occasion.values) {
        if (o == Occasion.birthday) continue;
        expect(occasionsFor(o.example), contains(o), reason: o.label);
      }
      expect(occasionsFor(DateTime(2026, 5, 1)), [
        Occasion.buddha,
        Occasion.vesak,
        Occasion.workers,
      ]);
      expect(occasionsFor(DateTime(2026, 9, 25)), [
        Occasion.indra,
        Occasion.autumn,
      ]);
      expect(occasionsFor(DateTime(2026, 11, 8)), [
        Occasion.tihar,
        Occasion.diwali,
      ]);
      expect(occasionsFor(DateTime(2026, 12, 25), events: ['Maya birthday']), [
        Occasion.birthday,
        Occasion.christmas,
      ]);
    },
  );
  test('annual windows include the last day and stop at local midnight', () {
    for (final (start, end, event) in [
      (DateTime(2026, 10, 17), DateTime(2026, 10, 23), Occasion.dashain),
      (DateTime(2026, 11, 8), DateTime(2026, 11, 12), Occasion.tihar),
      (DateTime(2027, 12, 25), DateTime(2028, 1, 1), Occasion.hanukkah),
    ]) {
      expect(occasionsFor(shiftDay(start, -1)), isNot(contains(event)));
      for (var d = start; !d.isAfter(end); d = shiftDay(d, 1)) {
        expect(occasionsFor(d), contains(event));
      }
      expect(occasionsFor(shiftDay(end, 1)), isNot(contains(event)));
    }
    expect(occasionsFor(DateTime(2027, 3, 21)), isNot(contains(Occasion.fitr)));
  });
  test(
    'future BS calendar boundaries do not pin lunar festivals to last year',
    () {
      expect(CivilCalendar.bs.date(2083, 7, 4), DateTime(2026, 10, 21));
      expect(
        occasionsFor(CivilCalendar.bs.date(2083, 7, 4)),
        contains(Occasion.dashain),
      );
      for (final year in [2081, 2082, 2083, 2084, 2085, 2086]) {
        final first = CivilCalendar.bs.date(year, 1);
        expect(occasionFor(first), Occasion.nepal);
        expect(occasionFor(shiftDay(first, -1)), Occasion.bisket);
        expect(occasionFor(CivilCalendar.bs.date(year, 9, 15)), Occasion.tamu);
        expect(occasionFor(CivilCalendar.bs.date(year, 10)), Occasion.maghi);
      }
      for (final (md, o) in [
        (207, Occasion.sonam),
        (306, Occasion.shiva),
        (309, Occasion.gyalpo),
        (321, Occasion.holi),
        (322, Occasion.holi),
        (328, Occasion.easter),
        (209, Occasion.carnival),
      ]) {
        expect(occasionsFor(DateTime(2027, md ~/ 100, md % 100)), contains(o));
      }
      expect(occasionFor(DateTime(2027, 10, 21)), isNot(Occasion.dashain));
      expect(
        occasionFor(DateTime(2027, 10, 21), events: ['Dashain']),
        Occasion.dashain,
      );
      expect(
        occasionFor(DateTime(2027, 10, 21), events: ['Dashain shopping']),
        isNull,
      );
      expect(occasionFor(DateTime(2026, 10, 16)), isNull);
      expect(occasionFor(DateTime(2026, 10, 23)), Occasion.dashain);
      expect(occasionFor(DateTime(2026, 10, 24)), isNull);
      expect(occasionFor(DateTime(2026, 11, 12)), Occasion.tihar);
      expect(occasionFor(DateTime(2026, 11, 13)), isNull);
      expect(occasionsFor(DateTime(2028)), contains(Occasion.hanukkah));
    },
  );
  test(
    'print preferences survive relaunch without changing other holidays',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = SettingsProvider();
      await prefs.choosePrint('holi', true);
      final second = SettingsProvider();
      await second.load();
      expect(second.secondPrint('holi'), isTrue);
      expect(second.secondPrint('tihar'), isFalse);
      await second.choosePrint('holi', false);
      await prefs.load();
      expect(prefs.secondPrint('holi'), isFalse);
    },
  );
  test('date and balance contrast stays readable across all palettes', () {
    for (final palette in AppPalette.values) {
      for (final theme in [
        AppTheme.lightFor(palette),
        AppTheme.darkFor(palette),
      ]) {
        final scheme = theme.colorScheme;
        for (final event in Occasion.values) {
          for (final b in [false, true]) {
            final l =
                FieldbookCover.paper(scheme, event, b).computeLuminance() + .05;
            final r =
                FieldbookCover.lettering(scheme, event, b).computeLuminance() +
                .05;
            expect(
              l > r ? l / r : r / l,
              greaterThanOrEqualTo(4.5),
              reason: '$palette $event $b',
            );
          }
        }
      }
    }
  });
  test(
    'Christmas sleigh follows the local midnight minute, including overlaps',
    () {
      expect(
        FestivalArt.christmasMidnight(DateTime(2026, 12, 24, 23, 59)),
        isFalse,
      );
      expect(FestivalArt.christmasMidnight(DateTime(2026, 12, 25)), isTrue);
      expect(
        FestivalArt.christmasMidnight(DateTime(2026, 12, 25, 0, 0, 59)),
        isTrue,
      );
      expect(
        FestivalArt.christmasMidnight(DateTime(2026, 12, 25, 0, 1)),
        isFalse,
      );
      expect(
        FestivalArt.christmasMidnight(DateTime(2026, 12, 25, 12)),
        isFalse,
      );
      expect(occasionsFor(DateTime(2027, 12, 25)), [
        Occasion.christmas,
        Occasion.hanukkah,
      ]);
    },
  );
  test(
    'selected artwork defaults can be overridden in both directions',
    () async {
      SharedPreferences.setMockInitialValues({});
      final p = SettingsProvider();
      await p.load();
      expect(Occasion.values.where((o) => p.secondPrint(o.name)), [
        Occasion.dashain,
        Occasion.chhath,
        Occasion.buddha,
        Occasion.gai,
        Occasion.easter,
        Occasion.nowruz,
        Occasion.halloween,
        Occasion.muertos,
        Occasion.patrick,
        Occasion.workers,
      ]);
      await p.choosePrint('dashain', false);
      await p.choosePrint('birthday', true);
      final after = SettingsProvider();
      await after.load();
      expect(after.secondPrint('dashain'), isFalse);
      expect(after.secondPrint('birthday'), isTrue);
      expect(after.secondPrint('gai'), isTrue);
    },
  );
  test('birthday markers retain their own calendar after a restart', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.setBirthday(DateTime(2026, 12, 25), CivilCalendar.ad, true);
    await settings.setBirthday(
      CivilCalendar.bs.date(2083, 2, 4),
      CivilCalendar.bs,
      true,
    );
    final loaded = SettingsProvider();
    await loaded.load();
    expect(loaded.birthdayCalendar(DateTime(2029, 12, 25)), CivilCalendar.ad);
    expect(
      loaded.birthdayCalendar(CivilCalendar.bs.date(2086, 2, 4)),
      CivilCalendar.bs,
    );
    expect(loaded.birthdayCalendar(CivilCalendar.bs.date(2086, 2, 5)), isNull);
    await loaded.setBirthday(
      CivilCalendar.bs.date(2086, 2, 4),
      CivilCalendar.bs,
      false,
    );
    await settings.load();
    expect(
      settings.birthdayCalendar(CivilCalendar.bs.date(2083, 2, 4)),
      isNull,
    );
  });
  const capture = bool.fromEnvironment('FESTIVAL_PROOFS');
  const key = ValueKey('holiday-proof');
  Future<void> shot(
    WidgetTester tester,
    Finder finder,
    String name, {
    double scale = 2,
  }) async {
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(finder);
      final img = await boundary.toImage(pixelRatio: scale);
      try {
        final data = await img.toByteData(format: ui.ImageByteFormat.png);
        File('build/festivals/$name.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(data!.buffer.asUint8List());
      } finally {
        img.dispose();
      }
    });
  }

  // Generate double-density frame strips from the actual animated painter.
  // A review can then replay the print offline without installing an APK.
  Future<void> motionStrip(WidgetTester tester, String name) async {
    final art = find.byType(FestivalArt);
    final area = tester.getRect(art);
    final top = area.top - tester.getTopLeft(find.byKey(key)).dy;
    final paint = tester
        .widget<CustomPaint>(
          find.descendant(of: art, matching: find.byType(CustomPaint)),
        )
        .painter!;
    final recorder = ui.PictureRecorder();
    final c = Canvas(recorder)..scale(2);
    final duration = FestivalArt.durationFor(
      tester.widget<FestivalArt>(art).event,
    );
    final frames = duration.inMilliseconds > 1800 ? 72 : 36;
    for (var i = 0; i < frames; i++) {
      if (i > 0) await tester.pump(duration ~/ frames);
      c.save();
      c.translate(i % 4 * 360.0, i ~/ 4 * 100.0);
      c.drawRect(
        Offset.zero & area.size,
        Paint()..color = tester.widget<FestivalArt>(art).sky,
      );
      paint.paint(c, area.size);
      c.restore();
    }
    final picture = recorder.endRecording();
    await tester.runAsync(() async {
      final image = await picture.toImage(720 * 4, 200 * (frames ~/ 4));
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        final target = File('build/festivals/motion/$name.png')
          ..createSync(recursive: true);
        target.writeAsBytesSync(data!.buffer.asUint8List());
        File('build/festivals/motion/$name.txt')
            .writeAsStringSync(top.toString());
      } finally {
        image.dispose();
        picture.dispose();
      }
    });
  }

  setUpAll(() async {
    if (capture) {
      File('build/festivals/manifest.json')
        ..createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode([
            for (final o in Occasion.values)
              {
                'id': o.name,
                'name': o.label,
                'choice': SettingsProvider.defaultSecondPrints.contains(o.name)
                    ? 'B'
                    : 'A',
                'duration': FestivalArt.durationFor(o).inMilliseconds,
                'titles': [o.first, o.second],
              },
          ]),
        );
    }

    for (final (family, path) in [
      ('Bricolage', 'assets/fonts/BricolageGrotesque.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final dark in [false, true]) {
    testWidgets(
      'all holiday prints, ${dark ? 'dark' : 'light'}, reduced motion and narrow BS',
      (tester) async {
        final theme = dark ? AppTheme.dark() : AppTheme.light();
        addTearDown(() => CivilCalendar.display = CivilCalendar.ad);
        for (final compact in [false, true]) {
          CivilCalendar.display = compact ? CivilCalendar.bs : CivilCalendar.ad;
          for (final o in Occasion.values) {
            for (final b in [false, true]) {
              final name =
                  '${o.name}-${b ? "b" : "a"}-${dark ? "dark" : "light"}';
              final next = occasionsFor(o.example).length > 1;
              await tester.pumpWidget(
                MaterialApp(
                  theme: theme,
                  home: Scaffold(
                    body: MediaQuery(
                      data: MediaQueryData(
                        disableAnimations: compact,
                        textScaler: TextScaler.linear(compact ? 1.6 : 1),
                      ),
                      child: Center(
                        child: SizedBox(
                          width: compact ? 288 : 360,
                          child: RepaintBoundary(
                            key: key,
                            child: OverviewMonthCard(
                              today: o.example,
                              preview: true,
                              income: 75000,
                              expenses: 21010,
                              net: 53990,
                              currency: 'Rs. ',
                              also: '',
                              occasion: o,
                              second: b,
                              onCalendar: () {},
                              next: next ? () {} : null,
                              checkIn: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.local_fire_department_rounded,
                                    color: dark
                                        ? const Color(0xffffbc79)
                                        : const Color(0xffbc4316),
                                  ),
                                  const Text('7'),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();
              expect(tester.takeException(), isNull, reason: name);
              if (compact) {
                expect(
                  find.bySemanticsLabel(b ? o.second : o.first),
                  findsOneWidget,
                );
                expect(tester.binding.transientCallbackCount, 0);
              } else {
                await tester.pump(const Duration(milliseconds: 470));
                await tester.pump(FestivalArt.durationFor(o));
                expect(find.text(o.label), findsOneWidget);
                if (capture) await shot(tester, find.byKey(key), name);
                await tester.tap(find.byType(FestivalArt));
                await tester.pump();
                expect(tester.binding.transientCallbackCount, greaterThan(0));
                if (const bool.fromEnvironment('FESTIVAL_MOTION')) {
                  await motionStrip(tester, name);
                }
                await tester.pump(
                  FestivalArt.durationFor(o) + const Duration(milliseconds: 50),
                );
                expect(tester.binding.transientCallbackCount, 0);
              }
              if (compact &&
                  capture &&
                  [
                    Occasion.bloom,
                    Occasion.buddha,
                    Occasion.tihar,
                  ].contains(o)) {
                await shot(tester, find.byKey(key), 'small-$name');
              }
            }
          }
        }
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
