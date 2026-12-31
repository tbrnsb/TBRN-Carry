"""Build the offline OSM road database. See assets/roads/NOTICE.txt for source.

Use Python 3 with pyosmium (pip install osmium). Run from the project root:
python tool/build_nepal_roads.py /path/to/nepal.osm.pbf assets/roads
"""
import collections
import pathlib
import struct
import sys
import tempfile

import osmium
from pack_road_cells import write_cells

source = pathlib.Path(sys.argv[1])
target = pathlib.Path(sys.argv[2])
target.mkdir(parents=True, exist_ok=True)
cells = collections.defaultdict(bytearray)
classes = {
    "motorway": (4, 3), "trunk": (4, 3), "primary": (7, 3),
    "secondary": (7, 2), "tertiary": (7, 2),
    "unclassified": (7, 1), "residential": (7, 1), "service": (7, 1),
    "living_street": (7, 1), "road": (7, 1), "track": (7, 0),
    "steps": (1, 0), "footway": (1, 0), "pedestrian": (1, 0),
    "cycleway": (2, 0), "path": (3, 0), "bridleway": (3, 0),
}
# Coordinates in 1e-5 degrees, about a metre. Each tile decodes independently.
def cell(level, p):
    if level == 0:
        return '0'
    unit = 2500 if level == 2 else 25000
    return f'{level}_{p[0] // unit}_{p[1] // unit}'


def emit(key, mode, line):
    if len(line) < 2:
        return
    y, x = line[0]
    b = cells[key]
    b.extend(struct.pack('<BHii', mode, len(line), y, x))
    for v, u in line[1:]:
        b.extend(struct.pack('<hh', v - y, u - x))
        y, x = v, u


def parts(line, level, mode):
    # Duplicate just the edge crossing the seam. No invented road follows
    # the cell boundary and parallel streets stay separate.
    last = line[0]
    key = cell(level, last)
    points = [last]
    step = (120, 20, 0)[level]
    for p in line[1:]:
        if p == last:
            continue
        dy, dx = abs(p[0] - last[0]), abs(p[1] - last[1])
        if max(dy, dx) > 32000:
            emit(key, mode, points)
            key, points, last = cell(level, p), [p], p
            continue
        new = cell(level, p)
        if new == key and p != line[-1] and max(dy, dx) < step:
            continue
        points.append(p)
        if new != key or len(points) >= 2048:
            emit(key, mode, points)
            if new != key:
                emit(new, mode, [last, p])
            key, points = new, [p]
        last = p
    emit(key, mode, points)


def location(loc):
    return round(loc.lat * 100000), round(loc.lon * 100000)


def label(node):
    rank = {'city': 3, 'town': 2, 'village': 1, 'suburb': 1,
            'neighbourhood': 0, 'hamlet': 0}.get(node.tags.get('place'))
    if rank is None:
        return
    name = node.tags.get('name:en') or node.tags.get('name')
    if not name:
        return
    text = name.encode('utf8')
    if len(text) > 120:
        return
    p = location(node.location)
    for level in range(3):
        if rank + level < 2:
            continue
        cells[cell(level, p)].extend(struct.pack('<BHii', 128 | rank, len(text), *p) + text)


with tempfile.TemporaryDirectory() as tmp:
    processor = (osmium.FileProcessor(str(source), osmium.osm.NODE | osmium.osm.WAY)
                 .with_locations('sparse_file_array,' + tmp + '/nodes')
                 .with_filter(osmium.filter.KeyFilter('highway', 'place')))
    count = 0
    for obj in processor:
        if obj.is_node():
            if 'place' in obj.tags:
                label(obj)
            continue
        t = obj.tags
        road = t.get('highway', '').removesuffix('_link')
        if road not in classes or t.get('area') == 'yes' or t.get('access') in ('no', 'private'):
            continue
        modes, rank = classes[road]
        for tag, bit in [('foot', 1), ('bicycle', 2), ('motor_vehicle', 4)]:
            if t.get(tag) in ('no', 'private'):
                modes &= ~bit
            elif t.get(tag) in ('yes', 'designated'):
                modes |= bit
        if not modes or len(obj.nodes) < 2 or any(not n.location.valid() for n in obj.nodes):
            continue
        line = [location(n.location) for n in obj.nodes]
        for level in range(3):
            if level == 0 and rank < 3 or level == 1 and rank < 2:
                continue
            parts(line, level, modes | (rank << 3))
        count += 1
        if count % 100000 == 0:
            print(count, 'ways', len(cells), 'cells', flush=True)

files = write_cells(target, ((key, cells[key]) for key in sorted(cells)))
print(count, 'ways', len(cells), 'cells', files, 'files')
