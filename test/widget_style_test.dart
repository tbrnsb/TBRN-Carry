import 'package:daily_companion/models/island.dart';
import 'package:daily_companion/models/widget_style.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/services/home_widget_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('all seven providers persist their own launcher options', () async {
    final settings = SettingsProvider();
    await settings.load();
    for (final card in LauncherCard.values) {
      await settings.setWidgetStyle(
        card,
        WidgetStyle(
          palette: AppPalette.values[card.index],
          hidden: card.index.isOdd,
          corners: WidgetCorners.values[card.index % 3],
        ),
      );
    }
    final other = SettingsProvider();
    await other.load();
    final styles = launcherStyles(other);
    for (final card in LauncherCard.values) {
      expect(other.widgetStyle(card).stored, settings.widgetStyle(card).stored);
      final json = styles[card.name] as Map;
      expect(json['hidden'], card.index.isOdd);
      expect(json['radius'], WidgetCorners.values[card.index % 3].radius);
      expect(
        (json['widgetPalette'] as Map)['text'],
        isNot((json['widgetPalette'] as Map)['surface']),
      );
    }
    expect(WidgetStyle.read(['unknown', 'broken', 'hidden']).stored, [
      'app',
      'soft',
      'hidden',
    ]);
  });
  testWidgets('the shelf saves a style without requesting a pin', (t) async {
    final settings = SettingsProvider();
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      ChangeNotifierProvider.value(
        value: settings,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: const WidgetsScreen(),
        ),
      ),
    );
    await t.tap(find.byKey(const ValueKey('shelf-overview')));
    await t.pumpAndSettle();
    for (final f in [
      find.byKey(const ValueKey('widget-theme')),
      find.text('Nord'),
      find.text('Round'),
      find.text('Hide money'),
      find.text('Save style'),
    ]) {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }
    expect(settings.widgetStyle(LauncherCard.overview).stored, [
      'nord',
      'round',
      'hidden',
    ]);
    expect(settings.widgetStyle(LauncherCard.budget).stored, [
      'app',
      'soft',
      'visible',
    ]);
    await settings.customTheme(
      DesignFile.parse(
        '{"version":1,"name":"Epic grade","light":"#006688","dark":"#CCAA88"}',
      ),
    );
    await settings.setPalette(AppPalette.solitude);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('shelf-money')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('widget-theme')));
    await t.pumpAndSettle();
    await t.tap(find.text('Epic grade'));
    await t.pumpAndSettle();
    for (final label in ['Illustrated style', 'Save style']) {
      final control = find.text(label);
      await t.ensureVisible(control);
      await t.pumpAndSettle();
      await t.tap(control);
      await t.pumpAndSettle();
    }
    expect(settings.widgetStyle(LauncherCard.money).illustrated, isTrue);
    expect(
      settings.widgetStyle(LauncherCard.money).imported?.name,
      'Epic grade',
    );
    expect((launcherStyles(settings)['money'] as Map)['illustrated'], isTrue);
    await t.tap(find.text('Hide amounts'));
    await t.pumpAndSettle();
    expect(find.text('Hidden'), findsWidgets);
    expect(find.text('Balance'), findsNothing);
  });
  testWidgets('all palettes at 160% text fit on a narrow screen', (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    for (final p in AppPalette.values) {
      for (final mode in [AppTheme.lightFor(p), AppTheme.darkFor(p)]) {
        await t.pumpWidget(
          MaterialApp(
            theme: mode,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(1.6),
              ),
              child: const WidgetsScreen(),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: p.name);
      }
    }
  });
}
