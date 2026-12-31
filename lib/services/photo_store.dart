import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/photo_crop.dart';

/// Owns the photo files behind [LocalPhoto] references.
///
/// A record stores a path, never bytes: journeys and checklists are small maps
/// that are re-read constantly, and every one of them carrying its images would
/// make the cheapest write expensive. This is the one place that touches the
/// filesystem, which also makes "did deleting a record delete its photo?" a
/// question with a single answer.
///
/// [root] is injectable so tests can use a temporary directory. Left null, the
/// store resolves `<app documents>/journey_photos` on first use.
class PhotoStore {
  PhotoStore({Directory? root}) : _usesPlatformDirectories = root == null {
    // Assigned in the body, not via `this._root`: a named parameter cannot be
    // private, so an initializing formal would have to expose the field.
    _root = root;
  }

  static const String directoryName = 'journey_photos';
  static const String restoredDirectoryName = 'restored_photos';

  Directory? _root;
  final bool _usesPlatformDirectories;

  /// The folder every managed photo lives in.
  Future<Directory> rootDirectory() async {
    var root = _root;
    if (root == null) {
      final documents = await getApplicationDocumentsDirectory();
      root = Directory(p.join(documents.path, directoryName));
      _root = root;
    }
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  /// Copies [sourcePath] into the photo folder and returns the reference.
  ///
  /// Copy rather than move: the picker (and the OS gallery) still owns the
  /// original, and a move would make the user's own photo disappear from their
  /// gallery. Every save gets a fresh UUID name, so picking the same file twice
  /// cannot make two records share one file — and a shared file is exactly how
  /// deleting one record would silently break another.
  Future<LocalPhoto> savePickedFile(
    String sourcePath, {
    double? latitude,
    double? longitude,
    DateTime? capturedAt,
    RenderedPhotoCrop? crop,
  }) async {
    return _writePhoto(
      sourcePath: sourcePath,
      existingOriginal: null,
      crop: crop,
      latitude: latitude,
      longitude: longitude,
      capturedAt: capturedAt ?? DateTime.now(),
    );
  }

  /// Creates a fresh display from the original. When the original is missing,
  /// the old display becomes the source and a managed original is copied once.
  ///
  /// A caller that owns a record can pass [commit] to persist the new reference
  /// before releasing the previous files. A failed update discards the new
  /// files while keeping the old reference usable.
  Future<LocalPhoto> saveCrop(
    LocalPhoto photo,
    CropSpec? spec, {
    RenderedPhotoCrop? rendered,
    Future<bool> Function(LocalPhoto)? commit,
  }) async {
    if (rendered != null && rendered.spec != spec) {
      throw ArgumentError('The preview does not match the crop.');
    }
    final original = photo.originalPath;
    final hasOriginal = await this.hasOriginal(photo);
    final sourcePath = hasOriginal ? original! : photo.path;
    if (spec != null && rendered == null) {
      final bytes = await File(sourcePath).readAsBytes();
      rendered = await RenderedPhotoCrop.render(bytes, spec);
    }
    final existingOriginal = hasOriginal && await _isOwned(sourcePath)
        ? sourcePath
        : null;
    final saved = await _writePhoto(
      sourcePath: sourcePath,
      existingOriginal: existingOriginal,
      crop: rendered,
      latitude: photo.latitude,
      longitude: photo.longitude,
      capturedAt: photo.capturedAt,
    );
    try {
      if (commit != null && !await commit(saved)) {
        throw StateError('The photo changed before the crop could be saved.');
      }
    } catch (_) {
      await delete(saved, keeping: photo);
      rethrow;
    }
    await delete(photo, keeping: saved);
    return saved;
  }

  Future<LocalPhoto> _writePhoto({
    required String sourcePath,
    required String? existingOriginal,
    required RenderedPhotoCrop? crop,
    required double? latitude,
    required double? longitude,
    required DateTime? capturedAt,
  }) async {
    final root = await rootDirectory();
    final id = const Uuid().v4();
    final extension = _safeExtension(sourcePath);
    final display = File(
      p.join(root.path, '$id${crop?.extension ?? extension}'),
    );
    final original = existingOriginal == null
        ? File(p.join(root.path, 'originals', '$id$extension'))
        : null;
    try {
      if (original != null) {
        await original.parent.create(recursive: true);
        await File(sourcePath).copy(original.path);
      }
      if (crop == null) {
        await File(original?.path ?? sourcePath).copy(display.path);
      } else {
        await display.writeAsBytes(crop.bytes, flush: true);
      }
      return LocalPhoto(
        path: display.path,
        originalPath: existingOriginal ?? original?.path,
        crop: crop?.spec,
        latitude: latitude,
        longitude: longitude,
        capturedAt: capturedAt,
      );
    } catch (_) {
      await _deleteFile(display);
      if (original != null) await _deleteFile(original);
      rethrow;
    }
  }

  /// Deletes the owned files that the [keeping] reference no longer uses.
  ///
  /// A missing file is not an error — the user may have cleared app storage, or
  /// a previous delete may already have run. Only files inside the
  /// managed folder are touched: a record pointing at a file elsewhere (a
  /// hand-edited import, say) must not turn "delete this trip" into deleting
  /// something the app never owned.
  Future<void> delete(LocalPhoto? photo, {LocalPhoto? keeping}) async {
    if (photo == null) return;
    final retained = {
      if (keeping != null) p.canonicalize(keeping.path),
      if (keeping?.originalPath case final String path) p.canonicalize(path),
    };
    for (final path in {photo.path, ?photo.originalPath}) {
      if (!retained.contains(p.canonicalize(path)) && await _isOwned(path)) {
        await _deleteFile(File(path));
      }
    }
  }

  Future<bool> _isOwned(String path) async {
    final root = await rootDirectory();
    final file = File(path);
    try {
      if (!await file.exists()) return false;
      if (p.isWithin(root.path, path)) {
        return p.isWithin(
          await root.resolveSymbolicLinks(),
          await file.resolveSymbolicLinks(),
        );
      }
      if (!_usesPlatformDirectories) return false;
      final support = await getApplicationSupportDirectory();
      final restored = Directory(p.join(support.path, restoredDirectoryName));
      return p.isWithin(restored.path, path) &&
          p.isWithin(
            await restored.resolveSymbolicLinks(),
            await file.resolveSymbolicLinks(),
          );
    } on FileSystemException {
      return false;
    }
  }

  static Future<void> _deleteFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Nothing to recover: the reference is being removed either way, and
      // failing the delete here would leave a record the user asked to remove.
    }
  }

  /// Clears only the directories owned by this app, including older restores.
  static Future<void> removeAllManagedPhotos() async {
    final documents = await getApplicationDocumentsDirectory();
    final support = await getApplicationSupportDirectory();
    for (final dir in [
      Directory(p.join(documents.path, directoryName)),
      Directory(p.join(support.path, restoredDirectoryName)),
    ]) {
      if (await dir.exists()) await dir.delete(recursive: true);
    }
  }

  /// The image bytes, for a thumbnail or the full-screen viewer. Null when the
  /// file is gone, so a thumbnail can say so instead of throwing.
  Future<Uint8List?> readBytes(LocalPhoto? photo) async {
    if (photo == null || !photo.isValid) return null;
    return _readFile(photo.path);
  }

  Future<bool> hasOriginal(LocalPhoto photo) async {
    final path = photo.originalPath;
    return path != null && await File(path).exists();
  }

  /// Reads the original, falling back to the display for legacy photos.
  Future<Uint8List?> readOriginalBytes(
    LocalPhoto photo, {
    bool fallbackToDisplay = true,
  }) async {
    final path = photo.originalPath;
    final original = path == null ? null : await _readFile(path);
    if (original != null || !fallbackToDisplay) return original;
    return readBytes(photo);
  }

  static Future<Uint8List?> _readFile(String path) async {
    try {
      return await File(path).readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  /// JPEG unless the pick already names a format Flutter can decode.
  static String _safeExtension(String sourcePath) {
    final extension = p.extension(sourcePath).toLowerCase();
    const allowed = {'.jpg', '.jpeg', '.png', '.webp', '.heic'};
    return allowed.contains(extension) ? extension : '.jpg';
  }
}
