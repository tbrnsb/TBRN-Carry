import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The app's one tactile vocabulary.
///
/// There is no BuildContext here on purpose: haptics are a platform gesture,
/// not a widget fact. Every control names what the tap MEANS rather than which
/// vibration to play, so the weight cannot drift between two buttons that do
/// the same job, and the user's global preference is enforced in one place.
///
/// The methods are fire-and-forget: the platform returns a Future, but no
/// call site ever waits for a buzz before acting.
abstract final class AppHaptics {
  static bool _enabled = true;
  static const defaultIntensity = 75;
  static int intensity = defaultIntensity;

  // Some Android skins accept a View click without producing a perceptible
  // tap. Start with touch-classified motor pulses so the slider controls the
  // actual waveform. An explicit choice of Android's clicks still wins.
  static bool get defaultDirect =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool direct = false;

  static Map<String, Object> _request(String kind) => {
    'kind': kind,
    'intensity': intensity,
    if (direct) 'direct': true,
  };

  static Future<String> preview([String kind = 'tap']) async {
    if (!_enabled) return 'Turn on haptics to test.';
    if (intensity == 0) return 'Raise haptic intensity.';
    try {
      return await _channel.invokeMethod<String>('preview', _request(kind)) ??
          'Vibration unavailable.';
    } on MissingPluginException {
      return 'Test vibration on an Android phone.';
    } on PlatformException {
      return 'Android couldn’t start vibration.';
    }
  }

  /// Whether haptics are currently allowed. Applied by [SettingsProvider].
  static bool get enabled => _enabled;

  /// Turns haptics on or off. SettingsProvider is the only caller: the value
  /// is persisted there and pushed here on load and on change.
  static void setEnabled(bool value) => _enabled = value;

  /// Control activation: buttons, rows, cards, the FAB, play/pause.
  static void tap() => _fire('tap', HapticFeedback.lightImpact);

  /// A discrete choice: tabs, chips, segmented controls, calendar days, pagers.
  static void select() => _fire('select', HapticFeedback.selectionClick);

  /// A switch toggling.
  static void toggle() => _fire('select', HapticFeedback.selectionClick);

  /// A committed save: expense, trip start, check-in, milestone.
  static void success() => _fire('success', HapticFeedback.successNotification);

  /// A blocked submit — the form refused the action.
  static void warning() => _fire('warning', HapticFeedback.warningNotification);

  /// A write or IO failure.
  static void error() => _fire('error', HapticFeedback.errorNotification);

  /// A delete threshold or trash action.
  static void destructive() => _fire('delete', HapticFeedback.heavyImpact);

  // Enable the additional channel only on hosts which install it.
  static bool androidBridge = false;
  static const _channel = MethodChannel('companion/touch');

  static Future<String> openSystemSettings() async {
    try {
      if (await _channel.invokeMethod<bool>('systemSettings') == true) {
        return 'Check vibration and touch feedback.';
      }
    } on MissingPluginException {
      return 'Check your phone’s vibration settings.';
    } on PlatformException {
      return 'Open Sound and vibration in Android settings.';
    }
    return 'Open Sound and vibration in Android settings.';
  }

  static Future<String> hardwareStatus() async {
    try {
      return await _channel.invokeMethod<String>('status') ??
          'Device status unavailable';
    } on MissingPluginException {
      return 'Hardware status requires the Android app.';
    } on PlatformException {
      return 'Couldn’t read feedback settings.';
    }
  }

  static void _fire(String kind, Future<void> Function() fallback) {
    if (_enabled && intensity > 0) unawaited(_send(kind, fallback));
  }

  static Future<void> _send(
    String kind,
    Future<void> Function() fallback,
  ) async {
    if (androidBridge &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android) {
      try {
        if (await _channel.invokeMethod<bool>('pulse', _request(kind)) ==
            true) {
          return;
        }
      } on MissingPluginException {
        // A host without the native bridge still has Flutter feedback.
      } on PlatformException {
        // Keep feedback failures out of input and save paths.
      }
    }
    if (!_enabled || intensity == 0) return;
    try {
      await fallback();
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}
