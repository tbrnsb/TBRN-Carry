import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _res = 'android/app/src/main/res';
const _native = 'android/app/src/main/kotlin/com/tbrnsb/daily_companion';

String _read(String path) => File(path).readAsStringSync();

void main() {
  const kinds = {
    'overview': 2,
    'money': 2,
    'graph': 4,
    'nudge': 2,
    'journey': 2,
    'budget': 2,
    'commute': 2,
  };
  for (final kind in kinds.entries) {
    test('${kind.key} allows resizing below two cells on both axes', () {
      final xml = _read('$_res/xml/tbrn_${kind.key}_widget_info.xml');
      String? attr(String name) =>
          RegExp('android:$name="([^"]+)"').firstMatch(xml)?.group(1);
      expect(attr('targetCellWidth'), '${kind.value}');
      expect(attr('targetCellHeight'), '2');
      expect(attr('resizeMode'), 'horizontal|vertical');
      expect(attr('minResizeWidth'), '40dp');
      expect(attr('minResizeHeight'), '40dp');
      expect(attr('initialLayout'), '@layout/tbrn_widget_v7_initial');
      final provider = '${kind.key[0].toUpperCase()}${kind.key.substring(1)}';
      expect(
        _read('$_native/Tbrn${provider}WidgetProvider.kt'),
        contains('WidgetV7Provider(WidgetV7Kind.${kind.key.toUpperCase()})'),
      );
    });
  }

  test(
    'RemoteViews primitives use supported view classes and theme resources',
    () {
      final files = Directory('$_res/layout')
          .listSync()
          .whereType<File>()
          .where((file) => file.path.contains('tbrn_widget_v7'))
          .toList();
      expect(files, hasLength(7));
      for (final file in files) {
        final xml = file.readAsStringSync();
        final elements = RegExp(r'<([A-Z][a-zA-Z]+)\s').allMatches(xml);
        for (final element in elements) {
          expect(
            element.group(1),
            isIn(['FrameLayout', 'TextView', 'ImageView']),
            reason: file.path,
          );
        }
        expect(RegExp(r'"#[0-9A-Fa-f]{6,8}"').hasMatch(xml), isFalse);
      }
      expect(File('$_res/font/widget_bricolage.ttf').existsSync(), isTrue);
    },
  );

  test(
    'native lifecycle consumes exact host sizes and can redraw on resize',
    () {
      final provider = _read('$_native/WidgetV7Provider.kt');
      final sizing = _read('$_native/WidgetV7Data.kt');
      expect(provider, contains('onAppWidgetOptionsChanged'));
      expect(provider, contains('RemoteViews(boards)'));
      expect(provider, contains('manager.updateAppWidget'));
      expect(sizing, contains('OPTION_APPWIDGET_SIZES'));
      expect(sizing, contains('OPTION_APPWIDGET_MIN_WIDTH'));
      expect(sizing, contains('OPTION_APPWIDGET_MAX_HEIGHT'));
    },
  );

  test(
    'RemoteViews are rebuilt without retaining previous text or chart layers',
    () {
      final layout = _read('$_native/WidgetV7Layout.kt');
      expect(layout, contains('removeAllViews'));
      expect(layout, contains('setOnClickPendingIntent'));
      expect(layout, contains('setTextViewText'));
    },
  );
}
