import 'package:flutter/material.dart';

/// The icons a saved place can carry.
///
/// Stored on [Location.icon] as the key, never as a code point, so a record
/// written by this build still resolves if the font changes, and a record with
/// no icon still loads (every getter here falls back to a plain pin).
class PlaceIcons {
  PlaceIcons._();

  static const Map<String, IconData> catalogue = {
    'pin': Icons.place_rounded,
    'home': Icons.home_rounded,
    'work': Icons.work_rounded,
    'hotel': Icons.hotel_rounded,
    'restaurant': Icons.restaurant_rounded,
    'cafe': Icons.local_cafe_rounded,
    'bar': Icons.local_bar_rounded,
    'mountain': Icons.terrain_rounded,
    'trail': Icons.hiking_rounded,
    'water': Icons.water_rounded,
    'beach': Icons.beach_access_rounded,
    'park': Icons.park_rounded,
    'train': Icons.train_rounded,
    'plane': Icons.flight_rounded,
    'car': Icons.directions_car_rounded,
    'shop': Icons.shopping_bag_rounded,
    'market': Icons.storefront_rounded,
    'hospital': Icons.local_hospital_rounded,
    'pharmacy': Icons.medication_rounded,
    'school': Icons.school_rounded,
    'gym': Icons.fitness_center_rounded,
    'bank': Icons.account_balance_rounded,
    'post': Icons.local_post_office_rounded,
    'fuel': Icons.local_gas_station_rounded,
    'camp': Icons.cabin_rounded,
    'star': Icons.star_rounded,
    'flag': Icons.flag_rounded,
    'home outline': Icons.home_outlined,
    'cottage': Icons.cottage_rounded,
    'house': Icons.house_outlined,
    'apartment': Icons.apartment_rounded,
    'office': Icons.business_rounded,
    'work outline': Icons.work_outline_rounded,
    'pin outline': Icons.location_on_outlined,
    'flag outline': Icons.flag_outlined,
    'star outline': Icons.star_outline_rounded,
    'favorite': Icons.favorite_rounded,
    'favorite outline': Icons.favorite_border_rounded,
    'coffee': Icons.coffee_outlined,
    'bakery': Icons.bakery_dining_outlined,
    'dining': Icons.restaurant_menu_rounded,
    'pizza': Icons.local_pizza_outlined,
    'store': Icons.store_mall_directory_rounded,
    'scooter': Icons.two_wheeler_rounded,
    'bike': Icons.pedal_bike_rounded,
    'bus': Icons.directions_bus_rounded,
    'train station': Icons.train_outlined,
    'parking': Icons.local_parking_rounded,
    'charging': Icons.ev_station_rounded,
    'university': Icons.school_outlined,
    'library': Icons.local_library_outlined,
    'museum': Icons.museum_outlined,
    'temple': Icons.temple_hindu_rounded,
    'monastery': Icons.temple_buddhist_rounded,
    'cinema': Icons.movie_outlined,
    'forest': Icons.forest_rounded,
    'hills': Icons.landscape_outlined,
    'garden': Icons.yard_outlined,
    'lake': Icons.waves_rounded,
    'tent': Icons.holiday_village_rounded,
    'stadium': Icons.stadium_outlined,
    'football': Icons.sports_soccer_rounded,
    'clinic': Icons.medical_services_outlined,
  };

  /// The icon for [key], or a plain pin.
  ///
  /// A missing or unrecognised key is normal, not an error: every record
  /// written before icons existed has none, and the key set can gain values
  /// this build does not know about.
  static IconData resolve(String? key) {
    if (key == null) return Icons.place_rounded;
    return catalogue[key] ?? Icons.place_rounded;
  }

  static String get defaultKey => 'pin';

  static List<String> get keys => catalogue.keys.toList();
}

/// A coordinate pair pulled out of a pasted link.
class PlaceLink {
  const PlaceLink({required this.latitude, required this.longitude, this.name});

  final double latitude;
  final double longitude;

  /// The place name, when the link carried one.
  final String? name;
}

/// Parse offline first. A Maps URL can contain both the camera centre and a
/// pin a few streets away. Only use the camera as a last resort.
class PlaceLinkParser {
  PlaceLinkParser._();

  static const _number = r'(-?\d{1,3}(?:\.\d+)?)';
  static final _pair = RegExp(
    '^$_number\\s*,\\s*$_number'
    r'(?:\s*\((.+)\))?$',
  );
  static final _camera = RegExp(
    '@$_number,$_number'
    r'(?=,|/|$)',
  );
  static final _pin = RegExp(
    '!3d$_number!4d$_number'
    r'(?=!|/|$)',
  );
  static final _waypoint = RegExp(
    '!2d$_number!3d$_number'
    r'(?=!|/|$)',
  );

  static PlaceLink? _coordinate(
    Match match,
    String? label, {
    bool reverse = false,
  }) {
    final lat = double.parse(match[reverse ? 2 : 1]!);
    final lng = double.parse(match[reverse ? 1 : 2]!);
    if (lat.abs() > 90 || lng.abs() > 180) return null;
    final name = label?.replaceAll(RegExp(r'\s+'), ' ').trim();
    return PlaceLink(
      latitude: lat,
      longitude: lng,
      name:
          name == null ||
              name.isEmpty ||
              _pair.hasMatch(name) ||
              name.startsWith('@') ||
              name.startsWith('data=')
          ? null
          : name,
    );
  }

  /// Accept shared text with a URL on its own line and URLs without a scheme.
  static Uri? uri(String input) {
    final raw = input.trim();
    if (raw.isEmpty || raw.length > 8192) return null;
    if (raw.startsWith('geo:')) return Uri.tryParse(raw);
    final link = RegExp(
      r'https?://[^\s]+',
      caseSensitive: false,
    ).firstMatch(raw);
    return Uri.tryParse(link?[0] ?? 'https://$raw');
  }

  static PlaceLink? parse(String input) {
    final raw = input.trim();
    if (raw.isEmpty || raw.length > 8192) return null;
    final bare = _pair.firstMatch(raw);
    if (bare != null) return _coordinate(bare, bare[3]);
    final url = uri(raw);
    if (url == null) return null;
    try {
      final query = url.queryParameters;
      for (final key in ['destination', 'daddr', 'query', 'q']) {
        final pair = _pair.firstMatch(query[key]?.trim() ?? '');
        if (pair != null) return _coordinate(pair, pair[3]);
      }
      if (url.scheme == 'geo') {
        final pair = _pair.firstMatch(url.path.split(';').first);
        // geo:0,0?q=Name is a text search without a pin.
        if (pair == null || (url.path == '0,0' && query.containsKey('q'))) {
          return null;
        }
        return _coordinate(pair, pair[3] ?? query['q']);
      }
      final segments = url.path
          .split('/')
          .map(Uri.decodeQueryComponent)
          .toList();
      final place = segments.indexWhere((s) => s == 'place' || s == 'search');
      final label = place != -1 && place + 1 < segments.length
          ? segments[place + 1]
          : null;
      final path = segments.join('/');
      final data = '$path/${query['data'] ?? ''}';
      final pin = _pin.allMatches(data).lastOrNull;
      if (pin != null) return _coordinate(pin, label);
      final waypoint = _waypoint.allMatches(data).lastOrNull;
      if (waypoint != null) return _coordinate(waypoint, label);
      if (label != null) {
        final namedPair = _pair.firstMatch(label);
        if (namedPair != null) return _coordinate(namedPair, namedPair[3]);
      }
      // Never treat a route's origin or centre as its destination.
      final dir = segments.indexOf('dir');
      if (dir >= 0) {
        final stops = segments
            .skip(dir + 1)
            .takeWhile((s) => !s.startsWith('@') && !s.startsWith('data='))
            .where((s) => s.isNotEmpty);
        final end = _pair.firstMatch(stops.lastOrNull ?? '');
        return end == null ? null : _coordinate(end, end[3]);
      }
      for (final key in ['ll', 'center']) {
        final pair = _pair.firstMatch(query[key] ?? '');
        if (pair != null) return _coordinate(pair, label ?? query['q']);
      }
      final camera = _camera.firstMatch(path);
      return camera == null ? null : _coordinate(camera, label);
    } on FormatException {
      // Malformed URL escapes must leave the current form untouched.
      return null;
    }
  }

  static bool looksLikeALink(String input) =>
      input.trim().startsWith(
        RegExp(r'(?:https?://|geo:)', caseSensitive: false),
      ) ||
      input.contains(RegExp(r'[0-9]\.[0-9]'));
}
