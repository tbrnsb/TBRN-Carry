import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/screens/journeys/journey_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

typedef _Providers = ({
  JourneyProvider journeys,
  ChecklistProvider checklists,
  LocationProvider locations,
  TransactionProvider transactions,
  SettingsProvider settings,
});

/// A real trip on disk, plus any checklists that are not linked to it yet.
Future<_Providers> _seed(
  WidgetTester tester, {
  List<Checklist> unlinked = const [],
  List<String> journeyItems = const [],
}) async {
  final p = (await tester.runAsync(() async {
    await StorageService().clear();

    final journey = Journey(
      id: 'trip-pack',
      origin: 'Home',
      destination: 'Riverside',
      startTime: DateTime.now().subtract(const Duration(days: 2)),
      items: journeyItems,
    );
    await StorageService().addJourney(journey);

    for (final checklist in unlinked) {
      await StorageService().addChecklist(checklist);
      for (final item in checklist.items) {
        await StorageService().addChecklistItem(item);
      }
    }

    final journeys = JourneyProvider();
    final checklists = ChecklistProvider();
    final locations = LocationProvider();
    final transactions = TransactionProvider();
    final settings = SettingsProvider();
    await journeys.initialize();
    await checklists.initialize();
    await locations.initialize();
    await transactions.initialize();
    await settings.load();
    return (
      journeys: journeys,
      checklists: checklists,
      locations: locations,
      transactions: transactions,
      settings: settings,
    );
  }))!;

  addTearDown(p.journeys.dispose);
  addTearDown(p.checklists.dispose);
  addTearDown(p.locations.dispose);
  addTearDown(p.transactions.dispose);
  addTearDown(p.settings.dispose);
  return p;
}

Widget _app(_Providers p) => MultiProvider(
  providers: [
    ChangeNotifierProvider<JourneyProvider>.value(value: p.journeys),
    ChangeNotifierProvider<ChecklistProvider>.value(value: p.checklists),
    ChangeNotifierProvider<LocationProvider>.value(value: p.locations),
    ChangeNotifierProvider<TransactionProvider>.value(value: p.transactions),
    ChangeNotifierProvider<SettingsProvider>.value(value: p.settings),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    home: JourneyDetailScreen(journey: p.journeys.getJourneyById('trip-pack')!),
  ),
);

/// Opens the Details disclosure: an empty trip's Pack offer lives there now.
Future<void> _openDetails(WidgetTester tester) async {
  final toggle = find.byKey(const ValueKey('journey-details-toggle'));
  await tester.ensureVisible(toggle);
  await tester.pump();
  await tester.tap(toggle);
  await settleUi(tester);
}

Future<void> _tapAndWait(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 250));
  });
  await settleUi(tester);
}

Checklist _pack(String id, String name, {int items = 2, int checked = 1}) {
  return Checklist(
    id: id,
    name: name,
    description: '',
    items: [
      for (var i = 0; i < items; i++)
        ChecklistItem(checklistId: id, name: 'Item $i', isChecked: i < checked),
    ],
  );
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('the Pack row is the only pack door and opens one Pack sheet', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final linked = _pack(
      'linked',
      'Trip pack',
    ).copyWith(journeyId: 'trip-pack');
    final p = await _seed(tester, unlinked: [linked]);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    // The bottom Packing section is gone; the leader row is the only entry.
    expect(find.text('Packing'), findsNothing);
    expect(find.byKey(const ValueKey('journey-pack-row')), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);

    final packDoor = find.byKey(const ValueKey('journey-pack-row'));
    await tester.ensureVisible(packDoor);
    await tester.pump();
    await tester.tap(packDoor);
    await settleUi(tester);

    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Pack'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('link-existing-pack')), findsOneWidget);
    expect(find.byKey(const ValueKey('pack-for-this-trip')), findsOneWidget);
  });

  testWidgets('a pack can be detached and moving it needs confirmation', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final p = await _seed(
      tester,
      unlinked: [
        _pack(
          'pouch',
          'Travel pouch',
          items: 3,
          checked: 2,
        ).copyWith(journeyId: 'trip-pack'),
        _pack('other', 'Day bag').copyWith(journeyId: 'other-journey'),
      ],
    );
    await tester.pumpWidget(_app(p));
    await settleUi(tester);
    final door = find.byKey(const ValueKey('journey-pack-row'));
    await tester.ensureVisible(door);
    await tester.pump();
    await tester.tap(door);
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('link-existing-pack')));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('link-pack-other')));
    await settleUi(tester);
    expect(find.text('Move this pack?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settleUi(tester);
    expect(
      p.checklists.getChecklistsForJourney('other-journey').single.id,
      'other',
    );
    await _tapAndWait(tester, find.byKey(const ValueKey('link-pack-pouch')));
    expect(p.checklists.getChecklistsForJourney('trip-pack'), isEmpty);
    final saved = await tester.runAsync(
      () => StorageService().getChecklist('pouch'),
    );
    expect(saved!.journeyId, isNull);
    expect(saved.items, hasLength(3));
  });

  testWidgets('linking an existing pack links it and updates the row count', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final p = await _seed(
      tester,
      unlinked: [
        _pack('pouch', 'Travel pouch', items: 3, checked: 2),
        // A preset is not a pack the trip can borrow.
        Checklist(
          id: 'preset',
          name: 'Preset pack',
          description: '',
          isPreset: true,
        ),
      ],
    );

    await tester.pumpWidget(_app(p));
    await settleUi(tester);
    expect(find.text('0/0'), findsNothing);

    await _openDetails(tester);
    final packDoor = find.byKey(const ValueKey('journey-link-pack'));
    await tester.ensureVisible(packDoor);
    await tester.pump();
    await tester.tap(packDoor);
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('link-existing-pack')));
    await settleUi(tester);

    expect(find.text('Travel pouch'), findsOneWidget);
    expect(find.text('Preset pack'), findsNothing);

    await _tapAndWait(tester, find.byKey(const ValueKey('link-pack-pouch')));

    expect(p.checklists.getChecklistsForJourney('trip-pack'), hasLength(1));
    expect(
      p.checklists.getChecklistsForJourney('trip-pack').single.name,
      'Travel pouch',
    );
    expect(find.text('2/3'), findsOneWidget);
  });

  testWidgets('the link list says so instead of dead-ending when empty', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final p = await _seed(tester);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    await _openDetails(tester);
    final packDoor = find.byKey(const ValueKey('journey-link-pack'));
    await tester.ensureVisible(packDoor);
    await tester.pump();
    await tester.tap(packDoor);
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('link-existing-pack')));
    await settleUi(tester);

    expect(find.byKey(const ValueKey('no-other-packs')), findsOneWidget);
    expect(find.text('No other packs yet'), findsOneWidget);
    // The other option is still reachable rather than lost behind the empty
    // list: closing this sheet returns to the Pack sheet.
    expect(find.text('Link a pack'), findsWidgets);
  });

  testWidgets('a grouped pack counts packable rows in the trip progress', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final grouped = Checklist(
      id: 'grouped',
      name: 'Trip pack',
      description: '',
      journeyId: 'trip-pack',
      items: [
        ChecklistItem(
          id: 'group',
          checklistId: 'grouped',
          name: 'Clothes',
          isGroup: true,
          order: 0,
        ),
        ChecklistItem(
          id: 'socks',
          checklistId: 'grouped',
          name: 'Socks',
          parentId: 'group',
          order: 0,
        ),
        ChecklistItem(
          id: 'shirt',
          checklistId: 'grouped',
          name: 'Shirt',
          parentId: 'group',
          order: 1,
        ),
        ChecklistItem(
          id: 'boots',
          checklistId: 'grouped',
          name: 'Boots',
          order: 1,
        ),
      ],
    );
    final p = await _seed(tester, unlinked: [grouped]);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    // Socks + Shirt + Boots. The group heading is not a fourth row.
    expect(find.text('0/3'), findsOneWidget);
    expect(find.text('0/4'), findsNothing);
  });

  testWidgets('making a pack for the trip creates it and opens it', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final p = await _seed(tester, journeyItems: const ['Boots', 'Jacket']);

    await tester.pumpWidget(_app(p));
    await settleUi(tester);

    await _openDetails(tester);
    final packDoor = find.byKey(const ValueKey('journey-link-pack'));
    await tester.ensureVisible(packDoor);
    await tester.pump();
    await tester.tap(packDoor);
    await settleUi(tester);
    await _tapAndWait(tester, find.byKey(const ValueKey('pack-for-this-trip')));

    final checklists = p.checklists.getChecklistsForJourney('trip-pack');
    expect(checklists, hasLength(1));
    expect(checklists.single.name, 'Pack for Riverside');
    expect(checklists.single.items.map((i) => i.name), ['Boots', 'Jacket']);
    expect(find.byType(ChecklistDetailScreen), findsOneWidget);
  });
}
