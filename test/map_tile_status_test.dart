import 'package:flutter_test/flutter_test.dart';

import 'package:daily_companion/screens/map/map_tile_status.dart';

/// The map's offline verdict, asserted as state rather than as a screenshot.
///
/// The line appears while nothing has loaded and at least one tile has failed;
/// one good tile is enough to say the connection works. That rule is what keeps
/// a stray 404 at the edge of a zoom level from being announced as an outage.
void main() {
  test('a failure with nothing loaded is an outage', () {
    final status = MapTileStatus();
    expect(status.unavailable, isFalse, reason: 'nothing has failed yet');
    expect(status.markFailed(), isTrue);
    expect(status.unavailable, isTrue);
  });

  test('a second failure does not ask for a second rebuild', () {
    final status = MapTileStatus()..markFailed();
    expect(status.markFailed(), isFalse);
    expect(status.unavailable, isTrue);
  });

  test('one loaded tile silences earlier failures', () {
    final status = MapTileStatus()..markFailed();
    expect(status.unavailable, isTrue);
    expect(status.markLoaded(), isTrue);
    expect(status.unavailable, isFalse);
    // A later failure cannot re-raise it: the map is reachable.
    status.markFailed();
    expect(status.unavailable, isFalse);
  });

  test('reset asks the question again, for the Retry action', () {
    final status = MapTileStatus()
      ..markFailed()
      ..markLoaded();
    status.reset();
    expect(status.failed, isFalse);
    expect(status.loaded, isFalse);
    expect(status.unavailable, isFalse);
  });
}
