// P4A / Design 3: the New journey form's layout contract.
//
// One simple flow: From, To, Start, one Primary button. Everything else lives
// behind a collapsed "More options". The kind is derived, never asked.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/index.dart';
import 'package:daily_companion/providers/checklist_provider.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/transaction_provider.dart';
import 'package:daily_companion/screens/journeys/add_journey_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/design_roles.dart';
import 'package:daily_companion/widgets/app_switch.dart';
import 'package:daily_companion/widgets/slide_segmented.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Future<void> settleUi(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Taps something whose handler writes to Hive, from the real async zone.
Future<void> tapWriting(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 600));
  });
  await settleUi(tester);
}

class _DraftStorage implements StorageService {
  bool fail = false;
  Journey? stored;

  @override
  Future<void> addJourney(Journey journey) => updateJourney(journey);
  @override
  Future<void> updateJourney(Journey journey) async {
    if (fail) throw StateError('No space');
    stored = journey;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedLocations extends LocationProvider {
  _FixedLocations(this.places, {this.currentId});

  final List<Location> places;
  final String? currentId;

  @override
  List<Location> get locations => places;

  @override
  String? get currentLocationId => currentId;

  @override
  Location? getLocationById(String id) {
    for (final place in places) {
      if (place.id == id) return place;
    }
    return null;
  }
}

class _FixedTransactions extends TransactionProvider {
  _FixedTransactions(this.rows);

  final List<Transaction> rows;

  @override
  List<Transaction> allLiveTransactions() => rows;
}

Location _place(String id, String name) => Location(
  id: id,
  name: name,
  latitude: 27.7,
  longitude: 85.3,
  description: '',
);

Expense _expense(String id, String place, DateTime date) => Expense(
  id: id,
  amount: 100,
  category: ExpenseCategory.food,
  description: id,
  locationId: place,
  date: date,
);

/// The form only reads the draft here; silencing the debounced autosave keeps
/// the widget tests out of Hive without changing what the screen does.
class _SilentJourneyProvider extends JourneyProvider {
  @override
  Future<bool> saveDraft(Journey draft, {bool insertIfMissing = false}) async =>
      true;
}

/// A draft with a start the user picked (start differs from createdAt).
Journey _reminderDraft({required DateTime start}) {
  final createdAt = start.subtract(const Duration(minutes: 1));
  return Journey(
    destination: 'Pokhara',
    origin: 'Kathmandu',
    startTime: start,
    createdAt: createdAt,
    updatedAt: createdAt,
    isDraft: true,
  );
}

/// A draft still on "Now": start equals createdAt, so no reminder is askable.
Journey _nowDraft() {
  final now = DateTime.now();
  return Journey(
    destination: 'Pokhara',
    origin: 'Kathmandu',
    startTime: now,
    createdAt: now,
    updatedAt: now,
    isDraft: true,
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

  Widget formApp(JourneyProvider journeys, Journey draft) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
        ChangeNotifierProvider(create: (_) => LocationProvider()),
        ChangeNotifierProvider(create: (_) => ChecklistProvider()),
        ChangeNotifierProvider(create: (_) => TransactionProvider()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: AddJourneyScreen(
          draft: draft,
          // The tests are not a phone with a notification permission: every
          // reminder test that enables the switch must answer yes, or the
          // denied path (its own test) turns it off.
          ensureNotificationPermission: () async => true,
        ),
      ),
    );
  }

  testWidgets(
    'failed final write keeps the route editable and retries in place',
    (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final db = _DraftStorage();
      final provider = JourneyProvider(storage: db);
      addTearDown(provider.dispose);
      final draft = await provider.createDraft(
        origin: 'Kathmandu',
        destination: 'Pokhara',
      );
      db.fail = true;
      await tester.pumpWidget(formApp(provider, draft));
      await settleUi(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Pokhara'),
        'Patan',
      );
      await tester.tap(find.byKey(const ValueKey('journey-back')));
      await settleUi(tester);
      expect(find.text('Couldn’t save the draft'), findsOneWidget);
      expect(provider.drafts.single.destination, 'Pokhara');
      await tester.tap(find.text('Keep editing'));
      await settleUi(tester);
      expect(find.text('Draft not saved'), findsOneWidget);
      expect(find.text('Patan'), findsOneWidget);
      db.fail = false;
      await tester.tap(find.text('Try again'));
      await settleUi(tester);
      expect(find.text('Draft not saved'), findsNothing);
      expect(provider.drafts.single.destination, 'Patan');
      expect(db.stored!.destination, 'Patan');
    },
  );

  Future<Journey> seedDraft(
    WidgetTester tester,
    JourneyProvider journeys, {
    String origin = 'Kathmandu',
    String destination = 'Pokhara',
    DateTime? plannedStart,
    DateTime? plannedEnd,
  }) async {
    final draft = await tester.runAsync(() async {
      await journeys.loadJourneys();
      return journeys.createDraft(
        destination: destination,
        origin: origin,
        plannedStart: plannedStart,
        plannedEnd: plannedEnd,
      );
    });
    return draft!;
  }

  Finder formScrollable() => find
      .descendant(
        of: find.byKey(const ValueKey('journey-form-scroll')),
        matching: find.byType(Scrollable),
      )
      .first;

  testWidgets('at 412x915 the form is three fields and one button', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    final position = tester.state<ScrollableState>(formScrollable()).position;
    expect(
      position.maxScrollExtent,
      0,
      reason:
          'the simple form is From, To, Start, More options and the start '
          'button; it must not ask the user to scroll at the standard phone',
    );

    expect(find.byKey(const ValueKey('journey-origin')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-destination')), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-start')), findsOneWidget);
    expect(find.text('Now'), findsOneWidget);
    expect(find.byKey(const ValueKey('more-options-toggle')), findsOneWidget);
    expect(find.byKey(const ValueKey('start-journey')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('start-journey'))).height,
      56,
      reason: 'the pinned action is the mock\'s 56dp bar',
    );

    // More options is collapsed: none of its four contents is built.
    for (final hidden in [
      const ValueKey('journey-end'),
      const ValueKey('journey-stop-entry'),
      const ValueKey('journey-notes'),
      const ValueKey('link-pack-action'),
    ]) {
      expect(find.byKey(hidden), findsNothing, reason: '$hidden is a detail');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Start is three segments and reflects a drafted start', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(
      tester,
      journeys,
      plannedStart: DateTime.now().add(const Duration(hours: 2)),
    );

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    final segment = tester.widget<SlideSegmented>(
      find.byKey(const ValueKey('journey-start')),
    );
    expect(segment.labels, const ['Now', 'In 1 hour', 'Pick time']);
    expect(segment.height, 52);
    expect(
      segment.selectedIndex,
      2,
      reason: 'a draft with a chosen start opens on Pick time',
    );
    expect(find.text('Now'), findsOneWidget);
    expect(find.text('In 1 hour'), findsOneWidget);
    expect(find.text('Pick time'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent places are the most recently used, and fill the route', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);
    final places = _FixedLocations([
      _place('home', 'Home'),
      _place('ostervale', 'Ostervale'),
      _place('nella-ford', 'Nella Ford'),
      _place('unused', 'Unused'),
    ]);
    final money = _FixedTransactions([
      _expense('h1', 'home', DateTime(2026, 5, 12)),
      _expense('o1', 'ostervale', DateTime(2026, 5, 8)),
      _expense('n1', 'nella-ford', DateTime(2026, 4, 30)),
    ]);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: places),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ChangeNotifierProvider<TransactionProvider>.value(value: money),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: AddJourneyScreen(draft: draft),
        ),
      ),
    );
    await settleUi(tester);

    expect(find.text('Recent places'), findsOneWidget);
    expect(find.text('Unused'), findsNothing);
    expect(find.textContaining('Last '), findsNWidgets(3));
    final homeRow = find.byKey(const ValueKey('recent-place-home'));
    final ostervaleRow = find.byKey(const ValueKey('recent-place-ostervale'));
    final nellaRow = find.byKey(const ValueKey('recent-place-nella-ford'));
    expect(homeRow, findsOneWidget);
    expect(ostervaleRow, findsOneWidget);
    expect(nellaRow, findsOneWidget);
    expect(
      tester.getTopLeft(homeRow).dy,
      lessThan(tester.getTopLeft(ostervaleRow).dy),
    );
    expect(
      tester.getTopLeft(ostervaleRow).dy,
      lessThan(tester.getTopLeft(nellaRow).dy),
    );

    // No field focused: the row fills From.
    await tester.tap(homeRow);
    await tester.pump();
    final originField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('journey-origin')),
        matching: find.byType(TextField),
      ),
    );
    expect(originField.controller?.text, 'Home');

    // Focus To and the next row fills that field instead.
    await tester.tap(find.byKey(const ValueKey('journey-destination')));
    await tester.pump();
    await tester.tap(nellaRow);
    await tester.pump();
    final destinationField = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('journey-destination')),
        matching: find.byType(TextField),
      ),
    );
    expect(destinationField.controller?.text, 'Nella Ford');
    expect(tester.takeException(), isNull);
  });

  testWidgets('typed and selected saved places supply the started route', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);
    final home = _place('home', 'Home');
    final museum = _place(
      'museum',
      'Museum',
    ).copyWith(latitude: 27.719481, longitude: 85.298634);
    final places = _FixedLocations([home, museum]);
    addTearDown(places.dispose);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: places),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ChangeNotifierProvider(create: (_) => TransactionProvider()),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: AddJourneyScreen(draft: draft),
        ),
      ),
    );
    await settleUi(tester);

    Finder routeField(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(TextField),
    );
    await tester.enterText(routeField('journey-origin'), ' home ');
    await tester.enterText(routeField('journey-destination'), 'mu');
    await tester.pump();
    await tester.tap(find.widgetWithText(ListTile, 'Museum'));
    await tester.pump();
    await tapWriting(tester, find.byKey(const ValueKey('start-journey')));

    final started = journeys.getJourneyById(draft.id)!;
    expect(started.status, JourneyStatus.active);
    expect(started.origin, 'home');
    expect(started.sortedStops.first.locationId, home.id);
    expect(started.sortedStops.first.latitude, home.latitude);
    expect(started.destination, museum.name);
    expect(started.sortedStops.last.locationId, museum.id);
    expect(started.sortedStops.last.longitude, museum.longitude);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new plan starts From at the saved current place', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final places = _FixedLocations([
      _place('home', 'Home'),
      _place('ostervale', 'Ostervale'),
    ], currentId: 'home');
    addTearDown(places.dispose);

    await tester.runAsync(() async {
      await journeys.loadJourneys();
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider<LocationProvider>.value(value: places),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
            ChangeNotifierProvider<TransactionProvider>(
              create: (_) => _FixedTransactions([]),
            ),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: const AddJourneyScreen(),
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 700));
    });
    await settleUi(tester);

    final origin = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('journey-origin')),
        matching: find.byType(TextField),
      ),
    );
    expect(origin.controller?.text, 'Home');
    expect(journeys.drafts, hasLength(1));
    final draft = journeys.drafts.single;
    final originField = find.descendant(
      of: find.byKey(const ValueKey('journey-origin')),
      matching: find.byType(TextField),
    );
    final destinationField = find.descendant(
      of: find.byKey(const ValueKey('journey-destination')),
      matching: find.byType(TextField),
    );
    await tester.enterText(originField, 'Free text trailhead');
    await tester.enterText(destinationField, 'Lake');
    // Rebuild the enabled Start button before tapping. Otherwise the tap hits
    // its disabled predecessor and a draft write runs on the fake clock.
    await tester.pump();
    await tapWriting(tester, find.byKey(const ValueKey('start-journey')));
    final started = journeys.getJourneyById(draft.id)!;
    expect(started.status, JourneyStatus.active);
    final savedOrigin = started.sortedStops.first;
    expect(savedOrigin.name, 'Free text trailhead');
    expect(savedOrigin.latitude, isNull);
    expect(savedOrigin.longitude, isNull);
    expect(savedOrigin.locationId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopening a draft never rewrites its own From', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(
      tester,
      journeys,
      origin: 'Brindlecombe',
      destination: 'Nella Ford',
    );
    final places = _FixedLocations([
      _place('home', 'Home'),
      _place('ostervale', 'Ostervale'),
    ], currentId: 'home');

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: places),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ChangeNotifierProvider<TransactionProvider>(
            create: (_) => _FixedTransactions([]),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: AddJourneyScreen(draft: draft),
        ),
      ),
    );
    await settleUi(tester);

    final origin = tester.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('journey-origin')),
        matching: find.byType(TextField),
      ),
    );
    expect(origin.controller?.text, 'Brindlecombe');
    expect(tester.takeException(), isNull);
  });

  testWidgets('More options expands to End, Stops, Notes and Link a pack', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
    await settleUi(tester);

    expect(find.byKey(const ValueKey('journey-end')), findsOneWidget);
    expect(find.text('Not set'), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-stop-entry')), findsOneWidget);
    expect(find.text('Stops'), findsOneWidget);
    expect(find.byKey(const ValueKey('journey-notes')), findsOneWidget);
    expect(find.byKey(const ValueKey('link-pack-action')), findsOneWidget);
    expect(find.text('Short journey'), findsNothing);
    expect(find.text('Long trip'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 360dp and 1.3x text nothing overflows', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    // The form may scroll at this size; every block still has to lay out.
    await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
    await settleUi(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('journey-notes')),
      200,
      scrollable: formScrollable(),
    );
    await settleUi(tester);

    expect(find.byKey(const ValueKey('journey-notes')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 320dp and 1.6x the page scrolls without overflow', (
    tester,
  ) async {
    usePhoneLayout(tester, const Size(320, 640));
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);
    final places = _FixedLocations([
      _place('home', 'Home'),
      _place('brindlecombe', 'Brindlecombe'),
      _place('nella-ford', 'Nella Ford'),
    ]);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
          ChangeNotifierProvider<LocationProvider>.value(value: places),
          ChangeNotifierProvider(create: (_) => ChecklistProvider()),
          ChangeNotifierProvider<TransactionProvider>.value(
            value: _FixedTransactions([
              _expense('h1', 'home', DateTime(2026, 5, 12)),
              _expense('b1', 'brindlecombe', DateTime(2026, 5, 10)),
              _expense('n1', 'nella-ford', DateTime(2026, 4, 30)),
            ]),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          home: AddJourneyScreen(draft: draft),
        ),
      ),
    );
    await settleUi(tester);

    expect(find.text('Recent places'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('more-options-toggle')),
      200,
      scrollable: formScrollable(),
    );
    await settleUi(tester);
    expect(find.byKey(const ValueKey('more-options-toggle')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the swap is inside the route block, centred between the ends', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    final block = tester.getRect(
      find.byKey(const ValueKey('journey-route-block')),
    );
    final from = tester.getRect(find.byKey(const ValueKey('journey-origin')));
    final to = tester.getRect(
      find.byKey(const ValueKey('journey-destination')),
    );
    final swap = tester.getRect(find.byKey(const ValueKey('journey-swap')));

    // 48dp target, 36dp visual, and still inside the block the two fields
    // belong to.
    expect(swap.size, const Size(48, 48));
    // Edge-inclusive: `Rect.contains` excludes the right and bottom edges,
    // and a right-aligned control touches the block's right edge by design.
    expect(swap.left, greaterThanOrEqualTo(block.left));
    expect(swap.right, lessThanOrEqualTo(block.right));
    expect(swap.top, greaterThanOrEqualTo(block.top));
    expect(swap.bottom, lessThanOrEqualTo(block.bottom));
    expect(swap.left, greaterThan(from.left));
    // The mock's right:56px, measured from the card's own right edge.
    expect(swap.right, closeTo(block.right - 56, 1));

    // Vertically between the two field centres — the pair it swaps.
    expect(swap.center.dy, greaterThan(from.center.dy));
    expect(swap.center.dy, lessThan(to.center.dy));
    expect(
      swap.center.dy,
      moreOrLessEquals((from.center.dy + to.center.dy) / 2, epsilon: 1),
    );

    // The rail between the fields is the route language: a dotted run between
    // a hollow origin and a filled accent destination.
    final railFinder = find.byKey(const ValueKey('journey-route-rail'));
    final rail = tester.widget<CustomPaint>(railFinder);
    final painter = rail.painter! as RouteFieldRailPainter;
    final roles = DesignRoles.of(
      tester.element(find.byKey(const ValueKey('journey-route-block'))),
    );
    expect(painter.lineColor, Color.lerp(roles.line, roles.sub, 0.5));
    expect(painter.top, lessThan(painter.bottom));
    expect(tester.takeException(), isNull);
  });

  testWidgets('at 1.3x each route dot is on its field centre', (tester) async {
    usePhoneLayout(tester, TestViewports.phoneSmall);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    final from = tester.getRect(find.byKey(const ValueKey('journey-origin')));
    final to = tester.getRect(
      find.byKey(const ValueKey('journey-destination')),
    );
    final originDot = tester.getRect(
      find.byKey(const ValueKey('journey-route-origin-dot')),
    );
    final destinationDot = tester.getRect(
      find.byKey(const ValueKey('journey-route-destination-dot')),
    );

    expect(originDot.center.dy, closeTo(from.center.dy, 1));
    expect(destinationDot.center.dy, closeTo(to.center.dy, 1));
    expect(originDot.center.dy, lessThan(destinationDot.center.dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Link a pack starts on the form edge at its intrinsic width', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
    await settleUi(tester);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('link-pack-action')),
      250,
      scrollable: formScrollable(),
    );
    await settleUi(tester);

    final page = tester.getRect(find.byType(Scaffold).first);
    final action = tester.getRect(
      find.byKey(const ValueKey('link-pack-action')),
    );
    final label = tester.getRect(find.text('Link a pack'));

    expect(action.left, closeTo(page.left + AppSpacing.md, 1));
    expect(label.left, closeTo(action.left, 1));
    expect(
      action.right,
      lessThan(page.right - AppSpacing.md),
      reason: 'the action keeps its intrinsic width',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the stops and notes fields each carry their own label', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);
    await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
    await settleUi(tester);

    final stops = tester.widget<TextField>(
      find.byKey(const ValueKey('journey-stop-entry')),
    );
    final notes = tester.widget<TextField>(
      find.byKey(const ValueKey('journey-notes')),
    );

    expect(stops.decoration?.labelText, 'Stops');
    expect(stops.decoration?.hintText, isNotNull);
    expect(notes.decoration?.labelText, 'Notes');
    expect(find.text('Stops'), findsOneWidget);
    expect(find.text('Notes'), findsOneWidget);

    // Typing in the stops box is not the note: the labels describe the boxes
    // they float on, and the controllers are separate.
    await tester.enterText(
      find.byKey(const ValueKey('journey-stop-entry')),
      'Bandipur',
    );
    await tester.pump();
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('journey-notes')))
          .controller
          ?.text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty route keeps Start disabled until both ends are typed', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(
      tester,
      journeys,
      origin: '',
      destination: '',
    );

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    final start = find.byKey(const ValueKey('start-journey'));
    final roles = DesignRoles.of(tester.element(find.byType(Scaffold).first));
    InkWell startInk() => tester.widget<InkWell>(
      find.descendant(of: start, matching: find.byType(InkWell)).first,
    );
    Material startSurface() => tester.widget<Material>(
      find.descendant(of: start, matching: find.byType(Material)).first,
    );

    expect(startInk().onTap, isNull);
    expect(startSurface().color, roles.surface2);

    // A disabled action is not a validation trigger: tapping it cannot raise
    // the inline route errors, and it cannot start the empty draft.
    await tester.tap(start);
    await settleUi(tester);
    expect(find.byKey(const ValueKey('journey-origin-error')), findsNothing);
    expect(
      find.byKey(const ValueKey('journey-destination-error')),
      findsNothing,
    );
    expect(journeys.journeys, isEmpty);

    // One end is still not a route.
    await tester.enterText(
      find.byKey(const ValueKey('journey-origin')),
      'Kathmandu',
    );
    await tester.pump();
    expect(startInk().onTap, isNull);

    await tester.enterText(
      find.byKey(const ValueKey('journey-destination')),
      'Pokhara',
    );
    await tester.pump();
    expect(startInk().onTap, isNotNull);
    expect(startSurface().color, roles.primary);

    await tapWriting(tester, start);
    expect(journeys.journeys, hasLength(1));
    expect(journeys.drafts, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the same From and To is refused under To, not at the bottom', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(
      tester,
      journeys,
      origin: 'Kathmandu',
      destination: 'Kathmandu',
    );

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('start-journey')));
    await settleUi(tester);

    final error = find.byKey(const ValueKey('journey-destination-error'));
    expect(error, findsOneWidget);
    expect(find.text('Pick a different destination'), findsOneWidget);
    expect(
      tester.getRect(error).top,
      greaterThanOrEqualTo(
        tester
            .getRect(find.byKey(const ValueKey('journey-destination')))
            .bottom,
      ),
    );
    // Nothing started: the same place twice is still only a draft.
    expect(journeys.journeys, isEmpty);
    expect(journeys.drafts, hasLength(1));
  });

  testWidgets('a waypoint makes the journey count as a trip', (tester) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final draft = await seedDraft(tester, journeys);

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
    await settleUi(tester);

    await tester.enterText(
      find.byKey(const ValueKey('journey-stop-entry')),
      'Bandipur',
    );
    await tester.tap(find.byTooltip('Add stop to the route'));
    await tester.pump();

    expect(find.text('Bandipur'), findsOneWidget);

    // No settle here: the waypoint's 400 ms auto-save must not fire in the
    // fake-async zone and take the Hive box lock before Start's real write.
    await tapWriting(tester, find.byKey(const ValueKey('start-journey')));

    final started = journeys.journeys.single;
    expect(started.kind, JourneyKind.trip);
    expect(started.sortedStops.map((stop) => stop.name), contains('Bandipur'));
    expect(journeys.drafts, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an end on the next day makes the journey count as a trip', (
    tester,
  ) async {
    usePhoneLayout(tester, TestViewports.phonePortrait);
    final journeys = JourneyProvider();
    addTearDown(journeys.dispose);
    final now = DateTime.now();
    final draft = await seedDraft(
      tester,
      journeys,
      plannedStart: now.subtract(const Duration(hours: 1)),
      plannedEnd: now.add(const Duration(days: 1)),
    );

    await tester.pumpWidget(formApp(journeys, draft));
    await settleUi(tester);

    // The kind is not asked for anywhere on the form.
    expect(find.text('Trip'), findsNothing);
    expect(find.text('Journey'), findsNothing);

    await tapWriting(tester, find.byKey(const ValueKey('start-journey')));

    expect(journeys.journeys.single.kind, JourneyKind.trip);
    expect(tester.takeException(), isNull);
  });

  group('start reminder', () {
    testWidgets('off by default, with no lead chips shown', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final draft = _reminderDraft(
        start: DateTime.now().add(const Duration(hours: 2)),
      );

      await tester.pumpWidget(formApp(journeys, draft));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);

      expect(
        find.byKey(const ValueKey('start-reminder-switch')),
        findsOneWidget,
      );
      final control = tester.widget<AppSwitch>(
        find.byKey(const ValueKey('start-reminder-switch')),
      );
      expect(control.value, isFalse);
      expect(find.text('Remind me before we start'), findsOneWidget);
      expect(find.byKey(const ValueKey('reminder-lead-10')), findsNothing);
      expect(
        find.byKey(const ValueKey('journey-start-reminder-time')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('enabling shows chips, defaults to 10 and the absolute time', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final start = DateTime.now().add(const Duration(hours: 2));
      final draft = _reminderDraft(start: start);

      await tester.pumpWidget(formApp(journeys, draft));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);
      await tapWriting(
        tester,
        find.byKey(const ValueKey('start-reminder-switch')),
      );

      expect(find.byKey(const ValueKey('reminder-lead-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('reminder-lead-30')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reminder-lead-custom')),
        findsOneWidget,
      );
      final ten = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('reminder-lead-10')),
      );
      expect(ten.selected, isTrue);

      final expected = start.subtract(const Duration(minutes: 10));
      expect(
        find.text('Reminder at ${DateFormat('EEE, h:mm a').format(expected)}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a denied permission turns the switch back off', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final draft = _reminderDraft(
        start: DateTime.now().add(const Duration(hours: 2)),
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<JourneyProvider>.value(value: journeys),
            ChangeNotifierProvider(create: (_) => LocationProvider()),
            ChangeNotifierProvider(create: (_) => ChecklistProvider()),
            ChangeNotifierProvider(create: (_) => TransactionProvider()),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            home: AddJourneyScreen(
              draft: draft,
              ensureNotificationPermission: () async => false,
            ),
          ),
        ),
      );
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);

      await tapWriting(
        tester,
        find.byKey(const ValueKey('start-reminder-switch')),
      );

      final control = tester.widget<AppSwitch>(
        find.byKey(const ValueKey('start-reminder-switch')),
      );
      expect(control.value, isFalse);
      expect(find.byKey(const ValueKey('reminder-lead-10')), findsNothing);
      expect(
        find.textContaining('Notifications are off for this app'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a preset chip changes the lead and the computed time', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final start = DateTime.now().add(const Duration(hours: 2));
      final draft = _reminderDraft(start: start);

      await tester.pumpWidget(formApp(journeys, draft));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);
      await tapWriting(
        tester,
        find.byKey(const ValueKey('start-reminder-switch')),
      );
      await tapWriting(tester, find.byKey(const ValueKey('reminder-lead-30')));

      final thirty = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('reminder-lead-30')),
      );
      expect(thirty.selected, isTrue);
      final expected = start.subtract(const Duration(minutes: 30));
      expect(
        find.text('Reminder at ${DateFormat('EEE, h:mm a').format(expected)}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('custom accepts 1-1440 and rejects 0 inline', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final start = DateTime.now().add(const Duration(hours: 3));
      final draft = _reminderDraft(start: start);

      await tester.pumpWidget(formApp(journeys, draft));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);
      await tapWriting(
        tester,
        find.byKey(const ValueKey('start-reminder-switch')),
      );

      await tester.tap(find.byKey(const ValueKey('reminder-lead-custom')));
      await settleUi(tester);
      expect(
        find.byKey(const ValueKey('reminder-custom-field')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('reminder-custom-field')),
        '0',
      );
      await tester.tap(find.byKey(const ValueKey('reminder-custom-save')));
      await tester.pump();
      expect(
        find.byKey(const ValueKey('reminder-custom-error')),
        findsOneWidget,
      );

      await tester.enterText(
        find.byKey(const ValueKey('reminder-custom-field')),
        '45',
      );
      await tapWriting(
        tester,
        find.byKey(const ValueKey('reminder-custom-save')),
      );

      expect(find.byKey(const ValueKey('reminder-custom-field')), findsNothing);
      final custom = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('reminder-lead-custom')),
      );
      expect(custom.selected, isTrue);
      final expected = start.subtract(const Duration(minutes: 45));
      expect(
        find.text('Reminder at ${DateFormat('EEE, h:mm a').format(expected)}'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('a lead longer than the wait shows a warning', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final draft = _reminderDraft(
        start: DateTime.now().add(const Duration(minutes: 5)),
      );

      await tester.pumpWidget(formApp(journeys, draft));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);
      await tapWriting(
        tester,
        find.byKey(const ValueKey('start-reminder-switch')),
      );

      expect(
        find.byKey(const ValueKey('journey-start-reminder-warning')),
        findsOneWidget,
      );
      expect(
        find.textContaining('longer than the time until start'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('journey-start-reminder-time')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('no reminder block when the start is not in the future', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final journeys = _SilentJourneyProvider();
      addTearDown(journeys.dispose);
      final draft = _nowDraft();

      await tester.pumpWidget(formApp(journeys, draft));
      await settleUi(tester);
      await tester.tap(find.byKey(const ValueKey('more-options-toggle')));
      await settleUi(tester);

      expect(find.byKey(const ValueKey('start-reminder-switch')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
