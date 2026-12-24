"""Town zones and ground classes of the tactical layer (TASK-274a, ADR 0048). Python 3.8, stdlib only.

What the ground of every settlement is, baked into the layer chunks as `TownData` (`town` of TacticalChunk):
- a class (`GROUNDS`) per 4 m cell and a zone (`ZONES`) per 32 m cell, in 256 m blocks that share the grid of the
  layer's land-cover raster (4 x 4 class cells per 16 m cover cell); only blocks with a settlement are stored, each in
  the chunk that holds its north-west cover cell;
- the town area polygons (kind, surface, rings simplified to 1 m), the OSM way ids of the cycle paths and one row per
  settlement (kind, centre, built-up hectares).
Look only: no game rule reads it. Every number is in data/map/town_ground.tres (`read_rules`).

Inputs: the committed chunks of the layer (cover and buildings, `tools/layer_dump.sh`) and the town area tiles
`<cache>/osm/ta1_<lat>_<lon>_<deg>.json` (`tools/osm_pbf.py areas`). Nothing is downloaded here.

Method (`bake`): per chunk the footprint area, the block-like footprint area, the URBAN cover and the land-use areas
are counted per 32 m cell (`scan_chunk`); built-up cells are joined to settlements over the whole layer
(`find_settlements`), which get their kind and centre from the `place` nodes, and every cell its zone (`zone_rows`);
then each chunk's classes are drawn row by row (`bake_chunk`): zone fill, strip around the footprints, area polygons
(the smallest wins, then the lower OSM id), trodden OSM footpaths on soft ground, and the land cover last (forest and
water always win). Rows are combined as big integers, one byte per cell. Chunks run in worker processes; the result
does not depend on their number or order. The only variation is `patch_hash`, an integer hash of the position.

Packed formats (little endian; `TownData` in GDScript reads them):
- raster: "TGZ1", uint32 segments, per segment int32 x, int32 y (2048 m squares), uint32 blocks, uint32 size; then the
  zlib segments: per block uint8 x, y in the segment, then all class planes (64 x 64, row 0 north), then all zone
  planes (8 x 8);
- areas: "TGA1", uint32 body size, zlib of uint32 areas, rings, points, int64 ids, uint8 kinds, uint8 surfaces,
  int32 rings per area, int32 points per ring, then x and z as int32 decimetres, each the step from the one before.
"""
from __future__ import annotations

import base64
import json
import math
import mmap
import re
import struct
import sys
import time
import zlib
from bisect import bisect_right
from multiprocessing import get_context
from pathlib import Path
from typing import Callable, Dict, Iterator, List, Optional, Sequence, Tuple

import import_map_buildings as buildings
import import_map_trees as trees

DmPoint = Tuple[int, int]
Key = Tuple[int, int]

TILE_VERSION = "ta1"
RULES_PATH = Path(__file__).resolve().parent.parent / "data" / "map" / "town_ground.tres"
PLACES = ("city", "town", "village", "hamlet")
LINE_HIGHWAYS = ("path", "footway", "cycleway")
UNDERGROUND_PARKING = ("underground", "multi-storey", "rooftop")
KEEP_KEYS = frozenset(("amenity", "leisure", "landuse", "natural", "place", "highway", "area", "surface", "bicycle",
                       "parking", "type"))  # fmt: skip

GROUNDS = ("none", "setts", "slabs", "asphalt", "gravel", "lawn", "rough grass", "scrub", "trodden")
SETTS, SLABS, ASPHALT, GRAVEL, LAWN, ROUGH, SCRUB, TRODDEN = range(1, 9)
SQUARE = 9  # inside the bake only: slabs, setts in the old town
ZONES = ("none", "old town", "inner city", "block estate", "houses", "outskirts", "wasteland", "village",
         "large village")  # fmt: skip
OLD_TOWN, INNER, ESTATE, HOUSES, OUTSKIRTS, WASTE, VILLAGE, LARGE_VILLAGE = range(1, 9)
KIND_VILLAGE, KIND_LARGE_VILLAGE, KIND_TOWN, KIND_CITY = range(1, 5)  # settlement rows

COVER_M, CELL_M, ZONE_M, BLOCK_M = 16.0, 4.0, 32.0, 256.0
BLOCK_COVER, BLOCK_CELLS, BLOCK_ZONES = 16, 64, 8  # per block side
SEGMENT_BLOCKS = 8
WINDOW = 2  # zone cells around a cell in the 160 m coverage window
WINDOW_CELLS = (2 * WINDOW + 1) ** 2 * 64
HECTARES = ZONE_M * ZONE_M / 1e4
SIMPLIFY_DM = 10.0
MIN_AREA_M2 = 16.0  # smaller polygons cover no 4 m cell
MARGIN_M = 16.0  # a building this close to a chunk's edge is also baked into its neighbour
COVER_OPEN, COVER_FOREST, COVER_WATER, COVER_URBAN = (0, 1, 8, 9), 4, 6, 3  # LandCover.Kind (import_map.LAND_COVER)
PACK_MAGIC, AREA_MAGIC = b"TGZ1", b"TGA1"
SCRIPT_PATH = "res://src/core/data/town_data.gd"

RESIDENTIAL_BIT, OUTSKIRTS_BIT, WASTE_BIT = 1, 2, 4
_OR = {b: bytes(v | b for v in range(256)) for b in (1, 2, 4)}
_IS = {v: bytes(255 if k == v else 0 for k in range(256)) for v in range(16)}
_HAS_BIT = {b: bytes(1 if v & b else 0 for v in range(256)) for b in (1, 2, 4)}
_NONZERO = bytes([0] + [255] * 255)
_IS_URBAN = bytes(1 if v == COVER_URBAN else 0 for v in range(256))
_OPEN_COVER = bytes(255 if v in COVER_OPEN + (COVER_URBAN,) else 0 for v in range(256))
_POLYGON_COVER = bytes(0 if v in (COVER_FOREST, COVER_WATER) else 255 for v in range(256))
_SOFT = bytes(255 if v in (LAWN, ROUGH, SCRUB) else 0 for v in range(256))
_RAISE = {k: bytes(max(v, k) for v in range(256)) for k in range(1, 16)}
_AT_LEAST = {k: bytes(255 if v >= k else 0 for v in range(256)) for k in range(1, 16)}


# ---------------------------------------------------------------------------------------------------------------
# Rules (data/map/town_ground.tres) and tags.


class Rules:
    """The fields of data/map/town_ground.tres as attributes, plus the lookup tables made from them."""

    def __init__(self, text: str) -> None:
        values = {}
        for match in re.finditer(r"^(\w+) = (.*)$", text.split("[resource]")[1], re.M):
            name, raw = match.groups()
            array = re.match(r"^Packed(\w+)Array\((.*)\)$", raw)
            if array and array.group(1) == "String":
                values[name] = re.findall(r'"([^"]*)"', array.group(2))
            elif array:
                values[name] = [int(v) for v in array.group(2).split(",") if v.strip()]
            elif name != "script":
                values[name] = float(raw) if "." in raw else int(raw)
        self.__dict__.update(values)
        self.kinds: List[Tuple[str, Dict[str, int]]] = []
        for index, entry in enumerate(self.area_tags):
            if index:
                key, names = entry.split("=")
                self.kinds.append((key, {name: index for name in names.split("|")}))
        self.surface_ids = {name: index for index, entry in enumerate(self.surfaces) if index for name in entry.split("|")}
        self.unpaved = {self.surface_ids[name] for name in self.unpaved_surfaces}
        self.squares = self.kind_set(self.square_tags)
        self.centres = self.kind_set(self.centre_tags)
        self.land_bits = {}
        for tags, bit in ((self.residential_tags, RESIDENTIAL_BIT), (self.outskirts_tags, OUTSKIRTS_BIT),
                          (self.wasteland_tags, WASTE_BIT)):  # fmt: skip
            for kind in self.kind_set(tags):
                self.land_bits[kind] = self.land_bits.get(kind, 0) | bit
        if len(self.area_classes) != len(self.area_tags) or len(self.surface_classes) != len(self.surfaces):
            raise ValueError("%s: tables differ in length" % RULES_PATH)
        # Strip widths, widest first: a cell's nearness code k means "within widths[k - 1] of a footprint".
        self.widths = sorted({m for m in self.apron_m if m > 0}, reverse=True)

    def kind_set(self, tags: Sequence[str]) -> set:
        return {values[tag.split("=")[1]] for tag in tags for key, values in self.kinds
                if key == tag.split("=")[0] and tag.split("=")[1] in values}  # fmt: skip

    def area_kind(self, tags: Dict[str, str]) -> int:
        """The first kind of `area_tags` the element matches, 0 for none."""
        if tags.get("amenity") == "parking" and tags.get("parking") in UNDERGROUND_PARKING:
            tags = {k: v for k, v in tags.items() if k != "amenity"}
        for key, values in self.kinds:
            kind = values.get(tags.get(key, ""), 0)
            if kind and (key != "highway" or tags.get("area") == "yes"):
                return kind
        return 0

    def surface(self, tags: Dict[str, str]) -> int:
        return self.surface_ids.get(buildings.normalise(tags.get("surface", "").split(";")[0]), 0)

    def area_ground(self, kind: int, surface: int) -> int:
        """The ground of an area polygon (`SQUARE`: slabs or setts); 0 when it only feeds the zones."""
        ground = self.area_classes[kind]
        if ground and surface:
            return self.surface_classes[surface]
        return SQUARE if ground and kind in self.squares else ground


def read_rules(path: Path = RULES_PATH) -> Rules:
    return Rules(path.read_text(encoding="utf-8"))


_TAG_RULES: Optional[Rules] = None


def wanted_element(element: str, tags: Dict[str, str]) -> bool:
    """Whether an element belongs in the `ta1` tiles (`osm_pbf.TOWN_AREAS`)."""
    global _TAG_RULES
    if element == "node":
        return tags.get("place") in PLACES
    if _TAG_RULES is None:
        _TAG_RULES = read_rules()
    if element == "relation":
        return tags.get("type") == "multipolygon" and _TAG_RULES.area_kind(tags) > 0
    return tags.get("highway") in LINE_HIGHWAYS or _TAG_RULES.area_kind(tags) > 0


def tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (TILE_VERSION, lat, lon, deg))


# ---------------------------------------------------------------------------------------------------------------
# Tiles -> features in the layer frame (decimetres, x east, z south of tile (0, 0)'s centre).


def _box(points: Sequence[DmPoint]) -> Tuple[int, int, int, int]:
    xs, zs = [p[0] for p in points], [p[1] for p in points]
    return min(xs), min(zs), max(xs), max(zs)


def read_tile(osm: dict, project: Callable[[float, float], Tuple[float, float]], rules: Rules) -> dict:
    """{"areas": [{id, kind, surface, rings, area2 (twice the area, dm2), box}], "lines": [{id, points, trodden, cycle,
    box}], "places": [(id, kind, x, z)]} of one `ta1` answer; `project(lat, lon)` gives local metres (x east, y
    north)."""
    out: dict = {"areas": [], "lines": [], "places": []}

    def snap(points: Sequence[Tuple[float, float]]) -> List[DmPoint]:
        return buildings._snap([project(lat, lon) for lat, lon in points])

    for el in osm.get("elements", []):
        tags = el.get("tags", {})
        if el["type"] == "node":
            if tags.get("place") in PLACES:
                x, z = snap([(el["lat"], el["lon"])])[0]
                out["places"].append((el["id"], PLACES.index(tags["place"]), x, z))
            continue
        kind = rules.area_kind(tags)
        if el["type"] == "way":
            points = buildings._geometry(el.get("geometry", []))
            if tags.get("highway") in LINE_HIGHWAYS and tags.get("area") != "yes":
                line = snap(points)
                if len(points) > 2 and points[0] == points[-1] and len(line) > 1:
                    line.append(line[0])
                if len(line) > 1:
                    out["lines"].append(_line(el["id"], tags, line, rules))
            if not kind or len(points) < 4 or points[0] != points[-1]:
                continue
            polygons, element = [[points[:-1]]], buildings.KIND_WAY
        else:
            if not kind or tags.get("type") != "multipolygon":
                continue
            lines = [buildings._geometry(m.get("geometry", [])) for m in el.get("members", [])
                     if m.get("role", "") in ("outer", "inner", "")]  # fmt: skip
            closed = buildings._assemble(lines)
            polygons, element = trees.group_rings(closed) if closed else [], buildings.KIND_RELATION
        for part, polygon in enumerate(polygons[: buildings.MAX_PARTS]):
            rings = [buildings.simplify_ring(snap(r), SIMPLIFY_DM) for r in polygon]
            if len(rings[0]) < 3:
                continue
            rings = [rings[0]] + sorted(r for r in rings[1:] if len(r) >= 3)
            area2 = [int(round(2 * buildings.signed_area_dm(r))) for r in rings]
            for k, twice in enumerate(area2):  # outer counter-clockwise seen north up, holes clockwise
                if (twice < 0) != (k == 0):
                    rings[k].reverse()
            total = abs(area2[0]) - sum(abs(a) for a in area2[1:])
            if total < 200 * MIN_AREA_M2:
                continue
            out["areas"].append({"id": el["id"] * 1024 + element * 256 + part, "kind": kind, "surface": rules.surface(tags),
                                 "rings": rings, "area2": total, "box": _box(rings[0])})  # fmt: skip
    return out


def _line(way_id: int, tags: Dict[str, str], points: List[DmPoint], rules: Rules) -> dict:
    highway, surface = tags["highway"], rules.surface(tags)
    trodden = highway in ("path", "footway") and (surface in rules.unpaved or (highway == "path" and "surface" not in tags))
    cycle = highway == "cycleway" or tags.get("bicycle") == "designated"
    return {"id": way_id, "points": points, "trodden": trodden, "cycle": cycle, "box": _box(points)}


# ---------------------------------------------------------------------------------------------------------------
# Grid.


class Grid:
    """The class, zone and block grids of a layer, on its land-cover raster. `x0`, `z0`: the north-west corner in
    metres of the layer frame. `chunks`: key -> its cover window (column, row, width, height)."""

    def __init__(self, x0: float, z0: float, cover_width: int, cover_height: int, chunks: Dict[Key, tuple]) -> None:
        self.x0, self.z0 = x0, z0
        self.cover_width, self.cover_height = cover_width, cover_height
        self.chunks = chunks
        self.columns = -(-cover_width // BLOCK_COVER) * BLOCK_ZONES  # zone cells
        self.rows = -(-cover_height // BLOCK_COVER) * BLOCK_ZONES

    def blocks(self, key: Key) -> Tuple[int, int, int, int]:
        """First and end block column and row the chunk stores."""
        c, r, w, h = self.chunks[key]
        return (-(-c // BLOCK_COVER), -(-r // BLOCK_COVER), -(-(c + w) // BLOCK_COVER), -(-(r + h) // BLOCK_COVER))

    def owner(self, x: float, z: float) -> Optional[Key]:
        """The chunk that stores the block of a point (metres)."""
        bx, by = int((x - self.x0) // BLOCK_M), int((z - self.z0) // BLOCK_M)
        for key in self.chunks:
            bx0, by0, bx1, by1 = self.blocks(key)
            if bx0 <= bx < bx1 and by0 <= by < by1:
                return key
        return None

    def zone_cell(self, x: float, z: float) -> Key:
        return int((x - self.x0) // ZONE_M), int((z - self.z0) // ZONE_M)

    def cell_centre(self, zx: int, zy: int) -> Tuple[float, float]:
        return self.x0 + (zx + 0.5) * ZONE_M, self.z0 + (zy + 0.5) * ZONE_M


class Window:
    """The class cells of one chunk (whole blocks)."""

    def __init__(self, grid: Grid, key: Key) -> None:
        self.bx0, self.by0, self.bx1, self.by1 = grid.blocks(key)
        self.columns = (self.bx1 - self.bx0) * BLOCK_CELLS
        self.rows = (self.by1 - self.by0) * BLOCK_CELLS
        self.zx0, self.zy0 = self.bx0 * BLOCK_ZONES, self.by0 * BLOCK_ZONES
        self.zone_columns, self.zone_rows = self.columns // 8, self.rows // 8
        self.x0 = grid.x0 + self.bx0 * BLOCK_M
        self.z0 = grid.z0 + self.by0 * BLOCK_M

    def raster(self) -> List[bytearray]:
        return [bytearray(self.columns) for _ in range(self.rows)]

    def touches(self, box: Tuple[int, int, int, int], margin_m: float = 0.0) -> bool:
        return (box[2] / 10.0 >= self.x0 - margin_m and box[0] / 10.0 <= self.x0 + self.columns * CELL_M + margin_m
                and box[3] / 10.0 >= self.z0 - margin_m
                and box[1] / 10.0 <= self.z0 + self.rows * CELL_M + margin_m)  # fmt: skip

    def spans(self, rings: Sequence[Sequence[DmPoint]]) -> Iterator[Tuple[int, int, int]]:
        """(row, first column, end column) of the cells whose centre lies inside the rings (even-odd)."""
        ox, oz, rows, columns = self.x0, self.z0, self.rows, self.columns
        crossings: Dict[int, List[float]] = {}
        for ring in rings:
            x1, z1 = ring[-1]
            u1, v1 = (x1 / 10.0 - ox) / CELL_M - 0.5, (z1 / 10.0 - oz) / CELL_M - 0.5
            for x2, z2 in ring:
                u2, v2 = (x2 / 10.0 - ox) / CELL_M - 0.5, (z2 / 10.0 - oz) / CELL_M - 0.5
                if v1 != v2:
                    lo, hi = (v1, v2) if v1 < v2 else (v2, v1)
                    first, end = max(0, math.ceil(lo)), min(rows, math.ceil(hi))
                    if first < end:
                        slope = (u2 - u1) / (v2 - v1)
                        for j in range(first, end):
                            crossings.setdefault(j, []).append(u1 + (j - v1) * slope)
                u1, v1 = u2, v2
        for j in sorted(crossings):
            xs = sorted(crossings[j])
            for k in range(0, len(xs) - 1, 2):
                i0, i1 = max(0, math.ceil(xs[k])), min(columns, math.ceil(xs[k + 1]))
                if i0 < i1:
                    yield j, i0, i1

    def fill(self, raster: List[bytearray], rings: Sequence[Sequence[DmPoint]], value: int) -> None:
        for j, i0, i1 in self.spans(rings):
            raster[j][i0:i1] = bytes((value,)) * (i1 - i0)


def grow_spans(rings: Sequence[Sequence[DmPoint]], window: Window, metres: float) -> Iterator[Tuple[int, int, int]]:
    """(row, first column, end column) of the cells whose centre lies within `metres` of an edge of the rings: per
    edge the row through a capsule, exact."""
    d = metres / CELL_M
    d2 = d * d
    rows, columns = window.rows, window.columns
    for ring in rings:
        pts = [((x / 10.0 - window.x0) / CELL_M - 0.5, (z / 10.0 - window.z0) / CELL_M - 0.5) for x, z in ring]
        ax, az = pts[-1]
        for bx, bz in pts:
            lo, hi = (az, bz) if az < bz else (bz, az)
            length = math.hypot(bx - ax, bz - az)
            sides = []
            if length > 0.0:
                nx, nz = -(bz - az) / length * d, (bx - ax) / length * d
                if az != bz:
                    slope = (bx - ax) / (bz - az)
                    sides = [(lo + nz, hi + nz, ax + nx - (az + nz) * slope, slope),
                             (lo - nz, hi - nz, ax - nx - (az - nz) * slope, slope)]  # fmt: skip
            for j in range(max(0, math.ceil(lo - d)), min(rows, math.floor(hi + d) + 1)):
                left, right = 1e18, -1e18
                for cx, cz in ((ax, az), (bx, bz)):
                    rest = d2 - (j - cz) * (j - cz)
                    if rest >= 0.0:
                        half = math.sqrt(rest)
                        left, right = min(left, cx - half), max(right, cx + half)
                for z_lo, z_hi, base, slope in sides:
                    if z_lo <= j <= z_hi:
                        x = base + j * slope
                        left, right = min(left, x), max(right, x)
                i0, i1 = max(0, math.ceil(left)), min(columns, math.floor(right) + 1)
                if i0 < i1:
                    yield j, i0, i1
            ax, az = bx, bz


# ---------------------------------------------------------------------------------------------------------------
# The bake. `_JOB` is set before the worker pools fork, so they read the features without a copy.


class Job:
    def __init__(self, grid: Grid, rules: Rules, dump: Path, cover: object) -> None:
        self.grid, self.rules, self.dump, self.cover = grid, rules, dump, cover
        self.block_types = {buildings.read_tag_tables()["types"][name] for name in rules.block_types}
        self.areas: List[dict] = []
        self.lines: List[dict] = []
        self.places: List[tuple] = []
        self.areas_of: Dict[Key, List[int]] = {}
        self.lines_of: Dict[Key, List[int]] = {}
        self.strays: List[dict] = []  # buildings at a chunk's edge, for its neighbours
        self.zones: List[bytearray] = []
        self.settlements: Dict[Key, List[dict]] = {}
        self.chunk_rect: Callable[[Key], Tuple[float, float, float, float]] = lambda key: (0.0, 0.0, 0.0, 0.0)
        self.sources: List[Path] = []
        self.project: Callable[[float, float], Tuple[float, float]] = lambda lat, lon: (lon, lat)

    def cover_row(self, window: Window, row: int) -> bytes:
        """Cover codes under the window's class cells of one global cover row; off the raster is water."""
        c0, c1 = window.bx0 * BLOCK_COVER, window.bx1 * BLOCK_COVER
        width = self.grid.cover_width
        if row >= self.grid.cover_height:
            return bytes((COVER_WATER,)) * (c1 - c0)
        inside = self.cover[row * width + c0:row * width + min(c1, width)]
        return inside + bytes((COVER_WATER,)) * (c1 - c0 - len(inside))


_JOB: Optional[Job] = None


def _pool_map(function: Callable, items: Sequence, jobs: int, what: str) -> Iterator:
    """`function` over `items` in order, in `jobs` forked processes."""
    started = time.time()
    if jobs <= 1:
        yield from map(function, items)
        return
    with get_context("fork").Pool(jobs) as pool:
        for done, result in enumerate(pool.imap(function, items)):
            if (done + 1) % 20 == 0 or done + 1 == len(items):
                print("  %s: %d/%d (%.0f s)" % (what, done + 1, len(items), time.time() - started), file=sys.stderr)
            yield result


def _read_source(index: int) -> dict:
    with open(_JOB.sources[index], encoding="utf-8") as f:
        return read_tile(json.load(f), _JOB.project, _JOB.rules)


def _chunk_buildings(key: Key) -> List[dict]:
    path = _JOB.dump / ("chunk_%d_%d.buildings" % key)
    found = buildings.unpack_buildings(path.read_bytes()) if path.exists() else []
    out = []
    for b in found:
        if not b["flags"] & buildings.FLAG_POINT:
            b["box"] = _box(b["rings"][0])
            out.append(b)
    return out


def edge_buildings(key: Key) -> List[dict]:
    """The chunk's buildings that reach over the edge of its window (or within MARGIN_M of it)."""
    w = Window(_JOB.grid, key)
    x0, z0 = (w.x0 + MARGIN_M) * 10, (w.z0 + MARGIN_M) * 10
    x1, z1 = (w.x0 + w.columns * CELL_M - MARGIN_M) * 10, (w.z0 + w.rows * CELL_M - MARGIN_M) * 10
    return [b for b in _chunk_buildings(key)
            if b["box"][0] < x0 or b["box"][1] < z0 or b["box"][2] > x1 or b["box"][3] > z1]  # fmt: skip


def _window_buildings(key: Key, window: Window) -> List[dict]:
    by_id = {b["id"]: b for b in _chunk_buildings(key)}
    for b in _JOB.strays:
        by_id.setdefault(b["id"], b)
    return [by_id[i] for i in sorted(by_id) if window.touches(by_id[i]["box"], MARGIN_M)]


def _count8(rows: Sequence[bytes], table: bytes) -> bytes:
    """Per 8 x 8 cells of eight rows: how many the 0 / 1 `table` marks."""
    total = 0
    size = len(rows[0]) // 8
    for row in rows:
        marked = row.translate(table)
        if marked.count(0) == len(marked):
            continue
        for k in range(8):
            total += int.from_bytes(marked[k::8], "little")
    return total.to_bytes(size, "little")


def scan_chunk(key: Key) -> Tuple[List[bytes], ...]:
    """Per 32 m cell of the chunk, as rows: footprint cells (of 64), block-like footprint cells, footprint here (0 / 1),
    buildings (counted at their first corner), URBAN cover (bit 0 half the cell, bit 1 any), land-use areas that fill
    half the cell (the *_BIT values)."""
    job, rules = _JOB, _JOB.rules
    w = Window(job.grid, key)
    land = w.raster()
    for index in job.areas_of.get(key, ()):
        area = job.areas[index]
        bits = rules.land_bits.get(area["kind"], 0)
        for bit in (RESIDENTIAL_BIT, OUTSKIRTS_BIT, WASTE_BIT):
            if bits & bit:
                table = _OR[bit]
                for j, i0, i1 in w.spans(area["rings"]):
                    land[j][i0:i1] = land[j][i0:i1].translate(table)
    zc, zr = w.zone_columns, w.zone_rows
    built, blocks, here, count = ([bytearray(zc) for _ in range(zr)] for _ in range(4))
    for b in _window_buildings(key, w):
        for x, z in b["rings"][0]:
            zx, zy = int((x / 10.0 - w.x0) // ZONE_M), int((z / 10.0 - w.z0) // ZONE_M)
            if 0 <= zx < zc and 0 <= zy < zr:
                here[zy][zx] = 1
        if b["flags"] & buildings.FLAG_PART:
            continue  # its outline is a building of its own
        x, z = b["rings"][0][0]
        zx, zy = int((x / 10.0 - w.x0) // ZONE_M), int((z / 10.0 - w.z0) // ZONE_M)
        if 0 <= zx < zc and 0 <= zy < zr and count[zy][zx] < 255:
            count[zy][zx] += 1
        targets = [built, blocks] if _is_block(b, w, land) else [built]
        for j, i0, i1 in w.spans(b["rings"]):
            for zx in range(i0 >> 3, ((i1 - 1) >> 3) + 1):
                cells = min(i1, 8 * zx + 8) - max(i0, 8 * zx)
                here[j >> 3][zx] = 1
                for target in targets:
                    row = target[j >> 3]
                    row[zx] = min(64, row[zx] + cells)
    urban, uses = [], []
    half = bytes(1 if v >= 32 else 0 for v in range(256))
    for zy in range(zr):
        total = 0
        for r in (2 * (w.zy0 + zy), 2 * (w.zy0 + zy) + 1):
            row = job.cover_row(w, r).translate(_IS_URBAN)
            total += int.from_bytes(row[0::2], "little") + int.from_bytes(row[1::2], "little")
        urban.append(total.to_bytes(zc, "little").translate(bytes([0, 2, 3, 3, 3] + [0] * 251)))
        bits = 0
        for bit in (RESIDENTIAL_BIT, OUTSKIRTS_BIT, WASTE_BIT):
            bits |= int.from_bytes(_count8(land[8 * zy:8 * zy + 8], _HAS_BIT[bit]).translate(half), "little") * bit
        uses.append(bits.to_bytes(zc, "little"))
    return [bytes(r) for r in built], [bytes(r) for r in blocks], [bytes(r) for r in here], [
        bytes(r) for r in count], urban, uses  # fmt: skip


def _is_block(b: dict, w: Window, land: List[bytearray]) -> bool:
    rules = _JOB.rules
    if (b["type"] in _JOB.block_types or b["levels"] >= rules.block_min_levels
            or b["height_dm"] >= rules.block_min_height_m * 10):  # fmt: skip
        return True
    if b["type"] or b["levels"] or b["height_dm"] or buildings.footprint_area_m2(b) < rules.block_min_area_m2:
        return False
    x = int(((b["box"][0] + b["box"][2]) / 20.0 - w.x0) // CELL_M)
    z = int(((b["box"][1] + b["box"][3]) / 20.0 - w.z0) // CELL_M)
    x, z = min(max(x, 0), w.columns - 1), min(max(z, 0), w.rows - 1)
    return bool(land[z][x] & RESIDENTIAL_BIT)


# ---------------------------------------------------------------------------------------------------------------
# Settlements and zones (the whole layer at once, 32 m cells).


def _dilate(rows: List[bytes], cells: int) -> List[bytes]:
    """0 / 1 rows grown by `cells` cells in all eight directions."""
    width = len(rows[0])
    limit = (1 << (8 * width)) - 1
    wide = []
    for row in rows:
        v = int.from_bytes(row, "little")
        for _ in range(cells):
            v |= (v << 8) | (v >> 8)
        wide.append(v & limit)
    out = []
    for y in range(len(rows)):
        v = 0
        for k in range(max(0, y - cells), min(len(rows), y + cells + 1)):
            v |= wide[k]
        out.append(v.to_bytes(width, "little"))
    return out


class Settlements:
    """8-connected runs of built-up cells. `runs[y]` = [(first column, end column, label)], `cells[label]` = its runs
    as (y, first, end); labels are numbered from the north-west."""

    def __init__(self, built_up: List[bytes]) -> None:
        parent: List[int] = []

        def find(a: int) -> int:
            while parent[a] != a:
                parent[a] = parent[parent[a]]
                a = parent[a]
            return a

        runs: List[List[tuple]] = []
        above: List[tuple] = []
        for row in built_up:
            mine = []
            k = 0
            for match in re.finditer(b"\x01+", row):
                x0, x1 = match.span()
                label = len(parent)
                parent.append(label)
                while k < len(above) and above[k][1] < x0:
                    k += 1
                m = k
                while m < len(above) and above[m][0] <= x1:
                    a, b = find(above[m][2]), find(label)
                    parent[max(a, b)] = min(a, b)
                    m += 1
                mine.append((x0, x1, label))
            runs.append(mine)
            above = mine
        self.runs = [[(x0, x1, find(label)) for x0, x1, label in row] for row in runs]
        self.cells: Dict[int, List[tuple]] = {}
        for y, row in enumerate(self.runs):
            for x0, x1, label in row:
                self.cells.setdefault(label, []).append((y, x0, x1))

    def nearest(self, zx: int, zy: int, reach: int, valid: Dict[int, dict]) -> Optional[int]:
        """The settlement of a cell, else the nearest one within `reach` cells."""
        best: Optional[tuple] = None
        for y in range(max(0, zy - reach), min(len(self.runs), zy + reach + 1)):
            row = self.runs[y]
            at = bisect_right(row, (zx, 1 << 60, 0))
            for side in (range(at - 1, -1, -1), range(at, len(row))):
                for run in (row[k] for k in side):
                    dx = max(run[0] - zx, zx - run[1] + 1, 0)
                    if dx > reach:
                        break
                    if run[2] in valid:  # the nearest one of this side; clusters without a settlement are passed over
                        found = (dx * dx + (y - zy) ** 2, run[2])
                        if found[0] <= reach * reach and (best is None or found < best):
                            best = found
                        break
        return None if best is None else best[1]


def _window_sum(rows: List[bytes], zx: int, zy: int) -> int:
    x0 = max(0, zx - WINDOW)
    return sum(sum(rows[y][x0:zx + WINDOW + 1]) for y in range(max(0, zy - WINDOW), min(len(rows), zy + WINDOW + 1)))


def zone_rows(job: Job, scan: Dict[str, List[bytes]]) -> Tuple[List[bytearray], List[dict]]:
    """The zone of every 32 m cell and the settlement rows."""
    grid, rules = job.grid, job.rules
    built, blocks, here, count, urban, uses = (scan[k] for k in ("built", "blocks", "here", "count", "urban", "uses"))
    near = _dilate(here, 1)
    clear = _dilate(here, int(rules.wasteland_free_m // ZONE_M))
    half = bytes(v & 1 for v in range(256))
    up = [(int.from_bytes(a, "little") | int.from_bytes(b.translate(half), "little")).to_bytes(len(a), "little")
          for a, b in zip(near, urban)]  # fmt: skip
    found = Settlements(up)
    del near, up
    valid: Dict[int, dict] = {}
    for label, runs in found.cells.items():
        if sum(sum(count[y][x0:x1]) for y, x0, x1 in runs) >= rules.settlement_min_buildings or any(
                any(urban[y][x0:x1]) for y, x0, x1 in runs):  # fmt: skip
            valid[label] = {"cells": sum(x1 - x0 for _, x0, x1 in runs), "places": []}
    snap = int(rules.place_snap_m // ZONE_M)
    for place in sorted(job.places):
        label = found.nearest(*grid.zone_cell(place[2] / 10.0, place[3] / 10.0), snap, valid)
        if label is not None:
            valid[label]["places"].append(place)
    villages = _Villages([p for p in sorted(job.places) if p[1] == 2])
    squares = [a for a in job.areas if a["kind"] in rules.centres]
    zones = [bytearray(grid.columns) for _ in range(grid.rows)]
    rows: List[dict] = []
    for label, s in valid.items():
        runs = found.cells[label]
        towns = [_centre(p, squares, rules) for p in s["places"] if p[1] <= 1]
        if not towns and not s["places"] and s["cells"] * HECTARES >= rules.town_min_ha:
            towns = [{"city": False, "at": _densest(grid, built, runs), "square": None}]
        if not towns:
            large = s["cells"] * HECTARES >= rules.large_village_min_ha
            for y, x0, x1 in runs:
                zones[y][x0:x1] = bytes((LARGE_VILLAGE if large else VILLAGE,)) * (x1 - x0)
            nodes = sorted((p[1], p[0], p[2] / 10.0, p[3] / 10.0) for p in s["places"])
            rows.append({"kind": KIND_LARGE_VILLAGE if large else KIND_VILLAGE, "cells": s["cells"],
                         "at": nodes[0][2:] if nodes else _densest(grid, built, runs)})  # fmt: skip
            continue
        for town in towns:
            town["cells"] = 0
            town["in_square"] = _square_cells(grid, town["square"])
        outside: Dict[int, List[Key]] = {}  # index of a village node -> the cells beyond the town's reach
        for y, x0, x1 in runs:
            for x in range(x0, x1):
                px, pz = grid.cell_centre(x, y)
                distance, town = min(((math.hypot(px - t["at"][0], pz - t["at"][1]), k) for k, t in enumerate(towns)))
                town = towns[town]
                if distance > (rules.reach_city_m if town["city"] else rules.reach_town_m):
                    nearest = villages.nearest(px, pz, distance)
                    if nearest is not None:
                        outside.setdefault(nearest, []).append((x, y))
                        continue
                town["cells"] += 1
                zones[y][x] = _town_zone(rules, town, distance, (x, y), _window_sum(built, x, y), _window_sum(blocks, x, y),
                                         uses[y][x], clear[y][x])  # fmt: skip
        for town in towns:
            rows.append({"kind": KIND_CITY if town["city"] else KIND_TOWN, "cells": town["cells"], "at": town["at"]})
        for index in sorted(outside):
            large = len(outside[index]) * HECTARES >= rules.large_village_min_ha
            for x, y in outside[index]:
                zones[y][x] = LARGE_VILLAGE if large else VILLAGE
            rows.append({"kind": KIND_LARGE_VILLAGE if large else KIND_VILLAGE, "cells": len(outside[index]),
                         "at": (villages.nodes[index][2] / 10.0, villages.nodes[index][3] / 10.0)})  # fmt: skip
    return zones, rows


class _Villages:
    """The village nodes in 2 km squares, for the nearest one of a point."""

    SQUARE = 2000.0

    def __init__(self, nodes: Sequence[tuple]) -> None:
        self.nodes = list(nodes)
        self.squares: Dict[Key, List[int]] = {}
        for k, p in enumerate(self.nodes):
            self.squares.setdefault(self._square(p[2] / 10.0, p[3] / 10.0), []).append(k)

    def _square(self, x: float, z: float) -> Key:
        return int(x // self.SQUARE), int(z // self.SQUARE)

    def nearest(self, x: float, z: float, limit: float) -> Optional[int]:
        """Index of the nearest node closer than `limit` metres (ties: the lower index)."""
        cx, cz = self._square(x, z)
        best: Tuple[float, int] = (limit, -1)
        ring = 0
        while (ring - 1) * self.SQUARE < best[0]:
            for i in range(cx - ring, cx + ring + 1):
                step = 1 if abs(i - cx) == ring else max(1, 2 * ring)
                for j in range(cz - ring, cz + ring + 1, step):
                    for k in self.squares.get((i, j), ()):
                        found = (math.hypot(x - self.nodes[k][2] / 10.0, z - self.nodes[k][3] / 10.0), k)
                        if found < best:
                            best = found
            ring += 1
        return best[1] if best[1] >= 0 else None


def _centre(place: tuple, squares: List[dict], rules: Rules) -> dict:
    """The centre of a city or town node: the largest square near it, else the node."""
    x, z = place[2] / 10.0, place[3] / 10.0
    best = None
    for square in squares:
        box = square["box"]
        cx, cz = (box[0] + box[2]) / 20.0, (box[1] + box[3]) / 20.0
        if math.hypot(cx - x, cz - z) <= rules.centre_square_m:
            key = (-square["area2"], square["id"])
            if best is None or key < best[0]:
                best = (key, (cx, cz), square)
    return {"city": place[1] == 0, "at": best[1] if best else (x, z), "square": best[2] if best else None}


def _square_cells(grid: Grid, square: Optional[dict]) -> set:
    """The zone cells at least half inside the centre square, and the one under its middle."""
    if square is None:
        return set()
    box = square["box"]
    out = {grid.zone_cell((box[0] + box[2]) / 20.0, (box[1] + box[3]) / 20.0)}
    window = Window.__new__(Window)
    zx0, zy0 = grid.zone_cell(box[0] / 10.0, box[1] / 10.0)
    zx1, zy1 = grid.zone_cell(box[2] / 10.0, box[3] / 10.0)
    window.x0, window.z0 = grid.x0 + zx0 * ZONE_M, grid.z0 + zy0 * ZONE_M
    window.columns, window.rows = 8 * (zx1 - zx0 + 1), 8 * (zy1 - zy0 + 1)
    cells: Dict[Key, int] = {}
    for j, i0, i1 in window.spans(square["rings"]):
        for i in range(i0, i1):
            cell = (zx0 + i // 8, zy0 + j // 8)
            cells[cell] = cells.get(cell, 0) + 1
    return out | {cell for cell, n in cells.items() if n >= 32}


def _densest(grid: Grid, built: List[bytes], runs: List[tuple]) -> Tuple[float, float]:
    best = max(((_window_sum(built, x, y), -y, -x) for y, x0, x1 in runs for x in range(x0, x1)))
    return grid.cell_centre(-best[2], -best[1])


def _town_zone(rules: Rules, town: dict, distance: float, cell: Key, built: int, blocks: int, uses: int,
               building_near: int) -> int:  # fmt: skip
    """The zone of a town cell: the first rule that matches (docs/adr/0048)."""
    coverage = built / WINDOW_CELLS
    if cell in town["in_square"] or (distance <= (rules.old_town_city_m if town["city"] else rules.old_town_town_m)
                                     and coverage >= rules.old_town_coverage):  # fmt: skip
        return OLD_TOWN
    if uses & OUTSKIRTS_BIT:
        return OUTSKIRTS
    if uses & WASTE_BIT or not building_near:
        return WASTE
    if built and blocks >= built * rules.block_share:
        return ESTATE
    if distance <= (rules.inner_city_m if town["city"] else rules.inner_town_m) and coverage >= rules.inner_coverage:
        return INNER
    return HOUSES


# ---------------------------------------------------------------------------------------------------------------
# Classes.


def patch_hash(x: int, y: int, salt: int) -> int:
    """0..99 of a 16 m patch (integer mixing of its position in the layer)."""
    h = (x * 0x1F1F1F1F ^ y * 0x5F356495 ^ salt * 0x2C1B3C6D) & 0xFFFFFFFF
    h = ((h ^ (h >> 15)) * 0x2C1B3C6D) & 0xFFFFFFFF
    h = ((h ^ (h >> 12)) * 0x297A2D39) & 0xFFFFFFFF
    return (h ^ (h >> 15)) % 100


def _wide(row: bytes, times: int) -> bytes:
    """Every byte repeated `times` times."""
    out = bytearray(times * len(row))
    for k in range(times):
        out[k::times] = row
    return bytes(out)


def _paint_paths(window: Window, lines: Sequence[dict]) -> Dict[int, bytearray]:
    """Row -> 255 in the cells the trodden paths cross (sampled every metre)."""
    out: Dict[int, bytearray] = {}
    for line in lines:
        points = line["points"]
        for (x1, z1), (x2, z2) in zip(points, points[1:]):
            if not window.touches((min(x1, x2), min(z1, z2), max(x1, x2), max(z1, z2))):
                continue
            steps = max(1, math.ceil(math.hypot(x2 - x1, z2 - z1) / 10.0))
            for k in range(steps + 1):
                i = int(((x1 + (x2 - x1) * k / steps) / 10.0 - window.x0) // CELL_M)
                j = int(((z1 + (z2 - z1) * k / steps) / 10.0 - window.z0) // CELL_M)
                if 0 <= i < window.columns and 0 <= j < window.rows:
                    if j not in out:
                        out[j] = bytearray(window.columns)
                    out[j][i] = 255
    return out


def chunk_blocks(key: Key) -> Tuple[Dict[Key, Tuple[bytes, bytes]], List[int]]:
    """({block: (64 x 64 classes, 8 x 8 zones)}, the indices of the areas on them) of one chunk."""
    job, rules = _JOB, _JOB.rules
    w = Window(job.grid, key)
    zones = [bytes(job.zones[w.zy0 + y][w.zx0:w.zx0 + w.zone_columns]) for y in range(w.zone_rows)]
    if not any(any(row) for row in zones):
        return {}, []
    areas = _JOB.areas_of.get(key, ())
    paint = w.raster()
    kept = []
    for index in sorted(areas, key=lambda i: (-job.areas[i]["area2"], -job.areas[i]["id"])):
        area = job.areas[index]
        ground = rules.area_ground(area["kind"], area["surface"])
        touched = False
        for j, i0, i1 in w.spans(area["rings"]):
            touched = touched or any(zones[j >> 3][i0 >> 3:((i1 - 1) >> 3) + 1])
            if ground:
                paint[j][i0:i1] = bytes((ground,)) * (i1 - i0)
        if touched:
            kept.append(index)
    near = w.raster()
    reach = rules.widths[0] if rules.widths else 0
    for b in _window_buildings(key, w):
        box = b["box"]
        zx0 = max(0, int((box[0] / 10.0 - reach - w.x0) // ZONE_M))
        zx1 = min(w.zone_columns - 1, int((box[2] / 10.0 + reach - w.x0) // ZONE_M))
        zy0 = max(0, int((box[1] / 10.0 - reach - w.z0) // ZONE_M))
        zy1 = min(w.zone_rows - 1, int((box[3] / 10.0 + reach - w.z0) // ZONE_M))
        around = set().union(*[zones[y][zx0:zx1 + 1] for y in range(zy0, zy1 + 1)]) if zy0 <= zy1 else set()
        for width in sorted({rules.apron_m[z] for z in around} - {0}):
            table = _RAISE[rules.widths.index(width) + 1]
            for j, i0, i1 in w.spans(b["rings"]):
                near[j][i0:i1] = near[j][i0:i1].translate(table)
            for j, i0, i1 in grow_spans(b["rings"], w, width):
                near[j][i0:i1] = near[j][i0:i1].translate(table)
    paths = _paint_paths(w, [job.lines[i] for i in job.lines_of.get(key, ()) if job.lines[i]["trodden"]])
    planes: Dict[Key, List[bytes]] = {}
    size = w.columns

    def number(row: bytes) -> int:
        return int.from_bytes(row, "little")

    for zy in range(w.zone_rows):
        row = zones[zy]
        if not any(row):
            continue
        columns = [bx for bx in range(size // BLOCK_CELLS) if any(
            any(zones[y][8 * bx:8 * bx + 8]) for y in range(zy & ~7, (zy & ~7) + 8))]  # fmt: skip
        wide = _wide(row, 8)
        zone_mask = number(wide.translate(_NONZERO))
        old_town = number(wide.translate(_IS[OLD_TOWN]))
        strips = []
        for k, metres in enumerate(rules.widths):
            table = bytes(255 if z < len(rules.apron_m) and rules.apron_m[z] == metres else 0 for z in range(256))
            strips.append((_AT_LEAST[k + 1], number(wide.translate(table))))
        for half in range(2):
            fill, strip = bytearray(2 * len(row)), bytearray(2 * len(row))
            py = 2 * (w.zy0 + zy) + half
            for match in re.finditer(b"[^\x00]+", row):
                for px in range(2 * match.start(), 2 * match.end()):
                    z = row[px >> 1]
                    h = patch_hash(2 * w.zx0 + px, py, 1)
                    fill[px] = rules.fill_other_class[z] if h < rules.fill_other_percent[z] else rules.fill_class[z]
                    if rules.apron_m[z]:
                        gravel = rules.apron_gravel_percent[z]
                        h = patch_hash(2 * w.zx0 + px, py, 2) if gravel else 100
                        strip[px] = (GRAVEL if h < gravel else TRODDEN if h < gravel + rules.apron_trodden_percent[z]
                                     else rules.apron_class[z])  # fmt: skip
            fill_row, strip_row = number(_wide(fill, 4)), number(_wide(strip, 4))
            cover = _wide(job.cover_row(w, py), 4)
            open_cover, polygon_cover = number(cover.translate(_OPEN_COVER)), number(cover.translate(_POLYGON_COVER))
            for j in range(8 * zy + 4 * half, 8 * zy + 4 * half + 4):
                near_row = bytes(near[j])
                mask = 0
                for table, where in strips:
                    if where:
                        mask |= number(near_row.translate(table)) & where
                ground = fill_row ^ ((fill_row ^ strip_row) & mask)
                area_row = bytes(paint[j])
                inside = number(area_row.translate(_NONZERO))
                allowed = open_cover | (inside & polygon_cover)
                if inside:
                    squares = number(area_row.translate(_IS[SQUARE]))
                    area = number(area_row) & ~squares
                    area |= squares & old_town & number(bytes((SETTS,)) * size)
                    area |= squares & ~old_town & number(bytes((SLABS,)) * size)
                    ground = (ground & ~inside) | area
                if j in paths:
                    soft = number(ground.to_bytes(size, "little").translate(_SOFT)) & number(bytes(paths[j]))
                    ground = (ground & ~soft) | (soft & number(bytes((TRODDEN,)) * size))
                line = (ground & allowed & zone_mask).to_bytes(size, "little")
                for bx in columns:
                    block = planes.setdefault((bx, zy >> 3), [bytes(BLOCK_CELLS)] * BLOCK_CELLS)
                    block[j & 63] = line[BLOCK_CELLS * bx:BLOCK_CELLS * bx + BLOCK_CELLS]
    out = {}
    for (bx, by) in sorted(planes, key=lambda k: (k[1], k[0])):
        zone = b"".join(zones[8 * by + y][8 * bx:8 * bx + 8] for y in range(8))
        out[(w.bx0 + bx, w.by0 + by)] = (b"".join(planes[(bx, by)]), zone)
    return out, sorted(kept, key=lambda i: job.areas[i]["id"])


def bake_chunk(key: Key) -> Tuple[Key, Optional[str], dict]:
    """The `TownData` text resource of one chunk (None when it has nothing) and its statistics."""
    job = _JOB
    blocks, kept = chunk_blocks(key)
    x0, z0, x1, z1 = [10.0 * v for v in job.chunk_rect(key)]
    cycle = sorted({job.lines[i]["id"] for i in job.lines_of.get(key, ()) if job.lines[i]["cycle"] and any(
        max(a[0], b[0]) >= x0 and min(a[0], b[0]) <= x1 and max(a[1], b[1]) >= z0 and min(a[1], b[1]) <= z1
        for a, b in zip(job.lines[i]["points"], job.lines[i]["points"][1:]))})  # fmt: skip
    rows = job.settlements.get(key, [])
    raster = pack_raster(blocks) if blocks else b""
    areas = pack_areas([job.areas[i] for i in kept]) if kept else b""
    stats = {"blocks": len(blocks), "areas": len(kept), "raster": len(raster), "area_bytes": len(areas), "cycle": cycle,
             "cells": {}}  # fmt: skip
    for classes, zone_plane in blocks.values():
        for zy in range(8):
            for zx in range(8):
                z = zone_plane[8 * zy + zx]
                if z:
                    counts = stats["cells"].setdefault(z, [0] * len(GROUNDS))
                    cell = b"".join(classes[64 * (8 * zy + j) + 8 * zx:64 * (8 * zy + j) + 8 * zx + 8] for j in range(8))
                    for ground in set(cell):
                        counts[ground] += cell.count(ground)
    if not (blocks or cycle or rows):
        return key, None, stats
    return key, resource_text(raster, areas, cycle, rows, job.grid), stats


# ---------------------------------------------------------------------------------------------------------------
# Packed formats.


def pack_raster(blocks: Dict[Key, Tuple[bytes, bytes]]) -> bytes:
    segments: Dict[Key, List[Key]] = {}
    for bx, by in sorted(blocks, key=lambda k: (k[1], k[0])):
        segments.setdefault((by // SEGMENT_BLOCKS, bx // SEGMENT_BLOCKS), []).append((bx, by))
    index, bodies = [], []
    for (sy, sx) in sorted(segments):
        mine = segments[(sy, sx)]
        body = bytes(v for bx, by in mine for v in (bx % SEGMENT_BLOCKS, by % SEGMENT_BLOCKS))
        body += b"".join(blocks[k][0] for k in mine) + b"".join(blocks[k][1] for k in mine)
        packed = zlib.compress(body, 9)
        index.append(struct.pack("<iiII", sx, sy, len(mine), len(packed)))
        bodies.append(packed)
    return PACK_MAGIC + struct.pack("<I", len(index)) + b"".join(index) + b"".join(bodies)


def unpack_raster(data: bytes) -> Dict[Key, Tuple[bytes, bytes]]:
    if data[:4] != PACK_MAGIC:
        raise ValueError("not a packed town raster")
    (count,) = struct.unpack_from("<I", data, 4)
    at = 8 + 16 * count
    out = {}
    for k in range(count):
        sx, sy, n, size = struct.unpack_from("<iiII", data, 8 + 16 * k)
        body = zlib.decompress(data[at:at + size])
        at += size
        for i in range(n):
            block = (sx * SEGMENT_BLOCKS + body[2 * i], sy * SEGMENT_BLOCKS + body[2 * i + 1])
            out[block] = (body[2 * n + 4096 * i:2 * n + 4096 * (i + 1)],
                          body[4098 * n + 64 * i:4098 * n + 64 * (i + 1)])  # fmt: skip
    return out


def pack_areas(areas: Sequence[dict]) -> bytes:
    rings = [r for a in areas for r in a["rings"]]
    xs: List[int] = []
    zs: List[int] = []
    px = pz = 0
    for ring in rings:
        for x, z in ring:
            xs.append(x - px)
            zs.append(z - pz)
            px, pz = x, z
    body = b"".join([
        struct.pack("<III", len(areas), len(rings), len(xs)),
        struct.pack("<%dq" % len(areas), *[a["id"] for a in areas]),
        bytes(a["kind"] for a in areas), bytes(a["surface"] for a in areas),
        struct.pack("<%di" % len(areas), *[len(a["rings"]) for a in areas]),
        struct.pack("<%di" % len(rings), *[len(r) for r in rings]),
        struct.pack("<%di" % len(xs), *xs), struct.pack("<%di" % len(zs), *zs),
    ])  # fmt: skip
    return AREA_MAGIC + struct.pack("<I", len(body)) + zlib.compress(body, 9)


def unpack_areas(data: bytes) -> List[dict]:
    if data[:4] != AREA_MAGIC:
        raise ValueError("not packed town areas")
    body = zlib.decompress(data[8:])
    n, r, p = struct.unpack_from("<III", body, 0)
    ids = struct.unpack_from("<%dq" % n, body, 12)
    at = 12 + 8 * n
    kinds, surfaces = body[at:at + n], body[at + n:at + 2 * n]
    ints = struct.unpack_from("<%di" % (n + r + 2 * p), body, at + 2 * n)
    counts, sizes, xs, zs = ints[:n], ints[n:n + r], ints[n + r:n + r + p], ints[n + r + p:]
    out, ring, k, x, z = [], 0, 0, 0, 0
    for i in range(n):
        rings = []
        for size in sizes[ring:ring + counts[i]]:
            points = []
            for _ in range(size):
                x, z, k = x + xs[k], z + zs[k], k + 1
                points.append((x, z))
            rings.append(points)
        ring += counts[i]
        out.append({"id": ids[i], "kind": kinds[i], "surface": surfaces[i], "rings": rings})
    return out


def resource_text(raster: bytes, areas: bytes, cycle: Sequence[int], rows: Sequence[dict], grid: Grid) -> str:
    """The `TownData` text resource (merged into its chunk by tools/layer_to_res.sh)."""
    def packed(data: bytes) -> str:
        return 'PackedByteArray("%s")' % base64.b64encode(data).decode("ascii")

    ordered = sorted(rows, key=lambda s: (s["at"][1], s["at"][0], s["kind"]))
    lines = ['[gd_resource type="Resource" script_class="TownData" load_steps=2 format=3]', "",
             '[ext_resource type="Script" path="%s" id="1_town"]' % SCRIPT_PATH, "", "[resource]",
             'script = ExtResource("1_town")', "grid_origin = Vector2(%.3f, %.3f)" % (grid.x0, grid.z0)]  # fmt: skip
    if raster:
        lines.append("raster = %s" % packed(raster))
    if areas:
        lines.append("areas = %s" % packed(areas))
    if cycle:
        lines.append("cycle_way_ids = PackedInt64Array(%s)" % ", ".join(str(i) for i in cycle))
    if ordered:
        lines.append("settlement_kinds = PackedByteArray(%s)" % ", ".join(str(s["kind"]) for s in ordered))
        lines.append("settlement_centres = PackedVector2Array(%s)" % ", ".join(
            "%.1f, %.1f" % (s["at"][0], s["at"][1]) for s in ordered))  # fmt: skip
        lines.append("settlement_hectares = PackedFloat32Array(%s)" % ", ".join(
            "%.1f" % (s["cells"] * HECTARES) for s in ordered))  # fmt: skip
    return "\n".join(lines) + "\n"


# ---------------------------------------------------------------------------------------------------------------
# Debug picture.

ZONE_COLOURS = ((24, 24, 28), (206, 60, 60), (232, 140, 50), (120, 90, 200), (240, 214, 110), (120, 130, 140),
                (110, 90, 50), (120, 190, 110), (60, 140, 90))  # fmt: skip
GROUND_COLOURS = ((24, 24, 28), (150, 110, 100), (206, 200, 190), (90, 92, 98), (184, 160, 120), (104, 176, 72),
                  (150, 160, 70), (52, 104, 50), (150, 90, 40))  # fmt: skip
BUILDING_COLOUR = (250, 250, 250)
_GLYPHS = dict(zip("abcdefghijklmnopqrstuvwxyz0123456789 ", (
    "25755 65656 34443 65556 74647 74644 34553 55755 72227 11152 55655 44447 57755 65555 25552 65644 25563 65655 "
    "34216 72222 55557 55552 55775 55255 55222 71247 75557 26227 61247 61216 55711 74616 34652 71222 25252 25316 "
    "00000").split()))  # fmt: skip


def _text(pixels: List[bytearray], x: int, y: int, text: str, scale: int = 2) -> None:
    """3 x 5 pixel letters, white."""
    for letter in text:
        for j, bits in enumerate(_GLYPHS.get(letter, "00000")):
            for i in range(3):
                if int(bits) >> (2 - i) & 1:
                    for k in range(scale):
                        at = 3 * (x + i * scale)
                        pixels[y + j * scale + k][at:at + 3 * scale] = b"\xff" * (3 * scale)
        x += 4 * scale


def _png_rgb(pixels: List[bytearray]) -> bytes:
    def part(kind: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    head = struct.pack(">IIBBBBB", len(pixels[0]) // 3, len(pixels), 8, 2, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + part(b"IHDR", head) + part(b"IDAT", zlib.compress(b"".join(
        b"\x00" + bytes(row) for row in pixels), 9)) + part(b"IEND", b""))  # fmt: skip


def picture(grid: Grid, dump: Path, folder: Path, x: float, z: float, width_m: int, height_m: int) -> bytes:
    """A PNG of the town ground around a point of the layer frame: zones left, ground classes right, footprints white,
    a legend below; from the `town_*.tres` of `folder` when it has any (a bake not merged yet), else from the dump."""
    size = 4 if max(width_m, height_m) <= 2000 else 2 if max(width_m, height_m) <= 4000 else 1  # pixels per cell
    x0, z0 = x - width_m / 2.0, z - height_m / 2.0
    fresh = any(folder.glob("town_*.tres"))
    columns, rows = int(width_m / CELL_M) * size, int(height_m / CELL_M) * size
    blocks: Dict[Key, Tuple[bytes, bytes]] = {}
    outlines: List[bytearray] = [bytearray(columns) for _ in range(rows)]
    pixel = CELL_M / size
    for key in grid.chunks:
        w = Window(grid, key)
        if (w.x0 > x0 + width_m + 300 or w.z0 > z0 + height_m + 300 or w.x0 + w.columns * CELL_M < x0 - 300
                or w.z0 + w.rows * CELL_M < z0 - 300):  # fmt: skip
            continue
        text = folder / ("town_%d_%d.tres" % key)
        raw = dump / ("chunk_%d_%d.town" % key)
        if fresh and text.exists():
            found = re.search(r'^raster = PackedByteArray\("(.*)"\)$', text.read_text(encoding="utf-8"), re.M)
            blocks.update(unpack_raster(base64.b64decode(found.group(1))) if found else {})
        elif not fresh and raw.exists():
            blocks.update(unpack_raster(raw.read_bytes()))
        path = dump / ("chunk_%d_%d.buildings" % key)
        for b in buildings.unpack_buildings(path.read_bytes()) if path.exists() else []:
            for ring in b["rings"]:
                for (ax, az), (bx, bz) in zip(ring, ring[1:] + ring[:1]):
                    steps = max(1, math.ceil(math.hypot(bx - ax, bz - az) / 10.0 / pixel))
                    for k in range(steps):
                        px = int(((ax + (bx - ax) * k / steps) / 10.0 - x0) // pixel)
                        pz = int(((az + (bz - az) * k / steps) / 10.0 - z0) // pixel)
                        if 0 <= px < columns and 0 <= pz < rows:
                            outlines[pz][px] = 1
    gap, legend = 16, 40
    pixels = [bytearray(3 * (2 * columns + gap)) for _ in range(rows + legend)]
    for py in range(rows):
        j = int((z0 + (py + 0.5) * pixel - grid.z0) // CELL_M)
        for px in range(columns):
            i = int((x0 + (px + 0.5) * pixel - grid.x0) // CELL_M)
            block = blocks.get((i >> 6, j >> 6))
            zone, ground = 0, 0
            if block is not None:
                ground = block[0][64 * (j & 63) + (i & 63)]
                zone = block[1][8 * ((j & 63) >> 3) + ((i & 63) >> 3)]
            built = outlines[py][px]
            pixels[py][3 * px:3 * px + 3] = bytes(BUILDING_COLOUR if built else ZONE_COLOURS[zone])
            at = 3 * (columns + gap + px)
            pixels[py][at:at + 3] = bytes(BUILDING_COLOUR if built else GROUND_COLOURS[ground])
    for left, names, colours in ((0, ZONES, ZONE_COLOURS), (columns + gap, GROUNDS, GROUND_COLOURS)):
        step = columns // len(names)
        for k, name in enumerate(names):
            at = left + k * step
            for y in range(rows + 6, rows + 18):
                pixels[y][3 * at:3 * (at + 12)] = bytes(colours[k]) * 12
            _text(pixels, at, rows + 24, name[: step // 8])
    return _png_rgb(pixels)


# ---------------------------------------------------------------------------------------------------------------
# The whole layer.


def read_dump(dump: Path) -> Dict[Key, tuple]:
    """Chunk key -> its cover window, from the index of a layer dump (tools/layer_dump.sh)."""
    chunks = {}
    for line in (dump / "index.txt").read_text(encoding="utf-8").splitlines():
        cx, cy, column, row, width, height = [int(v) for v in line.split()]
        chunks[(cx, cy)] = (column, row, width, height)
    return dict(sorted(chunks.items(), key=lambda kv: (kv[0][1], kv[0][0])))


def _flat_cover(dump: Path, grid: Grid) -> Path:
    """The land-cover windows of the chunks as one raster file (row 0 north), for the workers to map."""
    path = dump / "cover.raw"
    with open(path, "wb") as f:
        f.truncate(grid.cover_width * grid.cover_height)
    with open(path, "r+b") as f:
        with mmap.mmap(f.fileno(), 0) as raw:
            for key, (column, row, width, height) in grid.chunks.items():
                cells = zlib.decompress((dump / ("chunk_%d_%d.cover" % key)).read_bytes())
                if len(cells) != width * height:
                    raise SystemExit("chunk_%d_%d: bad land cover in the dump" % key)
                for r in range(height):
                    at = (row + r) * grid.cover_width + column
                    raw[at:at + width] = cells[r * width:(r + 1) * width]
    return path


def bake(grid: Grid, dump: Path, sources: Sequence[Path], project: Callable, chunk_rect: Callable, rules: Rules,
         jobs: int, write: Callable[[Key, str], None]) -> dict:  # fmt: skip
    """Bakes every chunk of `grid`; `write(key, text)` gets each chunk's resource. Returns the statistics."""
    global _JOB
    cover_file = open(_flat_cover(dump, grid), "rb")
    cover = mmap.mmap(cover_file.fileno(), 0, access=mmap.ACCESS_READ)
    job = _JOB = Job(grid, rules, dump, cover)
    job.sources, job.project, job.chunk_rect = list(sources), project, chunk_rect
    try:
        return _bake(job, jobs, write)
    finally:
        _JOB = None
        cover.close()
        cover_file.close()


def _bake(job: Job, jobs: int, write: Callable[[Key, str], None]) -> dict:
    grid = job.grid
    keys = list(grid.chunks)
    # Loose rectangle of each chunk in decimetres: its window and its hexes.
    rects = {}
    for key in keys:
        w, (x0, z0, x1, z1) = Window(grid, key), job.chunk_rect(key)
        rects[key] = (min(w.x0, x0) * 10, min(w.z0, z0) * 10, max(w.x0 + w.columns * CELL_M, x1) * 10,
                      max(w.z0 + w.rows * CELL_M, z1) * 10)  # fmt: skip
    # The chunks stand in columns and rows: a box only needs the columns and rows it reaches.
    columns = {cx: (min(rects[k][0] for k in keys if k[0] == cx), max(rects[k][2] for k in keys if k[0] == cx))
               for cx in sorted({k[0] for k in keys})}  # fmt: skip
    lines = {cy: (min(rects[k][1] for k in keys if k[1] == cy), max(rects[k][3] for k in keys if k[1] == cy))
             for cy in sorted({k[1] for k in keys})}  # fmt: skip

    def reached(box: tuple) -> List[Key]:
        cxs = [cx for cx, (lo, hi) in columns.items() if box[2] >= lo and box[0] <= hi]
        cys = [cy for cy, (lo, hi) in lines.items() if box[3] >= lo and box[1] <= hi] if cxs else []
        return [(cx, cy) for cy in cys for cx in cxs if (cx, cy) in rects]

    seen: Dict[str, set] = {"areas": set(), "lines": set(), "places": set()}
    for tile in _pool_map(_read_source, range(len(job.sources)), jobs, "area tiles"):
        for name, of in (("areas", job.areas_of), ("lines", job.lines_of)):
            features = getattr(job, name)
            for feature in tile[name]:
                if feature["id"] in seen[name]:
                    continue
                seen[name].add(feature["id"])
                if name == "lines" and not (feature["trodden"] or feature["cycle"]):
                    continue
                found = reached(feature["box"])
                if found:
                    for key in found:
                        of.setdefault(key, []).append(len(features))
                    features.append(feature)
        for place in tile["places"]:
            if place[0] not in seen["places"]:
                seen["places"].add(place[0])
                job.places.append(place)
    del seen
    for found in _pool_map(edge_buildings, keys, jobs, "edge buildings"):
        job.strays.extend(found)
    scan = {name: [bytearray(grid.columns) for _ in range(grid.rows)]
            for name in ("built", "blocks", "here", "count", "urban", "uses")}  # fmt: skip
    for key, planes in zip(keys, _pool_map(scan_chunk, keys, jobs, "scan")):
        w = Window(grid, key)
        for name, rows in zip(scan, planes):
            for y, row in enumerate(rows):
                scan[name][w.zy0 + y][w.zx0:w.zx0 + w.zone_columns] = row
    started = time.time()
    job.zones, settlements = zone_rows(job, scan)
    del scan
    print("  settlements and zones (%.0f s)" % (time.time() - started), file=sys.stderr)
    for row in settlements:
        key = grid.owner(*row["at"])
        if key is not None:
            job.settlements.setdefault(key, []).append(row)
    stats = {"blocks": 0, "areas": 0, "raster": 0, "area_bytes": 0, "chunks": 0, "cells": {}, "cycle": set(),
             "settlements": settlements, "largest": 0}  # fmt: skip
    for key, text, found in _pool_map(bake_chunk, keys, jobs, "bake"):
        for name in ("blocks", "areas", "raster", "area_bytes"):
            stats[name] += found[name]
        stats["largest"] = max(stats["largest"], found["raster"])
        stats["cycle"].update(found["cycle"])
        for z, counts in found["cells"].items():
            total = stats["cells"].setdefault(z, [0] * len(GROUNDS))
            stats["cells"][z] = [a + b for a, b in zip(total, counts)]
        if text is not None:
            stats["chunks"] += 1
            write(key, text)
    return stats


def road_way_ids(dump: Path, keys: Sequence[Key]) -> set:
    out: set = set()
    for key in keys:
        path = dump / ("chunk_%d_%d.roads" % key)
        if path.exists():
            data = path.read_bytes()
            out.update(struct.unpack("<%dq" % (len(data) // 8), data))
    return out


def stats_text(stats: dict, roads: set) -> str:
    kinds = {}
    for row in stats["settlements"]:
        kinds.setdefault(row["kind"], []).append(row["cells"] * HECTARES)
    names = {KIND_VILLAGE: "villages", KIND_LARGE_VILLAGE: "large villages", KIND_TOWN: "towns", KIND_CITY: "cities"}
    missing = len(stats["cycle"] - roads)
    lines = [
        "Town ground: %d chunks, %d blocks (%.1f MB packed, largest chunk %.2f MB), %d areas (%.1f MB)" % (
            stats["chunks"], stats["blocks"], stats["raster"] / 1e6, stats["largest"] / 1e6, stats["areas"],
            stats["area_bytes"] / 1e6),
        "  settlements: %s" % ", ".join("%d %s (%.0f ha)" % (len(v), names[k], sum(v)) for k, v in sorted(kinds.items())),
        "  cycle paths: %d ways, %d (%.1f %%) not in the committed roads" % (
            len(stats["cycle"]), missing, 100.0 * missing / max(1, len(stats["cycle"]))),
    ]  # fmt: skip
    for z, counts in sorted(stats["cells"].items()):
        total = sum(counts)
        lines.append("  zone %d %s: %.0f ha; %s" % (z, ZONES[z], total * 16 / 1e4, ", ".join(
            "%s %.1f %%" % (GROUNDS[g], 100.0 * n / total) for g, n in enumerate(counts) if n)))  # fmt: skip
    return "\n".join(lines)
