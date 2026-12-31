import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/location_detail_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/widgets/transaction_row.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

/// The place detail as a page: a header of facts, one three-column stat row,
/// a flat switch, then the breakdown and the shared transaction rows.
void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await StorageService().clear();
  });

  Location place() => Location(
    id: 'home',
    name: 'Home',
    latitude: 27.7100,
    longitude: 85.3000,
    description: 'Where I live',
    icon: 'home',
  );

  Future<void> pumpPlace(
    WidgetTester tester,
    List<Transaction> transactions, {
    double textScale = 1,
  }) async {
    final tx = (await tester.runAsync(() async {
      final p = TransactionProvider();
      await p.initialize();
      for (final t in transactions) {
        await p.addTransaction(t);
      }
      return p;
    }))!;

    final settings = (await tester.runAsync(() async {
      final s = SettingsProvider();
      await s.load();
      return s;
    }))!;

    final locations = (await tester.runAsync(() async {
      await StorageService().addLocation(place());
      final l = LocationProvider();
      await l.initialize();
      return l;
    }))!;

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<TransactionProvider>.value(value: tx),
          ChangeNotifierProvider<SettingsProvider>.value(value: settings),
          ChangeNotifierProvider<LocationProvider>.value(value: locations),
          ChangeNotifierProvider(create: (_) => JourneyProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: LocationDetailScreen(location: place()),
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  List<Transaction> twoRecords() => [
    Expense(
      amount: 1234.5,
      category: ExpenseCategory.food,
      description: 'Dinner',
      locationId: 'home',
      date: DateTime(2026, 10, 1),
    ),
    Income(
      amount: 5000,
      category: 'salary',
      description: 'Payday',
      locationId: 'home',
      date: DateTime(2026, 10, 2),
    ),
  ];

  testWidgets('small-screen editor keeps draft changes local when closed', (
    t,
  ) async {
    usePhoneLayout(t, const Size(320, 568));
    await pumpPlace(t, const [], textScale: 1.6);
    final places = t
        .element(find.byType(LocationDetailScreen))
        .read<LocationProvider>();
    Future<void> tap(Finder f) async {
      if (f.hitTestable().evaluate().isEmpty) await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await tap(find.byTooltip('Customise place card'));
    await tap(find.byTooltip('Flip pattern'));
    await tap(find.text('Solid colour'));
    expect(find.byType(Slider), findsNothing);
    await tap(find.text('Distance rings'));
    expect(find.byType(Slider), findsOneWidget);
    await tap(find.byTooltip('Change place icon'));
    await tap(find.byTooltip('cafe'));
    await tap(find.byTooltip('Close'));
    final saved = places.getLocationById('home')!;
    expect(saved.artwork, 'contours');
    expect(saved.icon, 'home');
    expect(saved.mirrorArtwork, isFalse);
  });

  group('the header states facts, not explanations', () {
    testWidgets(
      'no dash and no straight-line sentence, with or without a fix',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        await pumpPlace(tester, twoRecords());

        expect(find.text('—'), findsNothing);
        expect(find.textContaining('straight-line'), findsNothing);
        expect(find.textContaining('not a travel route'), findsNothing);
        expect(find.byKey(const ValueKey('fix-line')), findsNothing);
        // Coordinates and the exact radius stay, as meta.
        expect(find.text('27.7100, 85.3000'), findsOneWidget);
        expect(find.text('50 m radius'), findsOneWidget);
      },
    );
  });

  group('one three-column stat row', () {
    testWidgets('labels sit above values, with no icons or tile boxes', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      for (final key in const [
        'place-stat-transactions',
        'place-stat-spent',
        'place-stat-received',
      ]) {
        expect(find.byKey(ValueKey(key)), findsOneWidget);
      }

      final label = tester.getRect(find.text('Spent here'));
      final value = tester.getRect(
        find.byKey(const ValueKey('place-stat-spent-value')),
      );
      expect(
        label.bottom,
        lessThanOrEqualTo(value.top),
        reason: 'the label is above the value, not beside it',
      );

      // The old tiles had a glyph each; the stat row has none.
      expect(find.byIcon(Icons.trending_down_rounded), findsNothing);
      expect(find.byIcon(Icons.trending_up_rounded), findsNothing);
      expect(find.byIcon(Icons.receipt_long_rounded), findsNothing);
    });

    testWidgets('all three are shown, and a zero is Rs. 0.00', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, const []);

      expect(find.text('Transactions'), findsOneWidget);
      expect(find.text('Spent here'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('place-stat-spent')),
          matching: find.text('Rs. 0.00'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('place-stat-received')),
          matching: find.text('Rs. 0.00'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('place-stat-transactions')),
          matching: find.text('0'),
        ),
        findsOneWidget,
      );
    });
  });

  group('money is written by the one path', () {
    testWidgets('stats and breakdown use two-decimal AmountText', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      // Stat and breakdown category row, both through AmountText.
      expect(find.text('Rs. 1,234.50'), findsNWidgets(2));
      expect(find.text('Rs. 5,000.00'), findsNWidgets(2));
    });

    testWidgets('history is the shared TransactionRow, signed', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      expect(find.byType(TransactionRow), findsNWidgets(2));
      expect(find.text('-Rs. 1,234.50'), findsOneWidget);
      expect(find.text('+Rs. 5,000.00'), findsOneWidget);
    });

    testWidgets('a history row starts on the page content edge, at 16dp', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      final tile = find
          .descendant(
            of: find.byType(TransactionRow).first,
            matching: find.byType(Container),
          )
          .first;
      expect(
        tester.getTopLeft(tile).dx,
        AppSpacing.md,
        reason:
            'the list is already padded 16; the row adds none here, so its '
            'category tile starts on the page edge',
      );
      final rowRect = tester.getRect(find.byType(TransactionRow).first);
      expect(rowRect.left, closeTo(AppSpacing.md, 0.01));
      expect(rowRect.right, closeTo(412 - AppSpacing.md, 0.01));
    });
  });

  group('the arrival switch is a flat settings row', () {
    testWidgets('no card and no supporting sentence', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      final toggle = find.byKey(const ValueKey('place-notifications-toggle'));
      expect(toggle, findsOneWidget);
      expect(
        find.ancestor(of: toggle, matching: find.byType(AppSurface)),
        findsNothing,
      );
      expect(find.textContaining('while the app is running'), findsNothing);
      expect(find.text('Turned off for this place'), findsNothing);
    });

    testWidgets(
      'maps and arrival controls stay together above place spending',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        await pumpPlace(tester, twoRecords());
        final header = tester.getRect(
          find.byKey(const ValueKey('place-header-card')),
        );
        final maps = tester.getRect(
          find.byKey(const ValueKey('location-detail-maps')),
        );
        final toggle = tester.getRect(
          find.byKey(const ValueKey('place-notifications-toggle')),
        );
        expect(maps.top - header.bottom, closeTo(AppSpacing.sm, .5));
        expect(toggle.top - maps.bottom, closeTo(AppSpacing.sm, .5));
        // The arrival note belongs to the switch, so the 24dp section gap is
        // measured from the end of that block.
        final note = find.text(
          'Only when this place is the destination of an active journey.',
        );
        expect(note, findsOneWidget);
        final stats = tester.getRect(find.byKey(const ValueKey('place-stats')));
        final heading = tester.getRect(find.text('Spending at this place'));
        expect(
          heading.top - tester.getRect(note).bottom,
          closeTo(AppSpacing.lg, .5),
        );
        expect(stats.top, greaterThanOrEqualTo(heading.bottom));
        final breakdownTop = tester.getRect(find.text('Breakdown')).top;
        expect(
          breakdownTop - stats.bottom,
          closeTo(AppSpacing.lg, 0.5),
          reason: 'the Breakdown header must not touch the stats',
        );
      },
    );
  });

  group('the place detail is drawn from the design roles', () {
    testWidgets('coordinates and radius are two separate lines', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      final coords = tester.getRect(find.text('27.7100, 85.3000'));
      final radius = tester.getRect(find.text('50 m radius'));
      expect(
        coords.bottom,
        lessThanOrEqualTo(radius.top),
        reason: 'the PDF overlap is a render glitch, not the layout',
      );
      expect(coords.left, radius.left);
    });

    testWidgets('the stat row uses paired surface and text colours', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      final scheme = Theme.of(
        tester.element(find.byKey(const ValueKey('place-stats'))),
      ).colorScheme;
      final spent = tester.widget<Text>(
        find.byKey(const ValueKey('place-stat-spent-value')),
      );
      final received = tester.widget<Text>(
        find.byKey(const ValueKey('place-stat-received-value')),
      );
      expect(spent.style?.color, scheme.onTertiaryContainer);
      expect(received.style?.color, scheme.onTertiaryContainer);

      final decoration =
          tester
                  .widget<Container>(find.byKey(const ValueKey('place-stats')))
                  .decoration
              as BoxDecoration;
      expect(decoration.color, scheme.tertiaryContainer);
      expect(decoration.borderRadius, BorderRadius.circular(16));
    });

    testWidgets('breakdown rows carry a dot, a bar and one-line money', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, twoRecords());

      expect(
        find.byKey(const ValueKey('place-breakdown-food-expense')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('place-breakdown-dot-food-expense')),
        findsOneWidget,
      );
      final bar = tester.widget<FractionallySizedBox>(
        find.byKey(const ValueKey('place-breakdown-bar-food-expense')),
      );
      expect(bar.widthFactor, greaterThan(0));
      expect(bar.widthFactor, lessThanOrEqualTo(1));

      final amount = tester.widget<Text>(
        find.byKey(const ValueKey('place-breakdown-amount-food-expense')),
      );
      expect(amount.maxLines, 1);
      expect(amount.softWrap, isFalse);
      expect(amount.data, 'Rs. 1,234.50');
    });

    testWidgets('Other expense and Other Income stay two rows', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await pumpPlace(tester, [
        Expense(
          amount: 500,
          category: ExpenseCategory.other,
          description: 'Sundry',
          locationId: 'home',
          date: DateTime(2026, 10, 1),
        ),
        Income(
          amount: 700,
          category: 'other',
          description: 'Refund',
          locationId: 'home',
          date: DateTime(2026, 10, 2),
        ),
      ]);

      // Both categories report id `other`; direction must keep them apart.
      expect(
        find.byKey(const ValueKey('place-breakdown-other-expense')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('place-breakdown-other-income')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('place-breakdown-amount-other-expense')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('place-breakdown-amount-other-income')),
        findsOneWidget,
      );
      final expense = tester.widget<Text>(
        find.byKey(const ValueKey('place-breakdown-amount-other-expense')),
      );
      final income = tester.widget<Text>(
        find.byKey(const ValueKey('place-breakdown-amount-other-income')),
      );
      expect(expense.data, 'Rs. 500.00');
      expect(income.data, 'Rs. 700.00');
      expect(find.text('Rs. 1,200.00'), findsNothing);
    });

    testWidgets('the detail holds at 320dp and 1.6x', (tester) async {
      usePhoneLayout(tester, const Size(320, 915));
      await pumpPlace(tester, twoRecords(), textScale: 1.6);

      expect(tester.takeException(), isNull);
      expect(find.text('27.7100, 85.3000'), findsOneWidget);
      expect(find.text('50 m radius'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget);
    });
  });
}
