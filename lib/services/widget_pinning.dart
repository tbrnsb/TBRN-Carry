import 'package:flutter/services.dart';

/// Asks the launcher to pin one of the app's widgets.
///
/// Android has no "add widget" API an app may call silently. The supported
/// route is `requestPinAppWidget`, which shows the launcher's own confirmation.
class WidgetPinning {
  WidgetPinning._();

  static const MethodChannel _channel = MethodChannel(
    'com.tbrnsb.daily_companion/widgets',
  );

  static Future<bool> request(String providerClass) async {
    try {
      final result = await _channel.invokeMethod<bool>('requestPin', {
        'provider': providerClass,
      });
      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
