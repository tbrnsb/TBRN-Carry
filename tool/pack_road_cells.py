"""Losslessly pack independent Nepal road cells for lib/services/road_cell.dart.

Input is the original uncompressed sequence of <BHii> headers followed by
signed <hh> steps or UTF-8 names. All integers retain their original precision.
The high bit of the mode marks a label. Other modes store rank and access.
Repack a v1 snapshot without pyosmium: python tool/pack_road_cells.py OLD NEW
"""
import gzip
import json
from pathlib import Path
import struct
import sys


class _Bits:
    """Write most-significant bit first, padding only at the end of a cell."""

    def __init__(self):
        self.data = bytearray(b'NR2\0\0')
        self.bits = 0
        self.pending = 0

    def put(self, value, width):
        self.bits = (self.bits << width) | value
        self.pending += width
        while self.pending >= 8:
            self.pending -= 8
            self.data.append(self.bits >> self.pending)
            self.bits &= (1 << self.pending) - 1

    def sized(self, value, width):
        # The leading 1 is implicit. Zero is encoded by adding one upstream.
        size = value.bit_length() - 1
        if size >= 1 << width:
            raise ValueError('Road field too large')
        self.put(size, width)
        self.put(value - (1 << size), size)


def _positive(v):
    # Zigzag signed residuals followed by a bias of 1.
    return 2 * v + 1 if v >= 0 else -2 * v


def _step(v):
    # Prefix codes for the bit length of a step residual. Short codes
    # represent common small changes in direction. Large jumps have an
    # escape followed by their length. Keep in sync with _Bits.step in Dart.
    value = _positive(v)
    size = value.bit_length() - 1
    codes = ((14, 4), (4, 3), (0, 2), (1, 2), (5, 3), (6, 3), (30, 5), (62, 6))
    prefix, width = codes[size] if size < 8 else (1008 + size - 8, 10)
    return ((prefix << size) | (value - (1 << size)), width + size)


# Avoid a bit-length calculation for every bend in a road.
_STEPS = {v: _step(v) for v in range(-256, 256)}


def pack_cell(raw):
    bits = _Bits()
    count = pos = y = x = 0
    while pos < len(raw):
        mode, n, start_y, start_x = struct.unpack_from('<BHii', raw, pos)
        pos += 11
        count += 1
        if mode in (3, 15, 7):
            bits.put((3, 15, 7).index(mode), 2)
        else:
            bits.put(3, 2)
            bits.put(mode, 8)
        bits.sized(n, 4)
        bits.sized(_positive(start_y - y), 5)
        bits.sized(_positive(start_x - x), 5)
        y, x = start_y, start_x
        if mode & 128:
            for byte in raw[pos:pos+n]:
                bits.put(byte, 8)
            pos += n
            continue
        dy = dx = 0
        for _ in range(n - 1):
            v, u = struct.unpack_from('<hh', raw, pos)
            pos += 4
            # Predict 3/4 of the last step, separately per axis. This is
            # integer arithmetic so the decoder reconstructs exact points.
            a = v - ((dy * 3 + 2) >> 2)
            b = u - ((dx * 3 + 2) >> 2)
            bits.put(*(_STEPS.get(a) or _step(a)))
            bits.put(*(_STEPS.get(b) or _step(b)))
            dy, dx = v, u
            y += v
            x += u
    if bits.pending:
        bits.put(0, 8 - bits.pending)
    struct.pack_into('>H', bits.data, 3, count)
    return bits.data


def write_cells(target, cells):
    target.mkdir(parents=True, exist_ok=True)
    index = {}
    bucket = bytearray()
    number = 0
    for key, raw in cells:
        blob = pack_cell(raw)
        if bucket and len(bucket) + len(blob) > 640000:
            (target / f'{number}.bin').write_bytes(bucket)
            bucket.clear()
            number += 1
        index[key] = [number, len(bucket), len(blob)]
        bucket.extend(blob)
    (target / f'{number}.bin').write_bytes(bucket)
    (target / 'index.json').write_text(json.dumps(index, separators=(',', ':')))
    return number + 1


def legacy_cells(source):
    index = json.loads((source / 'index.json').read_text())
    current = None
    for key in sorted(index):
        number, offset, size = index[key]
        if current != number:
            bucket = (source / f'{number}.bin').read_bytes()
            current = number
        yield key, gzip.decompress(bucket[offset:offset+size])


if __name__ == '__main__':
    source, target = map(Path, sys.argv[1:])
    if target.exists() and any(target.iterdir()):
        sys.exit('Choose an empty output directory.')
    print(write_cells(target, legacy_cells(source)), 'files')
