import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:daily_companion/models/location.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/services/app_backup_service.dart';
import 'package:daily_companion/services/place_timeline.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/tutorial/practice_mode.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'visual_smoke_test.dart' show initTestStorage;

class _Places extends LocationProvider {
  final items = [
    Location(
      id: 'home',
      name: 'Home',
      latitude: 27.72,
      longitude: 85.30,
      description: '',
    ),
    Location(
      id: 'work',
      name: 'Work',
      latitude: 27.74,
      longitude: 85.30,
      description: '',
    ),
  ];
  @override
  List<Location> get locations => items;
  void remove(String id) {
    items.removeWhere((item) => item.id == id);
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/geolocator');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late _Places places;
  late PlaceTimeline timeline;
  late SharedPreferences prefs;
  final calls = <String>[];
  var permission = 2;
  var latitude = 27.72;
  var accuracy = 5.0;
  var now = DateTime(2026, 12, 26, 10);
  var observed = now;
  Completer<void>? hold;
  Future<void> step({double? at, int minutes = 1, int age = 0}) async {
    if (at != null) latitude = at;
    now = now.add(Duration(minutes: minutes));
    observed = now.subtract(Duration(minutes: age));
    await withClock(Clock.fixed(now), timeline.refresh);
  }

  setUpAll(initTestStorage);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    places = _Places();
    timeline = PlaceTimeline(places);
    calls.clear();
    permission = 2;
    latitude = 27.72;
    accuracy = 5;
    hold = null;
    now = DateTime(2026, 12, 26, 10);
    observed = now;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'isLocationServiceEnabled':
          return true;
        case 'checkPermission':
          return permission;
        case 'getCurrentPosition':
          await hold?.future;
          return {
            'latitude': latitude,
            'longitude': 85.30,
            'timestamp': observed.millisecondsSinceEpoch,
            'accuracy': accuracy,
          };
        default:
          throw MissingPluginException(call.method);
      }
    });
    await timeline.initialize();
    timeline.didChangeAppLifecycleState(AppLifecycleState.resumed);
  });
  tearDown(() {
    timeline.dispose();
    places.dispose();
    PracticeMode.active = false;
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<void> start() =>
      withClock(Clock.fixed(now), () => timeline.setEnabled(true));

  test('default, denied permission and practice cannot record', () async {
    expect(timeline.enabled, isFalse);
    await step();
    expect(calls, isEmpty);
    permission = 0;
    await start();
    expect(timeline.available, isFalse);
    expect(calls, ['checkPermission']);
    permission = 2;
    PracticeMode.active = true;
    await step();
    expect(calls, ['checkPermission']);
    expect(timeline.visits, isEmpty);
  });

  test('one visit per stay, no raw positions, and opt-out stops GPS', () async {
    final arrival = now;
    await start();
    expect(timeline.available, isTrue);
    await step();
    final left = now;
    await step(at: 27.73);
    expect(timeline.visits.single.arrivedAt, arrival);
    expect(timeline.visits.single.departedAt, left);
    await step(at: 27.74);
    expect(timeline.visits.map((visit) => visit.placeId), ['work', 'home']);
    expect(timeline.visits.first.departedAt, isNull);
    final stored = prefs.getStringList(PlaceTimeline.historyKey)!;
    expect(stored.join(), isNot(contains('27.74')));
    expect(stored.join(), isNot(contains('Work')));
    await timeline.setEnabled(false);
    final count = calls.length;
    await step();
    expect(calls.length, count);
    expect(timeline.visits.first.departedAt, isNotNull);
    places.remove('work');
    expect(timeline.visits.single.placeId, 'home');
    await timeline.clear();
    expect(timeline.visits, isEmpty);
    expect(prefs.containsKey(PlaceTimeline.historyKey), isFalse);
  });

  test(
    'pausing, stale and approximate fixes never invent a long visit',
    () async {
      await start();
      final firstSeen = now;
      await step(minutes: 6, age: 4);
      expect(timeline.visits.single.departedAt, firstSeen);
      accuracy = 1000;
      await step(at: 27.74);
      expect(timeline.visits.single.placeId, 'home');
      timeline.didChangeAppLifecycleState(AppLifecycleState.paused);
      final count = calls.length;
      await step(minutes: 60);
      expect(calls.length, count);
      expect(timeline.visits.single.lastSeenAt, firstSeen);
    },
  );

  test('clear while waiting for GPS discards that fix', () async {
    await start();
    hold = Completer<void>();
    final pending = step(at: 27.74);
    await Future<void>.delayed(Duration.zero);
    await timeline.clear();
    hold!.complete();
    await pending;
    expect(timeline.visits, isEmpty);
    expect(prefs.containsKey(PlaceTimeline.historyKey), isFalse);
  });

  test('keeps only the newest 200 visits', () async {
    await start();
    for (int i = 0; i < 203; i++) {
      await step(at: i.isEven ? 27.74 : 27.72);
    }
    expect(timeline.visits.length, PlaceTimeline.maxVisits);
    expect(timeline.visits.first.placeId, 'work');
    expect(
      prefs.getStringList(PlaceTimeline.historyKey),
      hasLength(PlaceTimeline.maxVisits),
    );
  });

  test(
    'backup excludes history and cannot opt another phone into the timeline',
    () async {
      await StorageService().clear();
      await start();
      final backup = await AppBackupService.create();
      final preferences = backup['preferences'] as Map;
      expect(preferences.containsKey(PlaceTimeline.enabledKey), isFalse);
      expect(preferences.containsKey(PlaceTimeline.historyKey), isFalse);
      preferences[PlaceTimeline.enabledKey] = true;
      preferences[PlaceTimeline.historyKey] = ['["home",10,20]'];
      final directory = Directory.systemTemp.createTempSync('private_visits');
      addTearDown(() => directory.deleteSync(recursive: true));
      await timeline.suspendForDataReplacement();
      await AppBackupService.restore(
        backup,
        supportDirectory: () async => directory,
      );
      await timeline.reloadAfterDataChange();
      expect(timeline.enabled, isFalse);
      expect(timeline.visits, isEmpty);
      expect(prefs.containsKey(PlaceTimeline.historyKey), isFalse);
      expect(prefs.containsKey(PlaceTimeline.enabledKey), isFalse);
    },
  );
}
