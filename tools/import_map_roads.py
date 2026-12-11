"""Real road geometry of maps (TASK-202): every OSM road way as a polyline with class, surface, width and flags.
Python 3.8, stdlib only. Modelled on import_map_water.py (reaches): same frame, same chunk scheme.

Source: the OpenStreetMap answers the importer already reads (no extra query); the ways are those that make the hex
road links (`line_kind` of the profile). Elements are keyed by their OSM id, so tiles that repeat a way give one run.

Per way (`RoadCollector.build`), all in metres, written with x east, z south (`ImportedMap.sample` frame), one decimal:
- class id from `highway` (motorway / trunk 1, primary 2, secondary / tertiary 3, residential / unclassified 4,
  service / track 5, path / footway / cycleway 6; `*_link` = parent class; unknown 0) and surface id from `surface`
  (asphalt / paved / concrete 1, gravel / compacted / fine_gravel 2, dirt / ground / earth / unpaved / grass / sand 3;
  none / unknown 0 = the class default);
- width: the `width` tag (metres, clamped WIDTH_MIN_M..WIDTH_MAX_M), else `lanes` x LANE_WIDTH_M, else the class
  default (`CLASS_WIDTH_M`, mirrors data/visuals/road_styles.tres, a test checks it);
- flags: bridge, tunnel, oneway (`oneway=-1` and `-1` reversed: the points then run along the traffic), OSM `layer`;
- the points are simplified (Douglas-Peucker) between the pinned vertices (way ends and every node shared with another
  way, so junctions stay exactly where the OSM nodes are), then cut to the map (`split_runs`): only runs of
  consecutive vertices whose segments touch the rectangle are kept, each with the index of its first vertex in the
  whole way (runs of neighbouring layer chunks share vertices, the way is rebuilt by (id, vertex index)).
Everything is sorted by (way id, start), so the same answers give the same output whatever the element order.

Layer chunks store the runs packed (`inject(..., packed=True)`, `RoadGeometry.packed`): the text arrays made the
theatre layer three times its size. Format (little-endian): magic PACK_MAGIC, uint32 size of the body, then zlib
(level 9) of the body: uint32 runs N, uint32 points P, int64[N] way ids, int32[N] starts, int32[N] sizes,
float32[N] widths, uint8[N] classes, surfaces, width sources, flags, layers + 5, then int32[P] x and int32[P] z in
decimetres, each run's first point absolute and the others as the step from the point before (`pack_runs`,
`unpack_runs`; GDScript: `RoadGeometry._unpack`).
"""
from __future__ import annotations

import base64
import struct
import zlib
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import import_map_parcels as parcels
import import_map_water as water

Point = Tuple[float, float]
Rect = Tuple[float, float, float, float]

CLASS_IDS = {"motorway": 1, "trunk": 1, "primary": 2, "secondary": 3, "tertiary": 3, "residential": 4,
             "unclassified": 4, "service": 5, "track": 5, "path": 6, "footway": 6, "cycleway": 6}  # fmt: skip
SURFACE_IDS = {"asphalt": 1, "paved": 1, "concrete": 1, "gravel": 2, "compacted": 2, "fine_gravel": 2,
               "dirt": 3, "ground": 3, "earth": 3, "unpaved": 3, "grass": 3, "sand": 3}  # fmt: skip
CLASS_WIDTH_M = {0: 5.0, 1: 7.5, 2: 8.5, 3: 5.0, 4: 4.5, 5: 3.0, 6: 1.5}
WIDTH_MIN_M, WIDTH_MAX_M = 1.5, 30.0
LANE_WIDTH_M = 3.5
SOURCE_CLASS, SOURCE_TAG, SOURCE_LANES = 0, 1, 2  # RoadGeometry.WidthSource
FLAG_BRIDGE, FLAG_TUNNEL, FLAG_ONEWAY = 1, 2, 4
SIMPLIFY_M = 1.0
LAYER_SIMPLIFY_M = 2.0
CLIP_MARGIN_M = 20.0  # a run is kept when it comes this close to the map


def _highway(tags: Dict[str, str]) -> str:
    highway = tags.get("highway", "").strip().lower()
    return highway[: -len("_link")] if highway.endswith("_link") else highway


def class_id(tags: Dict[str, str]) -> int:
    return CLASS_IDS.get(_highway(tags), 0)


def surface_id(tags: Dict[str, str]) -> int:
    return SURFACE_IDS.get(tags.get("surface", "").strip().lower(), 0)


def _positive(raw: str) -> Optional[float]:
    raw = raw.strip().lower().replace(",", ".")
    if raw.endswith("m"):
        raw = raw[:-1].strip()
    try:
        value = float(raw)
    except ValueError:
        return None
    return value if value > 0.0 and value < float("inf") else None


def road_width(tags: Dict[str, str]) -> Tuple[float, int]:
    """(width in metres, SOURCE_*): `width` tag > `lanes` x 3.5 m > the class default."""
    tagged = _positive(tags.get("width", ""))
    if tagged is not None:
        return round(min(WIDTH_MAX_M, max(WIDTH_MIN_M, tagged)), 1), SOURCE_TAG
    lanes = _positive(tags.get("lanes", ""))
    if lanes is not None:
        return round(min(WIDTH_MAX_M, max(WIDTH_MIN_M, int(lanes) * LANE_WIDTH_M)), 1), SOURCE_LANES
    return CLASS_WIDTH_M[class_id(tags)], SOURCE_CLASS


def _is(tags: Dict[str, str], key: str) -> bool:
    return key in tags and tags[key].strip().lower() not in ("", "no", "false", "0")


def oneway(tags: Dict[str, str]) -> int:
    """1 = oneway along the way, -1 = against it, 0 = both ways."""
    value = tags.get("oneway", "").strip().lower()
    if value == "-1":
        return -1
    if value in ("yes", "true", "1") or tags.get("junction") == "roundabout":
        return 1
    return 0


def road_layer(tags: Dict[str, str]) -> int:
    try:
        return max(-5, min(5, int(float(tags.get("layer", "0")))))
    except ValueError:
        return 0


def _out(p: Point) -> Point:
    """Output frame: x east, z south, one decimal."""
    return (round(p[0], 1) + 0.0, round(-p[1], 1) + 0.0)


def simplify_pinned(points: Sequence[Point], pinned: Sequence[bool], tolerance: float) -> List[int]:
    """Indices kept by Douglas-Peucker between pinned vertices (every pinned vertex is kept)."""
    n = len(points)
    stops = [i for i in range(n) if pinned[i] or i in (0, n - 1)]
    kept: List[int] = []
    for a, b in zip(stops, stops[1:]):
        kept += [a + k for k in water.simplify_indices(points[a:b + 1], tolerance)][:-1]
    kept.append(stops[-1])
    return kept


class RoadCollector:
    """Collects the road ways of OSM answers (`add`, one answer at a time) and builds the runs (`build`)."""

    def __init__(self, project: Callable[[float, float], Point], accepts: Callable[[Dict[str, str]], bool],
                 simplify_m: float = SIMPLIFY_M, bounds: Optional[Rect] = None) -> None:  # fmt: skip
        """`bounds` (x0, y0, x1, y1 in the projected frame, y north): ways whose bounding box misses it are dropped
        while reading (a whole theatre of footways would not fit in memory otherwise)."""
        self.bounds = bounds
        self.project = project
        self.accepts = accepts
        self.simplify_m = simplify_m
        self.ways: Dict[int, dict] = {}

    def add(self, osm: dict) -> None:
        nodes: Dict[int, Tuple[float, float]] = {}
        ways = []
        for el in osm.get("elements", []):
            if el.get("type") == "node":
                nodes[el["id"]] = (el["lat"], el["lon"])
            elif el.get("type") == "way":
                ways.append(el)
        for way in ways:
            tags = way.get("tags", {})
            refs = way.get("nodes", [])
            if way["id"] in self.ways or "highway" not in tags or not self.accepts(tags):
                continue
            if len(refs) >= 2 and all(n in nodes for n in refs):
                points = [self.project(*nodes[n]) for n in refs]
                if self.bounds is not None and not _touches(_bbox(points), self.bounds):
                    continue
                self.ways[way["id"]] = {"tags": tags, "nodes": list(refs), "points": points}

    def build(self, rect: Optional[Rect] = None) -> dict:
        """{"runs": [...]}: one dict per run with id, start, points (output frame), class, surface, width,
        width_source, flags, layer; `rect` (x0, z0, x1, z1, output frame) cuts the ways to the map."""
        uses: Dict[int, int] = {}
        for way in self.ways.values():
            for node in way["nodes"]:
                uses[node] = uses.get(node, 0) + 1
        runs: List[dict] = []
        for way_id in sorted(self.ways):
            way = self.ways[way_id]
            tags = way["tags"]
            direction = oneway(tags)
            nodes, points = way["nodes"], way["points"]
            if direction < 0:
                nodes, points = nodes[::-1], points[::-1]
            pinned = [uses[n] > 1 for n in nodes]
            keep = simplify_pinned(points, pinned, self.simplify_m)
            kept = [_out(points[i]) for i in keep]
            dedup = [p for k, p in enumerate(kept) if k == 0 or p != kept[k - 1]]
            if len(dedup) < 2:
                continue
            width, source = road_width(tags)
            flags = ((FLAG_BRIDGE if _is(tags, "bridge") else 0) | (FLAG_TUNNEL if _is(tags, "tunnel") else 0)
                     | (FLAG_ONEWAY if direction else 0))  # fmt: skip
            runs.append({"id": way_id, "start": 0, "points": dedup, "class": class_id(tags),
                         "surface": surface_id(tags), "width": width, "width_source": source, "flags": flags,
                         "layer": road_layer(tags)})  # fmt: skip
        features = {"runs": runs}
        return split_features(features, rect, CLIP_MARGIN_M) if rect else features


def _bbox(points: Sequence[Point]) -> Rect:
    xs, ys = [p[0] for p in points], [p[1] for p in points]
    return (min(xs), min(ys), max(xs), max(ys))


def _touches(box: Rect, rect: Rect) -> bool:
    return not (box[2] < rect[0] or box[0] > rect[2] or box[3] < rect[1] or box[1] > rect[3])


def split_runs(runs: Sequence[dict], rect: Rect) -> List[dict]:
    """The runs of consecutive vertices of `runs` (output frame) whose segments touch `rect`, each with the index of
    its first vertex in the whole way (`start` of the source run plus the offset)."""
    out: List[dict] = []
    for run in runs:
        points = run["points"]
        start = None
        for k in range(len(points) - 1):
            a, b = points[k], points[k + 1]
            hit = _touches((min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])), rect)
            if hit and start is None:
                start = k
            if start is not None and (not hit or k == len(points) - 2):
                end = k + 2 if hit else k + 1
                out.append(dict(run, start=run["start"] + start, points=points[start:end]))
                start = None
    return out


def split_features(features: dict, rect: Rect, margin: float = 0.0) -> dict:
    """`features` cut to the rectangle grown by `margin`."""
    grown = (rect[0] - margin, rect[1] - margin, rect[2] + margin, rect[3] + margin)
    return {"runs": split_runs(features["runs"], grown)}


def chunk_features(features: dict, rect: Rect) -> dict:
    """The part of `features` for one layer chunk whose loose rectangle is `rect` (see import_map.chunk_water)."""
    return {"runs": split_runs(features["runs"], rect)}


def join_runs(runs: Sequence[dict]) -> Dict[int, List[Point]]:
    """Inverse of the run split: way id -> the vertices rebuilt from runs by (id, start) (for tests and tools)."""
    out: Dict[int, Dict[int, Point]] = {}
    for run in runs:
        for k, p in enumerate(run["points"]):
            out.setdefault(run["id"], {})[run["start"] + k] = p
    return {i: [v[k] for k in sorted(v)] for i, v in out.items()}


# ---------------------------------------------------------------------------------------------------------------
# Output (the `RoadGeometry` resource, src/core/data/road_geometry.gd).

SCRIPT_ID = "3_roads"
SUB_ID = "roads_1"
SCRIPT_PATH = "res://src/core/data/road_geometry.gd"


def _list(values: Sequence[object]) -> str:
    return ", ".join(str(v) for v in values)


def road_fields(features: dict) -> List[str]:
    """The property lines of a `RoadGeometry` sub-resource (see its doc comment)."""
    runs = features["runs"]
    if not runs:
        return []
    return [
        "run_way_ids = PackedInt64Array(%s)" % _list([r["id"] for r in runs]),
        "run_starts = PackedInt32Array(%s)" % _list([r["start"] for r in runs]),
        "run_sizes = PackedInt32Array(%s)" % _list([len(r["points"]) for r in runs]),
        "run_classes = PackedInt32Array(%s)" % _list([r["class"] for r in runs]),
        "run_surfaces = PackedInt32Array(%s)" % _list([r["surface"] for r in runs]),
        "run_widths = PackedFloat32Array(%s)" % _list([r["width"] for r in runs]),
        "run_width_sources = PackedByteArray(%s)" % _list([r["width_source"] for r in runs]),
        "run_flags = PackedInt32Array(%s)" % _list([r["flags"] for r in runs]),
        "run_layers = PackedInt32Array(%s)" % _list([r["layer"] for r in runs]),
        "run_points = PackedVector2Array(%s)" % ", ".join("%s, %s" % p for r in runs for p in r["points"]),
    ]


PACK_MAGIC = b"RGZ1"


def _decimetres(v: float) -> int:
    return int(round(v * 10.0))


def pack_runs(runs: Sequence[dict]) -> bytes:
    """The packed form of `runs` (see the module doc)."""
    n = len(runs)
    points = [p for r in runs for p in r["points"]]
    xs: List[int] = []
    zs: List[int] = []
    for r in runs:
        px = pz = 0
        for k, (x, z) in enumerate(r["points"]):
            dx, dz = _decimetres(x), _decimetres(z)
            xs.append(dx if k == 0 else dx - px)
            zs.append(dz if k == 0 else dz - pz)
            px, pz = dx, dz
    body = b"".join([
        struct.pack("<II", n, len(points)),
        struct.pack("<%dq" % n, *[r["id"] for r in runs]),
        struct.pack("<%di" % n, *[r["start"] for r in runs]),
        struct.pack("<%di" % n, *[len(r["points"]) for r in runs]),
        struct.pack("<%df" % n, *[r["width"] for r in runs]),
        bytes(r["class"] for r in runs),
        bytes(r["surface"] for r in runs),
        bytes(r["width_source"] for r in runs),
        bytes(r["flags"] for r in runs),
        bytes(r["layer"] + 5 for r in runs),
        struct.pack("<%di" % len(xs), *xs),
        struct.pack("<%di" % len(zs), *zs),
    ])  # fmt: skip
    return PACK_MAGIC + struct.pack("<I", len(body)) + zlib.compress(body, 9)


def unpack_runs(data: bytes) -> List[dict]:
    """Inverse of `pack_runs` (widths as float32, points in whole decimetres)."""
    if data[:4] != PACK_MAGIC:
        raise ValueError("not a packed road block")
    body = zlib.decompress(data[8:])
    n, total = struct.unpack_from("<II", body, 0)
    at = 8

    def take(fmt: str, count: int, size: int) -> list:
        nonlocal at
        values = list(struct.unpack_from("<%d%s" % (count, fmt), body, at))
        at += count * size
        return values

    ids, starts, sizes, widths = take("q", n, 8), take("i", n, 4), take("i", n, 4), take("f", n, 4)
    classes, surfaces, sources, flags, layers = (take("B", n, 1) for _ in range(5))
    xs, zs = take("i", total, 4), take("i", total, 4)
    runs: List[dict] = []
    k = 0
    for i in range(n):
        points: List[Point] = []
        px = pz = 0
        for j in range(sizes[i]):
            px = xs[k] if j == 0 else px + xs[k]
            pz = zs[k] if j == 0 else pz + zs[k]
            points.append((px / 10.0, pz / 10.0))
            k += 1
        runs.append({"id": ids[i], "start": starts[i], "class": classes[i], "surface": surfaces[i],
                     "width": widths[i], "width_source": sources[i], "flags": flags[i], "layer": layers[i] - 5,
                     "points": points})  # fmt: skip
    return runs


def runs_in_text(text: str) -> List[dict]:
    """Every run of the `RoadGeometry` sub-resources in a `.tres` text, packed or not (for tests and tools)."""
    out: List[dict] = []
    for block in text.split('packed = PackedByteArray("')[1:]:
        out.extend(unpack_runs(base64.b64decode(block.split('")')[0])))
    for block in text.split("run_way_ids = PackedInt64Array(")[1:]:
        out.extend({"id": int(v)} for v in block.split(")")[0].split(", "))
    return out


def packed_field(features: dict) -> List[str]:
    """The property line of a packed `RoadGeometry` sub-resource."""
    if not features["runs"]:
        return []
    return ['packed = PackedByteArray("%s")' % base64.b64encode(pack_runs(features["runs"])).decode("ascii")]


def has_features(features: Optional[dict]) -> bool:
    return bool(features) and bool(features["runs"])


def inject(lines: List[str], features: Optional[dict], packed: bool = False) -> None:
    """Adds the roads as a sub-resource to the text lines of a `.tres` (like `import_map_water.inject`) and links it as
    `roads`, packed (layer chunks) or as text arrays; does nothing without runs."""
    if not has_features(features):
        return
    header = lines[0]
    steps = int(header.split("load_steps=")[1].split()[0])
    lines[0] = header.replace("load_steps=%d" % steps, "load_steps=%d" % (steps + 2))
    first_ext = next(i for i, line in enumerate(lines) if line.startswith("[ext_resource"))
    lines.insert(first_ext + 1, '[ext_resource type="Script" path="%s" id="%s"]' % (SCRIPT_PATH, SCRIPT_ID))
    at = lines.index("[resource]")
    lines[at:at] = ['[sub_resource type="Resource" id="%s"]' % SUB_ID, 'script = ExtResource("%s")' % SCRIPT_ID,
                    *(packed_field(features) if packed else road_fields(features)), ""]  # fmt: skip
    lines[-1:-1] = ['roads = SubResource("%s")' % SUB_ID]


def road_stats(features: dict) -> str:
    """One line for the import log and the task notes."""
    runs = features["runs"]
    by_class: Dict[int, int] = {}
    for r in runs:
        by_class[r["class"]] = by_class.get(r["class"], 0) + 1
    sources = [r["width_source"] for r in runs]
    return "Roads: %d runs of %d ways, %.1f km, %d vertices; per class %s; widths: %d tag, %d lanes, %d class" % (
        len(runs), len({r["id"] for r in runs}),
        sum(sum(((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5 for a, b in zip(r["points"], r["points"][1:]))
            for r in runs) / 1000.0, sum(len(r["points"]) for r in runs),
        ", ".join("%d: %d" % kv for kv in sorted(by_class.items())), sources.count(SOURCE_TAG),
        sources.count(SOURCE_LANES), sources.count(SOURCE_CLASS))  # fmt: skip
