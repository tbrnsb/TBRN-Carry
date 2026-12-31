import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/services/appearance_setup_store.dart';

/// The one-time appearance setup's gate: a fresh install sees it once, anyone
/// who has ever saved a palette (or answered it before) does not.
void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('a fresh install should show the setup', () async {
    expect(await AppearanceSetupStore().shouldShow(), isTrue);
  });

  test('the seen marker closes the gate permanently', () async {
    final store = AppearanceSetupStore();
    await store.markSeen();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('appearance_setup_seen'), isTrue);
    expect(await store.shouldShow(), isFalse);
  });

  test('a saved palette name means the install is not fresh', () async {
    SharedPreferences.setMockInitialValues({'theme_palette_name': 'gruvbox'});
    expect(await AppearanceSetupStore().shouldShow(), isFalse);
  });

  test(
    'the legacy palette index also means the install is not fresh',
    () async {
      SharedPreferences.setMockInitialValues({'theme_palette': 3});
      expect(await AppearanceSetupStore().shouldShow(), isFalse);
    },
  );

  test('the seen marker wins even when no palette was saved', () async {
    SharedPreferences.setMockInitialValues({'appearance_setup_seen': true});
    expect(await AppearanceSetupStore().shouldShow(), isFalse);
  });
}
