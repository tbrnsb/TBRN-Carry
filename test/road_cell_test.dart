import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:daily_companion/services/road_cell.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Two roads with opposite steps, a tile seam and a Nepali place label.
  // Same source records in the old layout and from pack_road_cells.py.
  final original = base64Decode(
    'HwcAOEgqADgsggD+/wAAAQD//wAA1HsshAnGHgAeAPn/BQCBBgAsSioAnCyCAOCkmOCksA8CACxKKgCcLIIACwDy/w==',
  );
  final packed = base64Decode(
    'TlIyAAPHy7KSDjgEWHEOGI/fvV/v3qP4Laz93P3+y5fuYnAlP9srwZtwUkxwUlgiACvc',
  );
  test('NR2 preserves every coordinate, mode, rank and label', () {
    final old = RoadCell.decode(Uint8List.fromList(gzip.encode(original)));
    final next = RoadCell.decode(packed);
    expect(next.labels.single.name, 'घर');
    expect(next.labels, old.labels);
    expect(next.lines, hasLength(2));
    for (var i = 0; i < old.lines.length; i++) {
      final a = old.lines[i], b = next.lines[i];
      expect(b.modes, a.modes);
      expect(b.rank, a.rank);
      expect(b.points, a.points);
    }
  });

  test('partial and overlong NR2 cells are rejected', () {
    final cut = Uint8List.sublistView(packed, 0, packed.length - 1);
    final long = Uint8List.fromList([...packed, 0]);
    expect(() => RoadCell.decode(cut), throwsFormatException);
    expect(() => RoadCell.decode(long), throwsFormatException);
  });
}
