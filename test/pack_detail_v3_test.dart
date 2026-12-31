import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/screens/checklists/checklist_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/photo_thumbnail.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// A 1×1 PNG, so a photo row renders a real image rather than a decode error.
final List<int> _pngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

/// Pack detail as a page: remaining count beside progress, row actions
/// behind a neutral overflow, and a pinned add action.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  late Directory temp;
  late String photoPath;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('pack_detail_v3');
    photoPath = '${temp.path}/camera.png';
    await File(photoPath).writeAsBytes(_pngBytes);
  });

  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  Future<ChecklistProvider> seed(WidgetTester tester) async {
    return (await tester.runAsync(() async {
      final checklist = Checklist(name: 'Pack', description: 'Pack list');
      await StorageService().addChecklist(checklist);
      for (final item in [
        ChecklistItem(
          id: 'item-boots',
          checklistId: checklist.id,
          name: 'Boots',
          isChecked: true,
        ),
        ChecklistItem(
          id: 'item-jacket',
          checklistId: checklist.id,
          name: 'Jacket',
        ),
        ChecklistItem(
          id: 'item-camera',
          checklistId: checklist.id,
          name: 'Camera',
          photo: LocalPhoto(path: photoPath),
        ),
      ]) {
        await StorageService().addChecklistItem(item);
      }

      final provider = ChecklistProvider();
      await provider.initialize();
      return provider;
    }))!;
  }

  Widget app(ChecklistProvider provider) {
    return ChangeNotifierProvider<ChecklistProvider>.value(
      value: provider,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: ChecklistDetailScreen(checklist: provider.checklists.single),
      ),
    );
  }

  Future<void> settleUi(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('progress', () {
    testWidgets('the remaining count and filter preserve whole-pack progress', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      final heading = find.text('2 left to pack');
      final ring = find.byType(CircularProgressIndicator);
      expect(
        tester.getRect(heading).right,
        lessThan(tester.getRect(ring).left),
      );
      double? progress() =>
          tester.widget<CircularProgressIndicator>(ring).value;
      expect(progress(), closeTo(1 / 3, 0.001));
      expect(find.text('1 of 3 items checked'), findsOneWidget);
      await tester.tap(find.text('Show unpacked items'));
      await settleUi(tester);
      expect(find.text('Boots'), findsNothing);
      expect(progress(), closeTo(1 / 3, 0.001));
      expect(find.text('Jacket'), findsOneWidget);
      expect(find.text('1 of 3 items checked'), findsOneWidget);
      await tester.tap(find.text('Show all items'));
      await settleUi(tester);
      expect(find.text('Boots'), findsOneWidget);
    });
  });

  group('row actions', () {
    testWidgets('a row spans the 16dp page edges at 412', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      final menu = find.byKey(const ValueKey('item-menu-item-boots'));
      final row = tester.getRect(
        find.ancestor(of: menu, matching: find.byType(ListTile)),
      );
      expect(row.left, closeTo(16, 0.01));
      expect(row.right, closeTo(396, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('no always-visible camera and no red delete button', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      expect(find.byIcon(Icons.add_a_photo_outlined), findsNothing);
      expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
      // Only the item that HAS a photo shows one.
      expect(find.byType(PhotoThumbnail), findsOneWidget);
      expect(
        find.byKey(const ValueKey('item-photo-item-camera')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('item-photo-item-boots')), findsNothing);
    });

    testWidgets('a row without a photo offers Add photo and Delete', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('item-menu-item-boots')));
      await settleUi(tester);

      expect(find.text('Add photo'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('View photo'), findsNothing);
      expect(find.text('Replace photo'), findsNothing);

      final deleteIcon = tester.widget<Icon>(
        find.descendant(
          of: find.widgetWithText(PopupMenuItem<String>, 'Delete'),
          matching: find.byIcon(Icons.delete_outline_rounded),
        ),
      );
      expect(
        deleteIcon.color,
        isNot(Theme.of(tester.element(find.text('Delete'))).colorScheme.error),
        reason: 'the row menu is neutral; delete is a word in it',
      );
    });

    testWidgets('a photo row offers View and Replace, and tapping the '
        'thumbnail opens the viewer', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('item-menu-item-camera')));
      await settleUi(tester);

      expect(find.text('View photo'), findsOneWidget);
      expect(find.text('Replace photo'), findsOneWidget);
      expect(find.text('Add photo'), findsNothing);

      await tester.tapAt(const Offset(20, 300));
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('item-photo-item-camera')));
      await settleUi(tester);

      expect(find.byKey(const ValueKey('photo-viewer')), findsOneWidget);
    });

    testWidgets('Delete still asks the existing confirmation', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      await tester.tap(find.byKey(const ValueKey('item-menu-item-boots')));
      await settleUi(tester);
      await tester.tap(find.widgetWithText(PopupMenuItem<String>, 'Delete'));
      await settleUi(tester);

      expect(find.text('Delete item?'), findsOneWidget);
      expect(
        find.text('Are you sure you want to delete "Boots"?'),
        findsOneWidget,
      );
    });

    testWidgets('the checkbox still ticks the item', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final provider = await seed(tester);

      await tester.pumpWidget(app(provider));
      await settleUi(tester);

      final jacketCheckbox = find.descendant(
        of: find.byKey(const ValueKey('item-jacket')),
        matching: find.byType(Checkbox),
      );

      await tester.runAsync(() async {
        await tester.tap(jacketCheckbox);
        await Future<void>.delayed(const Duration(milliseconds: 400));
      });
      // The toggle persists through Hive, which is real IO: poll the record
      // rather than assuming a fixed wait outran the write.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      bool jacketChecked() => provider.checklists.single.items
          .firstWhere((i) => i.name == 'Jacket')
          .isChecked;
      while (!jacketChecked() && DateTime.now().isBefore(deadline)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await settleUi(tester);

      expect(jacketChecked(), isTrue);
    });
  });

  testWidgets('the pinned add button opens the item editor', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final provider = await seed(tester);

    await tester.pumpWidget(app(provider));
    await settleUi(tester);

    final button = find.text('Add item');
    expect(
      tester.getRect(button).top,
      greaterThan(tester.getRect(find.text('Jacket')).bottom),
    );
    await tester.tap(button);
    await settleUi(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
  });
}
