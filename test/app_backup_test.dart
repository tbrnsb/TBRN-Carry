import 'package:flutter/foundation.dart' show debugPrint;

import 'dart:convert';

import 'package:daily_companion/models/island.dart';
import 'package:daily_companion/models/place_card.dart';
import 'package:daily_companion/models/widget_style.dart';
import 'package:daily_companion/utils/civil_calendar.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/models/calendar_event.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';

import 'visual_smoke_test.dart' show initTestStorage;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  test(
    'large ledger cold read, cached read and edited records agree',
    () async {
      final storage = StorageService();
      final day = DateTime(2026, 10, 1);
      for (int i = 0; i < 450; i++) {
        await storage.addTransaction(
          Expense(
            amount: 1,
            category: ExpenseCategory.food,
            description: 'Entry $i',
            date: day,
          ),
        );
      }
      final timer = Stopwatch()..start();
      final first = await storage.getAllTransactions();
      final cold = timer.elapsedMicroseconds;
      timer.reset();
      final second = await storage.getAllTransactions();
      final repeat = timer.elapsedMicroseconds;
      expect(first.length, 450);
      expect(second.last, same(first.last));
      debugPrint('450 rows, cold $cold us, repeated $repeat us');
      await storage.deleteTransaction(first.first.id);
      expect((await storage.getAllTransactions()).length, 449);
      await storage.updateTransaction(
        (first.last as Expense).copyWith(description: 'Changed'),
      );
      expect((await storage.getAllTransactions()).last.description, 'Changed');
    },
  );
  test(
    'restore keeps active and inactive themes, widget art and timed scenes',
    () async {
      final settings = SettingsProvider();
      await settings.load();
      for (final name in ['Juniper', 'Epic grade']) {
        await settings.customTheme(
          DesignFile.parse(
            '{"version":1,"name":"$name","light":"#117653","dark":"#55BB99"}',
          ),
        );
        if (name == 'Juniper') {
          await settings.setPalette(AppPalette.values.first);
        }
      }
      await settings.setWidgetStyle(
        LauncherCard.graph,
        WidgetStyle(illustrated: true, imported: settings.themeFiles.first),
      );
      await settings.setWeekly('Midweek plan', true);
      final file = DesignFile.parse(
        jsonEncode({
          'version': 1,
          'name': 'Time',
          'scenes': [
            for (int i = 1; i <= 8; i++)
              {
                'from': '0$i:00',
                'sky': '#AACCEE',
                'darkSky': '#123345',
                'footer': '#456789',
                'darkFooter': '#101010',
                'motion': {'layer': 0, 'dx': 4, 'dy': 2, 'seconds': 8},
                'shapes': [
                  ['circle', '#FFC456', 25, 44, 9],
                ],
              },
          ],
        }),
      );
      await settings.saveIsland(
        IslandSchedule(file, DateTime(2025), CivilCalendar.ad, 'daily', true),
      );
      final race = DesignFile.parse(
        File('examples/Flying-lap.island.json').readAsStringSync(),
      );
      await settings.saveIsland(
        IslandSchedule(
          race,
          race.timing!.start,
          race.timing!.calendar,
          'file',
          true,
        ),
      );
      final design = PlaceCardDesign.parse(
        File('examples/Stillwater.card.json').readAsStringSync(),
      );
      await settings.addPlaceCard(design);
      await settings.setEventIcon(CalendarEvent.birthday, 'Present');
      await settings.setEventIcon(CalendarEvent.payday, 'Wallet');
      await settings.setEventIcon(CalendarEvent.debt, 'Balance');
      await settings.setMatchReceipt(false);
      await StorageService().addLocation(
        Location(
          name: 'Lake',
          latitude: 28.3,
          longitude: 83.9,
          description: '',
          artwork: design.id,
          color: 'original',
          mirrorArtwork: true,
          artStrength: .29,
        ),
      );
      final payload = await AppBackupService.create();
      await (await SharedPreferences.getInstance()).clear();
      final support = Directory.systemTemp.createTempSync('art-backup');
      addTearDown(() => support.deleteSync(recursive: true));
      await AppBackupService.restore(
        payload,
        supportDirectory: () async => support,
      );
      final restored = SettingsProvider();
      await restored.load();
      expect(restored.themeName, 'Epic grade');
      expect(restored.eventChoice(CalendarEvent.birthday), 'Present');
      expect(restored.eventChoice(CalendarEvent.payday), 'Wallet');
      expect(restored.eventChoice(CalendarEvent.debt), 'Balance');
      expect(restored.matchReceipt, isFalse);
      final place = (await StorageService().getAllLocations()).single;
      expect(restored.placeCard(place.artwork)?.name, 'Stillwater');
      expect(place.mirrorArtwork, isTrue);
      expect(place.artStrength, .29);
      expect(place.color, 'original');
      expect(restored.themeFiles.map((f) => f.name), ['Juniper', 'Epic grade']);
      expect(restored.widgetStyle(LauncherCard.graph).illustrated, isTrue);
      expect(
        restored.widgetStyle(LauncherCard.graph).imported?.name,
        "Juniper",
      );
      expect(restored.weeklyEnabled('Midweek plan'), isTrue);
      final weekend = restored.customIslands.first;
      expect(weekend.on(DateTime(2026, 12, 27, 18))!.from, 1080);
      expect(weekend.on(DateTime(2026, 12, 27, 22)), isNull);
      final schedule = restored.customIslands.last;
      expect(schedule.on(DateTime(2026))!.from, 480);
      final scene = schedule.on(DateTime(2026, 1, 1, 3, 59))!;
      expect(scene.from, 180);
      expect(scene.motion!.layer, 0);
      expect(
        scene.skyFor(restored.darkTheme.colorScheme),
        isNot(scene.skyFor(restored.lightTheme.colorScheme)),
      );
      expect(
        scene.footerFor(restored.darkTheme.colorScheme),
        isNot(scene.footerFor(restored.lightTheme.colorScheme)),
      );
    },
  );

  test(
    'a corrupt card stops a restore before existing places change',
    () async {
      final payload = await AppBackupService.create();
      (payload['preferences'] as Map)[PlaceCardDesign.storageKey] = [
        '{"type":"place-card","version":1}',
      ];
      await StorageService().addLocation(
        Location(
          name: 'My saved place',
          latitude: 28.3,
          longitude: 83.9,
          description: '',
        ),
      );
      final support = Directory.systemTemp.createTempSync('invalid-card');
      addTearDown(() => support.deleteSync(recursive: true));
      await expectLater(
        AppBackupService.restore(
          payload,
          supportDirectory: () async => support,
        ),
        throwsFormatException,
      );
      expect(
        (await StorageService().getAllLocations()).single.name,
        'My saved place',
      );
    },
  );

  test('unconfirmed stop positions stay local and cannot be injected through a backup', () async {
    const key = 'active_journey_stop_suggestions';
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, 'pending private stop');
    final payload = await AppBackupService.create();
    final preferences = payload['preferences'] as Map;
    expect(preferences.containsKey(key), isFalse);
    expect(prefs.getString(key), 'pending private stop');
    preferences[key] = 'different stop from another phone';
    final support = Directory.systemTemp.createTempSync('pending_stop');
    addTearDown(() => support.deleteSync(recursive: true));
    await AppBackupService.restore(
      payload,
      supportDirectory: () async => support,
    );
    expect(prefs.containsKey(key), isFalse);
  });

  test('a full backup restores records and a photo', () async {
    final storage = StorageService();
    final photoDir = Directory.systemTemp.createTempSync('backup_photo');
    addTearDown(() => photoDir.deleteSync(recursive: true));
    final sourcePhoto = File('${photoDir.path}/boots.jpg')
      ..writeAsBytesSync([1, 2, 3, 4]);

    await storage.addTransaction(
      Expense(
        amount: 250,
        category: ExpenseCategory.food,
        description: 'Lunch',
        date: DateTime(2026, 11, 4),
      ),
    );
    await storage.addJourney(
      Journey(
        destination: 'Pokhara',
        origin: 'Kathmandu',
        coverPhoto: LocalPhoto(path: sourcePhoto.path),
      ),
    );

    final payload = await AppBackupService.create();

    expect(payload['version'], 2);
    expect((payload['boxes'] as Map).keys, contains('transactions'));
    expect((payload['photos'] as Map)[sourcePhoto.path], isNotNull);

    await storage.clear();
    expect(await storage.getAllTransactions(), isEmpty);

    final support = Directory.systemTemp.createTempSync('backup_restore');
    addTearDown(() => support.deleteSync(recursive: true));
    final result = await AppBackupService.restore(
      payload,
      supportDirectory: () async => support,
    );

    expect(result.counts.transactions, 1);
    expect(result.photos, 1);
    final transactions = await storage.getAllTransactions();
    expect(transactions.single.description, 'Lunch');
    expect(transactions.single.amount, 250);

    final journey = (await storage.getAllJourneys()).single;
    final restoredPhoto = journey.coverPhoto!;
    expect(File(restoredPhoto.path).existsSync(), isTrue);
    expect(File(restoredPhoto.path).readAsBytesSync(), [1, 2, 3, 4]);
    expect(restoredPhoto.path, isNot(sourcePhoto.path));
    expect(restoredPhoto.originalPath, isNull);
    expect(restoredPhoto.crop, isNull);
  });

  test(
    'backup rewrites display and original for covers, stops and items',
    () async {
      final storage = StorageService();
      final dir = await Directory.systemTemp.createTemp('backup_crops');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/source.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 16, height: 8)));
      final store = PhotoStore(root: Directory('${dir.path}/managed'));
      final spec = CropSpec(
        left: .5,
        top: 0,
        width: .5,
        height: 1,
        preset: '1:1',
      );
      final photos = [
        for (var i = 0; i < 3; i++)
          await store.saveCrop(await store.savePickedFile(source.path), spec),
      ];
      await storage.addJourney(
        Journey(
          id: 'photo-trip',
          destination: 'Pokhara',
          origin: 'Kathmandu',
          coverPhoto: photos[0],
          stops: [
            JourneyStop(
              journeyId: 'photo-trip',
              role: JourneyStopRole.waypoint,
              name: 'Junction',
              order: 1,
              photo: photos[1],
            ),
          ],
        ),
      );
      final checklist = Checklist(name: 'Pack', description: '');
      await storage.addChecklist(checklist);
      await storage.addChecklistItem(
        ChecklistItem(
          checklistId: checklist.id,
          name: 'Camera',
          photo: photos[2],
        ),
      );

      final payload = await AppBackupService.create();
      expect(
        (payload['photos'] as Map).keys,
        unorderedEquals([
          for (final photo in photos) ...[photo.path, photo.originalPath],
        ]),
      );
      final scheduled = await AppBackupService.stageAutomatic(
        supportDirectory: () async => dir,
        temporaryDirectory: () async => dir,
      );
      final fromDisk = jsonDecode(
        await File(scheduled).readAsString(),
      ) as Map<String, dynamic>;
      expect(fromDisk['photos'], payload['photos']);
      expect(fromDisk['boxes'], payload['boxes']);
      final result = await AppBackupService.restore(
        fromDisk,
        supportDirectory: () async => dir,
      );
      expect(result.photos, 6);
      final journey = (await storage.getAllJourneys()).single;
      final restored = [
        journey.coverPhoto!,
        journey.stops.firstWhere((stop) => stop.name == 'Junction').photo!,
        (await storage.getAllChecklists()).single.items.single.photo!,
      ];
      for (final (i, photo) in restored.indexed) {
        expect(photo.path, isNot(photos[i].path));
        expect(photo.originalPath, isNot(photos[i].originalPath));
        expect(photo.crop, spec);
        expect(await store.readBytes(photo), await store.readBytes(photos[i]));
        expect(await store.readOriginalBytes(photo), source.readAsBytesSync());
      }
    },
  );

  test('a restored backup migrates rows onto their category ids on reload', () async {
    final storage = StorageService();
    await storage.addCustomCategory(const CustomCategory(name: 'Vinyl'));
    // A row written before custom categories carried a stable id: it holds the
    // NAME only. Restoring it must land the id when the settings reload runs
    // the migration, and the reload must AWAIT that write (month first, then
    // categories) rather than racing the month read.
    await storage.addTransaction(
      Expense(
        amount: 99,
        category: ExpenseCategory.other,
        customCategoryName: 'Vinyl',
        description: 'Record',
        date: DateTime(2026, 11, 4),
      ),
    );

    final payload = await AppBackupService.create();
    await storage.clear();

    final support = Directory.systemTemp.createTempSync('backup_restore');
    addTearDown(() => support.deleteSync(recursive: true));
    await AppBackupService.restore(
      payload,
      supportDirectory: () async => support,
    );

    // What SettingsScreen.reload() does after goToCurrentMonth().
    await TransactionProvider().loadRecentCustomCategories();

    final restored = (await storage.getAllTransactions()).single;
    expect(restored.customCategoryName, 'Vinyl');
    expect(
      restored.customCategoryId,
      isNotNull,
      reason: 'the awaited migration repaired the restored row',
    );
  });

  test('a version 1 backup with a TBRN palette restores and migrates', () async {
    final storage = StorageService();

    // What an older release wrote: the same raw boxes, version 1, a saved
    // theme that no longer exists, and no photos key at all. The version bump
    // must not lock returning users out of their own file.
    final payload = <String, dynamic>{
      'version': 1,
      'boxes': <String, dynamic>{
        StorageService.transactionsBox: <String, dynamic>{
          'old-1': <String, dynamic>{
            'id': 'old-1',
            'amount': 95.0,
            'type': 'expense',
            'category': 'other',
            'description': 'Old coffee',
            'date': '2026-03-04T00:00:00.000',
            'createdAt': '2026-03-04T00:00:00.000',
          },
        },
      },
      'preferences': <String, dynamic>{'theme_palette_name': 'tbrn'},
    };

    final support = Directory.systemTemp.createTempSync('backup_v1');
    addTearDown(() => support.deleteSync(recursive: true));
    final result = await AppBackupService.restore(
      payload,
      supportDirectory: () async => support,
    );

    expect(result.counts.transactions, 1);
    final restored = (await storage.getAllTransactions()).single;
    expect(restored.description, 'Old coffee');
    expect(restored.amount, 95);

    // The restored preference still names the removed family until it is read;
    // SettingsProvider is what turns it into Solitude and rewrites it.
    final settings = SettingsProvider();
    addTearDown(settings.dispose);
    await settings.load();
    expect(settings.palette, AppPalette.solitude);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('theme_palette_name'), 'solitude');
  });

  test(
    'a version 2 backup with a TBRN palette restores and migrates',
    () async {
      final storage = StorageService();

      final payload = <String, dynamic>{
        'version': 2,
        'boxes': <String, dynamic>{
          StorageService.transactionsBox: <String, dynamic>{
            'v2-1': <String, dynamic>{
              'id': 'v2-1',
              'amount': 410.0,
              'type': 'expense',
              'category': 'food',
              'description': 'Dinner on the trip',
              'date': '2026-04-02T19:00:00.000',
              'createdAt': '2026-04-02T19:00:00.000',
            },
          },
        },
        'photos': <String, dynamic>{},
        'preferences': <String, dynamic>{'theme_palette_name': 'tbrn'},
      };

      final support = Directory.systemTemp.createTempSync('backup_v2');
      addTearDown(() => support.deleteSync(recursive: true));
      final result = await AppBackupService.restore(
        payload,
        supportDirectory: () async => support,
      );

      expect(result.counts.transactions, 1);
      final restored = (await storage.getAllTransactions()).single;
      expect(restored.description, 'Dinner on the trip');
      expect(restored.amount, 410);

      final settings = SettingsProvider();
      addTearDown(settings.dispose);
      await settings.load();
      expect(settings.palette, AppPalette.solitude);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme_palette_name'), 'solitude');
    },
  );

  test('a backup round trip keeps packing groups, parents and order', () async {
    final storage = StorageService();
    final checklist = Checklist(id: 'pack-1', name: 'Pack', description: '');
    await storage.addChecklist(checklist);
    await storage.addChecklistItem(
      ChecklistItem(
        id: 'group-1',
        checklistId: 'pack-1',
        name: 'Clothes',
        isGroup: true,
        order: 2,
      ),
    );
    await storage.addChecklistItem(
      ChecklistItem(
        id: 'child-1',
        checklistId: 'pack-1',
        name: 'Socks',
        parentId: 'group-1',
        order: 1,
        isChecked: true,
      ),
    );

    final payload = await AppBackupService.create();
    await storage.clear();

    final support = Directory.systemTemp.createTempSync('backup_groups');
    addTearDown(() => support.deleteSync(recursive: true));
    await AppBackupService.restore(
      payload,
      supportDirectory: () async => support,
    );

    final restored = (await storage.getAllChecklists()).single;
    final group = restored.items.firstWhere((item) => item.id == 'group-1');
    final child = restored.items.firstWhere((item) => item.id == 'child-1');
    expect(group.isGroup, isTrue);
    expect(group.order, 2);
    expect(child.parentId, 'group-1');
    expect(child.order, 1);
    expect(child.isChecked, isTrue);
    expect(restored.childrenOf(group.id).single.id, 'child-1');
  });

  test('a version 3 backup is refused as newer', () async {
    await expectLater(
      AppBackupService.restore(<String, dynamic>{
        'version': 3,
        'boxes': <String, dynamic>{},
      }),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('newer version'),
        ),
      ),
    );
  });
}
