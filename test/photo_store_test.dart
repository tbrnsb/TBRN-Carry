import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/photo_store.dart';

/// J6: one place that owns journey photo files — copies in, deletes out, and
/// never deletes something it did not create.
void main() {
  late Directory temp;
  late Directory root;
  late PhotoStore store;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_store_test');
    root = Directory('${temp.path}/journey_photos');
    store = PhotoStore(root: root);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<String> sourceFile(String name, List<int> bytes) async {
    final file = File('${temp.path}/$name');
    await file.writeAsBytes(bytes);
    return file.path;
  }

  test('save copies the pick into the folder under a fresh name', () async {
    final source = await sourceFile('IMG_0001.jpg', [1, 2, 3, 4]);

    final photo = await store.savePickedFile(
      source,
      latitude: 27.7172,
      longitude: 85.324,
      capturedAt: DateTime(2026, 10, 18, 9, 30),
    );

    expect(photo.path, startsWith(root.path));
    expect(photo.path, endsWith('.jpg'));
    expect(
      photo.path,
      isNot(contains('IMG_0001')),
      reason: 'two picks of the same file must not collide',
    );
    expect(
      await File(source).exists(),
      isTrue,
      reason: 'the picker owns its file; saving copies, never moves',
    );
    expect(await File(photo.path).readAsBytes(), [1, 2, 3, 4]);
    expect(photo.originalPath, startsWith('${root.path}/originals/'));
    expect(photo.originalPath, isNot(photo.path));
    expect(await store.readOriginalBytes(photo), [1, 2, 3, 4]);
    expect(photo.latitude, 27.7172);
    expect(photo.longitude, 85.324);
    expect(photo.capturedAt, DateTime(2026, 10, 18, 9, 30));
  });

  test('two saves get two files', () async {
    final first = await store.savePickedFile(await sourceFile('a.jpg', [1]));
    final second = await store.savePickedFile(await sourceFile('a.jpg', [1]));

    expect(first.path, isNot(second.path));
  });

  test('deleting removes the file and leaves the rest alone', () async {
    final old = await store.savePickedFile(await sourceFile('a.jpg', [1]));
    final kept = await store.savePickedFile(await sourceFile('b.jpg', [2]));

    await store.delete(old);

    expect(await File(old.path).exists(), isFalse);
    expect(await File(old.originalPath!).exists(), isFalse);
    expect(await File(kept.path).exists(), isTrue);
    expect(await File(kept.originalPath!).exists(), isTrue);
  });

  test('deleting a missing file or null is a no-op', () async {
    await store.delete(LocalPhoto(path: '${root.path}/gone.jpg'));
    await store.delete(null);
  });

  test('a file outside the photo folder is never deleted', () async {
    final outsider = await sourceFile('mine.jpg', [9]);
    final original = await sourceFile('original.jpg', [8]);

    await store.delete(LocalPhoto(path: outsider, originalPath: original));

    expect(
      await File(outsider).exists(),
      isTrue,
      reason: 'a record pointing at a user file must not remove it',
    );
    expect(await File(original).exists(), isTrue);
  });

  test(
    'crop replaces only the display and always uses original pixels',
    () async {
      final source = img.Image(width: 8, height: 4)
        ..setPixelRgb(4, 0, 255, 0, 0);
      final bytes = img.encodePng(source);
      final picked = await store.savePickedFile(
        await sourceFile('grid.png', bytes),
      );

      final cropped = await store.saveCrop(
        picked,
        CropSpec(left: .5, top: 0, width: .5, height: 1, preset: '1:1'),
      );
      final result = img.decodePng((await store.readBytes(cropped))!)!;
      expect((result.width, result.height), (4, 4));
      expect(result.getPixel(0, 0).r, 255);
      expect(cropped.originalPath, picked.originalPath);
      expect(cropped.capturedAt, picked.capturedAt);
      expect(await store.readOriginalBytes(cropped), bytes);
      expect(await File(picked.path).exists(), isFalse);

      final restored = await store.saveCrop(cropped, null);
      expect(await store.readBytes(restored), bytes);
      expect(restored.crop, isNull);
      expect(await File(cropped.path).exists(), isFalse);
    },
  );

  test(
    'legacy and missing originals use the display as a new original',
    () async {
      final bytes = img.encodePng(img.Image(width: 8, height: 4));
      final managed = await store.savePickedFile(
        await sourceFile('grid.png', bytes),
      );
      await File(managed.originalPath!).delete();
      final legacy = LocalPhoto(path: await sourceFile('legacy.png', bytes));

      for (final photo in [legacy, managed]) {
        expect(await store.readOriginalBytes(photo), bytes);
        final cropped = await store.saveCrop(
          photo,
          CropSpec(left: 0, top: 0, width: .5, height: 1, preset: '1:1'),
        );
        expect(cropped.originalPath, startsWith('${root.path}/originals/'));
        expect(cropped.originalPath, isNot(photo.originalPath));
        expect(await store.readOriginalBytes(cropped), bytes);
      }
      expect(await File(legacy.path).exists(), isTrue);
      expect(await File(managed.path).exists(), isFalse);
    },
  );

  test(
    'a failed crop leaves the previous display and original intact',
    () async {
      final picked = await store.savePickedFile(
        await sourceFile('bad.png', [1]),
      );
      await expectLater(
        store.saveCrop(
          picked,
          CropSpec(left: 0, top: 0, width: 1, height: 1, preset: 'Free'),
        ),
        throwsFormatException,
      );
      expect(await store.readBytes(picked), [1]);
      expect(await store.readOriginalBytes(picked), [1]);
    },
  );

  test('an uncommitted crop discards only its new files', () async {
    final bytes = img.encodePng(img.Image(width: 8, height: 4));
    final photo = await store.savePickedFile(
      await sourceFile('grid.png', bytes),
    );
    final spec = CropSpec(
      left: .5,
      top: 0,
      width: .5,
      height: 1,
      preset: '1:1',
    );
    String? staged;
    await expectLater(
      store.saveCrop(
        photo,
        spec,
        commit: (replacement) async {
          staged = replacement.path;
          expect(File(staged!).existsSync(), isTrue);
          expect(File(photo.path).existsSync(), isTrue);
          return false;
        },
      ),
      throwsStateError,
    );
    expect(File(staged!).existsSync(), isFalse);
    expect(await store.readBytes(photo), bytes);
    expect(await store.readOriginalBytes(photo), bytes);
  });

  test(
    'managed paths cannot delete through a symlink outside the root',
    () async {
      final outside = Directory('${temp.path}/outside')..createSync();
      final original = File('${outside.path}/original.png')
        ..writeAsBytesSync([4]);
      await store.rootDirectory();
      final link = Link('${root.path}/linked')..createSync(outside.path);
      final path = '${link.path}/original.png';
      await store.delete(LocalPhoto(path: path, originalPath: path));
      expect(original.readAsBytesSync(), [4]);
    },
    skip: Platform.isWindows,
  );

  test('readBytes returns the image, or null when it is gone', () async {
    final photo = await store.savePickedFile(await sourceFile('a.png', [7, 8]));

    expect(await store.readBytes(photo), [7, 8]);
    expect(
      await store.readBytes(LocalPhoto(path: '${root.path}/missing.jpg')),
      isNull,
    );
  });
}
