// Review artifacts for G5: the gallery at each placed size.
//
//   flutter test test/design3_widget_sizes_shot_test.dart --run-skipped \
//     --dart-define=SHOT_DIR=screenshots/design3-critique3/screens
//
// One gallery, three selected sizes, at 1x and 1.6x. The switcher is tapped in
// each run, so the evidence is the real screen, not five detached widgets.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/settings/widgets_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/widget_preview.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const String _outDir = String.fromEnvironment(
  'SHOT_DIR',
  defaultValue: 'screenshots/design3-critique3/screens',
);

typedef _World = ({
  TransactionProvider transactions,
  SettingsProvider settings,
});

Future<_World> _seed(WidgetTester tester) async {
  return (await tester.runAsync(() async {
    await StorageService().clear();
    final transactions = TransactionProvider();
    await transactions.initialize();
    final settings = SettingsProvider();
    await settings.load();
    final today = DateTime.now();
    await transactions.addTransaction(
      Income(
        id: 'pay',
        amount: 24000,
        category: 'salary',
        description: 'Monthly pay',
        date: DateTime(today.year, today.month, 1),
      ),
    );
    for (final row in [
      Expense(
        id: 'food',
        amount: 1720,
        category: ExpenseCategory.food,
        description: 'Market lunch',
        date: DateTime(today.year, today.month, 2, 12),
      ),
      Expense(
        id: 'travel',
        amount: 980,
        category: ExpenseCategory.travel,
        description: 'Bus and tea',
        date: DateTime(today.year, today.month, 5, 9),
      ),
      Expense(
        id: 'snacks',
        amount: 240,
        category: ExpenseCategory.food,
        description: 'Roadside snacks',
        date: DateTime(today.year, today.month, 7, 15),
      ),
    ]) {
      await transactions.addTransaction(row);
    }
    await transactions.loadTransactionsForMonth(today.year, today.month);
    return (transactions: transactions, settings: settings);
  }))!;
}

Widget _shell(_World world, GlobalKey key, double scale) => RepaintBoundary(
  key: key,
  child: MultiProvider(
    providers: [
      ChangeNotifierProvider<TransactionProvider>.value(
        value: world.transactions,
      ),
      ChangeNotifierProvider<SettingsProvider>.value(value: world.settings),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.forVariant(AppPalette.solitude, ThemeVariant.dark),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: const WidgetsScreen(),
    ),
  ),
);

Future<void> _settle(WidgetTester tester, {int frames = 14}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String name,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  late ui.Image image;
  late ByteData? bytes;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: 1.0);
    bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  });
  final file = File('$_outDir/$name.png');
  file.parent.createSync(recursive: true);
  file.writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
}

void main() {
  setUpAll(() async {
    await initTestStorage();
    final bricolage = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await bricolage.load();
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  for (final (name, scale) in [('1x', 1.0), ('1p6x', 1.6)]) {
    testWidgets('write the gallery at every size, $name', (tester) async {
      usePhoneLayout(tester, const Size(412, 2400));
      final world = await _seed(tester);
      final key = GlobalKey();
      await tester.pumpWidget(_shell(world, key, scale));
      await _settle(tester);

      for (final size in [
        WidgetMiniatureSize.twoByTwo,
        WidgetMiniatureSize.fourByTwo,
        WidgetMiniatureSize.fourByFour,
      ]) {
        tester
            .widget<DropdownMenu<WidgetMiniatureSize>>(
              find.byType(DropdownMenu<WidgetMiniatureSize>),
            )
            .onSelected!(size);
        await _settle(tester);
        // The switcher sits at the top; every capture is the whole page from
        // its first row, so the five previews share one scroll position.
        await _capture(
          tester,
          key,
          'gallery-${size.label.replaceAll('×', 'x')}-$name',
        );
        expect(tester.takeException(), isNull);
      }
    }, skip: true);
  }
}
