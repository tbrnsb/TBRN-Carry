import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/photo_picker.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/photo_crop_screen.dart';

/// What the user asked for from the full-screen photo viewer.
enum PhotoViewerAction { replace, delete }

/// A full-screen look at a photo. Confirmed crops are saved through [onCrop].
/// Returns a separate action for the caller to replace or remove the photo.
Future<PhotoViewerAction?> showPhotoViewer(
  BuildContext context, {
  required LocalPhoto photo,
  required PhotoStore photos,
  Future<bool> Function(LocalPhoto before, LocalPhoto after)? onCrop,
  bool readOnly = false,
}) {
  return Navigator.of(context).push<PhotoViewerAction>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PhotoViewerScreen(
        photo: photo,
        photos: photos,
        onCrop: onCrop,
        readOnly: readOnly,
      ),
    ),
  );
}

class _PhotoViewerScreen extends StatefulWidget {
  const _PhotoViewerScreen({
    required this.photo,
    required this.photos,
    required this.onCrop,
    required this.readOnly,
  });

  final LocalPhoto photo;
  final PhotoStore photos;
  final Future<bool> Function(LocalPhoto before, LocalPhoto after)? onCrop;
  final bool readOnly;

  @override
  State<_PhotoViewerScreen> createState() => _PhotoViewerScreenState();
}

class _PhotoViewerScreenState extends State<_PhotoViewerScreen> {
  late LocalPhoto _photo = widget.photo;
  late var _image = _load();
  bool _busy = false;

  Future<({Uint8List? bytes, bool hasOriginal})> _load() async {
    final photo = _photo;
    return (
      bytes: await widget.photos.readBytes(photo),
      hasOriginal: await widget.photos.hasOriginal(photo),
    );
  }

  Future<void> _adjust() async {
    final update = widget.onCrop;
    if (_busy || update == null) return;
    setState(() => _busy = true);
    try {
      final previous = _photo;
      final original = await widget.photos.readOriginalBytes(
        previous,
        fallbackToDisplay: false,
      );
      if (widget.readOnly && original == null) return;
      final bytes = original ?? await widget.photos.readBytes(previous);
      if (bytes == null || !mounted) return;
      final selection = await showPhotoCropScreen(
        context,
        bytes: bytes,
        initialCrop: original == null ? null : previous.crop,
      );
      if (selection == null || !mounted) return;
      final saved = await widget.photos.saveCrop(
        previous,
        selection.crop?.spec,
        rendered: selection.crop,
        commit: (photo) => update(previous, photo),
      );
      if (!mounted) return;
      setState(() {
        _photo = saved;
        _image = _load();
      });
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save this crop.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _image,
      builder: (context, snapshot) {
        final data = snapshot.data?.bytes;
        final hasOriginal = snapshot.data?.hasOriginal ?? false;
        final canAdjust =
            widget.onCrop != null &&
            (hasOriginal || (!widget.readOnly && data != null));
        return PopScope(
          canPop: !_busy,
          child: Scaffold(
            key: const ValueKey('photo-viewer'),
            backgroundColor: Colors.black,
            appBar: AppBar(
              backgroundColor: Colors.black,
              foregroundColor: Colors.white,
              title: const Text('Photo'),
              actions: [
                if (canAdjust)
                  IconButton(
                    key: const ValueKey('photo-viewer-adjust'),
                    tooltip: hasOriginal ? 'Adjust crop' : 'Crop photo',
                    icon: const Icon(Icons.crop_rounded),
                    onPressed: _busy ? null : _adjust,
                  ),
                if (!widget.readOnly) ...[
                  IconButton(
                    key: const ValueKey('photo-viewer-replace'),
                    tooltip: 'Replace photo',
                    icon: const Icon(Icons.swap_horiz_rounded),
                    onPressed: _busy
                        ? null
                        : () =>
                              Navigator.of(context)
                                  .pop(PhotoViewerAction.replace),
                  ),
                  IconButton(
                    key: const ValueKey('photo-viewer-delete'),
                    tooltip: 'Remove photo',
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: _busy
                        ? null
                        : () =>
                              Navigator.of(context)
                                  .pop(PhotoViewerAction.delete),
                  ),
                ],
              ],
            ),
            body: Center(
              child: snapshot.connectionState != ConnectionState.done
                  ? const CircularProgressIndicator()
                  : data == null
                  ? const Padding(
                      padding: EdgeInsets.all(AppSpacing.lg),
                      child: Text(
                        'This photo is no longer on this phone.',
                        style: TextStyle(color: Colors.white70),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : InteractiveViewer(
                      key: ValueKey(_photo.path),
                      maxScale: 4,
                      child: Image.memory(data, fit: BoxFit.contain),
                    ),
            ),
          ),
        );
      },
    );
  }
}

/// Asks how to get a photo, hiding the camera where the platform cannot take
/// one.
///
/// Returns null when there is nothing to ask (no camera: go straight to the
/// gallery is the caller's job) or the user dismissed the sheet.
Future<PhotoSource?> choosePhotoSource(
  BuildContext context,
  PhotoPicker picker,
) {
  if (!picker.supportsCamera) return Future.value(null);
  return showModalBottomSheet<PhotoSource>(
    context: context,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('photo-source-camera'),
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(sheetContext, PhotoSource.camera),
          ),
          ListTile(
            key: const ValueKey('photo-source-gallery'),
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(sheetContext, PhotoSource.gallery),
          ),
        ],
      ),
    ),
  );
}

/// Picks a photo and copies it into [store]. Null when the user cancelled.
///
/// The camera is the only place a location can be attached without asking:
/// there is no "camera" prompt on the gallery path, and a photo does not earn
/// a location prompt of its own. [location] is whatever fix the app already
/// holds; a screen with none passes the default and records no coordinates.
Future<LocalPhoto?> capturePhoto(
  BuildContext context, {
  required PhotoPicker picker,
  required PhotoStore store,
  ({double? latitude, double? longitude}) location = (
    latitude: null,
    longitude: null,
  ),
}) async {
  final chosen = picker.supportsCamera
      ? await choosePhotoSource(context, picker)
      : PhotoSource.gallery;
  if (chosen == null) return null;
  if (!context.mounted) return null;
  final path = await picker.pick(chosen);
  if (path == null || !context.mounted) return null;
  final capturedAt = DateTime.now();
  final bytes = await store.readBytes(LocalPhoto(path: path));
  if (!context.mounted) return null;
  try {
    if (bytes == null) throw const FormatException('Could not read the pick.');
    final selection = await showPhotoCropScreen(context, bytes: bytes);
    if (selection == null || !context.mounted) return null;
    return await store.savePickedFile(
      path,
      crop: selection.crop,
      latitude: location.latitude,
      longitude: location.longitude,
      capturedAt: capturedAt,
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save this photo.')),
      );
    }
    return null;
  }
}
