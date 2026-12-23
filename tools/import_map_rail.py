"""Railways of a map (TASK-219a): OSM railway ways -> per-hex rail link masks and a style byte, plus station / halt /
level-crossing points. Used by tools/import_map.py (`--profile=tactical|layer`); stdlib only, no game rules.

Stored per tile like roads (`HexGrid.rail_links`, `HexGrid.rail_style`):
- link mask: bit i = a rail link towards tile + Hex.DIRECTIONS[i] (same storage rule as road links);
- style byte: low 4 bits = class (`CLASS_*`), high 4 bits = flags: bit 0 electrified, bit 1 double track, bits 2-3 the
  structure of the track (0 none, 1 bridge, 2 tunnel, 3 embankment / cutting). Bridge and tunnel exclude each other
  (a way tagged with both is a bridge); embankment and cutting share one value, they both shape the bed only.

Points: `{"kind", "name", "x", "z"}` with x metres east and z metres south of tile (0, 0)'s centre (the frame of
`import_map.chunk_rect`), in a deterministic order; `KIND_*`.
"""
from __future__ import annotations

import math
from typing import Callable, Dict, List, Optional, Sequence, Tuple

QUERY_VERSION = "ra1"  # rail tile files of the cache, next to the `op1` / `lu1` / `rd1` tiles
PAUSE_S = 5.0  # between two rail tile downloads

CLASS_MAIN, CLASS_SECONDARY, CLASS_SIDING, CLASS_LIGHT, CLASS_NARROW, CLASS_DISMANTLED = 1, 2, 3, 4, 5, 7
FLAG_ELECTRIFIED, FLAG_DOUBLE = 1, 2
STRUCTURE_SHIFT = 2  # flag bits 2-3
STRUCTURE_NONE, STRUCTURE_BRIDGE, STRUCTURE_TUNNEL, STRUCTURE_EARTHWORK = 0, 1, 2, 3
KIND_STATION, KIND_HALT, KIND_CROSSING = 1, 2, 3

RAILWAY_VALUES = ("rail", "light_rail", "narrow_gauge", "tram", "siding", "yard", "spur", "abandoned", "disused")
POINT_VALUES = {"station": KIND_STATION, "halt": KIND_HALT, "level_crossing": KIND_CROSSING,
                "crossing": KIND_CROSSING}  # fmt: skip
SECONDARY_USAGE = ("industrial", "military", "tourism")
SAMPLE_M = 5.0  # spacing of the samples used to find parallel tracks
DOUBLE_M = 15.0  # two ways closer than this are one double track
POINT_RADIUS_M = 100.0  # stations and crossings farther from any imported railway are dropped


def rail_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one rail tile: the railway ways of `RAILWAY_VALUES` with their nodes, and the station /
    halt / crossing nodes."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    return "\n".join([
        "[out:json][timeout:900];",
        "(",
        '  way["railway"~"^(%s)$"](%s);' % ("|".join(RAILWAY_VALUES), bbox),
        '  node["railway"~"^(%s)$"](%s);' % ("|".join(sorted(POINT_VALUES)), bbox),
        ");",
        "(._;>;);",
        "out body;",
    ])  # fmt: skip


def _yes(value: str) -> bool:
    return value not in ("", "no", "false", "0")


def classify(tags: Dict[str, str]) -> Optional[Tuple[int, int]]:
    """(class, flags) of an OSM way's tags, or None when it is no imported railway (unknown `railway` value,
    `proposed` / `construction`, a platform or any area)."""
    railway = tags.get("railway", "")
    if railway not in RAILWAY_VALUES or tags.get("area") == "yes":
        return None
    if railway in ("abandoned", "disused"):
        cls = CLASS_DISMANTLED
    elif railway in ("light_rail", "tram"):
        cls = CLASS_LIGHT
    elif railway == "narrow_gauge":
        cls = CLASS_NARROW
    elif railway in ("siding", "yard", "spur") or tags.get("service"):
        cls = CLASS_SIDING
    elif tags.get("usage") in SECONDARY_USAGE:
        cls = CLASS_SECONDARY
    else:
        cls = CLASS_MAIN
    flags = 0
    if cls != CLASS_DISMANTLED and _yes(tags.get("electrified", "")):
        flags |= FLAG_ELECTRIFIED
    try:
        tracks = int(tags.get("tracks", "1"))
    except ValueError:
        tracks = 1
    if tracks >= 2 and cls not in (CLASS_SIDING, CLASS_DISMANTLED):
        flags |= FLAG_DOUBLE
    if _yes(tags.get("bridge", "")):
        structure = STRUCTURE_BRIDGE
    elif _yes(tags.get("tunnel", "")):
        structure = STRUCTURE_TUNNEL
    elif _yes(tags.get("embankment", "")) or _yes(tags.get("cutting", "")):
        structure = STRUCTURE_EARTHWORK
    else:
        structure = STRUCTURE_NONE
    return cls, flags | (structure << STRUCTURE_SHIFT)


def style_byte(cls: int, flags: int) -> int:
    return (cls & 0x0F) | ((flags & 0x0F) << 4)


def style_class(style: int) -> int:
    return style & 0x0F


def style_flags(style: int) -> int:
    return style >> 4


def _priority(cls: int) -> int:
    return 99 if cls == CLASS_DISMANTLED else cls


def osm_rail_ways(osm: dict) -> List[Tuple[int, Dict[str, str], List[Tuple[float, float]]]]:
    """(way id, tags, [(lat, lon), ...]) of every imported railway way of an Overpass answer, sorted by id."""
    nodes: Dict[int, Tuple[float, float]] = {}
    ways = []
    for el in osm.get("elements", []):
        if el.get("type") == "node":
            nodes[el["id"]] = (el["lat"], el["lon"])
        elif el.get("type") == "way" and classify(el.get("tags", {})) is not None:
            ways.append(el)
    found = []
    for way in sorted(ways, key=lambda w: w["id"]):
        line = [nodes[n] for n in way.get("nodes", []) if n in nodes]
        if len(line) >= 2:
            found.append((way["id"], way["tags"], line))
    return found


def osm_rail_points(osm: dict) -> List[Tuple[int, int, str, float, float]]:
    """(node id, kind, name, lat, lon) of every station / halt / level crossing node, sorted by id."""
    found = []
    for el in osm.get("elements", []):
        tags = el.get("tags", {})
        if el.get("type") == "node" and tags.get("railway") in POINT_VALUES:
            found.append((el["id"], POINT_VALUES[tags["railway"]], tags.get("name", ""), el["lat"], el["lon"]))
    return sorted(found)


def _densify(line: Sequence[Tuple[float, float]], step: float) -> List[Tuple[float, float]]:
    out = [line[0]]
    for (e1, n1), (e2, n2) in zip(line, line[1:]):
        length = math.hypot(e2 - e1, n2 - n1)
        for k in range(1, int(length // step) + 1):
            t = k * step / length
            out.append((e1 + (e2 - e1) * t, n1 + (n2 - n1) * t))
        out.append((e2, n2))
    return out


def _segment_distance(p: Tuple[float, float], a: Tuple[float, float], b: Tuple[float, float]) -> float:
    dx, dy = b[0] - a[0], b[1] - a[1]
    length2 = dx * dx + dy * dy
    t = 0.0 if length2 == 0.0 else max(0.0, min(1.0, ((p[0] - a[0]) * dx + (p[1] - a[1]) * dy) / length2))
    return math.hypot(p[0] - (a[0] + t * dx), p[1] - (a[1] + t * dy))


def _near_any(p: Tuple[float, float], cells: Dict[Tuple[int, int], list], cell: float, radius: float) -> bool:
    cx, cy = int(math.floor(p[0] / cell)), int(math.floor(p[1] / cell))
    reach = int(math.ceil(radius / cell))
    for i in range(cx - reach, cx + reach + 1):
        for j in range(cy - reach, cy + reach + 1):
            for a, b in cells.get((i, j), ()):
                if _segment_distance(p, a, b) <= radius:
                    return True
    return False


def build(layout, ways: Sequence[Tuple[int, Dict[str, str], List[Tuple[float, float]]]],
          points: Sequence[Tuple[int, int, str, float, float]],
          links_of: Callable[[Sequence[Tuple[float, float]]], list],
          store: Callable[[list], Dict[Tuple[int, int], int]]) -> dict:  # fmt: skip
    """The rail data of a map. `ways` are (id, tags, projected points (easting, northing)), `points` (id, kind, name,
    easting, northing); `links_of(line)` gives the axial hex links of a polyline (`import_map.line_links`) and
    `store(links)` the (col, row) -> mask dictionary with the map's storage rule (`import_map.store_links`).
    Returns {"links": {tile: mask}, "style": {tile: style byte}, "points": [...]}; ways with the same input give
    the same output whatever their order."""
    ordered = sorted(ways, key=lambda w: w[0])
    all_links = set()
    way_links: Dict[int, list] = {}
    info: Dict[int, Tuple[int, int]] = {}
    for way_id, tags, line in ordered:
        found = classify(tags)
        if found is None or len(line) < 2:
            continue
        info[way_id] = found
        way_links[way_id] = links_of(line)
        all_links.update(way_links[way_id])
    masks = store(sorted(all_links))
    # Double track: samples of two same-class ways (main / secondary / light / narrow) closer than DOUBLE_M.
    cell = DOUBLE_M
    grid: Dict[Tuple[int, int], list] = {}
    samples: Dict[int, list] = {}
    for way_id, tags, line in ordered:
        if way_id not in info or info[way_id][0] in (CLASS_SIDING, CLASS_DISMANTLED):
            continue
        samples[way_id] = _densify(line, SAMPLE_M)
        for p in samples[way_id]:
            grid.setdefault((int(math.floor(p[0] / cell)), int(math.floor(p[1] / cell))), []).append((way_id, p))
    double_tiles = set()
    for way_id, pts in samples.items():
        for p in pts:
            cx, cy = int(math.floor(p[0] / cell)), int(math.floor(p[1] / cell))
            if any(other != way_id and info[other][0] == info[way_id][0] and math.hypot(
                    q[0] - p[0], q[1] - p[1]) <= DOUBLE_M
                   for i in (cx - 1, cx, cx + 1) for j in (cy - 1, cy, cy + 1)
                   for other, q in grid.get((i, j), ())):  # fmt: skip
                double_tiles.add(layout.offset(*layout.axial_at(*p)))
    best: Dict[Tuple[int, int], tuple] = {}  # tile -> (priority, way id, class, flags) of the best way
    flags_of: Dict[Tuple[int, int], int] = {}
    structure_of: Dict[Tuple[int, int], tuple] = {}
    for way_id in sorted(way_links):
        cls, flags = info[way_id]
        for a, b in way_links[way_id]:
            for end in (a, b):
                tile = layout.offset(*end)
                if tile not in masks:
                    continue
                key = (_priority(cls), way_id)
                if tile not in best or key < best[tile][:2]:
                    best[tile] = (key[0], key[1], cls)
                flags_of[tile] = flags_of.get(tile, 0) | (flags & (FLAG_ELECTRIFIED | FLAG_DOUBLE))
                structure = flags >> STRUCTURE_SHIFT
                if structure and (tile not in structure_of or key < structure_of[tile][0]):
                    structure_of[tile] = (key, structure)
    style: Dict[Tuple[int, int], int] = {}
    for tile in sorted(best):
        flags = flags_of.get(tile, 0)
        if tile in double_tiles:
            flags |= FLAG_DOUBLE
        flags |= structure_of[tile][1] << STRUCTURE_SHIFT if tile in structure_of else 0
        style[tile] = style_byte(best[tile][2], flags)
    # Points: only those on the map and within POINT_RADIUS_M of an imported way (the tiles reach far beyond it).
    segments: Dict[Tuple[int, int], list] = {}
    reach = POINT_RADIUS_M
    for way_id, tags, line in ordered:
        if way_id not in info:
            continue
        for a, b in zip(line, line[1:]):
            for i in range(int(math.floor((min(a[0], b[0]) - reach) / reach)),
                           int(math.floor((max(a[0], b[0]) + reach) / reach)) + 1):
                for j in range(int(math.floor((min(a[1], b[1]) - reach) / reach)),
                               int(math.floor((max(a[1], b[1]) + reach) / reach)) + 1):
                    segments.setdefault((i, j), []).append((a, b))  # fmt: skip
    kept = []
    for point_id, kind, name, e, n in sorted(points):
        if layout.on_map(*layout.offset(*layout.axial_at(e, n))) and _near_any((e, n), segments, reach, reach):
            kept.append({"kind": kind, "name": name, "x": e - layout.origin_e, "z": layout.origin_n - n})
    kept.sort(key=lambda p: (p["kind"], round(p["z"], 1), round(p["x"], 1), p["name"]))
    return {"links": masks, "style": style, "points": kept}


def rail_stats(rail: dict) -> str:
    """One line: hexes with rail per class, stations / halts / crossings."""
    per_class: Dict[int, int] = {}
    for byte in rail["style"].values():
        per_class[style_class(byte)] = per_class.get(style_class(byte), 0) + 1
    kinds = [sum(1 for p in rail["points"] if p["kind"] == k) for k in (KIND_STATION, KIND_HALT, KIND_CROSSING)]
    return "Rail: %d hexes (%s); %d stations, %d halts, %d level crossings" % (
        len(rail["links"]), ", ".join("class %d: %d" % (k, v) for k, v in sorted(per_class.items())) or "none",
        kinds[0], kinds[1], kinds[2])  # fmt: skip
