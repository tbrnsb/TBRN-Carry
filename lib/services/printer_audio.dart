import 'package:flutter/services.dart';

abstract final class PrinterAudio {
  static bool enabled = true;
  static const defaultVolume = 100;
  static int volume = defaultVolume;

  static Future<String> preview() async {
    if (!enabled) return 'Turn on receipt sound to test.';
    if (volume == 0) return 'Raise the receipt volume.';
    try {
      return await _channel.invokeMethod<String>('preview', volume) ??
          'Printer audio unavailable.';
    } on MissingPluginException {
      return 'Test receipt sound on an Android phone.';
    } on PlatformException {
      return 'Android couldn’t play the sound.';
    }
  }

  static const _channel = MethodChannel('companion/receipt');
  static Future<void> play() async {
    if (!enabled || volume == 0) return;
    try {
      await _channel.invokeMethod<void>('feed', volume);
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
