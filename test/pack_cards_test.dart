import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/widgets.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

const _tall = Size(412, 2600);

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(
  ChecklistProvider checklists,
  JourneyProvider journeys, {
  AppPalette palette = AppPalette.solitude,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
      ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
      ChangeNotifierProvider<LocationProvider>(
        create: (_) => LocationProvider(),
      ),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkFor(palette),
      home: const ChecklistsScreen(),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Future<(ChecklistProvider, JourneyProvider)> seedSeven(
    WidgetTester tester,
  ) async {
    return (await tester.runAsync(() async {
      final checklists = ChecklistProvider();
      final journeys = JourneyProvider();
      await checklists.initialize();
      await journeys.initialize();
      await journeys.addJourney(
        Journey(
          id: 'trip-1',
          origin: 'Kathmandu',
          destination: 'Pokhara',
          startTime: DateTime(2026, 11, 16),
        ),
      );

      // Seven packs: five with work left, two finished.
      for (var i = 1; i <= 7; i++) {
        final id = 'pack-$i';
        await checklists.addChecklist(
          Checklist(id: id, name: 'Pack $i', description: ''),
        );
        await checklists.addItemByName(id, 'Item A');
        await checklists.addItemByName(id, 'Item B');
        if (i >= 6) {
          final pack = checklists.regularChecklists.firstWhere(
            (c) => c.id == id,
          );
          for (final item in pack.items) {
            await checklists.toggleItem(item.id);
          }
        } else if (i.isEven) {
          final pack = checklists.regularChecklists.firstWhere(
            (c) => c.id == id,
          );
          await checklists.toggleItem(pack.items.first.id);
        }
      }
      return (checklists, journeys);
    }))!;
  }

  testWidgets('seven packs: one featured, four compact and two finished', (
    tester,
  ) async {
    usePhoneLayout(tester, _tall);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    // Unfinished first, and exactly the five.
    for (var i = 1; i <= 5; i++) {
      expect(find.text('Pack $i'), findsOneWidget);
      final card = find.ancestor(
        of: find.text('Pack $i'),
        matching: find.byType(AppCard),
      );
      expect(card, findsOneWidget);
      expect(
        tester.getSize(card).height,
        i == 1 ? greaterThan(180) : lessThan(128),
      );
    }

    // Finished packs are folded behind their count.
    expect(find.text('Done (2)'), findsOneWidget);
    expect(find.text('Pack 6'), findsNothing);
    expect(find.text('Pack 7'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('pack-done-header')));
    await settleUi(tester);

    expect(find.text('Pack 6'), findsOneWidget);
    expect(find.text('Pack 7'), findsOneWidget);
    // All seven are on the list, in one ordering: unfinished then done.
    expect(
      tester.getTopLeft(find.text('Pack 6')).dy,
      greaterThan(tester.getTopLeft(find.text('Pack 5')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the featured pack, Done row and add action use the theme', (
    tester,
  ) async {
    usePhoneLayout(tester, _tall);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);
    await tester.runAsync(() => checklists.saveAsPreset('pack-1'));

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    final roles = DesignRoles.of(
      tester.element(find.byKey(const ValueKey('pack-progress-pack-1'))),
    );

    final title = tester.widget<Text>(find.text('Pack 1').first);
    expect(title.style?.fontSize, 28);
    expect(find.byKey(const ValueKey('pack-remaining-pack-1')), findsOneWidget);
    final count = tester.widget<Text>(
      find.byKey(const ValueKey('pack-count-pack-1')),
    );
    expect(count.maxLines, 1);

    final bar = tester.widget<AppProgressBar>(
      find.byKey(const ValueKey('pack-progress-pack-1')),
    );
    expect(bar.minHeight, 4);
    expect(bar.color, roles.onPrimary);
    expect(bar.trackColor, roles.onPrimary.withValues(alpha: .30));

    // The overflow keeps a full 48dp target without making the card taller.
    final kebab = find.descendant(
      of: find
          .ancestor(
            of: find.text('Pack 1').first,
            matching: find.byType(AppCard),
          )
          .first,
      matching: find.byType(PopupMenuButton<String>),
    );
    expect(tester.getSize(kebab), const Size(48, 48));

    // The collapsed Done row is the board's 48dp hairline row.
    expect(
      tester.getSize(find.byKey(const ValueKey('pack-done-header'))).height,
      48,
    );
    expect(find.text('Your packs'), findsOneWidget);
    expect(find.text('Presets'), findsOneWidget);

    // The extended FAB is the 18-radius primary control.
    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(fab.backgroundColor, roles.primary);
    expect(
      fab.shape,
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    );
    expect(find.text('New pack'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'packing an item inline updates the count and reveals the next item',
    (tester) async {
      usePhoneLayout(tester, _tall);
      final (checklists, journeys) = await seedSeven(tester);
      addTearDown(checklists.dispose);
      addTearDown(journeys.dispose);
      await tester.runAsync(() => checklists.addItemByName('pack-1', 'Item C'));

      final pack = checklists.regularChecklists.firstWhere(
        (p) => p.id == 'pack-1',
      );
      final first = pack.roots.first;
      final tick = find.byKey(ValueKey('pack-quick-item-${first.id}'));
      await tester.pumpWidget(_app(checklists, journeys));
      await settleUi(tester);

      expect(tick, findsOneWidget);
      expect(find.text('Item C'), findsNothing);

      await tester.runAsync(() async {
        final updated = Completer<void>();
        void observe() {
          if (!updated.isCompleted) updated.complete();
        }

        checklists.addListener(observe);
        try {
          await tester.tap(tick);
          await updated.future.timeout(const Duration(seconds: 5));
        } finally {
          checklists.removeListener(observe);
        }
      });
      await settleUi(tester);

      expect(tick, findsNothing);
      expect(find.text('Item C'), findsOneWidget);
      expect(find.text('1/3 packed'), findsOneWidget);
      expect(find.byType(ChecklistDetailScreen), findsNothing);

      await tester.tap(find.byKey(const ValueKey('pack-open-pack-1')));
      await settleUi(tester);
      expect(find.byType(ChecklistDetailScreen), findsOneWidget);
      expect(
        tester
            .widget<Checkbox>(find.byKey(ValueKey('checkbox-${first.id}')))
            .value,
        isTrue,
      );
    },
  );

  testWidgets('Dot draws the New pack FAB as a pill', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);

    await tester.pumpWidget(
      _app(checklists, journeys, palette: AppPalette.dot),
    );
    await settleUi(tester);

    final fab = tester.widget<FloatingActionButton>(
      find.byType(FloatingActionButton),
    );
    expect(
      fab.shape,
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(
          AppTokens.of(tester.element(find.byType(ChecklistsScreen)))
              .controlRadius,
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a full list and a preset hold 360dp at 1.6x', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);
    await tester.runAsync(() => checklists.saveAsPreset('pack-1'));

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    expect(find.text('Pack 1'), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Presets'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await settleUi(tester);
    expect(find.text('Presets'), findsOneWidget);
    expect(find.text('Done (2)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the count aligns below the pack title', (tester) async {
    usePhoneLayout(tester, _tall);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    final title = tester.getRect(find.text('Pack 2'));
    final count = tester.getRect(
      find.byKey(const ValueKey('pack-count-pack-2')),
    );
    expect(count.top, greaterThan(title.bottom));
    expect(count.left, closeTo(title.left, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a linked pack shows the trip date, never the repeated title', (
    tester,
  ) async {
    usePhoneLayout(tester, _tall);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);

    await tester.runAsync(() async {
      // The pack's own name carries the trip. The second line is the trip's
      // DATE, the fact the name cannot carry, not "For Pokhara" a third time.
      await checklists.addChecklist(
        Checklist(
          id: 'pack-repeat',
          name: 'Pokhara',
          description: 'Packing list for Pokhara',
          journeyId: 'trip-1',
        ),
      );
    });

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    expect(find.text('Pokhara'), findsOneWidget);
    expect(find.text('For Pokhara'), findsNothing);
    final link = find.byKey(const ValueKey('pack-link-pack-repeat'));
    expect(link, findsOneWidget);
    expect(tester.widget<Text>(link).data, 'Nov 16');

    // A pack whose name says something ELSE also shows the date, because the
    // date is the fact that distinguishes same-name packs.
    await tester.runAsync(() async {
      await checklists.addChecklist(
        Checklist(
          id: 'pack-other',
          name: 'Weekend bag',
          description: '',
          journeyId: 'trip-1',
        ),
      );
    });
    await settleUi(tester);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('pack-link-pack-other')))
          .data,
      'Nov 16',
    );
    expect(find.text('For Pokhara'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('four same-name packs are told apart by the trip date', (
    tester,
  ) async {
    usePhoneLayout(tester, _tall);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);

    const ids = ['same-1', 'same-2', 'same-3', 'same-4'];
    await tester.runAsync(() async {
      for (final id in ids) {
        await checklists.addChecklist(
          Checklist(
            id: id,
            name: 'Pack for Riverside',
            description: 'Packing list for Riverside',
            journeyId: 'trip-1',
          ),
        );
      }
    });

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    // Four cards, four dates, and not one "For Riverside" line repeating the
    // name the card already carries.
    expect(find.text('Nov 16'), findsNWidgets(4));
    expect(find.text('For Riverside'), findsNothing);

    for (var i = 0; i < ids.length; i++) {
      final id = ids[i];
      final link = find.byKey(ValueKey('pack-link-$id'));
      expect(link, findsOneWidget);
      expect(tester.widget<Text>(link).data, 'Nov 16');
      // ONE second line, never a third: title row, bar and one meta line.
      final card = find
          .ancestor(
            of: find.text('Pack for Riverside'),
            matching: find.byType(AppCard),
          )
          .at(i);
      expect(find.descendant(of: card, matching: link), findsOneWidget);
      expect(
        tester.getRect(link).top,
        greaterThan(
          tester.getRect(find.byKey(ValueKey('pack-progress-$id'))).bottom,
        ),
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('the auto description goes even when the trip title moved on', (
    tester,
  ) async {
    usePhoneLayout(tester, _tall);
    final (checklists, journeys) = await seedSeven(tester);
    addTearDown(checklists.dispose);
    addTearDown(journeys.dispose);

    await tester.runAsync(() async {
      // THE CARD FROM THE REAL PHONE. The pack was made for a trip that now
      // reads "Home to Riverside", so the stored sentence "Packing list for
      // Riverside" no longer equals "packing list for" the linked title — and
      // matching the whole sentence let the app's own line back onto the card.
      await checklists.addChecklist(
        Checklist(
          id: 'pack-real',
          name: 'Pack for Riverside',
          description: 'Packing list for Riverside',
        ),
      );
      // A link that no longer resolves answers the same way: there is no title
      // to compare, and the sentence is still the app's, not the user's.
      await checklists.addChecklist(
        Checklist(
          id: 'pack-stale',
          name: 'Pack for Chitwan',
          description: 'packing list for chitwan',
          journeyId: 'trip-gone',
        ),
      );
      // A description the user TYPED keeps its line.
      await checklists.addChecklist(
        Checklist(
          id: 'pack-typed',
          name: 'Weekend bag',
          description: 'Sunscreen and a power bank',
        ),
      );
    });

    await tester.pumpWidget(_app(checklists, journeys));
    await settleUi(tester);

    expect(find.text('Pack for Riverside'), findsOneWidget);
    expect(find.text('Packing list for Riverside'), findsNothing);
    expect(find.text('packing list for chitwan'), findsNothing);
    expect(
      find.text('Sunscreen and a power bank'),
      findsOneWidget,
      reason: 'the prefix identifies the app-generated line, not the user',
    );

    for (final (name, id) in [
      ('Pack for Riverside', 'pack-real'),
      ('Pack for Chitwan', 'pack-stale'),
    ]) {
      expect(
        find.byKey(ValueKey('pack-link-$id')),
        findsNothing,
        reason: 'nothing left to say: the title, the count and the bar',
      );
      expect(
        tester
            .getSize(
              find
                  .ancestor(of: find.text(name), matching: find.byType(AppCard))
                  .first,
            )
            .height,
        inInclusiveRange(88, 152),
        reason: 'an empty pack does not reserve space for a description',
      );
    }
    expect(tester.takeException(), isNull);
  });
}
