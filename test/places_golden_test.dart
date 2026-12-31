import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/locations/locations_screen.dart';
import 'package:daily_companion/theme/app_palettes.dart';
import 'package:daily_companion/theme/app_theme.dart';

import 'test_viewports.dart';

/// Every tile resolves to the transparent pixel, so the map strip contributes
/// its markers, frame and chip to the golden but never a network tile, a
/// timestamp, or a server-dependent colour.
class _FakeTileProvider extends TileProvider {
  @override
  ImageProvider<Object> getImage(
    TileCoordinates coordinates,
    TileLayer options,
  ) => MemoryImage(TileProvider.transparentImage);
}

/// The Places directory's goldens: dark and light, 1x and 1.6x.
///
/// The world is invented on purpose — Ostervale, Brindlecombe, Nella Ford and
/// Home, with invented amounts — so a baseline protects the layout without
/// carrying anybody's real ledger. The clock is fixed so "Last entry yesterday" and
/// "Last entry · Nov 19" do not move with the wall clock.
///
/// Regenerate deliberately:
///   flutter test --update-goldens test/places_golden_test.dart

final DateTime _fixedNow = DateTime(2026, 5, 15, 18, 25);

class _FixedLocations extends LocationProvider {
  _FixedLocations(this.places);

  final List<Location> places;

  @override
  List<Location> get locations => places;

  @override
  Future<void> fastRefresh() async {}

  @override
  Future<void> startWatchingPosition() async {}

  @override
  Future<void> stopWatchingPosition() async {}
}

class _FixedTransactions extends TransactionProvider {
  _FixedTransactions(this.rows);

  final List<Transaction> rows;

  @override
  List<Transaction> allLiveTransactions() => rows;
}

Location _place({
  required String id,
  required String name,
  String description = '',
  double latitude = 27.70,
  double longitude = 85.30,
}) => Location(
  id: id,
  name: name,
  latitude: latitude,
  longitude: longitude,
  description: description,
);

Expense _expense(String id, String place, double amount, DateTime date) =>
    Expense(
      id: id,
      amount: amount,
      category: ExpenseCategory.food,
      description: id,
      locationId: place,
      date: date,
    );

ThemeData _theme(String name) => switch (name) {
  'light' => AppTheme.lightFor(AppPalette.solitude),
  'dot_dark' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.dark),
  'dot_light' => AppTheme.forVariant(AppPalette.dot, ThemeVariant.light),
  _ => AppTheme.darkFor(AppPalette.solitude),
};

void main() {
  setUpAll(() async {
    final font = FontLoader('Bricolage')
      ..addFont(rootBundle.load('assets/fonts/BricolageGrotesque.ttf'));
    await font.load();
    // Dot's display face. Without it the Dot variants render the app bar title
    // in the test runner's Ahem placeholders, i.e. a solid bar.
    final doto = FontLoader('Doto')
      ..addFont(rootBundle.load('assets/fonts/Doto.ttf'));
    await doto.load();
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  });

  final places = [
    _place(id: 'ostervale', name: 'Ostervale', description: 'By the river'),
    _place(
      id: 'brindlecombe',
      name: 'Brindlecombe',
      description: 'The market end',
      latitude: 27.71,
      longitude: 85.32,
    ),
    _place(
      id: 'nella-ford',
      name: 'Nella Ford',
      latitude: 27.69,
      longitude: 85.31,
    ),
    _place(
      id: 'home',
      name: 'Home',
      description: 'Where I live',
      latitude: 27.72,
      longitude: 85.29,
    ),
  ];

  final rows = <Transaction>[
    // Ostervale: 11 expenses and one income. The count is 12; the spent line
    // is the expenses only.
    _expense('o-1', 'ostervale', 1250.50, DateTime(2026, 5, 14)),
    _expense('o-2', 'ostervale', 480, DateTime(2026, 5, 11)),
    _expense('o-3', 'ostervale', 2300, DateTime(2026, 5, 9)),
    _expense('o-4', 'ostervale', 320, DateTime(2026, 5, 7)),
    _expense('o-5', 'ostervale', 640.25, DateTime(2026, 5, 6)),
    _expense('o-6', 'ostervale', 950, DateTime(2026, 5, 5)),
    _expense('o-7', 'ostervale', 810, DateTime(2026, 5, 4)),
    _expense('o-8', 'ostervale', 1200, DateTime(2026, 5, 3)),
    _expense('o-9', 'ostervale', 399.75, DateTime(2026, 5, 2)),
    _expense('o-10', 'ostervale', 715, DateTime(2026, 5, 1)),
    _expense('o-11', 'ostervale', 429.50, DateTime(2026, 4, 30)),
    Income(
      id: 'o-in',
      amount: 2000,
      category: 'salary',
      description: 'Refund',
      locationId: 'ostervale',
      date: DateTime(2026, 5, 8),
    ),
    // Brindlecombe: last date is 10 May, in this year.
    _expense('b-1', 'brindlecombe', 220, DateTime(2026, 5, 10)),
    _expense('b-2', 'brindlecombe', 90.50, DateTime(2026, 5, 8)),
    _expense('b-3', 'brindlecombe', 615.50, DateTime(2026, 4, 2)),
    // Nella Ford: last date last year, so the year is part of the line.
    _expense('n-1', 'nella-ford', 75, DateTime(2025, 11, 19)),
    _expense('n-2', 'nella-ford', 40.25, DateTime(2025, 11, 2)),
  ];

  Widget shell({required ThemeData theme, required double textScale}) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<LocationProvider>.value(
          value: _FixedLocations(places),
        ),
        ChangeNotifierProvider<TransactionProvider>.value(
          value: _FixedTransactions(rows),
        ),
        ChangeNotifierProvider(create: (_) => SettingsProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: child!,
        ),
        home: LocationsScreen(
          showMap: true,
          mapTileProvider: _FakeTileProvider(),
        ),
      ),
    );
  }

  Future<void> capture(
    WidgetTester tester, {
    required String themeName,
    required double textScale,
    required String fileName,
  }) async {
    usePhoneLayout(tester, const Size(412, 915));
    await withClock(Clock.fixed(_fixedNow), () async {
      await tester.pumpWidget(
        shell(theme: _theme(themeName), textScale: textScale),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/places/$fileName.png'),
      );
    });
  }

  testWidgets('the ledger subtext is one scaled line at 1.6x', (tester) async {
    usePhoneLayout(tester, const Size(412, 915));
    await withClock(Clock.fixed(_fixedNow), () async {
      await tester.pumpWidget(shell(theme: _theme('dot_dark'), textScale: 1.6));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    });

    final text = tester.widget<Text>(
      find.byKey(const ValueKey('place-ledger-count-ostervale')),
    );
    expect(text.maxLines, 1);
    expect(text.softWrap, isFalse);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('place-ledger-count-ostervale')),
        matching: find.byType(FittedBox),
      ),
      findsOneWidget,
    );
    // The scaled line is one text line tall, not three wrapped rows.
    final row = tester.getRect(
      find.byKey(const ValueKey('place-row-ostervale')),
    );
    final line = tester.getRect(
      find.byKey(const ValueKey('place-ledger-count-ostervale')),
    );
    expect(line.height, lessThan(row.height));
    expect(tester.takeException(), isNull);

    // At 1.6x the date moves under the ledger line, which gives the count and
    // amount the middle of the row instead of a 104dp right column.
    final last = tester.getRect(
      find.byKey(const ValueKey('place-ledger-last-ostervale')),
    );
    expect(last.top, greaterThanOrEqualTo(line.bottom - 0.5));
    expect(last.left, lessThan(line.center.dx));
    expect(last.right, lessThanOrEqualTo(row.right));
  });

  for (final themeName in ['dark', 'light', 'dot_dark', 'dot_light']) {
    testWidgets('places $themeName 1x', (tester) async {
      await capture(
        tester,
        themeName: themeName,
        textScale: 1,
        fileName: 'places_${themeName}_1x',
      );
    });

    testWidgets('places $themeName 1.6x', (tester) async {
      await capture(
        tester,
        themeName: themeName,
        textScale: 1.6,
        fileName: 'places_${themeName}_1p6x',
      );
    });
  }
}
