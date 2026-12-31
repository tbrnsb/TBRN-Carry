import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models/place_link.dart';

typedef MapResponse = ({Uri? redirect, String? preview});

/// Resolve Google short links only after the person taps the link action.
/// Coordinate links never leave the phone. Ignore tracking parameters and
/// never follow redirects through a consent screen or an unrelated host.
class PlaceLinkResolver {
  const PlaceLinkResolver({this.fetch});

  final Future<MapResponse> Function(Uri url)? fetch;

  static bool _allowed(Uri uri) =>
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      !uri.hasPort &&
      uri.userInfo.isEmpty;

  static Uri? shortLink(String input) {
    final url = PlaceLinkParser.uri(input);
    if (url == null || !_allowed(url)) return null;
    final valid = switch (url.host) {
      'maps.app.goo.gl' => RegExp(r'^/[A-Za-z0-9_-]+/?$').hasMatch(url.path),
      'goo.gl' => RegExp(r'^/maps/[A-Za-z0-9_-]+/?$').hasMatch(url.path),
      _ => false,
    };
    return valid ? Uri.https(url.host, url.path) : null;
  }

  static bool _isMap(Uri url) {
    if (!_allowed(url)) return false;
    final mapsPath = url.path == '/maps' || url.path.startsWith('/maps/');
    return switch (url.host) {
      'www.google.com' || 'google.com' => mapsPath,
      'maps.google.com' => mapsPath || url.path == '/' || url.path.isEmpty,
      _ => false,
    };
  }

  Future<PlaceLink?> resolve(String input) async {
    final local = PlaceLinkParser.parse(input);
    if (local != null) return local;
    final start = shortLink(input);
    if (start == null) return null;
    final client = fetch == null
        ? (HttpClient()..connectionTimeout = const Duration(seconds: 4))
        : null;
    try {
      return await _follow(
        start,
        fetch ?? (url) => _read(client!, url),
      ).timeout(const Duration(seconds: 8));
    } on Exception {
      return null;
    } finally {
      client?.close(force: true);
    }
  }

  static Future<PlaceLink?> _follow(
    Uri url,
    Future<MapResponse> Function(Uri url) request,
  ) async {
    final seen = <Uri>{};
    while (seen.length < 4 && seen.add(url)) {
      final response = await request(url);
      final next = response.redirect;
      if (next == null) return _parsePreview(response.preview);
      final short = shortLink(next.toString());
      if (short != null) {
        url = short;
        continue;
      }
      if (!_isMap(next)) return null;
      final pin = PlaceLinkParser.parse(next.toString());
      if (pin != null) return pin;
      // A place ID can redirect to a page containing a static map preview.
      url = next.replace(scheme: 'https');
    }
    return null;
  }

  static Future<MapResponse> _read(HttpClient client, Uri url) async {
    final request = await client.getUrl(url);
    request.followRedirects = false;
    final response = await request.close();
    final location = response.headers.value(HttpHeaders.locationHeader);
    if (response.isRedirect && location != null) {
      return (redirect: url.resolve(location), preview: null);
    }
    if (response.statusCode != HttpStatus.ok) {
      return (redirect: null, preview: null);
    }
    // Only read the head. Don't download map images or execute page scripts.
    const limit = 96 * 1024;
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length >= limit) {
        bytes.add(chunk.sublist(0, limit - bytes.length));
        break;
      }
      bytes.add(chunk);
    }
    return (
      redirect: null,
      preview: utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }

  static PlaceLink? _parsePreview(String? html) {
    if (html == null) return null;
    String? name;
    PlaceLink? point;
    for (final match in RegExp(
      r'<meta\s+[^>]*>',
      caseSensitive: false,
    ).allMatches(html)) {
      final tag = match[0]!;
      final content = RegExp(r'''content=(["'])(.*?)\1''')
          .firstMatch(tag)?[2]
          ?.replaceAll('&amp;', '&')
          .replaceAll('&#39;', "'")
          .replaceAll('&quot;', '"');
      if (content == null) continue;
      if (tag.contains('og:title') || tag.contains('itemprop="name"')) {
        name = content.split(' · ').first.trim();
      } else if (tag.contains('og:image') || tag.contains('itemprop="image"')) {
        final map = Uri.tryParse(content);
        if (map == null || !map.path.contains('staticmap')) continue;
        final marker = map.queryParameters['markers']?.split('|').last;
        point = PlaceLinkParser.parse(
          marker ?? map.queryParameters['center'] ?? '',
        );
      }
    }
    if (point == null) return null;
    return PlaceLink(
      latitude: point.latitude,
      longitude: point.longitude,
      name: name == 'Google Maps' ? null : name,
    );
  }
}
