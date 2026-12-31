import 'dart:convert';

import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/imported_theme_preview.dart';

import 'dart:io';

import 'package:flutter/services.dart';

import 'dart:ui' as ui;

import 'package:daily_companion/models/island.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/overview/festival_calendar.dart';
import 'package:daily_companion/screens/settings/island_studio.dart';
import 'package:daily_companion/screens/overview_screen.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/utils/civil_calendar.dart';
import 'package:daily_companion/widgets/at_a_glance.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

DesignFile sample(String name) =>
    DesignFile.parse(File('examples/$name.json').readAsStringSync());

Future<void> capture(WidgetTester t, GlobalKey key, String name) async {
  if (!const bool.fromEnvironment('STUDIO_SHOTS')) return;
  await t.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    await Directory('../outputs/Studio').create(recursive: true);
    await File('../outputs/Studio/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final item in [
      ('Bricolage', 'assets/fonts/BricolageGrotesque.ttf'),
      ('Doto', 'assets/fonts/Doto.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(item.$1)..addFont(rootBundle.load(item.$2))).load();
    }
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    CivilCalendar.display = CivilCalendar.ad;
  });

  IslandSchedule scheduled([Map<String, dynamic>? schedule]) {
    var file = sample('Race-weekend.island');
    if (schedule != null) {
      final json = jsonDecode(file.json);
      json['metadata']['schedule'] = schedule;
      file = DesignFile.parse(jsonEncode(json));
    }
    return IslandSchedule(
      file,
      file.timing!.start,
      file.timing!.calendar,
      'file',
      true,
    );
  }

  test(
    'classic mountains stay fixed, day and night follows local time',
    () async {
      final settings = SettingsProvider();
      await settings.load();
      final scheme = settings.lightTheme.colorScheme;
      IslandFrame frame(int hour) =>
          IslandFrame(DateTime(2026, 12, 28, hour), scheme, settings, const []);
      expect(settings.backdrop, 'mountains-cycle');
      expect(frame(9).key, isNot(frame(21).key));
      await settings.chooseBackdrop('mountains');
      Future<Object?> slots() async {
        final result = await IslandForecast().build(
          DateTime(2026, 12, 28),
          scheme,
          settings,
          (_) => [],
          null,
        );
        return (result['days'] as Map)['2026-12-28']['slots'];
      }

      expect(await slots(), isNull);
      expect(frame(12).key, frame(23).key);
      await settings.chooseBackdrop('mountains-cycle');
      expect(frame(12).key, isNot(frame(23).key));
      expect(await slots(), hasLength(4));
      final restored = SettingsProvider();
      await restored.load();
      expect(restored.backdrop, 'mountains-cycle');
    },
  );

  test(
    'all six rotating landscapes fit in eight days of widget snapshots',
    () async {
      final settings = SettingsProvider();
      await settings.load();
      await settings.chooseBackdrop('rotate');
      final data = await IslandForecast().build(
        DateTime(2026, 12, 17, 9, 48),
        settings.lightTheme.colorScheme,
        settings,
        (_) => const [],
        null,
      );
      final days = data['days'] as Map;
      for (final day in days.values) {
        expect(day['slots'], hasLength(4));
      }
      // Five landscapes with four times, day/night in the valley, and
      // the fallback still. The 9:48 am update needs no extra bitmap.
      expect(data['art'], hasLength(23));
    },
  );

  test('an imported event uses internal scene times only while active', () {
    final item = scheduled({
      'dates': [
        {'date': '2026-12-18', 'from': '11:30', 'to': '13:15'},
        {'date': '2026-12-19', 'from': '11:30', 'to': '13:15', 'scene': 1},
      ],
    });
    expect(
      item.changes(DateTime(2026, 12, 18)),
      unorderedEquals([690, 720, 795]),
    );
    expect(item.changes(DateTime(2026, 12, 19)), unorderedEquals([690, 795]));
    expect(item.changes(DateTime(2026, 12, 20)), isEmpty);
  });

  test('a timed island only overrides the clock while it is active', () async {
    final settings = SettingsProvider();
    await settings.load();
    await settings.saveIsland(
      scheduled({
        'dates': [
          {'date': '2026-12-18', 'from': '11:30', 'to': '13:15', 'scene': 1},
          {'date': '2026-12-19', 'from': '19:00', 'to': '01:15', 'scene': 1},
        ],
      }),
    );
    final forecast = IslandForecast();
    Future<Map> days(int hour) async {
      final data = await forecast.build(
        DateTime(2026, 12, 18, hour),
        settings.lightTheme.colorScheme,
        settings,
        (_) => const [],
        'Rs. 42',
      );
      return data['days'] as Map;
    }

    final result = await days(12);
    final day = result['2026-12-18'];
    final slots = day['slots'] as List;
    expect(slots.map((s) => s['from']), [0, 360, 690, 795, 1140]);
    expect(slots[0]['art'], isNot(slots[1]['art']));
    expect(slots[2]['caption'], 'Race weekend');
    expect(slots[3]['caption'], isEmpty);
    expect(day['art'], slots[2]['art']);
    final evening = result['2026-12-19']['slots'] as List;
    expect(evening.map((s) => s['from']), [0, 360, 720, 1140]);
    expect(evening.last['caption'], 'Race weekend');
    final next = result['2026-12-20']['slots'] as List;
    expect(next.map((s) => s['from']), [0, 75, 360, 720, 1140]);
    expect(next.first['caption'], 'Race weekend');
    expect(next[1]['caption'], isEmpty);
    expect((await days(9))['2026-12-18']['art'], slots[1]['art']);
  });

  test(
    'Default scenery and theme overrides survive restart and removal',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      await settings.load();
      final when = DateTime(2027, 2, 7, 10);
      final day = DateTime(2027, 2, 7);
      final file = sample('Fewa-day.island');
      final schedule = IslandSchedule(
        file,
        day,
        CivilCalendar.ad,
        'daily',
        true,
      );
      await settings.saveIsland(schedule);
      expect(settings.activeBackdrop(when), file.fingerprint);
      expect(
        settings.activeBackdrop(day.subtract(const Duration(days: 1))),
        'mountains-cycle',
      );
      await settings.useThemeScenery(true);
      expect(
        settings.scenesFor(when, [], updates: []).whereType<IslandSchedule>(),
        isEmpty,
      );
      await settings.useThemeScenery(false);
      await settings.setPackReminders(false);
      await settings.chooseBackdrop(file.fingerprint);
      expect(settings.everyday!.on(when)!.from, 600);
      await settings.useThemeScenery(true);
      await settings.chooseBackdrop('forest');
      await settings.setMatchReceipt(false);
      final loaded = SettingsProvider();
      await loaded.load();
      expect(loaded.backdrop, 'forest');
      expect(loaded.matchReceipt, isFalse);
      expect(loaded.packReminders, isFalse);
      await loaded.useThemeScenery(false);
      expect(loaded.backdrop, file.fingerprint);
      await loaded.saveIsland(null, replace: 0);
      expect(loaded.backdrop, 'mountains-cycle');
    },
  );
  test('Theme v2 supports different sky and paper and checks both modes', () {
    final file = sample('Apex.theme');
    expect(file.roles(Brightness.light)['receipt'], const Color(0xfffff6e5));
    expect(file.roles(Brightness.dark)['island'], const Color(0xff423029));
    final json = jsonDecode(file.json) as Map;
    (json['dark'] as Map).remove('island');
    expect(() => DesignFile.parse(jsonEncode(json)), throwsFormatException);
    json['version'] = 1;
    expect(DesignFile.parse(jsonEncode(json)).theme, isTrue);
  });
  test('Guide examples work with the importer', () {
    final guide = File('examples/README.md').readAsStringSync();
    final examples = RegExp(r'```json\n([\s\S]+?)\n```').allMatches(guide);
    expect(examples.length, 4);
    for (final example in examples) {
      final json = example.group(1)!;
      final obj = jsonDecode(json) as Map<String, dynamic>;
      if (obj.containsKey('scenes')) {
        DesignFile.parse(json);
      } else {
        scheduled(obj);
      }
    }
  });

  test(
    'Layered files reject bad geometry, references, timings and unknown fields',
    () {
      final raw = jsonDecode(islandPrompt.split('\n')[1]);
      final layer = raw['scenes'][0]['layers'][0];
      void reject(Map<String, dynamic> fields) {
        final before = Map<String, dynamic>.from(layer);
        layer.addAll(fields);
        expect(() => DesignFile.parse(jsonEncode(raw)), throwsFormatException);
        layer
          ..clear()
          ..addAll(before);
      }

      for (final invalid in [
        {'script': 'no'},
        {'opacity': 2},
        {
          'clip': [1, 2, -1, 0, 1],
        },
        {
          'motion': {
            'frames': [
              [0, 0, 0, 0, 1, 1],
              [0, 10, 0, 0, 1, 1],
            ],
          },
        },
        {
          'motion': {
            'frames': [
              [0, 0, 0, 0, 1, 1],
              [1, 10, 0, 0, -1, 1],
            ],
          },
        },
        {
          'shapes': [
            ['ellipse', '@missing', 10, 10, 2, 4],
          ],
        },
        {
          'shapes': [
            ['spline', '#ADEAFE', 3, 1, 2, 3, 4],
          ],
        },
        {
          'shapes': [
            [
              'circle',
              {
                'linear': [0, 0, 1, 1],
                'colors': ['#000000', '#FFFFFF'],
                'stops': [.6, .4],
              },
              10,
              10,
              4,
            ],
          ],
        },
      ]) {
        reject(invalid);
      }
    },
  );

  testWidgets(
    'V2 motion, poster, calendar round trip, both modes and launcher',
    (t) async {
      final file = sample('Flying-lap.island');
      final schedule = IslandSchedule.decode(
        IslandSchedule(
          file,
          file.timing!.start,
          CivilCalendar.ad,
          'file',
          true,
        ).encode(),
      );
      final p = SettingsProvider();
      await p.saveIsland(schedule);
      final day = DateTime(2026, 12, 26, 13);
      final scene = schedule.on(day)!;
      expect(scene.animationDuration, const Duration(seconds: 6));
      final key = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          theme: p.lightTheme,
          home: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 360,
                height: 100,
                child: IslandArtwork(scene),
              ),
            ),
          ),
        ),
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final painter =
          t
                  .widget<CustomPaint>(
                    find.descendant(
                      of: find.byType(IslandArtwork),
                      matching: find.byType(CustomPaint),
                    ),
                  )
                  .painter
              as IslandPainter;
      expect(painter.animation!.value, closeTo(1 / 12, .001));
      await t.pumpWidget(const SizedBox.shrink());
      final data = (await t.runAsync(
        () => IslandForecast().build(
          day,
          p.darkTheme.colorScheme,
          p,
          (_) => [],
          null,
        ),
      ))!;
      expect((data['days'] as Map)['2026-12-26']['slots'], isNotEmpty);
      expect(data['days'].toString(), isNot(contains('Flying lap')));
      final frame = ValueNotifier(0.0);
      addTearDown(frame.dispose);
      await t.pumpWidget(
        Center(
          child: RepaintBoundary(
            key: key,
            child: Row(
              textDirection: TextDirection.ltr,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (theme, art) in [
                  (p.lightTheme, scene),
                  (p.darkTheme, schedule.file.scenes.last),
                ])
                  ColoredBox(
                    color: art.skyFor(theme.colorScheme),
                    child: CustomPaint(
                      size: const Size(360, 100),
                      painter: IslandPainter(
                        art,
                        theme.colorScheme,
                        Animation.fromValueListenable(frame),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await t.pump();
      await capture(t, key, 'Flying-lap');
      if (const bool.fromEnvironment('MOTION_FRAMES')) {
        for (int i = 0; i < 144; i++) {
          frame.value = i / 144;
          await t.pump();
          await capture(t, key, 'Lap-${i.toString().padLeft(3, "0")}');
        }
      }
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Studio can pause, scrub and change brightness without applying the theme',
    (t) async {
      t.view.physicalSize = const Size(380, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final p = SettingsProvider();
      final file = sample('Flying-lap.island');
      await p.saveIsland(
        IslandSchedule(
          file,
          file.timing!.start,
          CivilCalendar.ad,
          'file',
          true,
        ),
      );
      final key = GlobalKey();
      await t.pumpWidget(
        ChangeNotifierProvider.value(
          value: p,
          child: RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: p.lightTheme,
              home: const IslandStudio(),
            ),
          ),
        ),
      );
      await t.ensureVisible(find.text('Flying lap'));
      await t.pump();
      await t.tap(find.text('Flying lap'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.tap(find.byTooltip('Pause preview'));
      await t.pumpAndSettle();
      await t.tap(find.byType(Slider));
      await t.pumpAndSettle();
      expect(t.widget<Slider>(find.byType(Slider)).value, closeTo(.5, .03));
      await capture(t, key, 'Flying-lap-preview');
      await t.tap(find.byTooltip('Preview dark mode'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Preview light mode'), findsOneWidget);
      await t.tap(find.byTooltip('Play preview'));
      await t.pump();
      expect(find.byTooltip('Pause preview'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('imported layers join the live sky and totals in both themes', (
    t,
  ) async {
    final scene = DesignFile.parse('''
      {"version":2,"name":"Shore","palette":{
        "sky":{"light":"#FFE8CC","dark":"#212244"},
        "water":{"light":"#214525","dark":"#123443"}},
        "scenes":[{"sky":"@sky","footer":"@water","tint":0.4,
          "layers":[{"name":"Water","shapes":[
            ["rect","@sky",0,0,360,50,0],["rect","@water",0,50,360,50,0]
          ]}]}]}
    ''').scenes.single;
    final settings = SettingsProvider();
    for (final theme in [settings.lightTheme, settings.darkTheme]) {
      final scheme = theme.colorScheme;
      await t.runAsync(() async {
        final recorder = ui.PictureRecorder();
        IslandPainter(
          scene,
          scheme,
        ).paint(Canvas(recorder), const Size(360, 100));
        final picture = recorder.endRecording();
        final image = await picture.toImage(360, 100);
        final rgba = await image.toByteData();
        for (final (y, paint) in [
          (0, scene.skyFor(scheme)),
          (99, scene.footerFor(scheme)!),
        ]) {
          final px = y * 360 * 4;
          for (final (i, channel) in [paint.r, paint.g, paint.b].indexed) {
            expect(rgba!.getUint8(px + i), closeTo(channel * 255, 1));
          }
        }
        image.dispose();
        picture.dispose();
      });
    }
  });

  testWidgets(
    'Lotus pond uses dark pigments and stands still with reduced motion',
    (t) async {
      final scene = sample('Lotus-pond.island').scenes.single;
      final prefs = SettingsProvider();
      expect(scene.animationDuration, const Duration(seconds: 8));
      expect(
        scene.skyFor(prefs.darkTheme.colorScheme).computeLuminance(),
        lessThan(.1),
      );
      final key = GlobalKey();
      await t.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: Row(
                textDirection: TextDirection.ltr,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final theme in [prefs.lightTheme, prefs.darkTheme])
                    Theme(
                      data: theme,
                      child: ColoredBox(
                        color: scene.skyFor(theme.colorScheme),
                        child: SizedBox(
                          width: 360,
                          height: 100,
                          child: IslandArtwork(scene),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      for (final painted in t.widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(IslandArtwork),
          matching: find.byType(CustomPaint),
        ),
      )) {
        expect((painted.painter as IslandPainter).animation, isNull);
      }
      await capture(t, key, 'Lotus-pond');
      expect(t.takeException(), isNull);
    },
  );

  test(
    'daily rotation uses the same scenery in Overview and on the launcher',
    () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      await settings.load();
      await settings.chooseBackdrop('rotate');
      final views = <String>{};
      for (int i = 0; i < 6; i++) {
        final day = DateTime(2026, 7, 6 + i);
        final scene = settings.landscapeOn(day);
        expect(settings.landscapeOn(day.add(const Duration(hours: 23))), scene);
        expect(
          IslandFrame(
            day,
            settings.lightTheme.colorScheme,
            settings,
            const [],
          ).scenery,
          scene,
        );
        views.add(scene);
      }
      expect(
        views,
        containsAll([
          'valley',
          'mill',
          'harbour',
          'forest',
          'dots',
          'mountains-cycle',
        ]),
      );
      await settings.chooseBackdrop('valley');
      final loaded = SettingsProvider();
      await loaded.load();
      expect(loaded.landscapeOn(DateTime(2027)), 'valley');
    },
  );

  test('Weekend hours, local scene transitions, and file round trip', () {
    final race = IslandSchedule.decode(scheduled().encode());
    expect(race.on(DateTime(2026, 12, 25, 14)), isNull);
    expect(race.on(DateTime(2026, 12, 26, 11, 59)), isNull);
    expect(race.on(DateTime(2026, 12, 26, 12)), same(race.file.scenes.first));
    expect(race.on(DateTime(2026, 12, 27, 18)), same(race.file.scenes.last));
    expect(race.on(DateTime(2026, 12, 27, 22)), isNull);
    expect(race.toggle(false).on(DateTime(2026, 12, 27, 19)), isNull);
    final bs = scheduled({
      'calendar': 'bs',
      'start': '2083-01-01',
      'repeat': 'yearly',
      'until': '2084-01-01',
    });
    expect(bs.on(DateTime(2026, 4, 14)), isNotNull);
    expect(bs.on(CivilCalendar.bs.date(2084, 1)), isNotNull);
    expect(bs.on(CivilCalendar.bs.date(2085, 1)), isNull);
    for (final prompt in [islandPrompt, themePrompt]) {
      DesignFile.parse(prompt.split('\n')[1]);
    }
  });

  test('Invalid schedules and malformed palettes fail on import', () {
    for (final props in [
      {'start': '2026-02-29'},
      {'start': '2026-03-25', 'from': '14:60'},
      {'start': '2026-12-01', 'from': '14:01', 'to': '14:01'},
      {
        'start': '2026-12-01',
        'repeat': 'weekly',
        'weekdays': [0],
      },
      {'start': '2026-12-01', 'repeat': 'daily', 'until': '2026-11-30'},
      {
        'dates': [
          {'date': '2026-12-25', 'scene': 3},
        ],
      },
      {
        'dates': [
          {'date': '2026-12-25'},
          {'date': '2026-12-25'},
        ],
      },
      {'dates': []},
      {'start': '2026-12-25', 'script': true},
    ]) {
      expect(() => scheduled(props), throwsFormatException);
    }
    expect(
      () => DesignFile.parse(
        sample('Apex.theme').json.replaceFirst('data', 'unknown'),
      ),
      throwsFormatException,
    );
  });

  test(
    'Christmas overlap, restart, overnight race, widget captions and privacy',
    () async {
      final s = SettingsProvider();
      await s.load();
      final race = scheduled({
        'dates': [
          {'date': '2026-12-25', 'from': '20:30', 'to': '01:15', 'scene': 1},
        ],
      });
      await s.saveIsland(race);
      final now = DateTime(2026, 12, 25, 21);
      expect(s.scenesFor(now, []).first, same(race));
      expect(race.on(now), same(race.file.scenes.first));
      expect(race.on(DateTime(2026, 12, 26, 1, 14)), isNotNull);
      expect(race.on(DateTime(2026, 12, 26, 1, 15)), isNull);
      await s.chooseIsland(now, Occasion.christmas);
      final again = SettingsProvider();
      await again.load();
      expect(again.scenesFor(now, []).first, Occasion.christmas);
      expect(
        again.scenesFor(DateTime(2026, 12, 26, 1), []).first,
        isA<IslandSchedule>(),
      );
      await again.chooseIsland(now, null);
      final forecast = IslandForecast();
      final data = await forecast.build(
        dayOnly(now),
        again.lightTheme.colorScheme,
        again,
        (_) => [],
        'Rs. 1',
      );
      final slots = (data['days'] as Map)['2026-12-25']['slots'] as List;
      expect(slots.first['caption'], 'Christmas');
      expect(slots.last['from'], 1230);
      expect(slots.last['caption'], 'Race weekend');
      final private = await forecast.build(
        now,
        again.lightTheme.colorScheme,
        again,
        (_) => [],
        null,
      );
      expect(private['days'].toString(), isNot(contains('caption')));
    },
  );

  testWidgets('Apex preview and same-seed colour updates', (t) async {
    final p = SettingsProvider();
    final file = sample('Apex.theme');
    await p.customTheme(file);
    for (final theme in [p.lightTheme, p.darkTheme]) {
      final r = theme.extension<DesignRoles>()!;
      for (final bg in [r.bg, r.surface]) {
        for (final color in [
          r.primary,
          r.text,
          r.accent,
          r.data,
          r.green,
          theme.colorScheme.error,
        ]) {
          final pair = [color.computeLuminance(), bg.computeLuminance()]
            ..sort();
          expect(
            (pair.last + .05) / (pair.first + .05),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    }
    final changed = DesignFile.parse(
      file.json.replaceFirst('#174F80', '#202020'),
    );
    expect(
      p.lightTheme.extension<DesignRoles>()!.data,
      const Color(0xff174F80),
    );
    await p.customTheme(changed);
    expect(
      p.lightTheme.extension<DesignRoles>()!.data,
      const Color(0xff202020),
    );
    final key = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: Material(
              child: SizedBox(width: 260, child: ImportedThemePreview(file)),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Rs. 2,450'), findsNWidgets(2));
    await capture(t, key, 'Apex');
  });

  testWidgets(
    'Preview dated scenes and override the file schedule on a small phone',
    (t) async {
      t.view.physicalSize = const Size(340, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final s = SettingsProvider();
      await s.saveIsland(
        scheduled({
          'dates': [
            {'date': '2026-12-25', 'scene': 2, 'from': '14:30', 'to': '16:45'},
          ],
        }),
      );
      await t.pumpWidget(
        ChangeNotifierProvider.value(
          value: s,
          child: MaterialApp(theme: s.lightTheme, home: const IslandStudio()),
        ),
      );
      await t.ensureVisible(find.text('Race weekend'));
      await t.pump();
      await t.tap(find.text('Race weekend'));
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      await t.ensureVisible(find.text('Dates and times'));
      await t.tap(find.text('Dates and times'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      final race = find.textContaining('14:30');
      await t.ensureVisible(race);
      await t.pump();
      await t.tap(race);
      await t.pump();
      expect(find.textContaining('Scene 2 of 2'), findsOneWidget);
      final toggle = find.text('Use schedule from file');
      await t.ensureVisible(toggle);
      await t.tap(toggle);
      await t.pump();
      await t.tap(find.text('Save island'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(s.customIslands.single.repeat, 'yearly');
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Race weekend scenes at actual island aspect ratio', (t) async {
    final file = sample('Race-weekend.island');
    final key = GlobalKey();
    final scheme = SettingsProvider().lightTheme.colorScheme;
    await t.pumpWidget(
      Center(
        child: RepaintBoundary(
          key: key,
          child: Row(
            textDirection: TextDirection.ltr,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final scene in file.scenes)
                ColoredBox(
                  color: scene.skyFor(scheme),
                  child: CustomPaint(
                    size: const Size(360, 100),
                    painter: IslandPainter(scene, scheme),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await capture(t, key, 'Race-weekend');
  });

  test('Choices rotate once per celebration and manual preferences survive restart', () async {
    final p = SettingsProvider();
    final day = DateTime(2026, 12, 31);
    for (final event in Occasion.values) {
      expect(
        p.artB(event, day) != p.artB(event, DateTime(2027, 12, 31)),
        p.choice(event) == IslandChoice.rotate,
      );
    }
    expect(
      p.artB(Occasion.newYear, day),
      p.artB(Occasion.newYear, DateTime(2027)),
    );
    expect(p.choice(Occasion.tihar), IslandChoice.first);
    expect(p.choice(Occasion.buddha), IslandChoice.second);
    await p.showScene(Occasion.tihar, false);
    await p.pickScene(Occasion.dashain, IslandChoice.second);
    await p.customTheme(sample('Juniper.theme'));
    final first = CivilCalendar.bs.date(2083, 9);
    final item = IslandSchedule(
      sample('Fewa.island'),
      first,
      CivilCalendar.bs,
      'yearly',
      true,
    );
    await p.saveIsland(item);
    final again = SettingsProvider();
    await again.load();
    expect(again.shown(Occasion.tihar), false);
    expect(again.choice(Occasion.dashain), IslandChoice.second);
    expect(again.themeFile?.name, 'Juniper');
    expect(again.lightTheme.brightness, Brightness.light);
    expect(again.darkTheme.brightness, Brightness.dark);
    final saved = again.customIslands.single;
    expect(saved.on(shiftDay(first, -1)), isNull);
    expect(saved.on(first), same(saved.file.scenes.first));
    expect(
      saved.on(CivilCalendar.bs.date(2084, 9)),
      same(saved.file.scenes.last),
    );
    await again.saveIsland(saved.toggle(false), replace: 0);
    expect(again.customIslands.single.on(first), isNull);
  });
  testWidgets('animated scenery respects reduced motion and hidden tabs', (
    tester,
  ) async {
    final scene = sample('Fewa-day.island').scenes.first;
    Future<void> render(bool visible, bool reduced) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: TickerMode(enabled: visible, child: IslandArtwork(scene)),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
    }

    IslandPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.descendant(
                    of: find.byType(IslandArtwork),
                    matching: find.byType(CustomPaint),
                  ),
                )
                .painter
            as IslandPainter;
    await render(true, false);
    expect(painter().animation!.value, greaterThan(0));
    await render(false, false);
    expect(painter().animation, isNull);
    await render(true, true);
    expect(painter().animation, isNull);
    await render(true, false);
    expect(painter().animation, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });

  test(
    'timed artwork follows local time and sends static slots to the launcher',
    () async {
      final settings = SettingsProvider();
      await settings.load();
      final file = sample('Fewa-day.island');
      final day = DateTime(2027, 2, 7);
      final item = IslandSchedule(file, day, CivilCalendar.ad, 'once', true);
      await settings.saveIsland(item);
      expect(item.on(day)!.from, 18 * 60);
      expect(item.on(DateTime(2027, 2, 7, 10))!.from, 600);
      final data = await IslandForecast().build(
        day,
        settings.lightTheme.colorScheme,
        settings,
        (_) => const [],
        null,
      );
      final first = (data['days'] as Map)['2027-02-07'] as Map;
      expect((first['slots'] as List).map((s) => s['from']), [
        0,
        360,
        600,
        960,
        1080,
      ]);
      expect(first.containsKey('amount'), isFalse);
    },
  );
  test('The importer rejects script fields, oversized files and invalid drawing instructions', () {
    final raw = sample('Fewa.island').json;
    for (final text in [
      raw.replaceFirst('"version"', '"script":"bad","version"'),
      raw.replaceFirst('circle', 'image'),
      raw.replaceFirst('242,28', '1e999,28'),
      ' ' * 99000,
    ]) {
      expect(() => DesignFile.parse(text), throwsFormatException);
    }
  });
  test('Forecast shares art, protects amounts, and never carries the previous month forward', () async {
    final settings = SettingsProvider();
    final forecast = IslandForecast();
    final scheme = settings.lightTheme.colorScheme;
    final start = DateTime(2026, 12, 29);
    final hidden = await forecast.build(
      start,
      scheme,
      settings,
      (_) => [],
      null,
    );
    expect((hidden['days'] as Map).length, 8);
    expect((hidden['art'] as List).length, lessThan(8));
    expect(hidden['days'].toString(), isNot(contains('amount')));
    final visible = await forecast.build(
      start,
      scheme,
      settings,
      (_) => [],
      'Rs. 42',
    );
    final days = visible['days'] as Map;
    expect(days['2026-12-31']['amount'], 'Rs. 42');
    expect(days['2027-01-01']['amount'], isNull);
    expect(days['2027-01-01']['art'], days['2026-12-31']['art']);
  });
  testWidgets(
    'Island controls, calendar search, widget shelf and 16 footprints',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 800);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final p = SettingsProvider();
      final key = GlobalKey();
      Future<void> render(Widget page, {bool dark = false}) async {
        await t.pumpWidget(
          ChangeNotifierProvider.value(
            value: p,
            child: RepaintBoundary(
              key: key,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: dark ? p.darkTheme : p.lightTheme,
                home: page,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      }

      await render(const IslandStudio());
      await capture(t, key, 'Islands');
      expect(find.text('B'), findsNothing);
      await t.ensureVisible(find.text('Celebrations'));
      await t.pumpAndSettle();
      await t.tap(find.text('Celebrations'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('island-dashain')),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      final dashain = find.byKey(const ValueKey('island-dashain'));
      await t.ensureVisible(dashain);
      await t.pumpAndSettle();
      await t.tap(dashain);
      await t.pumpAndSettle();
      await t.tap(find.text('B'));
      await t.pumpAndSettle();
      expect(p.choice(Occasion.dashain), IslandChoice.second);
      Navigator.pop(t.element(find.text('B')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byType(TextField),
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      await t.enterText(find.byType(TextField), 'tihar');
      await t.pumpAndSettle();
      final tile = find.byKey(const ValueKey('island-tihar'));
      await t.ensureVisible(tile);
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: tile, matching: find.byType(Checkbox)));
      await t.pumpAndSettle();
      expect(p.shown(Occasion.tihar), false);
      await t.tap(tile);
      await t.pumpAndSettle();
      expect(find.text(Occasion.tihar.first), findsWidgets);
      Navigator.pop(t.element(find.text('B')));
      await t.pumpAndSettle();
      await p.saveIsland(
        IslandSchedule(
          sample('Fewa.island'),
          dayOnly(DateTime.now()),
          CivilCalendar.ad,
          'once',
          true,
        ),
      );
      await render(const WidgetsScreen());
      await capture(t, key, 'Widgets');
      await p.setHideWidgetAmounts(true);
      await render(const WidgetsScreen(), dark: true);
      await capture(t, key, 'Private');
      for (final theme in [p.lightTheme, p.darkTheme]) {
        for (int c = 1; c <= 4; c++) {
          for (int r = 1; r <= 4; r++) {
            await render(
              Material(
                child: Center(
                  child: SizedBox(
                    width: 76.0 * c,
                    height: 76.0 * r,
                    child: IslandTile(
                      frame: IslandFrame(
                        DateTime(2026, 12, 25),
                        theme.colorScheme,
                        p,
                        [],
                      ),
                      amount: 'Rs. 1,234,567,890',
                      radius: 18,
                    ),
                  ),
                ),
              ),
              dark: theme.brightness == Brightness.dark,
            );
          }
        }
      }
    },
  );
  testWidgets('Overview artwork remains legible with a full money strip', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1100, 400);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final prefs = SettingsProvider();
    final key = GlobalKey();
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: prefs,
        child: MaterialApp(
          theme: prefs.lightTheme,
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: key,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    for (final (event, b) in [
                      (Occasion.dashain, true),
                      (Occasion.tihar, false),
                      (Occasion.christmas, false),
                    ])
                      SizedBox(
                        width: 350,
                        child: OverviewMonthCard(
                          today: event.example,
                          income: 75000,
                          expenses: 21010,
                          net: 53990,
                          also: '',
                          currency: 'Rs.',
                          onCalendar: () {},
                          checkIn: const SizedBox.shrink(),
                          occasion: event,
                          second: b,
                          preview: true,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Income'), findsNWidgets(3));
    await capture(t, key, 'Year');
  });

  testWidgets('Selected festival pairs and fixed scenes fit a phone card', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(760, 970);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final prefs = SettingsProvider();
    final key = GlobalKey();
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: prefs,
        child: RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: prefs.lightTheme,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: Wrap(
                  spacing: 16,
                  runSpacing: 18,
                  children: [
                    for (final (event, b) in [
                      (Occasion.nepal, false),
                      (Occasion.nepal, true),
                      (Occasion.indra, false),
                      (Occasion.tihar, false),
                      (Occasion.dashain, false),
                      (Occasion.dashain, true),
                      (Occasion.bloom, false),
                      (Occasion.birthday, true),
                    ])
                      SizedBox(
                        width: 356,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            OverviewMonthCard(
                              today: event.example,
                              income: 0,
                              expenses: 0,
                              net: 0,
                              also: '',
                              currency: '',
                              onCalendar: () {},
                              checkIn: const SizedBox.shrink(),
                              occasion: event,
                              second: b,
                              hideMoney: true,
                              preview: true,
                            ),
                            const SizedBox(height: 5),
                            Text(
                              b ? event.second : event.first,
                              style: prefs.lightTheme.textTheme.titleMedium,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await capture(t, key, 'Festival-scenes');
  });
}
