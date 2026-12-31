// Test-only artifact generator for the six Part 6 creation-form ideas.
//
// This is NOT a golden comparison. It pumps the design-lab forms at a 412x915
// phone surface, dark Solitude, and writes each rendered RepaintBoundary to
// PNG. Run it with:
//
//   flutter test test/design_lab_shot_test.dart --run-skipped
//
// The form variants are the approved ideas in docs/polish/part6-ideas.md.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/design_lab/forms.dart';

import 'test_viewports.dart';

/// Review artifacts, not assertions: skipped in the normal suite so the full
/// test run does not overwrite the images or starve timing tests.
void _artifactTest(String description, WidgetTesterCallback callback) {
  testWidgets(
    description,
    callback,
    // Review artifact generator; run with --run-skipped.
    skip: true,
  );
}

/// Store review captures with other ignored build outputs.
const String _outDir = 'build/tbrn-polish/design';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _writePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name, {
  required int width,
  required int height,
}) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: 1.0);
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  expect(image.width, width, reason: '$name is not $width wide');
  expect(image.height, height, reason: '$name is not $height tall');
  final file = File('$_outDir/$name');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
  expect(file.existsSync(), isTrue, reason: '$name was not written');
  // ignore: avoid_print
  print('wrote ${file.path} (${image.width}x${image.height})');
}

void main() {
  setUpAll(() async {
    Directory(_outDir).createSync(recursive: true);
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  const variants = [
    (FormKind.journey, 'a', 'journey-a'),
    (FormKind.journey, 'b', 'journey-b'),
    (FormKind.journey, 'c', 'journey-c'),
    (FormKind.checklist, 'a', 'pack-a'),
    (FormKind.checklist, 'b', 'pack-b'),
    (FormKind.checklist, 'c', 'pack-c'),
  ];

  for (final (form, option, name) in variants) {
    _artifactTest('writes $name at 412x915 dark', (tester) async {
      usePhoneLayout(tester, const Size(412, 915));
      tester.platformDispatcher.textScaleFactorTestValue = 1.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final boundaryKey = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: FormsLabApp(form: form, option: option),
        ),
      );
      await _settle(tester);

      expect(tester.takeException(), isNull);
      await _writePng(
        tester,
        boundaryKey,
        '$name.png',
        width: 412,
        height: 915,
      );
    });
  }
}
