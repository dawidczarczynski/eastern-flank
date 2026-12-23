"""Real railway lines of maps (TASK-305): the OSM railway ways as polylines with class, track count and flags, next to
the hex links of import_map_rail.py. Python 3.8, stdlib only. Same frame, same chunk scheme and the same packed form as
the real roads (import_map_roads.py); the resource is `RailGeometry` (src/core/data/rail_geometry.gd).

Source: the rail tiles the importer already reads (`import_map_rail.rail_query`), ways keyed by their OSM id.

`build` makes *lines* of the ways, because OSM cuts a track wherever a tag changes and draws a double track as two ways:
1. Chains: at every node the straightest pair of tracks runs on (the same class first), the others end there (a
   turnout). A chain is one track over any number of ways.
2. Double tracks: where two chains of one class (`DOUBLE_CLASSES`) run side by side (`PAIR_MIN_M`..`PAIR_MAX_M`, up to
   `PAIR_HOLD_M` once paired) for `PAIR_LENGTH_M`, both are replaced by ONE line in the middle with 2 tracks; its tracks
   are drawn `TRACK_SPACING_M` apart. What is left of the two chains ends exactly on those tracks (the last `TAPER_M`
   run over to them), like the turnouts that branch off them. A way tagged `tracks=2` already is such a line. Tracks
   farther apart stay lines of their own (their beds do not touch).
3. A siding that lies wholly under the bed of a double track (a crossover) is left out.
4. The points are simplified (Douglas-Peucker, `SIMPLIFY_M`) between the pinned ones: line ends, turnouts and the ends
   of every bridge and tunnel, which stay where OSM has them.

A line is written as runs of constant class, tracks, flags and layer; consecutive runs of a line share a vertex. Per run:
`id` = smallest OSM way id of the line * `ID_PARTS` + a counter, `start` = index of its first vertex in the whole line
(so chunks and cuts rebuild lines by (id, vertex index), as for the roads), `points` (x east, z south, metres, one
decimal), `class` (`import_map_rail.CLASS_*`), `tracks` (1 or 2), `flags` (`FLAG_*`), `layer` (OSM `layer`, -5..5).

Packed form (`pack_runs`, GDScript `RailGeometry._unpack`), little-endian: magic PACK_MAGIC, uint32 size of the body,
then zlib (level 9) of the body: uint32 runs N, uint32 points P, int64[N] ids, int32[N] starts, int32[N] sizes,
uint8[N] classes, tracks, flags, layers + 5, then int32[P] x and int32[P] z in decimetres, each run's first point
absolute and the others as the step from the point before.
"""
from __future__ import annotations

import base64
import math
import struct
import zlib
from typing import Callable, Dict, List, Optional, Sequence, Tuple

import import_map_rail as rail
import import_map_roads as roads

Point = Tuple[float, float]
Rect = Tuple[float, float, float, float]

FLAG_BRIDGE, FLAG_TUNNEL, FLAG_PASSAGE, FLAG_ELECTRIFIED = 1, 2, 4, 8
# `tunnel=building_passage` and roofed tracks are at ground level: a flag of their own, no tunnel.
PASSAGE_VALUES = ("building_passage", "covered")
DOUBLE_CLASSES = (rail.CLASS_MAIN, rail.CLASS_SECONDARY, rail.CLASS_LIGHT, rail.CLASS_NARROW)
TRACK_SPACING_M = 4.2  # RailStyles.track_spacing_m (data/visuals/rail_styles.tres), a test checks it
PAIR_MIN_M, PAIR_MAX_M, PAIR_HOLD_M = 3.0, 6.0, 7.5
PAIR_TURN = 0.2  # radians between the directions of two parallel tracks
PAIR_LENGTH_M = 100.0
PAIR_GAP_M = 60.0  # a shorter interruption of a double track is closed
SAMPLE_M = 5.0
TAPER_M = 40.0
COVERED_M = 2.6  # a siding this close to the middle of a double track all along is under its bed
MAX_TURN = 0.8  # radians a track may turn at a node and still run on
CLASS_COST = 0.4  # radians a change of class counts when tracks are paired at a node
SIMPLIFY_M = 0.5
SHORT_M = 5.0  # left-over pieces shorter than this are dropped
CLIP_MARGIN_M = 20.0
ID_PARTS = 256


def attributes(tags: Dict[str, str]) -> Optional[Tuple[int, int, int, int]]:
    """(class, tracks, flags, layer) of a way, None when it is no imported railway (`import_map_rail.classify`)."""
    found = rail.classify(tags)
    if found is None:
        return None
    cls, bits = found
    structure = bits >> rail.STRUCTURE_SHIFT
    flags = FLAG_ELECTRIFIED if bits & rail.FLAG_ELECTRIFIED else 0
    if structure == rail.STRUCTURE_BRIDGE and tags.get("bridge") != "abandoned":
        flags |= FLAG_BRIDGE
    elif structure == rail.STRUCTURE_TUNNEL:
        flags |= FLAG_PASSAGE if tags.get("tunnel") in PASSAGE_VALUES else FLAG_TUNNEL
    return cls, 2 if bits & rail.FLAG_DOUBLE and cls in DOUBLE_CLASSES else 1, flags, roads.road_layer(tags)


class RailCollector:
    """Collects the railway ways of OSM answers (`add`, one at a time) and builds the runs (`build`)."""

    def __init__(self, project: Callable[[float, float], Point], simplify_m: float = SIMPLIFY_M) -> None:
        """`project(lat, lon)` gives metres in the output frame (x east, z south)."""
        self.project = project
        self.simplify_m = simplify_m
        self.points: Dict[int, Point] = {}
        self.ways: Dict[int, Tuple[tuple, List[int]]] = {}

    def add(self, osm: dict) -> None:
        nodes = {el["id"]: el for el in osm.get("elements", []) if el.get("type") == "node"}
        for el in osm.get("elements", []):
            if el.get("type") != "way" or el["id"] in self.ways:
                continue
            found = attributes(el.get("tags", {}))
            refs = [n for n in el.get("nodes", []) if n in nodes]
            refs = [n for k, n in enumerate(refs) if k == 0 or n != refs[k - 1]]
            if found is None or len(refs) < 2:
                continue
            for n in refs:
                if n not in self.points:
                    self.points[n] = self.project(nodes[n]["lat"], nodes[n]["lon"])
            self.ways[el["id"]] = (found, refs)

    def build(self, rect: Optional[Rect] = None) -> dict:
        """{"runs": [...]} (see the module doc), cut to `rect` (x0, z0, x1, z1) + CLIP_MARGIN_M."""
        lines = _doubled(_chains(self.ways, self.points))
        runs: List[dict] = []
        used: Dict[int, int] = {}
        for line in sorted(lines, key=_order):
            made = _runs(line, self.simplify_m)
            if not made:
                continue
            part = used.get(line.way, 0)
            used[line.way] = part + 1
            if part >= ID_PARTS:
                raise ValueError("way %d is in more than %d lines" % (line.way, ID_PARTS))
            runs.extend(dict(run, id=line.way * ID_PARTS + part) for run in made)
        features = {"runs": runs}
        return roads.split_features(features, rect, CLIP_MARGIN_M) if rect else features


class _Line:
    """Points, the attributes of every segment, the indices that must stay, and the smallest way id."""

    def __init__(self, points: List[Point], attrs: List[tuple], pins: set, way: int, nodes: Optional[list] = None) -> None:
        self.points, self.attrs, self.pins, self.way = points, attrs, pins, way
        self.nodes = nodes or []
        self.along = [0.0]
        for a, b in zip(points, points[1:]):
            self.along.append(self.along[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))

    def index(self, s: float) -> int:
        """Segment that holds the distance `s`."""
        lo, hi = 0, len(self.along) - 1
        while hi - lo > 1:
            mid = (lo + hi) // 2
            if self.along[mid] <= s:
                lo = mid
            else:
                hi = mid
        return lo

    def at(self, s: float) -> Point:
        k = self.index(s)
        t = max(0.0, min(1.0, (s - self.along[k]) / max(self.along[k + 1] - self.along[k], 1e-9)))
        a, b = self.points[k], self.points[k + 1]
        return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)

    def part(self, s0: float, s1: float) -> "_Line":
        """The stretch from `s0` to `s1` metres."""
        inner = [k for k in range(len(self.points)) if s0 + 1e-6 < self.along[k] < s1 - 1e-6]
        cuts = [s0] + [self.along[k] for k in inner] + [s1]
        points = [self.at(s0)] + [self.points[k] for k in inner] + [self.at(s1)]
        attrs = [self.attrs[self.index((a + b) * 0.5)] for a, b in zip(cuts, cuts[1:])]
        pins = {n + 1 for n, k in enumerate(inner) if k in self.pins}
        return _Line(points, attrs, pins, self.way)


def _order(line: _Line) -> tuple:
    return (line.way, line.points[0], line.points[-1], len(line.points))


def _turn(a: Point, p: Point, b: Point) -> float:
    """Change of direction (radians, 0 = straight on) of a -> p -> b."""
    x1, y1, x2, y2 = p[0] - a[0], p[1] - a[1], b[0] - p[0], b[1] - p[1]
    return abs(math.atan2(x1 * y2 - y1 * x2, x1 * x2 + y1 * y2))


def _chains(ways: Dict[int, tuple], points: Dict[int, Point]) -> List[_Line]:
    edges: Dict[Tuple[int, int], tuple] = {}  # node pair -> (priority, way id, attributes)
    for way_id in sorted(ways):
        attr, refs = ways[way_id]
        for a, b in zip(refs, refs[1:]):
            key = (min(a, b), max(a, b))
            entry = (rail._priority(attr[0]), way_id, attr)
            if key not in edges or entry < edges[key]:  # a track mapped twice counts once
                edges[key] = entry
    around: Dict[int, List[int]] = {}
    for a, b in edges:
        around.setdefault(a, []).append(b)
        around.setdefault(b, []).append(a)

    def edge(a: int, b: int) -> tuple:
        return edges[(min(a, b), max(a, b))]

    follows: Dict[Tuple[int, int], int] = {}  # (from, node) -> the node after it
    for node, near in around.items():
        near.sort()
        pairs = []
        for i, a in enumerate(near):
            for b in near[i + 1:]:
                turn = _turn(points[a], points[node], points[b])
                if turn <= MAX_TURN or len(near) == 2 and turn <= 2.0 * MAX_TURN:
                    ea, eb = edge(a, node), edge(node, b)
                    cost = turn + (CLASS_COST if ea[2][0] != eb[2][0] else 0.0) + (0.0 if ea[1] == eb[1] else 0.01)
                    pairs.append((cost, a, b))
        taken = set()
        for _, a, b in sorted(pairs):
            if a not in taken and b not in taken:
                taken |= {a, b}
                follows[(a, node)] = b
                follows[(b, node)] = a
    lines = []
    seen = set()
    starts = [(a, b) for a, b in edges] + [(b, a) for a, b in edges]
    starts.sort()
    for closed in (False, True):  # open chains from their ends, then rings
        for a, b in starts:
            if (min(a, b), max(a, b)) in seen or not closed and (b, a) in follows:
                continue
            nodes, attrs, found = [a], [], []
            while (min(a, b), max(a, b)) not in seen:
                seen.add((min(a, b), max(a, b)))
                nodes.append(b)
                attrs.append(edge(a, b)[2])
                found.append(edge(a, b)[1])
                if (a, b) not in follows:
                    break
                a, b = b, follows[(a, b)]
            pins = {k for k, n in enumerate(nodes) if len(around[n]) > 2}
            lines.append(_Line([points[n] for n in nodes], attrs, pins, min(found), nodes))
    return lines


# ---------------------------------------------------------------------------------------------------------------
# Double tracks.


class _Segments:
    """The segments of the lines that may pair, by cell."""

    CELL = 25.0

    def __init__(self, lines: Sequence[_Line]) -> None:
        self.lines = lines
        self.cells: Dict[Tuple[int, int], list] = {}
        for n, line in enumerate(lines):
            for k, (a, b) in enumerate(zip(line.points, line.points[1:])):
                if line.attrs[k][0] not in DOUBLE_CLASSES or line.attrs[k][1] != 1:
                    continue
                steps = int((line.along[k + 1] - line.along[k]) // (self.CELL / 2)) + 1
                cells = {self._cell((a[0] + (b[0] - a[0]) * t / steps, a[1] + (b[1] - a[1]) * t / steps))
                         for t in range(steps + 1)}  # fmt: skip
                for cell in cells:
                    self.cells.setdefault(cell, []).append((n, k))

    def _cell(self, p: Point) -> Tuple[int, int]:
        return (int(math.floor(p[0] / self.CELL)), int(math.floor(p[1] / self.CELL)))

    def beside(self, n: int, s: float) -> List[Tuple[float, int, float]]:
        """[(distance, line, metres along it)] of the tracks parallel to line `n` at `s`, the nearest first."""
        line = self.lines[n]
        k = line.index(s)
        if line.attrs[k][0] not in DOUBLE_CLASSES or line.attrs[k][1] != 1:
            return []
        p = line.at(s)
        a, b = line.points[k], line.points[k + 1]
        length = max(line.along[k + 1] - line.along[k], 1e-9)
        ux, uy = (b[0] - a[0]) / length, (b[1] - a[1]) / length
        best: Dict[int, Tuple[float, int, float]] = {}
        cx, cy = self._cell(p)
        for i in (cx - 1, cx, cx + 1):
            for j in (cy - 1, cy, cy + 1):
                for m, q in self.cells.get((i, j), ()):
                    other = self.lines[m]
                    if m == n or other.attrs[q][0] != line.attrs[k][0]:
                        continue
                    c, d = other.points[q], other.points[q + 1]
                    span = max(other.along[q + 1] - other.along[q], 1e-9)
                    vx, vy = (d[0] - c[0]) / span, (d[1] - c[1]) / span
                    if abs(ux * vy - uy * vx) > math.sin(PAIR_TURN):
                        continue
                    t = (p[0] - c[0]) * vx + (p[1] - c[1]) * vy
                    if t < -0.5 or t > span + 0.5:
                        continue  # beyond its end: nothing runs beside
                    t = max(0.0, min(span, t))
                    away = math.hypot(p[0] - c[0] - vx * t, p[1] - c[1] - vy * t)
                    if away <= PAIR_HOLD_M and (m not in best or away < best[m][0]):
                        best[m] = (away, m, other.along[q] + t)
        return sorted(best.values())


def _free(taken: List[Tuple[float, float]], s: float) -> bool:
    return all(s <= a or s >= b for a, b in taken)


def _pairs(lines: Sequence[_Line]) -> List[Tuple[int, int, List[Tuple[float, float]]]]:
    """[(lead line, partner, [(metres along the lead, along the partner), ...])] of every double track, each stretch of
    a line in one of them at most. The longest lines lead."""
    segments = _Segments(lines)
    order = sorted((n for n, line in enumerate(lines) if any(a[0] in DOUBLE_CLASSES and a[1] == 1 for a in line.attrs)),
                   key=lambda n: (-round(lines[n].along[-1], 3), _order(lines[n])))  # fmt: skip
    taken: Dict[int, List[Tuple[float, float]]] = {}
    result = []
    for n in order:
        length = lines[n].along[-1]
        count = max(1, int(math.ceil(length / SAMPLE_M)))
        stretch: List[Tuple[float, float]] = []
        partner = -1
        mine = taken.setdefault(n, [])

        def close() -> None:
            if len(stretch) >= 2 and stretch[-1][0] - stretch[0][0] >= PAIR_LENGTH_M:
                theirs = [t for _, t in stretch]
                result.append((n, partner, list(stretch)))
                mine.append((stretch[0][0], stretch[-1][0]))
                taken.setdefault(partner, []).append((min(theirs), max(theirs)))

        for i in range(count + 1):
            s = length * i / count
            found = [] if not _free(mine, s) else [f for f in segments.beside(n, s) if _free(taken.get(f[1], []), f[2])]
            hit = next((f for f in found if f[1] == partner), None)
            if hit is not None and (hit[0] < PAIR_MIN_M or abs(abs(hit[2] - stretch[-1][1]) - (s - stretch[-1][0])) > 10.0
                                    or _turns_back(stretch, hit[2])):  # fmt: skip
                hit = None
            if hit is None and partner >= 0 and s - stretch[-1][0] > PAIR_GAP_M:
                close()
                stretch, partner = [], -1
            if hit is None and partner < 0:
                hit = next((f for f in found if PAIR_MIN_M <= f[0] <= PAIR_MAX_M), None)
                if hit is not None:
                    partner = hit[1]
            if hit is not None:
                stretch.append((s, hit[2]))
        close()
    return result


def _turns_back(stretch: List[Tuple[float, float]], t: float) -> bool:
    if len(stretch) < 2:
        return False
    return (stretch[-1][1] - stretch[0][1]) * (t - stretch[-1][1]) < 0.0


def _middle(lines: Sequence[_Line], lead: int, partner: int, stretch: List[Tuple[float, float]]) -> Tuple[_Line, list, list]:
    """The double line of a pair, and the places of its two tracks per sample ([(metres along the chain, point)])."""
    a, b = lines[lead], lines[partner]
    centre = []
    for s, t in stretch:
        p, q = a.at(s), b.at(t)
        centre.append(((p[0] + q[0]) * 0.5, (p[1] + q[1]) * 0.5))
    mine, theirs = [], []
    for k, (s, t) in enumerate(stretch):
        p, q = a.at(s), b.at(t)
        away = max(math.hypot(q[0] - p[0], q[1] - p[1]), 1e-9)
        ux, uy = (q[0] - p[0]) / away, (q[1] - p[1]) / away
        half = TRACK_SPACING_M * 0.5
        mine.append((s, (centre[k][0] - ux * half, centre[k][1] - uy * half)))
        theirs.append((t, (centre[k][0] + ux * half, centre[k][1] + uy * half)))
    # The bridges and tunnels of the lead, and those of the partner where the lead has none.
    spans = _spans(a, stretch[0][0], stretch[-1][0])
    offsets = sorted((t, s) for s, t in stretch)
    for s0, s1, flags, layer in _spans(b, offsets[0][0], offsets[-1][0]):
        ends = sorted((_interpolated(offsets, s0), _interpolated(offsets, s1)))
        if all(ends[1] <= other[0] or ends[0] >= other[1] for other in spans):
            spans.append((ends[0], ends[1], flags, layer))
    cuts = sorted({s for span in spans for s in span[:2] if stretch[0][0] < s < stretch[-1][0]})
    samples = [(s, centre[k], False) for k, (s, _) in enumerate(stretch)]
    by_s = [(s, p[0]) for s, p, _ in samples], [(s, p[1]) for s, p, _ in samples]
    samples = [x for x in samples if all(abs(x[0] - s) > 1.0 for s in cuts) or x[0] in (stretch[0][0], stretch[-1][0])]
    samples += [(s, (_interpolated(by_s[0], s), _interpolated(by_s[1], s)), True) for s in cuts]
    samples.sort()
    attrs = []
    for (s0, _, _), (s1, _, _) in zip(samples, samples[1:]):
        s = (s0 + s1) * 0.5
        cls, _, flags, _ = a.attrs[a.index(s)]
        span = next((x for x in spans if x[0] < s < x[1]), None)
        flags = flags & FLAG_ELECTRIFIED | (span[2] if span else 0)
        attrs.append((cls, 2, flags, span[3] if span else 0))
    line = _Line([p for _, p, _ in samples], attrs, {k for k, x in enumerate(samples) if x[2]}, min(a.way, b.way))
    return line, mine, sorted(theirs)


def _spans(line: _Line, s0: float, s1: float) -> List[tuple]:
    """[(from, to, structure flags, layer)] of the bridges, tunnels and passages of `line` between `s0` and `s1`."""
    out: List[tuple] = []
    for k, attr in enumerate(line.attrs):
        flags = attr[2] & (FLAG_BRIDGE | FLAG_TUNNEL | FLAG_PASSAGE)
        a, b = max(line.along[k], s0), min(line.along[k + 1], s1)
        if not flags or b <= a:
            continue
        if out and out[-1][2:] == (flags, attr[3]) and abs(out[-1][1] - a) < 1e-6:
            out[-1] = (out[-1][0], b, flags, attr[3])
        else:
            out.append((a, b, flags, attr[3]))
    return out


def _interpolated(table: Sequence[Tuple[float, float]], x: float) -> float:
    """Value at `x` of the ascending (x, value) table, held at its ends."""
    if x <= table[0][0]:
        return table[0][1]
    lo, hi = 0, len(table) - 1
    if x >= table[hi][0]:
        return table[hi][1]
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if table[mid][0] <= x:
            lo = mid
        else:
            hi = mid
    (x0, v0), (x1, v1) = table[lo], table[hi]
    return v0 + (v1 - v0) * (x - x0) / max(x1 - x0, 1e-9)


def _tapered(line: _Line, first: Optional[Point], last: Optional[Point]) -> _Line:
    """`line` with its ends moved to `first` / `last`; the shift runs out over TAPER_M (half the line at most)."""
    reach = min(TAPER_M, line.along[-1] * 0.5)
    if reach < 1e-3 or first is None and last is None:
        return line
    stops = {}
    for k, s in enumerate(line.along):
        stops[s] = k in line.pins
    for s in ([reach] if first else []) + ([line.along[-1] - reach] if last else []):
        if all(abs(s - other) > 1.0 for other in line.along):
            stops[s] = False
    at = sorted(stops)
    points, attrs = [], []
    for k, s in enumerate(at):
        x, z = line.at(s)
        for target, away, end in ((first, s, line.points[0]), (last, line.along[-1] - s, line.points[-1])):
            if target is not None and away < reach:
                share = 1.0 - away / reach
                x, z = x + (target[0] - end[0]) * share, z + (target[1] - end[1]) * share
        points.append((x, z))
        if k:
            attrs.append(line.attrs[line.index((at[k - 1] + s) * 0.5)])
    return _Line(points, attrs, {k for k, s in enumerate(at) if stops[s]}, line.way)


def _doubled(chains: List[_Line]) -> List[_Line]:
    """The lines with the double tracks as one line each (see the module doc)."""
    chains = sorted(chains, key=_order)
    pairs = _pairs(chains)
    cut: Dict[int, List[tuple]] = {}  # chain -> [(from, to, first place, last place)]
    moved: Dict[int, Point] = {}  # node of a paired chain -> its place on the drawn track
    doubles = []
    for lead, partner, stretch in pairs:
        line, mine, theirs = _middle(chains, lead, partner, stretch)
        doubles.append(line)
        for n, places in ((lead, mine), (partner, theirs)):
            cut.setdefault(n, []).append((places[0][0], places[-1][0], places[0][1], places[-1][1]))
            xs, zs = [(s, p[0]) for s, p in places], [(s, p[1]) for s, p in places]
            chain = chains[n]
            for k, node in enumerate(chain.nodes):
                if places[0][0] <= chain.along[k] <= places[-1][0]:
                    moved[node] = (_interpolated(xs, chain.along[k]), _interpolated(zs, chain.along[k]))
    singles = []
    for n, chain in enumerate(chains):
        at, start = 0.0, moved.get(chain.nodes[0])
        for s0, s1, first, last in sorted(cut.get(n, [])):
            if s0 - at >= SHORT_M:
                singles.append(_tapered(chain.part(at, s0), start, first))
            at, start = s1, last
        if n not in cut:
            singles.append(_tapered(chain, start, moved.get(chain.nodes[-1])))
        elif chain.along[-1] - at >= SHORT_M:
            singles.append(_tapered(chain.part(at, chain.along[-1]), start, moved.get(chain.nodes[-1])))
    return doubles + _uncovered(singles, doubles)


def _uncovered(singles: List[_Line], doubles: List[_Line]) -> List[_Line]:
    """`singles` without the sidings that lie under the bed of a double track from end to end."""
    cells: Dict[Tuple[int, int], list] = {}
    for line in doubles:
        for a, b in zip(line.points, line.points[1:]):
            steps = int(math.hypot(b[0] - a[0], b[1] - a[1]) // 10.0) + 1
            for t in range(steps + 1):
                cell = (int((a[0] + (b[0] - a[0]) * t / steps) // 20.0), int((a[1] + (b[1] - a[1]) * t / steps) // 20.0))
                if (a, b) not in cells.setdefault(cell, []):
                    cells[cell].append((a, b))

    def under(p: Point) -> bool:
        cx, cy = int(p[0] // 20.0), int(p[1] // 20.0)
        return any(rail._segment_distance(p, a, b) <= COVERED_M for i in (cx - 1, cx, cx + 1)
                   for j in (cy - 1, cy, cy + 1) for a, b in cells.get((i, j), ()))  # fmt: skip

    return [line for line in singles if any(a[0] != rail.CLASS_SIDING for a in line.attrs)
            or not all(under(p) for p in rail._densify(line.points, SAMPLE_M))]  # fmt: skip


def _runs(line: _Line, tolerance: float) -> List[dict]:
    """The runs of one line without their id."""
    changes = {k for k in range(1, len(line.attrs)) if line.attrs[k] != line.attrs[k - 1]}
    pinned = [k in line.pins or k in changes for k in range(len(line.points))]
    kept: List[Tuple[Point, tuple]] = []  # a point and the attributes of the segment after it
    for k in roads.simplify_pinned(line.points, pinned, tolerance):
        p = (round(line.points[k][0], 1) + 0.0, round(line.points[k][1], 1) + 0.0)
        attr = line.attrs[min(k, len(line.attrs) - 1)]
        if kept and kept[-1][0] == p:
            kept[-1] = (p, attr)
        else:
            kept.append((p, attr))
    runs: List[dict] = []
    for k in range(len(kept) - 1):
        attr = kept[k][1]
        if not runs or runs[-1]["attr"] != attr:
            runs.append({"start": k, "points": [kept[k][0]], "attr": attr})
        runs[-1]["points"].append(kept[k + 1][0])
    return [{"start": r["start"], "points": r["points"], "class": r["attr"][0], "tracks": r["attr"][1],
             "flags": r["attr"][2], "layer": r["attr"][3]} for r in runs]  # fmt: skip


# ---------------------------------------------------------------------------------------------------------------
# Output (the `RailGeometry` resource, src/core/data/rail_geometry.gd).

SCRIPT_ID = "5_rails"
SUB_ID = "rails_1"
SCRIPT_PATH = "res://src/core/data/rail_geometry.gd"
PACK_MAGIC = b"LGZ1"


def pack_runs(runs: Sequence[dict]) -> bytes:
    """The packed form of `runs` (see the module doc)."""
    n = len(runs)
    xs: List[int] = []
    zs: List[int] = []
    for run in runs:
        px = pz = 0
        for x, z in run["points"]:
            dx, dz = int(round(x * 10.0)), int(round(z * 10.0))
            xs.append(dx - px)
            zs.append(dz - pz)
            px, pz = dx, dz
    body = b"".join([
        struct.pack("<II", n, len(xs)),
        struct.pack("<%dq" % n, *[r["id"] for r in runs]),
        struct.pack("<%di" % n, *[r["start"] for r in runs]),
        struct.pack("<%di" % n, *[len(r["points"]) for r in runs]),
        bytes(r["class"] for r in runs),
        bytes(r["tracks"] for r in runs),
        bytes(r["flags"] for r in runs),
        bytes(r["layer"] + 5 for r in runs),
        struct.pack("<%di" % len(xs), *xs),
        struct.pack("<%di" % len(zs), *zs),
    ])  # fmt: skip
    return PACK_MAGIC + struct.pack("<I", len(body)) + zlib.compress(body, 9)


def unpack_runs(data: bytes) -> List[dict]:
    """Inverse of `pack_runs` (for tests and tools)."""
    if data[:4] != PACK_MAGIC:
        raise ValueError("not a packed rail block")
    body = zlib.decompress(data[8:])
    n, total = struct.unpack_from("<II", body, 0)
    columns = struct.unpack_from("<%dq%di%di%dB%dB%dB%dB%di%di" % (n, n, n, n, n, n, n, total, total), body, 8)
    ids, starts, sizes, classes, tracks, flags, layers = (columns[k * n:(k + 1) * n] for k in range(7))
    xs, zs = columns[7 * n:7 * n + total], columns[7 * n + total:]
    runs: List[dict] = []
    k = 0
    for i in range(n):
        points: List[Point] = []
        x = z = 0
        for _ in range(sizes[i]):
            x, z = x + xs[k], z + zs[k]
            points.append((x / 10.0, z / 10.0))
            k += 1
        runs.append({"id": ids[i], "start": starts[i], "points": points, "class": classes[i], "tracks": tracks[i],
                     "flags": flags[i], "layer": layers[i] - 5})  # fmt: skip
    return runs


def _packed_field(features: dict) -> str:
    return 'packed = PackedByteArray("%s")' % base64.b64encode(pack_runs(features["runs"])).decode("ascii")


def inject(lines: List[str], features: Optional[dict]) -> None:
    """Adds the lines as a packed sub-resource `rails` to the text lines of a `.tres`, like `import_map_roads.inject`;
    does nothing without runs."""
    if not roads.has_features(features):
        return
    header = lines[0]
    steps = int(header.split("load_steps=")[1].split()[0])
    lines[0] = header.replace("load_steps=%d" % steps, "load_steps=%d" % (steps + 2))
    first_ext = next(i for i, line in enumerate(lines) if line.startswith("[ext_resource"))
    lines.insert(first_ext + 1, '[ext_resource type="Script" path="%s" id="%s"]' % (SCRIPT_PATH, SCRIPT_ID))
    at = lines.index("[resource]")
    lines[at:at] = ['[sub_resource type="Resource" id="%s"]' % SUB_ID, 'script = ExtResource("%s")' % SCRIPT_ID,
                    _packed_field(features), ""]  # fmt: skip
    lines[-1:-1] = ['rails = SubResource("%s")' % SUB_ID]


def resource_text(features: dict) -> str:
    """A `.tres` that is only the `RailGeometry` of one chunk (`--rail-lines-only`, merged by tools/layer_to_res.sh)."""
    return "\n".join([
        '[gd_resource type="Resource" script_class="RailGeometry" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="%s" id="%s"]' % (SCRIPT_PATH, SCRIPT_ID),
        "",
        "[resource]",
        'script = ExtResource("%s")' % SCRIPT_ID,
        _packed_field(features),
        "",
    ])


def line_stats(features: dict) -> str:
    """One line for the import log and the task notes."""
    runs = features["runs"]
    metres: Dict[tuple, float] = {}
    for r in runs:
        length = sum(math.hypot(b[0] - a[0], b[1] - a[1]) for a, b in zip(r["points"], r["points"][1:]))
        for key in [(r["class"], r["tracks"])] + [flag for flag in (FLAG_BRIDGE, FLAG_TUNNEL) if r["flags"] & flag]:
            metres[key] = metres.get(key, 0.0) + length
    count = {flag: sum(1 for r in runs if r["flags"] & flag) for flag in (FLAG_BRIDGE, FLAG_TUNNEL)}
    per_class = ", ".join("class %d x%d: %.1f km" % (k[0], k[1], v / 1000.0) for k, v in sorted(
        (k, v) for k, v in metres.items() if isinstance(k, tuple)))  # fmt: skip
    return "Rail lines: %d lines, %d runs, %d vertices; %s; %d bridges %.1f km, %d tunnels %.1f km" % (
        len({r["id"] for r in runs}), len(runs), sum(len(r["points"]) for r in runs), per_class or "none",
        count[FLAG_BRIDGE], metres.get(FLAG_BRIDGE, 0.0) / 1000.0, count[FLAG_TUNNEL],
        metres.get(FLAG_TUNNEL, 0.0) / 1000.0)  # fmt: skip
