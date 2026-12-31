import 'package:flutter/services.dart';

import 'package:daily_companion/theme/app_palettes.dart';

/// Keeps the Android launcher icon in step with the in-app palette.
///
/// There are sixteen `<activity-alias>` entries in the manifest: a colour and a
/// mono (flat silhouette) icon for each palette. Only one is enabled at a time;
/// the native side flips them with `PackageManager.setComponentEnabledSetting`
/// (see `MainActivity.kt`). This class is the Dart half: one method call, no
/// state of its own beyond the last tuple it successfully asked for.
///
/// The icon is cosmetic. Every failure mode — an older APK with no channel, a
/// platform that refuses the component change, a desktop build — is swallowed,
/// because none of them are a reason to interrupt the app.
class LauncherIconService {
  LauncherIconService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  static const String channelName = 'com.tbrnsb.daily_companion/theme_icon';

  final MethodChannel _channel;

  /// The last tuple the platform acknowledged. An icon change is a rare,
  /// explicit user action; duplicate notifications from [SettingsProvider] must
  /// not send duplicate calls, so an identical tuple is skipped. The WHOLE
  /// tuple is cached, not just the palette: flipping mono must still send.
  ({AppPalette palette, bool followTheme, AppPalette? fixedPalette, bool mono})?
  _synced;

  /// Points the launcher at the icon described by the current preferences.
  ///
  /// The effective palette follows the theme when the icon does, otherwise the
  /// fixed one. A theme with no artwork (Generic) resolves to
  /// [lastAppliedPalette] while following, so the channel is never asked for a
  /// `generic` alias and a fresh install lands on Gruvbox even when the
  /// previous alias was something else. [fixedPalette] is sent as null while
  /// following the theme so the native side's `fixedPalette ?? palette` rule
  /// cannot resurrect a stale fixed choice. Safe to call on every frame; it
  /// only talks to the platform when the tuple actually changed (or when an
  /// earlier attempt failed).
  Future<void> sync({
    required AppPalette palette,
    required bool followTheme,
    AppPalette? fixedPalette,
    required bool mono,
    AppPalette lastAppliedPalette = AppPalette.gruvbox,
  }) async {
    final sentFixed = followTheme ? null : fixedPalette;
    final target = followTheme
        ? (palette.hasLauncherIcon ? palette : lastAppliedPalette)
        : (sentFixed ?? palette);
    // Generic ships no artwork and no Android alias, so nothing here may form
    // a `generic_*` path. A fixed palette is always one of the eight icon
    // families and `lastAppliedPalette` is never Generic; the guard is the
    // last line of defence.
    if (!target.hasLauncherIcon) return;
    final tuple = (
      palette: target,
      followTheme: followTheme,
      fixedPalette: sentFixed,
      mono: mono,
    );
    if (tuple == _synced) return;
    try {
      await _channel.invokeMethod<void>('setLauncherIcon', {
        'palette': target.name,
        'followTheme': followTheme,
        'fixedPalette': sentFixed?.name,
        'mono': mono,
      });
      _synced = tuple;
    } on MissingPluginException {
      // Not Android, or an APK built before this channel existed. The icon
      // simply keeps whatever the manifest declared.
    } on PlatformException {
      // The OS refused the component change. Leave `_synced` unset so a later
      // change (or next launch) tries again.
    }
  }
}
