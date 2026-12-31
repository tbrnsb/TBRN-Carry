import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'package:daily_companion/models/local_photo.dart';

typedef PhotoCropSource = ({Uint8List bytes, ui.Size size});

/// Uses the displayed image's dimensions for normalized crop coordinates.
/// The Flutter codec can also open formats the Dart decoder does not recognize.
Future<PhotoCropSource> prepareCropSource(Uint8List bytes) async {
  final size = await compute(_cropSourceSize, bytes);
  if (size != null) return (bytes: bytes, size: size);

  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) throw const FormatException('Could not decode photo.');
      return (
        bytes: png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        size: ui.Size(
          frame.image.width.toDouble(),
          frame.image.height.toDouble(),
        ),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

ui.Size? _cropSourceSize(Uint8List bytes) {
  try {
    final decoder = img.findDecoderForData(bytes);
    // JPEG headers give the encoded size, which can differ from the decoded
    // size when the camera wrote an EXIF orientation.
    if (decoder is img.JpegDecoder) {
      final decoded = decoder.decode(bytes);
      if (decoded == null) return null;
      final image = _oriented(decoded);
      return ui.Size(image.width.toDouble(), image.height.toDouble());
    }
    final info = decoder?.startDecode(bytes);
    return info == null
        ? null
        : ui.Size(info.width.toDouble(), info.height.toDouble());
  } on RangeError {
    // Some decoder probes read past the end of a truncated header.
    return null;
  } on Exception {
    return null;
  }
}

img.Image _oriented(img.Image image) =>
    (image.exif.imageIfd.orientation ?? 1) == 1
    ? image
    : img.bakeOrientation(image);

/// The rendered preview is also the exact file committed on confirmation.
class RenderedPhotoCrop {
  const RenderedPhotoCrop._(this.spec, this.bytes, this.extension);

  final CropSpec spec;
  final Uint8List bytes;
  final String extension;

  static Future<RenderedPhotoCrop> render(Uint8List source, CropSpec spec) =>
      compute(_render, (source, spec));

  static RenderedPhotoCrop _render((Uint8List, CropSpec) input) {
    final (source, spec) = input;
    final img.Decoder? decoder;
    final img.Image? decoded;
    try {
      decoder = img.findDecoderForData(source);
      decoded = decoder?.decode(source, frame: 0);
    } on RangeError {
      throw const FormatException('Could not decode photo.');
    }
    if (decoded == null) throw const FormatException('Could not decode photo.');
    final image = _oriented(decoded);
    final left = (spec.left * image.width).round().clamp(0, image.width - 1);
    final top = (spec.top * image.height).round().clamp(0, image.height - 1);
    final width = (spec.width * image.width).round().clamp(
      1,
      image.width - left,
    );
    final height = (spec.height * image.height).round().clamp(
      1,
      image.height - top,
    );
    final cropped = img.copyCrop(
      image,
      x: left,
      y: top,
      width: width,
      height: height,
    );
    return decoder is img.JpegDecoder
        ? RenderedPhotoCrop._(spec, img.encodeJpg(cropped, quality: 90), '.jpg')
        : RenderedPhotoCrop._(spec, img.encodePng(cropped), '.png');
  }
}
