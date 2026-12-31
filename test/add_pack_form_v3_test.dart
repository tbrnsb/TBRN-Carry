// P4B: the pack editor's v3 contract, plus the feedback that a pack was saved
// as a preset.
//
// The form's jobs: the name is the focal point, Create is disabled until there
// is one and says why, the description is a disclosure rather than a box, the
// item entry is a one-line quick-add, and an empty "Start from" section does
// not exist. The list's job: saving a preset reports success or failure instead
// of closing the menu silently.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/screens/checklists/add_checklist_screen.dart';
import 'package:daily_companion/screens/checklists/checklists_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Whether the pinned save action is enabled.
///
/// The design-final button is a custom 56dp control rather than [AppButton], so
/// the state it advertises is the [Semantics] enabled flag the platform sees.
bool saveEnabled(WidgetTester tester) {
  final semantics = tester
      .widgetList<Semantics>(
        find.descendant(
          of: find.byKey(const ValueKey('save-pack')),
          matching: find.byType(Semantics),
        ),
      )
      .first;
  return semantics.properties.enabled ?? false;
}

class _PackStorage implements StorageService {
  bool rejectHeader = false;
  String? rejectRow;
  final rows = <String, ChecklistItem>{};
  final packs = <String, Checklist>{};

  @override
  Future<void> addChecklist(Checklist checklist) async {
    if (rejectHeader) throw StateError('Disk full');
    packs[checklist.id] = checklist;
  }

  @override
  Future<void> updateChecklist(Checklist checklist) => addChecklist(checklist);

  @override
  Future<void> updateChecklistItem(ChecklistItem item) async {
    if (rejectRow == item.id) throw StateError('Disk full');
    rows[item.id] = item;
  }

  @override
  Future<void> deleteChecklistItem(String id) async {
    rows.remove(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Widget appOf(Widget home) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: home,
      ),
    );
  }

  testWidgets('a failed create keeps the last typed item and retries once', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final db = _PackStorage()..rejectHeader = true;
    final provider = ChecklistProvider(storage: db);
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: provider),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
          ChangeNotifierProvider(create: (_) => LocationProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => const AddChecklistScreen(),
                ),
              ),
              child: const Text('New'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('New'));
    await settleUi(tester);
    await tester.enterText(
      find.byKey(const ValueKey('pack-name')),
      'Weekend bag',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pack-item-field')),
      'Keys',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('save-pack')));
    await settleUi(tester);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Keys'), findsOneWidget);
    expect(provider.checklists, isEmpty);
    expect(db.rows, isEmpty);
    db.rejectHeader = false;
    await tester.tap(find.text('Try again'));
    await settleUi(tester);
    expect(find.text('New'), findsOneWidget);
    expect(provider.checklists.single.name, 'Weekend bag');
    expect(db.rows.values.single.name, 'Keys');
    expect(db.rows.values.single.checklistId, db.packs.keys.single);
    expect(provider.error, isNull);
  });

  test('an interrupted pack edit restores changed and removed rows', () async {
    final db = _PackStorage();
    final p = ChecklistProvider(storage: db);
    addTearDown(p.dispose);
    final pack = Checklist(id: 'p', name: 'Old', description: '');
    final keys = ChecklistItem(checklistId: 'p', name: 'Keys');
    final phone = ChecklistItem(checklistId: 'p', name: 'Phone');
    final camera = ChecklistItem(checklistId: 'p', name: 'Camera');
    expect(await p.saveDraft(pack, [keys, phone], creating: true), isTrue);
    Future<bool> save() => p.saveDraft(pack.copyWith(name: 'New'), [
      keys.copyWith(name: 'House keys'),
      camera,
    ], creating: false);
    db.rejectRow = camera.id;
    expect(await save(), isFalse);
    expect(db.rows[keys.id]?.name, 'Keys');
    db.rejectRow = null;
    db.rejectHeader = true;
    expect(await save(), isFalse);
    expect(p.checklists.single.name, 'Old');
    expect(db.rows.keys, unorderedEquals([keys.id, phone.id]));
    expect(db.rows[keys.id]?.name, 'Keys');
    db.rejectHeader = false;
    expect(await save(), isTrue);
    expect(p.checklists.single.name, 'New');
    expect(db.rows.keys, unorderedEquals([keys.id, camera.id]));
  });

  group('Add pack: the name is the gate', () {
    testWidgets('Create is disabled and says why until the pack has a name', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      expect(
        saveEnabled(tester),
        isFalse,
        reason: 'a pack with no name cannot be created',
      );

      await tester.enterText(
        find.byKey(const ValueKey('pack-name')),
        'Weekend bag',
      );
      await settleUi(tester);

      expect(saveEnabled(tester), isTrue);
    });

    testWidgets('whitespace is not a name', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      await tester.enterText(find.byKey(const ValueKey('pack-name')), '   ');
      await settleUi(tester);

      expect(saveEnabled(tester), isFalse);
    });
  });

  group('Add pack: the mock has no description field', () {
    testWidgets('no description control is rendered', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      expect(find.text('Add description'), findsNothing);
      expect(find.byKey(const ValueKey('pack-description')), findsNothing);
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .where((f) => f.decoration?.labelText == 'Description'),
        isEmpty,
      );
    });

    testWidgets('an existing description is preserved on save', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final checklists = ChecklistProvider();
      addTearDown(checklists.dispose);
      await tester.runAsync(() async {
        await checklists.initialize();
        await checklists.addChecklist(
          Checklist(
            id: 'pack-1',
            name: 'Weekend bag',
            description: 'One night, one bag',
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: AddChecklistScreen(
              checklist: Checklist(
                id: 'pack-1',
                name: 'Weekend bag',
                description: 'One night, one bag',
              ),
            ),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.byKey(const ValueKey('pack-description')), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('pack-name')),
        'Weekend bag two',
      );
      await settleUi(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('save-pack')));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await settleUi(tester);

      final saved = checklists.checklists.firstWhere((c) => c.id == 'pack-1');
      expect(saved.name, 'Weekend bag two');
      expect(
        saved.description,
        'One night, one bag',
        reason: 'the form still owns the value even though it does not show it',
      );
    });
  });

  group('Add pack: design-final geometry', () {
    testWidgets('name card, add row and live item count', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('pack-name')))
            .style!
            .fontSize,
        22,
      );
      expect(find.text('0 items'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('pack-add-item'))),
        const Size(52, 52),
      );

      final entry = find.byKey(const ValueKey('pack-item-field'));
      await tester.enterText(entry, 'Passport');
      await tester.tap(find.byKey(const ValueKey('pack-add-item')));
      await settleUi(tester);
      expect(find.text('1 item'), findsOneWidget);

      await tester.enterText(entry, 'Charger');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settleUi(tester);
      expect(find.text('2 items'), findsOneWidget);
    });

    testWidgets('both link cards are always visible and say None', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      expect(find.text('Link to'), findsOneWidget);
      expect(find.text('Journey'), findsOneWidget);
      expect(find.text('Place'), findsOneWidget);
      expect(find.text('None'), findsNWidgets(2));
    });

    testWidgets('a preset chip shows its count and applies the preset', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final checklists = ChecklistProvider();
      addTearDown(checklists.dispose);
      await tester.runAsync(() async {
        await checklists.initialize();
        await checklists.addChecklist(
          Checklist(
            id: 'preset-1',
            name: 'Nella Ford overnight',
            description: '',
            isPreset: true,
            items: [
              ChecklistItem(checklistId: 'preset-1', name: 'Passport'),
              ChecklistItem(checklistId: 'preset-1', name: 'Charger'),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const AddChecklistScreen(),
          ),
        ),
      );
      await settleUi(tester);

      expect(find.text('Start from a template'), findsOneWidget);
      expect(find.text('Nella Ford overnight'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      final chip = find.byKey(const ValueKey('preset-preset-1'));
      expect(tester.getSize(chip).height, 40);

      await tester.tap(chip);
      await settleUi(tester);
      expect(find.text('2 items'), findsOneWidget);
      expect(find.text('Passport'), findsOneWidget);
      expect(find.text('Charger'), findsOneWidget);
    });
  });

  group('Add pack: items quick-add', () {
    testWidgets('typing and tapping the plus adds an item in place', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      // The add field is the empty state; no count or helper sentence.
      expect(find.widgetWithText(TextField, 'Add an item'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Add an item'),
        'Boots',
      );
      await tester.tap(find.byKey(const ValueKey('pack-add-item')));
      await settleUi(tester);

      expect(find.text('Boots'), findsOneWidget);
    });

    testWidgets('the same item is not added twice', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      final entry = find.widgetWithText(TextField, 'Add an item');
      await tester.enterText(entry, 'Boots');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settleUi(tester);
      await tester.enterText(entry, 'boots');
      await tester.tap(find.byKey(const ValueKey('pack-add-item')));
      await settleUi(tester);

      expect(find.text('Boots'), findsOneWidget);
    });
  });

  group('Add pack: sections that have nothing to say do not appear', () {
    testWidgets('Everyday Essentials is available without saved presets', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(appOf(const AddChecklistScreen()));
      await settleUi(tester);

      expect(find.text('Start from a template'), findsOneWidget);
      expect(find.text('Everyday Essentials'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Add pack: the list reports a preset save', () {
    testWidgets('a saved preset shows "Preset saved"', (tester) async {
      usePhoneLayout(tester, const Size(412, 2400));

      final checklists = ChecklistProvider();
      addTearDown(checklists.dispose);
      await tester.runAsync(() async {
        await checklists.initialize();
        await checklists.addChecklist(
          Checklist(id: 'c1', name: 'Weekend bag', description: ''),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const ChecklistsScreen(),
          ),
        ),
      );
      await settleUi(tester);

      // Opening the menu runs in a real zone; the item tap starts the write.
      await tester.runAsync(() async {
        await tester.tap(find.byType(PopupMenuButton<String>).first);
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await settleUi(tester);
      await tester.runAsync(() async {
        await tester.tap(find.text('Save as preset'));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await settleUi(tester);

      expect(checklists.presets.single.name, 'Weekend bag');
      expect(
        find.text('Preset saved'),
        findsOneWidget,
        reason:
            'the handler used to discard the Future<bool>, so a save and a '
            'failure looked identical: the menu just closed',
      );
    });
  });

  group('Add pack: clearing the journey link', () {
    testWidgets('choosing No journey unlinks an upgraded pack', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      final seeded = (await tester.runAsync(() async {
        await StorageService().clear();
        final journey = Journey(
          id: 'trip-pack',
          origin: 'Home',
          destination: 'Riverside',
          startTime: DateTime.now().subtract(const Duration(days: 2)),
        );
        await StorageService().addJourney(journey);
        // The 1.2.0 upgrade shape: a pack that already carries a journeyId.
        await StorageService().addChecklist(
          Checklist(
            id: 'pack-1',
            name: 'Weekend bag',
            description: '',
            journeyId: 'trip-pack',
          ),
        );
        final checklists = ChecklistProvider();
        final journeys = JourneyProvider();
        await checklists.initialize();
        await journeys.initialize();
        return (checklists: checklists, journeys: journeys);
      }))!;
      addTearDown(seeded.checklists.dispose);
      addTearDown(seeded.journeys.dispose);

      expect(
        seeded.checklists.getChecklistsForJourney('trip-pack').single.id,
        'pack-1',
        reason: 'the seeded pack starts linked to the journey',
      );

      final pack = seeded.checklists.checklists.firstWhere(
        (c) => c.id == 'pack-1',
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ChecklistProvider>.value(
              value: seeded.checklists,
            ),
            ChangeNotifierProvider<JourneyProvider>.value(
              value: seeded.journeys,
            ),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: AddChecklistScreen(checklist: pack),
          ),
        ),
      );
      await settleUi(tester);

      await tester.tap(find.text('Journey'));
      await settleUi(tester);
      await tester.tap(find.text('No journey'));
      await settleUi(tester);

      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('save-pack')));
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await settleUi(tester);

      final stored = (await tester.runAsync(
        () => StorageService().getChecklist('pack-1'),
      ))!;
      expect(
        stored.journeyId,
        isNull,
        reason: 'copyWith keeps the old link unless clearJourney is set',
      );
      expect(
        seeded.checklists.getChecklistsForJourney('trip-pack'),
        isEmpty,
        reason: 'the journey must no longer list the pack',
      );
    });
  });

  group('Add pack at 320dp and 1.6x text', () {
    testWidgets('nothing overflows or clips', (tester) async {
      usePhoneLayout(tester, const Size(320, 900));
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final checklists = ChecklistProvider();
      addTearDown(checklists.dispose);
      await tester.runAsync(() async {
        await checklists.initialize();
        await checklists.addChecklist(
          Checklist(
            id: 'preset-1',
            name: 'Nella Ford overnight',
            description: '',
            isPreset: true,
            items: [
              ChecklistItem(checklistId: 'preset-1', name: 'Passport'),
              ChecklistItem(checklistId: 'preset-1', name: 'Charger'),
            ],
          ),
        );
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<ChecklistProvider>.value(value: checklists),
            ChangeNotifierProvider(create: (_) => JourneyProvider()),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const AddChecklistScreen(),
          ),
        ),
      );
      await settleUi(tester);

      // The disabled button, the link cards, the add field and a template chip
      // all have to lay out. The cards are the tight case: two 72dp cards, side
      // by side; the chip is the wrapping case.
      expect(find.byKey(const ValueKey('save-pack')), findsOneWidget);
      expect(find.text('Journey'), findsOneWidget);
      expect(find.text('Place'), findsOneWidget);
      expect(find.text('Start from a template'), findsOneWidget);
      expect(find.text('Nella Ford overnight'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('pack-name')),
        'Brindlecombe',
      );
      await settleUi(tester);
      await tester.scrollUntilVisible(
        find.widgetWithText(TextField, 'Add an item'),
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await settleUi(tester);
      expect(tester.takeException(), isNull);
    });
  });
}
