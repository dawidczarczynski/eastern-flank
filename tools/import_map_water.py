"""Real water geometry of maps (TASK-223b, ADR 0034): river reaches with flow direction and width, water polygons with
a level, bridges and fords. Python 3.8, stdlib only.

Source: the OpenStreetMap answers the importer already reads (no extra query): `waterway` ways, `natural=water` /
`waterway=riverbank` / `landuse=reservoir` areas (closed ways and multipolygon relations), ways tagged `bridge=*` and
`ford=*`. Tiles that repeat an element give the same result (elements are keyed by their OSM id).

Processing (`WaterCollector.build`), all in local metres (x east, y north of the layout origin), written with z south
(`ImportedMap.sample` frame) and one decimal:
- reaches: `river` / `canal` ways always, `stream` / `ditch` ways when named or tagged `width` >= 2 m, and the other
  (unnamed) ones when they touch or come within `KEEP_NEAR_WATER_M` of a kept water polygon or of such a kept way
  (TASK-223h: lake outlets and inlets are usually unnamed); ways tagged `tunnel=*` (not `no`) dropped, except a
  `tunnel=culvert` way of at most `CULVERT_MAX_M` (a road over the stream: dropping it cut the reach in two, TASK-223h). The vertex order is the OSM way order = downstream; a way is flipped only when it is
  tagged `flow_direction=backward|reverse|reversed` (no height guessing). Ways are joined end to end at a node where
  exactly one way ends and one starts (same class) into one reach; a reach whose bounding box reaches the map is kept
  from its first to its last vertex within `TRIM_MARGIN_M` of it (TASK-223h: joined through culverts a river can run
  for 100 km), then simplified (Douglas-Peucker, `SIMPLIFY_M`). Reach ids are the index in the list sorted by the first way id.
- polygons: outer ring + holes (islands), simplified like the reaches, outer ring counter-clockwise north up and holes
  clockwise, so the water is always on the left of an edge; dropped below `MIN_AREA_M2`. Level: the OSM `ele` tag, else
  the 10th percentile of the DEM along the shore ring, else none.
- width per reach vertex: the shortest chord through the vertex across a river-area polygon that covers it (not a lake,
  TASK-223h) (`chord_width`:
  the shortest of seven chords within +-30 degrees of the normal), else the `width` tag, else the class default.
- bridges: ways tagged `bridge=*` (not `no`) of roads and railways whose line crosses a reach or a polygon; position
  (midpoint along the way), length and way id. fords: `ford=*` ways (midpoint, length) and nodes (length 0, the way id of
  a road through the node, else 0).
Everything is sorted by its ids / coordinates, so the same answers give the same output whatever the element order.
"""
from __future__ import annotations

import base64
import math
import struct
import zlib
from typing import Callable, Dict, List, Optional, Sequence, Set, Tuple

import import_map_parcels as parcels
import import_map_trees as trees

Point = Tuple[float, float]

SIMPLIFY_M = 5.0
MIN_AREA_M2 = 25.0
# Scale of the map the water goes into (TASK-223b): the theatre file has a 2.5 MB budget and a 0.3 s load
# budget, so it keeps only lakes of 2 km2 and more and rivers of 15 km and more simplified to 250 m (hexes are 5 km); the tactical layer drops ponds
# under 0.5 ha (the chunks are read per contact battle).
OPERATIONAL_SIMPLIFY_M = 250.0
OPERATIONAL_MIN_AREA_M2 = 2_000_000.0
OPERATIONAL_MIN_REACH_M = 15_000.0
LAYER_MIN_AREA_M2 = 5_000.0
KEEP_MIN_WIDTH_M = 2.0  # an unnamed stream or ditch is kept when tagged this wide
TRIM_MARGIN_M = 2000.0  # a reach is cut this far beyond the map (Czarna Hancza leaves Lake Hancza 1.8 km off Suwalki)
CULVERT_MAX_M = 50.0  # a culvert this short stays part of its waterway
KEEP_NEAR_WATER_M = 30.0  # ... or when it comes this close to a kept polygon or a kept named / wide / river way
WIDTH_MIN_M, WIDTH_MAX_M = 1.0, 300.0
CLASS_CODES = {"stream": 0, "ditch": 1, "river": 2, "canal": 3}
CLASS_WIDTH_M = {"stream": 3.0, "ditch": 2.0, "river": 8.0, "canal": 10.0}
REVERSED_VALUES = ("backward", "reverse", "reversed")
FLAG_INTERMITTENT = 1
SOURCE_CLASS, SOURCE_TAG, SOURCE_POLYGON = 0, 1, 2  # where a vertex width came from
KIND_STILL, KIND_RIVER = 0, 1  # polygon kinds: a lake / pond, a river area
LEVEL_NONE, LEVEL_TAG, LEVEL_DEM = 0, 1, 2
BRIDGE_ROAD, BRIDGE_RAIL = 0, 1
CHORD_RADIUS_M = 150.0  # polygon edges farther than this from a vertex are not looked at
CHORD_ANGLES_DEG = (-30.0, -20.0, -10.0, 0.0, 10.0, 20.0, 30.0)
SHORE_STEP_M = 60.0
SHORE_SAMPLES = 300
LEVEL_PERCENTILE = 0.10
GRID_M = 100.0


def parse_tag_width(tags: Dict[str, str]) -> Optional[float]:
    """The `width` tag in metres ("12", "12 m", "12.5", a decimal comma) clamped to WIDTH_MIN_M..WIDTH_MAX_M, None for
    junk, zero and negative values."""
    raw = tags.get("width", "").strip().lower().replace(",", ".")
    if raw.endswith("m"):
        raw = raw[:-1].strip()
    try:
        value = float(raw)
    except ValueError:
        return None
    if not (value > 0.0 and math.isfinite(value)):
        return None
    return min(WIDTH_MAX_M, max(WIDTH_MIN_M, value))


def parse_ele(tags: Dict[str, str]) -> Optional[float]:
    raw = tags.get("ele", "").strip().lower().replace(",", ".")
    if raw.endswith("m"):
        raw = raw[:-1].strip()
    try:
        value = float(raw)
    except ValueError:
        return None
    return value if math.isfinite(value) else None


def _tagged(tags: Dict[str, str], key: str) -> bool:
    return tags.get(key, "no") not in ("", "no")


def simplify_indices(points: Sequence[Point], tolerance: float) -> List[int]:
    """Indices kept by Douglas-Peucker of an open line (both ends kept)."""
    n = len(points)
    if n <= 2:
        return list(range(n))
    keep = [False] * n
    keep[0] = keep[-1] = True
    stack = [(0, n - 1)]
    while stack:
        lo, hi = stack.pop()
        best, at = -1.0, lo
        for i in range(lo + 1, hi):
            d = parcels._segment_distance(points[i], points[lo], points[hi])
            if d > best:
                best, at = d, i
        if best > tolerance:
            keep[at] = True
            stack += [(lo, at), (at, hi)]
    return [i for i in range(n) if keep[i]]


def polyline_length(points: Sequence[Point]) -> float:
    return sum(math.hypot(points[k][0] - points[k - 1][0], points[k][1] - points[k - 1][1])
               for k in range(1, len(points)))  # fmt: skip


def _bbox(points: Sequence[Point]) -> Tuple[float, float, float, float]:
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    return min(xs), min(ys), max(xs), max(ys)


def _touches(box: Tuple[float, float, float, float], rect: Tuple[float, float, float, float]) -> bool:
    return box[2] >= rect[0] and box[0] <= rect[2] and box[3] >= rect[1] and box[1] <= rect[3]


def _cross(ax: float, ay: float, bx: float, by: float) -> float:
    return ax * by - ay * bx


def segments_cross(a: Point, b: Point, c: Point, d: Point) -> bool:
    """True when the segments a-b and c-d intersect (touching counts)."""
    d1 = _cross(b[0] - a[0], b[1] - a[1], c[0] - a[0], c[1] - a[1])
    d2 = _cross(b[0] - a[0], b[1] - a[1], d[0] - a[0], d[1] - a[1])
    d3 = _cross(d[0] - c[0], d[1] - c[1], a[0] - c[0], a[1] - c[1])
    d4 = _cross(d[0] - c[0], d[1] - c[1], b[0] - c[0], b[1] - c[1])
    return d1 * d2 <= 0.0 and d3 * d4 <= 0.0 and not (d1 == d2 == 0.0 and d3 == d4 == 0.0 and not _collinear_overlap(a, b, c, d))


def _collinear_overlap(a: Point, b: Point, c: Point, d: Point) -> bool:
    return (max(min(a[0], b[0]), min(c[0], d[0])) <= min(max(a[0], b[0]), max(c[0], d[0]))
            and max(min(a[1], b[1]), min(c[1], d[1])) <= min(max(a[1], b[1]), max(c[1], d[1])))  # fmt: skip


class SegmentGrid:
    """Segments (a, b, owner) hashed into square cells of GRID_M by their bounding boxes."""

    def __init__(self, cell: float = GRID_M) -> None:
        self.cell = cell
        self.cells: Dict[Tuple[int, int], List[int]] = {}
        self.segments: List[Tuple[Point, Point, int]] = []

    def add(self, a: Point, b: Point, owner: int) -> None:
        index = len(self.segments)
        self.segments.append((a, b, owner))
        c = self.cell
        for i in range(int(math.floor(min(a[0], b[0]) / c)), int(math.floor(max(a[0], b[0]) / c)) + 1):
            for j in range(int(math.floor(min(a[1], b[1]) / c)), int(math.floor(max(a[1], b[1]) / c)) + 1):
                self.cells.setdefault((i, j), []).append(index)

    def near(self, x: float, y: float, radius: float) -> List[int]:
        c = self.cell
        found: Set[int] = set()
        for i in range(int(math.floor((x - radius) / c)), int(math.floor((x + radius) / c)) + 1):
            for j in range(int(math.floor((y - radius) / c)), int(math.floor((y + radius) / c)) + 1):
                found.update(self.cells.get((i, j), ()))
        return sorted(found)

    def crossing(self, a: Point, b: Point) -> bool:
        """True when the segment a-b crosses any stored segment."""
        for k in self.near((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0, max(abs(b[0] - a[0]), abs(b[1] - a[1])) / 2.0 + 1.0):
            c, d, _ = self.segments[k]
            if segments_cross(a, b, c, d):
                return True
        return False


def _trim(points: Sequence[Point], rect: Tuple[float, float, float, float], margin: float) -> Tuple[int, int]:
    """First and last vertex index of the part of `points` whose segments touch `rect` grown by `margin` (the whole
    line when none does)."""
    grown = (rect[0] - margin, rect[1] - margin, rect[2] + margin, rect[3] + margin)
    hits = [i for i, (a, b) in enumerate(zip(points, points[1:])) if _touches(_bbox([a, b]), grown)]
    if not hits:
        return 0, len(points) - 1
    return hits[0], hits[-1] + 1


def _segment_distance(a: Point, b: Point, c: Point, d: Point) -> float:
    """Shortest distance between the segments a-b and c-d."""
    if segments_cross(a, b, c, d):
        return 0.0
    return min(parcels._segment_distance(a, c, d), parcels._segment_distance(b, c, d),
               parcels._segment_distance(c, a, b), parcels._segment_distance(d, a, b))  # fmt: skip


def _near_water(points: Sequence[Point], grid: SegmentGrid, polygons: Sequence[dict], radius: float) -> bool:
    """Whether the polyline `points` comes within `radius` of a segment in `grid` or lies in one of `polygons`."""
    for a, b in zip(points, points[1:]):
        half = max(abs(b[0] - a[0]), abs(b[1] - a[1])) / 2.0 + radius
        for k in grid.near((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0, half):
            c, d, _ = grid.segments[k]
            if _segment_distance(a, b, c, d) <= radius:
                return True
    first = points[0]
    for polygon in polygons:
        if _touches(_bbox(polygon["rings"][0]), (first[0], first[1], first[0], first[1])) and parcels._inside(
                polygon["rings"], *first):  # fmt: skip
            return True
    return False


def chord_width(grid: SegmentGrid, x: float, y: float, tangent: Point) -> Optional[float]:
    """Width of the water polygon (edges in `grid`, owner = polygon index, the water on the left of every edge) around
    (x, y): the shortest chord through the point of seven directions within +-30 degrees of the normal of `tangent`,
    None when no polygon within CHORD_RADIUS_M covers the point."""
    length = math.hypot(*tangent)
    if length == 0.0:
        return None
    nx, ny = -tangent[1] / length, tangent[0] / length
    edges = [grid.segments[k] for k in grid.near(x, y, CHORD_RADIUS_M)]
    if not edges:
        return None
    best: Optional[float] = None
    for deg in CHORD_ANGLES_DEG:
        r = math.radians(deg)
        dx, dy = nx * math.cos(r) - ny * math.sin(r), nx * math.sin(r) + ny * math.cos(r)
        ahead: Dict[int, Tuple[float, float]] = {}  # polygon -> (distance, exits water) of the first edge hit
        behind: Dict[int, Tuple[float, float]] = {}
        for a, b, owner in edges:
            ex, ey = b[0] - a[0], b[1] - a[1]
            denom = _cross(dx, dy, ex, ey)
            if abs(denom) < 1e-12:
                continue
            s = _cross(a[0] - x, a[1] - y, ex, ey) / denom
            u = _cross(a[0] - x, a[1] - y, dx, dy) / denom
            if not (0.0 <= u < 1.0) or abs(s) < 1e-6:
                continue
            side = ahead if s > 0.0 else behind
            hit = (abs(s), _cross(ex, ey, dx, dy) * (1.0 if s > 0.0 else -1.0))
            if owner not in side or hit[0] < side[owner][0]:
                side[owner] = hit
        for owner, (s1, sign1) in ahead.items():
            if sign1 < 0.0 and owner in behind and behind[owner][1] < 0.0:  # leaves the water both ways: inside
                chord = s1 + behind[owner][0]
                if best is None or chord < best:
                    best = chord
    return best


def percentile(values: Sequence[float], p: float) -> float:
    ordered = sorted(values)
    return ordered[int(math.floor(p * (len(ordered) - 1)))]


def densify_ring(ring: Sequence[Point], step: float, cap: int) -> List[Point]:
    """Points along a closed ring at most `step` apart (at most `cap` points: a coarser step beyond that)."""
    total = polyline_length(list(ring) + [ring[0]])
    step = max(step, total / cap) if total > 0.0 else step
    out: List[Point] = []
    for a, b in zip(ring, list(ring[1:]) + [ring[0]]):
        n = max(1, int(math.ceil(math.hypot(b[0] - a[0], b[1] - a[1]) / step)))
        out += [(a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n) for k in range(n)]
    return out


def _out(p: Point) -> Point:
    """Output frame: x east, z south, one decimal."""
    return (round(p[0], 1) + 0.0, round(-p[1], 1) + 0.0)


class WaterCollector:
    """Collects the water elements of OSM answers (`add`, one answer at a time) and builds the features (`build`)."""

    def __init__(self, project: Callable[[float, float], Point],
                 assemble_rings: Callable[[List[List[int]]], List[List[int]]],
                 simplify_m: float = SIMPLIFY_M, min_area_m2: float = MIN_AREA_M2,
                 min_reach_m: float = 0.0) -> None:  # fmt: skip
        self.min_reach_m = min_reach_m
        self.simplify_m = simplify_m
        self.min_area_m2 = min_area_m2
        self.project = project
        self.assemble_rings = assemble_rings
        self.ways: Dict[int, dict] = {}
        self.areas: Dict[Tuple[int, int], dict] = {}
        self.bridges: Dict[int, dict] = {}
        self.ford_ways: Dict[int, dict] = {}
        self.ford_nodes: Dict[int, dict] = {}

    def add(self, osm: dict) -> None:
        nodes: Dict[int, Tuple[float, float]] = {}
        ways: Dict[int, dict] = {}
        relations = []
        ford_nodes: Dict[int, Point] = {}
        for el in osm.get("elements", []):
            kind = el.get("type")
            if kind == "node":
                nodes[el["id"]] = (el["lat"], el["lon"])
                if _tagged(el.get("tags", {}), "ford"):
                    ford_nodes[el["id"]] = self.project(el["lat"], el["lon"])
            elif kind == "way":
                ways[el["id"]] = el
            elif kind == "relation":
                relations.append(el)

        def points_of(refs: Sequence[int]) -> List[Point]:
            return [self.project(*nodes[n]) for n in refs if n in nodes]

        for way_id, way in ways.items():
            tags = way.get("tags", {})
            refs = way.get("nodes", [])
            waterway = tags.get("waterway", "")
            if waterway in CLASS_CODES and tags.get("area") != "yes":
                if way_id not in self.ways and len(refs) >= 2 and all(n in nodes for n in refs):
                    points = points_of(refs)
                    culvert = tags.get("tunnel") == "culvert" and polyline_length(points) <= CULVERT_MAX_M
                    if culvert or not _tagged(tags, "tunnel"):
                        self.ways[way_id] = {"tags": tags, "nodes": list(refs), "points": points}
            if "bridge" in tags and _tagged(tags, "bridge") and ("highway" in tags or "railway" in tags):
                if way_id not in self.bridges and len(refs) >= 2:
                    self.bridges[way_id] = {"rail": "highway" not in tags, "points": points_of(refs)}
            if "highway" in tags and _tagged(tags, "ford") and way_id not in self.ford_ways and len(refs) >= 2:
                self.ford_ways[way_id] = {"points": points_of(refs)}
            if ford_nodes and "highway" in tags:
                for n in refs:
                    current = self.ford_nodes.get(n)
                    if n in ford_nodes and (current is None or current["way"] == 0 or way_id < current["way"]):
                        self.ford_nodes[n] = {"point": ford_nodes[n], "way": way_id}
        for n, point in ford_nodes.items():
            self.ford_nodes.setdefault(n, {"point": point, "way": 0})
        for way_id, way in ways.items():
            if way.get("nodes") and way["nodes"][0] == way["nodes"][-1] and len(way["nodes"]) >= 4:
                info = self._area_info(way.get("tags", {}))
                if info and (0, way_id) not in self.areas and all(n in nodes for n in way["nodes"]):
                    self.areas[(0, way_id)] = dict(info, rings=[points_of(way["nodes"])])
        for rel in relations:
            tags = rel.get("tags", {})
            info = self._area_info(tags) if tags.get("type") == "multipolygon" else None
            if not info or (1, rel["id"]) in self.areas:
                continue
            members = [ways[m["ref"]]["nodes"] for m in rel.get("members", [])
                       if m.get("type") == "way" and m.get("ref") in ways]  # fmt: skip
            rings = [points_of(ring) for ring in self.assemble_rings(members) if all(n in nodes for n in ring)]
            if rings:
                self.areas[(1, rel["id"])] = dict(info, rings=rings)

    @staticmethod
    def _area_info(tags: Dict[str, str]) -> Optional[dict]:
        if tags.get("waterway") == "riverbank":
            return {"kind": KIND_RIVER, "ele": parse_ele(tags)}
        if tags.get("natural") == "water" or tags.get("landuse") == "reservoir":
            river = tags.get("water") in ("river", "canal", "stream", "oxbow")
            return {"kind": KIND_RIVER if river else KIND_STILL, "ele": parse_ele(tags)}
        return None

    # -----------------------------------------------------------------------------------------------------------
    # Build.

    def _reaches(self, polygons: Sequence[dict] = ()) -> List[dict]:
        """The ways joined into reaches (full resolution, flow order), sorted by the first way id. An unnamed narrow
        stream / ditch is kept only near `polygons` (the kept water polygons) or a way kept on its own."""
        kept: Dict[int, dict] = {}
        minor: List[int] = []
        for way_id in sorted(self.ways):
            way = self.ways[way_id]
            tags = way["tags"]
            tag_width = parse_tag_width(tags)
            if tags["waterway"] in ("stream", "ditch") and not tags.get("name") and not (
                    tag_width is not None and tag_width >= KEEP_MIN_WIDTH_M):  # fmt: skip
                minor.append(way_id)
                continue
            nodes, points = list(way["nodes"]), list(way["points"])
            if tags.get("flow_direction", "") in REVERSED_VALUES:
                nodes.reverse()
                points.reverse()
            kept[way_id] = {"tags": tags, "nodes": nodes, "points": points, "width": tag_width}
        if minor:
            near = SegmentGrid()
            for way in kept.values():
                for a, b in zip(way["points"], way["points"][1:]):
                    near.add(a, b, 0)
            for polygon in polygons:
                for ring in polygon["rings"]:
                    for a, b in zip(ring, ring[1:] + ring[:1]):
                        near.add(a, b, 1)
            for way_id in minor:
                way = self.ways[way_id]
                if not _near_water(way["points"], near, polygons, KEEP_NEAR_WATER_M):
                    continue
                nodes, points = list(way["nodes"]), list(way["points"])
                if way["tags"].get("flow_direction", "") in REVERSED_VALUES:
                    nodes.reverse()
                    points.reverse()
                kept[way_id] = {"tags": way["tags"], "nodes": nodes, "points": points, "width": parse_tag_width(way["tags"])}
        starting: Dict[int, List[int]] = {}
        ending: Dict[int, List[int]] = {}
        for way_id, way in kept.items():
            starting.setdefault(way["nodes"][0], []).append(way_id)
            ending.setdefault(way["nodes"][-1], []).append(way_id)

        def follower(way_id: int) -> Optional[int]:
            node = kept[way_id]["nodes"][-1]
            if len(ending.get(node, ())) == 1 and len(starting.get(node, ())) == 1:
                nxt = starting[node][0]
                if nxt != way_id and kept[nxt]["tags"]["waterway"] == kept[way_id]["tags"]["waterway"]:
                    return nxt
            return None

        has_predecessor = {follower(w) for w in kept} - {None}
        used: Set[int] = set()
        chains: List[List[int]] = []
        for way_id in sorted(kept):
            if way_id in has_predecessor or way_id in used:
                continue
            chain = [way_id]
            used.add(way_id)
            while True:
                nxt = follower(chain[-1])
                if nxt is None or nxt in used:
                    break
                chain.append(nxt)
                used.add(nxt)
            chains.append(chain)
        for way_id in sorted(kept):  # rings of ways with no start
            if way_id not in used:
                chain = [way_id]
                used.add(way_id)
                while True:
                    nxt = follower(chain[-1])
                    if nxt is None or nxt in used:
                        break
                    chain.append(nxt)
                    used.add(nxt)
                chains.append(chain)
        reaches = []
        for chain in chains:
            points: List[Point] = []
            tag_widths: List[Optional[float]] = []
            for k, way_id in enumerate(chain):
                way = kept[way_id]
                part = way["points"][1:] if k else way["points"]
                points += part
                tag_widths += [way["width"]] * len(part)
            first = kept[chain[0]]["tags"]
            reaches.append({
                "first": chain[0], "class": first["waterway"], "name": next(
                    (kept[w]["tags"]["name"] for w in chain if kept[w]["tags"].get("name")), ""),
                "intermittent": any(kept[w]["tags"].get("intermittent") == "yes" for w in chain),
                "points": points, "tag_widths": tag_widths})  # fmt: skip
        reaches.sort(key=lambda r: r["first"])
        return reaches

    def _polygons(self, rect: Tuple[float, float, float, float],
                  dem_at: Optional[Callable[[float, float], Optional[float]]]) -> List[dict]:  # fmt: skip
        found: Dict[tuple, dict] = {}
        for key in sorted(self.areas):
            area = self.areas[key]
            for polygon in trees.group_rings(area["rings"]):
                if not _touches(_bbox(polygon[0]), rect):
                    continue
                rings: List[List[Point]] = []
                for index, ring in enumerate(polygon):
                    cleaned = parcels._simplify_ring(parcels._clean_ring(ring), self.simplify_m)
                    if len(cleaned) < 3 or parcels._signed_area(cleaned) == 0.0:
                        if index == 0:
                            rings = []
                            break
                        continue
                    if (parcels._signed_area(cleaned) < 0.0) == (index == 0):  # outer: counter-clockwise, holes: clockwise
                        cleaned.reverse()
                    rings.append([(round(x, 1), round(y, 1)) for x, y in cleaned])
                if not rings or abs(parcels._signed_area(rings[0])) - sum(abs(parcels._signed_area(r)) for r in rings[1:]) < self.min_area_m2:
                    continue
                rings = [parcels._start_at_min([(round(x * 10), round(y * 10)) for x, y in r]) for r in rings]
                rings = [[(x / 10.0, y / 10.0) for x, y in r] for r in rings]  # start at the lowest vertex (stable)
                rings[1:] = sorted(rings[1:])
                outer = tuple(rings[0])
                entry = dict(kind=area["kind"], ele=area["ele"], rings=rings)
                if outer not in found or (len(rings), rings) > (len(found[outer]["rings"]), found[outer]["rings"]):
                    if outer in found and found[outer]["ele"] is not None and entry["ele"] is None:
                        entry["ele"], entry["kind"] = found[outer]["ele"], found[outer]["kind"]
                    found[outer] = entry
        polygons = [found[k] for k in sorted(found)]
        for polygon in polygons:
            level, source = None, LEVEL_NONE
            if polygon["ele"] is not None:
                level, source = polygon["ele"], LEVEL_TAG
            elif dem_at is not None:
                heights = [h for h in (dem_at(x, y) for x, y in densify_ring(polygon["rings"][0], SHORE_STEP_M,
                                                                              SHORE_SAMPLES)) if h is not None]  # fmt: skip
                if heights:
                    level, source = percentile(heights, LEVEL_PERCENTILE), LEVEL_DEM
            polygon["level"], polygon["level_source"] = (round(level, 1) if level is not None else 0.0), source
        return polygons

    def build(self, rect: Tuple[float, float, float, float],
              dem_at: Optional[Callable[[float, float], Optional[float]]] = None) -> dict:  # fmt: skip
        """The features of the map whose hexes span `rect` = (x0, y0, x1, y1) in local metres (x east, y north):
        {"reaches": [...], "polygons": [...], "bridges": [...], "fords": [...]} in the output frame (z south)."""
        polygons = self._polygons(rect, dem_at)
        edges = SegmentGrid()
        river_edges = SegmentGrid()  # chord widths come from river areas only, a lake's chord is no river width
        for index, polygon in enumerate(polygons):
            for ring in polygon["rings"]:
                for a, b in zip(ring, ring[1:] + ring[:1]):
                    edges.add(a, b, index)
                    if polygon["kind"] == KIND_RIVER:
                        river_edges.add(a, b, index)
        reaches = []
        lines = SegmentGrid()
        for reach in self._reaches(polygons):
            full = reach["points"]
            if not _touches(_bbox(full), rect):
                continue
            if self.min_reach_m and sum(math.dist(a, b) for a, b in zip(full, full[1:])) < self.min_reach_m:
                continue
            first, last = _trim(full, rect, TRIM_MARGIN_M)
            full = full[first:last + 1]
            kept = simplify_indices(full, self.simplify_m)
            points = [full[i] for i in kept]
            tag_widths = [reach["tag_widths"][first + i] for i in kept]
            if len(points) < 2:
                continue
            widths: List[float] = []
            sources: List[int] = []
            for i, (x, y) in enumerate(points):
                before, after = points[max(0, i - 1)], points[min(len(points) - 1, i + 1)]
                chord = chord_width(river_edges, x, y, (after[0] - before[0], after[1] - before[1])) if river_edges.segments else None
                if chord is not None:
                    widths.append(round(max(WIDTH_MIN_M, chord), 1))
                    sources.append(SOURCE_POLYGON)
                elif tag_widths[i] is not None:
                    widths.append(round(tag_widths[i], 1))
                    sources.append(SOURCE_TAG)
                else:
                    widths.append(CLASS_WIDTH_M[reach["class"]])
                    sources.append(SOURCE_CLASS)
            reaches.append({"first": reach["first"], "class": CLASS_CODES[reach["class"]], "name": reach["name"],
                            "flags": FLAG_INTERMITTENT if reach["intermittent"] else 0, "points": points,
                            "widths": widths, "width_sources": sources})  # fmt: skip
        for index, reach in enumerate(reaches):
            for a, b in zip(reach["points"], reach["points"][1:]):
                lines.add(a, b, index)
        features: dict = {"reaches": [], "polygons": [], "bridges": [], "fords": []}
        for index, reach in enumerate(reaches):
            features["reaches"].append({
                "id": index, "class": reach["class"], "name": reach["name"], "flags": reach["flags"],
                "points": [_out(p) for p in reach["points"]], "widths": reach["widths"],
                "width_sources": reach["width_sources"]})  # fmt: skip
        for index, polygon in enumerate(polygons):
            features["polygons"].append({"id": index, "kind": polygon["kind"], "level": polygon["level"],
                                         "level_source": polygon["level_source"],
                                         "rings": [[_out(p) for p in ring] for ring in polygon["rings"]]})  # fmt: skip
        for way_id in sorted(self.bridges):
            bridge = self.bridges[way_id]
            points = bridge["points"]
            if len(points) < 2 or not self._crosses_water(points, lines, edges, polygons):
                continue
            mid = self._midpoint(points)
            if rect[0] <= mid[0] <= rect[2] and rect[1] <= mid[1] <= rect[3]:
                features["bridges"].append({"way": way_id, "kind": BRIDGE_RAIL if bridge["rail"] else BRIDGE_ROAD,
                                            "position": _out(mid), "length": round(polyline_length(points), 1)})  # fmt: skip
        for way_id in sorted(self.ford_ways):
            points = self.ford_ways[way_id]["points"]
            mid = self._midpoint(points)
            if rect[0] <= mid[0] <= rect[2] and rect[1] <= mid[1] <= rect[3]:
                features["fords"].append({"way": way_id, "position": _out(mid), "length": round(polyline_length(points), 1)})
        for node in sorted(self.ford_nodes):
            ford = self.ford_nodes[node]
            x, y = ford["point"]
            if rect[0] <= x <= rect[2] and rect[1] <= y <= rect[3]:
                features["fords"].append({"way": ford["way"], "position": _out(ford["point"]), "length": 0.0})
        features["fords"].sort(key=lambda f: (f["position"], f["way"]))
        return features

    @staticmethod
    def _midpoint(points: Sequence[Point]) -> Point:
        half = polyline_length(points) / 2.0
        walked = 0.0
        for a, b in zip(points, points[1:]):
            seg = math.hypot(b[0] - a[0], b[1] - a[1])
            if walked + seg >= half and seg > 0.0:
                t = (half - walked) / seg
                return a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            walked += seg
        return points[0]

    @staticmethod
    def _crosses_water(points: Sequence[Point], lines: SegmentGrid, edges: SegmentGrid, polygons: Sequence[dict]) -> bool:
        for a, b in zip(points, points[1:]):
            if lines.crossing(a, b) or edges.crossing(a, b):
                return True
        mid = WaterCollector._midpoint(points)
        for polygon in polygons:
            if _touches(_bbox(polygon["rings"][0]), (mid[0], mid[1], mid[0], mid[1])) and parcels._inside(
                    polygon["rings"], *mid):  # fmt: skip
                return True
        return False


# ---------------------------------------------------------------------------------------------------------------
# Chunks of a tactical layer.


def chunk_features(features: dict, rect: Tuple[float, float, float, float], owns: Callable[[Point], bool]) -> dict:
    """The part of `features` (output frame, z south) for one layer chunk whose loose rectangle is `rect` =
    (x0, z0, x1, z1): of every reach the runs of consecutive vertices whose segments touch the rectangle (each with
    the index of its first vertex in the whole reach: runs of neighbouring chunks share vertices, so the reach is
    rebuilt by (id, vertex index)); the polygons whose bounding box touches it (whole); the bridges and fords for
    which `owns(position)` holds (each belongs to exactly one chunk)."""
    part: dict = {"reaches": [], "polygons": [], "bridges": [], "fords": []}
    for reach in features["reaches"]:
        points = reach["points"]
        if not _touches(_bbox(points), rect):
            continue
        start = None
        for k in range(len(points) - 1):
            a, b = points[k], points[k + 1]
            hit = _touches((min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])), rect)
            if hit and start is None:
                start = k
            if start is not None and (not hit or k == len(points) - 2):
                end = k + 2 if hit else k + 1
                part["reaches"].append(dict(reach, start=start, points=points[start:end],
                                            widths=reach["widths"][start:end],
                                            width_sources=reach["width_sources"][start:end]))  # fmt: skip
                start = None
    for polygon in features["polygons"]:
        if _touches(_bbox(polygon["rings"][0]), rect):
            part["polygons"].append(polygon)
    part["bridges"] = [b for b in features["bridges"] if owns(b["position"])]
    part["fords"] = [f for f in features["fords"] if owns(f["position"])]
    return part


def join_runs(runs: Sequence[dict]) -> Dict[int, List[Point]]:
    """Inverse of the run split: reach id -> the vertices rebuilt from runs by (id, start) (for tests and tools)."""
    out: Dict[int, Dict[int, Point]] = {}
    for run in runs:
        for k, p in enumerate(run["points"]):
            out.setdefault(run["id"], {})[run.get("start", 0) + k] = p
    return {i: [v[k] for k in sorted(v)] for i, v in out.items()}


# ---------------------------------------------------------------------------------------------------------------
# Output (the `WaterGeometry` resource, src/core/data/water_geometry.gd).

SCRIPT_ID = "2_water"
SUB_ID = "water_1"
SCRIPT_PATH = "res://src/core/data/water_geometry.gd"


def _list(values: Sequence[object]) -> str:
    return ", ".join(str(v) for v in values)


def _vectors(points: Sequence[Point]) -> str:
    return ", ".join("%s, %s" % (x, z) for x, z in points)


def _quoted(text: str) -> str:
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"')


PACK_MAGIC = b"WGZ1"


def _decimetre_steps(lines: Sequence[Sequence[Point]]) -> Tuple[List[int], List[int]]:
    """x and z of every point in whole decimetres, each line's first point absolute, the others as steps."""
    xs: List[int] = []
    zs: List[int] = []
    for line in lines:
        px = pz = 0
        for k, (x, z) in enumerate(line):
            dx, dz = int(round(x * 10.0)), int(round(z * 10.0))
            xs.append(dx if k == 0 else dx - px)
            zs.append(dz if k == 0 else dz - pz)
            px, pz = dx, dz
    return xs, zs


def pack_geometry(reaches: Sequence[dict], polygons: Sequence[dict]) -> bytes:
    """The packed vertex arrays of a `WaterGeometry` (layer chunks; the text made the theatre layer much bigger).
    Little-endian: magic PACK_MAGIC, uint32 body size, zlib (level 9) of the body: uint32 reaches R, uint32 reach
    points RP, uint32 rings G, uint32 ring points GP, int32[R] reach sizes, int32[G] ring sizes, int32[RP] x,
    int32[RP] z (decimetres, each reach's first point absolute, then steps), float32[RP] widths, uint8[RP] width
    sources, int32[GP] x, int32[GP] z (per ring as the reaches). GDScript: `WaterGeometry._unpack`."""
    rings = [r for p in polygons for r in p["rings"]]
    rx, rz = _decimetre_steps([r["points"] for r in reaches])
    gx, gz = _decimetre_steps(rings)
    widths = [w for r in reaches for w in r["widths"]]
    sources = [w for r in reaches for w in r["width_sources"]]
    body = b"".join([
        struct.pack("<IIII", len(reaches), len(rx), len(rings), len(gx)),
        struct.pack("<%di" % len(reaches), *[len(r["points"]) for r in reaches]),
        struct.pack("<%di" % len(rings), *[len(r) for r in rings]),
        struct.pack("<%di" % len(rx), *rx), struct.pack("<%di" % len(rz), *rz),
        struct.pack("<%df" % len(widths), *widths), bytes(sources),
        struct.pack("<%di" % len(gx), *gx), struct.pack("<%di" % len(gz), *gz),
    ])  # fmt: skip
    return PACK_MAGIC + struct.pack("<I", len(body)) + zlib.compress(body, 9)


def unpack_geometry(data: bytes) -> dict:
    """Inverse of `pack_geometry`: {"reach_sizes", "reach_points", "reach_widths" (float32), "reach_width_sources",
    "ring_sizes", "ring_points"} (points in whole decimetres, for tests and tools)."""
    if data[:4] != PACK_MAGIC:
        raise ValueError("not a packed water block")
    body = zlib.decompress(data[8:])
    n, rp, g, gp = struct.unpack_from("<IIII", body, 0)
    at = 16

    def take(fmt: str, count: int, size: int) -> list:
        nonlocal at
        values = list(struct.unpack_from("<%d%s" % (count, fmt), body, at))
        at += count * size
        return values

    reach_sizes, ring_sizes = take("i", n, 4), take("i", g, 4)
    rx, rz = take("i", rp, 4), take("i", rp, 4)
    widths, sources = take("f", rp, 4), take("B", rp, 1)
    gx, gz = take("i", gp, 4), take("i", gp, 4)

    def points(sizes: List[int], xs: List[int], zs: List[int]) -> List[Point]:
        out: List[Point] = []
        k = 0
        for size in sizes:
            px = pz = 0
            for j in range(size):
                px = xs[k] if j == 0 else px + xs[k]
                pz = zs[k] if j == 0 else pz + zs[k]
                out.append((px / 10.0, pz / 10.0))
                k += 1
        return out

    return {"reach_sizes": reach_sizes, "reach_points": points(reach_sizes, rx, rz), "reach_widths": widths,
            "reach_width_sources": sources, "ring_sizes": ring_sizes, "ring_points": points(ring_sizes, gx, gz)}  # fmt: skip


def water_fields(features: dict, packed: bool = False) -> List[str]:
    """The property lines of a `WaterGeometry` sub-resource (see its doc comment); empty groups are left out. With
    `packed` (layer chunks) the vertex arrays go into one `packed` block (`pack_geometry`)."""
    lines: List[str] = []
    reaches, polygons = features["reaches"], features["polygons"]
    if reaches:
        lines += [
            "reach_ids = PackedInt32Array(%s)" % _list([r["id"] for r in reaches]),
            "reach_starts = PackedInt32Array(%s)" % _list([r.get("start", 0) for r in reaches]),
            "reach_classes = PackedInt32Array(%s)" % _list([r["class"] for r in reaches]),
            "reach_flags = PackedInt32Array(%s)" % _list([r["flags"] for r in reaches]),
            "reach_names = PackedStringArray(%s)" % ", ".join(_quoted(r["name"]) for r in reaches),
        ]
        if not packed:
            lines[2:2] = ["reach_sizes = PackedInt32Array(%s)" % _list([len(r["points"]) for r in reaches])]
            lines += [
                "reach_points = PackedVector2Array(%s)" % _vectors([p for r in reaches for p in r["points"]]),
                "reach_widths = PackedFloat32Array(%s)" % _list([w for r in reaches for w in r["widths"]]),
                "reach_width_sources = PackedByteArray(%s)" % _list([s for r in reaches for s in r["width_sources"]]),
            ]
    if polygons:
        lines += [
            "polygon_ids = PackedInt32Array(%s)" % _list([p["id"] for p in polygons]),
            "polygon_kinds = PackedInt32Array(%s)" % _list([p["kind"] for p in polygons]),
            "polygon_levels = PackedFloat32Array(%s)" % _list([p["level"] for p in polygons]),
            "polygon_level_sources = PackedByteArray(%s)" % _list([p["level_source"] for p in polygons]),
            "polygon_ring_counts = PackedInt32Array(%s)" % _list([len(p["rings"]) for p in polygons]),
        ]
        if not packed:
            lines += [
                "ring_sizes = PackedInt32Array(%s)" % _list([len(r) for p in polygons for r in p["rings"]]),
                "ring_points = PackedVector2Array(%s)" % _vectors([q for p in polygons for r in p["rings"] for q in r]),
            ]
    if packed and (reaches or polygons):
        lines += ['packed = PackedByteArray("%s")' % base64.b64encode(pack_geometry(reaches, polygons)).decode("ascii")]
    if features["bridges"]:
        bridges = features["bridges"]
        lines += [
            "bridge_way_ids = PackedInt64Array(%s)" % _list([b["way"] for b in bridges]),
            "bridge_kinds = PackedInt32Array(%s)" % _list([b["kind"] for b in bridges]),
            "bridge_positions = PackedVector2Array(%s)" % _vectors([b["position"] for b in bridges]),
            "bridge_lengths = PackedFloat32Array(%s)" % _list([b["length"] for b in bridges]),
        ]
    if features["fords"]:
        fords = features["fords"]
        lines += [
            "ford_way_ids = PackedInt64Array(%s)" % _list([f["way"] for f in fords]),
            "ford_positions = PackedVector2Array(%s)" % _vectors([f["position"] for f in fords]),
            "ford_lengths = PackedFloat32Array(%s)" % _list([f["length"] for f in fords]),
        ]
    return lines


def has_features(features: Optional[dict]) -> bool:
    return bool(features) and any(features[k] for k in ("reaches", "polygons", "bridges", "fords"))


def inject(lines: List[str], features: Optional[dict], packed: bool = False) -> None:
    """Adds the water as a sub-resource to the text lines of a `.tres` (header, ext_resource lines, `[resource]`,
    properties, trailing empty line) and links it as `water`, the vertex arrays `packed` (layer chunks) or as text;
    does nothing without features."""
    if not has_features(features):
        return
    header = lines[0]
    steps = int(header.split("load_steps=")[1].split()[0])
    lines[0] = header.replace("load_steps=%d" % steps, "load_steps=%d" % (steps + 2))
    first_ext = next(i for i, line in enumerate(lines) if line.startswith("[ext_resource"))
    lines.insert(first_ext + 1, '[ext_resource type="Script" path="%s" id="%s"]' % (SCRIPT_PATH, SCRIPT_ID))
    at = lines.index("[resource]")
    lines[at:at] = ['[sub_resource type="Resource" id="%s"]' % SUB_ID, 'script = ExtResource("%s")' % SCRIPT_ID,
                    *water_fields(features, packed), ""]  # fmt: skip
    lines[-1:-1] = ['water = SubResource("%s")' % SUB_ID]


def water_stats(features: dict) -> str:
    """One line for the import log and the task notes."""
    reaches, polygons = features["reaches"], features["polygons"]
    sources = [s for r in reaches for s in r["width_sources"]]
    return ("Water: %d reaches, %.1f km, %d vertices (widths: %d polygon, %d tag, %d class); %d polygons "
            "(%d with a level: %d tagged, %d from the DEM), %.1f km2; %d bridges; %d fords" % (
                len(reaches), sum(polyline_length(r["points"]) for r in reaches) / 1000.0, len(sources),
                sources.count(SOURCE_POLYGON), sources.count(SOURCE_TAG), sources.count(SOURCE_CLASS), len(polygons),
                sum(1 for p in polygons if p["level_source"]), sum(1 for p in polygons if p["level_source"] == LEVEL_TAG),
                sum(1 for p in polygons if p["level_source"] == LEVEL_DEM),
                sum(abs(parcels._signed_area(p["rings"][0])) - sum(abs(parcels._signed_area(r)) for r in p["rings"][1:])
                    for p in polygons) / 1e6, len(features["bridges"]), len(features["fords"])))  # fmt: skip
