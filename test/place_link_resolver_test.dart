import 'dart:io';

import 'package:daily_companion/services/place_link_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const target =
      'https://www.google.com/maps/place/Caf%C3%A9+%26+C%2B%2B/@28.1,83.0,18z/data=!3d28.25!4d83.91';
  for (final link in [
    'https://maps.app.goo.gl/AbC12?g_st=ic',
    'http://goo.gl/maps/AbC12',
    'goo.gl/maps/AbC12',
    'Look here\nhttps://goo.gl/maps/AbC12',
  ]) {
    test('resolve $link and prefer the actual pin to the camera', () async {
      final requested = <Uri>[];
      final resolver = PlaceLinkResolver(
        fetch: (uri) async {
          requested.add(uri);
          return (redirect: Uri.parse(target), preview: null);
        },
      );
      final pin = await resolver.resolve(link);
      expect(requested.single.scheme, 'https');
      expect(requested.single.query, isEmpty);
      expect(requested.single.pathSegments.last, 'AbC12');
      expect(pin?.name, 'Café & C++');
      expect(pin?.latitude, 28.25);
      expect(pin?.longitude, 83.91);
    });
  }

  test('no network for full URLs, coordinates or text', () async {
    final local = PlaceLinkResolver(fetch: (_) => fail('Unexpected request'));
    expect((await local.resolve(target))?.name, 'Café & C++');
    expect((await local.resolve('27, 85.123'))?.longitude, 85.123);
    expect(
      (await local.resolve('geo:0,0?q=-27.1%2C-85.2(North+gate)'))?.name,
      'North gate',
    );
    expect(
      (await local.resolve('https://maps.google.com/?q=27.7%2C85.4'))?.latitude,
      27.7,
    );
    expect(
      (await local.resolve(
        'https://www.google.com/maps/dir/?origin=28,80&destination=27,85',
      ))?.longitude,
      85,
    );
    expect(
      (await local.resolve(
        'https://www.google.com/maps/dir/28,80/27,85/@22,76,12z',
      ))?.longitude,
      85,
    );
    expect(
      (await local.resolve(
        'https://www.google.com/maps/place/27.1%2C85.3/@29,84,14z',
      ))?.latitude,
      27.1,
    );
    expect(await local.resolve('geo:0,0?q=Text'), isNull);
    expect(await local.resolve('https://maps.google.com/?q=%FF'), isNull);
    expect(
      await local.resolve('https://www.google.com/maps/place/%FF'),
      isNull,
    );
    expect(
      await local.resolve(
        'https://www.google.com/maps/place/Park/@27.2,85.9,16z/data=!3d100!4d180',
      ),
      isNull,
    );
    expect(await local.resolve('1245.2, 30.5'), isNull);
    expect(await local.resolve('Here is a place'), isNull);
  });

  test(
    'rejects unexpected hosts, ports, credentials and paths without network',
    () async {
      final local = PlaceLinkResolver(fetch: (_) => fail('Unexpected request'));
      for (final link in [
        'https://goo.gl/files/example',
        'https://goo.gl/maps/first/second',
        'https://maps.app.goo.gl.not-google.invalid/example',
        'https://maps.app.goo.gl@example.invalid/test',
        'https://someone@maps.app.goo.gl/test',
        'https://maps.app.goo.gl:8900/test',
        'file:///tmp/maps',
      ]) {
        expect(await local.resolve(link), isNull, reason: link);
      }
    },
  );

  for (final redirect in [
    'https://maps.app.goo.gl/loop',
    'https://www.google.com/search?q=foo',
    'https://www.google.com/maps/../search',
    'https://not-google.invalid/maps/place/@27.7,85.4,13z',
    'https://www.google.com:9012/maps/place/Cafe',
    'http://localhost/maps',
  ]) {
    test('never follows $redirect', () async {
      var requests = 0;
      final resolver = PlaceLinkResolver(
        fetch: (_) async {
          requests++;
          return (redirect: Uri.parse(redirect), preview: null);
        },
      );
      expect(await resolver.resolve('https://maps.app.goo.gl/loop'), isNull);
      expect(requests, 1);
    });
  }

  test(
    'supports chained links and ID-only map redirects via public metadata',
    () async {
      var calls = 0;
      final resolver = PlaceLinkResolver(
        fetch: (uri) async {
          calls++;
          if (uri.host == 'goo.gl') {
            return (
              redirect: Uri.parse('https://maps.app.goo.gl/PIN'),
              preview: null,
            );
          }
          if (uri.host == 'maps.app.goo.gl') {
            return (
              redirect: Uri.parse('https://maps.google.com/?cid=123'),
              preview: null,
            );
          }
          return (
            redirect: null,
            preview:
                '<meta property="og:title" content="Rita\'s Books &amp; Tea · Kathmandu">'
                '<meta property="og:image" content="https://maps.googleapis.com/maps/api/staticmap?center=27,85&amp;markers=color:red%7C27.7%2C85.4">',
          );
        },
      );
      final pin = await resolver.resolve('goo.gl/maps/abc');
      expect(calls, 3);
      expect(pin?.name, "Rita's Books & Tea");
      expect(pin?.latitude, 27.7);
      expect(pin?.longitude, 85.4);
    },
  );

  test('offline expansion fails cleanly', () async {
    final resolver = PlaceLinkResolver(
      fetch: (_) async => throw const SocketException('Offline'),
    );
    expect(await resolver.resolve('goo.gl/maps/abc'), isNull);
  });
}
