import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Home-screen widget plumbing that the Dart side cannot see.
///
/// The providers are native receivers, so a wrong `android:name` or a snapshot
/// that is simply never written fails only on a real launcher. These read the
/// manifest and the native sources directly, which is the only way to catch it
/// in `flutter test`.

const _manifestPath = 'android/app/src/main/AndroidManifest.xml';
const _res = 'android/app/src/main/res';
const _kotlin = 'android/app/src/main/kotlin/com/tbrnsb/daily_companion';
const _package = 'com.tbrnsb.daily_companion.';

const _providers = <String>[
  'TbrnMoneyWidgetProvider',
  'TbrnOverviewWidgetProvider',
  'TbrnJourneyWidgetProvider',
  'TbrnNudgeWidgetProvider',
  'TbrnGraphWidgetProvider',
  'TbrnBudgetWidgetProvider',
  'TbrnCommuteWidgetProvider',
];

String _read(String path) => File(path).readAsStringSync();

Iterable<String> _blocks(String xml, String tag) =>
    RegExp('<$tag\\s[^>]*/>|<$tag\\s[^>]*>[\\s\\S]*?</$tag>')
        .allMatches(xml)
        .map((match) => match.group(0)!);

String? _attr(String block, String name) =>
    RegExp('android:$name="([^"]+)"').firstMatch(block)?.group(1);

void main() {
  final manifest = _read(_manifestPath);

  group('the manifest declares the widgets by their full class name', () {
    test('every appwidget receiver is fully qualified', () {
      final receivers = _blocks(
        manifest,
        'receiver',
      ).where((block) => block.contains('android.appwidget.provider')).toList();

      expect(
        receivers,
        hasLength(_providers.length),
        reason: 'one receiver per widget provider',
      );

      final names = receivers.map((block) => _attr(block, 'name')).toSet();
      expect(names, _providers.map((provider) => '$_package$provider').toSet());

      for (final block in receivers) {
        final name = _attr(block, 'name')!;
        expect(
          name,
          startsWith(_package),
          reason: '$name must not rely on the manifest package shorthand',
        );
        expect(name.substring(_package.length), isIn(_providers));
      }
    });

    test('no widget receiver uses the ".Tbrn" shorthand', () {
      // A dot-prefixed name resolves against the build's applicationId. That
      // works in this build and fails in any build that renames the package,
      // which is exactly what the owner asked to survive.
      expect(manifest, isNot(contains('".Tbrn')));
    });

    test('the graph StackView collection service is gone', () {
      final services = _blocks(
        manifest,
        'service',
      ).where((block) => block.contains('TbrnGraphWidgetService')).toList();

      expect(
        services,
        isEmpty,
        reason: 'the graph card binds one page directly, not a collection',
      );
    });
  });

  group('every provider info keeps a coloured preview image', () {
    for (final slug in const [
      'money',
      'overview',
      'journey',
      'nudge',
      'graph',
      'budget',
      'commute',
    ]) {
      test(
        'tbrn_${slug}_widget_info.xml keeps its layouts and coloured preview',
        () {
          final xml = _read('$_res/xml/tbrn_${slug}_widget_info.xml');
          expect(
            xml,
            contains('android:initialLayout="@layout/'),
            reason: 'the launcher needs an initial layout',
          );
          expect(
            xml,
            contains('android:previewImage="@drawable/widget_preview_'),
            reason:
                'the picker preview must be the coloured card, not a '
                'provider-less layout',
          );
          expect(
            xml,
            isNot(contains('android:previewLayout')),
            reason:
                'previewLayout cannot run the provider, so it renders without '
                'the theme colours',
          );
        },
      );
    }
  });

  test(
    'every provider publishes an empty v7 card before the first snapshot',
    () {
      final source = _read('$_kotlin/WidgetV7Provider.kt');
      expect(source, contains('?: JSONObject()'));
      expect(source, contains('manager.updateAppWidget'));
      expect(
        File('$_res/layout/tbrn_widget_v7_initial.xml').existsSync(),
        isTrue,
      );
    },
  );
}
