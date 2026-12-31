import 'dart:async';

import 'package:flutter/material.dart';

// Tristate is declared in dart:ui, not in the flutter package.
import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:daily_companion/models/location.dart';
import 'package:daily_companion/models/place_link.dart';
import 'package:daily_companion/providers/journey_provider.dart';
import 'package:daily_companion/providers/location_provider.dart';
import 'package:daily_companion/providers/settings_provider.dart';
import 'package:daily_companion/screens/locations/add_location_screen.dart';
import 'package:daily_companion/services/storage_service.dart';
import 'package:daily_companion/theme/app_theme.dart';
import 'package:daily_companion/theme/app_tokens.dart';
import 'package:daily_companion/widgets/app_button.dart';

import 'test_viewports.dart';
import 'visual_smoke_test.dart' show initTestStorage;

Widget _host(
  Widget child, {
  LocationProvider? locations,
  JourneyProvider? journeys,
  ThemeData? theme,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<LocationProvider>.value(
        value: locations ?? LocationProvider(),
      ),
      ChangeNotifierProvider<JourneyProvider>.value(
        value: journeys ?? JourneyProvider(),
      ),
    ],
    child: MaterialApp(theme: theme ?? AppTheme.light(), home: child),
  );
}

class _ManualPlaces extends LocationProvider {
  final result = Completer<bool>();
  int writes = 0;

  @override
  String get error => 'Location permission was denied.';

  @override
  Future<bool> addLocation(Location location) {
    writes++;
    return result.future;
  }
}

/// A provider that already has a fix, so "Use where I am" can be exercised
/// without the geolocation plugin: the screen only asks the provider for its
/// current position after `updateCurrentPosition` returns.
class _FixedFixProvider extends LocationProvider {
  _FixedFixProvider(this.fix);

  final Position fix;
  Completer<void>? wait;
  LocationStatus result = LocationStatus.ready;
  @override
  LocationStatus get status => result;

  @override
  Position? get currentPosition => fix;

  @override
  Future<void> updateCurrentPosition() async {
    await wait?.future;
    notifyListeners();
  }
}

Position _fix() => Position(
  latitude: 27.7172,
  longitude: 85.3240,
  timestamp: DateTime.now(),
  accuracy: 5,
  altitude: 0,
  altitudeAccuracy: 10,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

/// Whether the icon cell at [finder] reports itself as chosen.
///
/// Read from the semantics node rather than by casting the element, because
/// a semantics-label finder resolves to the generated semantics fragment and
/// not to the `Semantics` widget in the source tree.
bool _isSelected(WidgetTester tester, Finder finder) {
  return tester.getSemantics(finder).flagsCollection.isSelected ==
      Tristate.isTrue;
}

/// Scrolls the icon section into view.
///
/// The Notify distance field now leads the details, so the picker sits below
/// the fold at a phone's height. It is also beyond a ListView's build cache on
/// a form opened with its coordinates open, so the cells are not even
/// constructed until the screen scrolls — `ensureVisible` cannot see them
/// yet, but `scrollUntilVisible` re-evaluates as it drags.
Future<void> _revealIcons(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byKey(const ValueKey('place-icon-pin')),
    120,
    scrollable: find.byType(Scrollable).first,
    maxScrolls: 60,
  );
  await tester.pumpAndSettle();
}

/// The text action under the picker that opens and closes the full grid.
Finder moreIconAction() => find.byKey(const ValueKey('toggle-more-icons'));

void main() {
  setUpAll(() async {
    await initTestStorage();
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
  });

  group('reading a pasted maps link', () {
    test('reads the share link that Google Maps actually produces', () {
      // The shape you get from "Share → Copy link" on a pinned place.
      const link =
          'https://www.google.com/maps/place/Phewa+Lake/@28.2096146,83.9856033,17z/data=!3m1!4b1!4m6!3m5!1s0x39bcda0cd0c6445d:0x6ac1c1c1c1c1c1c1!8m2!3d28.2096146!4d83.9856033';
      final parsed = PlaceLinkParser.parse(link);

      expect(parsed, isNotNull);
      expect(parsed!.latitude, closeTo(28.2096146, 0.0001));
      expect(parsed.longitude, closeTo(83.9856033, 0.0001));
    });

    test('reads the short maps.google.com form', () {
      final parsed = PlaceLinkParser.parse(
        'https://maps.google.com/?q=28.2096,83.9856',
      );
      expect(parsed!.latitude, closeTo(28.2096, 0.0001));
      expect(parsed.longitude, closeTo(83.9856, 0.0001));
    });

    test('reads the directions-search form', () {
      final parsed = PlaceLinkParser.parse(
        'https://www.google.com/maps/dir/?api=1&destination=28.2096,83.9856',
      );
      expect(parsed!.latitude, closeTo(28.2096, 0.0001));
      expect(parsed.longitude, closeTo(83.9856, 0.0001));
    });

    test('reads a geo: URI', () {
      final parsed = PlaceLinkParser.parse('geo:28.2096,83.9856');
      expect(parsed!.latitude, closeTo(28.2096, 0.0001));
      expect(parsed.longitude, closeTo(83.9856, 0.0001));
    });

    test('reads a bare coordinate pair, with or without a space', () {
      expect(
        PlaceLinkParser.parse('28.2096, 83.9856')!.latitude,
        closeTo(28.2096, 1e-6),
      );
      expect(
        PlaceLinkParser.parse('28.2096,83.9856')!.longitude,
        closeTo(83.9856, 1e-6),
      );
    });

    test('reads the southern and western hemispheres', () {
      final parsed = PlaceLinkParser.parse('-33.8688,-151.2093');
      expect(parsed!.latitude, closeTo(-33.8688, 1e-6));
      expect(parsed.longitude, closeTo(-151.2093, 1e-6));
    });

    test('rejects a latitude past the pole rather than saving it', () {
      // Silently accepting this drops a checkpoint into the sea.
      expect(PlaceLinkParser.parse('91.5,10.0'), isNull);
      expect(PlaceLinkParser.parse('-91.5,10.0'), isNull);
    });

    test('rejects a longitude past the antimeridian', () {
      expect(PlaceLinkParser.parse('28.2,181.0'), isNull);
      expect(PlaceLinkParser.parse('28.2,-181.0'), isNull);
    });

    test('rejects links with no coordinates at all', () {
      expect(PlaceLinkParser.parse('https://www.google.com/maps'), isNull);
      expect(PlaceLinkParser.parse('https://maps.app.goo.gl/abcdef'), isNull);
      expect(PlaceLinkParser.parse('Phewa Lake, Pokhara'), isNull);
    });

    test('rejects empty and whitespace input', () {
      expect(PlaceLinkParser.parse(''), isNull);
      expect(PlaceLinkParser.parse('   '), isNull);
    });

    test('tells a broken link apart from something that was not a link', () {
      // Drives two different messages, so the user knows which mistake they made.
      expect(
        PlaceLinkParser.looksLikeALink('https://maps.app.goo.gl/abcdef'),
        isTrue,
      );
      expect(
        PlaceLinkParser.looksLikeALink('https://x.com/@91.0,10.0'),
        isTrue,
      );
      expect(PlaceLinkParser.looksLikeALink('just some words'), isFalse);
      expect(PlaceLinkParser.looksLikeALink(''), isFalse);
    });
  });

  group('the icon a saved place carries', () {
    test('resolves a known key', () {
      expect(PlaceIcons.resolve('home'), Icons.home_rounded);
      expect(PlaceIcons.resolve('mountain'), Icons.terrain_rounded);
    });

    test('falls back to a pin for a place saved before icons existed', () {
      // Every record written before this feature has icon == null, so this is
      // the common case, not an edge case.
      expect(PlaceIcons.resolve(null), Icons.place_rounded);
    });

    test('falls back to a pin for a key this build does not know', () {
      // Forward compatibility: a record written by a newer build must still
      // load rather than throw on the list screen.
      expect(
        PlaceIcons.resolve('icon_from_a_future_version'),
        Icons.place_rounded,
      );
    });

    test('every advertised key resolves to its own icon', () {
      for (final key in PlaceIcons.keys) {
        expect(PlaceIcons.catalogue[key], isNotNull, reason: key);
      }
    });
  });

  group('the icon survives a save and reload', () {
    test('an icon round-trips through the model', () {
      final location = Location(
        name: 'Home',
        latitude: 28.2096,
        longitude: 83.9856,
        description: '',
        icon: 'home',
      );
      final restored = Location.fromJson(location.toJson());

      expect(restored.icon, 'home');
      expect(PlaceIcons.resolve(restored.icon), Icons.home_rounded);
    });

    test('a place with no icon still loads from the older on-disk shape', () {
      // The pre-existing shape must keep parsing, with the icon key absent.
      final restored = Location.fromJson({
        'id': 'abc',
        'name': 'Old place',
        'latitude': 28.0,
        'longitude': 83.0,
        'description': '',
        'radiusMeters': 100.0,
        'createdAt': DateTime(2024, 1, 1).toIso8601String(),
        'updatedAt': DateTime(2024, 1, 1).toIso8601String(),
      });

      expect(restored.icon, isNull);
      expect(PlaceIcons.resolve(restored.icon), Icons.place_rounded);
    });
  });

  group('the add-a-place screen', () {
    testWidgets('fits a phone without overflowing', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Add place'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the preview map gets the dark tile tone only in a dark '
        'theme', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(
        _host(const AddLocationScreen(), theme: AppTheme.dark()),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('place-map-tile-filter')),
        findsOneWidget,
      );

      await tester.pumpWidget(
        _host(const AddLocationScreen(), theme: AppTheme.light()),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('place-map-tile-filter')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a pasted link fills the coordinates', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Paste a Google Maps link'),
        'https://maps.google.com/?q=28.2096,83.9856',
      );
      await tester.tap(find.byTooltip('Use the coordinates from this link'));
      await tester.pumpAndSettle();

      // A link that just filled the coordinates opens them: hiding the fields
      // it filled would read as if nothing happened.
      expect(find.text('Hide coordinates'), findsOneWidget);
      // TextFormField is not a TextField subclass, so the widget has to be
      // read as a TextFormField to reach its controller.
      final lat = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Latitude'),
      );
      final lng = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Longitude'),
      );
      expect(lat.controller!.text, '28.209600');
      expect(lng.controller!.text, '83.985600');
    });

    testWidgets('a Maps pin also fills the name, without replacing user edits', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      Future<void> paste(String label) async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Paste a Google Maps link'),
          'https://www.google.com/maps/place/$label/@29,84,14z/data=!3d28.2!4d83.97',
        );
        await tester.tap(find.byTooltip('Use the coordinates from this link'));
        await tester.pumpAndSettle();
      }

      final name = find.widgetWithText(TextFormField, 'Name');
      await paste('Phewa+Lake');
      expect(tester.widget<TextFormField>(name).controller!.text, 'Phewa Lake');
      await tester.enterText(name, 'My own label');
      await paste('Lakeside');
      expect(
        tester.widget<TextFormField>(name).controller!.text,
        'My own label',
      );
      expect(
        tester
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Latitude'),
            )
            .controller!
            .text,
        '28.200000',
      );
    });

    testWidgets('a link with no coordinates says so', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.widgetWithText(TextField, 'Paste a Google Maps link'),
        'https://www.google.com/maps/place/Lakeside',
      );
      await tester.tap(find.byTooltip('Use the coordinates from this link'));
      await tester.pumpAndSettle();

      // Silence would leave the user thinking the button is broken.
      expect(
        find.text('No pin found. Paste a dropped pin or coordinates.'),
        findsOneWidget,
      );
    });

    testWidgets('picking an icon selects it', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      await _revealIcons(tester);

      Finder homeChoice() => find.byKey(const ValueKey('place-icon-home'));
      expect(
        _isSelected(tester, homeChoice()),
        isFalse,
        reason: 'nothing is chosen before the user picks',
      );

      await tester.tap(homeChoice());
      await tester.pumpAndSettle();

      expect(_isSelected(tester, homeChoice()), isTrue);

      // Choosing an icon replaces the choice rather than adding to it. `park`
      // is beyond the collapsed row, so the grid is opened to read it.
      await tester.scrollUntilVisible(
        moreIconAction(),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(moreIconAction());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-park')),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-park'))),
        isFalse,
      );
    });

    testWidgets('an existing place opens for editing with its icon chosen', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final existing = Location(
        name: 'Phewa Lake',
        latitude: 28.2096,
        longitude: 83.9856,
        description: 'north gate',
        icon: 'water',
      );

      await tester.pumpWidget(_host(AddLocationScreen(location: existing)));
      await tester.pumpAndSettle();

      expect(find.text('Edit place'), findsOneWidget);
      // Not `widgetWithText`: the name shows both as the field's value and as
      // its floating label, so that finder matches two ancestor paths.
      final name = tester.widget<TextFormField>(
        find.byType(TextFormField).first,
      );
      expect(name.controller!.text, 'Phewa Lake');
      // `water` is not in the collapsed first row, so the picker opens
      // expanded — an edit must not look like the choice was lost.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-water')),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      expect(find.text('Fewer icons'), findsOneWidget);
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-water'))),
        isTrue,
      );
    });

    testWidgets('saving without a name is refused and stays on the screen', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final locations = LocationProvider();

      await tester.pumpWidget(
        _host(const AddLocationScreen(), locations: locations),
      );
      await tester.pumpAndSettle();

      // Coordinates present, name missing.
      await tester.tap(find.byKey(const ValueKey('toggle-coordinates')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Latitude'),
        '28.2096',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Longitude'),
        '83.9856',
      );
      await tester.tap(find.byKey(const ValueKey('save-place')));
      await tester.pumpAndSettle();

      expect(find.text('Give it a name'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Add place'),
        ),
        findsOneWidget,
      );
      expect(locations.locations, isEmpty);
    });
  });

  group('form actions align with the section they control', () {
    testWidgets(
      'coordinates align with the fields and More icons stays in the Icon header',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);

        await tester.pumpWidget(
          _host(
            ChangeNotifierProvider(
              create: (_) => SettingsProvider(),
              child: const AddLocationScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fieldLeft = tester
            .getRect(find.widgetWithText(TextFormField, 'Name'))
            .left;

        // "Enter coordinates" is a fold toggle above its own fields; it was
        // drawn 16dp inside the button's own padding, at x=32.
        await tester.tap(find.byKey(const ValueKey('toggle-coordinates')));
        await tester.pumpAndSettle();
        expect(
          tester.getRect(find.text('Hide coordinates')).left,
          closeTo(fieldLeft, 1),
          reason: 'the action starts where the fields do',
        );

        // Keeping the action in the heading leaves only a small gap
        // between the icon grid and the place card in both states.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('toggle-more-icons')),
          200,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 60,
        );
        await tester.pumpAndSettle();
        final toggle = find.byKey(const ValueKey('toggle-more-icons'));
        for (final label in ['More icons', 'Fewer icons']) {
          final grid = tester.getRect(
            find.byKey(const ValueKey('place-icon-grid')),
          );
          final action = tester.getRect(toggle);
          final heading = tester.getRect(find.text('Icon'));
          final card = find.byKey(const ValueKey('place-card-choose'));
          expect(find.text(label), findsOneWidget);
          expect(heading.left, closeTo(fieldLeft, 1));
          expect(action.center.dy, closeTo(heading.center.dy, 1));
          expect(action.right, closeTo(grid.right, 1));
          expect(action.bottom, lessThanOrEqualTo(grid.top));
          // When expanded, the grid can push the next list item past
          // the viewport cache. Lay it out before comparing the edges.
          await tester.scrollUntilVisible(
            card,
            200,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          final bottom = tester.getBottomLeft(
            find.byKey(const ValueKey('place-icon-grid')),
          );
          expect(
            tester.getTopLeft(card).dy - bottom.dy,
            inInclusiveRange(0, 8),
          );
          await tester.ensureVisible(toggle);
          await tester.pumpAndSettle();
          await tester.tap(toggle);
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('the coordinates fold away until they are needed', () {
    testWidgets('a blank form starts with them hidden', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Enter coordinates'), findsOneWidget);
      expect(find.text('Hide coordinates'), findsNothing);
      // Tertiary: LAPIS text only, on the form's left edge (not centred).
      final disclosure = find.text('Enter coordinates');
      final tokens = AppTokens.of(tester.element(disclosure));
      expect(tester.widget<Text>(disclosure).style!.color, tokens.tertiary);
      expect(
        tester.getRect(disclosure).center.dx,
        lessThan(tester.getRect(find.byType(Scaffold)).center.dx),
        reason: 'the disclosure is left-aligned with the form content',
      );
      // Default finders skip offstage, so this asserts the fields are not
      // only absent from view — which the folded form intends — and not
      // merely invisible.
      expect(find.widgetWithText(TextFormField, 'Latitude'), findsNothing);
      expect(find.widgetWithText(TextFormField, 'Longitude'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a form opened WITH coordinates starts open', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(
        _host(
          const AddLocationScreen(
            initialLatitude: 28.2096,
            initialLongitude: 83.9856,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hide coordinates'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Latitude'), findsOneWidget);
    });

    testWidgets('"Enter coordinates" reveals the fields; Save waits for them', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      // A blank form cannot be saved: the button is disabled, not merely
      // refused after a tap.
      AppButton save() =>
          tester.widget<AppButton>(find.byKey(const ValueKey('save-place')));
      expect(save().onPressed, isNull);

      await tester.tap(find.byKey(const ValueKey('toggle-coordinates')));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Latitude'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Longitude'), findsOneWidget);
      expect(save().onPressed, isNull);

      // An out-of-range pair is not a place, so it does not enable the save.
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Latitude'),
        '123',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Longitude'),
        '83.9856',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Phewa Lake',
      );
      await tester.pumpAndSettle();
      expect(save().onPressed, isNull);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Latitude'),
        '28.2096',
      );
      await tester.pumpAndSettle();
      expect(
        save().onPressed,
        isNotNull,
        reason: 'a name and an in-range pair are all a place needs',
      );

      // The reveal removed nothing: the fold reverses.
      await tester.tap(find.text('Hide coordinates'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Latitude'), findsNothing);
    });

    for (final success in [true, false]) {
      testWidgets(
        'manual save result $success is independent of GPS permission',
        (tester) async {
          usePhoneLayout(tester, TestViewports.phonePortrait);
          final provider = _ManualPlaces();
          addTearDown(provider.dispose);
          await tester.pumpWidget(
            _host(const Scaffold(body: Text('Places')), locations: provider),
          );
          final closed = AddLocationScreen.show(
            tester.element(find.text('Places')),
            initialName: 'Patan Museum',
            initialLatitude: 27.6738,
            initialLongitude: 85.3253,
          );
          await tester.pumpAndSettle();
          final button = find.byKey(const ValueKey('save-place'));
          await tester.tap(button);
          await tester.tap(button);
          await tester.pump();
          expect(provider.writes, 1);
          expect(tester.widget<AppButton>(button).onPressed, isNull);
          provider.result.complete(success);
          await tester.pumpAndSettle();
          expect(find.text(provider.error), findsNothing);
          if (success) {
            expect(find.byType(AddLocationScreen), findsNothing);
            expect(await closed, isTrue);
          } else {
            expect(
              find.text('Couldn’t save this place. Try again.'),
              findsOneWidget,
            );
            expect(tester.widget<AppButton>(button).onPressed, isNotNull);
          }
        },
      );
    }

    testWidgets('a blank form cannot be saved at all', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final locations = LocationProvider();

      await tester.pumpWidget(
        _host(const AddLocationScreen(), locations: locations),
      );
      await tester.pumpAndSettle();

      // The state a fresh form starts in: folded, both fields empty.
      expect(find.text('Enter coordinates'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Latitude'), findsNothing);

      final save = tester.widget<AppButton>(
        find.byKey(const ValueKey('save-place')),
      );
      expect(
        save.onPressed,
        isNull,
        reason: 'the disabled style is the refusal: no tap, no dead end',
      );

      // Tapping a disabled button writes nothing and opens nothing.
      await tester.tap(find.byKey(const ValueKey('save-place')));
      await tester.pumpAndSettle();
      expect(locations.locations, isEmpty);
      expect(find.text('Hide coordinates'), findsNothing);
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('Add place'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an edited place keeps its coordinates on screen', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final existing = Location(
        name: 'Phewa Lake',
        latitude: 28.2096,
        longitude: 83.9856,
        description: '',
      );

      await tester.pumpWidget(_host(AddLocationScreen(location: existing)));
      await tester.pumpAndSettle();

      expect(find.text('Hide coordinates'), findsOneWidget);
      final lat = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Latitude'),
      );
      expect(lat.controller!.text, '28.209600');
    });
  });

  group('the icon picker opens one row, the rest on request', () {
    testWidgets('a fresh form shows one row and "More icons"', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      expect(find.text('More icons'), findsOneWidget);
      expect(find.text('Fewer icons'), findsNothing);
      // At 412dp the grid is six columns, so the first six catalogue keys
      // are on screen and the seventh is not.
      for (final key in PlaceIcons.keys.take(6)) {
        expect(
          find.byKey(ValueKey('place-icon-$key')),
          findsOneWidget,
          reason: '$key belongs to the collapsed first row',
        );
      }
      expect(
        find.byKey(ValueKey('place-icon-${PlaceIcons.keys[6]}')),
        findsNothing,
        reason: 'the collapsed picker is one row, not a clipped grid',
      );
    });

    testWidgets('"More icons" expands, "Fewer icons" collapses', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      await _revealIcons(tester);

      await tester.ensureVisible(moreIconAction());
      await tester.pumpAndSettle();
      await tester.tap(moreIconAction());
      await tester.pumpAndSettle();

      // Expanding pushes the action itself below the fold, so bring it back
      // before reading or tapping it again.
      await tester.scrollUntilVisible(
        find.text('Fewer icons'),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      expect(find.text('Fewer icons'), findsOneWidget);
      for (final key in PlaceIcons.keys) {
        expect(
          find.byKey(ValueKey('place-icon-$key')),
          findsOneWidget,
          reason: '$key must stay reachable',
        );
      }

      await tester.scrollUntilVisible(
        find.text('Fewer icons'),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fewer icons'));
      await tester.pumpAndSettle();

      expect(find.text('More icons'), findsOneWidget);
      expect(
        find.byKey(ValueKey('place-icon-${PlaceIcons.keys[6]}')),
        findsNothing,
      );
    });

    testWidgets('toggling the grid keeps the chosen icon', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      await _revealIcons(tester);

      // Choose from the collapsed row...
      await tester.tap(find.byKey(const ValueKey('place-icon-home')));
      await tester.pumpAndSettle();
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-home'))),
        isTrue,
      );

      // ...expand, choose beyond the first row, then collapse again. The
      // choice survives every fold in both directions.
      await tester.scrollUntilVisible(
        moreIconAction(),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(moreIconAction());
      await tester.pumpAndSettle();

      // The expanded grid pushed the first row up, so bring it back to read
      // its state before scrolling on to `train`.
      await tester.ensureVisible(find.byKey(const ValueKey('place-icon-home')));
      await tester.pumpAndSettle();
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-home'))),
        isTrue,
      );

      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-train')),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('place-icon-train')));
      await tester.pumpAndSettle();
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-train'))),
        isTrue,
      );

      await tester.scrollUntilVisible(
        find.text('Fewer icons'),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fewer icons'));
      await tester.pumpAndSettle();

      // Collapsing hides the cell, not the choice: re-opening shows it still
      // selected.
      await tester.scrollUntilVisible(
        moreIconAction(),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(moreIconAction());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-train')),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-train'))),
        isTrue,
        reason: 'collapsing must not drop the choice',
      );
    });
  });

  group('the notify distance is a 1-200 m slider', () {
    testWidgets('the notify section sits above the icon section', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      final notify = tester.getRect(find.text('Notify distance'));
      final icons = tester.getRect(find.text('Icon'));

      expect(
        notify.top,
        lessThan(icons.top),
        reason:
            'Notify distance is the setting with consequences; the icon is '
            'paint, and it does not outrank the setting on screen.',
      );
    });

    testWidgets('the slider is 1-200 m, defaults to 50, and shows the value', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('notify-distance')),
      );
      expect(slider.min, 1.0, reason: 'owner decision: 1-200, not 50-200');
      expect(slider.max, 200.0);
      expect(slider.value, 50.0);
      expect(slider.divisions, 199);
      expect(
        find.text('50 m'),
        findsOneWidget,
        reason: 'a slider alone cannot be read to the metre',
      );
      // No helper paragraph: Help is the only place for explanations.
      expect(find.textContaining('arrival alert'), findsNothing);
    });

    testWidgets('an edited place opens the slider at its stored distance', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final existing = Location(
        name: 'Phewa Lake',
        latitude: 28.2096,
        longitude: 83.9856,
        description: '',
        radiusMeters: 120,
      );

      await tester.pumpWidget(_host(AddLocationScreen(location: existing)));
      await tester.pumpAndSettle();

      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('notify-distance')),
      );
      expect(slider.value, 120.0);
      expect(find.text('120 m'), findsOneWidget);
    });
  });

  group('the map is honest before there is a location', () {
    testWidgets('a pristine form dims the preview under "Not set"', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('map-not-set')), findsOneWidget);
      expect(find.text('Not set'), findsOneWidget);
      // The attribution is still there: OSM's terms do not lapse because the
      // coordinates are missing.
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    });

    testWidgets('a pasted link clears the dim and fills the fields', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('map-not-set')), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Paste a Google Maps link'),
        'https://maps.google.com/?q=28.2096,83.9856',
      );
      await tester.tap(find.byTooltip('Use the coordinates from this link'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('map-not-set')), findsNothing);
      expect(find.textContaining('28.2096, 83.9856'), findsOneWidget);
    });

    testWidgets('typed coordinates clear the dim', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('toggle-coordinates')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('map-not-set')), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Latitude'),
        '28.2096',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Longitude'),
        '83.9856',
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('map-not-set')), findsNothing);
    });

    testWidgets(
      'a failed fix cannot fill a new place from cached coordinates',
      (tester) async {
        usePhoneLayout(tester, TestViewports.phonePortrait);
        final locations = _FixedFixProvider(_fix())
          ..result = LocationStatus.noFix;
        addTearDown(locations.dispose);
        await tester.pumpWidget(
          _host(const AddLocationScreen(), locations: locations),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('use-where-i-am')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('map-not-set')), findsOneWidget);
        expect(find.text('Could not get a location fix.'), findsOneWidget);
      },
    );

    testWidgets('coordinates typed during a slow fix win', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final locations = _FixedFixProvider(_fix())..wait = Completer<void>();
      addTearDown(locations.dispose);
      await tester.pumpWidget(
        _host(const AddLocationScreen(), locations: locations),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('use-where-i-am')));
      await tester.pumpAndSettle();
      expect(find.text('Finding location…'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('toggle-coordinates')));
      await tester.pumpAndSettle();
      final field = find.widgetWithText(TextFormField, 'Latitude');
      await tester.enterText(field, '28.2');
      locations.wait!.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<TextFormField>(field).controller!.text, '28.2');
      expect(find.text('Use where I am'), findsOneWidget);
    });

    testWidgets('a GPS fix clears the dim and fills the fields', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final locations = _FixedFixProvider(_fix());
      addTearDown(locations.dispose);

      await tester.pumpWidget(
        _host(const AddLocationScreen(), locations: locations),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('map-not-set')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('use-where-i-am')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('map-not-set')), findsNothing);
      // A fix that just arrived opens the coordinates, exactly like a link.
      expect(find.text('Hide coordinates'), findsOneWidget);
      final lat = tester.widget<TextFormField>(
        find.widgetWithText(TextFormField, 'Latitude'),
      );
      expect(lat.controller!.text, '27.717200');
    });
  });

  group('errors appear only after touch or Save', () {
    testWidgets('a pristine form shows no error text', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Give it a name'), findsNothing);
      expect(find.text('Needed'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('touching the name and clearing it shows the error', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      final name = find.widgetWithText(TextFormField, 'Name');
      await tester.enterText(name, 'Phewa');
      await tester.pumpAndSettle();
      expect(
        find.text('Give it a name'),
        findsNothing,
        reason: 'a valid name has nothing to report',
      );

      await tester.enterText(name, '');
      await tester.pumpAndSettle();
      expect(
        find.text('Give it a name'),
        findsOneWidget,
        reason: 'the field was touched, so its error is now live',
      );
    });
  });

  group('a chosen icon stays visible when the grid collapses', () {
    testWidgets('an icon beyond the first row is appended, not hidden', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      await _revealIcons(tester);

      // `bar` is the seventh key: outside a six-cell first row.
      await tester.scrollUntilVisible(
        moreIconAction(),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(moreIconAction());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-bar')),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('place-icon-bar')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Fewer icons'),
        120,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fewer icons'));
      await tester.pumpAndSettle();

      // The row is one row plus the chosen cell: collapsing must not make the
      // choice look dropped.
      expect(
        find.byKey(const ValueKey('place-icon-bar')),
        findsOneWidget,
        reason: 'the selected icon is always on screen',
      );
      expect(
        _isSelected(tester, find.byKey(const ValueKey('place-icon-bar'))),
        isTrue,
      );
    });
  });

  group('the icon grid is 5 or 6 columns wide', () {
    int columnsAt(WidgetTester tester) {
      final grid = tester.widget<GridView>(
        find.byKey(const ValueKey('place-icon-grid')),
      );
      final delegate =
          grid.gridDelegate as SliverGridDelegateWithFixedCrossAxisCount;
      return delegate.crossAxisCount;
    }

    testWidgets('5 columns at 360dp', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      // The grid is below the fold at this size and a ListView does not build
      // what it has not reached.
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-pin')),
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();

      expect(columnsAt(tester), 5);
      // One row is five cells: the sixth is behind "More icons".
      expect(
        find.byKey(ValueKey('place-icon-${PlaceIcons.keys[5]}')),
        findsNothing,
      );
    });

    testWidgets('6 columns at 412dp', (tester) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('place-icon-pin')),
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();

      expect(columnsAt(tester), 6);
      expect(
        find.byKey(ValueKey('place-icon-${PlaceIcons.keys[6]}')),
        findsNothing,
      );
    });
  });

  group('the form says what it will store', () {
    testWidgets('saving an edited place keeps its slider distance', (
      tester,
    ) async {
      usePhoneLayout(tester, TestViewports.phonePortrait);
      final locations = LocationProvider();
      addTearDown(locations.dispose);
      final existing = Location(
        id: 'place-1',
        name: 'Phewa Lake',
        latitude: 28.2096,
        longitude: 83.9856,
        description: '',
        radiusMeters: 120,
      );

      await tester.pumpWidget(
        _host(AddLocationScreen(location: existing), locations: locations),
      );
      await tester.pumpAndSettle();

      late List<Location> stored;
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('save-place')));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        stored = await StorageService().getAllLocations();
      });
      await tester.pumpAndSettle();

      expect(stored.single.radiusMeters, 120.0);
    });
  });

  group('the form at the smallest phone and 1.3x text', () {
    testWidgets('at 360dp and 1.3x nothing overflows', (tester) async {
      usePhoneLayout(tester, TestViewports.phoneSmall);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(_host(const AddLocationScreen()));
      await tester.pumpAndSettle();

      // The form scrolls at this size; every block still has to lay out.
      await tester.scrollUntilVisible(
        find.widgetWithText(TextFormField, 'Note (optional)'),
        160,
        scrollable: find.byType(Scrollable).first,
        maxScrolls: 80,
      );
      await tester.pumpAndSettle();

      expect(
        find.widgetWithText(TextFormField, 'Note (optional)'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('save-place')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
