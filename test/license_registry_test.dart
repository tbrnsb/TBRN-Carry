import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/main.dart' show registerBundledLicenses;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled Bricolage OFL is registered', () async {
    LicenseRegistry.reset();
    registerBundledLicenses();

    final entries = await LicenseRegistry.licenses
        .where((entry) => entry.packages.contains('Bricolage Grotesque'))
        .toList();
    expect(entries, hasLength(1));

    final paragraphs = entries.single.paragraphs.toList();
    final text = paragraphs.map((paragraph) => paragraph.text).join('\n');
    expect(text, contains('SIL OPEN FONT LICENSE'));
    expect(text, contains('Bricolage Grotesque'));
  });

  test('the bundled Doto OFL is registered', () async {
    LicenseRegistry.reset();
    registerBundledLicenses();

    final entries = await LicenseRegistry.licenses
        .where((entry) => entry.packages.contains('Doto'))
        .toList();
    expect(entries, hasLength(1));

    final paragraphs = entries.single.paragraphs.toList();
    final text = paragraphs.map((paragraph) => paragraph.text).join('\n');
    expect(text, contains('SIL OPEN FONT LICENSE'));
    expect(text, contains('Doto'));
  });
}
