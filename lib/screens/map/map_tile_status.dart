import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';

/// Tells the map screen whether a tile has ever painted.
///
/// The map is the one screen that depends on a third party, so a tile server
/// that is unreachable has to be explained instead of leaving a flat rectangle.
/// A wrapper provider reports each successful decode; the tile layer's
/// `errorTileCallback` reports each failure. The line appears only while
/// nothing has loaded: one good tile means the connection works and stale
/// failures (a 404 at the edge of a zoom level, a cancelled pan) are noise.
class MapTileStatus {
  bool _loaded = false;
  bool _failed = false;

  /// Whether at least one tile has decoded.
  bool get loaded => _loaded;

  /// Whether a tile image reported an error.
  bool get failed => _failed;

  /// Whether the visible layer should say the tiles are unavailable.
  bool get unavailable => _failed && !_loaded;

  /// Marks a decoded tile. Returns true when the value actually changed, so a
  /// viewport of tiles produces one rebuild rather than one each.
  bool markLoaded() {
    if (_loaded) return false;
    _loaded = true;
    return true;
  }

  /// Marks a failed tile. Returns true when the value actually changed.
  bool markFailed() {
    if (_failed) return false;
    _failed = true;
    return true;
  }

  /// Clears both flags for a retry. The next load decides again.
  void reset() {
    _loaded = false;
    _failed = false;
  }
}

/// Wraps a [TileProvider], reporting the first tile that actually decodes.
///
/// Only success is tracked here; errors arrive through
/// [TileLayer.errorTileCallback], which flutter_map calls for a tile that
/// failed to load. The wrapper changes nothing about the images themselves.
class ReportingTileProvider extends TileProvider {
  ReportingTileProvider({required this.inner, required this.onLoaded})
    : super(headers: inner.headers);

  final TileProvider inner;

  /// Called once per decoded tile. The screen debounces it to a single
  /// post-frame rebuild, so a viewport full of tiles is not a rebuild each.
  final VoidCallback onLoaded;

  @override
  bool get supportsCancelLoading => inner.supportsCancelLoading;

  @override
  void dispose() {
    inner.dispose();
    super.dispose();
  }

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _ReportingImage(inner.getImage(coordinates, options), onLoaded);

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) => _ReportingImage(
    inner.getImageWithCancelLoadingSupport(coordinates, options, cancelLoading),
    onLoaded,
  );
}

/// An [ImageProvider] that passes every call through to [inner] and reports the
/// first successful decode of the tile stream.
class _ReportingImage extends ImageProvider<Object> {
  const _ReportingImage(this.inner, this.onLoaded);

  final ImageProvider inner;
  final VoidCallback onLoaded;

  @override
  Future<Object> obtainKey(ImageConfiguration configuration) =>
      inner.obtainKey(configuration);

  @override
  ImageStreamCompleter loadImage(Object key, ImageDecoderCallback decode) =>
      inner.loadImage(key, decode);

  @override
  void resolveStreamForKey(
    ImageConfiguration configuration,
    ImageStream stream,
    Object key,
    ImageErrorListener handleError,
  ) {
    super.resolveStreamForKey(configuration, stream, key, handleError);
    // A one-shot listener: the tile stream completes once. It is deliberately
    // not removed — the stream and this provider go away together.
    stream.addListener(
      ImageStreamListener((info, synchronousCall) => onLoaded()),
    );
  }
}
