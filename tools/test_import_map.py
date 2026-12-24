"""Tests for tools/import_map.py. Run: python3 -m unittest discover -s tools -p 'test_import_map.py'

The fixtures in tools/import_map_fixtures/ are SYNTHETIC (a made-up hill, lake, forest and village near Szurpily),
written by `python3 tools/test_import_map.py --make-fixtures`; the importer turns them into the committed sample
map tests/fixtures/maps/sample_map.tres that the GDScript tests load. After an intended importer change, re-run
`--make-fixtures` and commit both.

The operational fixtures (TASK-092a) are SYNTHETIC too: a made-up coast, lake, forest, town and wetland around
54.5 N 22.5 E, where four 0.5-degree OSM tiles meet. `fixture_op_elements` is the whole area; `fake_overpass` cuts
it into tiles the way the Overpass API answers a bbox query (whole ways and relations that touch the bbox), and
`--make-fixtures` writes the 0.5-degree tiles into tools/import_map_fixtures/op_cache/osm/, the DEM into
op_dem.tif and the golden map tests/fixtures/maps/sample_op_map.tres.
"""
import base64
import contextlib
import io
import json
import math
import re
import shutil
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path
from typing import Iterator, Optional

sys.path.insert(0, str(Path(__file__).resolve().parent))
import import_map  # noqa: E402
import import_map_buildings as buildings  # noqa: E402
import import_map_rail as rail  # noqa: E402
import import_map_rail_lines as rail_lines  # noqa: E402
import import_map_roads as roads  # noqa: E402
import import_map_town as town  # noqa: E402
import import_map_water as water  # noqa: E402
import osm_pbf  # noqa: E402

REPO = Path(__file__).resolve().parent.parent
FIXTURES = Path(__file__).resolve().parent / "import_map_fixtures"
DEM_FIXTURE = FIXTURES / "sample_dem.tif"
OSM_FIXTURE = FIXTURES / "sample_osm.json"
SAMPLE_MAP = REPO / "tests" / "fixtures" / "maps" / "sample_map.tres"
SAMPLE_ARGS = ["--center=54.2,22.9", "--size=6x5", "--hex=250", "--name=sample_map", "--display-name=Sample (synthetic)"]
OP_CACHE = FIXTURES / "op_cache"
OP_DEM_FIXTURE = FIXTURES / "op_dem.tif"
SAMPLE_OP_MAP = REPO / "tests" / "fixtures" / "maps" / "sample_op_map.tres"
OP_SEED = "54.52,22.44"  # in the sea north-west of the synthetic coast
OP_COUNTRIES = "PL:54.47,22.47,LT:54.52,22.57"  # west and east of the synthetic border
OP_ARGS = ["--profile=operational", "--center=54.5,22.5", "--size=10x8", "--hex=1000", "--name=sample_op_map",
           "--display-name=Operational sample (synthetic)", "--sea-seed=%s" % OP_SEED,
           "--countries=%s" % OP_COUNTRIES]  # fmt: skip
# Synthetic operational DEM grid (pixel-is-point), ~110 x 100 m pixels.
OP_DEM_LAT0, OP_DEM_LON0 = 54.55, 22.38
OP_DEM_DLAT, OP_DEM_DLON = 0.001, 0.0015
OP_DEM_ROWS, OP_DEM_COLS = 101, 161

# Synthetic DEM grid: pixel centres (pixel-is-point) from (DEM_LAT0, DEM_LON0) going south / east.
DEM_LAT0, DEM_LON0 = 54.21, 22.88
DEM_DLAT, DEM_DLON = 0.0005, 0.001
DEM_ROWS, DEM_COLS = 41, 41


def synthetic_height(lat: float, lon: float) -> float:
    """A hill in the north-east, a bowl in the south-west (under the lake), a gentle slope; like the Copernicus
    DSM it includes a 15 m forest canopy (over the forest of `fixture_osm`, not its clearing)."""
    in_forest = 54.2000 < lat < 54.2055 and 22.8860 < lon < 22.9010
    in_clearing = 54.2015 < lat < 54.2040 and 22.8925 < lon < 22.8965
    canopy = 15.0 if in_forest and not in_clearing else 0.0
    hill = 60.0 * math.exp(-(((lat - 54.203) / 0.0015) ** 2 + ((lon - 22.909) / 0.0025) ** 2))
    bowl = 8.0 * math.exp(-(((lat - 54.197) / 0.002) ** 2 + ((lon - 22.892) / 0.003) ** 2))
    return 150.0 + (lat - 54.19) * 400.0 + hill - bowl + canopy


def write_geotiff(path: Path, rows: list, lat0: float, lon0: float, dlat: float, dlon: float,
                  tile: int = 16, predictor: int = 3) -> None:  # fmt: skip
    """Tiled, deflated float32 GeoTIFF (little endian, pixel-is-point) like the Copernicus COGs."""
    height, width = len(rows), len(rows[0])
    across, down = -(-width // tile), -(-height // tile)
    blocks = []
    for bj in range(down):
        for bi in range(across):
            values = []
            for j in range(bj * tile, bj * tile + tile):
                for i in range(bi * tile, bi * tile + tile):
                    values.append(rows[j][i] if j < height and i < width else 0.0)
            raw = bytearray()
            for r in range(tile):
                row = values[r * tile : (r + 1) * tile]
                if predictor == 3:
                    be = struct.pack(">%df" % tile, *row)
                    planes = bytearray(be[k::4][i] for k in range(4) for i in range(tile))
                    raw.extend(bytes((planes[i] - (planes[i - 1] if i else 0)) & 0xFF for i in range(len(planes))))
                else:
                    raw.extend(struct.pack("<%df" % tile, *row))
            blocks.append(zlib.compress(bytes(raw), 9))
    entries = []  # (tag, type, values)
    entries += [(256, 3, [width]), (257, 3, [height]), (258, 3, [32]), (259, 3, [8]), (262, 3, [1])]
    entries += [(277, 3, [1]), (284, 3, [1]), (317, 3, [predictor]), (322, 3, [tile]), (323, 3, [tile])]
    entries += [(324, 4, None), (325, 4, [len(b) for b in blocks]), (339, 3, [3])]
    entries += [(33550, 12, [dlon, dlat, 0.0]), (33922, 12, [0.0, 0.0, 0.0, lon0, lat0, 0.0])]
    entries += [(34735, 3, [1, 1, 0, 3, 1024, 0, 1, 2, 1025, 0, 1, 2, 2048, 0, 1, 4326])]
    codes = {3: "H", 4: "I", 12: "d"}
    data_start = 8 + 2 + 12 * len(entries) + 4  # header + IFD; out-of-line values follow, then the blocks
    counts = {tag: (len(blocks) if values is None else len(values)) for tag, _, values in entries}
    sizes = [struct.calcsize(codes[typ]) * counts[tag] for tag, typ, _ in entries]
    offsets = []
    pos = data_start + sum(s for s in sizes if s > 4)
    for b in blocks:
        offsets.append(pos)
        pos += len(b)
    extra = bytearray()
    ifd = bytearray(struct.pack("<H", len(entries)))
    for tag, typ, values in entries:
        values = offsets if values is None else values
        packed = struct.pack("<%d%s" % (len(values), codes[typ]), *values)
        if len(packed) <= 4:
            ifd += struct.pack("<HHI", tag, typ, len(values)) + packed.ljust(4, b"\0")
        else:
            ifd += struct.pack("<HHII", tag, typ, len(values), data_start + len(extra))
            extra += packed
    ifd += struct.pack("<I", 0)
    with open(path, "wb") as f:
        f.write(b"II" + struct.pack("<HI", 42, 8) + bytes(ifd) + bytes(extra) + b"".join(blocks))


def fixture_osm() -> dict:
    """Synthetic Overpass answer: lake, forest multipolygon with a clearing, village, fields, wetland, a road, a
    river crossing it, plus a track and an unnamed stream that are not rule roads / rivers."""
    elements = []
    next_node = [1000]

    def ring(points: list) -> list:
        ids = []
        for lat, lon in points:
            next_node[0] += 1
            elements.append({"type": "node", "id": next_node[0], "lat": lat, "lon": lon})
            ids.append(next_node[0])
        return ids

    def box(s: float, w: float, n: float, e: float) -> list:
        ids = ring([(s, w), (s, e), (n, e), (n, w)])
        return ids + [ids[0]]

    elements.append({"type": "way", "id": 1, "nodes": box(54.1950, 22.8875, 54.1985, 22.8960), "tags": {"natural": "water"}})
    outer = ring([(54.2000, 22.8860), (54.2000, 22.9010), (54.2055, 22.9010), (54.2055, 22.8860)])
    elements.append({"type": "way", "id": 2, "nodes": outer[:3]})
    elements.append({"type": "way", "id": 3, "nodes": [outer[0]] + list(reversed(outer[2:]))})
    elements.append({"type": "way", "id": 4, "nodes": box(54.2015, 22.8925, 54.2040, 22.8965)})
    elements.append({"type": "relation", "id": 5, "tags": {"type": "multipolygon", "landuse": "forest"},
                     "members": [{"type": "way", "ref": 2, "role": "outer"}, {"type": "way", "ref": 3, "role": "outer"},
                                 {"type": "way", "ref": 4, "role": "inner"}]})  # fmt: skip
    elements.append({"type": "way", "id": 6, "nodes": box(54.1950, 22.9000, 54.1985, 22.9070), "tags": {"landuse": "residential"}})
    elements.append({"type": "way", "id": 7, "nodes": box(54.1945, 22.9070, 54.2000, 22.9140), "tags": {"landuse": "farmland"}})
    elements.append({"type": "way", "id": 8, "nodes": box(54.1950, 22.8960, 54.1975, 22.9000), "tags": {"natural": "wetland"}})
    elements.append({"type": "way", "id": 9, "nodes": ring([(54.1990, 22.8860), (54.1990, 22.9140)]), "tags": {"highway": "secondary"}})
    elements.append({"type": "way", "id": 10, "nodes": ring([(54.2060, 22.9035), (54.2000, 22.9040), (54.1940, 22.9030)]),
                     "tags": {"waterway": "river", "name": "Rzeka (synthetic)"}})  # fmt: skip
    elements.append({"type": "way", "id": 11, "nodes": ring([(54.2050, 22.8870), (54.1960, 22.8870)]), "tags": {"waterway": "stream"}})
    elements.append({"type": "way", "id": 12, "nodes": ring([(54.2045, 22.9100), (54.1950, 22.9120)]), "tags": {"highway": "track"}})
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)", "elements": elements}


def synthetic_op_height(lat: float, lon: float) -> float:
    """A gentle slope up to the south-east, a steep hill (relief > 60 m within a 1 km hex) north of the forest."""
    hill = 160.0 * math.exp(-(((lat - 54.515) / 0.004) ** 2 + ((lon - 22.505) / 0.007) ** 2))
    return 5.0 + (54.55 - lat) * 200.0 + (lon - 22.38) * 50.0 + hill


def fixture_op_elements() -> dict:
    """The whole synthetic operational area (one Overpass-like answer, before tiling)."""
    elements = []
    next_node = [5000]

    def line(points: list) -> list:
        ids = []
        for lat, lon in points:
            next_node[0] += 1
            elements.append({"type": "node", "id": next_node[0], "lat": lat, "lon": lon})
            ids.append(next_node[0])
        return ids

    def box(s: float, w: float, n: float, e: float) -> list:
        ids = line([(s, w), (s, e), (n, e), (n, w)])
        return ids + [ids[0]]

    def way(way_id: int, nodes: list, tags: dict = None) -> None:
        element = {"type": "way", "id": way_id, "nodes": nodes}
        if tags:
            element["tags"] = tags
        elements.append(element)

    # The coast: land on the left (OSM rule), so walking south-west the sea lies to the north-west.
    way(100, line([(54.545, 22.52), (54.515, 22.47), (54.495, 22.40)]), {"natural": "coastline"})
    way(101, box(54.470, 22.550, 54.480, 22.575), {"natural": "water"})
    way(102, box(54.525, 22.400, 54.545, 22.440), {"natural": "water", "water": "lagoon"})  # a lagoon in the sea
    outer = line([(54.471, 22.43), (54.471, 22.53), (54.492, 22.53), (54.492, 22.43)])
    way(111, outer[:3])
    way(112, [outer[0]] + list(reversed(outer[2:])))
    way(113, box(54.478, 22.46, 54.485, 22.48))
    elements.append({"type": "relation", "id": 110, "tags": {"type": "multipolygon", "landuse": "forest"},
                     "members": [{"type": "way", "ref": 111, "role": "outer"}, {"type": "way", "ref": 112, "role": "outer"},
                                 {"type": "way", "ref": 113, "role": "inner"}]})  # fmt: skip
    way(120, box(54.494, 22.535, 54.512, 22.565), {"landuse": "residential"})
    way(121, box(54.500, 22.540, 54.504, 22.550), {"landuse": "industrial"})
    way(122, box(54.505, 22.566, 54.530, 22.580), {"landuse": "military"})  # not urban at the operational scale
    way(130, box(54.468, 22.500, 54.476, 22.540), {"natural": "wetland"})
    way(131, box(54.500, 22.420, 54.530, 22.460), {"landuse": "farmland"})  # plains, never fields
    # Fields and a meadow inland between the forest and the coast (the tactical layer's lu1 tiles; operational: plains).
    way(132, box(54.494, 22.470, 54.508, 22.515), {"landuse": "farmland"})
    way(133, box(54.509, 22.495, 54.515, 22.515), {"landuse": "meadow"})
    way(134, box(54.476, 22.440, 54.486, 22.455), {"landuse": "farmland"})  # under the forest: forest wins
    way(140, line([(54.488, 22.40), (54.4885, 22.50), (54.489, 22.60)]), {"highway": "primary", "ref": "S61"})
    way(141, line([(54.530, 22.450), (54.470, 22.455)]), {"highway": "tertiary"})
    way(150, line([(54.540, 22.545), (54.500, 22.520), (54.460, 22.515)]), {"waterway": "river", "name": "Rzeka"})
    way(151, line([(54.520, 22.570), (54.470, 22.585)]), {"waterway": "stream", "name": "Struga"})
    # The border: its southern half is tagged (what the land-cover tiles cache), the northern half is an untagged
    # member of the country relation (found only by the borders-only query). Poland lies west of it, Lithuania east.
    border = line([(54.400, 22.525), (54.500, 22.535)])
    way(160, border, {"boundary": "administrative", "admin_level": "2"})
    way(161, [border[-1]] + line([(54.600, 22.600)]))
    elements.append({"type": "relation", "id": 170, "tags": {"type": "boundary", "boundary": "administrative",
                                                              "admin_level": "2"},
                     "members": [{"type": "way", "ref": 160, "role": "outer"}, {"type": "way", "ref": 161, "role": "outer"}]})  # fmt: skip
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)", "elements": elements}


def _segment_touches(a: tuple, b: tuple, s: float, w: float, n: float, e: float) -> bool:
    """Whether the segment a-b (lat, lon) touches the bbox (Liang-Barsky clipping)."""
    t0, t1 = 0.0, 1.0
    dlat, dlon = b[0] - a[0], b[1] - a[1]
    for p, q in ((-dlon, a[1] - w), (dlon, e - a[1]), (-dlat, a[0] - s), (dlat, n - a[0])):
        if p == 0.0:
            if q < 0.0:
                return False
            continue
        t = q / p
        if p < 0.0:
            t0 = max(t0, t)
        else:
            t1 = min(t1, t)
        if t0 > t1:
            return False
    return True


def fake_overpass(whole: dict, s: float, w: float, n: float, e: float) -> dict:
    """What Overpass answers for the bbox with `(._;>;); out body;`: every way that touches it and every relation
    with such a member way, complete (all member ways, all their nodes), nodes then ways then relations by id."""
    nodes = {el["id"]: el for el in whole["elements"] if el["type"] == "node"}
    ways = {el["id"]: el for el in whole["elements"] if el["type"] == "way"}
    relations = [el for el in whole["elements"] if el["type"] == "relation"]
    picked = set()
    for way_id, way in ways.items():
        pts = [(nodes[k]["lat"], nodes[k]["lon"]) for k in way["nodes"]]
        if any(_segment_touches(a, b, s, w, n, e) for a, b in zip(pts, pts[1:])):
            picked.add(way_id)
    rels = [r for r in relations if any(m["ref"] in picked for m in r["members"] if m["type"] == "way")]
    for rel in rels:
        picked.update(m["ref"] for m in rel["members"] if m["type"] == "way" and m["ref"] in ways)
    node_ids = sorted({k for way_id in picked for k in ways[way_id]["nodes"]})
    elements = [nodes[k] for k in node_ids] + [ways[k] for k in sorted(picked)] + sorted(rels, key=lambda r: r["id"])
    return {"version": 0.6, "generator": whole["generator"], "elements": elements}


def fake_border_overpass(whole: dict, s: float, w: float, n: float, e: float) -> dict:
    """What Overpass answers for `border_query`: the ways of the country relations that touch the bbox (untagged
    members included) and their nodes, no relations."""
    nodes = {el["id"]: el for el in whole["elements"] if el["type"] == "node"}
    ways = {el["id"]: el for el in whole["elements"] if el["type"] == "way"}
    picked = set()
    for rel in (el for el in whole["elements"] if el["type"] == "relation"):
        tags = rel.get("tags", {})
        if tags.get("boundary") != "administrative" or tags.get("admin_level") != "2":
            continue
        for member in rel["members"]:
            pts = [(nodes[k]["lat"], nodes[k]["lon"]) for k in ways[member["ref"]]["nodes"]]
            if any(_segment_touches(a, b, s, w, n, e) for a, b in zip(pts, pts[1:])):
                picked.add(member["ref"])
    node_ids = sorted({k for way_id in picked for k in ways[way_id]["nodes"]})
    elements = [nodes[k] for k in node_ids] + [ways[k] for k in sorted(picked)]
    return {"version": 0.6, "generator": whole["generator"], "elements": elements}


def fake_landuse_overpass(whole: dict, s: float, w: float, n: float, e: float) -> dict:
    """What Overpass answers for `landuse_query`: the areas with an A / G tag of the land-use table that touch the
    bbox, with their nodes (`fake_overpass` on the matching elements only)."""
    keep = [el for el in whole["elements"] if el["type"] == "node"
            or import_map.cover_class(el.get("tags", {}), import_map._LANDUSE_TAG_CLASSES)]  # fmt: skip
    return fake_overpass({"generator": whole["generator"], "elements": keep}, s, w, n, e)


def fixture_road_elements() -> list:
    """The minor roads the synthetic layer's rd1 tiles hold on top of the fixture's own highway ways (the real op1
    tiles have major roads only): a dirt track, a paved service road with a width tag and a footpath."""
    nodes = {9001: (54.505, 22.440), 9002: (54.503, 22.480), 9003: (54.500, 22.520), 9004: (54.480, 22.470),
             9005: (54.485, 22.500), 9006: (54.510, 22.540), 9007: (54.512, 22.560)}  # fmt: skip
    elements: list = [{"type": "node", "id": n, "lat": lat, "lon": lon} for n, (lat, lon) in sorted(nodes.items())]
    elements += [
        {"type": "way", "id": 9101, "nodes": [9001, 9002, 9003], "tags": {"highway": "track", "surface": "dirt"}},
        {"type": "way", "id": 9102, "nodes": [9004, 9005], "tags": {"highway": "service", "width": "4", "layer": "1"}},
        {"type": "way", "id": 9103, "nodes": [9006, 9007], "tags": {"highway": "footway"}},
    ]
    return elements


def fake_roads_overpass(whole: dict, s: float, w: float, n: float, e: float) -> dict:
    """What Overpass answers for `roads_query`: the highway ways of `LAYER_ROAD_HIGHWAYS` that touch the bbox, with
    their nodes (the fixture's own tertiary way is in op1 as well: the importer must keep it once)."""
    classes = tuple(import_map.LAYER_ROAD_HIGHWAYS)
    keep = [el for el in whole["elements"] + fixture_road_elements() if el["type"] == "node"
            or el.get("tags", {}).get("highway", "").replace("_link", "") in classes]  # fmt: skip
    return fake_overpass({"generator": whole["generator"], "elements": keep}, s, w, n, e)


def building_layout() -> "import_map.HexLayout":
    """The layout of the synthetic layer (TacticalLayerTest.ARGS: 36 x 28 hexes of 250 m around 54.5 N 22.5 E)."""
    return import_map.HexLayout.centred(36, 28, 250.0, *import_map.to_utm(54.5, 22.5, 34))


def fixture_building_elements() -> list:
    """Synthetic buildings of the synthetic layer (TASK-193), as Overpass answers `buildings_query` (`out geom`),
    placed in local metres (x east, y north of tile (0, 0)'s centre) around hex centres of the layer and turned into
    latitude / longitude through UTM 34N (exact floats, so the 0.1 m snap is exact). Corners sit 3 cm past whole
    decimetres."""
    layout = building_layout()

    def at(col: int, row: int, dx: float, dy: float) -> dict:
        e, n = layout.centre(col, row)
        lat, lon = import_map.from_utm(e + dx + 0.03, n + dy + 0.03, 34)
        return {"lat": lat, "lon": lon}

    def ring(col: int, row: int, corners: list) -> list:
        return [at(col, row, x, y) for x, y in corners] + [at(col, row, *corners[0])]

    def box(w: float, h: float) -> list:
        return [(0.0, 0.0), (w, 0.0), (w, h), (0.0, h)]  # counter-clockwise (x east, y north)

    def way(i: int, geometry: list, tags: dict) -> dict:
        return {"type": "way", "id": i, "nodes": list(range(i * 100, i * 100 + len(geometry))), "geometry": geometry,
                "tags": tags}  # fmt: skip

    # The 10 x 8 m house is drawn clockwise, with an extra vertex half way along its north side.
    house = [(0.0, 0.0), (0.0, 8.0), (5.0, 8.0), (10.0, 8.0), (10.0, 0.0)]
    edge_e, _ = layout.centre(16, 2)
    west_e, _ = layout.centre(15, 2)
    half = (edge_e - west_e) / 2.0  # the shared edge of hexes (15, 2) and (16, 2): the border of chunks 0 and 1
    elements = [
        way(1001, ring(4, 4, house), {"building": "house", "building:levels": "2", "height": "7.5",
                                      "building:material": "brick", "roof:shape": "gabled", "roof:colour": "#aa3322"}),
        way(1003, ring(6, 4, [(0.0, 0.0), (10.0, 10.0), (10.0, 0.0), (0.0, 10.0)]), {"building": "yes"}),
        way(1004, ring(8, 4, box(1.5, 2.0)), {"building": "shed"}),
        way(1005, ring(10, 4, box(2.0, 2.0)), {"building": "garage"}),
        way(1006, ring(4, 6, box(6.0, 6.0)), {"building:part": "yes", "building:levels": "5", "roof:shape": "flat",
                                              "roof:colour": "red"}),
        {"type": "node", "id": 1007, **at(6, 6, 0.0, 0.0), "tags": {"man_made": "chimney", "height": "40"}},
        way(1008, ring(15, 2, [(half - 6.0, -4.0), (half + 6.0, -4.0), (half + 6.0, 4.0), (half - 6.0, 4.0)]),
            {"building": "barn"}),
        way(1009, ring(8, 6, box(8.0, 8.0)), {"building": "foobar", "building:material": "unobtanium",
                                              "roof:shape": "weird"}),
        way(1010, ring(10, 6, box(7.0, 9.0)), {"building": "yes"}),
        way(1012, ring(12, 6, box(5.0, 5.0))[:-1], {"building": "yes"}),  # not closed
        # On the corner of the four 0.5-degree tiles (54.5 N 22.5 E = the layer's centre): in every tile, kept once.
        {"type": "way", "id": 1011, "nodes": [1, 2, 3, 4, 1], "tags": {"building": "church", "roof:shape": "gabled"},
         "geometry": []},
        # East of the layer, inside the tiles: dropped.
        way(1013, ring(35, 14, [(2000.0, 0.0), (2010.0, 0.0), (2010.0, 10.0), (2000.0, 10.0)]), {"building": "yes"}),
    ]  # fmt: skip
    # The church: 16 x 10 m around the tile corner.
    ce, cn = import_map.to_utm(54.5, 22.5, 34)
    church = [(-8.0, -5.0), (8.0, -5.0), (8.0, 5.0), (-8.0, 5.0), (-8.0, -5.0)]
    elements[10]["geometry"] = [dict(zip(("lat", "lon"), import_map.from_utm(ce + x + 0.03, cn + y + 0.03, 34)))
                                for x, y in church]  # fmt: skip
    # A courtyard block: a multipolygon of two outer ways and one inner way (a 10 x 10 m yard in a 30 x 30 m block).
    outer = ring(4, 8, box(30.0, 30.0))
    elements.append({"type": "relation", "id": 1002, "tags": {"type": "multipolygon", "building": "apartments"},
                     "members": [{"type": "way", "ref": 2001, "role": "outer", "geometry": outer[:3]},
                                 {"type": "way", "ref": 2002, "role": "outer", "geometry": outer[2:]},
                                 {"type": "way", "ref": 2003, "role": "inner", "geometry": ring(4, 8, [
                                     (10.0, 10.0), (20.0, 10.0), (20.0, 20.0), (10.0, 20.0)])}]})  # fmt: skip
    return elements


def fake_buildings_overpass(elements: list, s: float, w: float, n: float, e: float) -> dict:
    """What Overpass answers for `buildings_query` (`out geom qt`): the elements whose geometry reaches into the
    bbox, whole."""
    picked = []
    for el in elements:
        if el["type"] == "node":
            points = [el]
        elif el["type"] == "way":
            points = el["geometry"]
        else:
            points = [p for m in el["members"] for p in m["geometry"]]
        lats, lons = [p["lat"] for p in points], [p["lon"] for p in points]
        if max(lats) >= s and min(lats) <= n and max(lons) >= w and min(lons) <= e:
            picked.append(el)
    return {"version": 0.6, "generator": "synthetic", "elements": picked}


def write_op_cache(cache: Path, deg: float) -> None:
    """The synthetic operational area cut into `deg` tiles in `cache`/osm, named like the importer's tiles."""
    whole = fixture_op_elements()
    (cache / "osm").mkdir(parents=True, exist_ok=True)
    for lat, lon in import_map.osm_tiles(54.40, 22.30, 54.60, 22.70, deg):
        answer = fake_overpass(whole, lat, lon, lat + deg, lon + deg)
        path = import_map.osm_tile_path(cache, lat, lon, deg)
        path.write_text(json.dumps(answer, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        borders = fake_border_overpass(whole, lat, lon, lat + deg, lon + deg)
        path = import_map.border_tile_path(cache, lat, lon, deg)
        path.write_text(json.dumps(borders, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        landuse = fake_landuse_overpass(whole, lat, lon, lat + deg, lon + deg)
        path = import_map.landuse_tile_path(cache, lat, lon, deg)
        path.write_text(json.dumps(landuse, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        road_tiles = fake_roads_overpass(whole, lat, lon, lat + deg, lon + deg)
        path = import_map.roads_tile_path(cache, lat, lon, deg)
        path.write_text(json.dumps(road_tiles, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        building_tiles = fake_buildings_overpass(fixture_building_elements(), lat, lon, lat + deg, lon + deg)
        path = buildings.buildings_tile_path(cache, lat, lon, deg)
        path.write_text(json.dumps(building_tiles, indent=1, sort_keys=True) + "\n", encoding="utf-8")
        places = fake_places_overpass(fixture_places_elements(), lat, lon, lat + deg, lon + deg)
        path = import_map.places_tile_path(cache, lat, lon, deg)
        path.write_text(json.dumps(places, indent=1, sort_keys=True) + "\n", encoding="utf-8")


def fixture_places_elements() -> list:
    """Place nodes of the synthetic operational area (54.40-54.60 N, 22.40-22.60 E; map 10x8 hexes of 1 km around
    54.5 N 22.5 E): a city, two towns, villages above and below the threshold, one without population, one unnamed,
    a hamlet (never read) and a town with diacritics. Ids are made up, positions are not real places."""
    def node(node_id: int, lat: float, lon: float, **tags: str) -> dict:
        return {"type": "node", "id": node_id, "lat": lat, "lon": lon, "tags": tags}

    return [
        node(7001, 54.500, 22.500, place="city", name="Miasto", population="150000"),
        node(7002, 54.470, 22.470, place="town", name="Żółć-Ąć", population="9000"),
        node(7003, 54.530, 22.540, place="town", name="Mońki", **{"name:en": "Monki"}),
        node(7004, 54.480, 22.560, place="village", name="Duża Wieś", population="1200"),
        node(7005, 54.520, 22.450, place="village", name="Mała Wieś", population="999"),
        node(7006, 54.510, 22.460, place="village", name="Bez Liczby"),
        node(7007, 54.490, 22.520, place="village", population="3000"),
        node(7008, 54.505, 22.530, place="hamlet", name="Przysiółek", population="5000"),
        node(7009, 54.700, 22.500, place="town", name="Poza Mapą", population="5000"),  # outside the map
    ]


def fake_places_overpass(whole: list, s: float, w: float, n: float, e: float) -> dict:
    """What Overpass answers for `places_query`: the named city / town / village nodes inside the bbox."""
    nodes = [el for el in whole if s <= el["lat"] < n and w <= el["lon"] < e
             and el["tags"].get("place") in import_map.PLACE_RANKS and el["tags"].get("name")]  # fmt: skip
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)",
            "elements": sorted(nodes, key=lambda el: el["id"])}  # fmt: skip


COUNTRY_CASES = ("straight", "diagonal", "lake", "gap", "ring")
COUNTRY_SEEDS = "PL:54.50,22.44,LT:54.50,22.56"  # west and east of the synthetic borders (lon 22.44 / 22.56)


def fixture_country_osm(case: str) -> dict:
    """A tiny Overpass-like answer of border ways (tagged, as TASK-092a caches them) for one TASK-113 case on the
    10 x 8 hex operational sample at 54.5 N 22.5 E; the DEM and the sea are not needed."""
    elements = []
    next_node = [9000]

    def way(way_id: int, points: list, tags: dict = None) -> None:
        ids = []
        for lat, lon in points:
            next_node[0] += 1
            elements.append({"type": "node", "id": next_node[0], "lat": lat, "lon": lon})
            ids.append(next_node[0])
        if points[0] == points[-1]:
            ids[-1] = ids[0]  # a closed ring shares its first node
        elements.append({"type": "way", "id": way_id, "nodes": ids, "tags": tags or {}})

    border = {"boundary": "administrative", "admin_level": "2"}
    if case == "straight":
        way(1, [(54.40, 22.50), (54.60, 22.50)], border)
    elif case == "diagonal":
        way(1, [(54.40, 22.40), (54.60, 22.60)], border)
    elif case == "lake":
        way(1, [(54.40, 22.50), (54.60, 22.50)], border)
        way(2, [(54.485, 22.46), (54.485, 22.54), (54.515, 22.54), (54.515, 22.46), (54.485, 22.46)],
            {"natural": "water"})  # fmt: skip
    elif case == "gap":
        way(1, [(54.40, 22.50), (54.49, 22.50)], border)
        way(2, [(54.51, 22.50), (54.60, 22.50)], border)  # 2.2 km gap in the line
    elif case == "ring":  # a closed border around a land area without a seed
        way(1, [(54.40, 22.50), (54.60, 22.50)], border)
        way(2, [(54.48, 22.52), (54.48, 22.55), (54.52, 22.55), (54.52, 22.52), (54.48, 22.52)], border)
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)", "elements": elements}


# Synthetic Sentinel-2 scenes (TASK-192a): UTM 34N COG-like bands (uint16 B04 / B03 / B02 at 10 m, uint8 SCL at
# 20 m, tiled, deflate, predictor 2, two 2x overviews), a manifest per test area in tools/import_map_fixtures/s2/.
S2_FIXTURES = FIXTURES / "s2"
S2_SAMPLE_MANIFEST = S2_FIXTURES / "manifest_sample.json"
S2_LAYER_MANIFEST = S2_FIXTURES / "manifest_layer.json"
SAMPLE_COLOUR_MAP = REPO / "tests" / "fixtures" / "maps" / "sample_colour_map.tres"
SAMPLE_COLOUR_ARGS = ["--center=54.2,22.9", "--size=6x5", "--hex=250", "--name=sample_colour_map",
                      "--display-name=Sample with colour (synthetic)", "--colour"]  # fmt: skip
SAMPLE_LAYER = REPO / "tests" / "fixtures" / "maps" / "sample_layer"
SAMPLE_BUILDING_LAYER = REPO / "tests" / "fixtures" / "maps" / "sample_building_layer"
# Bounds of the sample map (6x5 hexes of 250 m around 54.2 N 22.9 E): 623127.0 .. 624752.0 E, 6006863.6 .. 6008018.3 N.
S2_SAMPLE_X0, S2_SAMPLE_Y0, S2_SAMPLE_W, S2_SAMPLE_H = 622900.0, 6008300.0, 220, 180
S2_LAYER_X0, S2_LAYER_Y0, S2_LAYER_W, S2_LAYER_H = 592400.0, 6043400.0, 940, 640
# DN of the sample scenes (reflectance = DN * 1e-4 - 0.1) and their sRGB after the importer's correction.
S2_WEST, S2_MIDDLE, S2_EAST, S2_FILL = (1300, 1500, 1200), (1800, 1900, 1500), (2400, 2200, 1900), (1150, 1400, 1100)
SRGB_MIDDLE, SRGB_FILL, SRGB_EAST = (126, 133, 101), (56, 91, 45), (163, 152, 133)


def write_utm_cog(path: Path, rows: list, x0: float, y0: float, res: float, bits: int, levels: int = 3,
                  tile: int = 64, average: bool = True, epsg: int = 32634) -> None:  # fmt: skip
    """Tiled, deflated, predictor-2 uint8 / uint16 GeoTIFF in UTM (34N by default) (pixel-is-area) with `levels` - 1 overviews
    (2x2 means, or the top-left pixel for classes), the overviews' data first as in a COG."""
    images = [rows]
    for _ in range(levels - 1):
        prev = images[-1]
        h, w = len(prev), len(prev[0])
        nxt = []
        for j in range(0, h - h % 2 if h > 1 else 1, 2):
            row = []
            for i in range(0, w - w % 2 if w > 1 else 1, 2):
                if average:
                    row.append((prev[j][i] + prev[j][i + 1] + prev[j + 1][i] + prev[j + 1][i + 1] + 2) // 4)
                else:
                    row.append(prev[j][i])
            nxt.append(row)
        images.append(nxt)
    code = "H" if bits == 16 else "B"
    mask = 0xFFFF if bits == 16 else 0xFF
    level_blocks = []
    for img in images:
        h, w = len(img), len(img[0])
        blocks = []
        for bj in range(-(-h // tile)):
            for bi in range(-(-w // tile)):
                raw = bytearray()
                for r in range(tile):
                    j = bj * tile + r
                    vals = [img[j][bi * tile + k] if j < h and bi * tile + k < w else 0 for k in range(tile)]
                    diffs = [vals[0]] + [(vals[k] - vals[k - 1]) & mask for k in range(1, tile)]
                    raw += struct.pack("<%d%s" % (tile, code), *diffs)
                blocks.append(zlib.compress(bytes(raw), 9))
        level_blocks.append(blocks)
    codes = {3: "H", 4: "I", 12: "d"}

    def entries(k: int) -> list:
        img = images[k]
        out = [(254, 4, [1])] if k else []
        out += [(256, 3, [len(img[0])]), (257, 3, [len(img)]), (258, 3, [bits]), (259, 3, [8]), (262, 3, [1])]
        out += [(277, 3, [1]), (284, 3, [1]), (317, 3, [2]), (322, 3, [tile]), (323, 3, [tile])]
        out += [(324, 4, None), (325, 4, [len(b) for b in level_blocks[k]]), (339, 3, [1])]
        if k == 0:
            out += [(33550, 12, [res, res, 0.0]), (33922, 12, [0.0, 0.0, 0.0, x0, y0, 0.0])]
            out += [(34735, 3, [1, 1, 0, 3, 1024, 0, 1, 1, 1025, 0, 1, 1, 3072, 0, 1, epsg])]
        return out

    all_entries = [entries(k) for k in range(len(images))]
    # Layout: header, every IFD with its out-of-line values, then the blocks (smallest level first).
    sizes = []
    for ents in all_entries:
        extra = 0
        for tag, typ, values in ents:
            n = len(level_blocks[all_entries.index(ents)]) if values is None else len(values)
            size = struct.calcsize(codes[typ]) * n
            extra += size if size > 4 else 0
        sizes.append(2 + 12 * len(ents) + 4 + extra)
    ifd_at = [8]
    for size in sizes[:-1]:
        ifd_at.append(ifd_at[-1] + size)
    pos = ifd_at[-1] + sizes[-1]
    offsets = [None] * len(images)
    for k in reversed(range(len(images))):
        offsets[k] = []
        for b in level_blocks[k]:
            offsets[k].append(pos)
            pos += len(b)
    out = bytearray(b"II" + struct.pack("<HI", 42, 8))
    for k, ents in enumerate(all_entries):
        ifd = bytearray(struct.pack("<H", len(ents)))
        extra = bytearray()
        extra_at = ifd_at[k] + 2 + 12 * len(ents) + 4
        for tag, typ, values in ents:
            values = offsets[k] if values is None else values
            packed = struct.pack("<%d%s" % (len(values), codes[typ]), *values)
            if len(packed) <= 4:
                ifd += struct.pack("<HHI", tag, typ, len(values)) + packed.ljust(4, b"\0")
            else:
                ifd += struct.pack("<HHII", tag, typ, len(values), extra_at + len(extra))
                extra += packed
        ifd += struct.pack("<I", ifd_at[k + 1] if k + 1 < len(images) else 0)
        out += ifd + extra
    for k in reversed(range(len(images))):
        out += b"".join(level_blocks[k])
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(bytes(out))


def _s2_scene(scene_id: str, x0: float, y0: float, w: int, h: int, colour, scl) -> dict:
    """Writes the four bands of a synthetic scene: `colour(e, n)` -> (r, g, b) DN, `scl(e, n)` -> class, at the
    pixel centres; returns its manifest entry."""
    folder = S2_FIXTURES / scene_id
    centres = [[(x0 + (i + 0.5) * 10.0, y0 - (j + 0.5) * 10.0) for i in range(w)] for j in range(h)]
    rgb = [[colour(e, n) for e, n in row] for row in centres]
    for k, band in enumerate(("B04", "B03", "B02")):
        write_utm_cog(folder / ("%s_L0.tif" % band), [[px[k] for px in row] for row in rgb], x0, y0, 10.0, 16)
    classes = [[scl(x0 + (i + 0.5) * 20.0, y0 - (j + 0.5) * 20.0) for i in range(w // 2)] for j in range(h // 2)]
    write_utm_cog(folder / "SCL_L0.tif", classes, x0, y0, 20.0, 8, average=False)
    return _s2_entry(scene_id)


def _s2_entry(scene_id: str, cloud: float = 0.0) -> dict:
    bands = {b: "https://example.invalid/%s/%s.tif" % (scene_id, b) for b in ("B04", "B03", "B02", "SCL")}
    return {"id": scene_id, "datetime": "2024-07-10T09:55:23Z", "tile": "MGRS-34UFE", "epsg": 32634, "cloud": cloud,
            "nodata": 0.0, "scale": 0.0001, "offset": -0.1, "bands": bands}  # fmt: skip


def make_s2_fixtures() -> None:
    shutil.rmtree(S2_FIXTURES, ignore_errors=True)
    min_e, min_n, max_e, max_n = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34)).bounds()
    third = (max_e - min_e) / 3.0

    def colour_a(e: float, n: float) -> tuple:
        if e < min_e + third:
            return S2_WEST
        if e < min_e + 2 * third:
            return (0, 0, 0) if n < min_n + 150.0 else S2_MIDDLE  # a strip without data in the south
        return S2_EAST

    def scl_a(e: float, n: float) -> int:
        if min_e + third <= e < min_e + 2 * third and n < min_n + 150.0:
            return 0
        return 9 if e < min_e + 400.0 and n > max_n - 300.0 else 4  # a cloud over the north-west corner

    scenes = [_s2_scene("S2_FIXTURE_A", S2_SAMPLE_X0, S2_SAMPLE_Y0, S2_SAMPLE_W, S2_SAMPLE_H, colour_a, scl_a),
              _s2_scene("S2_FIXTURE_B", S2_SAMPLE_X0, S2_SAMPLE_Y0, S2_SAMPLE_W, S2_SAMPLE_H, lambda e, n: S2_FILL,
                        lambda e, n: 4),
              _s2_entry("S2_FIXTURE_UNUSED", 5.0)]  # fmt: skip (no band files: never needed)
    S2_SAMPLE_MANIFEST.write_text(json.dumps({"scenes": scenes}, indent=1, sort_keys=True) + "\n", encoding="utf-8")

    def colour_l(e: float, n: float) -> tuple:
        return (1100 + int(e - S2_LAYER_X0) // 8, 1200 + int(S2_LAYER_Y0 - n) // 8, 1300)

    layer = [_s2_scene("S2_FIXTURE_L", S2_LAYER_X0, S2_LAYER_Y0, S2_LAYER_W, S2_LAYER_H, colour_l, lambda e, n: 4)]
    S2_LAYER_MANIFEST.write_text(json.dumps({"scenes": layer}, indent=1, sort_keys=True) + "\n", encoding="utf-8")


# Real water geometry (TASK-223b): rivers with flow direction, polygons with islands, bridges, fords.
SAMPLE_WATER_MAP = REPO / "tests" / "fixtures" / "maps" / "sample_water_map.tres"
WATER_OSM_FIXTURE = FIXTURES / "sample_water_osm.json"
SAMPLE_WATER_ARGS = ["--center=54.2,22.9", "--size=6x5", "--hex=250", "--name=sample_water_map",
                     "--display-name=Sample with water (synthetic)", "--water"]  # fmt: skip


def fixture_water_osm() -> dict:
    """Synthetic OSM answer around the sample map (54.2 N 22.9 E): a river drawn as two ways (west to east, a ~20 m
    riverbank polygon along its west half, `width=12 m` on the east way, none further east), a bridge and a railway
    bridge over it and a bridge over dry land; a stream drawn east to west and tagged `flow_direction=backward`, one
    drawn east to west and untagged, an unnamed stream, a culvert, a 2.5 m ditch; a lake with `ele` and an island
    (a multipolygon), a lake without `ele`; a ford node and a ford way on tracks."""
    elements = []
    next_node = [5000]

    def node(lat: float, lon: float, tags: Optional[dict] = None) -> int:
        next_node[0] += 1
        element = {"type": "node", "id": next_node[0], "lat": lat, "lon": lon}
        if tags:
            element["tags"] = tags
        elements.append(element)
        return next_node[0]

    def way(way_id: int, points: list, tags: dict, nodes: Optional[list] = None) -> list:
        ids = nodes if nodes is not None else [node(lat, lon) for lat, lon in points]
        elements.append({"type": "way", "id": way_id, "nodes": ids, "tags": tags})
        return ids

    def ring(points: list) -> list:
        ids = [node(lat, lon) for lat, lon in points]
        return ids + ids[:1]

    first = way(1, [(54.20000, 22.8900), (54.20005, 22.8950), (54.20000, 22.9000)], {"waterway": "river", "name": "Test"})
    way(2, [], {"waterway": "river", "name": "Test", "width": "12 m"},
        nodes=[first[-1]] + [node(lat, lon) for lat, lon in [(54.19995, 22.9050), (54.20000, 22.9100)]])  # fmt: skip
    way(3, [(54.2025, 22.9090), (54.2024, 22.9040), (54.2023, 22.9000)],
        {"waterway": "stream", "name": "Backwards", "flow_direction": "backward"})  # fmt: skip
    way(4, [(54.1950, 22.9090), (54.1951, 22.9040)], {"waterway": "stream", "name": "Eastwards to west"})
    way(5, [(54.1960, 22.8900), (54.1960, 22.8950)], {"waterway": "stream"})  # unnamed, no width: dropped
    way(6, [(54.1965, 22.8900), (54.1965, 22.8950)], {"waterway": "stream", "name": "Pipe", "tunnel": "culvert"})
    way(7, [(54.1970, 22.8900), (54.1970, 22.8950)], {"waterway": "ditch", "width": "2.5"})
    way(8, [(54.1975, 22.8900), (54.1975, 22.8950)], {"waterway": "ditch"})  # unnamed, no width: dropped
    # TASK-223h: unnamed waterways next to kept water are kept (lake outlets are usually unnamed)
    way(9, [(54.19735, 22.9045), (54.1962, 22.9045)], {"waterway": "stream"})  # starts ~17 m off lake A: kept
    way(10, [(54.2010, 22.9075), (54.20020, 22.9075)], {"waterway": "ditch"})  # ends ~25 m off the river: kept
    way(12, [(54.1978, 22.9069), (54.1986, 22.9069)], {"waterway": "stream"})  # ~59 m east of lake A: dropped
    # a named brook under a road: a ~22 m culvert between its two ways keeps it one reach (TASK-223h)
    brook = way(13, [(54.2040, 22.8880), (54.2040, 22.8910)], {"waterway": "stream", "name": "Brook"})
    pipe = way(14, [], {"waterway": "stream", "name": "Brook", "tunnel": "culvert", "layer": "-1"},
               nodes=[brook[-1], node(54.2040, 22.89134)])  # fmt: skip
    way(15, [], {"waterway": "stream", "name": "Brook"}, nodes=[pipe[-1], node(54.2040, 22.8950)])
    # a river running ~6 km out of the map east: trimmed TRIM_MARGIN_M beyond the map (TASK-223h)
    way(16, [(54.2035, 22.9000 + 0.005 * k) for k in range(19)], {"waterway": "river", "name": "Long"})
    # a stream drawn across the pond: no chord width from a lake (only river areas give one, TASK-223h)
    way(17, [(54.2015, 22.8930), (54.2025, 22.8932), (54.2035, 22.8930)], {"waterway": "stream", "name": "Through"})
    # a riverbank 20 m wide over the river's west half
    elements.append({"type": "way", "id": 20, "nodes": ring([(54.19991, 22.8890), (54.20009, 22.8890),
                                                              (54.20009, 22.8960), (54.19991, 22.8960)]),
                     "tags": {"waterway": "riverbank"}})  # fmt: skip
    # lake A with ele, an island (multipolygon) and lake B without ele
    outer = ring([(54.1975, 22.9020), (54.1990, 22.9020), (54.1990, 22.9060), (54.1975, 22.9060)])
    island = ring([(54.1980, 22.9030), (54.1984, 22.9030), (54.1984, 22.9040), (54.1980, 22.9040)])
    elements.append({"type": "way", "id": 21, "nodes": outer, "tags": {}})
    elements.append({"type": "way", "id": 22, "nodes": island, "tags": {}})
    elements.append({"type": "relation", "id": 31, "tags": {"type": "multipolygon", "natural": "water", "ele": "167"},
                     "members": [{"type": "way", "ref": 21, "role": "outer"},
                                 {"type": "way", "ref": 22, "role": "inner"}]})  # fmt: skip
    elements.append({"type": "way", "id": 23, "nodes": ring([(54.2020, 22.8920), (54.2030, 22.8920),
                                                              (54.2030, 22.8940), (54.2020, 22.8940)]),
                     "tags": {"natural": "water", "water": "pond"}})  # fmt: skip
    # bridges: a road and a railway over the river, a road over dry land
    way(41, [(54.1996, 22.8970), (54.2004, 22.8970)], {"highway": "secondary", "bridge": "yes"})
    way(42, [(54.1996, 22.9070), (54.2004, 22.9070)], {"railway": "rail", "bridge": "viaduct"})
    way(43, [(54.2050, 22.8970), (54.2058, 22.8970)], {"highway": "secondary", "bridge": "yes"})
    # fords: a node on a track through the unnamed-eastward stream, a ford way
    ford_node = node(54.19505, 22.9065, {"ford": "yes"})
    way(51, [], {"highway": "track"}, nodes=[node(54.1946, 22.9065), ford_node, node(54.1955, 22.9065)])
    way(52, [(54.2020, 22.9010), (54.2026, 22.9010)], {"highway": "track", "ford": "yes"})
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)", "elements": elements}


def make_fixtures() -> None:
    FIXTURES.mkdir(parents=True, exist_ok=True)
    rows = [[synthetic_height(DEM_LAT0 - j * DEM_DLAT, DEM_LON0 + i * DEM_DLON) for i in range(DEM_COLS)] for j in range(DEM_ROWS)]
    write_geotiff(DEM_FIXTURE, rows, DEM_LAT0, DEM_LON0, DEM_DLAT, DEM_DLON)
    OSM_FIXTURE.write_text(json.dumps(fixture_osm(), indent=1, sort_keys=True) + "\n", encoding="utf-8")
    import_map.run(SAMPLE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE, "--out=%s" % SAMPLE_MAP])
    make_s2_fixtures()
    import_map.run(SAMPLE_COLOUR_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                         "--s2-manifest=%s" % S2_SAMPLE_MANIFEST, "--out=%s" % SAMPLE_COLOUR_MAP])
    op_rows = [[synthetic_op_height(OP_DEM_LAT0 - j * OP_DEM_DLAT, OP_DEM_LON0 + i * OP_DEM_DLON)
                for i in range(OP_DEM_COLS)] for j in range(OP_DEM_ROWS)]  # fmt: skip
    write_geotiff(OP_DEM_FIXTURE, op_rows, OP_DEM_LAT0, OP_DEM_LON0, OP_DEM_DLAT, OP_DEM_DLON, tile=64)
    shutil.rmtree(OP_CACHE, ignore_errors=True)
    write_op_cache(OP_CACHE, import_map.OSM_TILE_DEG)
    import_map.run(OP_ARGS + ["--offline", "--cache=%s" % OP_CACHE, "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % SAMPLE_OP_MAP])
    chunk = import_map.LAYER_CHUNK
    import_map.LAYER_CHUNK = 16
    try:
        import_map.run(ColourLayerTest.ARGS + ["--out=%s" % SAMPLE_LAYER])
    finally:
        import_map.LAYER_CHUNK = chunk
    import_map.LAYER_CHUNK = 16
    try:
        import_map.run(BuildingLayerTest.ARGS + ["--out=%s" % SAMPLE_BUILDING_LAYER])
    finally:
        import_map.LAYER_CHUNK = chunk
    PARCEL_OSM_FIXTURE.write_text(json.dumps(fixture_parcel_osm(), indent=1, sort_keys=True) + "\n", encoding="utf-8")
    import_map.run(SAMPLE_PARCEL_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                         "--parcel-osm=%s" % PARCEL_OSM_FIXTURE, "--out=%s" % SAMPLE_PARCEL_MAP])
    TREE_OSM_FIXTURE.write_text(json.dumps(fixture_tree_osm(), indent=1, sort_keys=True) + "\n", encoding="utf-8")
    import_map.run(SAMPLE_TREE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                       "--tree-osm=%s" % TREE_OSM_FIXTURE, "--out=%s" % SAMPLE_TREE_MAP])
    WATER_OSM_FIXTURE.write_text(json.dumps(fixture_water_osm(), indent=1, sort_keys=True) + "\n", encoding="utf-8")
    import_map.run(SAMPLE_WATER_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % WATER_OSM_FIXTURE,
                                        "--out=%s" % SAMPLE_WATER_MAP])
    for case in COUNTRY_CASES:
        (FIXTURES / ("country_%s.json" % case)).write_text(json.dumps(fixture_country_osm(case), indent=1, sort_keys=True) + "\n",
                                                           encoding="utf-8")  # fmt: skip


def _arrays(text: str) -> dict:
    result = {}
    for line in text.splitlines():
        if " = Packed" in line:
            key, value = line.split(" = ", 1)
            result[key] = value[value.index("(") + 1 : -1]
    return result


class ProjectionTest(unittest.TestCase):
    def test_zone_of_the_suwalki_gap_is_34(self) -> None:
        self.assertEqual(import_map.utm_zone(22.93), 34)
        self.assertEqual(import_map.utm_zone(24.0), 35)

    def test_central_meridian_maps_to_false_easting(self) -> None:
        e, n = import_map.to_utm(54.0, 21.0, 34)
        self.assertAlmostEqual(e, 500000.0, places=6)
        # Northing = 0.9996 x the WGS84 meridian arc from the equator, integrated numerically (Simpson).
        a, f = 6378137.0, 1 / 298.257223563
        e2 = f * (2 - f)
        steps = 2000
        h = math.radians(54.0) / steps
        radius = [a * (1 - e2) / (1 - e2 * math.sin(k * h) ** 2) ** 1.5 for k in range(steps + 1)]
        arc = h / 3 * (radius[0] + radius[-1] + 4 * sum(radius[1:-1:2]) + 2 * sum(radius[2:-1:2]))
        self.assertAlmostEqual(n, 0.9996 * arc, delta=0.01)

    def test_roundtrip_is_within_a_centimetre(self) -> None:
        for lat, lon in [(54.2, 22.9), (54.0, 18.5), (55.9, 23.9), (50.1, 21.0)]:
            e, n = import_map.to_utm(lat, lon, 34)
            back = import_map.from_utm(e, n, 34)
            self.assertAlmostEqual(back[0], lat, places=7)
            self.assertAlmostEqual(back[1], lon, places=7)

    def test_scale_factor_off_the_central_meridian(self) -> None:
        # Point scale k = 0.9996 * (1 + x^2 / (2 R^2)) for a short east-west step 123 km east of the meridian.
        lat = 54.2
        e1, n1 = import_map.to_utm(lat, 22.9, 34)
        e2, n2 = import_map.to_utm(lat, 22.9001, 34)
        a, f = 6378137.0, 1 / 298.257223563
        e2_ = f * (2 - f)
        nu = a / math.sqrt(1 - e2_ * math.sin(math.radians(lat)) ** 2)
        ground = nu * math.cos(math.radians(lat)) * math.radians(0.0001)
        k = math.hypot(e2 - e1, n2 - n1) / ground
        x = e1 - 500000.0
        self.assertAlmostEqual(k, 0.9996 * (1 + x * x / (2 * 6371000.0**2)), delta=2e-5)


class HexLayoutTest(unittest.TestCase):
    def test_tile_centres_round_trip(self) -> None:
        layout = import_map.HexLayout.centred(7, 6, 250.0, 600000.0, 6000000.0)
        for row in range(6):
            for col in range(7):
                e, n = layout.centre(col, row)
                self.assertEqual(layout.tile_at(e, n), (col, row))
                self.assertEqual(layout.tile_at(e + 100.0, n), (col, row), "within the inradius 125 m")
        self.assertIsNone(layout.tile_at(layout.origin_e - 200.0, layout.origin_n))

    def test_neighbouring_centres_are_the_spacing_apart(self) -> None:
        layout = import_map.HexLayout(4, 4, 250.0, 0.0, 0.0)
        a = layout.centre(1, 1)
        for b in (layout.centre(2, 1), layout.centre(1, 2), layout.centre(2, 2), layout.centre(1, 0)):
            self.assertAlmostEqual(math.hypot(b[0] - a[0], b[1] - a[1]), 250.0, places=6)
        self.assertLess(layout.centre(0, 1)[1], layout.centre(0, 0)[1], "row 1 is south of row 0")

    def test_centred_layout_is_centred(self) -> None:
        layout = import_map.HexLayout.centred(30, 24, 250.0, 620000.0, 6010000.0)
        min_e, min_n, max_e, max_n = layout.bounds()
        self.assertAlmostEqual((min_e + max_e) / 2, 620000.0, delta=1.0)
        self.assertAlmostEqual((min_n + max_n) / 2, 6010000.0, delta=1.0)
        self.assertAlmostEqual(max_e - min_e, 30.5 * 250.0, delta=1.0)


class GeoTiffTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_reads_tiled_deflate_float_predictor(self) -> None:
        rows = [[100.0 + j * 1.5 - i * 0.25 for i in range(37)] for j in range(21)]
        for predictor in (1, 3):
            path = self.dir / ("p%d.tif" % predictor)
            write_geotiff(path, rows, 54.0, 22.0, 0.001, 0.002, tile=16, predictor=predictor)
            tif = import_map.GeoTiff(path)
            self.assertEqual((tif.width, tif.height), (37, 21))
            for j, i in [(0, 0), (20, 36), (16, 16), (5, 30)]:
                self.assertAlmostEqual(tif.pixel(i, j), rows[j][i], places=4)
            # Pixel-is-point: pixel (i, j) is centred on (lat0 - j*dlat, lon0 + i*dlon); bilinear between them.
            self.assertAlmostEqual(tif.sample(54.0 - 0.0035, 22.0 + 0.003), 100.0 + 3.5 * 1.5 - 1.5 * 0.25, places=4)

    def test_committed_dem_fixture_matches_the_synthetic_function(self) -> None:
        tif = import_map.GeoTiff(DEM_FIXTURE)
        for j, i in [(0, 0), (12, 30), (40, 40)]:
            expected = synthetic_height(DEM_LAT0 - j * DEM_DLAT, DEM_LON0 + i * DEM_DLON)
            self.assertAlmostEqual(tif.pixel(i, j), expected, places=3)

    def test_copernicus_tile_names(self) -> None:
        self.assertEqual(import_map.copernicus_tile_name(54, 22), "Copernicus_DSM_COG_10_N54_00_E022_00_DEM")
        self.assertEqual(import_map.copernicus_tile_name(-1, -3), "Copernicus_DSM_COG_10_S01_00_W003_00_DEM")


class OsmTest(unittest.TestCase):
    def test_tag_classes(self) -> None:
        self.assertEqual(import_map.cover_class({"natural": "water"}), "W")
        self.assertEqual(import_map.cover_class({"water": "pond"}), "W")
        self.assertEqual(import_map.cover_class({"landuse": "forest"}), "F")
        self.assertEqual(import_map.cover_class({"natural": "wood"}), "F")
        self.assertEqual(import_map.cover_class({"landuse": "farmyard"}), "U")
        self.assertEqual(import_map.cover_class({"landuse": "farmland"}), "A")
        self.assertEqual(import_map.cover_class({"natural": "wetland"}), "M")
        self.assertEqual(import_map.cover_class({"landuse": "meadow"}), "G")
        self.assertIsNone(import_map.cover_class({"highway": "primary"}))
        self.assertIsNone(import_map.cover_class({"building": "yes"}))

    def test_multipolygon_rings_are_assembled_and_sorted_by_priority(self) -> None:
        areas = import_map.osm_areas(fixture_osm())
        self.assertEqual([a[0] for a in areas], ["A", "U", "F", "M", "W"])
        forest = areas[2][1]
        self.assertEqual(len(forest), 2, "outer ring joined from two ways + the inner ring")
        self.assertTrue(all(r[0] == r[-1] for r in forest))

    def test_open_ring_is_dropped(self) -> None:
        self.assertEqual(import_map._assemble_rings([[1, 2, 3], [3, 4]]), [])
        self.assertEqual(import_map._assemble_rings([[1, 2, 3], [1, 4, 3]]), [[1, 2, 3, 4, 1]])

    def test_scanline_fill_even_odd(self) -> None:
        grid = [bytearray(10) for _ in range(10)]
        outer = [(0.0, 0.0), (9.0, 0.0), (9.0, 9.0), (0.0, 9.0), (0.0, 0.0)]
        hole = [(3.0, 3.0), (6.0, 3.0), (6.0, 6.0), (3.0, 6.0), (3.0, 3.0)]
        import_map._scanline_fill(grid, 1, [outer, hole], 0.0, 0.0, 1.0)
        self.assertEqual(grid[1][1], 1)
        self.assertEqual(grid[4][4], 0, "inside the hole")
        self.assertEqual(grid[8][8], 1)


def _counts(**shares: int) -> list:
    """Point counts per COVER_CLASSES index; keyword = class char (`unmapped` for '.'), 70 points in total."""
    counts = [0] * len(import_map.COVER_CLASSES)
    for key, value in shares.items():
        counts[import_map.COVER_CLASSES.index("." if key == "unmapped" else key)] = value
    counts[0] += 70 - sum(counts)
    return counts


class ClassifyTest(unittest.TestCase):
    def test_urban_from_a_fifth_of_the_hex(self) -> None:
        self.assertEqual(import_map.classify(_counts(U=14, A=35), 0.0), "urban", "20 % urban + 50 % fields")
        self.assertEqual(import_map.classify(_counts(U=13, A=35), 0.0), "fields", "19 % urban + 50 % fields")

    def test_forest_and_water_dominance_come_first(self) -> None:
        self.assertEqual(import_map.classify(_counts(F=42, U=21), 0.0), "forest", "60 % forest + 30 % urban")
        self.assertEqual(import_map.classify(_counts(W=40, M=30), 0.0), "water")

    def test_marsh_from_a_quarter_of_the_hex(self) -> None:
        self.assertEqual(import_map.classify(_counts(M=18), 0.0), "marsh", "25 %")
        self.assertEqual(import_map.classify(_counts(M=17, A=40), 0.0), "fields", "24 %")
        self.assertEqual(import_map.classify(_counts(M=18), 20.0), "marsh", "marshes are flat; before hills")

    def test_urban_before_hills_and_hills_before_fields(self) -> None:
        self.assertEqual(import_map.classify(_counts(U=14, A=40), 20.0), "urban")
        self.assertEqual(import_map.classify(_counts(A=50), 20.0), "hills", "a ploughed hill is a hill")
        self.assertEqual(import_map.classify(_counts(A=50), 14.9), "fields")

    def test_unmapped_or_grass_flat_is_plains(self) -> None:
        self.assertEqual(import_map.classify(_counts(), 0.0), "plains")
        self.assertEqual(import_map.classify(_counts(G=40, A=20), 0.0), "plains")

    def test_shares_are_options(self) -> None:
        self.assertEqual(import_map.classify(_counts(U=10), 0.0, urban_share=0.1), "urban")
        self.assertEqual(import_map.classify(_counts(M=10), 0.0, marsh_share=0.1), "marsh")


class LineKindTest(unittest.TestCase):
    def test_rule_roads(self) -> None:
        for value in import_map.ROAD_HIGHWAYS + ("primary_link", "tertiary_link"):
            self.assertEqual(import_map.line_kind({"highway": value}), import_map.ROAD, value)
        for value in ("track", "path", "footway", "service", "cycleway"):
            self.assertIsNone(import_map.line_kind({"highway": value}), value)

    def test_rivers_canals_and_named_streams(self) -> None:
        self.assertEqual(import_map.line_kind({"waterway": "river"}), import_map.RIVER)
        self.assertEqual(import_map.line_kind({"waterway": "canal"}), import_map.RIVER)
        self.assertEqual(import_map.line_kind({"waterway": "stream", "name": "Szeszupa"}), import_map.RIVER)
        self.assertIsNone(import_map.line_kind({"waterway": "stream"}))
        self.assertIsNone(import_map.line_kind({"waterway": "ditch", "name": "Rów"}))
        self.assertIsNone(import_map.line_kind({"waterway": "drain"}))
        self.assertIsNone(import_map.line_kind({"waterway": "riverbank"}), "areas are water already")

    def test_lines_are_sorted_by_kind_and_id(self) -> None:
        lines = import_map.osm_lines(fixture_osm())
        self.assertEqual([kind for kind, _ in lines], [import_map.RIVER, import_map.ROAD])


class RiverWidthTest(unittest.TestCase):
    """TASK-216: the water width in metres of a river way."""

    def _width(self, **tags: str) -> int:
        return import_map.river_width_m(tags)

    def test_width_tag_forms(self) -> None:
        self.assertEqual(self._width(waterway="river", width="12"), 12)
        self.assertEqual(self._width(waterway="river", width="12 m"), 12)
        self.assertEqual(self._width(waterway="river", width="12m"), 12)
        self.assertEqual(self._width(waterway="river", width="12.4"), 12)
        self.assertEqual(self._width(waterway="river", width="12,5"), 12)

    def test_junk_and_negative_widths_fall_back_to_the_class(self) -> None:
        self.assertEqual(self._width(waterway="river", width="abc"), 8)
        self.assertEqual(self._width(waterway="stream", width="-3"), 3)
        self.assertEqual(self._width(waterway="canal", width="0"), 10)
        self.assertEqual(self._width(waterway="canal", width="nan"), 10)
        self.assertEqual(self._width(waterway="river", width="inf"), 8)
        self.assertEqual(self._width(waterway="river", width=""), 8)

    def test_widths_are_clamped(self) -> None:
        self.assertEqual(self._width(waterway="river", width="0.2"), 1)
        self.assertEqual(self._width(waterway="river", width="400"), 60)

    def test_class_defaults(self) -> None:
        self.assertEqual(self._width(waterway="stream", name="X"), 3)
        self.assertEqual(self._width(waterway="river"), 8)
        self.assertEqual(self._width(waterway="canal"), 10)

    def test_same_input_twice_is_identical(self) -> None:
        tags = {"waterway": "river", "width": "17 m"}
        self.assertEqual(import_map.river_width_m(tags), import_map.river_width_m(dict(tags)))

    def test_tagged_lines_keep_the_tags_and_the_order(self) -> None:
        tagged = import_map.osm_tagged_lines(fixture_osm())
        self.assertEqual([kind for kind, _, _ in tagged], [import_map.RIVER, import_map.ROAD])
        self.assertEqual(tagged[0][1].get("waterway"), "river")

    def test_a_hex_takes_the_widest_link_that_touches_it(self) -> None:
        layout = import_map.HexLayout(6, 6, 250.0, 600000.0, 6000000.0)
        a = layout.axial(2, 2)
        b = (a[0] + 1, a[1])
        c = (a[0] + 2, a[1])
        links = {(a, b): 3, (b, c): 12}
        masks = import_map.store_links(layout, list(links), [])
        widths = import_map.tile_river_widths(layout, links, masks)
        self.assertEqual(widths[layout.offset(*a)], 3)
        self.assertEqual(widths[layout.offset(*b)], 12)
        self.assertEqual(widths[layout.offset(*c)], 12)


class RoadStyleTest(unittest.TestCase):
    """TASK-202: highway class + surface -> the per-tile road style byte (low 4 bits class, high 4 bits surface)."""

    def _style(self, **tags: str) -> int:
        return import_map.road_style_byte(tags)

    def test_classes(self) -> None:
        for highway, cls in (("motorway", 1), ("trunk", 1), ("primary", 2), ("secondary", 3), ("tertiary", 3),
                             ("residential", 4), ("unclassified", 4), ("service", 5), ("track", 5), ("path", 6),
                             ("footway", 6), ("cycleway", 6)):  # fmt: skip
            self.assertEqual(self._style(highway=highway), cls, highway)

    def test_link_takes_the_parent_class(self) -> None:
        self.assertEqual(self._style(highway="primary_link"), 2)
        self.assertEqual(self._style(highway="motorway_link"), 1)
        self.assertEqual(self._style(highway="tertiary_link"), 3)

    def test_surfaces(self) -> None:
        for surface, sid in (("asphalt", 1), ("paved", 1), ("concrete", 1), ("gravel", 2), ("compacted", 2),
                             ("fine_gravel", 2), ("dirt", 3), ("ground", 3), ("earth", 3), ("unpaved", 3),
                             ("grass", 3), ("sand", 3)):  # fmt: skip
            self.assertEqual(self._style(highway="track", surface=surface), 5 | (sid << 4), surface)

    def test_unknown_class_or_surface_is_zero(self) -> None:
        self.assertEqual(self._style(highway="proposed"), 0)
        self.assertEqual(self._style(), 0)
        self.assertEqual(self._style(highway="primary", surface="cobblestone"), 2)
        self.assertEqual(self._style(highway="proposed", surface="asphalt") & 15, 0)


class LineLinksTest(unittest.TestCase):
    def setUp(self) -> None:
        self.layout = import_map.HexLayout(6, 6, 250.0, 600000.0, 6000000.0)

    def _masks(self, points: list, water: tuple = ()) -> dict:
        return import_map.store_links(self.layout, import_map.line_links(self.layout, points), list(water))

    def _neighbour(self, col: int, row: int, direction: int) -> tuple:
        q, r = self.layout.axial(col, row)
        dq, dr = import_map.HEX_DIRECTIONS[direction]
        return self.layout.offset(q + dq, r + dr)

    def test_straight_road_through_three_tiles_links_both_sides(self) -> None:
        masks = self._masks([self.layout.centre(1, 2), self.layout.centre(3, 2)])
        self.assertEqual(masks, {(1, 2): 1 << 0, (2, 2): (1 << 0) | (1 << 3), (3, 2): 1 << 3})

    def test_bit_index_follows_the_hex_directions(self) -> None:
        for direction in range(6):
            other = self._neighbour(2, 2, direction)
            masks = self._masks([self.layout.centre(2, 2), self.layout.centre(*other)])
            self.assertEqual(masks[(2, 2)], 1 << direction, "direction %d" % direction)
            self.assertEqual(masks[other], 1 << ((direction + 3) % 6), "direction %d, other side" % direction)

    def test_directions_match_the_compass(self) -> None:
        e0, n0 = self.layout.centre(2, 2)
        east = self._neighbour(2, 2, 0)
        north_east = self._neighbour(2, 2, 1)
        south_east = self._neighbour(2, 2, 5)
        self.assertGreater(self.layout.centre(*east)[0], e0)
        self.assertAlmostEqual(self.layout.centre(*east)[1], n0)
        self.assertGreater(self.layout.centre(*north_east)[1], n0, "direction 1 is north (-r)")
        self.assertLess(self.layout.centre(*south_east)[1], n0, "direction 5 is south (+r)")

    def _corner_line(self, depth: float) -> tuple:
        """A line from tile A (2, 2) to its east neighbour B that bends `depth` metres into the north-east
        neighbour C past the corner the three share."""
        a, b, c = (2, 2), self._neighbour(2, 2, 0), self._neighbour(2, 2, 1)
        ea, na = self.layout.centre(*a)
        m = self.layout.metres_per_unit
        corner = (ea + m * math.sqrt(3.0) / 2.0, na + m / 2.0)
        return a, b, c, [self.layout.centre(*a), (corner[0], corner[1] + depth), self.layout.centre(*b)]

    def test_a_clipped_corner_makes_no_link(self) -> None:
        a, b, c, line = self._corner_line(10.0)
        masks = self._masks(line)
        self.assertNotIn(c, masks)
        self.assertEqual(masks[a], 1 << 0)
        self.assertEqual(masks[b], 1 << 3)

    def test_a_longer_stretch_through_the_corner_links_it(self) -> None:
        a, b, c, line = self._corner_line(60.0)
        masks = self._masks(line)
        self.assertIn(c, masks)
        self.assertEqual(masks[a], 1 << 1, "A -> C")
        self.assertEqual(masks[c], (1 << 4) | (1 << 5), "C -> A and C -> B")

    def test_the_clip_threshold_is_forty_metres(self) -> None:
        layout = self.layout
        c = self._neighbour(2, 2, 1)
        for depth, linked in ((10.0, False), (60.0, True)):
            runs = []
            for e, n, along in import_map._densify(self._corner_line(depth)[3], import_map.LINE_STEP_M):
                tile = layout.offset(*layout.axial_at(e, n))
                if runs and runs[-1][0] == tile:
                    runs[-1][2] = along
                else:
                    runs.append([tile, along, along])
            inside = sum(r[2] - r[1] for r in runs if r[0] == c)
            self.assertEqual(inside >= import_map.CLIP_M, linked, "%s m in the corner" % inside)

    def test_a_line_leaving_the_map_sets_the_bit_on_the_edge_tile_only(self) -> None:
        e, n = self.layout.centre(5, 2)
        masks = self._masks([(e, n), (e + 500.0, n)])
        self.assertEqual(masks, {(5, 2): 1 << 0})

    def test_a_line_into_water_sets_the_bit_on_the_land_side_only(self) -> None:
        masks = self._masks([self.layout.centre(1, 2), self.layout.centre(3, 2)], water=((3, 2),))
        self.assertEqual(masks, {(1, 2): 1 << 0, (2, 2): (1 << 0) | (1 << 3)})

    def test_link_chars_are_64_unique(self) -> None:
        self.assertEqual(len(import_map.LINK_CHARS), 64)
        self.assertEqual(len(set(import_map.LINK_CHARS)), 64)
        self.assertEqual(import_map.LINK_CHARS[0], ".")
        self.assertEqual(import_map.LINK_CHARS[63], "@")


class ImportTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str) -> str:
        out = self.dir / name
        import_map.run(SAMPLE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE, "--out=%s" % out])
        return out.read_bytes().decode("utf-8")

    def test_output_is_byte_identical_and_matches_the_committed_sample_map(self) -> None:
        first = self._import("a.tres")
        self.assertEqual(first, self._import("b.tres"))
        self.assertEqual(first, SAMPLE_MAP.read_text(encoding="utf-8"), "re-run tools/test_import_map.py --make-fixtures")

    def test_committed_osm_fixture_is_current(self) -> None:
        self.assertEqual(json.loads(OSM_FIXTURE.read_text(encoding="utf-8")), json.loads(json.dumps(fixture_osm())))

    def test_sample_map_classification(self) -> None:
        arrays = _arrays(self._import("c.tres"))
        terrain = [r.strip('"') for r in arrays["terrain_rows"].split(", ")]
        cover = [r.strip('"') for r in arrays["cover_rows"].split(", ")]
        self.assertEqual(len(terrain), 5)
        self.assertTrue(all(len(r) == 6 for r in terrain + cover))
        flat = "".join(terrain)
        for t in "PFHWAUM":
            self.assertIn(t, flat, "the sample has every terrain type")
        self.assertEqual(terrain[4][0], "W", "the lake in the south-west")
        self.assertEqual(terrain[0][0], "F", "the forest in the north-west")
        self.assertIn("U", "".join(cover), "the village")
        self.assertIn("A", "".join(cover), "the fields")
        roads = [r.strip('"') for r in arrays["road_rows"].split(", ")]
        rivers = [r.strip('"') for r in arrays["river_rows"].split(", ")]
        self.assertTrue(all(len(r) == 6 for r in roads + rivers) and len(roads) == len(rivers) == 5)
        self.assertNotEqual("".join(roads).strip("."), "", "the secondary road")
        self.assertNotEqual("".join(rivers).strip("."), "", "the river")
        for t, road, river in zip(flat, "".join(roads), "".join(rivers)):
            if t == "W":
                self.assertEqual(road + river, "..", "no links on water")
        elevation = [float(v) for v in arrays["elevation"].split(", ")]
        metres = [float(v) for v in arrays["elevation_m"].split(", ")]
        for t, e in zip(flat, elevation):
            if t == "W":
                self.assertEqual(e, import_map.WATER_ELEVATION)
            else:
                self.assertGreaterEqual(e, import_map.LAND_MIN)
                self.assertLessEqual(e, import_map.TOP_ELEVATION)
        land = [m for t, m in zip(flat, metres) if t != "W"]
        self.assertEqual(min(e for t, e in zip(flat, elevation) if t != "W"), import_map.LAND_MIN)
        self.assertGreater(max(land) - min(land), 30.0, "the hill")

    def test_offline_without_cache_fails(self) -> None:
        with self.assertRaises(SystemExit):
            import_map.run(["--center=54.2,22.9", "--size=2x2", "--name=x", "--out=%s" % (self.dir / "x.tres"),
                            "--offline", "--cache=%s" % (self.dir / "empty")])  # fmt: skip

    def test_cache_files_are_found_by_name(self) -> None:
        cache = self.dir / "cache"
        (cache / "dem").mkdir(parents=True)
        shutil.copy(DEM_FIXTURE, cache / "dem" / ("%s.tif" % import_map.copernicus_tile_name(54, 22)))
        layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
        min_e, min_n, max_e, max_n = layout.bounds(import_map.OSM_MARGIN_M)
        corners = [import_map.from_utm(e, n, 34) for e in (min_e, max_e) for n in (min_n, max_n)]
        bbox = [round(min(c[0] for c in corners), 5), round(min(c[1] for c in corners), 5),
                round(max(c[0] for c in corners), 5), round(max(c[1] for c in corners), 5)]  # fmt: skip
        (cache / "osm").mkdir()
        shutil.copy(OSM_FIXTURE, cache / "osm" / ("osm_%.5f_%.5f_%.5f_%.5f.json" % tuple(bbox)))
        out = self.dir / "cached.tres"
        args = SAMPLE_ARGS + ["--offline", "--cache=%s" % cache, "--out=%s" % out]
        import_map.run(args)
        self.assertEqual(out.read_text(encoding="utf-8"), SAMPLE_MAP.read_text(encoding="utf-8"))


def _op_counts(**shares: int) -> list:
    """Point counts per COVER_CLASSES index out of 100 (`unmapped` for '.')."""
    counts = [0] * len(import_map.COVER_CLASSES)
    for key, value in shares.items():
        counts[import_map.COVER_CLASSES.index("." if key == "unmapped" else key)] = value
    counts[0] += 100 - sum(counts)
    return counts


class OperationalClassifyTest(unittest.TestCase):
    def _classify(self, relief: float = 0.0, **shares: int) -> str:
        return import_map.classify_operational(_op_counts(**shares), relief)

    def test_water_from_half_the_hex_comes_first(self) -> None:
        self.assertEqual(self._classify(W=50, F=50), "water")
        self.assertEqual(self._classify(W=49, F=51), "forest")

    def test_urban_before_forest(self) -> None:
        self.assertEqual(self._classify(U=15, F=60), "urban")
        self.assertEqual(self._classify(U=14, F=60), "forest")

    def test_marsh_after_forest(self) -> None:
        self.assertEqual(self._classify(F=49, M=26), "marsh")
        self.assertEqual(self._classify(F=50, M=26), "forest")

    def test_hills_from_sixty_metres_of_relief(self) -> None:
        """The GDD's starting value 60 m (the spec's boundary test), passed explicitly since the tuning."""
        counts = _op_counts(F=49)
        self.assertEqual(import_map.classify_operational(counts, 60.0, hills_relief=60.0), "hills")
        self.assertEqual(import_map.classify_operational(counts, 59.9, hills_relief=60.0), "plains")

    def test_hills_from_the_tuned_relief_by_default(self) -> None:
        """Tuned on the real theatre import (TASK-092a): 35 m gives 8.8 % of the land as hills, 60 m only 0.5 %."""
        self.assertEqual(self._classify(35.0, F=49), "hills")
        self.assertEqual(self._classify(34.9, F=49), "plains")

    def test_farmland_is_plains_never_fields(self) -> None:
        self.assertEqual(self._classify(A=100), "plains")
        self.assertEqual(self._classify(G=60, A=40), "plains")

    def test_thresholds_are_parameters(self) -> None:
        counts = _op_counts(W=30, U=10, F=30, M=10)
        self.assertEqual(import_map.classify_operational(counts, 0.0, water_share=0.3), "water")
        self.assertEqual(import_map.classify_operational(counts, 0.0, urban_share=0.1), "urban")
        self.assertEqual(import_map.classify_operational(counts, 0.0, forest_share=0.3), "forest")
        self.assertEqual(import_map.classify_operational(counts, 0.0, marsh_share=0.1), "marsh")
        self.assertEqual(import_map.classify_operational(counts, 30.0, hills_relief=30.0), "hills")

    def test_military_areas_are_not_urban_at_the_operational_scale(self) -> None:
        table = import_map.OPERATIONAL.tag_classes
        self.assertIsNone(import_map.cover_class({"landuse": "military"}, table))
        self.assertIsNone(import_map.cover_class({"landuse": "farmland"}, table))
        self.assertEqual(import_map.cover_class({"landuse": "residential"}, table), "U")
        self.assertEqual(import_map.cover_class({"natural": "wood"}, table), "F")
        self.assertEqual(import_map.cover_class({"water": "lagoon"}, table), "W")


class ProfileTest(unittest.TestCase):
    def test_profiles(self) -> None:
        op, tac = import_map.OPERATIONAL, import_map.TACTICAL
        self.assertEqual((op.hex_m, op.sample_m, op.dem), (5000.0, 250.0, "glo90"))
        self.assertEqual((tac.hex_m, tac.sample_m, tac.dem), (250.0, 25.0, "glo30"))
        settings = import_map.Settings(op)
        self.assertEqual((settings.water_share, settings.urban_share, settings.forest_share), (0.50, 0.15, 0.50))
        self.assertEqual((settings.marsh_share, settings.hills_relief, settings.sample_m), (0.25, 35.0, 250.0))
        self.assertEqual(import_map.Settings(op, sample_m=100.0).sample_m, 100.0)

    def test_operational_roads_and_rivers(self) -> None:
        op = import_map.OPERATIONAL
        for value in ("motorway", "trunk", "primary", "secondary", "motorway_link", "secondary_link"):
            self.assertEqual(import_map.line_kind({"highway": value}, op), import_map.ROAD, value)
        for value in ("tertiary", "tertiary_link", "unclassified", "residential", "track"):
            self.assertIsNone(import_map.line_kind({"highway": value}, op), value)
        self.assertEqual(import_map.line_kind({"waterway": "river"}, op), import_map.RIVER)
        self.assertEqual(import_map.line_kind({"waterway": "canal"}, op), import_map.RIVER)
        self.assertIsNone(import_map.line_kind({"waterway": "stream", "name": "Szeszupa"}, op))

    def test_operational_query_asks_only_for_what_the_profile_reads(self) -> None:
        query = import_map.operational_query(54.0, 22.0, 54.5, 22.5)
        self.assertIn("(54.00000,22.00000,54.50000,22.50000)", query)
        for wanted in ('"natural"="coastline"', '"boundary"="administrative"]["admin_level"="2"', "wetland", "wood",
                       "forest", "residential", "farmyard", "(motorway|trunk|primary|secondary)(_link)?", "river|canal"):
            self.assertIn(wanted, query)
        for unwanted in ("farmland", "meadow", "tertiary", "stream", "military", "track"):
            self.assertNotIn(unwanted, query)

    def test_clip_length_scales_with_the_hex(self) -> None:
        self.assertEqual(import_map.clip_length(import_map.HexLayout(2, 2, 250.0, 0.0, 0.0)), 40.0)
        self.assertEqual(import_map.clip_length(import_map.HexLayout(2, 2, 5000.0, 0.0, 0.0)), 800.0)


class OperationalLinksTest(unittest.TestCase):
    """The corner clip at 5 km hexes: a stretch through the corner hex shorter than 800 m makes no link."""

    def setUp(self) -> None:
        self.layout = import_map.HexLayout(6, 6, 5000.0, 600000.0, 6000000.0)

    def _neighbour(self, col: int, row: int, direction: int) -> tuple:
        q, r = self.layout.axial(col, row)
        dq, dr = import_map.HEX_DIRECTIONS[direction]
        return self.layout.offset(q + dq, r + dr)

    def _line(self, depth: float) -> list:
        """Tile (2, 2) to its east neighbour, bending `depth` metres past their shared corner with the north-east
        neighbour."""
        ea, na = self.layout.centre(2, 2)
        m = self.layout.metres_per_unit
        corner = (ea + m * math.sqrt(3.0) / 2.0, na + m / 2.0)
        return [self.layout.centre(2, 2), (corner[0], corner[1] + depth), self.layout.centre(*self._neighbour(2, 2, 0))]

    def _inside(self, depth: float) -> float:
        """Length of the line inside the north-east neighbour (densified every metre)."""
        c = self._neighbour(2, 2, 1)
        pts = import_map._densify(self._line(depth), 1.0)
        inside = 0.0
        for (e1, n1, a1), (e2, n2, a2) in zip(pts, pts[1:]):
            if self.layout.tile_at((e1 + e2) / 2, (n1 + n2) / 2) == c:
                inside += a2 - a1
        return inside

    def _depth_for(self, length: float) -> float:
        lo, hi = 0.0, 2000.0
        for _ in range(40):
            mid = (lo + hi) / 2
            lo, hi = (mid, hi) if self._inside(mid) < length else (lo, mid)
        return (lo + hi) / 2

    def test_700_m_through_a_corner_makes_no_link_900_m_does(self) -> None:
        c = self._neighbour(2, 2, 1)
        for length, linked in ((700.0, False), (900.0, True)):
            depth = self._depth_for(length)
            self.assertAlmostEqual(self._inside(depth), length, delta=2.0)
            links = import_map.line_links(self.layout, self._line(depth), import_map.OPERATIONAL.line_step_m)
            masks = import_map.store_links(self.layout, links, [])
            self.assertEqual(c in masks, linked, "%.0f m in the corner" % length)


class Glo90Test(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_tile_names(self) -> None:
        self.assertEqual(import_map.copernicus_tile_name(54, 22, "glo90"), "Copernicus_DSM_COG_30_N54_00_E022_00_DEM")
        self.assertEqual(import_map.copernicus_tile_name(54, 22, "glo30"), "Copernicus_DSM_COG_10_N54_00_E022_00_DEM")
        self.assertIn("copernicus-dem-90m", import_map.DEM_URLS["glo90"])

    def test_reads_a_glo90_sized_tile_from_the_cache(self) -> None:
        """A synthetic tile of GLO-90's size at 50-60 N (800 x 1200 pixels of 4.5" x 3"), next to a GLO-30-sized
        neighbour piece: the reader handles both widths."""
        dlon, dlat = 4.5 / 3600.0, 3.0 / 3600.0
        rows = [[float(j) + i / 1000.0 for i in range(800)] for j in range(1200)]
        name = import_map.copernicus_tile_name(54, 22, "glo90")
        (self.dir / "dem").mkdir()
        write_geotiff(self.dir / "dem" / (name + ".tif"), rows, 55.0, 22.0, dlat, dlon, tile=400, predictor=1)
        paths = import_map.dem_paths(self.dir, 54.2, 22.1, 54.3, 22.2, True, "glo90")
        self.assertEqual([p.name for p in paths], [name + ".tif"])
        dem = import_map.Dem(paths)
        tile = dem.tiles[0]
        self.assertEqual((tile.width, tile.height), (800, 1200))
        self.assertAlmostEqual(tile.pixel(799, 1199), 1199.799, places=3)
        self.assertAlmostEqual(dem.sample(55.0 - 600 * dlat, 22.0 + 400 * dlon), 600.4, places=3)
        self.assertAlmostEqual(dem.sample(55.0 - 600.5 * dlat, 22.0 + 400.5 * dlon), 600.9005, places=3)
        with self.assertRaises(SystemExit):
            import_map.dem_paths(self.dir, 54.2, 22.1, 54.3, 22.2, True, "glo30")


class OsmTilesTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self._download = import_map._download
        self._pause = import_map.RETRY_PAUSE_S
        import_map.RETRY_PAUSE_S = 0.0
        self.calls = []

    def tearDown(self) -> None:
        import_map._download = self._download
        import_map.RETRY_PAUSE_S = self._pause
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_tiles_are_aligned_to_the_grid(self) -> None:
        tiles = import_map.osm_tiles(52.94, 20.27, 55.47, 25.53, 0.5)
        self.assertEqual(tiles[0], (52.5, 20.0))
        self.assertEqual(tiles[-1], (55.0, 25.5))
        self.assertEqual(len(tiles), 6 * 12)
        self.assertEqual(import_map.osm_tiles(54.1, 22.1, 54.4, 22.4, 0.5), [(54.0, 22.0)])
        self.assertEqual(import_map.osm_tiles(54.0, 22.0, 54.5, 22.5, 0.5), [(54.0, 22.0)], "edges on the grid")
        self.assertEqual(len(import_map.osm_tiles(54.4, 22.4, 54.6, 22.6, 0.25)), 4)

    def _fake_download(self, failures: int = 0) -> None:
        def download(url: str, target: Path, data: bytes = None) -> None:
            self.calls.append(target.name)
            if self.calls.count(target.name) <= failures:
                raise OSError("HTTP Error 429: Too Many Requests")
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text('{"version": 0.6, "elements": []}\n', encoding="utf-8")

        import_map._download = download

    def test_offline_with_a_complete_cache_never_downloads(self) -> None:
        write_op_cache(self.dir, 0.5)
        self._fake_download()
        paths = import_map.osm_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, True, 0.5)
        self.assertEqual(len(paths), 4)
        self.assertEqual(self.calls, [])

    def test_a_missing_tile_fails_offline_naming_the_tile(self) -> None:
        write_op_cache(self.dir, 0.5)
        import_map.osm_tile_path(self.dir, 54.5, 22.5, 0.5).unlink()
        with self.assertRaises(SystemExit) as raised:
            import_map.osm_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, True, 0.5)
        self.assertIn("54.5000 N 22.5000 E", str(raised.exception))

    def test_failed_tiles_are_retried_and_finished_ones_never_fetched_again(self) -> None:
        write_op_cache(self.dir, 0.5)
        for lat, lon in ((54.0, 22.5), (54.5, 22.0)):
            import_map.osm_tile_path(self.dir, lat, lon, 0.5).unlink()
        self._fake_download(failures=2)
        import_map.osm_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, False, 0.5)
        self.assertEqual(len(self.calls), 6, "two missing tiles, each failing twice before it works")
        self.assertEqual(len(set(self.calls)), 2)
        self.calls.clear()
        import_map.osm_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, False, 0.5)
        self.assertEqual(self.calls, [], "all tiles cached now")

    def test_a_tile_failing_every_retry_stops_the_run(self) -> None:
        self._fake_download(failures=99)
        with self.assertRaises(SystemExit):
            import_map.osm_tile_paths(self.dir, 54.1, 22.1, 54.2, 22.2, False, 0.5)
        self.assertEqual(len(self.calls), 1 + import_map.DOWNLOAD_RETRIES)
        self.assertEqual(list((self.dir / "osm").glob("*.json")) if (self.dir / "osm").exists() else [], [])

    def test_an_overpass_runtime_error_is_not_cached(self) -> None:
        path = self.dir / "answer.json"
        path.write_text('{"version": 0.6, "elements": [], "remark": "runtime error: Query timed out"}', encoding="utf-8")
        with self.assertRaises(ValueError):
            import_map._check_overpass_answer(path)
        path.write_text("<html>429 Too Many Requests</html>", encoding="utf-8")
        with self.assertRaises(ValueError):
            import_map._check_overpass_answer(path)
        path.write_text('{"version": 0.6, "elements": []}\n', encoding="utf-8")
        import_map._check_overpass_answer(path)


class SeaFillTest(unittest.TestCase):
    """A coast running south-west on a 10 x 10 lattice of 1 m: land on its left (south-east), sea on its right."""

    COAST = [[(9.6, 9.4), (5.0, 5.2), (0.2, 3.7)]]

    def _cover(self) -> list:
        return [bytearray(10) for _ in range(10)]

    def test_seed_side_becomes_water_land_side_does_not(self) -> None:
        cover = self._cover()
        reached = import_map.fill_sea(cover, self.COAST, [(1.0, 8.0)], 0.0, 0.0, 1.0)
        water = import_map.COVER_CLASSES.index("W")
        self.assertGreater(reached, 10)
        self.assertEqual(cover[8][1], water)
        self.assertEqual(cover[9][0], water, "north-west corner")
        self.assertEqual(cover[0][9], 0, "south-east corner is land")
        self.assertEqual(cover[2][5], 0)
        self.assertEqual(sum(row.count(water) for row in cover), reached)

    def test_a_seed_on_land_is_an_error(self) -> None:
        with self.assertRaises(ValueError):
            import_map.fill_sea(self._cover(), self.COAST, [(8.0, 1.0)], 0.0, 0.0, 1.0)

    def test_a_seed_off_the_lattice_or_without_a_coast_is_an_error(self) -> None:
        with self.assertRaises(ValueError):
            import_map.fill_sea(self._cover(), self.COAST, [(-5.0, 8.0)], 0.0, 0.0, 1.0)
        with self.assertRaises(ValueError):
            import_map.fill_sea(self._cover(), [], [(1.0, 8.0)], 0.0, 0.0, 1.0)

    def test_a_diagonal_coast_does_not_leak(self) -> None:
        cover = self._cover()
        import_map.fill_sea(cover, [[(10.0, 10.0), (-1.0, -1.0)]], [(1.0, 8.0)], 0.0, 0.0, 1.0)
        self.assertEqual(cover[1][8], 0, "south-east of the diagonal stays land")

    def test_existing_water_is_kept(self) -> None:
        cover = self._cover()
        water = import_map.COVER_CLASSES.index("W")
        cover[0][9] = water  # a lake on land
        import_map.fill_sea(cover, self.COAST, [(1.0, 8.0)], 0.0, 0.0, 1.0)
        self.assertEqual(cover[0][9], water)


class OperationalImportTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str, cache: Path = OP_CACHE, extra: tuple = ()) -> str:
        out = self.dir / name
        import_map.run(OP_ARGS + ["--offline", "--cache=%s" % cache, "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % out]
                       + list(extra))  # fmt: skip
        return out.read_text(encoding="utf-8")

    def test_output_is_byte_identical_and_matches_the_committed_sample(self) -> None:
        first = self._import("a.tres")
        self.assertEqual(first, self._import("b.tres"))
        self.assertEqual(first, SAMPLE_OP_MAP.read_text(encoding="utf-8"), "re-run tools/test_import_map.py --make-fixtures")

    def test_committed_tiles_are_current(self) -> None:
        cache = self.dir / "cache"
        write_op_cache(cache, import_map.OSM_TILE_DEG)
        committed = sorted(p.name for p in (OP_CACHE / "osm").glob("*.json"))
        self.assertEqual(committed, sorted(p.name for p in (cache / "osm").glob("*.json")))
        self.assertEqual(len(committed), 24,
                         "the sample lies where four tiles meet: land cover, borders, land use, roads, places, buildings")
        for name in committed:
            self.assertEqual((OP_CACHE / "osm" / name).read_text(encoding="utf-8"),
                             (cache / "osm" / name).read_text(encoding="utf-8"), name)  # fmt: skip

    def test_one_tile_or_four_tiles_give_the_same_map(self) -> None:
        one = self.dir / "one"
        write_op_cache(one, 1.0)
        self.assertEqual(len(list((one / "osm").glob("*.json"))), 6, "land cover, borders, land use, roads, places, buildings")
        self.assertEqual(self._import("one.tres", one, ("--tile-deg=1.0",)), self._import("four.tres"))

    def test_sample_classification(self) -> None:
        text = self._import("c.tres")
        self.assertIn('hex_spacing_m = 1000.0', text)
        self.assertIn("GLO-90", text)
        arrays = _arrays(text)
        terrain = [r.strip('"') for r in arrays["terrain_rows"].split(", ")]
        roads = [r.strip('"') for r in arrays["road_rows"].split(", ")]
        rivers = [r.strip('"') for r in arrays["river_rows"].split(", ")]
        self.assertEqual(len(terrain), 8)
        self.assertTrue(all(len(r) == 10 for r in terrain + roads + rivers))
        flat = "".join(terrain)
        for t in "PFHWUM":
            self.assertIn(t, flat, "the operational sample has terrain %s" % t)
        self.assertNotIn("A", flat, "no fields at the operational scale")
        self.assertEqual(terrain[0][0], "W", "the sea in the north-west corner")
        self.assertNotEqual(terrain[7][9], "W")
        self.assertEqual(len([r for r in roads if r.strip(".")]), 1, "the primary road only (no tertiary)")
        self.assertNotEqual("".join(rivers).strip("."), "", "the river")
        stream_col = [r[9] for r in rivers]
        self.assertEqual(stream_col, ["."] * 8, "the named stream in the east makes no river")

    def test_without_the_seed_there_is_no_sea(self) -> None:
        out = self.dir / "dry.tres"
        args = [a for a in OP_ARGS if not a.startswith("--sea-seed")]
        import_map.run(args + ["--offline", "--cache=%s" % OP_CACHE, "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % out])
        dry = _arrays(out.read_text(encoding="utf-8"))["terrain_rows"]
        wet = _arrays(SAMPLE_OP_MAP.read_text(encoding="utf-8"))["terrain_rows"]
        self.assertLess(dry.count("W"), wet.count("W") - 3, "the default theatre seeds lie off this map")
        self.assertGreater(dry.count("W"), 0, "the lake and the lagoon polygon stay water")

    def test_a_seed_on_land_stops_the_import(self) -> None:
        with self.assertRaises(ValueError):
            self._import("land.tres", extra=("--sea-seed=54.48,22.55",))


class BorderBarrierTest(unittest.TestCase):
    """Supercover of border lines on a 10 x 10 lattice of 1 m (cell (i, j) is the square around point (i, j))."""

    def _cells(self, line: list) -> set:
        barrier = import_map.border_barrier(10, 10, [line], 0.0, 0.0, 1.0)
        return {(k % 10, k // 10) for k in range(100) if barrier[k]}

    def test_a_straight_line_marks_its_column(self) -> None:
        self.assertEqual(self._cells([(4.0, -2.0), (4.0, 12.0)]), {(4, j) for j in range(10)})

    def test_a_diagonal_line_is_a_4_connected_chain(self) -> None:
        cells = self._cells([(0.0, 0.0), (9.0, 9.0)])
        self.assertTrue({(i, i) for i in range(10)} <= cells)
        self.assertTrue({(i + 1, i) for i in range(9)} <= cells or {(i, i + 1) for i in range(9)} <= cells,
                        "a pass through the cell corners marks the cells beside them")  # fmt: skip
        # no 8-connected leak: a fill from the north-west corner never reaches the south-east corner
        barrier = import_map.border_barrier(10, 10, [[(0.0, 9.0), (9.0, 0.0)]], 0.0, 0.0, 1.0)
        owner = import_map.fill_countries(10, 10, barrier, [("PL", 0.0, 0.0)], 0.0, 0.0, 1.0)
        self.assertEqual(owner[9 * 10 + 9], import_map.NO_COUNTRY)
        self.assertEqual(owner[0], 0)

    def test_a_shallow_slanted_line_leaves_no_hole(self) -> None:
        barrier = import_map.border_barrier(10, 10, [[(0.2, 0.1), (9.7, 4.3)]], 0.0, 0.0, 1.0)
        owner = import_map.fill_countries(10, 10, barrier, [("PL", 0.0, 9.0)], 0.0, 0.0, 1.0)
        self.assertEqual(owner[3], import_map.NO_COUNTRY, "south of the line is the far side")

    def test_segments_outside_the_lattice_are_ignored(self) -> None:
        self.assertEqual(self._cells([(-5.0, -5.0), (-5.0, 50.0)]), set())


class BorderPolylinesTest(unittest.TestCase):
    """The real border lines for drawing (TASK-113): clipped, chained, simplified, in world units."""

    def setUp(self) -> None:
        self.layout = import_map.HexLayout(10, 8, 5000.0, 500000.0, 6000000.0)  # 1 unit = 2886.75 m
        self.m = self.layout.metres_per_unit

    def _en(self, x: float, z: float) -> tuple:
        return (self.layout.origin_e + x * self.m, self.layout.origin_n - z * self.m)

    def _lines(self, ways: dict, tolerance: float = 0.1) -> list:
        projected = {k: [self._en(*p) for p in v] for k, v in ways.items()}
        return import_map.border_polylines(self.layout, projected, tolerance)

    def test_world_units_x_east_z_south(self) -> None:
        (line,) = self._lines({1: [(0.0, 0.0), (3.0, 2.0)]})
        self.assertAlmostEqual(line[0][0], 0.0)
        self.assertAlmostEqual(line[0][1], 0.0)
        self.assertAlmostEqual(line[-1][0], 3.0)
        self.assertAlmostEqual(line[-1][1], 2.0)

    def test_ways_meeting_end_to_end_become_one_line_whatever_their_order_or_direction(self) -> None:
        a, b, c = [(0.0, 0.0), (2.0, 1.0)], [(5.0, 3.0), (2.0, 1.0)], [(5.0, 3.0), (6.0, 6.0)]
        for ways in ({1: a, 2: b, 3: c}, {3: c, 2: b, 1: a}, {1: c, 2: a, 3: b}):
            lines = self._lines(ways)
            self.assertEqual(len(lines), 1, ways)
            self.assertEqual([tuple(round(v, 6) for v in p) for p in lines[0]],
                             [(0.0, 0.0), (2.0, 1.0), (5.0, 3.0), (6.0, 6.0)])  # fmt: skip

    def test_a_junction_of_three_ways_is_not_chained(self) -> None:
        lines = self._lines({1: [(0.0, 0.0), (2.0, 2.0)], 2: [(2.0, 2.0), (4.0, 0.0)], 3: [(2.0, 2.0), (2.0, 5.0)]})
        self.assertEqual(len(lines), 3)

    def test_clipped_to_the_map_rectangle(self) -> None:
        min_e, min_n, max_e, max_n = self.layout.bounds()
        x_max = (max_e - self.layout.origin_e) / self.m
        (line,) = self._lines({1: [(-50.0, 2.0), (50.0, 2.0)]})
        self.assertEqual(len(line), 2)
        self.assertLess(line[0][0], 0.0)
        self.assertGreater(line[0][0], -2.0)
        self.assertAlmostEqual(line[-1][0], x_max)
        self.assertEqual(self._lines({1: [(-50.0, -50.0), (-40.0, -40.0)]}), [], "wholly outside: nothing")

    def test_a_line_leaving_and_re_entering_gives_two_lines(self) -> None:
        lines = self._lines({1: [(1.0, 1.0), (1.0, -50.0), (4.0, -50.0), (4.0, 2.0)]})
        self.assertEqual(len(lines), 2)

    def test_simplified_below_a_tenth_of_a_hex_and_kept_above(self) -> None:
        wobble = [(float(i), 0.04 * (i % 2)) for i in range(8)]
        (line,) = self._lines({1: wobble})
        self.assertEqual(len(line), 2, "wobble of 0.04 hex goes")
        bend = [(0.0, 0.0), (3.0, 0.5), (6.0, 0.0)]
        (line,) = self._lines({1: bend})
        self.assertEqual(len(line), 3, "a bend of 0.5 hex stays")

    def test_a_closed_ring_stays_closed(self) -> None:
        ring = [(2.0, 2.0), (5.0, 2.0), (5.0, 5.0), (2.0, 5.0), (2.0, 2.0)]
        (line,) = self._lines({1: ring})
        self.assertEqual(line[0], line[-1])
        self.assertEqual(len(line), 5)

    def test_deterministic_and_sorted_by_first_point(self) -> None:
        ways = {7: [(6.0, 1.0), (7.0, 4.0)], 3: [(1.0, 1.0), (2.0, 5.0)]}
        lines = self._lines(ways)
        self.assertEqual(lines, self._lines(dict(reversed(list(ways.items())))))
        self.assertEqual([round(line[0][0]) for line in lines], [1, 6])

    def test_a_road_keeps_its_class_through_a_junction_free_joint(self) -> None:
        def way(highway: str, a: int, b: int) -> tuple:
            return ({"highway": highway}, [(0.0, 0.0), (1.0, 0.0)], (a, b))

        def long_way(highway: str, a: int, b: int) -> tuple:
            return ({"highway": highway}, [(0.0, 0.0), (90000.0, 0.0)], (a, b))

        ways = {1: long_way("trunk", 1, 2), 2: way("primary", 2, 3), 3: way("primary", 3, 4), 4: way("secondary", 4, 5)}
        self.assertEqual(import_map.road_classes(ways), {1: 1, 2: 1, 3: 1, 4: 3})
        self.assertEqual(import_map.road_classes({1: way("trunk", 1, 2)}), {1: 2}, "a short stub is class 2")
        ways[5] = way("primary", 3, 9)  # a junction at node 3: the chain stops there
        self.assertEqual(import_map.road_classes(ways)[3], 2)
        self.assertEqual(import_map.road_classes({1: way("primary", 1, 2), 2: way("primary", 2, 3)}), {1: 2, 2: 2})

    def test_a_river_class_grows_downstream_whatever_its_name(self) -> None:
        def way(name: str, a: int, b: int, km: float) -> tuple:
            return ({"name": name}, [(0.0, 0.0), (km * 1000.0, 0.0)], (a, b))

        ways = {1: way("Lyna", 1, 2, 60.0), 2: way("Lava", 2, 3, 30.0), 3: way("Brook", 7, 3, 5.0)}
        classes = import_map.river_classes(ways)
        self.assertEqual((classes[1], classes[2], classes[3]), (1, 2, 0))

    def test_the_tres_has_real_road_and_river_lines_with_classes_and_tactical_has_none(self) -> None:
        text = SAMPLE_OP_MAP.read_text(encoding="utf-8")
        for key in ("road", "river"):
            self.assertIn("\n%s_lines = Array[PackedVector2Array]([PackedVector2Array(" % key, text)
            self.assertIn("\n%s_line_classes = PackedInt32Array(" % key, text)
            self.assertLess(text.index("border_lines ="), text.index("%s_lines =" % key))
            self.assertLess(text.index("%s_line_classes =" % key), text.index("elevation_m ="))
        self.assertNotIn("road_lines", SAMPLE_MAP.read_text(encoding="utf-8"))

    def test_the_tres_has_border_lines_in_world_units_and_tactical_has_none(self) -> None:
        text = SAMPLE_OP_MAP.read_text(encoding="utf-8")
        self.assertIn("\nborder_lines = Array[PackedVector2Array]([PackedVector2Array(", text)
        self.assertLess(text.index("country_rows ="), text.index("border_lines ="))
        self.assertLess(text.index("border_lines ="), text.index("elevation_m ="))
        self.assertNotIn("border_lines", SAMPLE_MAP.read_text(encoding="utf-8"))


def theatre_places_answer() -> dict:
    """Real names at real positions (hand-written, rounded), as a place-tile answer for the Suwalki theatre."""
    rows = [  # id, place, name, population, lat, lon
        (1, "town", "Suwałki", "69000", 54.1118, 22.9309), (2, "city", "Białystok", "295000", 53.1325, 23.1688),
        (3, "city", "Kaunas", "300000", 54.8985, 23.9036), (4, "city", "Vilnius", "540000", 54.6872, 25.2797),
        (5, "city", "Kaliningrad", "490000", 54.7104, 20.4522), (6, "city", "Hrodna", "360000", 53.6694, 23.8131),
        (7, "town", "Mońki", "9500", 53.4026, 22.8056), (8, "town", "Mrągowo", "21000", 53.8648, 21.3045),
        (9, "village", "Dużawieś", "1500", 54.0500, 22.8000), (10, "village", "Maławieś", "999", 54.0600, 22.9000),
        (11, "village", "Beztagu", "", 54.0700, 22.9500), (12, "town", "Marijampolė", "36000", 54.5598, 23.3541),
    ]  # fmt: skip
    elements = []
    for node_id, place, name, population, lat, lon in rows:
        tags = {"place": place, "name": name, "name:en": name + " EN"}
        if population:
            tags["population"] = population
        elements.append({"type": "node", "id": node_id, "lat": lat, "lon": lon, "tags": tags})
    return {"elements": elements}


THEATRE_CENTRE = (54.20, 22.888)


def theatre_layout() -> "import_map.HexLayout":
    e, n = import_map.to_utm(*THEATRE_CENTRE, 34)
    return import_map.HexLayout.centred(68, 64, 5000.0, e, n)


class PlacesTest(unittest.TestCase):
    def _selected(self, extra: list = ()) -> dict:
        answer = theatre_places_answer()
        answer["elements"] += list(extra)
        found = import_map.osm_places(answer)
        return {p["name"]: p for p in import_map.select_places(found, theatre_layout(), 34)}

    def test_query_asks_for_named_place_nodes(self) -> None:
        query = import_map.places_query(54.0, 22.5, 54.5, 23.0)
        self.assertIn('node["place"~"^(city|town|village)$"]["name"](54.00000,22.50000,54.50000,23.00000);', query)

    def test_golden_cities_and_towns_have_the_right_rank(self) -> None:
        places = self._selected()
        expected = {"Suwałki": 1, "Białystok": 0, "Kaunas": 0, "Vilnius": 0, "Kaliningrad": 0, "Hrodna": 0,
                    "Marijampolė": 1}  # fmt: skip
        for name, rank in expected.items():
            self.assertIn(name, places)
            self.assertEqual(places[name]["rank"], rank, name)

    def test_diacritics_are_kept_and_name_en_is_not_used(self) -> None:
        places = self._selected()
        for name in ("Suwałki", "Mońki", "Mrągowo", "Marijampolė"):
            self.assertIn(name, places)
        self.assertFalse([n for n in places if n.endswith(" EN")])

    def test_villages_need_a_population_of_a_thousand(self) -> None:
        places = self._selected()
        self.assertEqual(places["Dużawieś"]["rank"], 2)
        self.assertNotIn("Maławieś", places, "999 inhabitants")
        self.assertNotIn("Beztagu", places, "no population tag")

    def test_unnamed_nodes_and_other_place_kinds_are_not_read(self) -> None:
        extra = [{"type": "node", "id": 90, "lat": 54.1, "lon": 22.9, "tags": {"place": "city"}},
                 {"type": "node", "id": 91, "lat": 54.1, "lon": 22.9, "tags": {"place": "hamlet", "name": "Weiler"}},
                 {"type": "node", "id": 92, "lat": 54.1, "lon": 22.9, "tags": {"name": "Nope"}}]  # fmt: skip
        places = self._selected(extra)
        self.assertNotIn("Weiler", places)
        self.assertNotIn("Nope", places)
        self.assertEqual(len(places), 10)

    def test_a_place_off_the_map_is_dropped_and_a_node_in_two_tiles_counts_once(self) -> None:
        answer = theatre_places_answer()
        answer["elements"].append({"type": "node", "id": 50, "lat": 50.0, "lon": 10.0,
                                   "tags": {"place": "city", "name": "Berlin-ish"}})  # fmt: skip
        found = import_map.osm_places(answer) * 2
        names = [p["name"] for p in import_map.select_places(found, theatre_layout(), 34)]
        self.assertNotIn("Berlin-ish", names)
        self.assertEqual(len(names), len(set(names)))

    def test_positions_are_world_units_like_the_border_lines(self) -> None:
        layout = import_map.HexLayout.centred(10, 8, 1000.0, *import_map.to_utm(54.5, 22.5, 34))
        e, n = layout.centre(0, 0)
        lat, lon = import_map.from_utm(e, n, 34)
        place = {"id": 1, "rank": 0, "name": "Origin", "population": 0, "lat": lat, "lon": lon}
        got = import_map.select_places([place], layout, 34)[0]
        self.assertAlmostEqual(got["x"], 0.0, places=4)
        self.assertAlmostEqual(got["z"], 0.0, places=4)
        e, n = layout.centre(3, 2)
        lat, lon = import_map.from_utm(e, n, 34)
        got = import_map.select_places([dict(place, lat=lat, lon=lon)], layout, 34)[0]
        self.assertAlmostEqual(got["x"], import_map.SQRT3 * (3 - 1 + 1), places=4)  # q = col - row // 2 = 2, r = 2
        self.assertAlmostEqual(got["z"], 3.0, places=4)

    def test_the_total_is_capped_by_dropping_the_smallest_villages_only(self) -> None:
        layout = theatre_layout()
        base = theatre_places_answer()["elements"]
        extra = [{"type": "node", "id": 1000 + k, "lat": 54.0 + k * 0.001, "lon": 22.5,
                  "tags": {"place": "village", "name": "V%04d" % k, "population": str(1000 + k)}}
                 for k in range(600)]  # fmt: skip
        found = import_map.osm_places({"elements": base + extra})
        chosen = import_map.select_places(found, layout, 34)
        self.assertEqual(len(chosen), import_map.PLACE_MAX_TOTAL)
        names = {p["name"] for p in chosen}
        for name in ("Suwałki", "Białystok", "Kaunas", "Vilnius", "Kaliningrad", "Hrodna", "Mońki", "Mrągowo"):
            self.assertIn(name, names)
        villages = [p["name"] for p in chosen if p["rank"] == 2]
        self.assertIn("V0599", villages, "the largest village stays")
        self.assertNotIn("V0000", villages, "the smallest goes")
        self.assertEqual(villages[0], "V0599", "largest first")

    def test_order_is_rank_then_population_then_name_then_id(self) -> None:
        places = [{"id": 3, "rank": 2, "name": "B", "population": 2000, "lat": 54.2, "lon": 22.9},
                  {"id": 2, "rank": 2, "name": "A", "population": 2000, "lat": 54.2, "lon": 22.9},
                  {"id": 4, "rank": 2, "name": "C", "population": 5000, "lat": 54.2, "lon": 22.9},
                  {"id": 1, "rank": 1, "name": "T", "population": 1, "lat": 54.2, "lon": 22.9}]  # fmt: skip
        got = [p["name"] for p in import_map.select_places(places, theatre_layout(), 34)]
        self.assertEqual(got, ["T", "C", "A", "B"])
        self.assertEqual(got, [p["name"] for p in import_map.select_places(places[::-1], theatre_layout(), 34)])

    def test_the_tres_has_places_in_selection_order_and_tactical_has_none(self) -> None:
        text = SAMPLE_OP_MAP.read_text(encoding="utf-8")
        arrays = _arrays(text)
        self.assertEqual(arrays["place_names"], '"Miasto", "Żółć-Ąć", "Mońki", "Duża Wieś"')
        self.assertEqual(arrays["place_ranks"], "0, 1, 1, 2")
        self.assertEqual(len(arrays["place_positions"].split(",")), 8)
        self.assertLess(text.index("border_lines ="), text.index("place_names ="))
        self.assertLess(text.index("place_ranks ="), text.index("elevation_m ="))
        self.assertNotIn("place_names", SAMPLE_MAP.read_text(encoding="utf-8"))

    def test_places_tile_missing_offline_is_named(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(SystemExit) as raised:
                import_map.places_tile_paths(Path(tmp), 54.45, 22.40, 54.55, 22.60, True, 0.5)
            self.assertIn("pl1_54.0000_22.0000_0.5000.json", str(raised.exception))


class PlacesImportTest(unittest.TestCase):
    def test_two_imports_are_byte_identical_and_hold_the_places(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            outs = []
            for k in range(2):
                out = Path(tmp) / ("m%d.tres" % k)
                import_map.run(OP_ARGS + ["--offline", "--cache=%s" % OP_CACHE, "--dem=%s" % OP_DEM_FIXTURE,
                                                      "--out=%s" % out])  # fmt: skip
                outs.append(out.read_bytes())
        self.assertEqual(outs[0], outs[1])
        self.assertIn("Mońki".encode("utf-8"), outs[0])
        self.assertNotIn(b"Poza Mapa", outs[0])
        self.assertNotIn(b"Mala Wies", outs[0])


class FillCountriesTest(unittest.TestCase):
    def _fill(self, line: list, seeds: list) -> bytearray:
        barrier = import_map.border_barrier(10, 10, [line], 0.0, 0.0, 1.0)
        return import_map.fill_countries(10, 10, barrier, seeds, 0.0, 0.0, 1.0)

    def test_each_side_gets_its_seed_and_the_border_points_the_majority(self) -> None:
        owner = self._fill([(4.0, -1.0), (4.0, 11.0)], [("PL", 1.0, 5.0), ("LT", 8.0, 5.0)])
        row = list(owner[50:60])
        self.assertEqual(row[:4], [0] * 4)
        self.assertEqual(row[5:], [1] * 5)
        self.assertEqual(row[4], 0, "a border point with 1 west and 1 east neighbour (+ 2 on the line): tie -> first")

    def test_a_border_point_follows_the_majority_of_its_neighbours(self) -> None:
        barrier = bytearray(9)
        barrier[4] = 1  # centre of a 3 x 3 lattice, an island of border
        owner = import_map.fill_countries(3, 3, barrier, [("PL", 0.0, 0.0)], 0.0, 0.0, 1.0)
        self.assertEqual(owner[4], 0, "all 4 neighbours belong to PL")
        owner = import_map.fill_countries(3, 3, bytearray([0, 0, 0, 0, 0, 0, 0, 0, 0]), [("PL", 0.0, 0.0)], 0.0, 0.0, 1.0)
        self.assertEqual(set(owner), {0})
        barrier = bytearray([0, 1, 0, 1, 1, 1, 0, 1, 0])  # four corners cut off by a cross; the centre has no voters
        owner = import_map.fill_countries(3, 3, barrier, [("PL", 0.0, 0.0)], 0.0, 0.0, 1.0)
        self.assertEqual(owner[4], import_map.NO_COUNTRY, "no neighbour owns a country: none")
        barrier = bytearray([0, 0, 0, 1, 1, 1, 0, 0, 0])
        owner = import_map.fill_countries(3, 3, barrier, [("PL", 0.0, 0.0), ("LT", 0.0, 2.0)], 0.0, 0.0, 1.0)
        self.assertEqual(list(owner), [0, 0, 0, 0, 0, 0, 1, 1, 1], "the middle row has 1 vote each way: the first wins")
        owner = import_map.fill_countries(3, 3, barrier, [("LT", 0.0, 2.0), ("PL", 0.0, 0.0)], 0.0, 0.0, 1.0)
        self.assertEqual(list(owner), [1, 1, 1, 0, 0, 0, 0, 0, 0], "ties follow the --countries order")

    def test_a_gap_in_the_border_names_both_countries(self) -> None:
        with self.assertRaises(ValueError) as raised:
            self._fill([(4.0, -1.0), (4.0, 3.0)], [("PL", 1.0, 5.0), ("LT", 8.0, 5.0)])
        self.assertIn("two seeds in one region", str(raised.exception))
        self.assertIn("PL", str(raised.exception))
        self.assertIn("LT", str(raised.exception))

    def test_a_seed_on_the_border_or_off_the_map_is_an_error(self) -> None:
        with self.assertRaises(ValueError):
            self._fill([(4.0, -1.0), (4.0, 11.0)], [("PL", 4.0, 5.0)])
        with self.assertRaises(ValueError):
            self._fill([(4.0, -1.0), (4.0, 11.0)], [("PL", 40.0, 5.0)])

    def test_hex_country_is_the_most_land_points_ties_first(self) -> None:
        self.assertEqual(import_map.hex_country([3, 5, 1]), 1)
        self.assertEqual(import_map.hex_country([4, 4]), 0)
        self.assertEqual(import_map.hex_country([0, 0]), import_map.NO_COUNTRY)
        self.assertEqual(import_map.hex_country([]), import_map.NO_COUNTRY)


class CountriesOptionTest(unittest.TestCase):
    def test_parse(self) -> None:
        self.assertEqual(import_map.parse_countries(["PL:54.1,22.9,LT:54.9,23.9"]), [("PL", 54.1, 22.9), ("LT", 54.9, 23.9)])
        self.assertEqual(import_map.parse_countries(["PL:54.1,22.9", "LT:54.9,23.9"]), [("PL", 54.1, 22.9), ("LT", 54.9, 23.9)])

    def test_bad_input(self) -> None:
        for bad in (["PL:54.1"], ["PL54.1,22.9"], ["pl:54.1,22.9"], ["POL:54.1,22.9"], ["PL:a,b"],
                    ["PL:1,2", "PL:3,4"]):  # fmt: skip
            with self.assertRaises(ValueError, msg=str(bad)):
                import_map.parse_countries(bad)

    def test_the_operational_defaults(self) -> None:
        self.assertEqual([c[0] for c in import_map.OP_COUNTRIES], ["PL", "LT", "BY", "RU"])
        self.assertEqual(import_map.OP_COUNTRIES[3], ("RU", 54.71, 20.51))

    def test_tactical_with_countries_is_refused(self) -> None:
        with self.assertRaises(SystemExit):
            import_map.run(SAMPLE_ARGS + ["--offline", "--countries=PL:54.2,22.9", "--out=/nonexistent/x.tres"])

    def test_tactical_output_has_no_countries(self) -> None:
        self.assertNotIn("countries", SAMPLE_MAP.read_text(encoding="utf-8"))


class BorderTilesTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self._download = import_map._download
        self._pause = import_map.RETRY_PAUSE_S
        import_map.RETRY_PAUSE_S = 0.0
        self.calls = []

    def tearDown(self) -> None:
        import_map._download = self._download
        import_map.RETRY_PAUSE_S = self._pause
        shutil.rmtree(self.dir, ignore_errors=True)

    def _fake_download(self) -> None:
        def download(url: str, target: Path, data: bytes = None) -> None:
            self.calls.append((target.name, data))
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text('{"version": 0.6, "elements": []}\n', encoding="utf-8")

        import_map._download = download

    def test_the_border_query_asks_for_country_relation_member_ways_only(self) -> None:
        query = import_map.border_query(54.0, 22.5, 54.5, 23.0)
        self.assertIn('rel["boundary"="administrative"]["admin_level"="2"](54.00000,22.50000,54.50000,23.00000)', query)
        self.assertIn("way(r)(54.00000,22.50000,54.50000,23.00000)", query)
        self.assertNotIn("landuse", query)
        self.assertNotIn("natural", query)

    def test_border_tiles_sit_next_to_the_land_cover_tiles_with_their_own_version(self) -> None:
        write_op_cache(self.dir, 0.5)
        self.assertEqual(import_map.border_tile_path(self.dir, 54.5, 22.5, 0.5).name, "bd1_54.5000_22.5000_0.5000.json")
        self.assertTrue(import_map.border_tile_path(self.dir, 54.5, 22.5, 0.5).exists())
        self.assertNotEqual(import_map.border_tile_path(self.dir, 54.5, 22.5, 0.5), import_map.osm_tile_path(self.dir, 54.5, 22.5, 0.5))

    def test_offline_with_a_complete_cache_never_downloads(self) -> None:
        write_op_cache(self.dir, 0.5)
        self._fake_download()
        paths = import_map.border_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, True, 0.5)
        self.assertEqual(len(paths), 4)
        self.assertEqual(self.calls, [])

    def test_a_missing_border_tile_fails_offline_naming_the_tile(self) -> None:
        write_op_cache(self.dir, 0.5)
        import_map.border_tile_path(self.dir, 54.5, 22.5, 0.5).unlink()
        with self.assertRaises(SystemExit) as raised:
            import_map.border_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, True, 0.5)
        self.assertIn("54.5000 N 22.5000 E", str(raised.exception))
        self.assertIn("border", str(raised.exception))
        self.assertIn("bd1_54.5000_22.5000_0.5000.json", str(raised.exception))

    def test_only_the_missing_border_tiles_are_downloaded_never_land_cover(self) -> None:
        write_op_cache(self.dir, 0.5)
        import_map.border_tile_path(self.dir, 54.0, 22.0, 0.5).unlink()
        land_before = {p.name: p.read_text(encoding="utf-8") for p in (self.dir / "osm").glob("op1_*.json")}
        self._fake_download()
        import_map.osm_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, False, 0.5)
        import_map.border_tile_paths(self.dir, 54.45, 22.40, 54.55, 22.60, False, 0.5)
        self.assertEqual([name for name, _ in self.calls], ["bd1_54.0000_22.0000_0.5000.json.check"])
        self.assertIn(b"admin_level", self.calls[0][1])
        land_after = {p.name: p.read_text(encoding="utf-8") for p in (self.dir / "osm").glob("op1_*.json")}
        self.assertEqual(land_before, land_after)

    def test_borders_only_ways_count_whatever_their_tags(self) -> None:
        answer = {"elements": [{"type": "node", "id": 1, "lat": 54.0, "lon": 22.0}, {"type": "node", "id": 2, "lat": 54.1, "lon": 22.1},
                               {"type": "way", "id": 7, "nodes": [1, 2]},
                               {"type": "way", "id": 8, "nodes": [1, 2], "tags": {"highway": "primary"}}]}  # fmt: skip
        self.assertEqual(list(import_map.osm_borders(answer)), [])
        self.assertEqual(sorted(import_map.osm_borders(answer, True)), [7, 8])
        answer["elements"][2]["tags"] = {"boundary": "administrative", "admin_level": "2"}
        self.assertEqual(list(import_map.osm_borders(answer)), [7])


class CountryImportTest(unittest.TestCase):
    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _args(self, osm: Path = None) -> list:
        args = [a for a in OP_ARGS if not a.startswith(("--sea-seed", "--countries"))]
        return args + ["--offline", "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % (self.dir / "c.tres"),
                       "--osm=%s" % (osm or OP_CACHE)]  # fmt: skip

    def _case(self, case: str, seeds: str = COUNTRY_SEEDS) -> dict:
        import_map.run(self._args(FIXTURES / ("country_%s.json" % case)) + ["--countries=%s" % seeds])
        return _arrays((self.dir / "c.tres").read_text(encoding="utf-8"))

    @staticmethod
    def _rows(arrays: dict, key: str) -> list:
        return [r.strip('"') for r in arrays[key].split(", ")]

    def test_committed_country_fixtures_are_current(self) -> None:
        for case in COUNTRY_CASES:
            text = (FIXTURES / ("country_%s.json" % case)).read_text(encoding="utf-8")
            self.assertEqual(text, json.dumps(fixture_country_osm(case), indent=1, sort_keys=True) + "\n", case)

    def test_a_straight_border_each_side_one_country(self) -> None:
        arrays = self._case("straight")
        self.assertEqual(arrays["countries"], '"PL", "LT"')
        rows = self._rows(arrays, "country_rows")
        self.assertEqual(len(rows), 8)
        for row in rows:
            self.assertTrue(all(len(r) == 10 for r in rows))
            self.assertEqual(row[0], "0", row)
            self.assertEqual(row[-1], "1", row)
            self.assertEqual(row.strip("01"), "", "land everywhere (no sea, no lake): " + row)
            self.assertEqual(row, "0" * row.count("0") + "1" * row.count("1"), "one border crossing per row: " + row)

    def test_a_diagonal_border_does_not_leak(self) -> None:
        rows = self._rows(self._case("diagonal"), "country_rows")
        flat = "".join(rows)
        self.assertGreater(flat.count("0"), 10)
        self.assertGreater(flat.count("1"), 10)
        # PL (seed west, 54.50 N 22.44 E) lies north-west of the line, LT south-east: row 0 is the north row
        self.assertEqual(rows[0][0], "0")
        self.assertEqual(rows[-1][-1], "1")
        for row in rows:
            self.assertEqual(row, "0" * row.count("0") + "1" * row.count("1"), row)

    def test_a_lake_across_the_border_has_no_country_and_the_shores_keep_theirs(self) -> None:
        arrays = self._case("lake")
        terrain = self._rows(arrays, "terrain_rows")
        rows = self._rows(arrays, "country_rows")
        lake = [(r, c) for r in range(8) for c in range(10) if terrain[r][c] == "W"]
        self.assertGreaterEqual(len(lake), 4)
        for r, c in lake:
            self.assertEqual(rows[r][c], ".", "a water hex has no country")
        for r in {r for r, _ in lake}:
            cols = [c for rr, c in lake if rr == r]
            self.assertEqual(rows[r][min(cols) - 1], "0", "west shore")
            self.assertEqual(rows[r][max(cols) + 1], "1", "east shore")
        self.assertEqual(sum(row.count(".") for row in rows), len(lake))

    def test_a_gap_in_the_border_is_an_error(self) -> None:
        with self.assertRaises(ValueError) as raised:
            self._case("gap")
        self.assertIn("two seeds in one region", str(raised.exception))

    def test_a_land_area_closed_off_without_a_seed_is_an_error_listing_hexes(self) -> None:
        with self.assertRaises(ValueError) as raised:
            self._case("ring")
        self.assertIn("no country", str(raised.exception))
        self.assertRegex(str(raised.exception), r"first: \d+,\d+")

    def test_seeds_off_the_map_or_on_the_line_stop_the_import(self) -> None:
        with self.assertRaises(ValueError):
            self._case("straight", "PL:54.50,22.44,LT:54.50,23.90")
        with self.assertRaises(ValueError):
            self._case("straight", "PL:54.50,22.50,LT:54.50,22.56")

    def test_countries_without_any_border_way_is_an_error(self) -> None:
        with self.assertRaises(ValueError):
            import_map.run(self._args(OSM_FIXTURE) + ["--countries=%s" % COUNTRY_SEEDS])

    def test_the_committed_sample_needs_the_border_tiles_for_a_complete_border(self) -> None:
        cache = self.dir / "cache"
        write_op_cache(cache, 0.5)
        args = [a for a in OP_ARGS if not a.startswith("--out")] + ["--offline", "--cache=%s" % cache,
                                                                    "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % (self.dir / "o.tres")]  # fmt: skip
        import_map.run(args)
        self.assertEqual((self.dir / "o.tres").read_text(encoding="utf-8"), SAMPLE_OP_MAP.read_text(encoding="utf-8"))
        for tile in (cache / "osm").glob("bd1_*.json"):  # only the tagged half of the border (in the land tiles) is left
            tile.write_text('{"version": 0.6, "elements": []}\n', encoding="utf-8")
        with self.assertRaises(ValueError) as raised:
            import_map.run(args)
        self.assertIn("two seeds in one region", str(raised.exception))
        for tile in (cache / "osm").glob("bd1_*.json"):
            tile.unlink()
        with self.assertRaises(SystemExit) as missing:
            import_map.run(args)
        self.assertIn("border tile", str(missing.exception))

    def test_borders_in_both_files_are_merged_without_duplicates(self) -> None:
        cache = self.dir / "cache"
        write_op_cache(cache, 0.5)
        shutil.copy(import_map.border_tile_path(cache, 54.0, 22.5, 0.5), import_map.border_tile_path(cache, 54.0, 22.0, 0.5))
        args = [a for a in OP_ARGS if not a.startswith("--out")] + ["--offline", "--cache=%s" % cache,
                                                                    "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % (self.dir / "d.tres")]  # fmt: skip
        import_map.run(args)  # way 160 now comes from three files (one land-cover tile, two border tiles)
        self.assertEqual((self.dir / "d.tres").read_text(encoding="utf-8"), SAMPLE_OP_MAP.read_text(encoding="utf-8"))

    def test_the_sample_has_two_countries_and_none_on_water(self) -> None:
        arrays = _arrays(SAMPLE_OP_MAP.read_text(encoding="utf-8"))
        self.assertEqual(arrays["countries"], '"PL", "LT"')
        terrain = "".join(self._rows(arrays, "terrain_rows"))
        countries = "".join(self._rows(arrays, "country_rows"))
        self.assertEqual(len(terrain), len(countries))
        for t, c in zip(terrain, countries):
            self.assertEqual(t == "W", c == ".", "%s %s" % (t, c))
        self.assertIn("0", countries)
        self.assertIn("1", countries)


def read_png_gray(data: bytes) -> tuple:
    """(width, height, pixels) of a non-interlaced grayscale PNG of bit depth 1 (expanded to 0 / 255) or 8."""
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, idat, header = 8, b"", None
    while pos < len(data):
        (length,) = struct.unpack(">I", data[pos : pos + 4])
        kind, body = data[pos + 4 : pos + 8], data[pos + 8 : pos + 8 + length]
        assert struct.unpack(">I", data[pos + 8 + length : pos + 12 + length])[0] == zlib.crc32(kind + body) & 0xFFFFFFFF
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        pos += 12 + length
    width, height, depth, color, _, _, interlace = header
    assert color == 0 and interlace == 0 and depth in (1, 8)
    raw = zlib.decompress(idat)
    row_bytes = (width + 7) // 8 if depth == 1 else width
    prior = bytearray(row_bytes)
    pixels = bytearray()
    for r in range(height):
        kind = raw[r * (row_bytes + 1)]
        line = bytearray(raw[r * (row_bytes + 1) + 1 : (r + 1) * (row_bytes + 1)])
        for k in range(row_bytes):
            a = line[k - 1] if k else 0
            b = prior[k]
            c = prior[k - 1] if k else 0
            predictor = (0, a, b, (a + b) >> 1, import_map._paeth(a, b, c))[kind]
            line[k] = (line[k] + predictor) & 0xFF
        if depth == 1:
            pixels.extend(255 if line[c >> 3] & (0x80 >> (c & 7)) else 0 for c in range(width))
        else:
            pixels.extend(line)
        prior = line
    return width, height, bytes(pixels)


def _fields(text: str) -> dict:
    """Plain `key = value` lines of a .tres (the value text as written)."""
    result = {}
    for line in text.splitlines():
        if " = " in line and not line.startswith("["):
            key, value = line.split(" = ", 1)
            result[key] = value
    return result


class TerrainLayers:
    """The graphic layers of an imported .tres (TASK-126), decoded, with lookups by WGS84 point."""

    def __init__(self, text: str) -> None:
        fields = _fields(text)
        self.width = int(fields["layer_width"])
        self.height = int(fields["layer_height"])
        self.pixel_m = float(fields["layer_pixel_m"])
        self.origin_e = float(fields["layer_origin_easting"])
        self.origin_n = float(fields["layer_origin_northing"])
        self.relief_step = int(fields["layer_relief_step"])
        self.size = {"water": (self.width, self.height), "cover": (self.width, self.height),
                     "relief": ((self.width - 1) // self.relief_step + 1, (self.height - 1) // self.relief_step + 1)}  # fmt: skip
        self.png = {}
        self.pixels = {}
        for kind in ("water", "cover", "relief"):
            value = fields["layer_%s_png" % kind]
            self.png[kind] = base64.b64decode(value[value.index('"') + 1 : value.rindex('"')])
            w, h, self.pixels[kind] = read_png_gray(self.png[kind])
            assert (w, h) == self.size[kind], (kind, w, h)
        self.layout = import_map.HexLayout(int(fields["width"]), int(fields["height"]), float(fields["hex_spacing_m"]),
                                           float(fields["origin_easting"]), float(fields["origin_northing"]))  # fmt: skip
        self.terrain = "".join(r.strip('"') for r in _arrays(text)["terrain_rows"].split(", "))

    def pixel(self, lat: float, lon: float, kind: str = "water") -> tuple:
        e, n = import_map.to_utm(lat, lon, 34)
        size = self.pixel_m * (self.relief_step if kind == "relief" else 1)
        return int(round((e - self.origin_e) / size)), int(round((self.origin_n - n) / size))

    def at(self, kind: str, lat: float, lon: float) -> int:
        i, j = self.pixel(lat, lon, kind)
        width, height = self.size[kind]
        assert 0 <= i < width and 0 <= j < height, (lat, lon)
        return self.pixels[kind][j * width + i]

    def hex_terrain(self, lat: float, lon: float) -> str:
        col, row = self.layout.tile_at(*import_map.to_utm(lat, lon, 34))
        return self.terrain[row * self.layout.width + col]


class HillshadeTest(unittest.TestCase):
    def test_flat_ground_is_constant(self) -> None:
        shade = import_map.hillshade([120.0] * 30, 6, 5, 250.0)
        self.assertEqual(set(shade), {import_map.RELIEF_FLAT})
        self.assertEqual(import_map.RELIEF_FLAT, 180)

    def test_a_slope_facing_the_north_west_is_brighter_than_one_facing_the_south_east(self) -> None:
        cols, rows = 7, 7
        # rising towards the south-east = facing the north-west, and the reverse
        facing_nw = [10.0 * (c + r) for r in range(rows) for c in range(cols)]
        facing_se = [-v for v in facing_nw]
        nw = import_map.hillshade(facing_nw, cols, rows, 250.0)[3 * cols + 3]
        se = import_map.hillshade(facing_se, cols, rows, 250.0)[3 * cols + 3]
        self.assertGreater(nw, import_map.RELIEF_FLAT)
        self.assertLess(se, import_map.RELIEF_FLAT)

    def test_exaggeration_strengthens_the_shading(self) -> None:
        heights = [5.0 * c for r in range(3) for c in range(3)]  # rising east: facing west, half lit
        mild = import_map.hillshade(heights, 3, 3, 250.0, z=1.0)[4]
        strong = import_map.hillshade(heights, 3, 3, 250.0, z=8.0)[4]
        self.assertLess(abs(mild - import_map.RELIEF_FLAT), abs(strong - import_map.RELIEF_FLAT))


class DownsampleTest(unittest.TestCase):
    def test_constant_stays_constant_and_size_keeps_both_edges(self) -> None:
        values, cols, rows = import_map.downsample([7.0] * (9 * 5), 9, 5, 2)
        self.assertEqual((cols, rows), (5, 3))
        self.assertEqual(values, [7.0] * 15)

    def test_a_ramp_keeps_its_values_on_the_kept_points(self) -> None:
        ramp = [float(c) for r in range(5) for c in range(9)]
        values, cols, _ = import_map.downsample(ramp, 9, 5, 2)
        self.assertEqual(values[1:4], [2.0, 4.0, 6.0], "tent filter centred on the kept points")

    def test_a_spike_is_spread_not_dropped(self) -> None:
        spike = [0.0] * 25
        spike[1 * 5 + 1] = 16.0  # between kept points (0 and 2)
        values, _, _ = import_map.downsample(spike, 5, 5, 2)
        self.assertGreater(values[0], 0.0)
        self.assertEqual(import_map.downsample(spike, 5, 5, 1)[0], spike)


class PngTest(unittest.TestCase):
    def test_eight_bit_round_trip(self) -> None:
        pixels = bytes((7 * i + (i // 13) * 31) & 0xFF for i in range(13 * 9))
        self.assertEqual(read_png_gray(import_map.png_gray(13, 9, pixels)), (13, 9, pixels))

    def test_one_bit_round_trip_expands_to_white(self) -> None:
        pixels = bytes(1 if (i * 7) % 5 < 2 else 0 for i in range(11 * 4))
        width, height, decoded = read_png_gray(import_map.png_gray(11, 4, pixels, 1))
        self.assertEqual((width, height), (11, 4))
        self.assertEqual(decoded, bytes(255 if p else 0 for p in pixels))

    def test_unfiltered_round_trip(self) -> None:
        pixels = bytes((i * 3) % 7 for i in range(10 * 6))
        self.assertEqual(read_png_gray(import_map.png_gray(10, 6, pixels, 8, False)), (10, 6, pixels))

    def test_the_same_pixels_give_the_same_bytes(self) -> None:
        pixels = bytes(range(256)) * 4
        self.assertEqual(import_map.png_gray(64, 16, pixels), import_map.png_gray(64, 16, bytes(pixels)))


class OperationalLayersTest(unittest.TestCase):
    """Graphic layers of the synthetic operational sample (10 x 8 hexes of 1 km, 250 m pixels; TASK-126)."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.text = SAMPLE_OP_MAP.read_text(encoding="utf-8")
        cls.layers = TerrainLayers(cls.text)

    def test_the_layers_cover_the_map_at_250_m(self) -> None:
        layers = self.layers
        self.assertEqual(layers.pixel_m, 250.0)
        min_e, min_n, max_e, max_n = layers.layout.bounds()
        self.assertEqual(layers.width, int((max_e - min_e) // 250.0) + 1)
        self.assertEqual(layers.height, int((max_n - min_n) // 250.0) + 1)
        self.assertAlmostEqual(layers.origin_e, min_e, places=2)
        self.assertAlmostEqual(layers.origin_n, min_n + (layers.height - 1) * 250.0, places=2)
        self.assertEqual(layers.relief_step, 2, "the relief has 500 m pixels")

    def test_two_imports_give_identical_layer_bytes(self) -> None:
        tmp = Path(tempfile.mkdtemp())
        try:
            texts = []
            for name in ("a.tres", "b.tres"):
                import_map.run(OP_ARGS + ["--offline", "--cache=%s" % OP_CACHE, "--dem=%s" % OP_DEM_FIXTURE,
                                          "--out=%s" % (tmp / name)])  # fmt: skip
                texts.append(TerrainLayers((tmp / name).read_text(encoding="utf-8")).png)
            self.assertEqual(texts[0], texts[1])
            self.assertEqual(texts[0], self.layers.png, "re-run tools/test_import_map.py --make-fixtures")
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_lake_pixels_are_water(self) -> None:
        self.assertEqual(self.layers.at("water", 54.475, 22.5625), 255)
        self.assertEqual(self.layers.at("cover", 54.475, 22.5625), import_map.COVER_CLASSES.index("W"))

    def test_the_coast_separates_sea_and_land(self) -> None:
        # the coast segment (54.515, 22.47) - (54.495, 22.40); the sea lies to its north-west
        self.assertEqual(self.layers.at("water", 54.5085, 22.4300), 255, "~450 m off the coast")
        self.assertEqual(self.layers.at("water", 54.5020, 22.4400), 0, "~350 m inland")
        self.assertEqual(self.layers.at("water", 54.4900, 22.4500), 0, "inland")

    def test_forest_inside_its_polygon_not_in_the_clearing_or_outside(self) -> None:
        forest = import_map.COVER_CLASSES.index("F")
        self.assertEqual(self.layers.at("cover", 54.4880, 22.5000), forest)
        self.assertNotEqual(self.layers.at("cover", 54.4815, 22.4700), forest, "the clearing (inner ring)")
        self.assertNotEqual(self.layers.at("cover", 54.4950, 22.4500), forest, "north of the forest")

    def test_town_is_urban_and_military_is_not(self) -> None:
        urban = import_map.COVER_CLASSES.index("U")
        self.assertEqual(self.layers.at("cover", 54.5070, 22.5550), urban)
        self.assertNotEqual(self.layers.at("cover", 54.5200, 22.5730), urban, "military areas are not drawn urban")

    def test_wetland_is_marsh(self) -> None:
        self.assertEqual(self.layers.at("cover", 54.4700, 22.5200), import_map.COVER_CLASSES.index("M"))

    def test_the_north_west_flank_of_the_hill_is_brighter_than_the_south_east_flank(self) -> None:
        nw = self.layers.at("relief", 54.5180, 22.4990)
        se = self.layers.at("relief", 54.5120, 22.5110)
        self.assertGreater(nw, import_map.RELIEF_FLAT + 10)
        self.assertLess(se, import_map.RELIEF_FLAT - 10)

    def test_the_sea_is_flat(self) -> None:
        sea = self.layers.at("relief", 54.5300, 22.4300)  # inside the lagoon polygon, DEM slope only
        self.assertLess(abs(sea - import_map.RELIEF_FLAT), 10)

    def test_the_hex_values_do_not_depend_on_the_layers(self) -> None:
        tmp = Path(tempfile.mkdtemp())
        try:
            layout = self.layers.layout
            settings = import_map.Settings(import_map.OPERATIONAL, sea_seeds=[tuple(map(float, OP_SEED.split(",")))],
                                           countries=import_map.parse_countries([OP_COUNTRIES]))  # fmt: skip
            tiles = sorted((OP_CACHE / "osm").glob("op1_*.json"))
            borders = sorted((OP_CACHE / "osm").glob("bd1_*.json"))
            dem = import_map.Dem([OP_DEM_FIXTURE])
            with_layers = import_map.build_map(layout, 34, dem, tiles, settings, borders)
            settings.layers = False
            without = import_map.build_map(layout, 34, dem, tiles, settings, borders)
            self.assertIsNone(without["layers"])
            self.assertIsNotNone(with_layers["layers"])
            self.assertEqual(with_layers["tiles"], without["tiles"])
            bbox = (0.0, 0.0, 0.0, 0.0)
            import_map.write_tres(tmp / "w.tres", "m", "m", layout, 34, with_layers, bbox)
            import_map.write_tres(tmp / "o.tres", "m", "m", layout, 34, without, bbox)
            layered = (tmp / "w.tres").read_text(encoding="utf-8").splitlines()
            plain = (tmp / "o.tres").read_text(encoding="utf-8").splitlines()
            self.assertEqual([line for line in layered if not line.startswith("layer_")], plain)
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_a_pond_smaller_than_its_hex_stays_water(self) -> None:
        layout = self.layers.layout
        pond = {"elements": [{"type": "node", "id": k + 1, "lat": lat, "lon": lon} for k, (lat, lon) in enumerate(
            [(54.4800, 22.4800), (54.4800, 22.4924), (54.4841, 22.4924), (54.4841, 22.4800)])]
            + [{"type": "way", "id": 1, "nodes": [1, 2, 3, 4, 1], "tags": {"natural": "water"}}]}  # fmt: skip
        result = import_map.build_map(layout, 34, import_map.Dem([OP_DEM_FIXTURE]), pond,
                                      import_map.Settings(import_map.OPERATIONAL))  # fmt: skip
        self.assertNotIn("water", {t["terrain"] for t in result["tiles"].values()}, "800 x 450 m: no hex is water")
        layers = result["layers"]
        water = [k for k, v in enumerate(layers["water"]) if v]
        columns = {k % layers["width"] for k in water}
        rows = {k // layers["width"] for k in water}
        self.assertGreaterEqual(len(columns), 3, "at least 3 px wide")
        self.assertGreaterEqual(len(rows), 1)

    def test_tactical_maps_have_no_layers(self) -> None:
        self.assertNotIn("layer_", SAMPLE_MAP.read_text(encoding="utf-8"))


class TacticalLayerTest(unittest.TestCase):
    """`--profile=layer` (TASK-094b): the theatre-wide tactical layer in chunks, on the synthetic operational
    fixture (coast, lake, forest, town, wetland, a primary road and a river)."""

    ARGS = ["--profile=layer", "--center=54.5,22.5", "--size=36x28", "--name=sample_layer",
            "--sea-seed=%s" % OP_SEED, "--offline", "--cache=%s" % OP_CACHE, "--dem=%s" % OP_DEM_FIXTURE]  # fmt: skip

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self._chunk = import_map.LAYER_CHUNK
        import_map.LAYER_CHUNK = 16  # several chunks on the small sample

    def tearDown(self) -> None:
        import_map.LAYER_CHUNK = self._chunk
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str) -> Path:
        out = self.dir / name
        import_map.run(self.ARGS + ["--out=%s" % out])
        return out

    @staticmethod
    def _planes(path: Path) -> bytes:
        text = path.read_text(encoding="utf-8")
        data = text.split('data = PackedByteArray("')[1].split('")')[0]
        return zlib.decompress(base64.b64decode(data))

    def test_layer_is_byte_identical_and_chunked(self) -> None:
        a, b = self._import("a"), self._import("b")
        names = sorted(f.name for f in a.iterdir())
        self.assertEqual(names, sorted(f.name for f in b.iterdir()))
        self.assertEqual(names, ["chunk_%d_%d.tres" % (x, y) for x in range(3) for y in range(2)] + ["layer.tres"])
        for name in names:
            self.assertEqual((a / name).read_bytes(), (b / name).read_bytes(), name)
        index = (a / "layer.tres").read_text(encoding="utf-8")
        for line in ("width = 36", "height = 28", "chunk_size = 16", "hex_spacing_m = 250.0", 'crs = "EPSG:32634"',
                     "GLO-90", "OpenStreetMap"):  # fmt: skip
            self.assertIn(line, index)
        corner = (a / "chunk_2_1.tres").read_text(encoding="utf-8")
        self.assertIn("column = 32", corner)
        self.assertIn("row = 16", corner)
        self.assertIn("width = 4", corner)
        self.assertIn("height = 12", corner)
        self.assertEqual(len(self._planes(a / "chunk_2_1.tres")), 5 * 4 * 12)

    @staticmethod
    def _fields(path: Path) -> dict:
        return dict(line.split(" = ", 1) for line in path.read_text(encoding="utf-8").splitlines() if " = " in line)

    def test_the_chunks_tile_the_land_cover_raster(self) -> None:
        out = self._import("r")
        index = self._fields(out / "layer.tres")
        self.assertEqual(float(index["land_cover_cell_m"]), 16.0)
        width, height = int(index["land_cover_width"]), int(index["land_cover_height"])
        layout = import_map.HexLayout.centred(36, 28, 250.0, *import_map.to_utm(54.5, 22.5, 34))
        min_e, min_n, max_e, max_n = layout.bounds()
        self.assertEqual(width, int((max_e - min_e) // 16.0) + 1)
        self.assertEqual(height, int((max_n - min_n) // 16.0) + 1)
        raster = [bytearray(width) for _ in range(height)]
        filled = 0
        for cx in range(3):
            for cy in range(2):
                chunk = self._fields(out / ("chunk_%d_%d.tres" % (cx, cy)))
                i0, j0 = int(chunk["cover_column"]), int(chunk["cover_row"])
                w, h = int(chunk["cover_width"]), int(chunk["cover_height"])
                cells = zlib.decompress(base64.b64decode(chunk["cover"].split('"')[1]))
                self.assertEqual(len(cells), w * h)
                for j in range(h):
                    raster[j0 + j][i0:i0 + w] = cells[j * w:(j + 1) * w]
                filled += w * h
                # the window holds the cells of the chunk's hexes, give or take a hex corner
                centre_e, centre_n = layout.centre(cx * 16 + 2, cy * 16 + 2)
                self.assertTrue(i0 <= (centre_e - min_e) / 16.0 < i0 + w)
                self.assertTrue(j0 <= (min_n + (height - 1) * 16.0 - centre_n) / 16.0 < j0 + h)
        self.assertEqual(filled, width * height, "the windows tile the raster without overlap")
        top_n = min_n + (height - 1) * 16.0

        def at(lat: float, lon: float) -> str:
            e, n = import_map.to_utm(lat, lon, 34)
            return import_map.LAND_COVER[raster[int(round((top_n - n) / 16.0))][int(round((e - min_e) / 16.0))]]

        self.assertEqual(at(54.4880, 22.5000), "F", "the forest")
        self.assertEqual(at(54.475, 22.5625), "W", "the lake")
        self.assertEqual(at(54.5085, 22.4300), "W", "the sea filled from the coast")
        self.assertEqual(at(54.501, 22.4925), "A", "farmland of the lu1 tiles")

    def test_layer_classification(self) -> None:
        out = self._import("c")
        terrain, roads, rivers = bytearray(), bytearray(), bytearray()
        for cy in range(2):
            rows = 16 if cy == 0 else 12
            planes = [self._planes(out / ("chunk_%d_%d.tres" % (cx, cy))) for cx in range(3)]
            widths = [16, 16, 4]
            for r in range(rows):
                for k, w in enumerate(widths):
                    n = w * rows
                    terrain += planes[k][r * w:(r + 1) * w]
                    roads += planes[k][n + r * w:n + (r + 1) * w]
                    rivers += planes[k][2 * n + r * w:2 * n + (r + 1) * w]
        codes = import_map.LAYER_TERRAIN_CODES
        self.assertEqual(terrain[0], codes["water"], "the sea in the north-west corner")
        for kind in ("plains", "forest", "water", "urban"):
            self.assertIn(codes[kind], terrain, kind)
        layout = import_map.HexLayout.centred(36, 28, 250.0, *import_map.to_utm(54.5, 22.5, 34))

        def at(lat: float, lon: float) -> int:
            col, row = layout.tile_at(*import_map.to_utm(lat, lon, 34))
            return terrain[row * 36 + col]

        self.assertEqual(at(54.501, 22.4925), codes["fields"], "farmland of the lu1 land-use tiles")
        self.assertNotEqual(at(54.512, 22.505), codes["fields"], "a meadow is not fields, as in the tactical profile")
        self.assertEqual(at(54.481, 22.4475), codes["forest"], "farmland under the forest polygon")
        self.assertGreater(terrain.count(codes["fields"]), 10)
        self.assertTrue(any(roads), "the primary road")
        self.assertTrue(any(rivers), "the river")
        for i, t in enumerate(terrain):
            if t == codes["water"]:
                self.assertEqual((roads[i], rivers[i]), (0, 0), "no links on water")

    def test_landuse_tiles_are_required_offline_and_read_only_fields_and_grass(self) -> None:
        cache = self.dir / "cache"
        shutil.copytree(OP_CACHE, cache)
        import_map.landuse_tile_path(cache, 54.5, 22.5, 0.5).unlink()
        with self.assertRaises(SystemExit) as raised:
            import_map.run(self.ARGS[:-2] + ["--cache=%s" % cache, "--dem=%s" % OP_DEM_FIXTURE, "--out=%s" % (self.dir / "x")])
        self.assertIn("lu1_54.5000_22.5000_0.5000.json", str(raised.exception))
        query = import_map.landuse_query(54.0, 22.0, 54.5, 22.5)
        for value in ("farmland", "meadow", "orchard", "grassland"):
            self.assertIn(value, query)
        for value in ("forest", "residential", "wetland", "highway", "military"):
            self.assertNotIn(value, query)
        self.assertEqual(import_map.cover_class({"landuse": "farmland"}, import_map._LANDUSE_TAG_CLASSES), "A")
        self.assertEqual(import_map.cover_class({"landuse": "forest"}, import_map._LANDUSE_TAG_CLASSES), None)

    def test_fast_scanline_fill_matches_the_reference(self) -> None:
        rings = [[(0.3, 0.2), (17.7, 3.1), (12.2, 14.9), (3.3, 11.0), (0.3, 0.2)],
                 [(5.0, 5.0), (9.0, 5.5), (8.0, 9.0), (5.0, 5.0)],
                 [(10.0, -3.0), (25.0, 4.0), (19.0, 21.0), (10.0, -3.0)]]  # fmt: skip
        slow = [bytearray(20) for _ in range(18)]
        fast = [bytearray(20) for _ in range(18)]
        for value, ring_set in ((3, rings[:2]), (5, rings[2:]), (2, rings[:1])):
            import_map._scanline_fill(slow, value, ring_set, 0.0, 0.0, 1.0)
            import_map._scanline_fill_fast(fast, value, ring_set, 0.0, 0.0, 1.0)
        self.assertEqual(slow, fast)
        self.assertGreater(sum(map(sum, fast)), 0)


class LandCoverRasterTest(unittest.TestCase):
    """The land-cover raster (TASK-108g, ADR 0028): sub-classes, cell counts per hex, the raster in the outputs."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_sub_classes_count_as_their_parent(self) -> None:
        cls = import_map.cover_class
        self.assertEqual(cls({"landuse": "orchard"}), "O")
        self.assertEqual(cls({"natural": "scrub"}), "S")
        self.assertEqual(cls({"natural": "heath"}), "S")
        self.assertEqual(cls({"landuse": "quarry"}), "B")
        counts = [0] * len(import_map.LAND_COVER)
        for char, n in (("A", 2), ("O", 3), ("G", 1), ("S", 4), ("B", 5), ("F", 6)):
            counts[import_map.LAND_COVER.index(char)] = n
        folded = import_map.fold_counts(counts)
        self.assertEqual(folded[import_map.COVER_CLASSES.index("A")], 5)
        self.assertEqual(folded[import_map.COVER_CLASSES.index("G")], 10)
        self.assertEqual(folded[import_map.COVER_CLASSES.index("F")], 6)
        self.assertEqual(import_map.LAND_COVER[:7], import_map.COVER_CLASSES, "codes 0-6 are the cover classes")

    def test_a_parent_wins_over_the_sub_classes_as_before(self) -> None:
        square = [[(0.0, 0.0), (10.0, 0.0), (10.0, 10.0), (0.0, 10.0), (0.0, 0.0)]]
        for first, second, kept in (("O", "A", "O"), ("A", "O", "O"), ("O", "U", "U"), ("S", "A", "A"),
                                    ("B", "G", "B"), ("F", "O", "F")):  # fmt: skip
            for fill in (import_map._scanline_fill, import_map._scanline_fill_fast):
                grid = [bytearray(12) for _ in range(12)]
                fill(grid, import_map.LAND_COVER.index(first), square, 0.0, 0.0, 1.0)
                fill(grid, import_map.LAND_COVER.index(second), square, 0.0, 0.0, 1.0)
                self.assertEqual(grid[5][5], import_map.LAND_COVER.index(kept), (first, second, fill.__name__))

    def test_cell_counts_are_the_cells_whose_centre_lies_in_the_hex(self) -> None:
        layout = import_map.HexLayout(4, 4, 250.0, 1000.0, 2000.0)
        min_e, min_n, max_e, max_n = layout.bounds()
        step = 16.0
        cols = int((max_e - min_e) // step) + 1
        rows = int((max_n - min_n) // step) + 1
        cover = [bytearray((i * 7 + j * 3) % 10 for i in range(cols)) for j in range(rows)]
        for col, row in ((1, 1), (2, 2), (1, 2)):
            expected = [0] * len(import_map.LAND_COVER)
            for j in range(rows):
                for i in range(cols):
                    if layout.tile_at(min_e + i * step, min_n + j * step) == (col, row):
                        expected[cover[j][i]] += 1
            got = import_map.cell_counts(cover, *layout.centre(col, row), 250.0, min_e, min_n, step)
            self.assertEqual(got, expected, (col, row))
            self.assertTrue(200 <= sum(got) <= 225, sum(got))  # 54 127 m2 / 256 m2 = 212 cells

    def test_the_tactical_sample_stores_the_raster_and_keeps_its_hex_types(self) -> None:
        out = self.dir / "s.tres"
        import_map.run(SAMPLE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE, "--out=%s" % out])
        text = out.read_text(encoding="utf-8")
        fields = dict(line.split(" = ", 1) for line in text.splitlines() if " = " in line)
        width, height = int(fields["land_cover_width"]), int(fields["land_cover_height"])
        self.assertEqual(float(fields["land_cover_cell_m"]), 16.0)
        cells = zlib.decompress(base64.b64decode(fields["land_cover"].split('"')[1]))
        self.assertEqual(len(cells), width * height)
        layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
        min_e, min_n, max_e, max_n = layout.bounds()
        self.assertAlmostEqual(float(fields["land_cover_origin_easting"]), min_e, places=2)
        self.assertAlmostEqual(float(fields["land_cover_origin_northing"]), min_n + (height - 1) * 16.0, places=2)

        def at(lat: float, lon: float) -> str:
            e, n = import_map.to_utm(lat, lon, 34)
            i = int(round((e - min_e) / 16.0))
            j = int(round((min_n + (height - 1) * 16.0 - n) / 16.0))
            return import_map.LAND_COVER[cells[j * width + i]]

        self.assertEqual(at(54.2050, 22.8900), "F", "the forest")
        self.assertNotEqual(at(54.2027, 22.8945), "F", "its clearing")
        old = self.dir / "old.tres"
        import_map.run(SAMPLE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                      "--cover-cell=0", "--out=%s" % old])  # fmt: skip
        old_text = old.read_text(encoding="utf-8")
        self.assertNotIn("land_cover", old_text)
        self.assertEqual(_arrays(text)["terrain_rows"], _arrays(old_text)["terrain_rows"],
                         "the hex majority of the raster gives the lattice's hex types")  # fmt: skip

    def test_operational_maps_have_no_raster(self) -> None:
        self.assertNotIn("land_cover", SAMPLE_OP_MAP.read_text(encoding="utf-8"))


class ColourTest(unittest.TestCase):
    """Sentinel-2 colour layer pieces (TASK-192a, ADR 0031)."""

    def test_reflectance_to_srgb(self) -> None:
        # 2.6 x reflectance, sRGB transfer: 0.08 -> 0.208 -> 126; no data stays 0; bright roofs keep a shoulder
        lut = import_map.colour.srgb_lut(0.0001, -0.1)
        self.assertEqual(lut[1800], 126)
        self.assertEqual(lut[0], 0)
        self.assertEqual(lut[1000], 0, "zero reflectance is black")
        self.assertLess(lut[5000], 255, "0.4 reflectance is not clipped")
        self.assertEqual(sorted(lut[1:20000]), list(lut[1:20000]), "monotonic")

    def test_cog_reader_levels_and_rows(self) -> None:
        band = import_map.colour.CogBand(S2_FIXTURES / "S2_FIXTURE_L" / "B04_L0.tif")
        self.assertEqual(band.level_count(), 3)
        self.assertEqual(band.epsg, 32634)
        self.assertEqual([band.resolution(k) for k in range(3)], [10.0, 20.0, 40.0])
        self.assertEqual(band.level_for(40.0), 2)
        self.assertEqual(band.level_for(10.0), 0)
        self.assertEqual(band.value(0, 80, 3), 1100 + 805 // 8)
        self.assertEqual(list(band.row(0, 3, 78, 82)), [1100 + (i * 10 + 5) // 8 for i in range(78, 82)])

    def test_select_scenes_keeps_the_best_per_tile_and_orbit_in_priority_order(self) -> None:
        def item(scene_id: str, tile: str, cloud: float, nodata: float, epsg: int = 32634, orbit: int = 79) -> dict:
            assets = {k: {"href": "u/%s/%s" % (scene_id, k), "raster:bands": [{"scale": 0.0001, "offset": -0.1}]}
                      for k in ("red", "green", "blue", "scl")}  # fmt: skip
            return {"id": scene_id, "assets": assets, "properties": {"grid:code": tile, "eo:cloud_cover": cloud,
                    "s2:nodata_pixel_percentage": nodata, "proj:epsg": epsg, "datetime": "2024-07-01",
                    "s2:product_uri": "S2A_MSIL2A_20240710T095031_N0510_R%03d_%s_X.SAFE" % (orbit, tile)}}  # fmt: skip

        items = [item("a%d" % k, "T1", float(k), 0.0) for k in range(5)] + [item("b", "T2", 0.5, 60.0),
                 item("c", "T3", 0.0, 0.0, 32635), item("d", "T2", 0.5, 10.0), item("e", "T1", 9.0, 50.0, orbit=36)]  # fmt: skip
        chosen = [s["id"] for s in import_map.colour.select_scenes(items, 34)]
        self.assertEqual(chosen, ["a0", "d", "b", "a1", "a2", "e", "c"],
                         "three per tile and orbit; the map's zone first, then cloud, then no data")  # fmt: skip
        first = import_map.colour.select_scenes(items, 34)[0]
        self.assertEqual(first["bands"]["B04"], "u/a0/red")
        self.assertEqual(first["bands"]["SCL"], "u/a0/scl")
        self.assertEqual(first["orbit"], 79)

    def test_offline_without_a_manifest_fails(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(SystemExit):
                import_map.colour.scene_manifest(Path(tmp), 54.0, 22.0, 54.1, 22.1, 34, True)

    def test_jpeg_is_deterministic_and_well_formed(self) -> None:
        rgb = bytes((i * 7 + j) % 256 for j in range(37) for i in range(3 * 21))
        a = import_map.colour.jpeg_rgb(21, 37, rgb, 85)
        self.assertEqual(a, import_map.colour.jpeg_rgb(21, 37, rgb, 85))
        self.assertTrue(a.startswith(b"\xff\xd8\xff\xe0") and a.endswith(b"\xff\xd9"))
        sof = a.index(b"\xff\xc0")
        self.assertEqual(struct.unpack(">HH", a[sof + 5 : sof + 9]), (37, 21))

    def test_windows_overlap_by_one_pixel_and_cover_everything(self) -> None:
        self.assertEqual(import_map.colour.windows([0, 10, 25], 40), [(0, 11), (10, 16), (25, 15)])


class ColourMapTest(unittest.TestCase):
    """The colour layer of a tactical map from the synthetic scenes."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str, *extra: str) -> Path:
        out = self.dir / name
        import_map.run(SAMPLE_COLOUR_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                             "--s2-manifest=%s" % S2_SAMPLE_MANIFEST, "--out=%s" % out] + list(extra))  # fmt: skip
        return out

    def test_byte_identical_and_matches_the_committed_sample(self) -> None:
        a, b = self._import("a.tres"), self._import("b.tres")
        self.assertEqual(a.read_bytes(), b.read_bytes())
        self.assertEqual(a.read_text(encoding="utf-8"), SAMPLE_COLOUR_MAP.read_text(encoding="utf-8"),
                         "re-run tools/test_import_map.py --make-fixtures")  # fmt: skip

    def test_committed_scene_fixtures_are_current(self) -> None:
        saved = {p: p.read_bytes() for p in sorted(S2_FIXTURES.rglob("*")) if p.is_file()}
        make_s2_fixtures()
        now = {p: p.read_bytes() for p in sorted(S2_FIXTURES.rglob("*")) if p.is_file()}
        self.assertEqual(saved, now)

    def test_size_and_geometry(self) -> None:
        fields = dict(line.split(" = ", 1) for line in self._import("g.tres").read_text(encoding="utf-8").splitlines()
                      if " = " in line)  # fmt: skip
        min_e, min_n, max_e, max_n = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34)).bounds()
        self.assertEqual(float(fields["colour_cell_m"]), 10.0)
        self.assertEqual(int(fields["colour_width"]), math.ceil((max_e - min_e) / 10.0))
        self.assertEqual(int(fields["colour_height"]), math.ceil((max_n - min_n) / 10.0))
        self.assertAlmostEqual(float(fields["colour_origin_easting"]), min_e + 5.0, places=2)
        self.assertAlmostEqual(float(fields["colour_origin_northing"]), max_n - 5.0, places=2)
        self.assertIn("Contains modified Copernicus Sentinel data 2024", fields["colour_sources"])
        self.assertIn("S2_FIXTURE_A, S2_FIXTURE_B", fields["colour_sources"])
        self.assertNotIn("S2_FIXTURE_UNUSED", fields["colour_sources"])
        jpg = base64.b64decode(fields["colour_jpg"].split('"')[1])
        self.assertTrue(jpg.startswith(b"\xff\xd8"))
        self.assertLess(len(jpg), 40000)

    def test_composite_pixels(self) -> None:
        layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
        scenes = json.loads(S2_SAMPLE_MANIFEST.read_text(encoding="utf-8"))["scenes"]
        raster = import_map.colour_raster(layout, 34, 10.0, scenes, S2_FIXTURES, True)
        w, h = raster["width"], raster["height"]

        def px(i: int, j: int) -> tuple:
            return tuple(raster["planes"][k][j * w + i] for k in range(3))

        self.assertEqual(px(w // 2, h // 2), SRGB_MIDDLE, "the known centre pixel after L2A -> sRGB")
        self.assertEqual(px(0, 0), SRGB_FILL, "under the cloud of scene A: scene B")
        self.assertEqual(px(w // 2, h - 1), SRGB_FILL, "no data in scene A: scene B")
        self.assertEqual(px(w - 1, h - 1), SRGB_EAST)
        self.assertEqual(raster["scenes"], ["S2_FIXTURE_A", "S2_FIXTURE_B"])

    def test_a_scene_in_the_next_utm_zone_is_reprojected(self) -> None:
        layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
        min_e, min_n, max_e, max_n = layout.bounds()
        # the scene's grid in zone 35, around the map (corner of its north-west pixel 500 m off the map)
        x0, y0 = import_map.to_utm(*import_map.from_utm(min_e - 500.0, max_n + 500.0, 34), 35)
        x0, y0 = math.floor(x0 / 10.0) * 10.0, math.ceil(y0 / 10.0) * 10.0
        folder = self.dir / "s2" / "Z35"
        rows = [[1800 if (y0 - (j + 0.5) * 10.0) > y0 - 1000.0 else 1150 for i in range(250)] for j in range(250)]
        for band in ("B04", "B03", "B02"):
            write_utm_cog(folder / ("%s_L0.tif" % band), rows, x0, y0, 10.0, 16, epsg=32635)
        write_utm_cog(folder / "SCL_L0.tif", [[4] * 125 for _ in range(125)], x0, y0, 20.0, 8, average=False, epsg=32635)
        scene = dict(_s2_entry("Z35"), epsg=32635)
        raster = import_map.colour_raster(layout, 34, 10.0, [scene], self.dir / "s2", True)
        w = raster["width"]
        lut = import_map.colour.srgb_lut(0.0001, -0.1)
        self.assertEqual(raster["planes"][0][0], lut[1800], "within 1 km of the scene's north edge")
        self.assertEqual(raster["planes"][0][(raster["height"] - 1) * w + w - 1], lut[1150])
        self.assertEqual(raster["scenes"], ["Z35"])

    def test_without_colour_the_map_is_unchanged(self) -> None:
        plain = self.dir / "p.tres"
        import_map.run(SAMPLE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE, "--out=%s" % plain])
        self.assertEqual(plain.read_text(encoding="utf-8"), SAMPLE_MAP.read_text(encoding="utf-8"))
        self.assertNotIn("colour", plain.read_text(encoding="utf-8"))

    def test_operational_refuses_colour(self) -> None:
        with self.assertRaises(SystemExit):
            import_map.run(OP_ARGS + ["--colour", "--offline", "--out=%s" % (self.dir / "o.tres")])


class ColourLayerTest(unittest.TestCase):
    """The colour layer of the tactical layer: one global raster at 40 m, a JPEG window per chunk."""

    ARGS = TacticalLayerTest.ARGS + ["--display-name=Layer with colour (synthetic)", "--colour",
                                     "--s2-manifest=%s" % S2_LAYER_MANIFEST]  # fmt: skip

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self._chunk = import_map.LAYER_CHUNK
        import_map.LAYER_CHUNK = 16

    def tearDown(self) -> None:
        import_map.LAYER_CHUNK = self._chunk
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_byte_identical_and_matches_the_committed_sample(self) -> None:
        a, b = self.dir / "a", self.dir / "b"
        import_map.run(self.ARGS + ["--out=%s" % a])
        import_map.run(self.ARGS + ["--out=%s" % b])
        names = sorted(f.name for f in a.iterdir())
        self.assertEqual(names, sorted(f.name for f in SAMPLE_LAYER.iterdir()))
        for name in names:
            self.assertEqual((a / name).read_bytes(), (b / name).read_bytes(), name)
            self.assertEqual((a / name).read_bytes(), (SAMPLE_LAYER / name).read_bytes(),
                             "%s: re-run tools/test_import_map.py --make-fixtures" % name)  # fmt: skip

    def test_windows_tile_the_raster_and_share_their_edge_pixels(self) -> None:
        layout = import_map.HexLayout.centred(36, 28, 250.0, *import_map.to_utm(54.5, 22.5, 34))
        scenes = json.loads(S2_LAYER_MANIFEST.read_text(encoding="utf-8"))["scenes"]
        raster = import_map.colour_raster(layout, 34, 40.0, scenes, S2_FIXTURES, True)
        min_e, min_n, max_e, max_n = layout.bounds()
        self.assertEqual(raster["width"], math.ceil((max_e - min_e) / 40.0))
        self.assertEqual(raster["height"], math.ceil((max_n - min_n) / 40.0))
        columns, rows = import_map.colour_windows(layout, raster)
        self.assertEqual((len(columns), len(rows)), (3, 2))
        for wins, size in ((columns, raster["width"]), (rows, raster["height"])):
            self.assertEqual(wins[0][0], 0)
            self.assertEqual(wins[-1][0] + wins[-1][1], size)
            for (a, n), (b, _) in zip(wins, wins[1:]):
                self.assertEqual(a + n - 1, b, "a window's last pixel is the next one's first")
        width = raster["width"]
        for k in range(2):
            (i0, w0), (i1, w1) = columns[k], columns[k + 1]
            for j0, h in rows:
                left = import_map.colour.interleave(raster["planes"], width, i0, j0, w0, h)
                right = import_map.colour.interleave(raster["planes"], width, i1, j0, w1, h)
                for j in range(h):
                    self.assertEqual(left[3 * (j * w0 + w0 - 1) : 3 * (j * w0 + w0)], right[3 * j * w1 : 3 * j * w1 + 3])
        # the 40 m pixels come from the scene's 40 m overview (2x2 means of 2x2 means)
        e, n = min_e + 20.0, max_n - 20.0
        i, j = int((e - S2_LAYER_X0) // 40.0), int((S2_LAYER_Y0 - n) // 40.0)
        band = import_map.colour.CogBand(S2_FIXTURES / "S2_FIXTURE_L" / "B04_L0.tif")
        lut = import_map.colour.srgb_lut(0.0001, -0.1)
        self.assertEqual(raster["planes"][0][0], lut[band.value(2, i, j)])

    def test_the_index_and_every_chunk_carry_the_colour(self) -> None:
        for name in sorted(f.name for f in SAMPLE_LAYER.iterdir()):
            text = (SAMPLE_LAYER / name).read_text(encoding="utf-8")
            self.assertIn("colour_cell_m = 40.0" if name == "layer.tres" else "colour_jpg = PackedByteArray", text)


# Field parcels (TASK-215a, ADR 0032): OSM farmland / meadow / orchard areas split by tracks, hedges and fences.
SAMPLE_PARCEL_MAP = REPO / "tests" / "fixtures" / "maps" / "sample_parcel_map.tres"
PARCEL_OSM_FIXTURE = FIXTURES / "sample_parcel_osm.json"
SAMPLE_PARCEL_ARGS = ["--center=54.2,22.9", "--size=6x5", "--hex=250", "--name=sample_parcel_map",
                      "--display-name=Sample with parcels (synthetic)", "--parcels"]  # fmt: skip


def fixture_parcel_osm() -> dict:
    """Synthetic answer of `parcel_query` for the sample map: splitters of the farmland way 7 of `fixture_osm`
    (54.1945-54.2000 N, 22.9070-22.9140 E; its secondary road way 9 crosses it too): a hedge across it west to east,
    a track across it north to south, a fence only along its east edge and a tree row ending inside it."""
    elements = []
    next_node = [5000]

    def line(points: list) -> list:
        ids = []
        for lat, lon in points:
            next_node[0] += 1
            elements.append({"type": "node", "id": next_node[0], "lat": lat, "lon": lon})
            ids.append(next_node[0])
        return ids

    elements.append({"type": "way", "id": 101, "nodes": line([(54.1972, 22.9060), (54.1974, 22.9150)]),
                     "tags": {"barrier": "hedge"}})  # fmt: skip
    elements.append({"type": "way", "id": 102, "nodes": line([(54.2010, 22.9088), (54.1935, 22.9083)]),
                     "tags": {"highway": "track"}})  # fmt: skip
    elements.append({"type": "way", "id": 103, "nodes": line([(54.1945, 22.9140), (54.2000, 22.9140)]),
                     "tags": {"barrier": "fence"}})  # fmt: skip
    elements.append({"type": "way", "id": 104, "nodes": line([(54.1950, 22.9075), (54.1960, 22.9085)]),
                     "tags": {"natural": "tree_row"}})  # fmt: skip
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)", "elements": elements}


def _ring_area(ring: list) -> float:
    return 0.5 * sum(ring[k - 1][0] * ring[k][1] - ring[k][0] * ring[k - 1][1] for k in range(len(ring)))


def _parcel_area(parcel: dict) -> float:
    return abs(_ring_area(parcel["rings"][0])) - sum(abs(_ring_area(r)) for r in parcel["rings"][1:])


def _box(x0: float, y0: float, x1: float, y1: float) -> list:
    return [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]


class ParcelSplitTest(unittest.TestCase):
    """`import_map.parcels.build_parcels`: local metres in (x east, y north), parcels out in whole metres (x, z south)."""

    def _build(self, rings: list, splitters: list, landuse: str = "farmland") -> list:
        return import_map.parcels.build_parcels([(landuse, rings)], splitters)

    def test_a_40_ha_field_crossed_by_a_track_becomes_two_parcels(self) -> None:
        field = _box(0.0, 0.0, 800.0, 500.0)  # 40 ha
        track = ("track", [(310.0, -50.0), (290.0, 550.0)])
        parcels = self._build([field], [track])
        self.assertEqual(len(parcels), 2)
        total = sum(_parcel_area(p) for p in parcels)
        self.assertAlmostEqual(total / 400000.0, 1.0, delta=0.01)
        for parcel in parcels:
            self.assertEqual(parcel["landuse"], "farmland")
            self.assertEqual(len(parcel["rings"]), 1)
            self.assertEqual(parcel["kinds"][0].count("track"), 1, "the cut edge lies on the track")
            self.assertEqual(len(parcel["kinds"][0]), len(parcel["rings"][0]), "one kind per edge")

    def test_vertices_are_whole_metres_x_east_z_south(self) -> None:
        parcels = self._build([_box(10.4, 20.0, 110.0, 120.6)], [])
        self.assertEqual(len(parcels), 1)
        ring = parcels[0]["rings"][0]
        self.assertTrue(all(isinstance(v, int) for p in ring for v in p))
        self.assertEqual(sorted(ring), [(10, -121), (10, -20), (110, -121), (110, -20)])

    def test_a_hole_stays_out_of_the_parcel(self) -> None:
        field = _box(0.0, 0.0, 600.0, 600.0)
        wood = _box(200.0, 200.0, 300.0, 300.0)
        parcels = self._build([field, wood], [])
        self.assertEqual(len(parcels), 1)
        self.assertEqual(len(parcels[0]["rings"]), 2)
        self.assertAlmostEqual(_parcel_area(parcels[0]), 360000.0 - 10000.0, delta=1.0)
        outer, hole = parcels[0]["rings"]
        self.assertLess(_ring_area(outer) * _ring_area(hole), 0.0, "the hole runs the other way round")

    def test_a_track_beside_the_hole_splits_and_the_hole_goes_to_its_side(self) -> None:
        field = _box(0.0, 0.0, 600.0, 600.0)
        wood = _box(400.0, 200.0, 500.0, 300.0)
        parcels = self._build([field, wood], [("track", [(300.0, -20.0), (300.0, 620.0)])])
        self.assertEqual(sorted(len(p["rings"]) for p in parcels), [1, 2])
        self.assertAlmostEqual(sum(_parcel_area(p) for p in parcels), 360000.0 - 10000.0, delta=1.0)

    def test_a_track_through_the_hole_splits_the_field_around_it(self) -> None:
        field = _box(0.0, 0.0, 600.0, 600.0)
        wood = _box(250.0, 250.0, 350.0, 350.0)
        parcels = self._build([field, wood], [("track", [(300.0, -20.0), (300.0, 620.0)])])
        self.assertEqual(len(parcels), 2)
        self.assertTrue(all(len(p["rings"]) == 1 for p in parcels))
        self.assertAlmostEqual(sum(_parcel_area(p) for p in parcels), 360000.0 - 10000.0, delta=1.0)

    def test_a_hedge_along_an_edge_does_not_split_and_marks_the_edge(self) -> None:
        field = _box(0.0, 0.0, 400.0, 300.0)
        for hedge in ([(-20.0, 300.0), (420.0, 300.0)], [(-20.0, 302.0), (420.0, 302.0)],
                      [(-20.0, 298.5), (180.0, 301.5), (420.0, 298.5)]):  # fmt: skip
            parcels = self._build([field], [("hedge", hedge)])
            self.assertEqual(len(parcels), 1, hedge)
            ring, kinds = parcels[0]["rings"][0], parcels[0]["kinds"][0]
            north = [k for k in range(len(ring)) if ring[k][1] == -300 and ring[(k + 1) % len(ring)][1] == -300]
            self.assertEqual(len(north), 1, hedge)
            self.assertEqual(kinds[north[0]], "hedge", hedge)
            self.assertEqual(sorted(kinds).count("plain"), len(kinds) - 1, hedge)

    def test_a_hedge_across_the_field_splits_it(self) -> None:
        field = _box(0.0, 0.0, 400.0, 300.0)
        parcels = self._build([field], [("hedge", [(-10.0, 150.0), (410.0, 160.0)])])
        self.assertEqual(len(parcels), 2)
        for parcel in parcels:
            self.assertEqual(parcel["kinds"][0].count("hedge"), 1)
            self.assertEqual(parcel["kinds"][0].count("plain"), 3)

    def test_a_line_ending_inside_does_not_split(self) -> None:
        field = _box(0.0, 0.0, 400.0, 300.0)
        parcels = self._build([field], [("track", [(200.0, -10.0), (200.0, 200.0)]),
                                        ("hedge", [(50.0, 50.0), (150.0, 100.0)])])  # fmt: skip
        self.assertEqual(len(parcels), 1)
        self.assertEqual(len(parcels[0]["rings"][0]), 4, "no vertex added where the track enters")

    def test_two_crossing_tracks_make_four_parcels_and_a_fence_cuts_plain(self) -> None:
        field = _box(0.0, 0.0, 400.0, 300.0)
        parcels = self._build([field], [("track", [(200.0, -10.0), (200.0, 310.0)]),
                                        ("track", [(-10.0, 150.0), (410.0, 150.0)])])  # fmt: skip
        self.assertEqual(len(parcels), 4)
        self.assertAlmostEqual(sum(_parcel_area(p) for p in parcels), 120000.0, delta=1.0)
        fenced = self._build([field], [("plain", [(200.0, -10.0), (200.0, 310.0)])])
        self.assertEqual(len(fenced), 2)
        self.assertTrue(all(set(p["kinds"][0]) == {"plain"} for p in fenced))

    def test_a_track_through_a_shared_vertex_and_along_an_edge(self) -> None:
        # the track comes in along the south edge, turns at the corner (200, 0) and leaves through the top
        field = [(0.0, 0.0), (200.0, 0.0), (400.0, 0.0), (400.0, 300.0), (0.0, 300.0)]
        parcels = self._build([field], [("track", [(-10.0, 0.0), (200.0, 0.0), (200.0, 310.0)])])
        self.assertEqual(len(parcels), 2)
        self.assertEqual(sorted(p["kinds"][0].count("track") for p in parcels), [1, 2],
                         "the cut, and the south edge of the west parcel only")  # fmt: skip

    def test_slivers_between_parallel_lines_are_dropped(self) -> None:
        field = _box(0.0, 0.0, 400.0, 300.0)
        parcels = self._build([field], [("track", [(200.0, -10.0), (200.0, 310.0)]),
                                        ("hedge", [(203.0, -10.0), (203.0, 310.0)])])  # fmt: skip
        self.assertEqual(len(parcels), 2)

    def test_order_and_values_do_not_depend_on_the_input_order(self) -> None:
        a = _box(0.0, 0.0, 400.0, 300.0)
        b = _box(500.0, 0.0, 900.0, 300.0)
        lines = [("track", [(200.0, -10.0), (200.0, 310.0)]), ("hedge", [(700.0, -10.0), (700.0, 310.0)])]
        one = import_map.parcels.build_parcels([("farmland", [a]), ("meadow", [b])], lines)
        two = import_map.parcels.build_parcels([("meadow", [b]), ("farmland", [a])], list(reversed(lines)))
        self.assertEqual(one, two)
        self.assertEqual([p["landuse"] for p in one].count("meadow"), 2)

    def test_splitter_kinds_from_tags(self) -> None:
        kind = import_map.parcels.splitter_kind
        self.assertEqual(kind({"highway": "track"}), "track")
        self.assertEqual(kind({"highway": "service"}), "track")
        self.assertEqual(kind({"highway": "unclassified"}), "track")
        self.assertEqual(kind({"barrier": "hedge"}), "hedge")
        self.assertEqual(kind({"natural": "tree_row"}), "hedge")
        self.assertEqual(kind({"barrier": "fence"}), "plain")
        self.assertEqual(kind({"barrier": "wall"}), "plain")
        self.assertIsNone(kind({"highway": "footway"}))
        self.assertIsNone(kind({"waterway": "stream"}))
        self.assertIsNone(kind({"highway": "track", "area": "yes"}))

    def test_query_asks_for_the_splitters(self) -> None:
        query = import_map.parcels.parcel_query(54.0, 22.0, 54.1, 22.1)
        for text in ("hedge", "tree_row", "fence", "wall", "track", "service", "unclassified", "residential"):
            self.assertIn(text, query)


class ParcelMapTest(unittest.TestCase):
    """The parcel fields of a tactical map from the synthetic fixtures (`--parcels`)."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str, *extra: str) -> Path:
        out = self.dir / name
        import_map.run(SAMPLE_PARCEL_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                             "--parcel-osm=%s" % PARCEL_OSM_FIXTURE, "--out=%s" % out] + list(extra))  # fmt: skip
        return out

    def test_byte_identical_and_matches_the_committed_sample(self) -> None:
        a, b = self._import("a.tres"), self._import("b.tres")
        self.assertEqual(a.read_bytes(), b.read_bytes())
        self.assertEqual(a.read_text(encoding="utf-8"), SAMPLE_PARCEL_MAP.read_text(encoding="utf-8"),
                         "re-run tools/test_import_map.py --make-fixtures")  # fmt: skip

    def test_committed_parcel_fixture_is_current(self) -> None:
        self.assertEqual(json.loads(PARCEL_OSM_FIXTURE.read_text(encoding="utf-8")),
                         json.loads(json.dumps(fixture_parcel_osm())))  # fmt: skip

    def test_only_parcel_lines_are_added(self) -> None:
        with_parcels = self._import("p.tres").read_text(encoding="utf-8").splitlines()
        plain = SAMPLE_MAP.read_text(encoding="utf-8").splitlines()
        added = [line for line in with_parcels if line not in plain]
        self.assertTrue(added)
        self.assertTrue(all(line.startswith("parcel_") or line.startswith("id = ") or line.startswith("display_name = ")
                            for line in added), added)  # fmt: skip
        self.assertEqual([line for line in plain if line not in with_parcels and not line.startswith(("id = ",
                          "display_name = "))], [])  # fmt: skip

    def test_the_farmland_is_cut_into_eight_with_edge_kinds(self) -> None:
        fields = dict(line.split(" = ", 1) for line in self._import("g.tres").read_text(encoding="utf-8").splitlines()
                      if line.startswith("parcel_"))  # fmt: skip
        landuse = base64.b64decode(fields["parcel_landuse_codes"][len('PackedByteArray("') : -2])
        # three strips between the secondary road (way 9) and the hedge, cut by the track; the track of
        # `fixture_osm` (way 12) cuts the two north-east pieces once more and ends south of the hedge (no cut there)
        self.assertEqual(list(landuse), [0] * 8, "eight farmland parcels")
        rings = [int(v) for v in fields["parcel_rings"][len("PackedInt32Array(") : -1].split(", ")]
        self.assertEqual(rings, [1] * 8)
        kinds = base64.b64decode(fields["parcel_edge_codes"][len('PackedByteArray("') : -2])
        self.assertIn(import_map.parcels.EDGE_KINDS.index("hedge"), kinds)
        self.assertIn(import_map.parcels.EDGE_KINDS.index("track"), kinds)
        self.assertIn(import_map.parcels.EDGE_KINDS.index("plain"), kinds)

    def test_offline_without_the_parcel_cache_fails(self) -> None:
        with self.assertRaises(SystemExit):
            import_map.parcels.parcel_osm_path(self.dir, 54.0, 22.0, 54.1, 22.1, True)


# Tree features (TASK-199a): OSM single trees, tree rows, orchards and farmyards.
SAMPLE_TREE_MAP = REPO / "tests" / "fixtures" / "maps" / "sample_tree_map.tres"
TREE_OSM_FIXTURE = FIXTURES / "sample_tree_osm.json"
SAMPLE_TREE_ARGS = ["--center=54.2,22.9", "--size=6x5", "--hex=250", "--name=sample_tree_map",
                    "--display-name=Sample with trees (synthetic)", "--trees"]  # fmt: skip
TREE_FIXTURE_TREES = [(54.2000 + k * 0.0002, 22.8990 + k * 0.0003) for k in range(5)]
TREE_FIXTURE_ROW = [(54.19800, 22.89500), (54.19802, 22.89538), (54.19804, 22.89577), (54.19802, 22.89615),
                    (54.19800, 22.89653)]  # fmt: skip (~100 m west to east, bowed 4.5 m north)
TREE_FIXTURE_ORCHARD = [(54.2015, 22.9040), (54.2015, 22.9050), (54.2020, 22.9050), (54.2020, 22.9040)]
TREE_FIXTURE_FARMYARD = [(54.1975, 22.9030), (54.1975, 22.9050), (54.1985, 22.9050), (54.1985, 22.9030)]
TREE_FIXTURE_YARD_HOLE = [(54.1979, 22.9038), (54.1979, 22.9042), (54.1981, 22.9042), (54.1981, 22.9038)]


def fixture_tree_osm() -> dict:
    """Synthetic answer of `tree_query` for the sample map: five single trees (one mapped twice, 0.5 m apart), a tree
    north of the map, a ~100 m tree row, an orchard (closed way) and a farmyard with a hole (a multipolygon whose
    outer way is tagged farmyard as well, so it must be stored once)."""
    elements = []
    next_node = [7000]

    def node(lat: float, lon: float, tags: Optional[dict] = None) -> int:
        next_node[0] += 1
        element = {"type": "node", "id": next_node[0], "lat": lat, "lon": lon}
        if tags:
            element["tags"] = tags
        elements.append(element)
        return next_node[0]

    def ring(points: list) -> list:
        ids = [node(lat, lon) for lat, lon in points]
        return ids + ids[:1]

    tree = {"natural": "tree"}
    for lat, lon in TREE_FIXTURE_TREES:
        node(lat, lon, tree)
    node(TREE_FIXTURE_TREES[0][0] + 0.5 / 111320.0, TREE_FIXTURE_TREES[0][1], tree)  # the first tree again
    node(54.2100, 22.9000, tree)  # ~1.1 km north of the centre: off the map
    elements.append({"type": "way", "id": 201, "nodes": [node(lat, lon) for lat, lon in TREE_FIXTURE_ROW],
                     "tags": {"natural": "tree_row"}})  # fmt: skip
    elements.append({"type": "way", "id": 202, "nodes": ring(TREE_FIXTURE_ORCHARD), "tags": {"landuse": "orchard"}})
    elements.append({"type": "way", "id": 203, "nodes": ring(TREE_FIXTURE_FARMYARD), "tags": {"landuse": "farmyard"}})
    elements.append({"type": "way", "id": 204, "nodes": ring(TREE_FIXTURE_YARD_HOLE)})
    elements.append({"type": "relation", "id": 301, "tags": {"type": "multipolygon", "landuse": "farmyard"},
                     "members": [{"type": "way", "ref": 203, "role": "outer"},
                                 {"type": "way", "ref": 204, "role": "inner"}]})  # fmt: skip
    return {"version": 0.6, "generator": "synthetic fixture (tools/test_import_map.py)", "elements": elements}


def _local_rings(points: list) -> list:
    """The fixture's lat / lon points in the sample map's local metres (x east, y north of tile (0, 0)'s centre)."""
    layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
    out = []
    for lat, lon in points:
        e, n = import_map.to_utm(lat, lon, 34)
        out.append((e - layout.origin_e, n - layout.origin_n))
    return out


class TreeFeaturesTest(unittest.TestCase):
    """`import_map.trees.build_tree_features`: local metres in (x east, y north), whole metres out (x, z south)."""

    RECT = (0.0, 0.0, 1000.0, 1000.0)

    def _build(self, points: list = (), rows: list = (), areas: list = ()) -> dict:
        return import_map.trees.build_tree_features(list(points), list(rows), list(areas), self.RECT)

    def test_points_inside_are_kept_in_whole_metres_and_outside_dropped(self) -> None:
        points = [(100.4, 200.6), (300.0, 300.0), (500.5, 10.2), (700.0, 900.0), (999.0, 1.0), (1200.0, 500.0)]
        found = self._build(points)["points"]
        self.assertEqual(len(found), 5)
        self.assertIn((100, -201), found)
        self.assertTrue(all(isinstance(v, int) for p in found for v in p))
        self.assertNotIn((1200, -500), found)

    def test_points_closer_than_a_metre_are_merged(self) -> None:
        self.assertEqual(len(self._build([(100.0, 100.0), (100.5, 100.0)])["points"]), 1)
        self.assertEqual(len(self._build([(100.0, 100.0), (100.3, 100.4)])["points"]), 1)
        self.assertEqual(len(self._build([(100.0, 100.0), (101.5, 100.0)])["points"]), 2)

    def test_a_tree_row_keeps_its_shape_and_length(self) -> None:
        row = [(100.0, 100.0), (125.0, 102.5), (150.0, 104.0), (175.0, 102.5), (200.0, 100.0)]
        rows = self._build(rows=[row])["rows"]
        self.assertEqual(len(rows), 1)
        stored = [(x, -z) for x, z in rows[0]]
        for p in row:
            nearest = min(import_map.parcels._segment_distance(p, stored[k], stored[k + 1]) for k in range(len(stored) - 1))
            self.assertLessEqual(nearest, 1.5, "vertex %s within the 1 m simplification (+ rounding)" % (p,))
        length = import_map.trees.polyline_length(row)
        self.assertAlmostEqual(import_map.trees.polyline_length(stored) / length, 1.0, delta=0.01)

    def test_a_straight_row_drops_its_middle_vertices(self) -> None:
        rows = self._build(rows=[[(100.0, 100.0), (150.0, 100.3), (200.0, 100.0)]])["rows"]
        self.assertEqual(rows, [[(100, -100), (200, -100)]])

    def test_a_row_reaching_the_map_is_kept_whole_and_one_outside_dropped(self) -> None:
        rows = self._build(rows=[[(900.0, 500.0), (1100.0, 500.0)], [(1200.0, 500.0), (1300.0, 500.0)]])["rows"]
        self.assertEqual(rows, [[(900, -500), (1100, -500)]])

    def test_polygons_keep_outer_ring_and_hole_and_their_area(self) -> None:
        orchard = [_box(100.0, 100.0, 180.0, 160.0)]
        yard = [_box(300.0, 300.0, 420.0, 410.0), _box(340.0, 340.0, 370.0, 365.0)]
        found = self._build(areas=[("orchard", orchard), ("farmyard", yard)])
        self.assertEqual(len(found["orchard"]), 1)
        self.assertEqual(len(found["farmyard"]), 1)
        self.assertEqual(len(found["orchard"][0]), 1)
        self.assertEqual(len(found["farmyard"][0]), 2, "outer ring and hole")
        self.assertAlmostEqual(import_map.trees.polygon_area(found["orchard"][0]) / 4800.0, 1.0, delta=0.01)
        self.assertAlmostEqual(import_map.trees.polygon_area(found["farmyard"][0]) / (13200.0 - 750.0), 1.0, delta=0.01)
        outer, hole = found["farmyard"][0]
        self.assertLess(_ring_area(outer), 0.0, "counter-clockwise seen from above with north up (x, z south)")
        self.assertGreater(_ring_area(hole), 0.0, "the hole runs the other way round")

    def test_a_polygon_tagged_twice_is_stored_once_with_its_hole(self) -> None:
        outer = _box(300.0, 300.0, 420.0, 410.0)
        hole = _box(340.0, 340.0, 370.0, 365.0)
        for areas in ([("farmyard", [outer]), ("farmyard", [outer, hole])],
                      [("farmyard", [outer, hole]), ("farmyard", [list(reversed(outer))])]):  # fmt: skip
            found = self._build(areas=areas)["farmyard"]
            self.assertEqual(len(found), 1)
            self.assertEqual(len(found[0]), 2)

    def test_two_outer_rings_are_two_polygons(self) -> None:
        found = self._build(areas=[("orchard", [_box(0.0, 0.0, 50.0, 50.0), _box(100.0, 0.0, 150.0, 50.0)])])
        self.assertEqual(len(found["orchard"]), 2)

    def test_a_polygon_off_the_map_is_dropped(self) -> None:
        self.assertEqual(self._build(areas=[("orchard", [_box(1100.0, 0.0, 1150.0, 50.0)])])["orchard"], [])

    def test_order_does_not_depend_on_the_input_order(self) -> None:
        points = [(10.0, 20.0), (500.0, 30.0), (40.0, 600.0)]
        rows = [[(0.0, 0.0), (100.0, 0.0)], [(200.0, 0.0), (200.0, 100.0)]]
        areas = [("orchard", [_box(0.0, 0.0, 50.0, 50.0)]), ("orchard", [_box(100.0, 0.0, 150.0, 50.0)])]
        one = self._build(points, rows, areas)
        two = self._build(list(reversed(points)), [list(reversed(r)) for r in reversed(rows)], list(reversed(areas)))
        self.assertEqual(one, two)

    def test_query_asks_for_the_four_kinds(self) -> None:
        query = import_map.trees.tree_query(54.0, 22.0, 54.1, 22.1)
        for text in ('node["natural"="tree"]', "tree_row", "orchard", "farmyard"):
            self.assertIn(text, query)

    def test_offline_without_the_tree_cache_fails(self) -> None:
        with tempfile.TemporaryDirectory() as folder, self.assertRaises(SystemExit):
            import_map.trees.tree_osm_path(Path(folder), 54.0, 22.0, 54.1, 22.1, True)


class TreeMapTest(unittest.TestCase):
    """The tree fields of a tactical map from the synthetic fixtures (`--trees`)."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str) -> Path:
        out = self.dir / name
        import_map.run(SAMPLE_TREE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                           "--tree-osm=%s" % TREE_OSM_FIXTURE, "--out=%s" % out])  # fmt: skip
        return out

    def _fields(self) -> dict:
        text = self._import("f.tres").read_text(encoding="utf-8")
        return {k: [int(v) for v in vs.split(", ") if v] for k, vs in _arrays(text).items()
                if k.startswith(("tree_", "orchard_", "farmyard_"))}  # fmt: skip

    def test_byte_identical_and_matches_the_committed_sample(self) -> None:
        a, b = self._import("a.tres"), self._import("b.tres")
        self.assertEqual(a.read_bytes(), b.read_bytes())
        self.assertEqual(a.read_text(encoding="utf-8"), SAMPLE_TREE_MAP.read_text(encoding="utf-8"),
                         "re-run tools/test_import_map.py --make-fixtures")  # fmt: skip

    def test_committed_tree_fixture_is_current(self) -> None:
        self.assertEqual(json.loads(TREE_OSM_FIXTURE.read_text(encoding="utf-8")),
                         json.loads(json.dumps(fixture_tree_osm())))  # fmt: skip

    def test_only_tree_lines_are_added(self) -> None:
        with_trees = self._import("t.tres").read_text(encoding="utf-8").splitlines()
        plain = SAMPLE_MAP.read_text(encoding="utf-8").splitlines()
        added = [line for line in with_trees if line not in plain]
        self.assertEqual(len([line for line in added if line.startswith(("tree_", "orchard_", "farmyard_"))]), 9)
        self.assertTrue(all(line.startswith(("tree_", "orchard_", "farmyard_", "id = ", "display_name = "))
                            for line in added), added)  # fmt: skip
        self.assertEqual([line for line in plain if line not in with_trees and not line.startswith(("id = ",
                          "display_name = "))], [])  # fmt: skip

    def test_five_trees_in_whole_metres_the_twin_merged_and_the_far_one_dropped(self) -> None:
        points = self._fields()["tree_points"]
        self.assertEqual(len(points), 10, "five trees")
        stored = [(points[k], -points[k + 1]) for k in range(0, len(points), 2)]
        for p in _local_rings(TREE_FIXTURE_TREES):
            self.assertLessEqual(min(math.hypot(p[0] - q[0], p[1] - q[1]) for q in stored), 0.75, p)

    def test_the_tree_row_keeps_its_length(self) -> None:
        fields = self._fields()
        self.assertEqual(fields["tree_row_sizes"][0], len(fields["tree_row_points"]) // 2)
        self.assertEqual(len(fields["tree_row_sizes"]), 1)
        stored = [(fields["tree_row_points"][k], -fields["tree_row_points"][k + 1])
                  for k in range(0, len(fields["tree_row_points"]), 2)]  # fmt: skip
        original = _local_rings(TREE_FIXTURE_ROW)
        self.assertAlmostEqual(import_map.trees.polyline_length(stored) / import_map.trees.polyline_length(original), 1.0,
                               delta=0.01)  # fmt: skip
        self.assertGreater(len(stored), 2, "the bow keeps its middle vertices")

    def test_orchard_and_farmyard_with_hole_stored_once_with_their_area(self) -> None:
        fields = self._fields()
        self.assertEqual(fields["orchard_rings"], [1])
        self.assertEqual(fields["farmyard_rings"], [2], "one farmyard (way and multipolygon) with its hole")
        for kind, polygon in (("orchard", [TREE_FIXTURE_ORCHARD]), ("farmyard", [TREE_FIXTURE_FARMYARD,
                                                                                  TREE_FIXTURE_YARD_HOLE])):  # fmt: skip
            original = import_map.trees.polygon_area([_local_rings(r) for r in polygon])
            values, rings, at = fields["%s_points" % kind], [], 0
            for size in fields["%s_ring_sizes" % kind]:
                rings.append([(values[2 * k], values[2 * k + 1]) for k in range(at, at + size)])
                at += size
            self.assertAlmostEqual(import_map.trees.polygon_area(rings) / original, 1.0, delta=0.01, msg=kind)

    def test_trees_need_the_tactical_profile(self) -> None:
        with self.assertRaises(SystemExit):
            import_map.run(["--profile=operational", "--center=54.5,22.5", "--size=2x2", "--name=x", "--trees",
                            "--out=%s" % (self.dir / "x.tres")])  # fmt: skip


class WaterTest(unittest.TestCase):
    """`import_map.map_water` and the `--water` output on the synthetic water fixture (TASK-223b)."""

    LAYOUT = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))

    @classmethod
    def setUpClass(cls) -> None:
        cls.osm = json.loads(WATER_OSM_FIXTURE.read_text(encoding="utf-8"))
        cls.dem = import_map.Dem([DEM_FIXTURE])
        cls.features = import_map.map_water(cls.LAYOUT, 34, cls.osm, cls.dem)

    def _reach(self, name: str) -> dict:
        return next(r for r in self.features["reaches"] if r["name"] == name)

    def test_ways_are_joined_into_one_reach_in_osm_order(self) -> None:
        river = self._reach("Test")
        xs = [p[0] for p in river["points"]]
        self.assertEqual(xs, sorted(xs), "west to east, as the ways are drawn")
        self.assertEqual(sum(1 for r in self.features["reaches"] if r["name"] == "Test"), 1)

    def test_an_untagged_way_keeps_its_direction_and_a_backward_tagged_one_is_flipped(self) -> None:
        untagged = self._reach("Eastwards to west")["points"]
        self.assertGreater(untagged[0][0], untagged[-1][0], "drawn east to west: no guessing from heights")
        flipped = self._reach("Backwards")["points"]
        self.assertLess(flipped[0][0], flipped[-1][0], "drawn east to west, tagged backward: flipped")

    def _unnamed(self) -> list:
        return [r for r in self.features["reaches"] if r["name"] == ""]

    def test_small_unnamed_and_tunnelled_waterways_are_dropped(self) -> None:
        names = sorted(r["name"] for r in self.features["reaches"])
        self.assertEqual(names, ["", "", "", "Backwards", "Brook", "Eastwards to west", "Long", "Test", "Through"], "the 2.5 m ditch and "
                         "the unnamed ways next to water stay, the far unnamed stream and ditch and the long culvert go")  # fmt: skip
        ditch = next(r for r in self._unnamed() if r["widths"][0] == 2.5)
        self.assertEqual(ditch["class"], import_map.water.CLASS_CODES["ditch"])

    def test_unnamed_waterways_within_30_m_of_kept_water_are_kept(self) -> None:
        """TASK-223h: the outlet ~17 m off lake A and the ditch ~25 m off the river stay; the stream ~59 m off the
        lake (and far from any reach) goes."""
        unnamed = self._unnamed()
        lake = next(p for p in self.features["polygons"] if len(p["rings"]) == 2)
        lake_x = [x for x, _ in lake["rings"][0]]
        outlet = [r for r in unnamed if r["class"] == import_map.water.CLASS_CODES["stream"]]
        self.assertEqual(len(outlet), 1, "only the stream next to the lake")
        self.assertTrue(min(lake_x) < outlet[0]["points"][0][0] < max(lake_x))
        river_ditch = [r for r in unnamed if r["class"] == import_map.water.CLASS_CODES["ditch"] and r["widths"][0] != 2.5]
        self.assertEqual(len(river_ditch), 1, "the unnamed ditch next to the river")
        self.assertEqual(import_map.water.KEEP_NEAR_WATER_M, 30.0)

    def test_a_short_culvert_joins_the_ways_on_both_sides(self) -> None:
        """TASK-223h: a culvert (a road over the stream) no longer cuts a reach in two; a long one is still dropped."""
        brook = self._reach("Brook")
        self.assertEqual(sum(1 for r in self.features["reaches"] if r["name"] == "Brook"), 1)
        self.assertAlmostEqual(import_map.water.polyline_length(brook["points"]), 450.0, delta=15.0)
        self.assertEqual(import_map.water.CULVERT_MAX_M, 50.0)

    def test_a_reach_is_trimmed_a_margin_beyond_the_map(self) -> None:
        """TASK-223h: joined through culverts a river can run for 100 km; only the part within TRIM_MARGIN_M of the
        map's hexes is written (from its first to its last vertex there)."""
        long = self._reach("Long")
        min_e, _, max_e, _ = self.LAYOUT.bounds()
        east = max_e - self.LAYOUT.origin_e
        far = max(x for x, _ in long["points"])
        self.assertLess(far, east + import_map.water.TRIM_MARGIN_M + 400.0, "one OSM segment (~325 m) past the margin")
        self.assertGreater(far, east + import_map.water.TRIM_MARGIN_M - 1.0)
        self.assertEqual(import_map.water.TRIM_MARGIN_M, 2000.0)

    def test_reach_ids_follow_the_first_way_and_vertices_are_simplified(self) -> None:
        self.assertEqual([r["id"] for r in self.features["reaches"]], list(range(9)))
        self.assertEqual(len(self._reach("Test")["points"]), 4, "the middle vertex 3 m off the line is dropped")

    def test_width_comes_from_the_polygon_then_the_tag_then_the_class(self) -> None:
        river = self._reach("Test")
        self.assertEqual(river["width_sources"], [import_map.water.SOURCE_POLYGON] * 2 + [import_map.water.SOURCE_TAG] * 2)
        self.assertAlmostEqual(river["widths"][0], 20.0, delta=1.0)
        self.assertEqual(river["widths"][3], 12.0)
        self.assertEqual(self._reach("Backwards")["widths"], [3.0, 3.0])
        self.assertEqual(self._reach("Backwards")["width_sources"], [import_map.water.SOURCE_CLASS] * 2)

    def test_a_lake_gives_no_chord_width(self) -> None:
        through = self._reach("Through")
        self.assertEqual(len(through["points"]), 3)
        self.assertEqual(through["width_sources"], [import_map.water.SOURCE_CLASS] * 3)
        self.assertEqual(through["widths"], [3.0] * 3)

    def test_tag_width_parsing_like_task_216(self) -> None:
        parse = import_map.water.parse_tag_width
        self.assertEqual(parse({"width": "12"}), 12.0)
        self.assertEqual(parse({"width": "12 m"}), 12.0)
        self.assertEqual(parse({"width": "12,5"}), 12.5)
        for junk in ("", "wide", "0", "-4", "nan"):
            self.assertIsNone(parse({"width": junk}), junk)
        self.assertIsNone(parse({}))

    def test_a_lake_keeps_its_island_and_the_tagged_level(self) -> None:
        lakes = [p for p in self.features["polygons"] if len(p["rings"]) == 2]
        self.assertEqual(len(lakes), 1)
        lake = lakes[0]
        self.assertEqual((lake["level"], lake["level_source"]), (167.0, import_map.water.LEVEL_TAG))
        outer, hole = lake["rings"]
        # output frame (x, z south): an outer ring counter-clockwise north up has a negative shoelace sum here
        area = import_map.parcels._signed_area
        self.assertLess(area(outer), 0.0)
        self.assertGreater(area(hole), 0.0)
        self.assertGreater(abs(area(outer)), 10 * abs(area(hole)))

    def test_a_lake_without_ele_gets_the_dem_percentile_along_its_shore(self) -> None:
        pond = next(p for p in self.features["polygons"] if p["kind"] == import_map.water.KIND_STILL and p["level_source"] == import_map.water.LEVEL_DEM)
        ring = [(self.LAYOUT.origin_e + x, self.LAYOUT.origin_n - z) for x, z in pond["rings"][0]]
        heights = [self.dem.sample(*import_map.from_utm(e, n, 34)) for e, n in ring]
        self.assertGreaterEqual(pond["level"], min(heights) - 0.5)
        self.assertLessEqual(pond["level"], max(heights) + 0.5)

    def test_bridges_over_water_only_with_kind_length_and_way(self) -> None:
        bridges = self.features["bridges"]
        self.assertEqual([(b["way"], b["kind"]) for b in bridges], [(41, import_map.water.BRIDGE_ROAD),
                                                                   (42, import_map.water.BRIDGE_RAIL)])  # fmt: skip
        self.assertAlmostEqual(bridges[0]["length"], 89.0, delta=2.0)
        self.assertAlmostEqual(bridges[0]["position"][1], self._reach("Test")["points"][1][1], delta=15.0)

    def test_fords_from_a_node_and_a_way(self) -> None:
        fords = self.features["fords"]
        self.assertEqual(sorted((f["way"], f["length"] > 0.0) for f in fords), [(51, False), (52, True)])

    def test_same_answer_in_another_element_order_gives_the_same_features(self) -> None:
        shuffled = dict(self.osm, elements=list(reversed(self.osm["elements"])))
        self.assertEqual(import_map.map_water(self.LAYOUT, 34, shuffled, self.dem), self.features)

    def test_tiles_repeating_an_element_change_nothing(self) -> None:
        self.assertEqual(import_map.map_water(self.LAYOUT, 34, [self.osm, self.osm], self.dem), self.features)

    def test_runs_of_chunks_rebuild_the_reach(self) -> None:
        water = import_map.water
        left = water.chunk_features(self.features, (-100.0, -100.0, 700.0, 2000.0), lambda p: p[0] < 700.0)
        right = water.chunk_features(self.features, (600.0, -100.0, 2000.0, 2000.0), lambda p: p[0] >= 700.0)
        joined = water.join_runs(left["reaches"] + right["reaches"])
        for reach in self.features["reaches"]:
            self.assertEqual(joined[reach["id"]], reach["points"], reach["name"])
        self.assertEqual(len(left["bridges"]) + len(right["bridges"]), len(self.features["bridges"]))
        self.assertEqual(len(left["fords"]) + len(right["fords"]), len(self.features["fords"]))
        self.assertEqual([b["way"] for b in left["bridges"]], [41])
        river_left = next(r for r in left["reaches"] if r["name"] == "Test")
        river_right = next(r for r in right["reaches"] if r["name"] == "Test")
        self.assertEqual(river_left["start"], 0)
        self.assertGreater(river_right["start"], 0)


class WaterMapTest(unittest.TestCase):
    """The `--water` fields of a tactical map and of a layer chunk."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _import(self, name: str) -> Path:
        out = self.dir / name
        import_map.run(SAMPLE_WATER_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % WATER_OSM_FIXTURE,
                                            "--out=%s" % out])  # fmt: skip
        return out

    def test_byte_identical_and_matches_the_committed_sample(self) -> None:
        a, b = self._import("a.tres"), self._import("b.tres")
        self.assertEqual(a.read_bytes(), b.read_bytes())
        self.assertEqual(a.read_text(encoding="utf-8"), SAMPLE_WATER_MAP.read_text(encoding="utf-8"),
                         "re-run tools/test_import_map.py --make-fixtures")  # fmt: skip

    def test_committed_water_fixture_is_current(self) -> None:
        self.assertEqual(json.loads(WATER_OSM_FIXTURE.read_text(encoding="utf-8")),
                         json.loads(json.dumps(fixture_water_osm())))  # fmt: skip

    def test_the_old_river_rows_are_still_written(self) -> None:
        text = self._import("old.tres").read_text(encoding="utf-8")
        self.assertIn("\nriver_rows = PackedStringArray(", text)
        self.assertIn("\nriver_width_rows = PackedStringArray(", text)
        self.assertIn('water = SubResource("water_1")', text)
        self.assertIn("load_steps=6", text)

    def test_without_the_flag_nothing_is_written(self) -> None:
        text = SAMPLE_MAP.read_text(encoding="utf-8")
        self.assertNotIn("water_1", text)


class WaterLayerTest(unittest.TestCase):
    """`--profile=layer --water`: every chunk holds the water that touches it, each bridge and ford once."""

    ARGS = TacticalLayerTest.ARGS + ["--water"]

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self._chunk = import_map.LAYER_CHUNK
        import_map.LAYER_CHUNK = 16

    def tearDown(self) -> None:
        import_map.LAYER_CHUNK = self._chunk
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_chunks_carry_water_and_the_plain_layer_none(self) -> None:
        out = self.dir / "w"
        import_map.run(self.ARGS + ["--out=%s" % out])
        with_water = [f for f in sorted(out.glob("chunk_*.tres")) if "water = SubResource" in f.read_text(encoding="utf-8")]
        self.assertGreater(len(with_water), 0)
        self.assertNotIn("water", (out / "layer.tres").read_text(encoding="utf-8").replace("water_elevation", ""))
        plain = self.dir / "p"
        import_map.run(TacticalLayerTest.ARGS + ["--out=%s" % plain])
        for f in plain.glob("chunk_*.tres"):
            self.assertNotIn("water = SubResource", f.read_text(encoding="utf-8"))
        again = self.dir / "w2"
        import_map.run(self.ARGS + ["--out=%s" % again])
        for f in sorted(out.iterdir()):
            self.assertEqual(f.read_bytes(), (again / f.name).read_bytes(), f.name)
        for f in with_water:
            text = f.read_text(encoding="utf-8")
            self.assertNotIn("reach_points", text, "layer chunks store the vertices packed")
            self.assertNotIn("ring_points", text)
            if "reach_ids" in text or "polygon_ids" in text:
                self.assertIn('\npacked = PackedByteArray("', text)

    def test_pack_round_trips_the_vertex_arrays(self) -> None:
        reaches = [{"points": [(168310.7, -164994.1), (168345.2, -164990.0)], "widths": [8.0, 12.5],
                    "width_sources": [0, 2]},
                   {"points": [(-0.1, 0.1)], "widths": [3.3], "width_sources": [1]}]  # fmt: skip
        polygons = [{"rings": [[(0.0, 0.0), (10.0, 0.0), (10.0, 10.0)], [(2.0, 2.0), (3.0, 2.0), (3.0, 3.0)]]},
                    {"rings": [[(-5.5, 7.7), (-6.6, 8.8), (-7.7, 9.9)]]}]  # fmt: skip
        data = water.pack_geometry(reaches, polygons)
        self.assertEqual(data[:4], water.PACK_MAGIC)
        back = water.unpack_geometry(data)
        self.assertEqual(back["reach_sizes"], [2, 1])
        self.assertEqual(back["reach_points"], [p for r in reaches for p in r["points"]])
        self.assertEqual(back["reach_widths"], [8.0, 12.5, struct.unpack("<f", struct.pack("<f", 3.3))[0]])
        self.assertEqual(back["reach_width_sources"], [0, 2, 1])
        self.assertEqual(back["ring_sizes"], [3, 3, 3])
        self.assertEqual(back["ring_points"], [q for p in polygons for r in p["rings"] for q in r])
        self.assertEqual(water.pack_geometry(reaches, polygons), data, "deterministic")


class RoadRunsTest(unittest.TestCase):
    """TASK-202: the road runs (RoadGeometry) of the OSM highway ways."""

    @staticmethod
    def _osm(*ways: tuple) -> dict:
        """ways: (id, [node ids], tags); nodes lie on a grid, node n at x = n * 10 m east, y = 0 north unless in
        POINTS (then (x, y) metres); lat / lon here simply carry x / y."""
        elements = [{"type": "node", "id": n, "lat": y, "lon": x} for n, (x, y) in RoadRunsTest.POINTS.items()]
        elements += [{"type": "way", "id": i, "nodes": nodes, "tags": tags} for i, nodes, tags in ways]
        return {"elements": elements}

    POINTS = {1: (0.0, 0.0), 2: (50.0, 0.0), 3: (100.0, 0.0), 4: (100.0, 60.0), 5: (50.0, 0.04), 6: (200.0, 0.0),
              7: (300.0, 0.0), 8: (400.0, 0.0)}  # fmt: skip

    def _build(self, *ways: tuple, rect: Optional[tuple] = None) -> dict:
        collector = roads.RoadCollector(lambda lat, lon: (lon, lat), lambda tags: True)
        collector.add(self._osm(*ways))
        return collector.build(rect)

    def test_class_surface_and_links(self) -> None:
        for highway, cls in (("motorway", 1), ("trunk", 1), ("primary", 2), ("secondary", 3), ("tertiary", 3),
                             ("residential", 4), ("unclassified", 4), ("service", 5), ("track", 5), ("path", 6),
                             ("footway", 6), ("cycleway", 6), ("primary_link", 2), ("living_street", 0)):  # fmt: skip
            self.assertEqual(roads.class_id({"highway": highway}), cls, highway)
        for surface, sid in (("asphalt", 1), ("paved", 1), ("concrete", 1), ("gravel", 2), ("compacted", 2),
                             ("fine_gravel", 2), ("dirt", 3), ("ground", 3), ("earth", 3), ("unpaved", 3),
                             ("grass", 3), ("sand", 3), ("cobblestone", 0), ("", 0)):  # fmt: skip
            self.assertEqual(roads.surface_id({"surface": surface}), sid, surface)
        self.assertEqual(import_map.road_style_byte({"highway": "track", "surface": "dirt"}), 5 | (3 << 4))

    def test_width_tag_beats_lanes_beats_class(self) -> None:
        self.assertEqual(roads.road_width({"highway": "primary", "width": "11", "lanes": "2"}), (11.0, roads.SOURCE_TAG))
        self.assertEqual(roads.road_width({"highway": "primary", "width": "9 m"}), (9.0, roads.SOURCE_TAG))
        self.assertEqual(roads.road_width({"highway": "primary", "lanes": "2"}), (7.0, roads.SOURCE_LANES))
        self.assertEqual(roads.road_width({"highway": "primary"}), (8.5, roads.SOURCE_CLASS))
        self.assertEqual(roads.road_width({"highway": "motorway"}), (7.5, roads.SOURCE_CLASS))
        self.assertEqual(roads.road_width({"highway": "track", "width": "junk"}), (3.0, roads.SOURCE_CLASS))
        self.assertEqual(roads.road_width({"highway": "path", "width": "0.4"}), (1.5, roads.SOURCE_TAG), "clamped")
        self.assertEqual(roads.road_width({"highway": "primary", "width": "80"}), (30.0, roads.SOURCE_TAG), "clamped")
        self.assertEqual(roads.road_width({"highway": "primary", "lanes": "12"}), (30.0, roads.SOURCE_LANES))

    def test_class_defaults_match_the_data_resource(self) -> None:
        text = (REPO / "data" / "visuals" / "road_styles.tres").read_text(encoding="utf-8")
        found = {}
        for block in text.split("[sub_resource")[1:]:
            fields = dict(line.split(" = ", 1) for line in block.splitlines() if " = " in line)
            if "class_id" in fields:
                found[int(fields["class_id"])] = float(fields["width_m"])
        self.assertEqual(found, roads.CLASS_WIDTH_M)

    def test_flags_layer_and_oneway(self) -> None:
        features = self._build(
            (10, [1, 2], {"highway": "primary", "bridge": "yes", "layer": "1"}),
            (11, [2, 3], {"highway": "primary", "tunnel": "culvert", "bridge": "no"}),
            (12, [3, 6], {"highway": "motorway", "oneway": "yes"}),
            (13, [7, 6], {"highway": "motorway", "oneway": "-1"}),
            (14, [7, 8], {"highway": "residential", "junction": "roundabout", "layer": "x"}),
        )  # fmt: skip
        by_id = {r["id"]: r for r in features["runs"]}
        self.assertEqual((by_id[10]["flags"], by_id[10]["layer"]), (roads.FLAG_BRIDGE, 1))
        self.assertEqual(by_id[11]["flags"], roads.FLAG_TUNNEL)
        self.assertEqual(by_id[12]["flags"], roads.FLAG_ONEWAY)
        self.assertEqual(by_id[13]["flags"], roads.FLAG_ONEWAY)
        self.assertEqual(by_id[13]["points"][0][0], 200.0, "oneway=-1: points run along the traffic")
        self.assertEqual(by_id[14]["flags"], roads.FLAG_ONEWAY)
        self.assertEqual(by_id[14]["layer"], 0)

    def test_output_frame_is_east_south_with_one_decimal(self) -> None:
        run = self._build((10, [3, 4], {"highway": "track"}))["runs"][0]
        self.assertEqual(run["points"], [(100.0, 0.0), (100.0, -60.0)])

    def test_simplify_keeps_shared_nodes_and_ends(self) -> None:
        a = (10, [1, 5, 3], {"highway": "primary"})  # node 5 is 0.04 m off the straight line: simplified away
        self.assertEqual(len(self._build(a)["runs"][0]["points"]), 2)
        b = (11, [5, 4], {"highway": "track"})  # ... but kept where another way ends on it (a junction)
        points = self._build(a, b)["runs"][0]["points"]
        self.assertEqual(points, [(0.0, 0.0), (50.0, -0.0), (100.0, 0.0)])

    def test_same_input_twice_is_identical_and_order_free(self) -> None:
        a = (10, [1, 2, 3], {"highway": "primary"})
        b = (11, [3, 4], {"highway": "track", "surface": "dirt"})
        self.assertEqual(self._build(a, b), self._build(a, b))
        self.assertEqual(self._build(a, b), self._build(b, a))

    def test_a_way_is_kept_once_across_tiles(self) -> None:
        collector = roads.RoadCollector(lambda lat, lon: (lon, lat), lambda tags: True)
        osm = self._osm((10, [1, 2, 3], {"highway": "primary"}))
        collector.add(osm)
        collector.add(osm)
        self.assertEqual(len(collector.build()["runs"]), 1)

    def test_rect_cut_and_chunk_runs_rebuild_the_way(self) -> None:
        line = (10, [1, 2, 3, 6, 7, 8], {"highway": "primary"})
        pts = [self.POINTS[n] for n in (1, 2, 3, 6, 7, 8)]
        whole = self._build(line)["runs"][0]["points"]
        self.assertEqual(len(whole), 2, "collinear middle nodes simplified away")
        wiggle = (11, [1, 4, 3, 6, 7, 8], {"highway": "track"})
        full = self._build(wiggle)
        points = full["runs"][0]["points"]
        self.assertEqual(len(points), 4, "the collinear tail simplified to one segment")
        left = roads.chunk_features(full, (-10.0, -100.0, 150.0, 100.0))
        right = roads.chunk_features(full, (150.0, -100.0, 500.0, 100.0))
        self.assertEqual({r["id"] for r in left["runs"] + right["runs"]}, {11})
        rebuilt = roads.join_runs(left["runs"] + right["runs"])[11]
        self.assertEqual(rebuilt, points)
        self.assertTrue(any(r["start"] > 0 for r in right["runs"]))
        self.assertEqual(pts[0], (0.0, 0.0))

    def test_a_way_outside_the_rect_is_dropped(self) -> None:
        features = self._build((10, [1, 2, 3], {"highway": "primary"}), (11, [7, 8], {"highway": "track"}),
                               rect=(-10.0, -100.0, 150.0, 100.0))  # fmt: skip
        self.assertEqual([r["id"] for r in features["runs"]], [10])

    def test_pack_round_trips_every_field(self) -> None:
        runs = [
            {"id": 123456789012, "start": 7, "class": 3, "surface": 1, "width": 6.5, "width_source": 1, "flags": 5,
             "layer": -2, "points": [(177022.8, -150876.2), (176988.6, -150870.0), (-12.3, 0.1)]},
            {"id": 5, "start": 0, "class": 6, "surface": 0, "width": 1.5, "width_source": 0, "flags": 0, "layer": 3,
             "points": [(0.0, 0.0), (0.1, -0.1)]},
        ]  # fmt: skip
        data = roads.pack_runs(runs)
        self.assertEqual(data[:4], roads.PACK_MAGIC)
        self.assertEqual(roads.unpack_runs(data), runs)
        self.assertEqual(roads.pack_runs(runs), data, "deterministic")

    def test_packed_inject_writes_one_field(self) -> None:
        features = self._build((10, [1, 2, 3], {"highway": "primary"}))
        lines = ['[gd_resource type="Resource" script_class="X" load_steps=2 format=3]', "",
                 '[ext_resource type="Script" path="res://x.gd" id="1_x"]', "", "[resource]", 'script = ExtResource("1_x")', ""]  # fmt: skip
        roads.inject(lines, features, packed=True)
        text = "\n".join(lines)
        self.assertNotIn("run_way_ids", text)
        self.assertEqual([r["id"] for r in roads.runs_in_text(text)], [10])
        self.assertEqual(roads.runs_in_text(text)[0]["points"], features["runs"][0]["points"])

    def test_inject_adds_the_sub_resource(self) -> None:
        features = self._build((10, [1, 2, 3], {"highway": "primary"}))
        lines = ['[gd_resource type="Resource" script_class="X" load_steps=2 format=3]', "",
                 '[ext_resource type="Script" path="res://x.gd" id="1_x"]', "", "[resource]", 'script = ExtResource("1_x")', ""]  # fmt: skip
        roads.inject(lines, features)
        text = "\n".join(lines)
        self.assertIn("load_steps=4", text)
        self.assertIn('roads = SubResource("roads_1")', text)
        self.assertIn("run_way_ids = PackedInt64Array(10)", text)
        before = list(lines)
        roads.inject(lines, {"runs": []})
        self.assertEqual(lines, before)


class RoadTilesTest(unittest.TestCase):
    """The rd1 road tiles of the tactical layer (TASK-202): the query, the cache, and what they feed."""

    def test_query_asks_for_the_minor_classes_with_links(self) -> None:
        query = import_map.roads_query(54.0, 22.0, 54.5, 22.5)
        self.assertIn("54.00000,22.00000,54.50000,22.50000", query)
        for highway in ("tertiary", "track", "path", "footway", "cycleway", "service", "residential"):
            self.assertIn(highway, query)
        self.assertNotIn("motorway", query)
        self.assertIn("(_link)?", query)
        self.assertIn("(._;>;);", query)

    def test_tile_path_is_next_to_the_lu1_tiles(self) -> None:
        cache = Path("/c")
        self.assertEqual(import_map.roads_tile_path(cache, 54.0, 22.5, 0.5), cache / "osm" / "rd1_54.0000_22.5000_0.5000.json")

    def test_offline_without_the_tiles_stops_with_a_message(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(SystemExit) as raised:
                import_map.roads_tile_paths(Path(tmp), 54.0, 22.0, 54.4, 22.4, True, 0.5)
            self.assertIn("missing OSM roads tile", str(raised.exception))

    def test_layer_roads_come_from_op1_and_rd1_once_each_and_the_links_ignore_rd1(self) -> None:
        chunk = import_map.LAYER_CHUNK
        import_map.LAYER_CHUNK = 16
        try:
            with tempfile.TemporaryDirectory() as tmp:
                out = Path(tmp) / "layer"
                import_map.run(TacticalLayerTest.ARGS + ["--out=%s" % out])
                text = "".join(f.read_text(encoding="utf-8") for f in sorted(out.glob("chunk_*.tres")))
                # Hex links: the same planes as a layer imported without the rd1 tiles.
                without = Path(tmp) / "without"
                real = import_map.roads_tile_paths
                import_map.roads_tile_paths = lambda *a, **k: []
                try:
                    import_map.run(TacticalLayerTest.ARGS + ["--out=%s" % without])
                finally:
                    import_map.roads_tile_paths = real
                for f in sorted(out.glob("chunk_*.tres")):
                    a = f.read_text(encoding="utf-8").split('data = PackedByteArray("')[1].split('")')[0]
                    b = (without / f.name).read_text(encoding="utf-8").split('data = PackedByteArray("')[1].split('")')[0]
                    self.assertEqual(a, b, f.name)
        finally:
            import_map.LAYER_CHUNK = chunk
        ids = {r["id"] for r in roads.runs_in_text(text)}
        self.assertTrue({9101, 9102, 9103, 140, 141} <= ids, ids)


class RoadsInMapsTest(unittest.TestCase):
    """The `roads` sub-resource of a map, a layer chunk, and the unchanged hex road links."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def test_sample_map_has_roads_and_the_old_link_rows(self) -> None:
        text = SAMPLE_MAP.read_text(encoding="utf-8")
        self.assertIn('roads = SubResource("roads_1")', text)
        self.assertIn("run_way_ids = PackedInt64Array(9, 12)", text)
        self.assertIn("\nroad_rows = PackedStringArray(", text)
        self.assertNotIn("road_style", text)

    def test_layer_chunks_carry_runs_with_their_start_index(self) -> None:
        chunk = import_map.LAYER_CHUNK
        import_map.LAYER_CHUNK = 16
        try:
            out = self.dir / "layer"
            import_map.run(TacticalLayerTest.ARGS + ["--out=%s" % out])
        finally:
            import_map.LAYER_CHUNK = chunk
        with_roads = [f for f in sorted(out.glob("chunk_*.tres")) if 'roads = SubResource("roads_1")' in f.read_text("utf-8")]
        self.assertGreater(len(with_roads), 0)
        for f in with_roads:
            text = f.read_text("utf-8")
            self.assertIn('packed = PackedByteArray("', text, "layer chunks store the runs packed")
            self.assertNotIn("run_points", text)
        self.assertNotIn("road_style", (out / "layer.tres").read_text(encoding="utf-8"))


def _fixture_buildings() -> dict:
    """The fixture's buildings as the collector keeps them (one answer with every element, no layer filter)."""
    layout = building_layout()

    def project(lat: float, lon: float) -> tuple:
        e, n = import_map.to_utm(lat, lon, 34)
        return e - layout.origin_e, n - layout.origin_n

    collector = buildings.BuildingCollector(project, buildings.read_tag_tables())
    collector.add({"elements": fixture_building_elements()})
    return collector.build()


class BuildingFootprintTest(unittest.TestCase):
    """TASK-193: footprints of the synthetic buildings - snap, simplification, winding, holes, what is dropped."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.features = _fixture_buildings()
        cls.by_osm = {b["id"] // 1024: b for b in cls.features["buildings"]}

    def test_a_ten_by_eight_house_keeps_four_vertices_and_its_area(self) -> None:
        house = self.by_osm[1001]
        self.assertEqual(len(house["rings"]), 1)
        self.assertEqual(len(house["rings"][0]), 4, "the vertex half way along a side is simplified away")
        self.assertAlmostEqual(buildings.footprint_area_m2(house), 80.0, delta=0.5)

    def test_a_clockwise_way_is_stored_counter_clockwise(self) -> None:
        # (x east, z south): counter-clockwise seen from above with north up is a negative shoelace sum.
        self.assertLess(buildings.signed_area_dm(self.by_osm[1001]["rings"][0]), 0.0)

    def test_a_courtyard_keeps_its_hole_clockwise(self) -> None:
        block = self.by_osm[1002]
        self.assertEqual([len(r) for r in block["rings"]], [4, 4])
        self.assertLess(buildings.signed_area_dm(block["rings"][0]), 0.0)
        self.assertGreater(buildings.signed_area_dm(block["rings"][1]), 0.0)
        self.assertAlmostEqual(buildings.footprint_area_m2(block), 800.0, delta=0.5)
        self.assertEqual(block["id"], 1002 * 1024 + buildings.KIND_RELATION * 256)

    def test_bow_tie_and_tiny_shed_are_dropped_a_four_square_metre_garage_kept(self) -> None:
        self.assertNotIn(1003, self.by_osm)
        self.assertNotIn(1004, self.by_osm)
        self.assertAlmostEqual(buildings.footprint_area_m2(self.by_osm[1005]), 4.0, places=6)
        self.assertEqual(self.features["dropped"], {"bow_tie": 1, "small": 1, "unclosed": 1})

    def test_a_building_part_keeps_its_own_tags(self) -> None:
        part = self.by_osm[1006]
        self.assertEqual(part["flags"], buildings.FLAG_PART)
        self.assertEqual(part["levels"], 5)
        tables = buildings.read_tag_tables()
        self.assertEqual(part["roof_shape"], tables["roof_shapes"]["flat"])
        self.assertEqual(part["roof_colour"], 0xFF0000)

    def test_a_chimney_node_is_a_point_with_its_height(self) -> None:
        chimney = self.by_osm[1007]
        self.assertEqual(chimney["flags"], buildings.FLAG_POINT)
        self.assertEqual([len(r) for r in chimney["rings"]], [1])
        self.assertEqual(chimney["height_dm"], 400)
        self.assertEqual(chimney["type"], buildings.read_tag_tables()["types"]["chimney"])

    def test_vertices_are_on_the_decimetre_grid(self) -> None:
        layout = building_layout()
        e, n = layout.centre(4, 4)
        x0, z0 = round((e - layout.origin_e) * 10.0), round(-(n - layout.origin_n) * 10.0)
        ring = self.by_osm[1001]["rings"][0]
        self.assertEqual(sorted(ring), sorted([(x0, z0), (x0 + 100, z0), (x0, z0 - 80), (x0 + 100, z0 - 80)]))


class BuildingTagsTest(unittest.TestCase):
    """The tag ids come from data/map/building_tags.tres (the BuildingTags resource)."""

    def setUp(self) -> None:
        self.tables = buildings.read_tag_tables()

    def test_a_tagged_house(self) -> None:
        tags = buildings.building_tags({"building": "house", "building:levels": "2", "height": "7.5",
                                        "building:material": "brick", "roof:shape": "gabled",
                                        "roof:colour": "#aa3322"}, self.tables)  # fmt: skip
        self.assertEqual(tags, {"type": self.tables["types"]["house"], "flags": 0, "levels": 2, "height_dm": 75,
                                "material": self.tables["materials"]["brick"],
                                "roof_shape": self.tables["roof_shapes"]["gabled"], "roof_material": 0,
                                "roof_colour": 0xAA3322})  # fmt: skip
        self.assertEqual(self.tables["types"]["house"], 1)
        self.assertEqual(self.tables["roof_shapes"]["gabled"], 2)

    def test_unknown_values_and_an_untagged_building_give_zero(self) -> None:
        zero = {"type": 0, "flags": 0, "levels": 0, "height_dm": 0, "material": 0, "roof_shape": 0,
                "roof_material": 0, "roof_colour": 0}  # fmt: skip
        self.assertEqual(buildings.building_tags({"building": "yes"}, self.tables), zero)
        self.assertEqual(buildings.building_tags({"building": "foobar", "building:material": "unobtanium",
                                                  "roof:shape": "weird", "roof:colour": "sparkly",
                                                  "height": "tall", "building:levels": "2;3"}, self.tables), zero)

    def test_aliases_spellings_and_colours(self) -> None:
        tags = buildings.building_tags({"building": "Semidetached-House", "building:material": "timber",
                                        "roof:shape": "half-hipped", "roof:material": "eternit",
                                        "roof:colour": "#A32", "height": "12,5 m"}, self.tables)  # fmt: skip
        self.assertEqual(tags["type"], self.tables["types"]["semidetached_house"])
        self.assertEqual(tags["material"], self.tables["materials"]["wood"])
        self.assertEqual(tags["roof_shape"], self.tables["roof_shapes"]["half_hipped"])
        self.assertEqual(tags["roof_material"], self.tables["roof_materials"]["asbestos"])
        self.assertEqual(tags["roof_colour"], 0xAA3322)
        self.assertEqual(tags["height_dm"], 125)
        self.assertEqual(buildings.parse_colour("black", self.tables["colours"]), 0x010101, "tagged black is not 0")

    def test_man_made_gives_the_type_when_building_says_nothing(self) -> None:
        types = self.tables["types"]
        self.assertEqual(buildings.building_tags({"man_made": "silo", "building": "yes"}, self.tables)["type"],
                         types["silo"])  # fmt: skip
        self.assertEqual(buildings.building_tags({"man_made": "silo", "building": "barn"}, self.tables)["type"],
                         types["barn"])  # fmt: skip

    def test_the_tables_are_well_formed(self) -> None:
        text = buildings.TAGS_PATH.read_text(encoding="utf-8")
        for key in ("types", "materials", "roof_shapes", "roof_materials"):
            values = buildings._packed_values(text, key, "PackedStringArray")
            names = [n for v in values[1:] for n in v.split("|")]
            self.assertEqual(len(names), len(set(names)), key)
            self.assertTrue(all(n == buildings.normalise(n) for n in names), key)


class BuildingPackTest(unittest.TestCase):
    def test_pack_round_trips_every_field(self) -> None:
        features = _fixture_buildings()["buildings"]
        data = buildings.pack_buildings(features)
        self.assertEqual(data[:4], buildings.PACK_MAGIC)
        self.assertEqual(buildings.unpack_buildings(data), features)
        self.assertEqual(buildings.pack_buildings(features), data, "deterministic")

    def test_records_round_trip_and_sort_like_the_chunks(self) -> None:
        features = _fixture_buildings()["buildings"]
        records = [buildings.encode_record(b) for b in features]
        self.assertEqual([buildings.decode_record(r) for r in records], features)
        self.assertEqual([buildings.decode_record(r) for r in sorted(records)],
                         sorted(features, key=buildings.sort_key))  # fmt: skip

    def test_query_and_tile_path(self) -> None:
        query = buildings.buildings_query(54.0, 22.0, 54.5, 22.5)
        self.assertIn('wr["building"](54.00000,22.00000,54.50000,22.50000);', query)
        self.assertIn('wr["building:part"]', query)
        self.assertIn("silo|storage_tank|tower|chimney|water_tower", query)
        self.assertIn("out geom", query)
        self.assertEqual(buildings.buildings_tile_path(Path("/c"), 54.0, 22.5, 0.5),
                         Path("/c/osm/bu1_54.0000_22.5000_0.5000.json"))  # fmt: skip

    def test_offline_without_the_tiles_stops_naming_the_tile(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(SystemExit) as raised:
                import_map.buildings_tile_paths(Path(tmp), 54.0, 22.0, 54.4, 22.4, True, 0.5)
            self.assertIn("missing OSM buildings tile 54.0000 N 22.0000 E", str(raised.exception))
            self.assertIn("bu1_54.0000_22.0000_0.5000.json", str(raised.exception))

    def test_the_layer_import_offline_with_a_missing_tile_exits_non_zero(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp) / "cache"
            shutil.copytree(OP_CACHE, cache)
            (cache / "osm" / "bu1_54.5000_22.5000_0.5000.json").unlink()
            args = [a for a in BuildingLayerTest.ARGS if not a.startswith("--cache=")]
            with self.assertRaises(SystemExit) as raised:
                import_map.run(args + ["--cache=%s" % cache, "--out=%s" % (Path(tmp) / "out")])
            self.assertIn("bu1_54.5000_22.5000_0.5000.json", str(raised.exception))
            self.assertFalse((Path(tmp) / "out").exists())

    def test_buildings_need_the_layer_profile(self) -> None:
        with self.assertRaises(SystemExit):
            import_map.run(SAMPLE_ARGS + ["--buildings", "--out=/nonexistent/x.tres"])


class BuildingLayerTest(unittest.TestCase):
    """`--profile=layer --buildings`: packed buildings per chunk, the rest unchanged."""

    ARGS = TacticalLayerTest.ARGS + ["--name=sample_building_layer", "--display-name=Layer with buildings (synthetic)",
                                     "--buildings"]  # fmt: skip

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self._chunk = import_map.LAYER_CHUNK
        import_map.LAYER_CHUNK = 16

    def tearDown(self) -> None:
        import_map.LAYER_CHUNK = self._chunk
        shutil.rmtree(self.dir, ignore_errors=True)

    @staticmethod
    def _buildings(path: Path) -> list:
        text = path.read_text(encoding="utf-8")
        if 'buildings = SubResource("buildings_1")' not in text:
            return []
        packed = text.split('[sub_resource type="Resource" id="buildings_1"]')[1].split('packed = PackedByteArray("')[1]
        return buildings.unpack_buildings(base64.b64decode(packed.split('")')[0]))

    def test_byte_identical_twice_and_matches_the_committed_sample(self) -> None:
        a, b = self.dir / "a", self.dir / "b"
        import_map.run(self.ARGS + ["--out=%s" % a])
        import_map.run(self.ARGS + ["--out=%s" % b])
        names = sorted(f.name for f in a.iterdir())
        self.assertEqual(names, sorted(f.name for f in SAMPLE_BUILDING_LAYER.iterdir()))
        for name in names:
            self.assertEqual((a / name).read_bytes(), (b / name).read_bytes(), name)
            self.assertEqual((a / name).read_bytes(), (SAMPLE_BUILDING_LAYER / name).read_bytes(),
                             "%s: re-run tools/test_import_map.py --make-fixtures" % name)  # fmt: skip

    def test_without_the_flag_the_chunks_are_byte_identical_to_a_plain_import(self) -> None:
        plain, built = self.dir / "plain", self.dir / "built"
        import_map.run(TacticalLayerTest.ARGS + ["--out=%s" % plain])
        import_map.run(self.ARGS + ["--out=%s" % built])
        for f in sorted(plain.glob("chunk_*.tres")):
            text = f.read_text(encoding="utf-8")
            self.assertNotIn("buildings", text)
            with_buildings = (built / f.name).read_text(encoding="utf-8")
            if "buildings = SubResource" not in with_buildings:
                self.assertEqual(text, with_buildings, f.name)
                continue
            self.assertEqual(text, self._strip_buildings(with_buildings), f.name)

    @staticmethod
    def _strip_buildings(text: str) -> str:
        """The chunk text without what `buildings.inject` adds."""
        lines = text.split("\n")
        at = lines.index('[sub_resource type="Resource" id="buildings_1"]')
        del lines[at:at + 4]
        lines.remove('[ext_resource type="Script" path="%s" id="%s"]' % (buildings.SCRIPT_PATH, buildings.SCRIPT_ID))
        lines.remove('buildings = SubResource("buildings_1")')
        steps = int(lines[0].split("load_steps=")[1].split()[0])
        lines[0] = lines[0].replace("load_steps=%d" % steps, "load_steps=%d" % (steps - 2))
        return "\n".join(lines)

    def test_chunks_hold_their_buildings_and_a_border_building_in_both(self) -> None:
        out = self.dir / "c"
        import_map.run(self.ARGS + ["--out=%s" % out])
        found = {f.name: self._buildings(f) for f in sorted(out.glob("chunk_*.tres"))}
        ids = {name: [b["id"] // 1024 for b in bs] for name, bs in found.items()}
        self.assertEqual(sorted(i for i in ids["chunk_0_0.tres"]), [1001, 1002, 1005, 1006, 1007, 1008, 1009, 1010])
        self.assertEqual(sorted(ids["chunk_1_0.tres"]), [1008, 1011])
        self.assertEqual(sum(len(v) for v in ids.values()), 10, "east of the layer: dropped; the barn twice")
        barn = [b for b in found["chunk_0_0.tres"] if b["id"] // 1024 == 1008]
        self.assertEqual(barn, [b for b in found["chunk_1_0.tres"] if b["id"] // 1024 == 1008], "same id and data")
        unique = {b["id"] for bs in found.values() for b in bs}
        self.assertEqual(len(unique), 9, "deduped by id")
        for bs in found.values():
            for b in bs:
                if not b["flags"] & buildings.FLAG_POINT:
                    self.assertLess(buildings.signed_area_dm(b["rings"][0]), 0.0)
        text = (out / "chunk_0_0.tres").read_text(encoding="utf-8")
        self.assertIn('[ext_resource type="Script" path="res://src/core/data/building_geometry.gd" id="4_buildings"]',
                      text)  # fmt: skip
        self.assertNotIn("ring_points", text, "only the packed block")

    def test_the_debug_overlay_shows_the_buildings_where_they_are(self) -> None:
        png = self.dir / "overlay.png"
        import_map.run(self.ARGS + ["--out=%s" % (self.dir / "o"), "--buildings-png=%s" % png])
        width, height, pixels = read_png_gray(png.read_bytes())[:3]
        layout = building_layout()
        min_e, min_n, max_e, max_n = layout.bounds()
        self.assertEqual((width, height), (math.ceil((max_e - min_e) / 100.0), math.ceil((max_n - min_n) / 100.0)))
        lit = [k for k, v in enumerate(pixels) if v]
        self.assertTrue(4 <= len(lit) <= 9, lit)
        e, n = layout.centre(4, 4)
        self.assertGreater(pixels[int((max_n - n) // 100.0) * width + int((e - min_e) // 100.0)], 0, "the house")


def _pb_varint(v: int) -> bytes:
    out = bytearray()
    while True:
        b = v & 0x7F
        v >>= 7
        out.append(b | (0x80 if v else 0))
        if not v:
            return bytes(out)


def _pb(number: int, value: object) -> bytes:
    """One protobuf field: an int (varint) or bytes (length-delimited)."""
    if isinstance(value, int):
        return _pb_varint(number << 3) + _pb_varint(value)
    return _pb_varint(number << 3 | 2) + _pb_varint(len(value)) + value


def _pb_packed(values: list, signed_deltas: bool = False) -> bytes:
    if signed_deltas:
        values = [v - (values[k - 1] if k else 0) for k, v in enumerate(values)]
        values = [(v << 1) ^ (v >> 63) for v in values]
    return b"".join(_pb_varint(v) for v in values)


def _pb_file(blocks: list) -> bytes:
    """A .osm.pbf file of an OSMHeader and the given PrimitiveBlock bodies (zlib blobs)."""
    out = b""
    for kind, body in [("OSMHeader", _pb(4, b"OsmSchema-V0.6") + _pb(32, 1765000000))] + [("OSMData", b) for b in blocks]:
        blob = _pb(2, len(body)) + _pb(3, zlib.compress(body))
        header = _pb(1, kind.encode()) + _pb(3, len(blob))
        out += struct.pack(">I", len(header)) + header + blob
    return out


class OsmPbfTest(unittest.TestCase):
    """tools/osm_pbf.py: building tiles from a (synthetic) Geofabrik extract, in the shape of an Overpass answer."""

    def test_an_extract_becomes_building_tiles(self) -> None:
        strings = ["", "building", "house", "man_made", "chimney", "height", "40", "highway", "track", "type",
                   "multipolygon", "outer", "inner", "name", "x"]  # fmt: skip
        table = _pb(1, b"".join(_pb(1, t.encode()) for t in strings))
        s = {t: k for k, t in enumerate(strings)}
        # Nodes 1..4: a house square at 54.1 N 22.6 E; 5: a chimney; 6, 7: a track; 10..17: a courtyard block.
        coords = {1: (54.1, 22.6), 2: (54.1, 22.6002), 3: (54.1002, 22.6002), 4: (54.1002, 22.6), 5: (54.2, 22.7),
                  6: (54.3, 22.8), 7: (54.31, 22.8), 10: (54.0, 22.0), 11: (54.0, 22.001), 12: (54.001, 22.001),
                  13: (54.001, 22.0), 14: (54.0003, 22.0003), 15: (54.0003, 22.0006), 16: (54.0006, 22.0006),
                  17: (54.0006, 22.0003)}  # fmt: skip
        ids = sorted(coords)
        kv: list = []
        for i in ids:
            kv += [s["man_made"], s["chimney"], s["height"], s["40"], 0] if i == 5 else [0]
        dense = _pb(2, _pb(1, _pb_packed(ids, True)) + _pb(8, _pb_packed([round(coords[i][0] * 1e7) for i in ids], True))
                    + _pb(9, _pb_packed([round(coords[i][1] * 1e7) for i in ids], True)) + _pb(10, _pb_packed(kv)))
        nodes = table + _pb(2, dense)

        def way(i: int, refs: list, tags: list) -> bytes:
            return _pb(3, _pb(1, i) + _pb(2, _pb_packed([s[k] for k, _ in tags]))
                       + _pb(3, _pb_packed([s[v] for _, v in tags])) + _pb(8, _pb_packed(refs, True)))

        ways = table + _pb(2, way(100, [1, 2, 3, 4, 1], [("building", "house"), ("name", "x")]) + way(
            101, [6, 7], [("highway", "track")]) + way(102, [10, 11, 12, 13, 10], []) + way(
            103, [14, 15, 16, 17, 14], []))  # fmt: skip
        relation = _pb(4, _pb(1, 200) + _pb(2, _pb_packed([s["type"], s["building"]]))
                       + _pb(3, _pb_packed([s["multipolygon"], s["house"]]))
                       + _pb(8, _pb_packed([s["outer"], s["inner"]])) + _pb(9, _pb_packed([102, 103], True))
                       + _pb(10, _pb_packed([1, 1])))  # fmt: skip
        with tempfile.TemporaryDirectory() as tmp:
            pbf = Path(tmp) / "x.osm.pbf"
            pbf.write_bytes(_pb_file([nodes, ways, table + _pb(2, relation)]))
            self.assertEqual(osm_pbf.header_timestamp(pbf), 1765000000)
            tiles = osm_pbf.tile_grid(53.9, 21.9, 54.4, 22.9, 0.5)
            writer = osm_pbf.TileWriter(Path(tmp) / "lines", tiles, 0.5)
            counts = osm_pbf.extract_to_lines(pbf, writer, 1)
            writer.close()
            self.assertEqual(counts, {"nodes": 1, "ways": 1, "relations": 1})
            out = osm_pbf.merge_tiles(Path(tmp) / "lines", Path(tmp), tiles, 0.5, "test")
            self.assertEqual(len(out), len(tiles))
            answer = json.loads((Path(tmp) / "osm" / "bu1_54.0000_22.5000_0.5000.json").read_text(encoding="utf-8"))
            self.assertEqual([(e["type"], e["id"]) for e in answer["elements"]], [("node", 5), ("way", 100)])
            house = answer["elements"][1]
            self.assertEqual(house["tags"], {"building": "house"}, "only the tags the importer reads")
            self.assertEqual([(p["lat"], p["lon"]) for p in house["geometry"]], [coords[i] for i in (1, 2, 3, 4, 1)])
            self.assertEqual(answer["elements"][0]["tags"], {"man_made": "chimney", "height": "40"})
            block = json.loads((Path(tmp) / "osm" / "bu1_54.0000_22.0000_0.5000.json").read_text(encoding="utf-8"))
            rel = block["elements"][0]
            self.assertEqual((rel["type"], rel["id"], [m["role"] for m in rel["members"]]),
                             ("relation", 200, ["outer", "inner"]))  # fmt: skip
            self.assertEqual(len(rel["members"][1]["geometry"]), 5)
            first = (Path(tmp) / "osm" / "bu1_54.0000_22.5000_0.5000.json").read_bytes()
            osm_pbf.merge_tiles(Path(tmp) / "lines", Path(tmp), tiles, 0.5, "test")
            self.assertEqual((Path(tmp) / "osm" / "bu1_54.0000_22.5000_0.5000.json").read_bytes(), first)
            # The importer reads the tile like an Overpass answer.
            collector = buildings.BuildingCollector(lambda lat, lon: import_map.to_utm(lat, lon, 34),
                                                    buildings.read_tag_tables())  # fmt: skip
            collector.add(block)
            self.assertEqual([len(b["rings"]) for b in collector.build()["buildings"]], [2])


class OsmPbfTownAreasTest(unittest.TestCase):
    """tools/osm_pbf.py areas: the `ta1` tiles."""

    def test_areas_places_and_paths_become_tiles_and_nothing_else(self) -> None:
        words = ["", "amenity", "parking", "surface", "grass", "place", "town", "locality", "highway", "path", "footway",
                 "cycleway", "track", "bicycle", "designated", "area", "yes", "pedestrian", "landuse", "industrial",
                 "forest", "type", "multipolygon", "outer", "building", "name"]  # fmt: skip
        table = _pb(1, b"".join(_pb(1, t.encode()) for t in words))
        s = {t: k for k, t in enumerate(words)}
        coords = {1: (54.1, 22.6), 2: (54.1, 22.602), 3: (54.102, 22.602), 4: (54.102, 22.6), 5: (54.2, 22.7),
                  6: (54.21, 22.7)}  # fmt: skip
        ids = sorted(coords)
        kv: list = []
        for i in ids:
            kv += {5: [s["place"], s["town"]], 6: [s["place"], s["locality"]]}.get(i, []) + [0]
        dense = _pb(2, _pb(1, _pb_packed(ids, True)) + _pb(8, _pb_packed([round(coords[i][0] * 1e7) for i in ids], True))
                    + _pb(9, _pb_packed([round(coords[i][1] * 1e7) for i in ids], True)) + _pb(10, _pb_packed(kv)))
        ring = [1, 2, 3, 4, 1]

        def way(i: int, refs: list, **tags: str) -> bytes:
            return _pb(3, _pb(1, i) + _pb(2, _pb_packed([s[k] for k in tags])) + _pb(
                3, _pb_packed([s[v] for v in tags.values()])) + _pb(8, _pb_packed(refs, True)))  # fmt: skip

        ways = table + _pb(2, b"".join([
            way(10, ring, amenity="parking", surface="grass", name="name"), way(11, [1, 2], highway="cycleway"),
            way(12, [1, 2], highway="path", bicycle="designated"), way(13, [1, 2], highway="track"),
            way(14, ring, highway="pedestrian", area="yes"), way(15, ring, highway="pedestrian"),
            way(16, ring, landuse="forest"), way(17, ring, building="yes"), way(18, ring)]))  # fmt: skip
        relation = _pb(4, _pb(1, 200) + _pb(2, _pb_packed([s["type"], s["landuse"]]))
                       + _pb(3, _pb_packed([s["multipolygon"], s["industrial"]])) + _pb(8, _pb_packed([s["outer"]]))
                       + _pb(9, _pb_packed([18], True)) + _pb(10, _pb_packed([1])))  # fmt: skip
        with tempfile.TemporaryDirectory() as tmp:
            pbf = Path(tmp) / "x.osm.pbf"
            pbf.write_bytes(_pb_file([table + _pb(2, dense), ways, table + _pb(2, relation)]))
            tiles = osm_pbf.tile_grid(54.0, 22.5, 54.4, 22.9, 0.5)
            writer = osm_pbf.TileWriter(Path(tmp) / "lines", tiles, 0.5)
            osm_pbf.extract_to_lines(pbf, writer, 1, osm_pbf.TOWN_AREAS)
            writer.close()
            osm_pbf.merge_tiles(Path(tmp) / "lines", Path(tmp), tiles, 0.5, "test", osm_pbf.TOWN_AREAS)
            tile = json.loads((Path(tmp) / "osm/ta1_54.0000_22.5000_0.5000.json").read_text(encoding="utf-8"))
        self.assertEqual([(e["type"], e["id"]) for e in tile["elements"]],
                         [("node", 5), ("way", 10), ("way", 11), ("way", 12), ("way", 14), ("relation", 200)])  # fmt: skip
        self.assertEqual(tile["elements"][1]["tags"], {"amenity": "parking", "surface": "grass"}, "no names")


class TownFixture:
    """A synthetic layer of 2 x 2 chunks with a town (centre `TOWN`), a village and a large village, as a layer dump
    and `ta1` tiles. Positions are metres of the layer frame (x east, z south)."""

    TOWN, VILLAGE, LARGE = (4000.0, 4000.0), (10000.0, 3000.0), (10000.0, 8000.0)
    HEXES, COVER = (56, 48), (860, 640)
    SPLIT = (251, 249)  # the chunk border runs through the town, off the 16 cell block grid
    NW = (-133.0, -147.989)

    def __init__(self, folder: Path, areas: bool = True) -> None:
        self.folder, self.dump, self.cache = folder / "layer", folder / "dump", folder / "cache"
        for path in (self.folder, self.dump, self.cache / "osm"):
            path.mkdir(parents=True)
        self.layout = import_map.HexLayout(*self.HEXES, 250.0, 620000.0, 6000000.0)
        self.elements: list = []
        self.buildings: list = []
        self.cover = [bytearray(self.COVER[0]) for _ in range(self.COVER[1])]
        self._town()
        self._villages()
        if areas:
            self._areas()
        self._write()

    def disc(self, at: tuple, radius: float, code: int) -> None:
        c0, r0 = [int((v - o - radius) // 16) for v, o in zip(at, self.NW)]
        for r in range(max(0, r0), min(self.COVER[1], r0 + int(radius // 8) + 2)):
            for c in range(max(0, c0), min(self.COVER[0], c0 + int(radius // 8) + 2)):
                x, z = self.NW[0] + 16 * c + 8, self.NW[1] + 16 * r + 8
                if math.hypot(x - at[0], z - at[1]) <= radius:
                    self.cover[r][c] = code

    def house(self, x: float, z: float, w: float, h: float, kind: int = 0, levels: int = 0) -> None:
        x0, x1, z0, z1 = [int(round(10 * v)) for v in (x - w / 2, x + w / 2, z - h / 2, z + h / 2)]
        self.buildings.append({"id": (len(self.buildings) + 1) * 1024, "type": kind, "flags": 0, "levels": levels,
                               "height_dm": 0, "material": 0, "roof_shape": 0, "roof_material": 0, "roof_colour": 0,
                               "rings": [[(x0, z0), (x0, z1), (x1, z1), (x1, z0)]]})  # fmt: skip

    def _town(self) -> None:
        apartments = buildings.read_tag_tables()["types"]["apartments"]
        tx, tz = self.TOWN
        self.disc(self.TOWN, 1400.0, 3)
        for i in range(-43, 44):
            for j in range(-43, 44):
                x, z = i * 32.0, j * 32.0
                d = math.hypot(x, z)
                if d > 1390 or max(abs(x), abs(z)) < 50 or (z < -600 and abs(x) < 400) or (z > 600 and abs(x) < 400):
                    continue  # the square, the wasteland in the north, the works in the south
                if d <= 280:
                    self.house(tx + x, tz + z, 20, 20)
                elif d <= 720:
                    self.house(tx + x, tz + z, 17, 17)
                elif x > 0 and i % 2 == 0 and j % 2 == 0:
                    self.house(tx + x, tz + z, 50, 12, apartments, 5)
                elif x < 0:
                    self.house(tx + x, tz + z, 10, 10)
        self.house(tx, tz + 1000, 80, 40)
        self.disc((tx + 900, tz - 700), 60.0, 4)  # a wood
        self.disc((tx + 900, tz + 700), 60.0, 6)  # a pond

    def _villages(self) -> None:
        for at, radius in ((self.VILLAGE, 200.0), (self.LARGE, 340.0)):
            self.disc(at, radius, 3)
            for i in range(-3, 4):
                self.house(at[0] + 45 * i, at[1] + 20, 12, 9)
        # Two lonely farms without URBAN cover: two buildings are no settlement, three are.
        for x, n in ((7000.0, 2), (7600.0, 3)):
            for k in range(n):
                self.house(x + 20 * k, 6000.0, 10, 10)

    def way(self, way_id: int, points: list, **tags: str) -> None:
        geometry = []
        for x, z in points:
            lat, lon = import_map.from_utm(self.layout.origin_e + x, self.layout.origin_n - z, 34)
            geometry.append({"lat": lat, "lon": lon})
        self.elements.append({"type": "way", "id": way_id, "geometry": geometry,
                              "tags": {k.replace("__", ":"): v for k, v in tags.items()}})  # fmt: skip

    def box(self, way_id: int, at: tuple, w: float, h: float, **tags: str) -> None:
        x, z = at
        self.way(way_id, [(x - w / 2, z - h / 2), (x + w / 2, z - h / 2), (x + w / 2, z + h / 2), (x - w / 2, z + h / 2),
                          (x - w / 2, z - h / 2)], **tags)  # fmt: skip

    def _areas(self) -> None:
        tx, tz = self.TOWN
        self.box(1, self.TOWN, 90, 90, place="square")
        self.box(2, (tx, tz + 1000), 800, 700, landuse="industrial")
        self.box(3, (tx - 900, tz), 100, 100, leisure="park")
        self.box(4, (tx - 900, tz), 40, 40, amenity="parking")
        self.box(5, (tx - 900, tz + 30), 12, 12, amenity="parking", surface="grass")
        self.box(7, (tx - 700, tz + 300), 40, 40, landuse="construction")
        self.box(6, (tx - 700, tz + 300), 40, 40, leisure="pitch")
        self.box(8, (tx - 500, tz + 1000), 100, 100, landuse="allotments")
        self.disc((tx - 500, tz + 1000), 30.0, 2)  # farmland on the allotments
        self.disc((tx - 700, tz + 800), 40.0, 2)  # and with no polygon
        self.box(9, (tx + 900, tz - 700), 200, 200, leisure="park")  # the wood lies in it
        self.box(10, (self.VILLAGE[0], self.VILLAGE[1] - 100), 30, 30, amenity="parking")
        self.box(11, (tx + 500, tz), 60, 60, highway="pedestrian", area="yes")
        self.way(20, [(tx - 1100, tz - 100), (tx - 1100, tz + 100)], highway="path")
        self.way(21, [(tx - 1000, tz - 100), (tx - 1000, tz + 100)], highway="footway")
        self.way(22, [(tx - 1050, tz - 100), (tx - 1050, tz + 100)], highway="footway", surface="ground")
        self.way(23, [(tx - 1150, tz - 100), (tx - 1150, tz + 100)], highway="cycleway", surface="asphalt")
        self.way(24, [(tx - 1200, tz - 100), (tx - 1200, tz + 100)], highway="path", bicycle="designated", surface="asphalt")
        self.way(25, [(self.VILLAGE[0] - 150, self.VILLAGE[1] - 60), (self.VILLAGE[0] + 150, self.VILLAGE[1] - 60)],
                 highway="path")  # fmt: skip

    def _write(self) -> None:
        for k, (at, place) in enumerate(((self.TOWN, "town"), (self.VILLAGE, "village"), (self.LARGE, "village"))):
            lat, lon = import_map.from_utm(self.layout.origin_e + at[0], self.layout.origin_n - at[1], 34)
            self.elements.append({"type": "node", "id": 900 + k, "lat": lat, "lon": lon, "tags": {"place": place}})
        bbox = (21.9, 53.9, 23.9, 54.3)
        (self.folder / "layer.tres").write_text("\n".join([
            "[resource]", "width = %d" % self.HEXES[0], "height = %d" % self.HEXES[1], "chunk_size = 32",
            "hex_spacing_m = 250.0", 'crs = "EPSG:32634"', "origin_easting = 620000.0", "origin_northing = 6000000.0",
            "bbox_wgs84 = PackedFloat64Array(%s, %s, %s, %s)" % bbox, "land_cover_cell_m = 16.0",
            "land_cover_width = %d" % self.COVER[0], "land_cover_height = %d" % self.COVER[1],
            "land_cover_origin_easting = 619875.000", "land_cover_origin_northing = 6000139.989", ""]))  # fmt: skip
        for tile in import_map.osm_tiles(bbox[1], bbox[0], bbox[3], bbox[2], 2.0):
            town.tile_path(self.cache, *tile, 2.0).write_text(json.dumps({"elements": self.elements}), encoding="utf-8")
        index = []
        columns, rows = (0, self.SPLIT[0], self.COVER[0]), (0, self.SPLIT[1], self.COVER[1])
        for cy in range(2):
            for cx in range(2):
                c0, c1, r0, r1 = columns[cx], columns[cx + 1], rows[cy], rows[cy + 1]
                index.append("%d %d %d %d %d %d" % (cx, cy, c0, r0, c1 - c0, r1 - r0))
                name = "chunk_%d_%d" % (cx, cy)
                cells = b"".join(bytes(row[c0:c1]) for row in self.cover[r0:r1])
                (self.dump / (name + ".cover")).write_bytes(zlib.compress(cells))
                x0, x1, z0, z1 = [10 * (self.NW[k // 2] + 16 * v) for k, v in enumerate((c0, c1, r0, r1))]
                mine = [b for b in self.buildings if any(x0 <= x < x1 and z0 <= z < z1 for x, z in b["rings"][0])]
                (self.dump / (name + ".buildings")).write_bytes(buildings.pack_buildings(mine))
                (self.dump / (name + ".roads")).write_bytes(struct.pack("<2q", 21, 23))
        (self.dump / "index.txt").write_text("\n".join(index) + "\n", encoding="utf-8")

    def run(self, *more: str) -> str:
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            import_map.run(["--profile=layer", "--town-ground-only", "--name=x", "--offline", "--jobs=1", "--tile-deg=2",
                            "--out=%s" % self.folder, "--cache=%s" % self.cache, "--layer-dump=%s" % self.dump, *more])
        return out.getvalue()


class TownGroundTest(unittest.TestCase):
    """`--town-ground-only` (TASK-274a, ADR 0048) on `TownFixture`."""

    dir: Path
    fixture: TownFixture
    text: str
    chunks: dict

    @classmethod
    def setUpClass(cls) -> None:
        cls.dir = Path(tempfile.mkdtemp())
        cls.fixture = TownFixture(cls.dir / "a")
        cls.text = cls.fixture.run()
        cls.chunks = cls._load(cls.fixture)
        cls.cells = list(cls._cells(cls.chunks))
        bare = TownFixture(cls.dir / "b", areas=False)
        bare.run()
        cls.bare_cells = list(cls._cells(cls._load(bare)))

    @classmethod
    def tearDownClass(cls) -> None:
        shutil.rmtree(cls.dir, ignore_errors=True)

    @staticmethod
    def _load(fixture: TownFixture) -> dict:
        out = {}
        for path in sorted(fixture.folder.glob("town_*.tres")):
            text = path.read_text(encoding="utf-8")
            blob = {name: base64.b64decode(value) for name, value in
                    re.findall(r'^(raster|areas) = PackedByteArray\("(.*)"\)$', text, re.M)}  # fmt: skip
            cycle = re.search(r"^cycle_way_ids = PackedInt64Array\((.*)\)$", text, re.M)
            kinds = re.search(r"^settlement_kinds = PackedByteArray\((.*)\)$", text, re.M)
            out[path.name] = {"blocks": town.unpack_raster(blob["raster"]) if "raster" in blob else {},
                              "areas": town.unpack_areas(blob["areas"]) if "areas" in blob else [],
                              "cycle": [int(v) for v in cycle.group(1).split(",")] if cycle else [],
                              "settlements": [int(v) for v in kinds.group(1).split(",")] if kinds else []}  # fmt: skip
        return out

    def _at(self, x: float, z: float, chunks: Optional[dict] = None) -> tuple:
        """(zone, class) of a point of the layer frame, (0, 0) off the settlements."""
        i, j = int((x - TownFixture.NW[0]) // 4), int((z - TownFixture.NW[1]) // 4)
        found = [c["blocks"][(i >> 6, j >> 6)] for c in (chunks or self.chunks).values() if (i >> 6, j >> 6) in c["blocks"]]
        self.assertLessEqual(len(found), 1, "a block is in one chunk")
        if not found:
            return 0, 0
        classes, zones = found[0]
        return zones[8 * ((j & 63) >> 3) + ((i & 63) >> 3)], classes[64 * (j & 63) + (i & 63)]

    def _town(self, dx: float, dz: float) -> tuple:
        return self._at(TownFixture.TOWN[0] + dx, TownFixture.TOWN[1] + dz)

    @staticmethod
    def _cells(chunks: dict) -> Iterator[tuple]:
        """(x, z of the cell centre, zone, class) where either is set."""
        for chunk in chunks.values():
            for (bx, by), (classes, zones) in chunk["blocks"].items():
                for j, i in ((j, i) for j in range(64) for i in range(64)):
                    if zones[8 * (j >> 3) + (i >> 3)] or classes[64 * j + i]:
                        yield (TownFixture.NW[0] + 256 * bx + 4 * i + 2, TownFixture.NW[1] + 256 * by + 4 * j + 2,
                               zones[8 * (j >> 3) + (i >> 3)], classes[64 * j + i])  # fmt: skip

    def test_every_zone_is_where_it_belongs(self) -> None:
        self.assertEqual(self._town(0, 0), (town.OLD_TOWN, town.SETTS), "the square itself")
        self.assertEqual(self._town(150, 0)[0], town.OLD_TOWN)
        self.assertEqual(self._town(-500, 0)[0], town.INNER)
        self.assertEqual(self._town(1000, 0)[0], town.ESTATE)
        self.assertEqual(self._town(-1000, 0)[0], town.HOUSES, "the same distance from the centre")
        self.assertEqual(self._town(0, 1000)[0], town.OUTSKIRTS)
        self.assertEqual(self._town(0, -1000)[0], town.WASTE)
        self.assertEqual(self._at(10000, 3000)[0], town.VILLAGE)
        self.assertEqual(self._at(10000, 8000)[0], town.LARGE_VILLAGE)

    def test_a_village_has_one_zone(self) -> None:
        for at, zone in ((TownFixture.VILLAGE, town.VILLAGE), (TownFixture.LARGE, town.LARGE_VILLAGE)):
            near = {z for x, y, z, _ in self.cells if math.hypot(x - at[0], y - at[1]) <= 700}
            self.assertEqual(near - {0}, {zone})

    def test_a_place_node_finds_its_settlement_past_a_lonely_farm(self) -> None:
        found = town.Settlements([bytes([1] * 6 + [0, 1, 0, 0, 0, 0, 0, 0, 1, 0, 1, 1])])
        big, east = found.runs[0][0][2], found.runs[0][3][2]
        self.assertEqual(found.nearest(9, 0, 15, {big: {}}), big, "over the farm in column 7")
        self.assertEqual(found.nearest(9, 0, 15, {east: {}}), east, "over the farm in column 14")
        self.assertEqual(found.nearest(9, 0, 15, {big: {}, east: {}}), big, "the nearer one")
        self.assertIsNone(found.nearest(9, 0, 3, {big: {}}), "out of reach")

    def test_settlement_rows_and_lonely_farms(self) -> None:
        rows = sorted(k for c in self.chunks.values() for k in c["settlements"])
        self.assertEqual(rows, [town.KIND_VILLAGE, town.KIND_VILLAGE, town.KIND_LARGE_VILLAGE, town.KIND_TOWN])
        self.assertEqual(self._at(7000, 6000), (0, 0), "two buildings")
        self.assertEqual(self._at(7600, 6000)[0], town.VILLAGE, "three buildings")

    def test_two_runs_and_any_number_of_processes_give_the_same_bytes(self) -> None:
        first = {p.name: p.read_bytes() for p in self.fixture.folder.iterdir()}
        self.fixture.run("--jobs=3")
        self.assertEqual({p.name: p.read_bytes() for p in self.fixture.folder.iterdir()}, first)

    def test_a_missing_tile_fails_with_its_name(self) -> None:
        with tempfile.TemporaryDirectory() as empty:
            with self.assertRaisesRegex(SystemExit, "ta1_52.0000_20.0000_2.0000.json"):
                self.fixture.run("--cache=%s" % empty)

    def test_cycle_paths_and_their_share_in_the_roads(self) -> None:
        self.assertEqual({i for c in self.chunks.values() for i in c["cycle"]}, {23, 24})
        self.assertIn("cycle paths: 2 ways, 1 (50.0 %) not in the committed roads", self.text)

    def test_a_village_is_grass_with_a_few_bare_patches_at_the_houses(self) -> None:
        houses = [b["rings"][0] for b in self.fixture.buildings if b["rings"][0][0][0] > 65000]
        seen = set()
        for x, z, zone, ground in self.cells:
            if zone not in (town.VILLAGE, town.LARGE_VILLAGE):
                continue
            if abs(x - 10000) <= 15 and abs(z - 2900) <= 15:
                self.assertEqual(ground, town.ASPHALT, "the car park")
                continue
            self.assertNotIn(ground, (town.SETTS, town.SLABS, town.ASPHALT))
            near = min(math.hypot(max(r[0][0] / 10 - x, x - r[2][0] / 10, 0), max(r[0][1] / 10 - z, z - r[2][1] / 10, 0))
                       for r in houses)  # fmt: skip
            path = abs(z - 2940) <= 4 and abs(x - 10000) <= 156
            seen.add(ground)
            if ground in (town.GRAVEL, town.TRODDEN) and not path:
                self.assertLessEqual(near, 8.0)
        self.assertEqual(seen, {town.GRAVEL, town.TRODDEN, town.LAWN})

    def test_the_hard_share_falls_outwards(self) -> None:
        counts: dict = {}
        for _, _, zone, ground in self.bare_cells:
            hard = counts.setdefault(zone, [0, 0])
            hard[0] += town.SETTS <= ground <= town.GRAVEL
            hard[1] += 1
        share = [counts[z][0] / counts[z][1] for z in (town.OLD_TOWN, town.INNER, town.ESTATE, town.HOUSES)]
        self.assertTrue(share[0] > share[1] > share[2] > share[3] > 0.0, str(share))
        self.assertEqual(counts[town.WASTE][0], 0)

    def test_the_smallest_polygon_wins_and_beats_the_zone(self) -> None:
        self.assertEqual(self._town(-860, 40)[1], town.LAWN, "the park")
        self.assertEqual(self._town(-900, 0)[1], town.ASPHALT, "the car park in it")
        self.assertEqual(self._town(-900, 30)[1], town.LAWN, "a grass car park")
        self.assertEqual(self._town(-700, 300)[1], town.LAWN, "equal areas: the lower id, the pitch")
        self.assertEqual(self._town(500, 0)[1], town.SLABS, "a pedestrian area")

    def test_trodden_earth_only_on_unpaved_paths(self) -> None:
        tx, tz = TownFixture.TOWN
        self.assertEqual(self._town(-1100, 5)[1], town.TRODDEN, "a path without a surface")
        self.assertEqual(self._town(-1050, 16)[1], town.TRODDEN, "a footway on the ground")
        self.assertEqual(self._town(-1050, 1)[1], town.SLABS, "but not over the slabs of a house")
        for x, z, zone, ground in self.cells:
            if ground == town.TRODDEN and zone not in (town.VILLAGE, town.LARGE_VILLAGE):
                self.assertTrue(min(abs(x - tx + 1100), abs(x - tx + 1050)) <= 2.1 and abs(z - tz) <= 102.1, (x - tx, z - tz))

    def test_land_cover_limits_the_ground(self) -> None:
        self.assertEqual(self._town(-500, 1000)[1], town.ROUGH, "allotments on farmland")
        self.assertEqual(self._town(-700, 800), (town.HOUSES, 0), "farmland without a polygon")
        self.assertEqual(self._town(900, -700)[1], 0, "a wood, even in a park")
        self.assertEqual(self._town(900, 700)[1], 0, "a pond")

    def test_no_open_town_cell_is_without_a_ground(self) -> None:
        for x, z, zone, ground in self.cells:
            if zone and not ground:
                code = self.fixture.cover[int((z - TownFixture.NW[1]) // 16)][int((x - TownFixture.NW[0]) // 16)]
                self.assertNotIn(code, town.COVER_OPEN + (town.COVER_URBAN,))
            self.assertTrue(zone or not ground, "ground only in a settlement")

    def test_the_polygons_are_kept_with_kind_and_surface(self) -> None:
        rules = town.read_rules()
        found = {a["id"] // 1024: a for c in self.chunks.values() for a in c["areas"]}
        self.assertEqual(sorted(found), list(range(1, 12)))
        self.assertEqual(rules.area_tags[found[2]["kind"]], "landuse=industrial", "also the areas that only feed zones")
        self.assertEqual((found[5]["kind"], rules.surfaces[found[5]["surface"]].split("|")[0]), (1, "grass"))
        self.assertLess(buildings.signed_area_dm(found[3]["rings"][0]), 0.0)

    def test_the_picture_shows_both_halves(self) -> None:
        png = self.dir / "town.png"
        import_map.run(["--profile=layer", "--name=x", "--out=%s" % self.fixture.folder, "--layer-dump=%s" % self.fixture.dump,
                        "--town-ground-png=%s" % png, "--size=1000x800",
                        "--center=%f,%f" % import_map.from_utm(624000.0, 5996000.0, 34)])  # fmt: skip
        self.assertEqual(struct.unpack(">II", png.read_bytes()[16:24]), (2 * 1000 + 16, 800 + 40))


class TownPackTest(unittest.TestCase):
    """The packed formats of `TownData`; tests/unit/test_town_ground.gd reads the same bytes."""

    AREAS = [
        {"id": 1024, "kind": 1, "surface": 8, "rings": [[(0, 0), (0, 125), (125, 0)]]},
        {"id": (1 << 40) + 256, "kind": 23, "surface": 0,
         "rings": [[(0, 0), (0, 1000), (1000, 1000), (1000, 0)], [(200, 200), (300, 300), (300, 200)]]},
    ]  # fmt: skip

    @staticmethod
    def raster() -> dict:
        classes, zones = bytearray([5]) * 4096, bytearray([4]) * 64
        classes[65], zones[8] = 3, 5
        return {(-1, 9): (bytes(classes), bytes(zones))}

    def test_round_trip(self) -> None:
        self.assertEqual(town.unpack_areas(town.pack_areas(self.AREAS)), self.AREAS)
        self.assertEqual(town.unpack_raster(town.pack_raster(self.raster())), self.raster())

    def test_the_game_test_reads_the_same_bytes(self) -> None:
        text = (Path(__file__).parent.parent / "tests/unit/test_town_ground.gd").read_text(encoding="utf-8")
        for name, packed in (("AREAS", town.pack_areas(self.AREAS)), ("RASTER", town.pack_raster(self.raster()))):
            body = re.search(r'const %s := \(?([^)]*?)\)?\n(?:const|\n)' % name, text).group(1)
            self.assertEqual("".join(re.findall(r'"([^"]*)"', body)), base64.b64encode(packed).decode("ascii"))


class RailClassTest(unittest.TestCase):
    """`import_map_rail.classify` (TASK-219a): OSM tags -> class and flags."""

    def _class(self, **tags: str) -> int:
        return rail.style_class(rail.style_byte(*rail.classify(tags)))

    def test_classes_follow_the_table(self) -> None:
        self.assertEqual(self._class(railway="rail"), 1)
        self.assertEqual(self._class(railway="rail", usage="main"), 1)
        self.assertEqual(self._class(railway="rail", usage="branch"), 1)
        for usage in ("industrial", "military", "tourism"):
            self.assertEqual(self._class(railway="rail", usage=usage), 2, usage)
        for tags in ({"railway": "siding"}, {"railway": "yard"}, {"railway": "spur"},
                     {"railway": "rail", "service": "siding"}):  # fmt: skip
            self.assertEqual(self._class(**tags), 3, str(tags))
        self.assertEqual(self._class(railway="light_rail"), 4)
        self.assertEqual(self._class(railway="tram"), 4)
        self.assertEqual(self._class(railway="narrow_gauge"), 5)
        self.assertEqual(self._class(railway="abandoned"), 7)
        self.assertEqual(self._class(railway="disused"), 7)

    def test_unknown_proposed_and_construction_are_ignored(self) -> None:
        for value in ("proposed", "construction", "platform", "subway", "funicular", "station", ""):
            self.assertIsNone(rail.classify({"railway": value}), value)
        self.assertIsNone(rail.classify({"highway": "residential"}))
        self.assertIsNone(rail.classify({"railway": "rail", "area": "yes"}))

    def test_flags(self) -> None:
        def flags(**tags: str) -> int:
            return rail.classify(dict(railway="rail", **tags))[1]

        self.assertEqual(flags(), 0)
        self.assertEqual(flags(electrified="contact_line"), rail.FLAG_ELECTRIFIED)
        self.assertEqual(flags(electrified="no"), 0)
        self.assertEqual(flags(tracks="2"), rail.FLAG_DOUBLE)
        self.assertEqual(flags(tracks="junk"), 0)
        shift = rail.STRUCTURE_SHIFT
        self.assertEqual(flags(bridge="yes") >> shift, rail.STRUCTURE_BRIDGE)
        self.assertEqual(flags(tunnel="yes") >> shift, rail.STRUCTURE_TUNNEL)
        self.assertEqual(flags(embankment="yes") >> shift, rail.STRUCTURE_EARTHWORK)
        self.assertEqual(flags(cutting="yes") >> shift, rail.STRUCTURE_EARTHWORK)
        self.assertEqual(flags(bridge="yes", tunnel="yes") >> shift, rail.STRUCTURE_BRIDGE, "mutually exclusive")
        self.assertEqual(flags(bridge="no") >> shift, 0)
        self.assertEqual(rail.classify({"railway": "abandoned", "electrified": "yes"})[1] & rail.FLAG_ELECTRIFIED, 0)

    def test_landuse_railway_still_paints_built_up(self) -> None:
        self.assertEqual(import_map.cover_class({"landuse": "railway"}), "U")
        self.assertEqual(import_map.cover_class({"landuse": "railway"}, import_map._OP_TAG_CLASSES), "U")


class RailBuildTest(unittest.TestCase):
    """`import_map_rail.build`: links, style, double tracks and points on a plain layout."""

    def setUp(self) -> None:
        self.layout = import_map.HexLayout(12, 8, 250.0, 600000.0, 6000000.0)

    def _build(self, ways: list, points: list = ()) -> dict:
        layout = self.layout
        return rail.build(layout, ways, list(points), lambda line: import_map.line_links(layout, line),
                          lambda links: import_map.store_links(layout, links, []))  # fmt: skip

    def _row(self, row: int, c0: int, c1: int, dn: float = 0.0) -> list:
        (e0, n0), (e1, n1) = self.layout.centre(c0, row), self.layout.centre(c1, row)
        return [(e0, n0 + dn), (e1, n1 + dn)]

    def test_a_line_gets_links_and_a_style_on_every_hex(self) -> None:
        out = self._build([(1, {"railway": "rail", "electrified": "yes"}, self._row(2, 1, 4))])
        self.assertEqual(out["links"][(2, 2)], (1 << 0) | (1 << 3))
        self.assertEqual(sorted(out["style"]), [(1, 2), (2, 2), (3, 2), (4, 2)])
        self.assertEqual(out["style"][(2, 2)], rail.style_byte(1, rail.FLAG_ELECTRIFIED))

    def test_best_class_wins_on_a_shared_hex(self) -> None:
        out = self._build([(1, {"railway": "siding"}, self._row(2, 1, 3)),
                           (2, {"railway": "rail"}, self._row(2, 2, 5))])  # fmt: skip
        self.assertEqual(rail.style_class(out["style"][(2, 2)]), 1)
        self.assertEqual(rail.style_class(out["style"][(1, 2)]), 3)
        dismantled = self._build([(1, {"railway": "abandoned"}, self._row(2, 1, 3)),
                                  (2, {"railway": "siding"}, self._row(2, 1, 3))])  # fmt: skip
        self.assertEqual(rail.style_class(dismantled["style"][(2, 2)]), 3)

    def test_two_close_parallel_ways_are_one_link_with_the_double_flag(self) -> None:
        near = self._build([(1, {"railway": "rail"}, self._row(2, 1, 4)),
                            (2, {"railway": "rail"}, self._row(2, 1, 4, dn=10.0))])  # fmt: skip
        single = self._build([(1, {"railway": "rail"}, self._row(2, 1, 4))])
        self.assertEqual(near["links"], single["links"])
        for tile in near["style"]:
            self.assertTrue(rail.style_flags(near["style"][tile]) & rail.FLAG_DOUBLE, str(tile))
        self.assertFalse(any(rail.style_flags(b) & rail.FLAG_DOUBLE for b in single["style"].values()))

    def test_far_apart_ways_are_two_separate_links(self) -> None:
        out = self._build([(1, {"railway": "rail"}, self._row(2, 1, 4)),
                           (2, {"railway": "rail"}, self._row(4, 1, 4))])  # fmt: skip
        self.assertIn((2, 2), out["links"])
        self.assertIn((2, 4), out["links"])
        self.assertFalse(any(rail.style_flags(b) & rail.FLAG_DOUBLE for b in out["style"].values()))
        wide = self._build([(1, {"railway": "rail"}, self._row(2, 1, 4)),
                            (2, {"railway": "rail"}, self._row(2, 1, 4, dn=40.0))])  # fmt: skip
        self.assertFalse(any(rail.style_flags(b) & rail.FLAG_DOUBLE for b in wide["style"].values()), "40 m apart")

    def test_a_siding_next_to_the_main_line_is_not_a_double_track(self) -> None:
        out = self._build([(1, {"railway": "rail"}, self._row(2, 1, 4)),
                           (2, {"railway": "siding"}, self._row(2, 1, 4, dn=8.0))])  # fmt: skip
        self.assertFalse(any(rail.style_flags(b) & rail.FLAG_DOUBLE for b in out["style"].values()))

    def test_points_keep_kind_name_and_drop_far_nodes(self) -> None:
        e, n = self.layout.centre(2, 2)
        way = (1, {"railway": "rail"}, self._row(2, 1, 4))
        points = [(30, rail.KIND_CROSSING, "", e + 60.0, n + 40.0),
                  (10, rail.KIND_STATION, "Suwalki", e, n + 90.0),
                  (20, rail.KIND_HALT, "Far", e, n + 400.0)]  # fmt: skip
        out = self._build([way], points)
        self.assertEqual([(p["kind"], p["name"]) for p in out["points"]],
                         [(rail.KIND_STATION, "Suwalki"), (rail.KIND_CROSSING, "")])  # fmt: skip
        self.assertAlmostEqual(out["points"][0]["x"], e - self.layout.origin_e, places=3)
        self.assertAlmostEqual(out["points"][0]["z"], self.layout.origin_n - (n + 90.0), places=3)

    def test_points_off_the_map_are_dropped(self) -> None:
        way = (1, {"railway": "rail"}, self._row(2, 9, 14))
        inside, outside = self.layout.centre(10, 2), self.layout.centre(13, 2)
        points = [(1, rail.KIND_STATION, "In", inside[0], inside[1] + 20.0),
                  (2, rail.KIND_STATION, "Out", outside[0], outside[1] + 20.0)]  # fmt: skip
        out = self._build([way], points)
        self.assertEqual([p["name"] for p in out["points"]], ["In"])

    def test_same_input_in_any_order_gives_identical_output(self) -> None:
        ways = [(1, {"railway": "rail"}, self._row(2, 1, 4)), (2, {"railway": "rail", "bridge": "yes"},
                                                              self._row(2, 1, 4, dn=9.0)),
                (3, {"railway": "tram"}, self._row(5, 2, 6))]  # fmt: skip
        e, n = self.layout.centre(2, 2)
        points = [(1, rail.KIND_HALT, "B", e, n), (2, rail.KIND_STATION, "A", e + 10.0, n)]
        first = self._build(ways, points)
        self.assertEqual(first, self._build(ways, points))
        self.assertEqual(first, self._build(list(reversed(ways)), list(reversed(points))))

    def test_water_hexes_keep_no_rail(self) -> None:
        layout = self.layout
        out = rail.build(layout, [(1, {"railway": "rail"}, self._row(2, 1, 4))], [],
                         lambda line: import_map.line_links(layout, line),
                         lambda links: import_map.store_links(layout, links, [(3, 2)]))  # fmt: skip
        self.assertNotIn((3, 2), out["links"])
        self.assertNotIn((3, 2), out["style"])


class RailImportTest(unittest.TestCase):
    """The rail tiles reach the map file and the layer chunks (TASK-219a)."""

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _answer(self) -> Path:
        # Sample map centre 54.2 N 22.9 E: a line due east through the centre, a station on it.
        nodes = [{"type": "node", "id": 100 + k, "lat": 54.2, "lon": 22.88 + 0.01 * k} for k in range(5)]
        nodes.append({"type": "node", "id": 200, "lat": 54.2002, "lon": 22.9, "tags": {"railway": "station",
                                                                                      "name": "Test"}})
        way = {"type": "way", "id": 1, "nodes": [100 + k for k in range(5)],
               "tags": {"railway": "rail", "electrified": "yes"}}  # fmt: skip
        path = self.dir / "rail.json"
        path.write_text(json.dumps({"elements": nodes + [way]}), encoding="utf-8")
        return path

    def _import(self, name: str, *extra: str) -> str:
        out = self.dir / name
        import_map.run(SAMPLE_ARGS + ["--offline", "--dem=%s" % DEM_FIXTURE, "--osm=%s" % OSM_FIXTURE,
                                      "--out=%s" % out, *extra])  # fmt: skip
        return out.read_text(encoding="utf-8")

    def test_without_rail_the_map_has_no_rail_fields(self) -> None:
        self.assertNotIn("rail_", self._import("a.tres"))

    def test_map_rail_reads_a_tile_answer(self) -> None:
        layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
        data = import_map.map_rail(layout, 34, [self._answer()], [])
        self.assertTrue(data["links"])
        self.assertTrue(all(rail.style_class(b) == 1 and rail.style_flags(b) & 1 for b in data["style"].values()))
        self.assertEqual([p["name"] for p in data["points"]], ["Test"])

    def test_write_tres_stores_rail_rows_style_and_points(self) -> None:
        layout = import_map.HexLayout.centred(6, 5, 250.0, *import_map.to_utm(54.2, 22.9, 34))
        data = import_map.map_rail(layout, 34, [self._answer()], [])
        tiles = {(c, r): {"terrain": "plains", "cover": ".", "metres": 0.0, "elevation": 0.0, "rail":
                          data["links"].get((c, r), 0), "rail_style": data["style"].get((c, r), 0)}
                 for r in range(5) for c in range(6)}  # fmt: skip
        out = self.dir / "m.tres"
        import_map.write_tres(out, "m", "M", layout, 34, {"tiles": tiles, "reference_m": 0.0, "vertical_scale": 1.0,
                                                          "rail": data}, (0, 0, 0, 0))  # fmt: skip
        text = out.read_text(encoding="utf-8")
        for key in ("rail_rows = ", "rail_style = PackedByteArray(", 'rail_point_names = PackedStringArray("Test")',
                    "rail_point_kinds = PackedInt32Array(1)"):  # fmt: skip
            self.assertIn(key, text)

    def test_chunk_lines_hold_only_the_points_of_the_chunk(self) -> None:
        layout = import_map.HexLayout(32, 8, 250.0, 600000.0, 6000000.0)
        points = [{"kind": 1, "name": "W", "x": 0.0, "z": 0.0}, {"kind": 2, "name": "E", "x": 250.0 * 20, "z": 0.0}]
        west = import_map.rail_chunk_lines(layout, points, 0, 0, 16, 8)
        east = import_map.rail_chunk_lines(layout, points, 16, 0, 16, 8)
        self.assertIn('("W")', "".join(west))
        self.assertIn('("E")', "".join(east))
        self.assertEqual(import_map.rail_chunk_lines(layout, points[:1], 16, 0, 16, 8), [])


def _rail_osm(ways: dict, tags: dict) -> dict:
    """An Overpass answer from {way id: [(node id, x, z), ...]}; lat / lon hold z / x in metres."""
    nodes = {n: (x, z) for line in ways.values() for n, x, z in line}
    return {"elements": [{"type": "node", "id": n, "lat": z, "lon": x} for n, (x, z) in nodes.items()] + [
        {"type": "way", "id": i, "nodes": [n for n, _, _ in line], "tags": dict({"railway": "rail"}, **tags.get(i, {}))}
        for i, line in ways.items()]}  # fmt: skip


RAIL_BODY_CRC = 3818907742


class RailLinesTest(unittest.TestCase):
    """`import_map_rail_lines` (TASK-305): OSM ways -> lines with class, track count and flags."""

    def _runs(self, ways: dict, tags: dict = {}, **kwargs: object) -> list:
        collector = rail_lines.RailCollector(lambda z, x: (x, z))
        collector.add(_rail_osm(ways, tags))
        return collector.build(**kwargs)["runs"]

    @staticmethod
    def _curve(first: int, offset: float, count: int = 60, radius: float = 600.0) -> list:
        """A track `offset` metres outside an arc of `radius`, a node every ~20 m."""
        return [(first + k, (radius + offset) * math.sin(k / 30.0), (radius + offset) * math.cos(k / 30.0))
                for k in range(count)]  # fmt: skip

    def test_ways_of_one_track_are_one_line_with_a_run_per_attribute(self) -> None:
        runs = self._runs({7: [(1, 0, 0), (2, 100, 0)], 5: [(2, 100, 0), (3, 130, 0)], 9: [(3, 130, 0), (4, 400, 0)]},
                          {5: {"bridge": "yes", "layer": "1"}})  # fmt: skip
        self.assertEqual({r["id"] for r in runs}, {5 * rail_lines.ID_PARTS})
        self.assertEqual([r["start"] for r in runs], [0, 1, 2])
        self.assertEqual([r["flags"] for r in runs], [0, rail_lines.FLAG_BRIDGE, 0])
        self.assertEqual([r["layer"] for r in runs], [0, 1, 0])
        self.assertEqual(sorted(runs[1]["points"]), [(100.0, 0.0), (130.0, 0.0)], "the bridge ends where OSM has it")

    def test_a_turnout_ends_on_the_through_track(self) -> None:
        runs = self._runs({1: [(1, 0, 0), (2, 100, 0), (3, 200, 0)], 2: [(2, 100, 0), (4, 200, 12)]},
                          {2: {"service": "siding"}})  # fmt: skip
        self.assertEqual(len(runs), 2)
        self.assertIn((100.0, 0.0), runs[0]["points"], "the turnout's vertex survives the simplification")
        self.assertIn((100.0, 0.0), (runs[1]["points"][0], runs[1]["points"][-1]))
        self.assertEqual((runs[0]["class"], runs[1]["class"]), (rail.CLASS_MAIN, rail.CLASS_SIDING))

    def test_two_parallel_main_tracks_are_one_double_line_in_the_middle(self) -> None:
        runs = self._runs({1: self._curve(1, 0.0), 2: self._curve(101, 4.6)[::-1]})
        double = [r for r in runs if r["tracks"] == 2]
        self.assertEqual(len(double), 1)
        self.assertGreater(roads_length(double), 0.95 * roads_length(runs))
        for x, z in double[0]["points"]:
            self.assertAlmostEqual(math.hypot(x, z), 602.3, delta=0.4)

    def test_a_double_track_that_parts_goes_on_as_two_lines_from_its_rails(self) -> None:
        a = [(k, 20.0 * k, 0.0) for k in range(40)]
        b = [(100 + k, 20.0 * k, 5.0 + max(0, k - 20) * 1.5) for k in range(40)]
        runs = self._runs({1: a, 2: b})
        double = [r for r in runs if r["tracks"] == 2]
        single = [r for r in runs if r["tracks"] == 1]
        self.assertEqual((len(double), len(single)), (1, 2))
        end = max(double[0]["points"])
        starts = sorted(min(r["points"]) for r in single)
        self.assertEqual([round(z - end[1], 1) for _, z in sorted(starts, key=lambda p: p[1])], [-2.1, 2.1])
        for x, _ in starts:
            self.assertAlmostEqual(x, end[0], delta=0.6)

    def test_tracks_that_do_not_pair(self) -> None:
        def tracks(gap: float, **tags: str) -> list:
            a = [(k, 20.0 * k, 0.0) for k in range(20)]
            b = [(100 + k, 20.0 * k, gap) for k in range(20)]
            return [r["tracks"] for r in self._runs({1: a, 2: b}, {2: tags})]

        self.assertEqual(tracks(4.5), [2])
        self.assertEqual(tracks(9.0), [1, 1], "beds of their own")
        self.assertEqual(tracks(4.5, service="siding"), [1, 1], "a siding stays its own track")
        self.assertEqual(self._runs({1: [(1, 0, 0), (2, 300, 0)]}, {1: {"tracks": "2"}})[0]["tracks"], 2)

    def test_a_crossover_under_the_double_bed_is_left_out(self) -> None:
        a = [(k, 20.0 * k, 0.0) for k in range(20)]
        b = [(100 + k, 20.0 * k, 4.5) for k in range(20)]
        runs = self._runs({1: a, 2: b, 3: [a[8], b[11]]}, {3: {"service": "crossover"}})
        self.assertEqual([r["tracks"] for r in runs], [2])

    def test_a_building_passage_is_no_tunnel(self) -> None:
        flags = [self._runs({1: [(1, 0, 0), (2, 50, 0)]}, {1: {"tunnel": v}})[0]["flags"]
                 for v in ("yes", "building_passage", "covered", "no")]  # fmt: skip
        self.assertEqual(flags, [rail_lines.FLAG_TUNNEL, rail_lines.FLAG_PASSAGE, rail_lines.FLAG_PASSAGE, 0])

    def test_the_drawn_tracks_stay_on_the_source_lines(self) -> None:
        ways = {1: self._curve(1, 0.0), 2: self._curve(101, 4.8), 3: self._curve(201, 11.0)}
        away = []
        for run in self._runs(ways, {3: {"service": "yard"}}):
            points = rail._densify(run["points"], 5.0)
            for p, q in zip(points, points[1:]):
                length = max(math.hypot(q[0] - p[0], q[1] - p[1]), 1e-9)
                for side in ((-2.1, 2.1) if run["tracks"] == 2 else (0.0,)):
                    at = (p[0] - (q[1] - p[1]) / length * side, p[1] + (q[0] - p[0]) / length * side)
                    away.append(min(rail._segment_distance(at, a[1:], b[1:]) for line in ways.values()
                                    for a, b in zip(line, line[1:])))  # fmt: skip
        away.sort()
        self.assertGreater(len(away), 400)
        self.assertLess(away[int(0.99 * len(away))], 1.0)

    def test_any_order_gives_the_same_runs(self) -> None:
        ways = {1: self._curve(1, 0.0), 2: self._curve(101, 4.6), 3: [(20, *self._curve(1, 0.0)[19][1:]), (300, 0, 0)]}
        osm = _rail_osm(ways, {3: {"service": "spur"}})
        results = []
        for elements in (osm["elements"], osm["elements"][::-1]):
            collector = rail_lines.RailCollector(lambda z, x: (x, z))
            half = len(elements) // 2
            for part in (elements, elements[:half]):  # tiles repeat ways
                nodes = [e for e in elements if e["type"] == "node"]
                collector.add({"elements": nodes + [e for e in part if e["type"] == "way"]})
            results.append(collector.build())
        self.assertEqual(results[0], results[1])

    def test_pack_round_trip_and_the_bytes_the_game_reads(self) -> None:
        runs = [{"id": 5 * 256 + 1, "start": 3, "points": [(100.0, -20.5), (130.5, 0.0)], "class": 1, "tracks": 2,
                 "flags": 9, "layer": -1},
                {"id": 1 << 40, "start": 0, "points": [(0.0, 0.0), (-7.5, 1.0), (9.9, 2.0)], "class": 7, "tracks": 1,
                 "flags": 0, "layer": 2}]  # fmt: skip
        data = rail_lines.pack_runs(runs)
        self.assertEqual(rail_lines.unpack_runs(data), runs)
        with self.assertRaises(ValueError):
            rail_lines.unpack_runs(b"RGZ1" + data[4:])
        # tests/unit/test_rail_geometry.gd reads the same body.
        self.assertEqual(zlib.crc32(zlib.decompress(data[8:])), RAIL_BODY_CRC)

    def test_the_spacing_is_the_one_drawn(self) -> None:
        text = (Path(__file__).parent.parent / "data/visuals/rail_styles.tres").read_text(encoding="utf-8")
        self.assertIn("track_spacing_m = %s\n" % rail_lines.TRACK_SPACING_M, text)


def roads_length(runs: list) -> float:
    return sum(math.hypot(b[0] - a[0], b[1] - a[1]) for r in runs for a, b in zip(r["points"], r["points"][1:]))


class RailLinesOnlyTest(unittest.TestCase):
    """`--rail-lines-only`: the lines of an existing layer, from the cache alone, nothing else touched."""

    LAYER = Path(__file__).parent.parent / "tests/fixtures/maps/sample_layer"

    def setUp(self) -> None:
        self.dir = Path(tempfile.mkdtemp())
        self.folder = self.dir / "layer"
        shutil.copytree(self.LAYER, self.folder)
        self.layout, _, bbox, _ = import_map.layer_layout((self.folder / "layer.tres").read_text(encoding="utf-8"))
        south, west, north, east = bbox
        cache = self.dir / "cache/osm"
        cache.mkdir(parents=True)
        lat = (south + north) / 2
        nodes = [{"type": "node", "id": k, "lat": lat, "lon": west - 0.05 + (east - west + 0.1) * k / 9} for k in range(10)]
        way = {"type": "way", "id": 1, "nodes": list(range(10)), "tags": {"railway": "rail"}}
        for tile in import_map.osm_tiles(south, west, north, east, import_map.OSM_TILE_DEG):
            path = import_map.rail_tile_path(self.dir / "cache", *tile, import_map.OSM_TILE_DEG)
            path.write_text(json.dumps({"elements": nodes + [way]}), encoding="utf-8")

    def tearDown(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)

    def _run(self) -> dict:
        import_map.run(["--profile=layer", "--rail-lines-only", "--name=x", "--offline", "--out=%s" % self.folder,
                        "--cache=%s" % (self.dir / "cache")])  # fmt: skip
        return {p.name: p.read_bytes() for p in self.folder.iterdir()}

    def test_it_writes_one_file_per_chunk_with_rail_and_is_reproducible(self) -> None:
        before = {p.name: p.read_bytes() for p in self.folder.iterdir()}
        after = self._run()
        made = sorted(set(after) - set(before))
        self.assertTrue(made and all(name.startswith("rails_") for name in made), str(made))
        self.assertEqual({n: after[n] for n in before}, before, "the layer itself is not touched")
        self.assertEqual(self._run(), after)

    def test_a_missing_tile_fails_offline(self) -> None:
        next((self.dir / "cache/osm").iterdir()).unlink()
        with self.assertRaises(SystemExit):
            self._run()

    def test_a_chunk_file_carries_the_lines_as_a_sub_resource(self) -> None:
        lines = ['[gd_resource type="Resource" script_class="TacticalChunk" load_steps=2 format=3]', "",
                 '[ext_resource type="Script" path="res://src/core/data/tactical_chunk.gd" id="1_chunk"]', "",
                 "[resource]", 'script = ExtResource("1_chunk")', ""]  # fmt: skip
        plain = list(lines)
        rail_lines.inject(lines, {"runs": []})
        self.assertEqual(lines, plain)
        rail_lines.inject(lines, {"runs": [{"id": 1, "start": 0, "points": [(0.0, 0.0), (9.0, 0.0)], "class": 1,
                                            "tracks": 1, "flags": 0, "layer": 0}]})  # fmt: skip
        self.assertIn("load_steps=4", lines[0])
        self.assertIn('rails = SubResource("rails_1")', lines)


if __name__ == "__main__":
    if "--make-fixtures" in sys.argv:
        make_fixtures()
    else:
        unittest.main()
