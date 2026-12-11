"""Real buildings of the tactical layer (TASK-193, ADR 0043): footprints and tags of the OSM buildings, per layer
chunk. Python 3.8, stdlib only. Modelled on import_map_trees.py (OSM features) and import_map_water.py (packed
layer chunks).

Source: OpenStreetMap, the building tiles `<cache>/osm/bu1_<lat>_<lon>_<deg>.json` (`buildings_query`: every
`building=*` and `building:part=*` way and relation and the `man_made=silo|storage_tank|tower|chimney|water_tower`
nodes, ways and relations, tags and inline geometry, `out geom`), on the grid of the land-use / road tiles; fetched
one by one, retried and resumable, `--offline` fails naming a missing tile. (`bd1_*` are the border tiles of
TASK-113, hence `bu1`.) The game never goes online; only the processed footprints are committed.

Processing (`BuildingCollector`), per element (tiles that repeat an element give it once, keyed by type and id):
- rings: a closed way is one outer ring; a `type=multipolygon` relation joins its outer / inner member ways end to
  end into rings, grouped into polygons (outer + its holes, `trees.group_rings`); each outer of a relation is its own
  footprint (`part` index); a `man_made` node is a point; unclosed ways and other relations (`type=building`
  groups: their outline and parts are tagged ways) are skipped and counted;
- every vertex is projected to the layer frame (x east, z south of tile (0, 0)'s centre) and snapped to whole
  decimetres (0.1 m); consecutive repeats are removed and each ring is simplified (Douglas-Peucker, `SIMPLIFY_M`,
  anchored on a corner);
- dropped and counted: rings under 3 vertices, self-intersecting outer rings (`bow_tie`), outer rings under
  `MIN_AREA_M2` (`small`); a bad or tiny hole is dropped alone;
- winding as the parcels and water: the outer ring counter-clockwise seen from above with north up, holes clockwise;
- tags: normalised ids from data/map/building_tags.tres (`read_tag_tables`, the one source of truth also loaded by
  the game as `BuildingTags`): type (`building` / `building:part`, or the `man_made` value when `building` is
  missing or `yes`), `building:levels`, `height` (decimetres), `building:material`, `roof:shape`, `roof:material`,
  `roof:colour` (0xRRGGBB); 0 = untagged or unknown. Raw strings are not kept. Missing tags stay 0: defaulting them
  is TASK-194 / TASK-196, not the importer.
- a stable id per footprint: `osm_id * 1024 + kind * 256 + part` (kind 0 way, 1 relation, 2 node; part = the index of
  the outer ring of a relation, < 256), the same in every chunk.
A footprint is stored in every layer chunk that holds a hex under one of its outer vertices or its bounding box
corners (`chunk_buildings`), so a border-crossing building is in each of them with the same id and consumers dedupe.
Within a chunk the buildings are sorted by 512 m cell (row-major), then by their first vertex and id: the same
answers give the same bytes whatever the element order.

Layer chunks store the buildings packed (`BuildingGeometry.packed`, `pack_buildings`): magic PACK_MAGIC, uint32 body
size, zlib (level 9) of the body (little-endian): uint32 buildings N, uint32 rings R, uint32 points P, int64[N] ids,
uint8[N] types, flags, levels, materials, roof shapes, roof materials, int32[N] heights (dm), int32[N] roof colours,
int32[N] ring counts, int32[R] ring sizes, int32[P] x, int32[P] z in decimetres, every point the step from the point
before it in the block (the first one absolute: one running sum over all rings, which GDScript decodes in one flat
loop). GDScript: `BuildingGeometry._unpack` / `pack`.
"""
from __future__ import annotations

import base64
import json
import math
import re
import struct
import zlib
from pathlib import Path
from typing import Callable, Dict, Iterable, List, Optional, Sequence, Tuple

import import_map_trees as trees

Point = Tuple[float, float]
DmPoint = Tuple[int, int]

BUILDINGS_QUERY_VERSION = "bu1"  # building tile files (`bd1` are the border tiles of TASK-113)
BUILDINGS_PAUSE_S = 5.0  # between two building tile downloads: the public Overpass server is shared
MAN_MADE = ("silo", "storage_tank", "tower", "chimney", "water_tower")
SIMPLIFY_M = 0.2  # Douglas-Peucker tolerance of a footprint ring (after the 0.1 m snap)
MIN_AREA_M2 = 4.0  # outer rings below this are dropped (slivers, mapping errors)
MIN_HOLE_M2 = 1.0  # holes below this are dropped (the building is kept)
SORT_CELL_DM = 5120  # 512 m: buildings of a chunk are sorted by this cell first (small steps between them)
MAX_PARTS = 256  # outer rings of one relation that get their own id
KIND_WAY, KIND_RELATION, KIND_NODE = 0, 1, 2
FLAG_PART = 1  # a `building:part` (drawn instead of its outline, TASK-196)
FLAG_POINT = 2  # a point (a `man_made` node): one ring of one vertex
TAGS_PATH = Path(__file__).resolve().parent.parent / "data" / "map" / "building_tags.tres"
PACK_MAGIC = b"BGZ1"
SCRIPT_ID = "4_buildings"
SUB_ID = "buildings_1"
SCRIPT_PATH = "res://src/core/data/building_geometry.gd"
# Raw tags counted by `coverage` (ADR 0043).
COVERAGE_KEYS = ("building:levels", "height", "building:material", "roof:shape", "roof:material", "roof:colour",
                 "start_date")  # fmt: skip


# ---------------------------------------------------------------------------------------------------------------
# OSM input.


def buildings_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one building tile: every `building=*` / `building:part=*` way and relation and the
    `man_made` structures of MAN_MADE (nodes, ways, relations), with their tags and inline geometry (`out geom`:
    no separate node list)."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    return "\n".join([
        "[out:json][timeout:900][maxsize:2000000000];",
        "(",
        '  wr["building"](%s);' % bbox,
        '  wr["building:part"](%s);' % bbox,
        '  nwr["man_made"~"^(%s)$"](%s);' % ("|".join(MAN_MADE), bbox),
        ");",
        "out geom qt;",
    ])  # fmt: skip


def buildings_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (BUILDINGS_QUERY_VERSION, lat, lon, deg))


# ---------------------------------------------------------------------------------------------------------------
# Tag tables (data/map/building_tags.tres, `BuildingTags`).


def _packed_values(text: str, key: str, kind: str) -> list:
    match = re.search(r"^%s = %s\((.*)\)$" % (re.escape(key), kind), text, re.M)
    if match is None:
        raise ValueError("%s has no %s" % (TAGS_PATH, key))
    body = match.group(1)
    if kind == "PackedStringArray":
        return [s.replace('\\"', '"').replace("\\\\", "\\") for s in re.findall(r'"((?:[^"\\]|\\.)*)"', body)]
    return [int(v) for v in body.split(",") if v.strip()]


def read_tag_tables(path: Path = TAGS_PATH) -> dict:
    """The tables of `BuildingTags` as {"types": {value: id}, "materials", "roof_shapes", "roof_materials",
    "colours": {name: rgb}}: each entry's canonical value and its aliases ("wood|timber") map to its index."""
    text = path.read_text(encoding="utf-8")
    tables: dict = {}
    for key in ("types", "materials", "roof_shapes", "roof_materials"):
        values = _packed_values(text, key, "PackedStringArray")
        if not values or values[0] != "":
            raise ValueError("%s: %s does not start with the untagged entry" % (path, key))
        tables[key] = {name: index for index, entry in enumerate(values) if index for name in entry.split("|")}
    names = _packed_values(text, "colour_names", "PackedStringArray")
    rgb = _packed_values(text, "colour_values", "PackedInt32Array")
    if len(names) != len(rgb):
        raise ValueError("%s: colour names and values differ in length" % path)
    tables["colours"] = dict(zip(names, rgb))
    tables["type_names"] = {index: entry.split("|")[0] for index, entry in
                            enumerate(_packed_values(text, "types", "PackedStringArray"))}  # fmt: skip
    return tables


def normalise(value: str) -> str:
    """As `BuildingTags.normalise`: lower case, trimmed, spaces and "-" as "_"."""
    return value.strip().lower().replace(" ", "_").replace("-", "_")


def _number(text: Optional[str]) -> Optional[float]:
    """The leading number of a tag value ("7.5", "7,5 m", "12m"); None for junk or a list."""
    if not text:
        return None
    match = re.match(r"^\s*(-?\d+(?:[.,]\d+)?)\s*(m|metres|meters)?\s*$", text)
    return float(match.group(1).replace(",", ".")) if match else None


def parse_colour(value: Optional[str], names: Dict[str, int]) -> int:
    """0xRRGGBB of a `roof:colour` value ("#aa3322", "#a32", a named colour of the table); 0 when untagged or
    unknown, a tagged black as 0x010101."""
    if not value:
        return 0
    text = value.strip().lower()
    rgb: Optional[int] = None
    if re.match(r"^#[0-9a-f]{6}$", text):
        rgb = int(text[1:], 16)
    elif re.match(r"^#[0-9a-f]{3}$", text):
        rgb = int("".join(c * 2 for c in text[1:]), 16)
    else:
        rgb = names.get(normalise(text))
    if rgb is None:
        return 0
    return rgb or 0x010101


def building_tags(tags: Dict[str, str], tables: dict) -> dict:
    """The stored tag ids of one element (see the module doc)."""
    part = "building" not in tags and "building:part" in tags
    value = normalise(tags.get("building:part" if part else "building", ""))
    man_made = tags.get("man_made", "")
    if value in ("", "yes") and man_made in MAN_MADE:
        value = man_made
    levels = _number(tags.get("building:levels"))
    height = _number(tags.get("height"))
    return {
        "type": tables["types"].get(value, 0),
        "flags": FLAG_PART if part else 0,
        "levels": 0 if levels is None or levels <= 0 else min(255, int(math.floor(levels + 0.5))),
        "height_dm": 0 if height is None or height <= 0 else min(65535, max(1, int(math.floor(height * 10.0 + 0.5)))),
        "material": tables["materials"].get(normalise(tags.get("building:material", "")), 0),
        "roof_shape": tables["roof_shapes"].get(normalise(tags.get("roof:shape", "")), 0),
        "roof_material": tables["roof_materials"].get(normalise(tags.get("roof:material", "")), 0),
        "roof_colour": parse_colour(tags.get("roof:colour", tags.get("roof:color")), tables["colours"]),
    }


def _wanted(tags: Dict[str, str]) -> bool:
    return "building" in tags or "building:part" in tags or tags.get("man_made", "") in MAN_MADE


# ---------------------------------------------------------------------------------------------------------------
# Geometry (decimetre rings, x east, z south).


def _snap(points: Iterable[Point]) -> List[DmPoint]:
    """Whole decimetres of (x east, y north) metres as (x, z south); consecutive repeats and the closing repeat
    removed."""
    out: List[DmPoint] = []
    for x, y in points:
        p = (int(math.floor(x * 10.0 + 0.5)), int(math.floor(-y * 10.0 + 0.5)))
        if not out or out[-1] != p:
            out.append(p)
    while len(out) > 1 and out[0] == out[-1]:
        out.pop()
    return out


def signed_area_dm(ring: Sequence[DmPoint]) -> float:
    """Shoelace sum in square decimetres; in (x, z south) a counter-clockwise ring seen north up is negative."""
    return 0.5 * sum(ring[k - 1][0] * ring[k][1] - ring[k][0] * ring[k - 1][1] for k in range(len(ring)))


def area_m2(ring: Sequence[DmPoint]) -> float:
    return abs(signed_area_dm(ring)) / 100.0


def _segment_distance(p: DmPoint, a: DmPoint, b: DmPoint) -> float:
    dx, dz = b[0] - a[0], b[1] - a[1]
    length2 = dx * dx + dz * dz
    t = 0.0 if length2 == 0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dz) / length2))
    return math.hypot(p[0] - a[0] - t * dx, p[1] - a[1] - t * dz)


def simplify_ring(ring: Sequence[DmPoint], tolerance_dm: float) -> List[DmPoint]:
    """Douglas-Peucker of a closed ring, anchored on the vertex farthest from the mean point (a true corner); the
    vertices keep their ring order and the ring starts where it started."""
    n = len(ring)
    if n <= 3:
        return list(ring)
    mx, mz = sum(p[0] for p in ring) / n, sum(p[1] for p in ring) / n
    start = max(range(n), key=lambda k: ((ring[k][0] - mx) ** 2 + (ring[k][1] - mz) ** 2, -k))
    order = [(start + k) % n for k in range(n)] + [start]
    keep = [False] * len(order)
    keep[0] = keep[-1] = True
    stack = [(0, len(order) - 1)]
    while stack:
        lo, hi = stack.pop()
        best, at = -1.0, lo
        for i in range(lo + 1, hi):
            d = _segment_distance(ring[order[i]], ring[order[lo]], ring[order[hi]])
            if d > best:
                best, at = d, i
        if best > tolerance_dm:
            keep[at] = True
            stack += [(lo, at), (at, hi)]
    kept = {order[i] for i in range(len(order)) if keep[i]}
    return [ring[k] for k in range(n) if k in kept]


def _cross(o: DmPoint, a: DmPoint, b: DmPoint) -> int:
    return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])


def _segments_meet(a: DmPoint, b: DmPoint, c: DmPoint, d: DmPoint) -> bool:
    """Whether the closed segments a-b and c-d share a point (exact on integers)."""
    d1, d2, d3, d4 = _cross(c, d, a), _cross(c, d, b), _cross(a, b, c), _cross(a, b, d)
    if ((d1 > 0 > d2) or (d1 < 0 < d2)) and ((d3 > 0 > d4) or (d3 < 0 < d4)):
        return True

    def on(p: DmPoint, q: DmPoint, r: DmPoint) -> bool:
        return min(p[0], q[0]) <= r[0] <= max(p[0], q[0]) and min(p[1], q[1]) <= r[1] <= max(p[1], q[1])

    return ((d1 == 0 and on(c, d, a)) or (d2 == 0 and on(c, d, b)) or (d3 == 0 and on(a, b, c))
            or (d4 == 0 and on(a, b, d)))  # fmt: skip


def self_intersects(ring: Sequence[DmPoint]) -> bool:
    """Whether two non-adjacent edges of the closed ring meet (a bow-tie, a figure eight, a spike back onto
    itself)."""
    n = len(ring)
    if n < 4:
        return False
    edges = [(ring[k], ring[(k + 1) % n]) for k in range(n)]
    boxes = [(min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])) for a, b in edges]
    order = sorted(range(n), key=lambda k: boxes[k][0])
    active: List[int] = []
    for i in order:
        x0 = boxes[i][0]
        active = [j for j in active if boxes[j][2] >= x0]
        for j in active:
            if abs(i - j) in (1, n - 1):
                continue
            if boxes[i][1] > boxes[j][3] or boxes[j][1] > boxes[i][3]:
                continue
            if _segments_meet(edges[i][0], edges[i][1], edges[j][0], edges[j][1]):
                return True
        active.append(i)
    return False


def finish_polygon(rings: Sequence[Sequence[Point]], counts: Dict[str, int]) -> Optional[List[List[DmPoint]]]:
    """The stored rings of one footprint (outer first, then its holes sorted) from rings in local metres (x east,
    y north), or None when it is dropped (`counts` gets the reason)."""
    out: List[List[DmPoint]] = []
    tolerance = SIMPLIFY_M * 10.0
    for index, raw in enumerate(rings):
        ring = simplify_ring(_snap(raw), tolerance)
        outer = index == 0
        if len(ring) >= 4 and self_intersects(ring):
            if outer:
                counts["bow_tie"] = counts.get("bow_tie", 0) + 1
                return None
            continue
        if len(ring) < 3 or signed_area_dm(ring) == 0.0:
            if outer:
                counts["degenerate"] = counts.get("degenerate", 0) + 1
                return None
            continue
        if area_m2(ring) < (MIN_AREA_M2 if outer else MIN_HOLE_M2) - 1e-9:
            if outer:
                counts["small"] = counts.get("small", 0) + 1
                return None
            continue
        if (signed_area_dm(ring) < 0.0) != outer:
            ring.reverse()
        out.append(ring)
    out[1:] = sorted(out[1:])
    return out


# ---------------------------------------------------------------------------------------------------------------
# Collection.


def _geometry(points: Sequence[dict]) -> List[Tuple[float, float]]:
    return [(p["lat"], p["lon"]) for p in points if p is not None and "lat" in p]


class BuildingCollector:
    """Gathers the footprints of the building tiles (`add` one answer at a time) in the layer frame; elements that
    several tiles repeat are kept once. `project(lat, lon)` gives local metres (x east, y north); `keep(rings)`
    (decimetres, z south) tells whether a footprint reaches the layer. `seen` (element keys `id * 4 + kind`) can be
    shared by the collectors of several tiles, so a theatre import holds one tile's footprints at a time."""

    def __init__(self, project: Callable[[float, float], Point], tables: dict,
                 keep: Optional[Callable[[List[List[DmPoint]]], bool]] = None,
                 seen: Optional[set] = None) -> None:  # fmt: skip
        self.project = project
        self.tables = tables
        self.keep = keep
        self.seen: set = set() if seen is None else seen
        self.buildings: List[dict] = []
        self.counts: Dict[str, int] = {}

    def _count(self, key: str) -> None:
        self.counts[key] = self.counts.get(key, 0) + 1

    def _store(self, osm_id: int, kind: int, part: int, tags: dict, rings: List[List[DmPoint]]) -> None:
        if self.keep is not None and not self.keep(rings):
            self._count("outside")
            return
        building = dict(tags)
        building["id"] = osm_id * 1024 + kind * 256 + part
        building["rings"] = rings
        self.buildings.append(building)

    def add(self, osm: dict) -> None:
        for el in sorted(osm.get("elements", []), key=lambda e: ({"node": 0, "way": 1, "relation": 2}.get(
                e.get("type"), 3), e.get("id", 0))):  # fmt: skip
            kind = {"way": KIND_WAY, "relation": KIND_RELATION, "node": KIND_NODE}.get(el.get("type", ""))
            tags = el.get("tags", {})
            if kind is None or not _wanted(tags) or el["id"] * 4 + kind in self.seen:
                continue
            self.seen.add(el["id"] * 4 + kind)
            stored = building_tags(tags, self.tables)
            if kind == KIND_NODE:
                if tags.get("man_made", "") not in MAN_MADE:
                    continue
                x, y = self.project(el["lat"], el["lon"])
                stored["flags"] |= FLAG_POINT
                self._store(el["id"], kind, 0, stored, [_snap([(x, y)])])
                continue
            if kind == KIND_WAY:
                points = _geometry(el.get("geometry", []))
                if len(points) < 4 or points[0] != points[-1]:
                    self._count("unclosed")
                    continue
                polygons = [[points]]
            else:
                if tags.get("type") != "multipolygon":
                    self._count("other_relation")
                    continue
                lines = [_geometry(m.get("geometry", [])) for m in el.get("members", [])
                         if m.get("type") == "way" and m.get("role", "") in ("outer", "inner", "")]  # fmt: skip
                closed = _assemble(lines)
                if not closed:
                    self._count("unclosed")
                    continue
                polygons = trees.group_rings(closed)
            for part, polygon in enumerate(polygons):
                if part >= MAX_PARTS:
                    self._count("too_many_parts")
                    break
                rings = finish_polygon([[self.project(lat, lon) for lat, lon in r] for r in polygon], self.counts)
                if rings is not None:
                    self._store(el["id"], kind, part, stored, rings)

    def build(self) -> dict:
        """{"buildings": [...] sorted by id, "dropped": {reason: count}}. A footprint whose outer ring another one of
        the same kind (part or not) already has - a way tagged like the multipolygon it is the outer of - is kept
        once: the one with more holes, then the lower id (`duplicate`)."""
        by_outer: Dict[tuple, dict] = {}
        for b in sorted(self.buildings, key=lambda b: b["id"]):
            key = (b["flags"], tuple(sorted(b["rings"][0])))
            old = by_outer.get(key)
            if old is None or len(b["rings"]) > len(old["rings"]):
                by_outer[key] = b
            if old is not None:
                self._count("duplicate")
        return {"buildings": sorted(by_outer.values(), key=lambda b: b["id"]),
                "dropped": dict(sorted(self.counts.items()))}  # fmt: skip


def _assemble(lines: List[List[Tuple[float, float]]]) -> List[List[Tuple[float, float]]]:
    """Closed rings (lat, lon) from member way geometries joined end to end; the closing point is dropped."""
    unused = [list(w) for w in lines if len(w) >= 2]
    rings = []
    while unused:
        ring = unused.pop(0)
        while ring[0] != ring[-1]:
            for k, way in enumerate(unused):
                if way[0] == ring[-1]:
                    ring.extend(way[1:])
                elif way[-1] == ring[-1]:
                    ring.extend(reversed(way[:-1]))
                else:
                    continue
                unused.pop(k)
                break
            else:
                break
        if ring[0] == ring[-1] and len(ring) >= 4:
            rings.append(ring[:-1])
    return rings


# ---------------------------------------------------------------------------------------------------------------
# Chunks and output.


def sort_key(building: dict) -> tuple:
    x, z = building["rings"][0][0]
    return (z // SORT_CELL_DM, x // SORT_CELL_DM, z, x, building["id"])


def pack_buildings(buildings: Sequence[dict]) -> bytes:
    """The packed `BuildingGeometry` of `buildings` in their order (format in the module doc)."""
    rings = [r for b in buildings for r in b["rings"]]
    xs: List[int] = []
    zs: List[int] = []
    px = pz = 0
    for ring in rings:
        for x, z in ring:
            xs.append(x - px)
            zs.append(z - pz)
            px, pz = x, z
    n = len(buildings)

    def column(key: str) -> bytes:
        return bytes(b[key] for b in buildings)

    body = b"".join([
        struct.pack("<III", n, len(rings), len(xs)),
        struct.pack("<%dq" % n, *[b["id"] for b in buildings]),
        column("type"), column("flags"), column("levels"), column("material"), column("roof_shape"),
        column("roof_material"),
        struct.pack("<%di" % n, *[b["height_dm"] for b in buildings]),
        struct.pack("<%di" % n, *[b["roof_colour"] for b in buildings]),
        struct.pack("<%di" % n, *[len(b["rings"]) for b in buildings]),
        struct.pack("<%di" % len(rings), *[len(r) for r in rings]),
        struct.pack("<%di" % len(xs), *xs), struct.pack("<%di" % len(zs), *zs),
    ])  # fmt: skip
    return PACK_MAGIC + struct.pack("<I", len(body)) + zlib.compress(body, 9)


def unpack_buildings(data: bytes) -> List[dict]:
    """Inverse of `pack_buildings` (for tests and tools)."""
    if data[:4] != PACK_MAGIC:
        raise ValueError("not a packed buildings block")
    body = zlib.decompress(data[8:])
    n, r, p = struct.unpack_from("<III", body, 0)
    at = 12

    def take(fmt: str, count: int, size: int) -> list:
        nonlocal at
        values = list(struct.unpack_from("<%d%s" % (count, fmt), body, at))
        at += count * size
        return values

    ids = take("q", n, 8)
    columns = {key: take("B", n, 1) for key in ("type", "flags", "levels", "material", "roof_shape", "roof_material")}
    heights, colours, ring_counts = take("i", n, 4), take("i", n, 4), take("i", n, 4)
    ring_sizes = take("i", r, 4)
    xs, zs = take("i", p, 4), take("i", p, 4)
    rings: List[List[DmPoint]] = []
    k = 0
    px = pz = 0
    for size in ring_sizes:
        ring = []
        for _ in range(size):
            px, pz = px + xs[k], pz + zs[k]
            ring.append((px, pz))
            k += 1
        rings.append(ring)
    out = []
    first = 0
    for i in range(n):
        building = {key: columns[key][i] for key in columns}
        building.update({"id": ids[i], "height_dm": heights[i], "roof_colour": colours[i],
                         "rings": rings[first:first + ring_counts[i]]})  # fmt: skip
        first += ring_counts[i]
        out.append(building)
    return out


def chunk_index(buildings: Sequence[dict], chunk_of: Callable[[int, int], Optional[Tuple[int, int]]]) -> Dict[
        Tuple[int, int], List[dict]]:  # fmt: skip
    """chunk key -> the buildings stored in it (sorted, `sort_key`): every chunk that `chunk_of(x_dm, z_dm)` gives
    for an outer vertex or a bounding box corner of a building (None = off the layer); buildings in no chunk are
    left out."""
    out: Dict[Tuple[int, int], List[dict]] = {}
    for building in buildings:
        outer = building["rings"][0]
        xs, zs = [p[0] for p in outer], [p[1] for p in outer]
        probes = list(outer) + [(min(xs), min(zs)), (max(xs), min(zs)), (min(xs), max(zs)), (max(xs), max(zs))]
        keys = {chunk_of(x, z) for x, z in probes}
        keys.discard(None)
        for key in keys:
            out.setdefault(key, []).append(building)
    for key in out:
        out[key].sort(key=sort_key)
    return out


def inject(lines: List[str], buildings: Sequence[dict]) -> None:
    """Adds the buildings as a packed `BuildingGeometry` sub-resource to the text lines of a chunk `.tres` (header,
    ext_resource lines, `[resource]`, properties, trailing empty line) and links it as `buildings`; nothing without
    buildings."""
    if not buildings:
        return
    header = lines[0]
    steps = int(header.split("load_steps=")[1].split()[0])
    lines[0] = header.replace("load_steps=%d" % steps, "load_steps=%d" % (steps + 2))
    last_ext = max(i for i, line in enumerate(lines) if line.startswith("[ext_resource"))
    lines.insert(last_ext + 1, '[ext_resource type="Script" path="%s" id="%s"]' % (SCRIPT_PATH, SCRIPT_ID))
    packed = base64.b64encode(pack_buildings(buildings)).decode("ascii")
    at = lines.index("[resource]")
    lines[at:at] = ['[sub_resource type="Resource" id="%s"]' % SUB_ID, 'script = ExtResource("%s")' % SCRIPT_ID,
                    'packed = PackedByteArray("%s")' % packed, ""]  # fmt: skip
    lines[-1:-1] = ['buildings = SubResource("%s")' % SUB_ID]


# ---------------------------------------------------------------------------------------------------------------
# Statistics.


def footprint_area_m2(building: dict) -> float:
    rings = building["rings"]
    if building["flags"] & FLAG_POINT:
        return 0.0
    return area_m2(rings[0]) - sum(area_m2(r) for r in rings[1:])


_RECORD_HEAD = ">IIIIQ"  # sort key: cell z, cell x, z, x (each + 2**31), id (+ 2**63)
_RECORD_TAGS = "<6BiiH"  # type, flags, levels, material, roof shape, roof material, height, colour, rings


def encode_record(building: dict) -> bytes:
    """A building as compact bytes whose byte order is `sort_key` order (a theatre import keeps every chunk's
    buildings this way until the chunk is written)."""
    x, z = building["rings"][0][0]
    o = 1 << 31
    rings = building["rings"]
    return b"".join([
        struct.pack(_RECORD_HEAD, z // SORT_CELL_DM + o, x // SORT_CELL_DM + o, z + o, x + o, building["id"] + (1 << 63)),
        struct.pack(_RECORD_TAGS, building["type"], building["flags"], building["levels"], building["material"],
                    building["roof_shape"], building["roof_material"], building["height_dm"], building["roof_colour"],
                    len(rings)),
        struct.pack("<%dI" % len(rings), *[len(r) for r in rings]),
        struct.pack("<%di" % (2 * sum(len(r) for r in rings)), *[v for r in rings for p in r for v in p]),
    ])  # fmt: skip


def decode_record(data: bytes) -> dict:
    """Inverse of `encode_record`."""
    head = struct.calcsize(_RECORD_HEAD)
    building_id = struct.unpack_from(_RECORD_HEAD, data, 0)[4] - (1 << 63)
    t, f, lv, m, rs, rm, h, c, n = struct.unpack_from(_RECORD_TAGS, data, head)
    at = head + struct.calcsize(_RECORD_TAGS)
    sizes = struct.unpack_from("<%dI" % n, data, at)
    at += 4 * n
    values = struct.unpack_from("<%di" % (2 * sum(sizes)), data, at)
    rings, k = [], 0
    for size in sizes:
        rings.append([(values[k + 2 * j], values[k + 2 * j + 1]) for j in range(size)])
        k += 2 * size
    return {"type": t, "flags": f, "levels": lv, "material": m, "roof_shape": rs, "roof_material": rm,
            "height_dm": h, "roof_colour": c, "id": building_id, "rings": rings}  # fmt: skip


class BuildingStats:
    """Statistics of an import, gathered one tile at a time: counts by type, stored tag coverage, area, points vs
    footprints, dropped counts; `text(chunk_counts)` gives the lines for the log and the task notes."""

    TAGGED = ("levels", "height_dm", "material", "roof_shape", "roof_material", "roof_colour")

    def __init__(self, tables: dict) -> None:
        self.tables = tables
        self.total = self.points = self.parts = self.holes = self.vertices = 0
        self.area_m2 = 0.0
        self.by_type: Dict[int, int] = {}
        self.tagged = {k: 0 for k in self.TAGGED}
        self.dropped: Dict[str, int] = {}

    def add(self, features: dict) -> None:
        for b in features["buildings"]:
            self.total += 1
            self.by_type[b["type"]] = self.by_type.get(b["type"], 0) + 1
            self.points += bool(b["flags"] & FLAG_POINT)
            self.parts += bool(b["flags"] & FLAG_PART)
            self.holes += len(b["rings"]) > 1
            self.vertices += sum(len(r) for r in b["rings"])
            self.area_m2 += footprint_area_m2(b)
            for k in self.TAGGED:
                self.tagged[k] += bool(b[k])
        for k, n in features["dropped"].items():
            self.dropped[k] = self.dropped.get(k, 0) + n

    def text(self, chunk_counts: Optional[Dict[Tuple[int, int], int]] = None) -> str:
        names = self.tables["type_names"]
        top = sorted(self.by_type.items(), key=lambda kv: (-kv[1], kv[0]))[:10]

        def share(key: str) -> str:
            return "%s %d (%.1f %%)" % (key, self.tagged[key], 100.0 * self.tagged[key] / self.total if self.total
                                        else 0.0)  # fmt: skip

        lines = [
            "Buildings: %d (%d footprints, %d points, %d parts, %d with holes), %.1f ha of footprints, %d vertices" % (
                self.total, self.total - self.points, self.points, self.parts, self.holes, self.area_m2 / 1e4,
                self.vertices),
            "  by type: %s" % ", ".join("%s %d" % (names.get(t, "?") or "untagged", n) for t, n in top),
            "  tagged: %s" % ", ".join(share(k) for k in self.TAGGED),
            "  dropped: %s" % (", ".join("%s %d" % kv for kv in sorted(self.dropped.items())) or "none"),
        ]  # fmt: skip
        if chunk_counts:
            dense = sorted(chunk_counts.items(), key=lambda kv: (-kv[1], kv[0]))[:5]
            lines.append("  most buildings: %s" % ", ".join("chunk_%d_%d %d" % (k[0], k[1], n) for k, n in dense))
        return "\n".join(lines)


def coverage(paths: Sequence[Path]) -> dict:
    """Raw tag coverage of building tiles (ADR 0043): elements once by type and id; {"total", "keys": {key: n},
    "roof_material_or_colour", "values": {building value: n}, "man_made": {value: n}, "parts"}."""
    seen: set = set()
    keys = {k: 0 for k in COVERAGE_KEYS}
    values: Dict[str, int] = {}
    man_made: Dict[str, int] = {}
    total = parts = either = 0
    for path in paths:
        with open(path, encoding="utf-8") as f:
            osm = json.load(f)
        for el in osm.get("elements", []):
            tags = el.get("tags", {})
            key = (el.get("type"), el.get("id"))
            if not _wanted(tags) or key in seen:
                continue
            seen.add(key)
            total += 1
            if "building" in tags:
                values[tags["building"]] = values.get(tags["building"], 0) + 1
            else:
                parts += "building:part" in tags
            if tags.get("man_made") in MAN_MADE:
                man_made[tags["man_made"]] = man_made.get(tags["man_made"], 0) + 1
            for k in COVERAGE_KEYS:
                keys[k] += k in tags or (k == "roof:colour" and "roof:color" in tags)
            either += "roof:material" in tags or "roof:colour" in tags or "roof:color" in tags
    return {"total": total, "keys": keys, "roof_material_or_colour": either, "parts": parts,
            "values": dict(sorted(values.items(), key=lambda kv: (-kv[1], kv[0]))), "man_made": man_made}  # fmt: skip


if __name__ == "__main__":
    import sys

    if len(sys.argv) > 2 and sys.argv[1] == "--coverage":
        print(json.dumps(coverage([Path(p) for p in sys.argv[2:]]), indent=1))
    else:
        print("Usage: python3 tools/import_map_buildings.py --coverage <bu1 tile files...>", file=sys.stderr)
        sys.exit(2)
