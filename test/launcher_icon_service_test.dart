import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/services/launcher_icon_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(LauncherIconService.channelName);
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('payload', () {
    test('sends the four icon facts to setLauncherIcon', () async {
      await LauncherIconService().sync(
        palette: AppPalette.gruvbox,
        followTheme: true,
        fixedPalette: AppPalette.gruvbox,
        mono: false,
      );

      expect(calls, hasLength(1));
      expect(calls.single.method, 'setLauncherIcon');
      expect(calls.single.arguments, {
        'palette': 'gruvbox',
        'followTheme': true,
        'fixedPalette': null,
        'mono': false,
      });
    });

    test(
      'uses the fixed palette when the icon does not follow the theme',
      () async {
        await LauncherIconService().sync(
          palette: AppPalette.gruvbox,
          followTheme: false,
          fixedPalette: AppPalette.dot,
          mono: false,
        );

        expect(calls.single.arguments, {
          'palette': 'dot',
          'followTheme': false,
          'fixedPalette': 'dot',
          'mono': false,
        });
      },
    );

    test(
      'falls back to the live palette when follow is off and none is fixed',
      () async {
        await LauncherIconService().sync(
          palette: AppPalette.catppuccin,
          followTheme: false,
          fixedPalette: null,
          mono: false,
        );

        expect(calls.single.arguments, {
          'palette': 'catppuccin',
          'followTheme': false,
          'fixedPalette': null,
          'mono': false,
        });
      },
    );

    test('carries the mono flag', () async {
      await LauncherIconService().sync(
        palette: AppPalette.solitude,
        followTheme: true,
        fixedPalette: AppPalette.solitude,
        mono: true,
      );

      expect(calls.single.arguments, {
        'palette': 'solitude',
        'followTheme': true,
        'fixedPalette': null,
        'mono': true,
      });
    });

    test('uses the enum name for every palette that has an icon', () async {
      final service = LauncherIconService();
      final iconPalettes = AppPalette.values
          .where((palette) => palette.hasLauncherIcon)
          .toList();
      for (final palette in iconPalettes) {
        await service.sync(
          palette: palette,
          followTheme: true,
          fixedPalette: palette,
          mono: false,
        );
        expect(calls.last.arguments['palette'], palette.name);
      }
      expect(calls, hasLength(iconPalettes.length));
    });

    test(
      'following Generic targets the last applied pack, never generic',
      () async {
        final service = LauncherIconService();
        await service.sync(
          palette: AppPalette.catppuccin,
          followTheme: true,
          fixedPalette: null,
          mono: false,
          lastAppliedPalette: AppPalette.catppuccin,
        );
        expect(calls, hasLength(1));

        await service.sync(
          palette: AppPalette.generic,
          followTheme: true,
          fixedPalette: null,
          mono: false,
          lastAppliedPalette: AppPalette.catppuccin,
        );
        expect(calls, hasLength(1), reason: 'the alias is already Catppuccin');
        expect(calls.single.arguments['palette'], 'catppuccin');
      },
    );

    test('a fresh install following Generic sends the Gruvbox alias', () async {
      await LauncherIconService().sync(
        palette: AppPalette.generic,
        followTheme: true,
        fixedPalette: null,
        mono: false,
        lastAppliedPalette: AppPalette.gruvbox,
      );
      expect(calls, hasLength(1));
      expect(calls.single.arguments['palette'], 'gruvbox');
    });

    test('switching Catppuccin to Generic keeps Catppuccin', () async {
      final service = LauncherIconService();
      await service.sync(
        palette: AppPalette.catppuccin,
        followTheme: true,
        fixedPalette: null,
        mono: false,
        lastAppliedPalette: AppPalette.catppuccin,
      );
      await service.sync(
        palette: AppPalette.generic,
        followTheme: true,
        fixedPalette: null,
        mono: false,
        lastAppliedPalette: AppPalette.catppuccin,
      );
      expect(calls, hasLength(1));
      expect(calls.single.arguments['palette'], 'catppuccin');
    });

    test('no sync ever asks for a generic alias', () async {
      for (final follow in [true, false]) {
        await LauncherIconService().sync(
          palette: AppPalette.generic,
          followTheme: follow,
          fixedPalette: null,
          mono: false,
          lastAppliedPalette: AppPalette.gruvbox,
        );
      }
      for (final call in calls) {
        expect(
          call.arguments['palette'],
          isNot('generic'),
          reason: 'there is no generic_* icon to point at',
        );
      }
    });

    test('a fixed icon still applies while the app theme is Generic', () async {
      await LauncherIconService().sync(
        palette: AppPalette.generic,
        followTheme: false,
        fixedPalette: AppPalette.dot,
        mono: false,
      );
      expect(calls.single.arguments, {
        'palette': 'dot',
        'followTheme': false,
        'fixedPalette': 'dot',
        'mono': false,
      });
    });
  });

  group('deduplication', () {
    test('sends once per identical tuple, not once per call', () async {
      final service = LauncherIconService();
      await service.sync(
        palette: AppPalette.catppuccin,
        followTheme: true,
        fixedPalette: AppPalette.catppuccin,
        mono: false,
      );
      await service.sync(
        palette: AppPalette.catppuccin,
        followTheme: true,
        fixedPalette: AppPalette.catppuccin,
        mono: false,
      );
      expect(calls, hasLength(1));

      // A mono flip is a real change even with the same palette.
      await service.sync(
        palette: AppPalette.catppuccin,
        followTheme: true,
        fixedPalette: AppPalette.catppuccin,
        mono: true,
      );
      expect(calls, hasLength(2));
      expect(calls.last.arguments['mono'], true);
    });

    test(
      'a fixed palette change while following the theme is not a send',
      () async {
        final service = LauncherIconService();
        await service.sync(
          palette: AppPalette.gruvbox,
          followTheme: true,
          fixedPalette: AppPalette.gruvbox,
          mono: false,
        );
        await service.sync(
          palette: AppPalette.gruvbox,
          followTheme: true,
          fixedPalette: AppPalette.dot,
          mono: false,
        );
        expect(calls, hasLength(1));
      },
    );

    test('turning follow off with a fixed palette is a send', () async {
      final service = LauncherIconService();
      await service.sync(
        palette: AppPalette.gruvbox,
        followTheme: true,
        fixedPalette: AppPalette.dot,
        mono: false,
      );
      await service.sync(
        palette: AppPalette.gruvbox,
        followTheme: false,
        fixedPalette: AppPalette.dot,
        mono: false,
      );
      expect(calls, hasLength(2));
      expect(calls.last.arguments['palette'], 'dot');
    });
  });

  group('errors are swallowed', () {
    test('MissingPluginException does not escape', () async {
      messenger.setMockMethodCallHandler(channel, null);

      await expectLater(
        LauncherIconService().sync(
          palette: AppPalette.solitude,
          followTheme: true,
          fixedPalette: AppPalette.solitude,
          mono: false,
        ),
        completes,
      );
    });

    test('PlatformException does not escape', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'DENIED');
      });

      await expectLater(
        LauncherIconService().sync(
          palette: AppPalette.solitude,
          followTheme: true,
          fixedPalette: AppPalette.solitude,
          mono: false,
        ),
        completes,
      );
    });

    test('a failed tuple is retried on the next sync', () async {
      var fail = true;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (fail) throw PlatformException(code: 'DENIED');
        return null;
      });

      final service = LauncherIconService();
      await service.sync(
        palette: AppPalette.catppuccin,
        followTheme: true,
        fixedPalette: AppPalette.catppuccin,
        mono: false,
      );
      expect(calls, hasLength(1));

      fail = false;
      await service.sync(
        palette: AppPalette.catppuccin,
        followTheme: true,
        fixedPalette: AppPalette.catppuccin,
        mono: false,
      );
      expect(calls, hasLength(2), reason: 'failure must not be cached');
    });
  });
}
