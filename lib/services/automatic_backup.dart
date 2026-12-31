import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';

import 'app_backup_service.dart';
import 'storage_service.dart';

/// The Android folder grant and schedule live outside exported preferences.
/// A restore on another device must never opt someone into exporting data.
class AutomaticBackup {
  static const channel = MethodChannel('com.tbrnsb.daily_companion/backup');
  static bool _ready = false;
  static bool _replacing = false;

  static Future<void> beforeOpeningStorage() async {
    if (!Platform.isAndroid) return;
    try {
      // A job that already owns Hive closes it before releasing this gate.
      await channel.invokeMethod<void>('awaitStorage');
    } on MissingPluginException {
      // A Flutter-only test host has no Android JobService.
    }
  }

  static Future<void> listen() async {
    if (!Platform.isAndroid || _ready) return;
    channel.setMethodCallHandler((call) async {
      if (call.method != 'snapshot') throw MissingPluginException();
      if (_replacing) throw StateError('Storage is being replaced');
      return AppBackupService.stageAutomatic();
    });
    _ready = true;
    await catchUp();
  }

  static Future<void> catchUp() async {
    if (!_ready || _replacing) return;
    try {
      await channel.invokeMethod<void>('check');
    } on PlatformException {
      // The settings panel also reads the durable job status.
    } on MissingPluginException {
      // No Android storage provider.
    }
  }

  /// Stop scheduled replacement before a restore or wipe. The existing file
  /// remains recoverable even if the user opens a completely empty database.
  static Future<T> replacing<T>(Future<T> Function() change) async {
    if (!Platform.isAndroid) return change();
    _replacing = true;
    try {
      await channel.invokeMethod<void>('disable');
      return await change();
    } finally {
      _replacing = false;
    }
  }

  static Future<Map<String, dynamic>> request(
    String method, [
    String? frequency,
  ]) async {
    return await channel.invokeMapMethod<String, dynamic>(method, frequency) ??
        {};
  }

  /// Entry from the Android job only when there is no attached UI engine.
  static Future<void> runHeadless() async {
    String? path;
    try {
      await StorageService().initialize();
      path = await AppBackupService.stageAutomatic();
    } catch (_) {
      // Leave the last good copy in place and surface failure in Settings.
    } finally {
      try {
        await Hive.close();
      } catch (_) {
        path = null;
      }
      await channel.invokeMethod<void>('snapshotReady', path);
    }
  }
}
