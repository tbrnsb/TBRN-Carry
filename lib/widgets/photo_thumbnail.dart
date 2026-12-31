import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/services/photo_store.dart';
import 'package:daily_companion/theme/app_theme.dart';

/// A square (or stretched) preview of a [LocalPhoto].
///
/// Reads through [PhotoStore] rather than `Image.file` so the widget layer has
/// no `dart:io` dependency: the same widget ships to web, and a test can point
/// the store at a temporary folder.
class PhotoThumbnail extends StatefulWidget {
  const PhotoThumbnail({
    super.key,
    required this.photo,
    required this.photos,
    this.width = 40,
    this.height = 40,
    this.borderRadius,
    this.onTap,
  });

  final LocalPhoto photo;
  final PhotoStore photos;
  final double width;
  final double height;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;

  @override
  State<PhotoThumbnail> createState() => _PhotoThumbnailState();
}

class _PhotoThumbnailState extends State<PhotoThumbnail> {
  late Future<Uint8List?> _bytes = widget.photos.readBytes(widget.photo);

  @override
  void didUpdateWidget(PhotoThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photo != widget.photo) {
      _bytes = widget.photos.readBytes(widget.photo);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = widget.borderRadius ?? AppRadii.controlRadius;
    // Decode at the size the widget is actually drawn at, not the file's full
    // resolution: a 12MP photo decoded whole for a 40dp thumbnail costs ~48 MB
    // of image cache per distinct photo. Only finite, positive logical sizes
    // can be scaled — the cover photo passes double.infinity, and that is not
    // a decode size.
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = _cachePixelsFor(widget.width, dpr);
    final cacheHeight = _cachePixelsFor(widget.height, dpr);
    final image = SizedBox(
      width: widget.width,
      height: widget.height,
      child: FutureBuilder<Uint8List?>(
        future: _bytes,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done) {
            return ColoredBox(color: scheme.surfaceContainerHighest);
          }
          if (data == null) {
            // The file is gone (cleared app storage, a record imported from
            // another phone). A placeholder is honest; a crash is not.
            return ColoredBox(
              color: scheme.surfaceContainerHighest,
              child: Icon(
                Icons.broken_image_outlined,
                size: widget.height * 0.5,
                color: scheme.onSurfaceVariant,
              ),
            );
          }
          // `cacheWidth`/`cacheHeight` on Image.memory use
          // ResizeImagePolicy.exact, which FORCES an output aspect ratio
          // (BoxFit.fill semantics) before BoxFit.cover runs: a 4:3 photo
          // decoded 120x120 is squashed, not cropped. ResizeImage.fit keeps
          // the source aspect ratio (120x60 for a 2:1 photo in a square box)
          // while still decoding at the thumbnail's memory budget.
          final ImageProvider<Object> provider =
              (cacheWidth == null && cacheHeight == null)
              ? MemoryImage(data)
              : ResizeImage(
                  MemoryImage(data),
                  width: cacheWidth,
                  height: cacheHeight,
                  policy: ResizeImagePolicy.fit,
                );
          return Image(
            image: provider,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => ColoredBox(
              color: scheme.surfaceContainerHighest,
              child: Icon(
                Icons.broken_image_outlined,
                size: widget.height * 0.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          );
        },
      ),
    );
    final clipped = ClipRRect(borderRadius: radius, child: image);
    if (widget.onTap == null) return clipped;
    return InkWell(onTap: widget.onTap, borderRadius: radius, child: clipped);
  }
}

/// The decode size in PHYSICAL pixels for a logical [extent], or null when the
/// extent cannot describe a decode (unbounded, negative, zero).
///
/// [Image.cacheWidth]/[cacheHeight] demand a positive goal size: passing 0 or
/// infinity throws rather than meaning "no scaling", so an unknown size has to
/// become null and leave the image at its own resolution.
int? _cachePixelsFor(double extent, double devicePixelRatio) {
  if (!extent.isFinite || extent <= 0) return null;
  final pixels = (extent * devicePixelRatio).round();
  return pixels > 0 ? pixels : null;
}
