import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/services/launcher_icon_service.dart';

/// Decides WHEN the launcher icon is allowed to change.
///
/// Flipping the Android activity-alias while the app is in front restarts the
/// task: a palette change would throw the user back to the launcher. So the one
/// startup sync runs immediately, and every later settings change only records
/// that a sync is pending. The pending sync is applied when the app is paused
/// or detached, which updates the launcher icon while the app is in the
/// background — the user sees the new icon the next time they leave the app.
///
/// The split is deliberate and worth keeping: [LauncherIconService] owns the
/// payload and its tuple cache, this class owns the timing.
class LauncherIconScheduler {
  /// True when settings changed after the last sync and the launcher has not
  /// caught up yet.
  bool get hasPendingSync => _pending;

  bool _pending = false;

  /// Record that a preference the icon depends on changed.
  ///
  /// Called for every settings notification: a change that does not affect the
  /// icon is harmless, because the service's tuple cache skips an identical
  /// payload.
  void markDirty() {
    _pending = true;
  }

  /// Point the launcher at the current preferences now.
  ///
  /// Used once at startup (the palette loaded before the first frame), where
  /// there is no running task to reload.
  Future<void> syncNow(LauncherIconService service, SettingsProvider settings) {
    _pending = false;
    return _send(service, settings);
  }

  /// Apply a pending sync because the app is leaving the foreground.
  ///
  /// A pause with nothing pending is a no-op, so repeated lifecycle events do
  /// not produce repeated channel calls.
  Future<void> syncOnPause(
    LauncherIconService service,
    SettingsProvider settings,
  ) {
    if (!_pending) return Future<void>.value();
    _pending = false;
    return _send(service, settings);
  }

  Future<void> _send(LauncherIconService service, SettingsProvider settings) {
    return service.sync(
      palette: settings.palette,
      followTheme: settings.iconFollowsTheme,
      fixedPalette: settings.iconFixedPalette,
      mono: settings.iconMono,
      lastAppliedPalette: settings.iconLastAppliedPalette,
    );
  }
}
