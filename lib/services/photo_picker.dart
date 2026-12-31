import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

enum PhotoSource { gallery, camera }

/// Where a photo comes from, behind an interface a test can replace.
///
/// The widget layer only ever talks to this, so no test constructs the real
/// plugin. The implementation decides what the platform can do — a desktop has
/// no camera in this app — instead of every button guessing.
abstract class PhotoPicker {
  /// Whether offering "Take a photo" makes sense here. The action is HIDDEN
  /// when false rather than shown and failing.
  bool get supportsCamera;

  /// The picked file's path, or null when the user cancelled (or the platform
  /// has no picker). Cancelling is not an error and must not disturb anything.
  Future<String?> pick(PhotoSource source);
}

class PlatformPhotoPicker implements PhotoPicker {
  const PlatformPhotoPicker();

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  bool get supportsCamera => _isMobile;

  @override
  Future<String?> pick(PhotoSource source) async {
    try {
      if (source == PhotoSource.camera) {
        if (!supportsCamera) return null;
        final picked = await ImagePicker().pickImage(
          source: ImageSource.camera,
        );
        return picked?.path;
      }

      if (_isMobile) {
        final picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
        );
        return picked?.path;
      }

      // Desktop and web: the system file chooser is the gallery. The camera
      // button is not offered there, so this is the only path.
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        allowMultiple: false,
      );
      final files = result?.files;
      if (files == null || files.isEmpty) return null;
      return files.first.path;
    } on Exception {
      // A missing plugin, a denied permission and an unsupported platform all
      // arrive here. None of them should crash a screen; the photo simply was
      // not added.
      return null;
    }
  }
}
