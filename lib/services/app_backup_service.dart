import 'place_timeline.dart';
import '../models/island.dart';
import '../models/place_card.dart';

import 'package:flutter/foundation.dart' show compute;

import 'dart:convert';

import '../utils/civil_calendar.dart';

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/commute_provider.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/services/storage_service.dart';

/// A full-device backup: every Hive box, every preference, and every local
/// photo, in one JSON file.
///
/// The existing CSV export is a MONTH of transactions in a spreadsheet format.
/// That is the right shape for a bank reconciliation and the wrong shape for
/// moving a phone: it has no journeys, checklists, places, savings goals,
/// custom categories or settings. This is the other thing — a restore, not an
/// import — and it is deliberately a different action in the data menu.
class AppBackupService {
  AppBackupService._();

  static const int version = 2;
  static const _rollbackName = 'restore-rollback.json';
  static bool _restoring = false;

  /// Builds the backup payload. Does no platform I/O beyond reading files, so
  /// the shape can be tested without a picker or a share sheet.
  static Future<Map<String, dynamic>> _snapshot() async {
    final storage = StorageService();
    final payload = await storage.exportBackup();

    // The schema version belongs to the composed backup, not to the raw box
    // export it starts from. Version 1 files stay importable: [restore] only
    // refuses a version NEWER than this one.
    payload['version'] = version;

    final prefs = await SharedPreferences.getInstance();
    final preferences = _preferencesOf(prefs);
    _removeDeviceLocationState(preferences);
    payload['preferences'] = preferences;

    return payload;
  }

  static Future<Map<String, dynamic>> create() async {
    final payload = await _snapshot();
    final photos = <String, String>{};
    for (final path in _photoPaths(payload)) {
      final file = File(path);
      if (!await file.exists()) continue;
      photos[path] = base64Encode(await file.readAsBytes());
    }
    payload['photos'] = photos;
    return payload;
  }

  /// Validate the same schema used by Restore before letting Android publish
  /// a replacement. Keep large JSON strings off the UI isolate and platform
  /// channel. A failed or interrupted restore must never become a new backup.
  static Future<String> stageAutomatic({
    Future<Directory> Function()? supportDirectory,
    Future<Directory> Function()? temporaryDirectory,
  }) async {
    final support =
        await (supportDirectory ?? getApplicationSupportDirectory)();
    if (_restoring ||
        await File(p.join(support.path, _rollbackName)).exists()) {
      throw StateError('Restore pending');
    }
    final dir = await (temporaryDirectory ?? getTemporaryDirectory)();
    final payload = await _snapshot();
    if (_restoring) throw StateError('Restore in progress');
    return compute(_stage, (
      dir.path,
      payload,
    ), debugLabel: 'Check and save backup');
  }

  static Future<String> _stage((String, Map<String, dynamic>) input) async {
    final (folder, payload) = input;
    _validate(payload);
    final file = File(p.join(folder, 'companion-auto-stage.json'));
    // A phone may have hundreds of photos. Stream one file at a time instead
    // of keeping all of the original bytes and their base64 copies in memory.
    try {
      final output = file.openWrite();
      try {
        output.write('{');
        for (final entry in payload.entries) {
          output.write('${jsonEncode(entry.key)}:');
          await output.addStream(
            Stream<Object?>.value(entry.value).transform(JsonUtf8Encoder()),
          );
          output.write(',');
        }
        output.write('"photos":{');
        var first = true;
        for (final path in _photoPaths(payload)) {
          final photo = File(path);
          if (!await photo.exists()) continue;
          if (await photo.length() == 0) {
            throw const FormatException('Empty photo');
          }
          if (!first) output.write(',');
          first = false;
          output.write('${jsonEncode(path)}:"');
          await output.addStream(
            photo.openRead().transform(base64.encoder).transform(utf8.encoder),
          );
          output.write('"');
        }
        output.write('}}');
        await output.flush();
      } finally {
        await output.close();
      }
      return file.path;
    } catch (_) {
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  /// Writes [create]'s payload to a temporary file and opens the share sheet.
  static Future<AppBackupShareResult> share() async {
    final payload = await create();
    final dir = await Directory.systemTemp.createTemp('daily_companion_backup');
    final name =
        'tbrn-carry-backup-'
        '${DateFormat('yyyyMMdd-HHmm').format(DateTime.now())}.json';
    final file = File(p.join(dir.path, name));
    await file.writeAsString(
      await compute(jsonEncode, payload, debugLabel: "Encode backup"),
    );

    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], subject: 'TBRN Carry backup'),
    );
    return AppBackupShareResult(
      fileName: name,
      photos: (payload['photos'] as Map).length,
    );
  }

  /// Replaces every record, setting and backed-up photo from [payload].
  ///
  /// The caller must reload its providers afterwards; this service restores
  /// storage and returns, and the screen owns the "show the restored data"
  /// step. A restore that silently leaves the old numbers on screen is worse
  /// than one that refuses.
  static Future<AppBackupRestoreResult> restore(
    Map<String, dynamic> payload, {
    Future<Directory> Function()? supportDirectory,
  }) async {
    final backup = _validate(payload);
    if (_restoring) throw StateError('A restore is already in progress.');
    _restoring = true;
    Directory? stagedPhotos;
    var committed = false;
    var canDiscardStagedPhotos = true;
    try {
      final support =
          await (supportDirectory ?? getApplicationSupportDirectory)();
      final journal = File(p.join(support.path, _rollbackName));
      final storage = StorageService();
      final prefs = await SharedPreferences.getInstance();
      await _recover(journal, storage, prefs);

      final replacements = <String, String>{};
      if (backup.photos.isNotEmpty) {
        final photoRoot = Directory(
          p.join(support.path, PhotoStore.restoredDirectoryName),
        );
        await photoRoot.create(recursive: true);
        stagedPhotos = await photoRoot.createTemp('restore-');
        for (final photo in backup.photos.entries) {
          final target = File(p.join(stagedPhotos.path, const Uuid().v4()));
          await target.writeAsBytes(base64Decode(photo.value), flush: true);
          replacements[photo.key] = target.path;
        }
      }

      final rewritten = _replacePhotoReferences(payload, replacements);
      final before = await storage.exportBackup();
      final recovery = {
        'storage': before,
        'preferences': _preferencesOf(prefs),
        'stagedPhotos': stagedPhotos?.path,
      };
      await support.create(recursive: true);
      final pending = File('${journal.path}.new');
      await pending.writeAsString(
        await compute(jsonEncode, recovery, debugLabel: "Restore checkpoint"),
        flush: true,
      );
      await pending.rename(journal.path);
      canDiscardStagedPhotos = false;

      try {
        await storage.importBackup(rewritten);
        final restoredPreferences = Map<String, Object>.of(backup.preferences);
        _removeDeviceLocationState(restoredPreferences);
        await _writePreferences(prefs, restoredPreferences);
        final counts = await storage.getStorageCounts();
        await journal.delete();
        committed = true;
        return AppBackupRestoreResult(
          counts: counts,
          photos: replacements.length,
          journeySummary: backup.summary,
        );
      } catch (_) {
        // Keep the journal if the device cannot roll back right now. Startup
        // will retry before loading any provider from the replacement boxes.
        await _recover(journal, storage, prefs);
        canDiscardStagedPhotos = true;
        rethrow;
      }
    } finally {
      _restoring = false;
      if (!committed && canDiscardStagedPhotos && stagedPhotos != null) {
        await _discardStagedPhotos(stagedPhotos);
      }
    }
  }

  /// Completes an interrupted rollback before the live providers read data.
  static Future<void> recoverInterruptedRestore({
    Future<Directory> Function()? supportDirectory,
  }) async {
    final support =
        await (supportDirectory ?? getApplicationSupportDirectory)();
    final journal = File(p.join(support.path, _rollbackName));
    if (!await journal.exists()) return;
    await _recover(
      journal,
      StorageService(),
      await SharedPreferences.getInstance(),
    );
  }

  static Future<void> _recover(
    File journal,
    StorageService storage,
    SharedPreferences prefs,
  ) async {
    if (!await journal.exists()) return;
    final saved =
        jsonDecode(await journal.readAsString()) as Map<String, dynamic>;
    final previous = saved['storage'] as Map<String, dynamic>;
    final preferences = _readPreferences(saved['preferences']);
    await storage.importBackup(previous, validateRecords: false);
    await _writePreferences(prefs, preferences);
    final staged = saved['stagedPhotos'];
    final photoRoot = p.join(
      journal.parent.path,
      PhotoStore.restoredDirectoryName,
    );
    if (staged is String &&
        p.equals(p.dirname(staged), photoRoot) &&
        p.basename(staged).startsWith('restore-')) {
      await _discardStagedPhotos(Directory(staged));
    }
    await journal.delete();
  }

  static Future<void> _discardStagedPhotos(Directory dir) async {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // A staged image is unreachable from the restored records.
    }
  }

  /// Picks a `.json` backup, confirms the replacement, restores it and reloads.
  ///
  /// Returns the restored transaction count, or null when the user cancelled.
  static Future<int?> pickAndRestore(
    BuildContext context, {
    required Future<AppBackupRestoreResult> Function(Map<String, dynamic>)
    apply,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    FilePickerResult? picked;
    try {
      picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: true,
      );
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not open the file picker: $error')),
      );
      return null;
    }
    if (picked == null || picked.files.isEmpty) return null;

    final file = picked.files.first;
    final bytes = file.bytes;
    if (bytes == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not read that file.')),
      );
      return null;
    }

    late final Map<String, dynamic> payload;
    late final _CheckedBackup backup;
    try {
      final decoded = bytes.length < 262144
          ? _decodeBackup(bytes)
          : await compute(_decodeBackup, bytes, debugLabel: "Decode backup");
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Expected a backup object.');
      }
      payload = decoded;
      backup = _validate(payload);
    } on FormatException catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not read the backup. ${error.message}')),
      );
      return null;
    }

    if (!context.mounted) return null;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('Restore this backup?'),
        content: Text(
          '${file.name}\n\n'
          '${backup.summary}\n\n'
          'Restore replaces your current records and settings.'
          "${Platform.isAndroid ? ' Automatic backup stops to protect your last copy.' : ''}",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            child: const Text('Restore everything'),
          ),
        ],
      ),
    );
    if (confirmed != true) return null;

    try {
      final result = await apply(payload);
      if (context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            scrollable: true,
            title: const Text('Backup restored'),
            content: Text(result.journeySummary),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      }
      return result.counts.transactions;
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not restore that backup: $error')),
      );
      return null;
    }
  }

  static Set<String> _photoPaths(Map<String, dynamic> payload) {
    final paths = <String>{};
    _mapPhotoReferences(payload, (photo) {
      for (final field in const ['path', 'originalPath']) {
        if (photo[field] case final String path when path.trim().isNotEmpty) {
          paths.add(path);
        }
      }
      return photo;
    });
    return paths;
  }

  static _CheckedBackup _validate(Map<String, dynamic> payload) {
    final versionValue = payload['version'];
    if (versionValue is int && versionValue > version) {
      throw FormatException(
        'This backup was written by a newer version of the app ($versionValue).',
      );
    }
    if (versionValue is! int || versionValue < 1) {
      throw const FormatException('Missing or invalid backup version.');
    }
    final counts = StorageService.validateBackup(payload);
    final preferences = _readPreferences(payload['preferences']);
    final photos = <String, String>{};
    final rawPhotos = payload['photos'];
    if (rawPhotos != null && rawPhotos is! Map) {
      throw const FormatException('Invalid photo table.');
    }
    if (rawPhotos is Map) {
      for (final entry in rawPhotos.entries) {
        final path = entry.key;
        final bytes = entry.value;
        if (path is! String ||
            path.isEmpty ||
            bytes is! String ||
            bytes.isEmpty) {
          throw const FormatException('Invalid photo in this backup.');
        }
        photos[path] = base64.normalize(bytes);
      }
    }
    final references = _photoPaths(payload);
    photos.removeWhere((path, _) => !references.contains(path));
    final boxes = payload['boxes'] as Map;
    final journeys = boxes[StorageService.journeysBox] as Map? ?? {};
    final tracks = boxes[StorageService.journeyTracksBox] as Map? ?? {};
    final expenses = boxes[StorageService.transactionsBox] as Map? ?? {};
    var points = 0;
    var routes = 0;
    var gaps = 0;
    var notes = 0;
    var stops = 0;
    var active = 0;
    var missingLinks = 0;
    var links = 0;
    for (final row in journeys.values) {
      final trip = Journey.fromJson(Map<String, dynamic>.from(row as Map));
      if (trip.isDraft) continue;
      if (trip.isRunning) active++;
      notes += trip.logNotes.length;
      stops += trip.stops.length;
    }
    for (final entry in tracks.entries) {
      if (!journeys.containsKey(entry.key)) {
        missingLinks++;
        continue;
      }
      final track = JourneyTrack.fromJson(entry.key as String, entry.value)!;
      if (track.points.isNotEmpty) routes++;
      points += track.points.length;
      gaps += track.gaps.length;
    }
    for (final row in expenses.values) {
      final id = (row as Map)['journeyId'];
      if (id == null) continue;
      if (journeys.containsKey(id)) {
        links++;
      } else {
        missingLinks++;
      }
    }
    final missingPhotos = references.difference(photos.keys.toSet()).length;
    final missingTables = counts.keys.where((name) => !boxes.containsKey(name));
    String count(int n, String noun, [String? plural]) =>
        '$n ${n == 1 ? noun : plural ?? '${noun}s'}';
    final contents = [
      for (final (box, noun, plural) in [
        (StorageService.transactionsBox, 'transaction', null),
        (StorageService.journeysBox, 'trip', null),
        (StorageService.checklistsBox, 'pack', null),
        (StorageService.checklistItemsBox, 'packing item', null),
        (StorageService.locationsBox, 'place', null),
        (StorageService.locationLogsBox, 'place visit', null),
        (
          StorageService.expenseCategoriesBox,
          'custom category',
          'custom categories',
        ),
        (StorageService.plansBox, 'planning record', null),
        (StorageService.savingsGoalsBox, 'savings goal', null),
        (StorageService.schedulesBox, 'schedule', null),
      ])
        if ((counts[box] ?? 0) > 0) count(counts[box]!, noun, plural),
      if (photos.isNotEmpty) count(photos.length, 'photo'),
    ];
    final details = [
      if (active > 0) count(active, 'active trip'),
      if (routes > 0) count(routes, 'recorded path'),
      if (points > 0) count(points, 'point'),
      if (gaps > 0) count(gaps, 'gap'),
      if (stops > 0) count(stops, 'stop'),
      if (notes > 0) count(notes, 'log note'),
      if (links > 0) count(links, 'linked expense'),
    ];
    final summary = [
      contents.isEmpty ? 'No records in this backup.' : contents.join(' · '),
      if (details.isNotEmpty) details.join(' · '),
      if (missingTables.isNotEmpty)
        'Missing tables in archive — ${missingTables.join(", ")}.',
      if (journeys.isNotEmpty && points == 0) 'No GPS points in this archive.',
      if (missingPhotos > 0)
        '${count(missingPhotos, "referenced photo file")} missing.',
      if (missingLinks > 0) '${count(missingLinks, "link")} to missing trips.',
    ].join('\n');
    return (
      counts: counts,
      preferences: preferences,
      photos: photos,
      summary: summary,
    );
  }

  static void _removeDeviceLocationState(Map<String, Object> preferences) {
    // A pending prompt may hold a precise fix even with path recording off.
    // Keep it for local recovery only, never for a cross-device restore.
    preferences.remove('active_journey_stop_suggestions');
    preferences.remove(PlaceTimeline.historyKey);
    preferences.remove(PlaceTimeline.enabledKey);
    final key = CommuteProvider.preferenceKey;
    final setting = preferences[key];
    if (setting is String) {
      preferences[key] = CommuteProvider.backupPreference(setting);
    } else {
      preferences.remove(key);
    }
  }

  static Map<String, Object> _preferencesOf(SharedPreferences prefs) => {
    for (final key in prefs.getKeys().where(
      (k) => k != "planning_alarm_keys" && k != 'planning_arrivals',
    ))
      if (prefs.get(key) case final Object value) key: value,
  };

  static Map<String, Object> _readPreferences(Object? value) {
    if (value == null) return {};
    if (value is! Map) {
      throw const FormatException('Invalid preferences table.');
    }
    final result = <String, Object>{};
    for (final entry in value.entries) {
      final key = entry.key;
      final setting = entry.value;
      if (key is! String || key.isEmpty) {
        throw const FormatException('Invalid preference name.');
      }
      if (setting is bool ||
          setting is int ||
          setting is String ||
          (setting is double && setting.isFinite)) {
        result[key] = setting as Object;
      } else if (setting is List && setting.every((item) => item is String)) {
        result[key] = setting.cast<String>();
      } else {
        throw const FormatException('Invalid preference value.');
      }
    }
    // Reject corrupt studio data before restore clears any live boxes.
    try {
      if (result.containsKey(PlaceCardDesign.storageKey)) {
        PlaceCardDesign.readLibrary(
          result[PlaceCardDesign.storageKey] as List<String>,
        );
      }
      if (result.containsKey('custom_islands')) {
        for (final entry in result['custom_islands'] as List<String>) {
          IslandSchedule.decode(entry);
        }
      }
      for (final raw in <String>[
        if (result.containsKey('user_theme')) result['user_theme'] as String,
        if (result.containsKey('theme_library'))
          ...result['theme_library'] as List<String>,
      ]) {
        if (!DesignFile.parse(raw).theme) throw const FormatException();
      }
    } catch (_) {
      throw const FormatException('Invalid island, theme or place card data.');
    }
    result.remove('planning_alarm_keys');
    result.remove('planning_arrivals');
    if (result.containsKey('planning_shown_thresholds') &&
        result['planning_shown_thresholds'] is! List<String>) {
      throw const FormatException('Invalid plan warning history');
    }
    if (result.containsKey('planning_dismissed') &&
        result['planning_dismissed'] is! List<String>) {
      throw const FormatException('Invalid reminder history.');
    }
    if (result.containsKey('budget_calendar')) {
      try {
        BudgetCalendar.decode(result['budget_calendar'] as List<String>);
      } catch (_) {
        throw const FormatException('Invalid budget calendar.');
      }
    }
    if (result.containsKey('display_calendar') &&
        !['ad', 'bs'].contains(result['display_calendar'])) {
      throw const FormatException('Invalid display calendar.');
    }
    return result;
  }

  static Map<String, dynamic> _mapPhotoReferences(
    Map<String, dynamic> payload,
    Map? Function(Map photo) transform,
  ) {
    void mapField(Map record, String field) {
      if (record[field] case final Map photo) record[field] = transform(photo);
    }

    final boxes = Map<String, dynamic>.from(payload['boxes'] as Map);
    for (final (box, field) in const [
      (StorageService.journeysBox, 'coverPhoto'),
      (StorageService.checklistItemsBox, 'photo'),
    ]) {
      final records = boxes[box] as Map?;
      if (records == null) continue;
      boxes[box] = records.map((key, raw) {
        final record = Map<String, dynamic>.from(raw as Map);
        mapField(record, field);
        if (record['stops'] case final List stops
            when box == StorageService.journeysBox) {
          record['stops'] = stops.map((stop) {
            if (stop is! Map) return stop;
            final copy = Map<String, dynamic>.from(stop);
            mapField(copy, 'photo');
            return copy;
          }).toList();
        }
        return MapEntry(key, record);
      });
    }
    return {...payload, 'boxes': boxes};
  }

  static Map<String, dynamic> _replacePhotoReferences(
    Map<String, dynamic> payload,
    Map<String, String> replacements,
  ) {
    return _mapPhotoReferences(payload, (photo) {
      final display = replacements[photo['path']];
      final original = replacements[photo['originalPath']];
      if (display == null && original == null) return null;
      return {
        ...photo,
        'path': display ?? original,
        'originalPath': original,
        if (display == null) 'crop': null,
      };
    });
  }

  static Future<void> _writePreferences(
    SharedPreferences prefs,
    Map<String, Object> preferences,
  ) async {
    // Alarm ids belong to this phone. Retain them until the host can cancel
    // old notifications after a restore, including a restart mid-restore.
    final armed = prefs.getStringList('planning_alarm_keys');
    if (!await prefs.clear()) {
      throw StateError('Could not replace preferences.');
    }
    if (armed != null) await prefs.setStringList('planning_alarm_keys', armed);
    for (final MapEntry(:key, :value) in preferences.entries) {
      final saved = await switch (value) {
        final bool setting => prefs.setBool(key, setting),
        final int setting => prefs.setInt(key, setting),
        final double setting => prefs.setDouble(key, setting),
        final String setting => prefs.setString(key, setting),
        final List<String> setting => prefs.setStringList(key, setting),
        _ => throw StateError('Unsupported preference.'),
      };
      if (!saved) throw StateError('Could not write preferences.');
    }
  }
}

typedef _CheckedBackup = ({
  Map<String, int> counts,
  Map<String, Object> preferences,
  Map<String, String> photos,
  String summary,
});

class AppBackupShareResult {
  const AppBackupShareResult({required this.fileName, required this.photos});

  final String fileName;
  final int photos;
}

class AppBackupRestoreResult {
  const AppBackupRestoreResult({
    required this.counts,
    required this.photos,
    required this.journeySummary,
  });

  final String journeySummary;

  final StorageCounts counts;
  final int photos;
}

Object? _decodeBackup(List<int> bytes) => jsonDecode(utf8.decode(bytes));
