// The per-row swipe tray on the ledger: three actions reveal left of the row,
// and a long swipe deletes without opening it.

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart'
    show CustomSemanticsAction, SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/transactions/archived_transactions_screen.dart';
import 'package:daily_companion/screens/transactions/transactions_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/slide_segmented.dart';
import 'package:daily_companion/widgets/swipe_action_row.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import 'visual_smoke_test.dart' show initTestStorage;

Expense _expense() {
  return Expense(
    id: 'row-1',
    amount: 1250.50,
    category: ExpenseCategory.food,
    description: 'Lakeside dinner',
    date: DateTime(2026, 11, 18, 20, 30),
  );
}

Widget _app({
  required VoidCallback onDetail,
  required VoidCallback onArchive,
  required VoidCallback onDelete,
}) {
  return MaterialApp(
    theme: AppTheme.dark(),
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 360,
          child: SwipeActionRow(
            id: 'row-1',
            title: 'Lakeside dinner',
            onDetail: onDetail,
            onArchive: onArchive,
            onDelete: onDelete,
            child: TransactionRow(
              transaction: _expense(),
              currencySymbol: 'Rs. ',
              title: 'Lakeside dinner',
              meta: 'Food, 8:30 PM',
              onTap: onDetail,
            ),
          ),
        ),
      ),
    ),
  );
}

/// Archives and trashes in memory so a UI test never waits on a Hive write.
class _InstantActionsProvider extends TransactionProvider {
  final List<String> archivedIds = [];
  final List<String> trashedIds = [];

  @override
  Future<bool> archiveTransaction(String id) async {
    archivedIds.add(id);
    return true;
  }

  @override
  Future<bool> moveToTrash(String id) async {
    trashedIds.add(id);
    return true;
  }
}

/// Seeds two current-month rows and pumps the real Transactions screen.
Future<TransactionProvider> _pumpLedger(
  WidgetTester tester, {
  TransactionProvider? ledger,
}) async {
  tester.view.physicalSize = const Size(1080, 5200);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);

  final now = DateTime.now();
  await tester.runAsync(() async {
    await StorageService().addTransaction(
      Expense(
        id: 'row-a',
        amount: 100,
        category: ExpenseCategory.food,
        description: 'Lunch',
        date: now,
      ),
    );
    await StorageService().addTransaction(
      Expense(
        id: 'row-b',
        amount: 40,
        category: ExpenseCategory.food,
        description: 'Coffee',
        date: now,
      ),
    );
  });
  final provider = (await tester.runAsync(() async {
    final p = ledger ?? TransactionProvider();
    await p.initialize();
    return p;
  }))!;
  final journeys = (await tester.runAsync(() async {
    final p = JourneyProvider();
    await p.initialize();
    return p;
  }))!;

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<TransactionProvider>.value(value: provider),
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        home: const TransactionsScreen(),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return provider;
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initTestStorage();
  });

  setUp(() async {
    await StorageService().clear();
  });

  testWidgets('the chips filter and a sideways ledger drag no longer does', (
    tester,
  ) async {
    final provider = await _pumpLedger(tester);

    final ledger = find.byKey(const ValueKey('ledger-filters'));
    await tester.ensureVisible(ledger);
    await tester.pump();

    // The chips remain the one way to change the filter.
    await tester.tap(find.byKey(const ValueKey('ledger-filter-expenses')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(provider.filter, TransactionFilter.expenses);
    expect(
      tester.widget<SlideSegmented>(ledger).selectedIndex,
      TransactionFilter.expenses.index,
    );

    // The ledger-wide swipe was removed; a drag across the chips changes
    // nothing.
    await tester.drag(ledger, const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      provider.filter,
      TransactionFilter.expenses,
      reason: 'only the chips change the filter now',
    );
    expect(
      tester.widget<SlideSegmented>(ledger).selectedIndex,
      TransactionFilter.expenses.index,
    );

    await tester.tap(find.byKey(const ValueKey('ledger-filter-income')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(provider.filter, TransactionFilter.income);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a left-to-right swipe on a row does not move the filter', (
    tester,
  ) async {
    final provider = await _pumpLedger(tester);
    provider.filter = TransactionFilter.expenses;
    // Let the 200ms ledger cross-fade finish, or the outgoing rows would double
    // every keyed finder. The first pump builds the switched tree; the second
    // runs the animation to completion.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final row = find.byKey(const ValueKey('swipe-row-row-a'));
    await tester.ensureVisible(row);
    await tester.pump();

    await tester.drag(row, const Offset(160, 0));
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      provider.filter,
      TransactionFilter.expenses,
      reason: 'the row swipe no longer walks the ledger filters',
    );
    // The row did not swallow the gesture: no tray opened.
    expect(find.text('Detail'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a right-to-left swipe on a row still opens its tray', (
    tester,
  ) async {
    final provider = await _pumpLedger(tester);

    final row = find.byKey(const ValueKey('swipe-row-row-a'));
    await tester.ensureVisible(row);
    await tester.pump();

    await tester.drag(row, const Offset(-140, 0));
    await tester.pumpAndSettle();

    // All three actions are reachable, keyed and labelled.
    expect(
      find.byKey(const ValueKey('swipe-action-detail-row-a')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('swipe-action-archive-row-a')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('swipe-action-delete-row-a')),
      findsOneWidget,
    );
    expect(find.text('Detail'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);
    expect(provider.filter, TransactionFilter.all);
    expect(tester.takeException(), isNull);
  });

  testWidgets('archiving a row offers a floating Undo', (tester) async {
    await _pumpLedger(tester, ledger: _InstantActionsProvider());

    final row = find.byKey(const ValueKey('swipe-row-row-a'));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.drag(row, const Offset(-140, 0));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();

    expect(find.text('Undo'), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).behavior,
      SnackBarBehavior.floating,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('deleting a row offers a floating Undo', (tester) async {
    await _pumpLedger(tester, ledger: _InstantActionsProvider());

    final row = find.byKey(const ValueKey('swipe-row-row-a'));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.drag(row, const Offset(-140, 0));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(find.text('Undo'), findsOneWidget);
    expect(
      tester.widget<SnackBar>(find.byType(SnackBar)).behavior,
      SnackBarBehavior.floating,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('only one row tray is open at a time', (tester) async {
    await _pumpLedger(tester);

    final first = find.byKey(const ValueKey('swipe-row-row-a'));
    await tester.ensureVisible(first);
    await tester.pump();
    await tester.drag(first, const Offset(-180, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('swipe-action-delete-row-a')),
      findsOneWidget,
    );

    final second = find.byKey(const ValueKey('swipe-row-row-b'));
    await tester.ensureVisible(second);
    await tester.pump();
    await tester.drag(second, const Offset(-180, 0));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('swipe-action-delete-row-b')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('swipe-action-delete-row-a')),
      findsNothing,
    );
    expect(find.text('Detail'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a left swipe reveals Detail, Archive and Delete in order', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(onDetail: () {}, onArchive: () {}, onDelete: () {}),
    );

    // Nothing is behind the row until it is dragged.
    expect(find.text('Detail'), findsNothing);

    await tester.drag(
      find.byKey(const ValueKey('swipe-row-row-1')),
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();

    expect(find.text('Detail'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
    expect(find.text('Delete'), findsOneWidget);

    // In the required order, left to right.
    final detail = tester.getCenter(find.text('Detail'));
    final archive = tester.getCenter(find.text('Archive'));
    final delete = tester.getCenter(find.text('Delete'));
    expect(detail.dx, lessThan(archive.dx));
    expect(archive.dx, lessThan(delete.dx));

    // Real surfaces, not bare icons: neutral actions on surface2, delete on the
    // error colour with on-error ink.
    final scheme = Theme.of(tester.element(find.text('Delete'))).colorScheme;
    final roles = DesignRoles.of(tester.element(find.text('Detail')));
    Color surfaceOf(String label) => tester
        .widget<Material>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Material))
              .first,
        )
        .color!;
    expect(surfaceOf('Detail'), roles.surface2);
    expect(surfaceOf('Archive'), scheme.primaryContainer);
    expect(surfaceOf('Delete'), scheme.error);
    expect(
      tester.widget<Text>(find.text('Delete')).style?.color,
      scheme.onError,
    );

    // The surface fills the row's height, so the delete reads as a bar rather
    // than an icon floating in the middle of it.
    final rowHeight = tester
        .getSize(find.byKey(const ValueKey('swipe-row-row-1')))
        .height;
    expect(
      tester
          .getSize(find.byKey(const ValueKey('swipe-action-delete-row-1')))
          .height,
      closeTo(rowHeight, 0.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the closed row exposes its actions to assistive technology', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var archived = 0;
    await tester.pumpWidget(
      _app(onDetail: () {}, onArchive: () => archived++, onDelete: () {}),
    );

    final node = tester.getSemantics(find.text('Lakeside dinner'));
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    final actions = {
      for (final id in data.customSemanticsActionIds!)
        CustomSemanticsAction.getAction(id)!.label: id,
    };
    expect(actions.keys, unorderedEquals(['Details', 'Archive', 'Delete']));
    node.owner!.performAction(
      node.id,
      SemanticsAction.customAction,
      actions['Archive'],
    );
    handle.dispose();
    expect(archived, 1);
  });

  testWidgets('short fast swipe reveals actions without deleting', (
    tester,
  ) async {
    var deleted = false;
    await tester.pumpWidget(
      _app(onDetail: () {}, onArchive: () {}, onDelete: () => deleted = true),
    );
    await tester.fling(
      find.byKey(const ValueKey('swipe-row-row-1')),
      const Offset(-110, 0),
      2200,
    );
    await tester.pumpAndSettle();
    expect(deleted, isFalse);
    expect(find.text('Archive').hitTestable(), findsOneWidget);
  });

  testWidgets('a full swipe past the threshold deletes without the tray', (
    tester,
  ) async {
    var deleted = false;
    await tester.pumpWidget(
      _app(onDetail: () {}, onArchive: () {}, onDelete: () => deleted = true),
    );

    await tester.drag(
      find.byKey(const ValueKey('swipe-row-row-1')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();

    expect(deleted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping an action fires it once', (tester) async {
    var archived = 0;
    await tester.pumpWidget(
      _app(onDetail: () {}, onArchive: () => archived++, onDelete: () {}),
    );

    await tester.drag(
      find.byKey(const ValueKey('swipe-row-row-1')),
      const Offset(-180, 0),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Archive'));
    await tester.pumpAndSettle();

    expect(archived, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an archived place alone raises the archived banner', (
    tester,
  ) async {
    await tester.runAsync(
      () => StorageService().addLocation(
        Location(
          id: 'archived-place',
          name: 'Ostervale',
          latitude: 27.7,
          longitude: 85.3,
          description: 'By the river',
          archivedAt: DateTime(2026, 12, 1),
        ),
      ),
    );

    await _pumpLedger(tester);

    expect(
      find.byKey(const ValueKey('transactions-archived-entry')),
      findsOneWidget,
    );
    expect(find.text('1 archived item'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // Last in the file: this test performs a real archive write and then pushes
  // the archive screen, whose storage read and loading spinner must not leak
  // into a later test.
  testWidgets('archiving raises the banner, which opens the archive', (
    tester,
  ) async {
    await _pumpLedger(tester);
    expect(
      find.byKey(const ValueKey('transactions-archived-entry')),
      findsNothing,
      reason: 'nothing is archived in a fresh ledger',
    );

    final row = find.byKey(const ValueKey('swipe-row-row-a'));
    await tester.ensureVisible(row);
    await tester.pump();
    await tester.drag(row, const Offset(-140, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    // Fixed pumps: a storage-backed provider can start a short loading state,
    // and pumpAndSettle would wait on that spinner instead of the ledger.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    final banner = find.byKey(const ValueKey('transactions-archived-entry'));
    expect(banner, findsOneWidget);
    expect(find.text('1 archived item'), findsOneWidget);

    await tester.tap(banner);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(ArchivedTransactionsScreen), findsOneWidget);

    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
  });
}
