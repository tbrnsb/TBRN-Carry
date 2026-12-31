/// A rectangle in the orientation-corrected original's image coordinates.
class CropSpec {
  CropSpec({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.preset,
  }) {
    if (![left, top, width, height].every((value) => value.isFinite) ||
        left < 0 ||
        top < 0 ||
        left >= 1 ||
        top >= 1 ||
        width <= 0 ||
        height <= 0 ||
        left + width > 1 ||
        top + height > 1 ||
        !presets.containsKey(preset)) {
      throw ArgumentError('Invalid normalized photo crop.');
    }
  }

  static const presets = <String, double?>{
    'Free': null,
    '1:1': 1,
    '4:3': 4 / 3,
    '3:4': 3 / 4,
    '16:9': 16 / 9,
    '9:16': 9 / 16,
  };

  final double left;
  final double top;
  final double width;
  final double height;
  final String preset;

  Map<String, dynamic> toJson() => {
    'left': left,
    'top': top,
    'width': width,
    'height': height,
    'preset': preset,
  };

  static CropSpec? fromJsonOrNull(Object? raw) {
    if (raw case {
      'left': final num left,
      'top': final num top,
      'width': final num width,
      'height': final num height,
      'preset': final String preset,
    }) {
      try {
        return CropSpec(
          left: left.toDouble(),
          top: top.toDouble(),
          width: width.toDouble(),
          height: height.toDouble(),
          preset: preset,
        );
      } on ArgumentError {
        return null;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is CropSpec &&
      other.left == left &&
      other.top == top &&
      other.width == width &&
      other.height == height &&
      other.preset == preset;

  @override
  int get hashCode => Object.hash(left, top, width, height, preset);
}

/// A photo stored as files on this phone, referenced by its record.
///
/// The bytes never go into Hive: a packing list is a small map that syncs and
/// re-reads cheaply, and a 2 MB JPEG inside it would make every journey write
/// carry every photo. [path] is the display file and [originalPath] is the
/// untouched source for re-editing.
///
/// [latitude]/[longitude] are recorded only when the app already had a fix —
/// asking for location permission merely to take a photo of a charger would be
/// a prompt the user did not ask for. [capturedAt] is when the pick happened.
class LocalPhoto {
  const LocalPhoto({
    required this.path,
    this.originalPath,
    this.crop,
    this.latitude,
    this.longitude,
    this.capturedAt,
  });

  /// Absolute path of the copy [PhotoStore] made. The picker's own file is
  /// left alone, so this always points inside the app's photo folder.
  final String path;
  final String? originalPath;
  final CropSpec? crop;
  final double? latitude;
  final double? longitude;
  final DateTime? capturedAt;

  bool get isValid => path.trim().isNotEmpty;

  Map<String, dynamic> toJson() {
    return {
      'path': path,
      'originalPath': ?originalPath,
      if (crop != null) 'crop': crop!.toJson(),
      if (latitude != null) 'latitude': latitude,
      if (longitude != null) 'longitude': longitude,
      if (capturedAt != null) 'capturedAt': capturedAt!.toIso8601String(),
    };
  }

  factory LocalPhoto.fromJson(Map<String, dynamic> json) {
    return LocalPhoto(
      path: json['path']?.toString() ?? '',
      originalPath: switch (json['originalPath']) {
        final String path when path.trim().isNotEmpty => path,
        _ => null,
      },
      crop: CropSpec.fromJsonOrNull(json['crop']),
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
      capturedAt: json['capturedAt'] == null
          ? null
          : DateTime.tryParse(json['capturedAt'].toString()),
    );
  }

  /// Reads a nested photo map, or null when it is missing, malformed or has no
  /// path.
  ///
  /// Every record written before this field existed has no key at all, and a
  /// record hand-edited into nonsense must read as "no photo" rather than
  /// making the trip fail to load.
  static LocalPhoto? fromJsonOrNull(Object? raw) {
    if (raw is! Map) return null;
    final photo = LocalPhoto.fromJson(Map<String, dynamic>.from(raw));
    return photo.isValid ? photo : null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LocalPhoto &&
          other.path == path &&
          other.originalPath == originalPath &&
          other.crop == crop &&
          other.latitude == latitude &&
          other.longitude == longitude &&
          other.capturedAt == capturedAt;

  @override
  int get hashCode =>
      Object.hash(path, originalPath, crop, latitude, longitude, capturedAt);

  @override
  String toString() => 'LocalPhoto($path)';
}
