import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/journey_track_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/services/journey_comparison.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart' show Position, LocationPermission;
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

final start = DateTime(2026, 12, 16, 9);
DateTime minute(int n) => start.add(Duration(minutes: n));

Position fix(int n) => Position(
  latitude: 27.7 + n / 1000,
  longitude: 85.3,
  timestamp: minute(n).toUtc(),
  accuracy: 3,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 1,
  speedAccuracy: 0,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final db = StorageService();
  late Directory root;
  late StreamController<Position> feed;
  late JourneyTrackProvider tracks;
  late JourneyProvider journeys;

  JourneyTrackProvider recorder() => JourneyTrackProvider(
    positionStreamFactory: (_) => feed.stream,
    serviceEnabledCheck: () async => true,
    permissionCheck: () async => LocationPermission.always,
  );

  Future<void> open(String folder) async {
    final dir = await Directory('${root.path}/$folder').create();
    await db.initialize(hivePath: dir.path);
    tracks = recorder();
    journeys = JourneyProvider(recorder: tracks);
    await journeys.loadJourneys();
    await tracks.load();
  }

  Future<void> close() async {
    await tracks.stop();
    tracks.dispose();
    journeys.dispose();
    await Hive.close();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = await Directory.systemTemp.createTemp('journey-test');
    feed = StreamController.broadcast(sync: true);
    await open('original');
  });
  tearDown(() async {
    await close();
    await feed.close();
    await root.delete(recursive: true);
  });

  Future<void> seed() async {
    final file = await File('${root.path}/pic').writeAsBytes([1, 2, 3]);
    final journey = Journey(
      id: 'j',
      startTime: start,
      origin: 'Hill',
      destination: 'Lake',
      coverPhoto: LocalPhoto(path: file.path),
      participants: [
        for (final id in ['me', 'other'])
          TripParticipant(id: id, name: id, createdAt: start),
      ],
      localParticipantId: 'me',
      logNotes: [
        for (final n in [2, 6])
          JourneyLogNote(
            id: 'n$n',
            journeyId: 'j',
            text: 'note$n',
            createdAt: minute(n),
          ),
      ],
    );
    final stops = journey.sortedStops.toList();
    stops.last = stops.last.copyWith(arrivedAt: minute(7), loggedAt: minute(8));
    await journeys.addJourney(journey.copyWith(stops: stops));
    await db.addChecklist(
      Checklist(id: 'pack', name: 'Bag', description: '', journeyId: 'j'),
    );
    await db.addChecklistItem(
      ChecklistItem(
        checklistId: 'pack',
        name: 'Camera',
        photo: LocalPhoto(path: file.path),
      ),
    );
    await db.addLocation(
      Location(
        name: 'Hill',
        latitude: 27.7,
        longitude: 85.3,
        description: '',
        journeyId: 'j',
      ),
    );
    for (final n in [2, 6, 7]) {
      await db.addTransaction(
        Expense(
          id: 'e$n',
          amount: n.toDouble(),
          category: ExpenseCategory.food,
          description: 'meal$n',
          date: minute(n),
          journeyId: 'j',
          journeyStopId: stops.last.id,
          paidByParticipantId: n == 7 ? 'other' : 'me',
        ),
      );
    }
    await tracks.sync(activeJourney: journeys.activeJourney, enabled: true);
    for (final n in [-1, 0, 1, 2, 1, 2, 6, 7]) {
      feed.add(fix(n));
    }
    await tracks.flush();
    expect(tracks.trackFor('j')!.points.map((p) => p.at), [
      for (final n in [0, 1, 2, 6, 7]) minute(n).toUtc(),
    ]);
  }

  Future<Map<String, dynamic>> archive() async =>
      jsonDecode(jsonEncode(await AppBackupService.create()))
          as Map<String, dynamic>;

  Future<AppBackupRestoreResult> restore(Map<String, dynamic> backup) async {
    final result = await tracks.suspended(() async {
      final result = await AppBackupService.restore(
        backup,
        supportDirectory: () async => root,
      );
      await tracks.load();
      await journeys.loadJourneys();
      return result;
    });
    await tracks.sync(activeJourney: journeys.activeJourney, enabled: true);
    return result;
  }

  Future<void> verify({required bool active, bool cropped = false}) async {
    final j = journeys.getJourneyById('j')!;
    final track = tracks.trackFor('j')!;
    final expenses = await db.getLiveTransactionsByJourney('j');
    expect(j.isRunning, active);
    expect(j.logNotes.map((n) => n.id), cropped ? ['n2'] : ['n2', 'n6']);
    expect(expenses.map((e) => e.id), cropped ? ['e2'] : ['e7', 'e6', 'e2']);
    expect(expenses.fold<double>(0, (n, e) => n + e.amount), cropped ? 2 : 15);
    expect((expenses.last as Expense).journeyStopId, j.sortedStops.last.id);
    expect(track.points.length, cropped ? 3 : 5);
    expect(track.distanceMeters, closeTo(cropped ? 222 : 333, 2));
    final pack = (await db.getAllChecklists()).single;
    expect(pack.journeyId, 'j');
    expect(pack.items.single.photo!.path, j.coverPhoto!.path);
    expect(File(j.coverPhoto!.path).readAsBytesSync(), [1, 2, 3]);
    expect((await db.getAllLocations()).single.journeyId, 'j');
    if (cropped) {
      expect(j.durationMinutes, 2);
      final comparison = compareJourneyStops(
        j,
        track,
        fromStopId: j.sortedStops.first.id,
        toStopId: j.sortedStops.last.id,
      );
      expect(comparison.elapsed, const Duration(minutes: 2));
      expect(comparison.distanceMeters, track.distanceMeters);
      expect(journeys.journeysOn(DateTime(2026, 12, 17)), isEmpty);
      expect(track.simplifiedSegments().single.last.at, minute(2).toUtc());
      expect(j.endTime, minute(2));
      expect(j.coversDay(DateTime(2026, 12, 17)), isFalse);
      expect(j.sortedStops.last.arrivedAt, isNull);
      expect(
        buildJourneyLog(j, expenses).every((e) => !e.at.isAfter(minute(2))),
        isTrue,
      );
      final ledger = TransactionProvider();
      await ledger.loadLocalParticipants();
      await ledger.loadTransactionsForMonth(2026, 12);
      expect(ledger.tripSpendForJourney('j'), 2);
      expect(ledger.myLedger.map((e) => e.id), unorderedEquals(['e2', 'e6']));
      expect(db.getTransaction('e6')!.journeyId, isNull);
      expect((db.getTransaction('e6')! as Expense).journeyStopId, isNull);
      expect(j.isRemoved('e7'), isTrue);
      ledger.dispose();
    }
  }

  for (final active in [true, false]) {
    test(
      'clean Hive restore of a ${active ? "running" : "finished"} trip',
      () async {
        await seed();
        if (!active) await journeys.completeJourney('j', endedAt: minute(8));
        await verify(active: active);
        final backup = await archive();
        final originalTrack = tracks.trackFor('j')!.toJson();
        final originalLog = buildJourneyLog(
          journeys.getJourneyById('j')!,
          await db.getLiveTransactionsByJourney('j'),
        ).map((e) => (e.title, e.at, e.detail)).toList();
        await close();
        await File('${root.path}/pic').delete();
        await open('clean');
        expect(await db.getAllJourneys(), isEmpty);
        final result = await restore(backup);
        expect(result.journeySummary, contains('5 points'));
        expect(result.journeySummary, contains('3 linked expenses'));
        expect(tracks.isTracking, active);
        await verify(active: active);
        expect(tracks.trackFor('j')!.toJson(), originalTrack);
        expect(
          buildJourneyLog(
            journeys.getJourneyById('j')!,
            await db.getLiveTransactionsByJourney('j'),
          ).map((e) => (e.title, e.at, e.detail)),
          originalLog,
        );
        feed.add(fix(10));
        await tracks.flush();
        expect((await db.getJourneyTrack('j'))!.points.length, active ? 6 : 5);
      },
    );
  }

  test(
    'December 16 correction survives restart, undo and second backup',
    () async {
      await seed();
      await journeys.completeJourney('j', endedAt: minute(24 * 60));
      expect(tracks.isTracking, isFalse);
      final preview = await journeys.previewEnd('j', minute(2));
      expect(preview.actions, hasLength(4));
      expect(preview.retained!.points, hasLength(3));
      expect((await db.getJourneyTrack('j'))!.points, hasLength(5));
      await journeys.completeJourney(
        'j',
        endedAt: minute(2),
        removeLater: true,
      );
      expect(journeys.error, isNull);
      await verify(active: false, cropped: true);
      final ledger = TransactionProvider();
      await ledger.loadTransactionsForMonth(2026, 12);
      expect(await ledger.moveToTrash('e6'), true);
      expect(await ledger.restoreFromTrash('e6'), true);
      expect(db.getTransaction('e6')!.journeyId, isNull);
      ledger.dispose();
      await close();
      await open('original');
      await verify(active: false, cropped: true);
      final backup = await archive();
      await close();
      await open('clean');
      await restore(backup);
      await verify(active: false, cropped: true);
    },
  );

  test('keep actions trims GPS alone and rejects late fixes', () async {
    await seed();
    await journeys.completeJourney('j', endedAt: minute(2));
    feed.add(fix(12));
    await tracks.flush();
    expect((await db.getJourneyTrack('j'))!.points, hasLength(3));
    final retained = (await db.getJourney('j'))!;
    expect(retained.logNotes, hasLength(2));
    final comparison = compareJourneyStops(
      retained,
      tracks.trackFor('j'),
      fromStopId: retained.sortedStops.first.id,
      toStopId: retained.sortedStops.last.id,
    );
    expect(comparison.elapsed, const Duration(minutes: 2));
    expect(await db.getLiveTransactionsByJourney('j'), hasLength(3));
  });

  test(
    'version 1 reports missing paths and files, never reuses stale data',
    () async {
      await seed();
      final old = await archive();
      old['version'] = 1;
      (old['boxes'] as Map).remove('journey_tracks');
      old.remove('photos');
      final result = await restore(old);
      expect(result.journeySummary, contains('journey_tracks'));
      expect(result.journeySummary, contains('1 referenced photo'));
      expect(tracks.trackFor('j'), isNull);
      expect((await db.getJourney('j'))!.coverPhoto, isNull);
      expect(await db.getLiveTransactionsByJourney('j'), hasLength(3));
    },
  );

  test(
    'delete clears cached path and links, leaves personal records',
    () async {
      await seed();
      await journeys.deleteJourney('j');
      expect(journeys.error, isNull);
      expect(tracks.isTracking, isFalse);
      expect(tracks.trackFor('j'), isNull);
      expect((await db.getAllChecklists()).single.journeyId, isNull);
      expect((await db.getAllLocations()).single.journeyId, isNull);
      expect(await db.getTransactionsByJourney('j'), isEmpty);
      expect(db.getTransaction('e6')!.amount, 6);
      final item = (await db.getAllChecklists()).single.items.single;
      expect(File(item.photo!.path).existsSync(), isTrue);
    },
  );

  test(
    'pause survives process recreation and distance excludes the gap',
    () async {
      await seed();
      await tracks.pauseForStop(journeyId: 'j', stopId: 'park', at: minute(8));
      await close();
      await open('original');
      await tracks.sync(activeJourney: journeys.activeJourney, enabled: true);
      expect(tracks.isPaused, true);
      await tracks.resumeFromStop(at: minute(20));
      feed.add(fix(15));
      feed.add(fix(21));
      await tracks.flush();
      expect(tracks.trackFor('j')!.segments().map((s) => s.length), [3, 2, 1]);
      expect(tracks.distanceFor('j'), closeTo(333, 2));
    },
  );

  test(
    'stop invalidates pending permission and queued lifecycle requests',
    () async {
      await seed();
      await tracks.stop();
      final gate = Completer<LocationPermission>();
      final pending = JourneyTrackProvider(
        positionStreamFactory: (_) => feed.stream,
        serviceEnabledCheck: () async => true,
        permissionCheck: () => gate.future,
      );
      await pending.load();
      final a = pending.sync(
        activeJourney: journeys.activeJourney,
        enabled: true,
      );
      await Future<void>.delayed(Duration.zero);
      final b = pending.sync(
        activeJourney: journeys.activeJourney,
        enabled: true,
      );
      await pending.stop();
      gate.complete(LocationPermission.always);
      await Future.wait([a, b]);
      expect(feed.hasListener, false);
      pending.dispose();
    },
  );
  test('invalid archive samples fail before replacement', () async {
    await seed();
    final backup = await archive();
    backup['boxes']['journey_tracks']['j']['points'][0]['latitude'] = 1000;
    await expectLater(restore(backup), throwsFormatException);
    expect((await db.getJourneyTrack('j'))!.points, hasLength(5));
  });

  test('restart rolls back a partially committed end', () async {
    await seed();
    final old = (await db.getJourneyTrack('j'))!;
    await Hive.box<Map>('journey_edits').put('before', {
      'journey_tracks': {'j': old.toJson()},
    });
    await db.saveJourneyTrack(old.endingAt(minute(1)));
    await close();
    await open('original');
    expect(tracks.trackFor('j')!.toJson(), old.toJson());
    expect(Hive.box<Map>('journey_edits').isEmpty, true);
  });

  test('same id replacement reloads people as well as positions', () async {
    await seed();
    final ledger = TransactionProvider();
    addTearDown(ledger.dispose);
    await ledger.loadLocalParticipants();
    await ledger.loadTransactionsForMonth(2026, 12);
    expect(ledger.myLedger, hasLength(2));
    final backup = await archive();
    backup['boxes']['journeys']['j']['localParticipantId'] = 'other';
    feed.add(fix(8));
    await tracks.flush();
    await restore(backup);
    await ledger.loadLocalParticipants();
    await ledger.refreshTransactions();
    expect(ledger.myLedger.single.id, 'e7');
    feed.add(fix(10));
    await tracks.flush();
    expect(tracks.trackFor('j')!.points, hasLength(6));
  });

  test(
    'closed feed is restartable and late callbacks cannot rearm End',
    () async {
      await seed();
      await feed.close();
      expect(tracks.isTracking, false);
      feed = StreamController.broadcast(sync: true);
      await tracks.sync(activeJourney: journeys.activeJourney, enabled: true);
      feed.add(fix(9));
      await journeys.completeJourney('j', endedAt: minute(10));
      expect(feed.hasListener, false);
      expect((await db.getJourneyTrack('j'))!.points, hasLength(6));
      expect(journeys.activeJourney, isNull);
    },
  );
}
