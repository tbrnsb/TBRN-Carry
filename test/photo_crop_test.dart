import 'dart:io';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'package:daily_companion/models/local_photo.dart';
import 'package:daily_companion/services/photo_picker.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/photo_viewer.dart';

class _Picker implements PhotoPicker {
  _Picker(this.file);
  final File file;

  @override
  bool get supportsCamera => false;

  @override
  Future<String?> pick(PhotoSource source) async => file.path;
}

void main() {
  late Directory temp;
  late PhotoStore store;
  late File source;
  LocalPhoto? saved;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('photo_crop');
    store = PhotoStore(root: Directory('${temp.path}/managed'));
    final image = img.Image(width: 160, height: 96);
    for (final pixel in image) {
      pixel.setRgb(pixel.x, pixel.y, 120);
    }
    source = File('${temp.path}/source.png')
      ..writeAsBytesSync(img.encodePng(image));
    saved = null;
  });

  tearDown(() => temp.delete(recursive: true));

  Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!done() && DateTime.now().isBefore(deadline)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(done(), isTrue);
  }

  Future<void> open(
    WidgetTester tester, {
    LocalPhoto? existing,
    bool readOnly = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 790);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                if (existing == null) {
                  saved = await capturePhoto(
                    context,
                    picker: _Picker(source),
                    store: store,
                  );
                } else {
                  await showPhotoViewer(
                    context,
                    photo: existing,
                    photos: store,
                    readOnly: readOnly,
                    onCrop: (before, after) async {
                      expect(before, existing);
                      saved = after;
                      return true;
                    },
                  );
                }
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => tester.tap(find.text('Open')));
    if (existing == null) await waitForEditor(tester, pumpUntil);
  }

  final preview = find.byKey(const ValueKey('photo-crop-preview-image'));

  Future<img.Image> renderPreview(WidgetTester tester) async {
    await tester.runAsync(() => tester.tap(find.text('Preview crop')));
    await pumpUntil(tester, () => preview.evaluate().isNotEmpty);
    final image = tester.widget<Image>(preview);
    final provider = image.image as ResizeImage;
    final bytes = (provider.imageProvider as MemoryImage).bytes;
    return img.decodePng(bytes)!;
  }

  for (final (label, ratio) in <(String, double?)>[
    ('Free', null),
    ('1:1', 1),
    ('4:3', 4 / 3),
    ('3:4', 3 / 4),
    ('16:9', 16 / 9),
    ('9:16', 9 / 16),
  ]) {
    testWidgets(
      '$label shows rendered pixels before committing at 412dp and 1.6x',
      (tester) async {
        await open(tester);
        await tester.tap(find.widgetWithText(ChoiceChip, label));
        await waitForEditor(tester, pumpUntil);
        await tester.runAsync(() => tester.tap(find.text('Preview crop')));
        await pumpUntil(tester, () => preview.evaluate().isNotEmpty);
        expect(saved, isNull);
        expect(Directory('${temp.path}/managed').existsSync(), isFalse);
        expect(tester.getSize(preview).width, lessThanOrEqualTo(160));
        final image = tester.widget<Image>(preview);
        final provider = image.image as ResizeImage;
        final previewBytes = (provider.imageProvider as MemoryImage).bytes;
        final decoded = img.decodePng(previewBytes)!;
        expect(decoded.getPixel(0, 0).b, 120);
        if (ratio != null) {
          expect(decoded.width / decoded.height, closeTo(ratio, .035));
        } else {
          expect(decoded.width, lessThan(160));
          expect(decoded.height, lessThan(96));
        }
        await tester.runAsync(() => tester.tap(find.text('Use photo')));
        await pumpUntil(tester, () => saved != null);
        expect(saved!.crop!.preset, label);
        expect(File(saved!.path).readAsBytesSync(), previewBytes);
        expect(
          File(saved!.originalPath!).readAsBytesSync(),
          source.readAsBytesSync(),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Adjust retains the selection and Cancel leaves disk untouched', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('3:4'));
    await waitForEditor(tester, pumpUntil);
    await tester.runAsync(() => tester.tap(find.text('Preview crop')));
    await pumpUntil(tester, () => preview.evaluate().isNotEmpty);
    await tester.tap(find.text('Adjust'));
    await waitForEditor(tester, pumpUntil);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '3:4'))
          .selected,
      isTrue,
    );
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(Directory('${temp.path}/managed').existsSync(), isFalse);
  });

  testWidgets('Use original saves both copies without a crop', (tester) async {
    await open(tester);
    await tester.runAsync(() => tester.tap(find.text('Use original')));
    await pumpUntil(tester, () => saved != null);
    expect(saved!.crop, isNull);
    expect(File(saved!.path).readAsBytesSync(), source.readAsBytesSync());
    expect(
      File(saved!.originalPath!).readAsBytesSync(),
      source.readAsBytesSync(),
    );
  });

  testWidgets('cancelling while pixels render never opens a late preview', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Preview crop'));
      await tester.tap(find.byTooltip('Cancel'));
      // Let the render finish while the dismissed route is still mounted.
      await Future<void>.delayed(const Duration(milliseconds: 250));
    });
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
    expect(find.text('Crop photo'), findsNothing);
    expect(saved, isNull);
    expect(Directory('${temp.path}/managed').existsSync(), isFalse);
  });

  testWidgets('a rotated JPEG uses its displayed orientation for presets', (
    tester,
  ) async {
    final landscape = img.Image(width: 160, height: 96)
      ..exif.imageIfd.orientation = 6;
    source = File('${temp.path}/rotated.jpg')
      ..writeAsBytesSync(img.encodeJpg(landscape));
    await open(tester);
    await tester.tap(find.text('1:1'));
    await waitForEditor(tester, pumpUntil);
    await tester.runAsync(() => tester.tap(find.text('Preview crop')));
    await pumpUntil(tester, () => preview.evaluate().isNotEmpty);
    final image = tester.widget<Image>(preview);
    final provider = image.image as ResizeImage;
    final previewBytes = (provider.imageProvider as MemoryImage).bytes;
    final square = img.decodeJpg(previewBytes)!;
    expect(square.width, square.height);
    await tester.runAsync(() => tester.tap(find.text('Use photo')));
    await pumpUntil(tester, () => saved != null);
    expect(
      File(saved!.originalPath!).readAsBytesSync(),
      source.readAsBytesSync(),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pinch zoom and pan change the rendered crop', (tester) async {
    await open(tester);
    final initial = await renderPreview(tester);
    await tester.tap(find.text('Adjust'));
    await waitForEditor(tester, pumpUntil);

    final center = tester.getCenter(find.byType(Crop));
    final left = await tester.startGesture(center - const Offset(45, 0));
    final right = await tester.startGesture(center + const Offset(45, 0));
    for (var i = 0; i < 3; i++) {
      await left.moveBy(const Offset(-22, 0));
      await right.moveBy(const Offset(22, 0));
      await tester.pump();
    }
    await left.up();
    await right.up();
    await tester.pump();
    final zoomed = await renderPreview(tester);
    expect(zoomed.width, lessThan(initial.width));
    expect(zoomed.height, lessThan(initial.height));
    await tester.tap(find.text('Adjust'));
    await waitForEditor(tester, pumpUntil);

    await tester.dragFrom(center, const Offset(65, 0));
    await tester.pump();
    final panned = await renderPreview(tester);
    expect(panned.width, zoomed.width);
    expect(panned.getPixel(0, 0).r, lessThan(zoomed.getPixel(0, 0).r));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(saved, isNull);
    expect(Directory('${temp.path}/managed').existsSync(), isFalse);
  });

  testWidgets('viewer reopens the saved frame on the full original', (
    tester,
  ) async {
    final original = await tester.runAsync(
      () => store.savePickedFile(source.path),
    );
    final spec = CropSpec(
      left: .375,
      top: 0,
      width: .6,
      height: 1,
      preset: '1:1',
    );
    final cropped = (await tester.runAsync(
      () => store.saveCrop(original!, spec),
    ))!;
    await open(tester, existing: cropped, readOnly: true);
    await pumpUntil(
      tester,
      () => find.byTooltip('Adjust crop').evaluate().isNotEmpty,
    );
    expect(find.byTooltip('Replace photo'), findsNothing);
    await tester.runAsync(() => tester.tap(find.byTooltip('Adjust crop')));
    await waitForEditor(tester, pumpUntil);
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '1:1'))
          .selected,
      isTrue,
    );
    await tester.runAsync(() => tester.tap(find.text('Preview crop')));
    await pumpUntil(tester, () => preview.evaluate().isNotEmpty);
    await tester.runAsync(() => tester.tap(find.text('Use photo')));
    await pumpUntil(
      tester,
      () => saved != null && !File(cropped.path).existsSync(),
    );
    final result = saved!;
    expect(result.crop!.left, closeTo(spec.left, .000001));
    expect(result.crop!.width, closeTo(spec.width, .000001));
    expect(result.originalPath, cropped.originalPath);
    expect(
      img.decodePng(File(result.path).readAsBytesSync())!.getPixel(0, 0).r,
      60,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a map photo without an original has no editing actions', (
    tester,
  ) async {
    await open(tester, existing: LocalPhoto(path: source.path), readOnly: true);
    await pumpUntil(tester, () => find.byType(Image).evaluate().isNotEmpty);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-viewer')), findsOneWidget);
    expect(find.byTooltip('Adjust crop'), findsNothing);
    expect(find.byTooltip('Crop photo'), findsNothing);
    expect(find.byTooltip('Replace photo'), findsNothing);
    expect(find.byTooltip('Remove photo'), findsNothing);
  });

  testWidgets('a legacy viewer can promote the display to its original', (
    tester,
  ) async {
    await open(tester, existing: LocalPhoto(path: source.path));
    final adjust = find.byTooltip('Crop photo');
    await pumpUntil(tester, () => adjust.evaluate().isNotEmpty);
    await tester.runAsync(() => tester.tap(adjust));
    await waitForEditor(tester, pumpUntil);
    await renderPreview(tester);
    await tester.runAsync(() => tester.tap(find.text('Use photo')));
    await pumpUntil(
      tester,
      () => find.byTooltip('Adjust crop').evaluate().isNotEmpty,
    );
    expect(saved!.originalPath, startsWith('${temp.path}/managed/originals/'));
    expect(
      File(saved!.originalPath!).readAsBytesSync(),
      source.readAsBytesSync(),
    );
    expect(source.existsSync(), isTrue);
  });
}

Future<void> waitForEditor(
  WidgetTester tester,
  Future<void> Function(WidgetTester, bool Function()) pumpUntil,
) async {
  await tester.pump();
  await pumpUntil(tester, () {
    final button = find.widgetWithText(FilledButton, 'Preview crop');
    return button.evaluate().isNotEmpty &&
        tester.widget<FilledButton>(button).onPressed != null;
  });
}
