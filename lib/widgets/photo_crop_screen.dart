import 'dart:typed_data';

import 'package:crop_your_image/crop_your_image.dart';
import 'package:flutter/material.dart';

import 'package:daily_companion/models/local_photo.dart';
import 'package:daily_companion/services/photo_crop.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// A dismissed route returns null. A selection with no crop uses the original.
typedef PhotoCropSelection = ({RenderedPhotoCrop? crop});

Future<PhotoCropSelection?> showPhotoCropScreen(
  BuildContext context, {
  required Uint8List bytes,
  CropSpec? initialCrop,
}) => Navigator.of(context).push<PhotoCropSelection>(
  MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => _PhotoCropScreen(bytes: bytes, initialCrop: initialCrop),
  ),
);

class _PhotoCropScreen extends StatefulWidget {
  const _PhotoCropScreen({required this.bytes, this.initialCrop});

  final Uint8List bytes;
  final CropSpec? initialCrop;

  @override
  State<_PhotoCropScreen> createState() => _PhotoCropScreenState();
}

class _PhotoCropScreenState extends State<_PhotoCropScreen> {
  late final _source = prepareCropSource(widget.bytes);
  late String _preset = widget.initialCrop?.preset ?? 'Free';
  late CropSpec? _initialCrop = widget.initialCrop;
  Rect? _cropRect;
  Rect? _imageRect;
  bool _ready = false;
  bool _previewing = false;

  // Rendering pixels runs on an isolate and can finish long after the route is
  // dismissed. `mounted` alone is not enough: the route stays mounted through
  // the pop animation, so a pending render could still open a preview over a
  // screen the user already closed. Closing increments the generation, which
  // invalidates every callback started before it.
  bool _active = true;
  int _generation = 0;

  bool _isCurrent(int generation) => _active && generation == _generation;

  /// True when the in-flight work started at [generation] still belongs to a
  /// live screen. The explicit `mounted` check also satisfies the analyzer's
  /// async-gap guard at the call site.
  bool _stillValid(int generation) => mounted && _isCurrent(generation);

  void _close([PhotoCropSelection? result]) {
    if (!_active) return;
    _active = false;
    _generation++;
    Navigator.pop<PhotoCropSelection>(context, result);
  }

  @override
  void dispose() {
    _active = false;
    _generation++;
    super.dispose();
  }

  void _selectPreset(String preset) {
    if (_preset == preset) return;
    setState(() {
      _preset = preset;
      _initialCrop = null;
      _ready = false;
      _cropRect = null;
      _imageRect = null;
    });
  }

  Rect _initialRect(Rect viewport, Rect image) {
    final initial = _initialCrop;
    if (initial != null) {
      return Rect.fromLTWH(
        image.left + initial.left * image.width,
        image.top + initial.top * image.height,
        initial.width * image.width,
        initial.height * image.height,
      );
    }

    final bounds = image.intersect(viewport);
    final aspect = CropSpec.presets[_preset] ?? bounds.width / bounds.height;
    final width = bounds.width * .88;
    final height = bounds.height * .88;
    return Rect.fromCenter(
      center: bounds.center,
      width: width / height > aspect ? height * aspect : width,
      height: width / height > aspect ? height : width / aspect,
    );
  }

  CropSpec _selection(Rect frame, Rect image) {
    final left = ((frame.left - image.left) / image.width).clamp(0.0, 1.0);
    final top = ((frame.top - image.top) / image.height).clamp(0.0, 1.0);
    final right = ((frame.right - image.left) / image.width).clamp(0.0, 1.0);
    final bottom = ((frame.bottom - image.top) / image.height).clamp(0.0, 1.0);
    return CropSpec(
      left: left,
      top: top,
      width: right - left,
      height: bottom - top,
      preset: _preset,
    );
  }

  Future<void> _preview(PhotoCropSource source) async {
    final frame = _cropRect;
    final image = _imageRect;
    if (_previewing || !_ready || frame == null || image == null) return;
    final generation = ++_generation;
    setState(() => _previewing = true);
    try {
      final crop = await RenderedPhotoCrop.render(
        source.bytes,
        _selection(frame, image),
      );
      if (!mounted || !_isCurrent(generation)) return;
      final action = await showDialog<_PreviewAction>(
        context: context,
        builder: (_) => _PhotoCropPreview(crop: crop),
      );
      if (!mounted || !_isCurrent(generation)) return;
      switch (action) {
        case _PreviewAction.use:
          _close((crop: crop));
        case _PreviewAction.cancel:
          _close();
        case _PreviewAction.adjust:
        case null:
          break;
      }
    } catch (_) {
      if (mounted && _isCurrent(generation)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not preview this crop.')),
        );
      }
    } finally {
      if (_stillValid(generation)) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Crop photo'),
      leading: IconButton(
        tooltip: 'Cancel',
        icon: const Icon(Icons.close_rounded),
        onPressed: _close,
      ),
    ),
    body: SafeArea(
      child: FutureBuilder<PhotoCropSource>(
        future: _source,
        builder: (context, snapshot) {
          final source = snapshot.data;
          return Column(
            children: [
              Expanded(
                child: source == null
                    ? Center(
                        child: snapshot.hasError
                            ? const Padding(
                                padding: AppSpacing.screenPadding,
                                child: Text(
                                  'This photo could not be opened for cropping.',
                                ),
                              )
                            : const CircularProgressIndicator(),
                      )
                    : Crop(
                        key: ValueKey(_preset),
                        image: source.bytes,
                        imageParser: _CropImageSize(source.size).call,
                        // The package handles the editor gestures. Rendering
                        // uses the same normalized coordinates stored for re-editing.
                        onCropped: (_) {},
                        aspectRatio: CropSpec.presets[_preset],
                        initialRectBuilder: InitialRectBuilder.withBuilder(
                          _initialRect,
                        ),
                        interactive: true,
                        baseColor: Colors.black,
                        maskColor: Colors.black54,
                        progressIndicator: const CircularProgressIndicator(),
                        overlayBuilder: (_, _) => DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.white),
                          ),
                        ),
                        onMoved: (rect, _) => _cropRect = rect,
                        onImageMoved: (rect) => _imageRect = rect,
                        // Start with the whole source visible, including when
                        // the initial frame restores a crop near an edge.
                        willUpdateScale: (scale) => _ready && scale <= 8,
                        onStatusChanged: (status) {
                          if (mounted &&
                              !_ready &&
                              status == CropStatus.ready) {
                            setState(() => _ready = true);
                          }
                        },
                      ),
              ),
              Padding(
                padding: AppSpacing.screenPadding,
                child: Column(
                  children: [
                    Wrap(
                      spacing: AppSpacing.xs,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final preset in CropSpec.presets.keys)
                          ChoiceChip(
                            label: Text(preset),
                            selected: _preset == preset,
                            showCheckmark: false,
                            onSelected: source == null || _previewing
                                ? null
                                : (_) => _selectPreset(preset),
                          ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    OverflowBar(
                      spacing: AppSpacing.xs,
                      alignment: MainAxisAlignment.end,
                      overflowSpacing: AppSpacing.xs,
                      children: [
                        TextButton(
                          onPressed: _previewing
                              ? null
                              : () => _close((crop: null)),
                          child: const Text('Use original'),
                        ),
                        FilledButton(
                          onPressed: source != null && _ready && !_previewing
                              ? () => _preview(source)
                              : null,
                          child: const Text('Preview crop'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

// The editor draws the original with Flutter. Reuse the orientation-aware
// dimensions across aspect changes without decoding the pixels again.
class _CropImageSize {
  const _CropImageSize(this.size);

  final Size size;

  ImageDetail<Uint8List> call(Uint8List bytes, {ImageFormat? inputFormat}) =>
      ImageDetail(image: bytes, width: size.width, height: size.height);
}

enum _PreviewAction { adjust, use, cancel }

class _PhotoCropPreview extends StatelessWidget {
  const _PhotoCropPreview({required this.crop});

  final RenderedPhotoCrop crop;

  @override
  Widget build(BuildContext context) {
    const width = 144.0;
    const height = 108.0;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return AlertDialog(
      title: const Text('Preview crop'),
      content: Center(
        widthFactor: 1,
        heightFactor: 1,
        child: ClipRRect(
          borderRadius: AppRadii.controlRadius,
          child: Image(
            key: const ValueKey('photo-crop-preview-image'),
            image: ResizeImage(
              MemoryImage(crop.bytes),
              width: (width * dpr).round(),
              height: (height * dpr).round(),
              policy: ResizeImagePolicy.fit,
            ),
            width: width,
            height: height,
            fit: BoxFit.contain,
            semanticLabel: 'Cropped photo',
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, _PreviewAction.cancel),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _PreviewAction.adjust),
          child: const Text('Adjust'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _PreviewAction.use),
          child: const Text('Use photo'),
        ),
      ],
    );
  }
}
