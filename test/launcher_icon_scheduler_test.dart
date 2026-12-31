import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/launcher_icon_scheduler.dart';
import 'package:daily_companion/services/launcher_icon_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';

/// The launcher icon follows the palette, but flipping the activity-alias
/// while the app is on screen restarts the task. The scheduler is the rule that
/// keeps that flip until the app is backgrounded.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(LauncherIconService.channelName);
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<SettingsProvider> loadedSettings() async {
    final settings = SettingsProvider();
    await settings.load();
    // Start from a family that has artwork, so each test's expected payload is
    // the family itself rather than the Generic fallback.
    await settings.setPalette(AppPalette.solitude);
    return settings;
  }

  test('startup syncs once with the loaded tuple', () async {
    final settings = await loadedSettings();
    final scheduler = LauncherIconScheduler();

    await scheduler.syncNow(LauncherIconService(), settings);

    expect(calls, hasLength(1));
    expect(calls.single.method, 'setLauncherIcon');
    expect(calls.single.arguments, {
      'palette': 'solitude',
      'followTheme': true,
      'fixedPalette': null,
      'mono': false,
    });
  });

  test('startup on Generic sends the Gruvbox pack', () async {
    // No setPalette: a fresh install is Generic, which has no artwork. The
    // startup sync must still land on the manifest's Gruvbox alias.
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    expect(settings.palette, AppPalette.generic);
    expect(settings.iconLastAppliedPalette, AppPalette.gruvbox);

    await LauncherIconScheduler().syncNow(LauncherIconService(), settings);

    expect(calls, hasLength(1));
    expect(calls.single.arguments['palette'], 'gruvbox');
  });

  test('switching Catppuccin to Generic keeps Catppuccin', () async {
    SharedPreferences.setMockInitialValues({});
    final settings = SettingsProvider();
    await settings.load();
    await settings.setPalette(AppPalette.catppuccin);

    final service = LauncherIconService();
    final scheduler = LauncherIconScheduler();
    settings.addListener(scheduler.markDirty);
    addTearDown(() => settings.removeListener(scheduler.markDirty));

    await scheduler.syncNow(service, settings);
    expect(calls, hasLength(1));
    expect(calls.single.arguments['palette'], 'catppuccin');

    await settings.setPalette(AppPalette.generic);
    await scheduler.syncOnPause(service, settings);

    expect(calls, hasLength(1), reason: 'the Catppuccin alias is unchanged');
    expect(calls.last.arguments['palette'], 'catppuccin');
  });

  test('a palette change alone does not touch the channel', () async {
    final settings = await loadedSettings();
    final service = LauncherIconService();
    final scheduler = LauncherIconScheduler();
    settings.addListener(scheduler.markDirty);
    addTearDown(() => settings.removeListener(scheduler.markDirty));

    await scheduler.syncNow(service, settings);
    expect(calls, hasLength(1));

    await settings.setPalette(AppPalette.gruvbox);

    expect(calls, hasLength(1), reason: 'the activity must not restart');
    expect(scheduler.hasPendingSync, isTrue);
  });

  test('pause sends the latest tuple exactly once', () async {
    final settings = await loadedSettings();
    final service = LauncherIconService();
    final scheduler = LauncherIconScheduler();
    settings.addListener(scheduler.markDirty);
    addTearDown(() => settings.removeListener(scheduler.markDirty));

    await scheduler.syncNow(service, settings);
    await settings.setPalette(AppPalette.gruvbox);
    // Two changes before the app leaves: only the final palette is sent.
    await settings.setPalette(AppPalette.catppuccin);

    await scheduler.syncOnPause(service, settings);

    expect(calls, hasLength(2));
    expect(calls.last.arguments['palette'], 'catppuccin');
    expect(scheduler.hasPendingSync, isFalse);
  });

  test('repeated pauses with no change do not duplicate the call', () async {
    final settings = await loadedSettings();
    final service = LauncherIconService();
    final scheduler = LauncherIconScheduler();
    settings.addListener(scheduler.markDirty);
    addTearDown(() => settings.removeListener(scheduler.markDirty));

    await scheduler.syncNow(service, settings);
    await settings.setPalette(AppPalette.catppuccin);
    await scheduler.syncOnPause(service, settings);
    expect(calls, hasLength(2));

    await scheduler.syncOnPause(service, settings);
    await scheduler.syncOnPause(service, settings);

    expect(calls, hasLength(2));
  });
}
