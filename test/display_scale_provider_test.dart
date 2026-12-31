import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/providers/settings_provider.dart';

/// The display scale is a persisted double read before the first frame, so
/// these tests care about three failures that a live device would hide: a
/// corrupt stored value crashing launch, an unsnapped value leaving the UI at a
/// scale the slider cannot show, and a clamp that lets the app become unusable.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const key = 'display_scale';

  Future<SettingsProvider> loadedWith(Map<String, Object> stored) async {
    SharedPreferences.setMockInitialValues(stored);
    final provider = SettingsProvider();
    await provider.load();
    return provider;
  }

  test('defaults to 1.0 when nothing is stored', () async {
    final provider = await loadedWith({});
    expect(provider.displayScale, 1.0);
  });

  test('a set value is persisted and read back', () async {
    final provider = await loadedWith({});
    await provider.setDisplayScale(1.5);

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(key), 1.5);

    final reloaded = await loadedWith({key: 1.25});
    expect(reloaded.displayScale, 1.25);
  });

  test('clamps to the slider ends', () async {
    final provider = await loadedWith({});

    await provider.setDisplayScale(0.1);
    expect(provider.displayScale, SettingsProvider.minDisplayScale);

    await provider.setDisplayScale(9);
    expect(provider.displayScale, SettingsProvider.maxDisplayScale);
  });

  test('snaps to 0.25 steps, persisting the snapped value', () async {
    final provider = await loadedWith({});
    final cases = <double, double>{
      0.6: 0.5,
      0.7: 0.75,
      0.9: 1.0,
      1.1: 1.0,
      1.4: 1.5,
      1.3: 1.25,
    };

    for (final entry in cases.entries) {
      await provider.setDisplayScale(entry.key);
      expect(
        provider.displayScale,
        entry.value,
        reason: '${entry.key} should snap to ${entry.value}',
      );
    }

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(key), 1.25);
  });

  test('an unchanged value is ignored, with no notification', () async {
    final provider = await loadedWith({});
    var notifications = 0;
    provider.addListener(() => notifications++);

    // 1.0 is the default, and 0.99 snaps back to it: both are "no change".
    await provider.setDisplayScale(1.0);
    await provider.setDisplayScale(0.99);

    expect(notifications, 0);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble(key), isNull);
  });

  test('corrupt stored values fall back to 1.0', () async {
    for (final bad in <Object>['large', true, double.nan, double.infinity]) {
      final provider = await loadedWith({key: bad});
      expect(
        provider.displayScale,
        1.0,
        reason: 'stored $bad must not crash launch or leave a broken scale',
      );
    }
  });

  test('an out-of-range stored value is clamped and stepped', () async {
    final provider = await loadedWith({key: 99.0});
    expect(provider.displayScale, SettingsProvider.maxDisplayScale);

    final low = await loadedWith({key: 0.01});
    expect(low.displayScale, SettingsProvider.minDisplayScale);
  });
}
