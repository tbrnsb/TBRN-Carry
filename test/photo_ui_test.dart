import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journeys_screen.dart';
import 'package:daily_companion/services/photo_picker.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/photo_thumbnail.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// A 1×1 PNG, so `Image.memory` decodes a real image instead of reporting a
/// decode error the test would then have to explain.
final List<int> _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Stands in for the platform picker. Tests must never construct the real one:
/// `image_picker` talks to a platform channel that does not exist here.
class _FakePicker implements PhotoPicker {
  _FakePicker(this.path);

  /// The file the fake "gallery" returns.
  final String path;

  int picks = 0;

  /// No camera, which also means `capturePhoto` skips the source sheet and
  /// goes straight to the gallery — the same path a desktop takes.
  @override
  bool get supportsCamera => false;

  @override
  Future<String?> pick(PhotoSource source) async {
    picks++;
    return path;
  }
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  late Directory temp;
  late PhotoStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_ui_test');
    store = PhotoStore(root: Directory('${temp.path}/journey_photos'));
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  /// The picked file, on disk, as the OS gallery would hand it over.
  ///
  /// Callers run this inside `tester.runAsync`: writing a file is real IO, and
  /// a future from the real event loop never completes in a test body's
  /// fake-async zone.
  Future<String> galleryFile(String name) async {
    final file = File('${temp.path}/$name');
    await file.writeAsBytes(_pngBytes);
    return file.path;
  }

  /// Whether a file is still on disk, read safely from a widget test.
  Future<bool> fileExists(WidgetTester tester, String path) async {
    return (await tester.runAsync(() => File(path).exists()))!;
  }

  /// Pumps until the tree settles.
  ///
  /// A bare `pumpAndSettle` would spin forever here: the pick and the copy are
  /// real file IO, which the fake-async zone cannot complete.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Taps something whose handler writes to disk.
  ///
  /// The tap, and the continuations it starts, must run in the real async
  /// zone: a Hive or file write begun from the fake zone never completes and
  /// deadlocks every later test in the file.
  Future<void> tapWriting(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      await tester.tap(finder);
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await settle(tester);
  }

  /// Pumps until [condition] holds, letting the real write land first.
  ///
  /// WHY THIS EXISTS. `tapWriting` waits a FIXED 400 ms plus twelve pumps for
  /// disk work. How long the pick's copy actually takes depends on machine
  /// load: under a full-suite run the copy landed after that fixed wait, so
  /// the assertion read a still-null record and the still-running copy then
  /// hit a temp directory tearDown had already deleted. This waits for the
  /// WRITE instead of for a duration.
  ///
  /// The wait is BOUNDED: [timeout] turns a genuine regression into a normal
  /// failure carrying [reason], rather than an unbounded pump loop that hangs
  /// the suite. Nothing here relaxes an assertion — callers still assert what
  /// they asserted before; they just stop asserting mid-write.
  Future<void> pumpUntil(
    WidgetTester tester,
    FutureOr<bool> Function() condition, {
    required String reason,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final ready = await tester.runAsync(() async {
        // A REAL delay: pending file IO only advances on the real event loop,
        // which a bare `tester.pump` does not run.
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return condition();
      });
      if (ready == true) {
        await settle(tester);
        return;
      }
      if (DateTime.now().isAfter(deadline)) {
        expect(
          ready,
          isTrue,
          reason:
              'pumpUntil gave up after ${timeout.inMilliseconds}ms waiting '
              'for: $reason',
        );
      }
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> useOriginal(WidgetTester tester) async {
    final button = find.text('Use original');
    await pumpUntil(
      tester,
      () => button.evaluate().isNotEmpty,
      reason: 'the photo crop editor to open',
    );
    await tapWriting(tester, button);
  }

  Future<void> openCropPreview(WidgetTester tester) async {
    final preview = find.widgetWithText(FilledButton, 'Preview crop');
    await pumpUntil(
      tester,
      () =>
          preview.evaluate().isNotEmpty &&
          tester.widget<FilledButton>(preview).onPressed != null,
      reason: 'the crop editor to prepare the original',
    );
    await tapWriting(tester, preview);
    await pumpUntil(
      tester,
      () => find.text('Use photo').evaluate().isNotEmpty,
      reason: 'the preview to render',
    );
  }

  group('a packing item photo', () {
    late ChecklistProvider provider;
    late Checklist checklist;

    Future<ChecklistItem> seed(WidgetTester tester) async {
      provider = ChecklistProvider(photoStore: store);
      addTearDown(provider.dispose);
      final item = ChecklistItem(
        id: 'item-camera',
        checklistId: '',
        name: 'Camera',
      );
      checklist = Checklist(name: 'Pack', description: '');
      await tester.runAsync(() async {
        await provider.initialize();
        await provider.addChecklist(checklist);
        await provider.addItemToChecklist(checklist.id, item);
      });
      // The seeded item was created with a placeholder id; read the live one.
      return provider.checklists.single.items.single;
    }

    Widget app(PhotoPicker picker) {
      return ChangeNotifierProvider<ChecklistProvider>.value(
        value: provider,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: ChecklistDetailScreen(
            checklist: provider.checklists.single,
            photoPicker: picker,
          ),
        ),
      );
    }

    testWidgets('a photo is added from the row menu and becomes a thumbnail', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final item = await seed(tester);
      final picked = (await tester.runAsync(() => galleryFile('camera.png')))!;
      final picker = _FakePicker(picked);

      await tester.pumpWidget(app(picker));
      await settle(tester);

      // No always-visible photo control on a row without a photo...
      expect(find.byType(PhotoThumbnail), findsNothing);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);

      // ...the action is in the row's own overflow.
      await tapWriting(tester, find.byKey(ValueKey('item-menu-${item.id}')));
      expect(find.text('Add photo'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('View photo'), findsNothing);

      await tapWriting(
        tester,
        find.widgetWithText(PopupMenuItem<String>, 'Add photo'),
      );
      await useOriginal(tester);

      expect(picker.picks, 1);
      // Wait for the WRITE, not for a duration: the thumbnail only exists
      // once the real copy has finished and the provider has the record.
      await pumpUntil(
        tester,
        () => provider.checklists.single.items.single.photo != null,
        reason: 'the picked photo to be copied to the photo folder',
      );
      expect(
        find.byType(PhotoThumbnail),
        findsOneWidget,
        reason: 'a picked photo shows as a thumbnail in the row',
      );
      final saved = provider.checklists.single.items.single.photo;
      expect(saved, isNotNull);
      expect(await fileExists(tester, saved!.path), isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('removing it in the viewer brings the Add photo action back', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final item = await seed(tester);
      final picked = (await tester.runAsync(() => galleryFile('camera.png')))!;
      final picker = _FakePicker(picked);

      await tester.pumpWidget(app(picker));
      await settle(tester);
      await tapWriting(tester, find.byKey(ValueKey('item-menu-${item.id}')));
      await tapWriting(
        tester,
        find.widgetWithText(PopupMenuItem<String>, 'Add photo'),
      );
      await useOriginal(tester);

      // The copy is real IO: wait for it before reading the record, or the
      // assertion races the write (and the tearDown that follows it).
      await pumpUntil(
        tester,
        () => provider.checklists.single.items.single.photo != null,
        reason: 'the picked photo to be copied to the photo folder',
      );

      final saved = provider.checklists.single.items.single.photo!;
      expect(await fileExists(tester, saved.path), isTrue);

      // The thumbnail opens the full-screen viewer, which owns replace and
      // delete. Nothing is deleted until the user asks for it there.
      await tapWriting(tester, find.byType(PhotoThumbnail));
      expect(find.byKey(const ValueKey('photo-viewer')), findsOneWidget);

      await tapWriting(
        tester,
        find.byKey(const ValueKey('photo-viewer-delete')),
      );

      // The delete is also real IO: wait until BOTH the record and the file
      // are gone, so nothing is asserted — or torn down — mid-delete.
      await pumpUntil(tester, () async {
        final photo = provider.checklists.single.items.single.photo;
        return photo == null && !await File(saved.path).exists();
      }, reason: 'the photo record to clear and its file to be deleted');

      expect(find.byKey(const ValueKey('photo-viewer')), findsNothing);
      expect(find.byType(PhotoThumbnail), findsNothing);
      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
      await tapWriting(tester, find.byKey(ValueKey('item-menu-${item.id}')));
      expect(find.text('Add photo'), findsOneWidget);
      expect(find.text('Replace photo'), findsNothing);
      expect(provider.checklists.single.items.single.photo, isNull);
      expect(
        await fileExists(tester, saved.path),
        isFalse,
        reason: 'the record no longer points at the file, so the file goes too',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('deleting the row deletes its photo file', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final item = await seed(tester);
      final picked = (await tester.runAsync(() => galleryFile('camera.png')))!;
      final picker = _FakePicker(picked);

      await tester.pumpWidget(app(picker));
      await settle(tester);
      await tapWriting(tester, find.byKey(ValueKey('item-menu-${item.id}')));
      await tapWriting(
        tester,
        find.widgetWithText(PopupMenuItem<String>, 'Add photo'),
      );
      await useOriginal(tester);

      // Wait for the copy to land before reading the record off disk state.
      await pumpUntil(
        tester,
        () => provider.checklists.single.items.single.photo != null,
        reason: 'the picked photo to be copied to the photo folder',
      );

      final saved = provider.checklists.single.items.single.photo!;
      expect(await fileExists(tester, saved.path), isTrue);

      await tapWriting(tester, find.byKey(ValueKey('item-menu-${item.id}')));
      await tapWriting(
        tester,
        find.widgetWithText(PopupMenuItem<String>, 'Delete'),
      );
      expect(find.text('Delete item?'), findsOneWidget);

      await tapWriting(tester, find.widgetWithText(TextButton, 'Delete'));

      // Row removal and file removal are both real IO; wait for both, because
      // the assertion below is about the FILE, not only about the row.
      await pumpUntil(tester, () async {
        final gone =
            provider.checklists.isEmpty ||
            provider.checklists.single.items.isEmpty;
        return gone && !await File(saved.path).exists();
      }, reason: 'the item row to be removed and its photo file deleted');

      expect(provider.checklists.single.items, isEmpty);
      expect(
        await fileExists(tester, saved.path),
        isFalse,
        reason: 'an item that no longer exists must not leave its photo behind',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'adjusting a saved item photo updates its provider and thumbnail',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final item = await seed(tester);
        final source = File('${temp.path}/grid.png')
          ..writeAsBytesSync(img.encodePng(img.Image(width: 120, height: 80)));
        final original = (await tester.runAsync(() async {
          final photo = await store.savePickedFile(source.path);
          await provider.setItemPhoto(item.id, photo);
          return photo;
        }))!;
        final picker = _FakePicker(source.path);
        await tester.pumpWidget(app(picker));
        await settle(tester);
        await tapWriting(tester, find.byType(PhotoThumbnail));
        final adjust = find.byTooltip('Adjust crop');
        await pumpUntil(
          tester,
          () => adjust.evaluate().isNotEmpty,
          reason: 'the viewer to offer re-editing',
        );
        await tapWriting(tester, adjust);
        await openCropPreview(tester);
        expect(provider.checklists.single.items.single.photo, original);
        await tapWriting(tester, find.text('Use photo'));
        await pumpUntil(
          tester,
          () async =>
              provider.checklists.single.items.single.photo!.path !=
                  original.path &&
              !await File(original.path).exists(),
          reason: 'the provider to persist the crop and remove the old display',
        );

        final cropped = provider.checklists.single.items.single.photo!;
        expect(cropped.originalPath, original.originalPath);
        expect(await fileExists(tester, cropped.originalPath!), isTrue);
        expect(await fileExists(tester, cropped.path), isTrue);
        expect(cropped.crop!.preset, 'Free');
        expect(picker.picks, 0);
        await tester.tap(find.byType(CloseButton));
        await settle(tester);
        expect(
          tester.widget<PhotoThumbnail>(find.byType(PhotoThumbnail)).photo,
          cropped,
        );
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('the trip cover', () {
    late JourneyProvider journeys;
    late Journey journey;

    Future<LocalPhoto> coverFile(WidgetTester tester) async {
      final photo = (await tester.runAsync(() async {
        final path = await galleryFile('cover.png');
        return store.savePickedFile(path);
      }))!;
      return photo;
    }

    Future<void> pumpDetail(WidgetTester tester, PhotoPicker picker) async {
      journey = Journey(
        id: 'trip-cover',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 18, 8),
      );
      journeys = JourneyProvider(photoStore: store);
      addTearDown(journeys.dispose);
      final transactions = TransactionProvider();
      addTearDown(transactions.dispose);
      final places = LocationProvider();
      addTearDown(places.dispose);
      final settings = (await tester.runAsync(() async {
        final s = SettingsProvider();
        await s.load();
        return s;
      }))!;

      await tester.runAsync(() async {
        await journeys.initialize();
        await journeys.addJourney(journey);
        await transactions.initialize();
        await places.initialize();
      });
      journey = journeys.getJourneyById(journey.id)!;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<TransactionProvider>.value(
              value: transactions,
            ),
            ChangeNotifierProvider<LocationProvider>.value(value: places),
            ChangeNotifierProvider<SettingsProvider>.value(value: settings),
            ChangeNotifierProvider(
              create: (_) => ChecklistProvider(photoStore: store),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: JourneyDetailScreen(journey: journey, photoPicker: picker),
          ),
        ),
      );
      await settle(tester);
    }

    /// Opens the Photos sheet: the cover and the stop photos live there, not
    /// in a block at the top of the page.
    Future<void> openPhotosSheet(WidgetTester tester) async {
      final toggle = find.byKey(const ValueKey('journey-details-toggle'));
      await tester.ensureVisible(toggle);
      await settle(tester);
      await tester.tap(toggle);
      await settle(tester);

      final add = find.byKey(const ValueKey('journey-photo-add'));
      await tester.ensureVisible(add);
      await settle(tester);
      await tester.tap(add);
      await settle(tester);
    }

    testWidgets('the header offers a cover, then shows and removes it', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final picked = (await tester.runAsync(() => galleryFile('cover.png')))!;
      final picker = _FakePicker(picked);
      await pumpDetail(tester, picker);
      await openPhotosSheet(tester);

      final coverAdd = find.byKey(const ValueKey('journey-cover-add'));
      expect(coverAdd, findsOneWidget);
      expect(
        find.descendant(of: coverAdd, matching: find.text('Add photo')),
        findsOneWidget,
      );

      await tapWriting(tester, coverAdd);
      await useOriginal(tester);

      // The cover write is real IO too: wait for the record before asserting
      // the widget that renders it.
      await pumpUntil(
        tester,
        () => journeys.getJourneyById(journey.id)?.coverPhoto != null,
        reason: 'the picked cover photo to be copied to the photo folder',
      );

      expect(find.byKey(const ValueKey('journey-cover')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('journey-cover-change')),
        findsOneWidget,
      );
      final cover = journeys.getJourneyById(journey.id)!.coverPhoto!;
      expect(await fileExists(tester, cover.path), isTrue);

      await tapWriting(
        tester,
        find.byKey(const ValueKey('journey-cover-change')),
      );
      await tapWriting(
        tester,
        find.byKey(const ValueKey('photo-viewer-delete')),
      );

      // Wait for the record AND the file: the assertions below check both,
      // and teardown must not delete the temp dir under a pending copy.
      await pumpUntil(tester, () async {
        final current = journeys.getJourneyById(journey.id);
        return current != null &&
            current.coverPhoto == null &&
            !await File(cover.path).exists();
      }, reason: 'the cover record to clear and its file to be deleted');

      expect(
        find.byKey(const ValueKey('journey-cover-add')),
        findsOneWidget,
        reason: 'removing the cover falls back to the placeholder',
      );
      expect(journeys.getJourneyById(journey.id)!.coverPhoto, isNull);
      expect(await fileExists(tester, cover.path), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('stop photos use the same crop and re-edit flow', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final source = File('${temp.path}/waypoint.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 120, height: 80)));
      final picker = _FakePicker(source.path);
      await pumpDetail(tester, picker);
      final stop = journey.sortedStops.first;
      LocalPhoto? stopPhoto() => journeys
          .getJourneyById(journey.id)!
          .stops
          .firstWhere((candidate) => candidate.id == stop.id)
          .photo;
      await openPhotosSheet(tester);
      final add = find.byKey(ValueKey('stop-photo-add-${stop.id}'));
      await tester.ensureVisible(add);
      await tapWriting(tester, add);
      await openCropPreview(tester);
      expect(stopPhoto(), isNull);
      await tapWriting(tester, find.text('Use photo'));
      await pumpUntil(
        tester,
        () => stopPhoto() != null,
        reason: 'stop photo to save',
      );

      final first = stopPhoto()!;
      final thumb = find.byKey(ValueKey('stop-photo-${stop.id}')).hitTestable();
      await tapWriting(tester, thumb);
      final adjust = find.byTooltip('Adjust crop');
      await pumpUntil(
        tester,
        () => adjust.evaluate().isNotEmpty,
        reason: 'the stop photo viewer to offer re-editing',
      );
      await tapWriting(tester, adjust);
      await useOriginal(tester);
      await pumpUntil(
        tester,
        () async =>
            stopPhoto()?.crop == null && !await File(first.path).exists(),
        reason: 'the stop photo to return to its original framing',
      );

      final updated = stopPhoto()!;
      expect(updated.originalPath, first.originalPath);
      expect(File(updated.path).readAsBytesSync(), source.readAsBytesSync());
      expect(picker.picks, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a past trip with a cover shows a thumbnail in its row', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final cover = await coverFile(tester);
      final trip = Journey(
        id: 'trip-cover',
        destination: 'Pokhara',
        origin: 'Kathmandu',
        startTime: DateTime(2026, 10, 18, 8),
        endTime: DateTime(2026, 10, 19, 18),
        coverPhoto: cover,
      );
      final provider = JourneyProvider(photoStore: store);
      addTearDown(provider.dispose);
      await tester.runAsync(() async {
        await provider.initialize();
        await provider.addJourney(trip);
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: provider),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(
              create: (_) => ChecklistProvider(photoStore: store),
            ),
          ],
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const JourneysScreen(),
          ),
        ),
      );
      await settle(tester);

      // A trip with a photo is recognisable at a glance in a list of ten.
      // (The RUNNING trip's card states its route instead; its cover is the
      // 180px header on the trip's own screen, asserted above.)
      final thumb = find.byKey(
        const ValueKey('journey-cover-thumb-trip-cover'),
      );
      await tester.scrollUntilVisible(
        thumb,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(thumb, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
