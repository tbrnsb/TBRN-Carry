import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

typedef RoadLabel = ({LatLng point, String name, int rank});
typedef RoadLine = ({List<LatLng> points, int rank, int modes});

/// One independently packed cell. Never decode the whole country into memory.
/// See tool/pack_road_cells.py for the corresponding integer encoder.
class RoadCell {
  const RoadCell(this.lines, this.labels);
  final List<RoadLine> lines;
  final List<RoadLabel> labels;

  static RoadCell decode(Uint8List packed) {
    if (packed.length >= 5 &&
        packed[0] == 0x4e &&
        packed[1] == 0x52 &&
        packed[2] == 0x32) {
      return _readPacked(packed);
    }
    // Older offline bundles used gzip with fixed-width fields.
    final bytes = Uint8List.fromList(gzip.decode(packed));
    final data = ByteData.sublistView(bytes);
    final lines = <RoadLine>[];
    final labels = <RoadLabel>[];
    for (var i = 0; i < bytes.length;) {
      final mode = bytes[i];
      final count = data.getUint16(i + 1, Endian.little);
      var y = data.getInt32(i + 3, Endian.little);
      var x = data.getInt32(i + 7, Endian.little);
      i += 11;
      final point = LatLng(y / 100000, x / 100000);
      if (mode & 128 != 0) {
        labels.add((
          point: point,
          rank: mode & 3,
          name: utf8.decode(Uint8List.sublistView(bytes, i, i + count)),
        ));
        i += count;
      } else {
        final path = [point];
        for (var j = 1; j < count; j++) {
          y += data.getInt16(i, Endian.little);
          x += data.getInt16(i + 2, Endian.little);
          i += 4;
          path.add(LatLng(y / 100000, x / 100000));
        }
        lines.add((points: path, rank: mode >> 3, modes: mode & 7));
      }
    }
    return RoadCell(lines, labels);
  }

  static RoadCell _readPacked(Uint8List packed) {
    final bits = _Bits(packed);
    final lines = <RoadLine>[];
    final labels = <RoadLabel>[];
    final entries = packed[3] << 8 | packed[4];
    var y = 0, x = 0;
    for (var i = 0; i < entries; i++) {
      final key = bits.read(2);
      final mode = key == 3 ? bits.read(8) : const [3, 15, 7][key];
      final count = bits.sized(4);
      y += _signed(bits.sized(5));
      x += _signed(bits.sized(5));
      final first = LatLng(y / 100000, x / 100000);
      if (mode & 128 != 0) {
        final name = Uint8List(count);
        for (var j = 0; j < count; j++) {
          name[j] = bits.read(8);
        }
        labels.add((point: first, name: utf8.decode(name), rank: mode & 3));
        continue;
      }
      if (count < 2) throw const FormatException('Invalid road point count');
      final path = List<LatLng>.filled(count, first);
      var dy = 0, dx = 0;
      for (var j = 1; j < count; j++) {
        dy = ((dy * 3 + 2) >> 2) + bits.step();
        dx = ((dx * 3 + 2) >> 2) + bits.step();
        y += dy;
        x += dx;
        path[j] = LatLng(y / 100000, x / 100000);
      }
      lines.add((points: path, rank: mode >> 3, modes: mode & 7));
    }
    if (!bits.finished) throw const FormatException('Invalid road cell size');
    return RoadCell(lines, labels);
  }
}

// Unbias the positive magnitude, then undo zigzag encoding.
int _signed(int n) => n.isOdd ? n >> 1 : -(n >> 1);

class _Bits {
  _Bits(this.bytes);

  final Uint8List bytes;
  int _next = 5;
  int _value = 0;
  int _pending = 0;

  bool get finished => _next == bytes.length && _pending < 8 && _value == 0;

  @pragma('vm:prefer-inline')
  int read(int width) {
    while (_pending < width) {
      if (_next == bytes.length) {
        throw const FormatException('Incomplete road cell');
      }
      _value = (_value << 8) | bytes[_next++];
      _pending += 8;
    }
    _pending -= width;
    final value = _value >> _pending;
    _value &= (1 << _pending) - 1;
    return value;
  }

  int sized(int width) {
    final n = read(width);
    return (1 << n) | read(n);
  }

  // Decode the width prefix before reading the residual's low bits.
  // Most steps use the shortest codes (00 for 2, 01 for 3).
  // Cache all complete residuals that fit within the next 10 bits.
  // 0 means the code is longer or incomplete. Use the normal parser then.
  static final _short = Int16List.fromList(
    List.generate(1024, (index) {
      final bits = _Bits(Uint8List(0))
        .._value = index
        .._pending = 10;
      final size = bits._stepSize();
      if (size > bits._pending) return 0;
      final value = _signed((1 << size) | bits.read(size));
      return (value << 4) | (10 - bits._pending);
    }),
  );

  @pragma('vm:prefer-inline')
  int step() {
    while (_pending < 10 && _next < bytes.length) {
      _value = (_value << 8) | bytes[_next++];
      _pending += 8;
    }
    if (_pending >= 10) {
      final code = _short[_value >> (_pending - 10)];
      if (code != 0) {
        _pending -= code & 15;
        _value &= (1 << _pending) - 1;
        return code >> 4;
      }
    }
    final size = _stepSize();
    return _signed((1 << size) | read(size));
  }

  int _stepSize() => switch (read(2)) {
    0 => 2,
    1 => 3,
    2 => read(1) == 0 ? 1 : 4,
    _ => _longStep(),
  };

  int _longStep() {
    if (read(1) == 0) return 5;
    if (read(1) == 0) return 0;
    if (read(1) == 0) return 6;
    if (read(1) == 0) return 7;
    return 8 + read(4);
  }
}
