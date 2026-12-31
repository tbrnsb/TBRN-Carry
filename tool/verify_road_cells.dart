import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:daily_companion/services/road_cell.dart';

/// Compare two offline map bundles using the *app's* decoder.
/// Run with dart tool/verify_road_cells.dart old/roads new/roads
void main(List<String> args) {
  if (args.length != 2) {
    throw ArgumentError('Pass the old and new road directories.');
  }
  final old = _Bundle(args.first);
  final updated = _Bundle(args.last);
  if (old.index.length != updated.index.length) {
    throw StateError('Different cell counts');
  }
  var labels = 0, paths = 0, points = 0;
  for (final key in old.index.keys) {
    final a = old.cell(key), b = updated.cell(key);
    if (a.labels.length != b.labels.length ||
        a.lines.length != b.lines.length) {
      throw StateError('Different geometry counts in $key');
    }
    for (var i = 0; i < a.labels.length; i++) {
      final x = a.labels[i], y = b.labels[i];
      if (x.name != y.name ||
          x.rank != y.rank ||
          x.point.latitude != y.point.latitude ||
          x.point.longitude != y.point.longitude) {
        throw StateError('Label $i in $key differs');
      }
    }
    labels += a.labels.length;
    paths += a.lines.length;
    for (var i = 0; i < a.lines.length; i++) {
      final x = a.lines[i], y = b.lines[i];
      if (x.rank != y.rank ||
          x.modes != y.modes ||
          x.points.length != y.points.length) {
        throw StateError('Line $i in $key differs');
      }
      for (var j = 0; j < x.points.length; j++) {
        final p = x.points[j], q = y.points[j];
        if (p.latitude != q.latitude || p.longitude != q.longitude) {
          throw StateError('Vertex $j of line $i in $key differs');
        }
      }
      points += x.points.length;
    }
  }
  stdout.writeln(
    'Matched ${old.index.length} cells, $labels labels, $paths lines, $points vertices.',
  );
  stdout.writeln(
    'Decoder time (ms) ${old.timer.elapsedMilliseconds} → ${updated.timer.elapsedMilliseconds}',
  );
}

class _Bundle {
  _Bundle(this.folder);
  final String folder;
  final timer = Stopwatch();
  late final index = jsonDecode(
    File('$folder/index.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  int? number;
  late Uint8List data;

  RoadCell cell(String key) {
    final record = (index[key] as List).cast<int>();
    if (number != record[0]) {
      number = record[0];
      data = File('$folder/$number.bin').readAsBytesSync();
    }
    final bytes = Uint8List.sublistView(data, record[1], record[1] + record[2]);
    timer.start();
    final result = RoadCell.decode(bytes);
    timer.stop();
    return result;
  }
}
