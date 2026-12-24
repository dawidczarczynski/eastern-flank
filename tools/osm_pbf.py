"""Building and town area tiles from Geofabrik OpenStreetMap extracts (TASK-193, ADR 0043; TASK-274a, ADR 0048).
Python 3.8, stdlib only.

overpass-api.de refuses this project's bulk downloads, so the building tiles `<cache>/osm/bu1_<lat>_<lon>_<deg>.json`
that `tools/import_map.py --buildings` reads are made from the regional `.osm.pbf` extracts of
https://download.geofabrik.de instead (`REGIONS`: the extracts that cover the Suwałki theatre). The tiles have the
shape of an Overpass `out geom` answer of `import_map_buildings.buildings_query`, so the importer is unchanged:
every `building=*` / `building:part=*` way and relation and every `man_made=silo|storage_tank|tower|chimney|
water_tower` node, way and relation whose geometry box reaches the tile, with inline geometry (relations: each way
member's geometry) and only the tags the importer and the coverage count read (`KEEP_KEYS`).

The town area tiles `<cache>/osm/ta1_<lat>_<lon>_<deg>.json` (`TOWN_AREAS`, read by `tools/import_map.py
--town-ground-only`) have the same shape: the area polygons of `area_tags` in data/map/town_ground.tres (closed ways
and multipolygons), the `place=city|town|village|hamlet` nodes and the `highway=path|footway|cycleway` ways with
`surface` and `bicycle`.

Usage:
  python3 tools/osm_pbf.py download   [--cache=DIR]           the extracts into <cache>/pbf/ (resumable)
  python3 tools/osm_pbf.py tiles      [--cache=DIR] [--jobs=4] the 72 bu1 tiles of the theatre from them
  python3 tools/osm_pbf.py areas      [--cache=DIR] [--jobs=4] the 72 ta1 tiles of the theatre from them

The reader (`blobs`, `PrimitiveBlock`) decodes only what this needs: zlib blobs, the string table, dense nodes,
ways and relations (no metadata, no lzma / zstd blobs). Memory stays bounded: one extract at a time, three passes
(relations -> the member ways they need; ways -> the nodes they need, as one sorted int64 array; nodes -> int32
coordinates of just those), blobs decoded in worker processes, the elements streamed into per-tile JSON-lines files
that are merged (each element once, by type and id; the first extract in REGIONS order wins) and sorted at the end.
The same extracts give byte-identical tiles.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import struct
import sys
import time
import urllib.request
import zlib
from array import array
from bisect import bisect_left
from itertools import accumulate
from multiprocessing import get_context
from pathlib import Path
from typing import Callable, Dict, Iterator, List, Optional, Sequence, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import import_map_buildings as buildings  # noqa: E402
import import_map_town as town  # noqa: E402

DEFAULT_CACHE = Path(os.path.expanduser("~/.cache/eastern-flank/maps"))
GEOFABRIK = "https://download.geofabrik.de/"
# The extracts that cover the Suwałki theatre tiles (52.5-55.5 N, 20-26 E): north-east Poland, Lithuania, Belarus and
# the Kaliningrad oblast (Latvia starts at 55.67 N, kujawsko-pomorskie ends at 19.8 E).
REGIONS = ("europe/poland/podlaskie", "europe/poland/warminsko-mazurskie", "europe/poland/mazowieckie",
           "europe/lithuania", "europe/belarus", "russia/kaliningrad")  # fmt: skip
THEATRE = (52.88051, 20.23834, 55.46576, 25.64914)  # south, west, north, east of the tactical layer + margin
TILE_DEG = 0.5
KEEP_KEYS = frozenset(("building", "building:part", "man_made", "building:levels", "height", "building:material",
                       "roof:shape", "roof:material", "roof:colour", "roof:color", "start_date", "type"))  # fmt: skip
USER_AGENT = "osm-extract-reader/1 (one-off download)"


def _wanted_building(kind: str, tags: Dict[str, str]) -> bool:
    if kind == "node":
        return tags.get("man_made", "") in buildings.MAN_MADE
    return "building" in tags or "building:part" in tags or tags.get("man_made", "") in buildings.MAN_MADE


class TileKind:
    """What one kind of tiles takes from an extract: the tags kept, `wanted(element type, kept tags)` and the tile
    file of (cache, lat, lon, deg)."""

    def __init__(self, name: str, keep_keys: frozenset, wanted: Callable[[str, Dict[str, str]], bool],
                 tile_path: Callable[[Path, float, float, float], Path]) -> None:  # fmt: skip
        self.name = name
        self.keep_keys = keep_keys
        self.wanted = wanted
        self.tile_path = tile_path


BUILDINGS = TileKind(buildings.BUILDINGS_QUERY_VERSION, KEEP_KEYS, _wanted_building, buildings.buildings_tile_path)
TOWN_AREAS = TileKind(town.TILE_VERSION, town.KEEP_KEYS, town.wanted_element, town.tile_path)


# ---------------------------------------------------------------------------------------------------------------
# Protocol buffers.


def _varint(buf: bytes, pos: int) -> Tuple[int, int]:
    result = shift = 0
    while True:
        b = buf[pos]
        pos += 1
        result |= (b & 0x7F) << shift
        if b < 0x80:
            return result, pos
        shift += 7


def fields(buf: bytes, pos: int = 0, end: Optional[int] = None) -> Iterator[Tuple[int, int, object]]:
    """(field number, wire type, value) of a message; length-delimited values are (start, end) of `buf`."""
    end = len(buf) if end is None else end
    while pos < end:
        key, pos = _varint(buf, pos)
        number, wire = key >> 3, key & 7
        if wire == 0:
            value, pos = _varint(buf, pos)
            yield number, wire, value
        elif wire == 2:
            size, pos = _varint(buf, pos)
            yield number, wire, (pos, pos + size)
            pos += size
        elif wire == 1:
            yield number, wire, struct.unpack_from("<q", buf, pos)[0]
            pos += 8
        elif wire == 5:
            yield number, wire, struct.unpack_from("<i", buf, pos)[0]
            pos += 4
        else:
            raise ValueError("unsupported wire type %d" % wire)


def packed(buf: bytes, span: Tuple[int, int]) -> List[int]:
    """The unsigned varints of a packed field."""
    pos, end = span
    out: List[int] = []
    append = out.append
    while pos < end:
        b = buf[pos]
        pos += 1
        if b < 0x80:
            append(b)
            continue
        result = b & 0x7F
        shift = 7
        while True:
            b = buf[pos]
            pos += 1
            result |= (b & 0x7F) << shift
            if b < 0x80:
                break
            shift += 7
        append(result)
    return out


def _zigzag(v: int) -> int:
    return (v >> 1) ^ -(v & 1)


def deltas(buf: bytes, span: Tuple[int, int]) -> List[int]:
    """A packed sint64 delta-coded field as absolute values."""
    return list(accumulate(map(_zigzag, packed(buf, span))))


# ---------------------------------------------------------------------------------------------------------------
# File blocks.


def blobs(path: Path) -> Iterator[Tuple[str, int, int]]:
    """(type, offset, size) of the blobs of a .osm.pbf file (the blob bytes after the header)."""
    with open(path, "rb") as f:
        offset = 0
        while True:
            head = f.read(4)
            if len(head) < 4:
                return
            (size,) = struct.unpack(">I", head)
            header = f.read(size)
            kind, data_size = "", 0
            for number, _, value in fields(header):
                if number == 1:
                    kind = header[value[0]:value[1]].decode("utf-8")
                elif number == 3:
                    data_size = value
            offset += 4 + size
            yield kind, offset, data_size
            f.seek(data_size, os.SEEK_CUR)
            offset += data_size


def read_blob(path: Path, offset: int, size: int) -> bytes:
    with open(path, "rb") as f:
        f.seek(offset)
        blob = f.read(size)
    raw = zipped = None
    for number, _, value in fields(blob):
        if number == 1:
            raw = blob[value[0]:value[1]]
        elif number == 3:
            zipped = blob[value[0]:value[1]]
        elif number in (4, 6, 7):
            raise ValueError("%s: compressed with an unsupported method (field %d)" % (path, number))
    if raw is not None:
        return raw
    if zipped is None:
        raise ValueError("%s: empty blob" % path)
    return zlib.decompress(zipped)


def header_timestamp(path: Path) -> int:
    """The osmosis replication timestamp (seconds) of the file's OSMHeader, 0 when there is none."""
    for kind, offset, size in blobs(path):
        if kind == "OSMHeader":
            data = read_blob(path, offset, size)
            for number, _, value in fields(data):
                if number == 32:
                    return int(value)
            return 0
    return 0


class PrimitiveBlock:
    """One OSMData block: its string table, coordinate scale and groups (field number, span)."""

    def __init__(self, data: bytes) -> None:
        self.data = data
        self.strings: List[str] = []
        self.groups: List[Tuple[int, Tuple[int, int]]] = []
        self.granularity, self.lat_offset, self.lon_offset = 100, 0, 0
        for number, _, value in fields(data):
            if number == 1:
                self.strings = [data[a:b].decode("utf-8", "replace") for n, _, (a, b) in fields(data, *value)
                                if n == 1]  # fmt: skip
            elif number == 2:
                for kind, _, span in fields(data, *value):
                    self.groups.append((kind, span))
            elif number == 17:
                self.granularity = value
            elif number == 19:
                self.lat_offset = value
            elif number == 20:
                self.lon_offset = value

    def e7(self, value: int, offset: int) -> int:
        """Degrees x 1e7 of a stored coordinate."""
        nano = offset + self.granularity * value
        return (nano + 50) // 100 if nano >= 0 else -((-nano + 50) // 100)

    def tags(self, keys: Sequence[int], vals: Sequence[int]) -> Dict[str, str]:
        s = self.strings
        return {s[k]: s[v] for k, v in zip(keys, vals) if s[k] in _KIND.keep_keys}


def _entity(block: PrimitiveBlock, span: Tuple[int, int]) -> Dict[int, object]:
    """Fields of a way or relation message: 1 id, 2 keys, 3 vals, 8 refs / roles, 9 member ids, 10 member types."""
    out: Dict[int, object] = {}
    for number, _, value in fields(block.data, *span):
        out[number] = value
    return out


# ---------------------------------------------------------------------------------------------------------------
# Passes (each runs on one blob in a worker process).

_KIND: TileKind = BUILDINGS  # what the running passes look for (inherited by the worker processes)
_NEEDED_WAYS: frozenset = frozenset()
_NEEDED_NODES = array("q")


def _relations(job: Tuple[Path, int, int]) -> List[tuple]:
    """(id, tags, members [(type, ref, role)]) of the wanted relations of one blob."""
    block = PrimitiveBlock(read_blob(*job))
    out = []
    for kind, span in block.groups:
        if kind != 4:
            continue
        e = _entity(block, span)
        keys = packed(block.data, e[2]) if 2 in e else []
        vals = packed(block.data, e[3]) if 3 in e else []
        tags = block.tags(keys, vals)
        if not _KIND.wanted("relation", tags):
            continue
        roles = packed(block.data, e[8]) if 8 in e else []
        ids = deltas(block.data, e[9]) if 9 in e else []
        types = packed(block.data, e[10]) if 10 in e else []
        out.append((e[1], tags, [(t, i, block.strings[r]) for t, i, r in zip(types, ids, roles)]))
    return out


def _ways(job: Tuple[Path, int, int]) -> List[tuple]:
    """(id, tags or None, refs) of the wanted ways of one blob and of the member ways the relations need."""
    block = PrimitiveBlock(read_blob(*job))
    out = []
    for kind, span in block.groups:
        if kind != 3:
            continue
        e = _entity(block, span)
        keys = packed(block.data, e[2]) if 2 in e else []
        vals = packed(block.data, e[3]) if 3 in e else []
        tags = block.tags(keys, vals)
        wanted = _KIND.wanted("way", tags)
        if wanted or e[1] in _NEEDED_WAYS:
            out.append((e[1], tags if wanted else None, array("q", deltas(block.data, e[8]) if 8 in e else [])))
    return out


def _nodes(job: Tuple[Path, int, int]) -> Tuple[array, array, array, List[tuple]]:
    """(indices into _NEEDED_NODES, lat e7, lon e7) of the needed nodes of one blob, and the wanted nodes
    (id, lat e7, lon e7, tags)."""
    block = PrimitiveBlock(read_blob(*job))
    found, lats, lons = array("q"), array("i"), array("i")
    tagged: List[tuple] = []
    needed = _NEEDED_NODES
    n_needed = len(needed)
    for kind, span in block.groups:
        if kind == 2:
            parts = {number: value for number, _, value in fields(block.data, *span)}
            ids = deltas(block.data, parts[1]) if 1 in parts else []
            if not ids:
                continue
            lat_raw = lon_raw = None
            kv = packed(block.data, parts[10]) if 10 in parts else []
            first = bisect_left(needed, ids[0])
            if first < n_needed and needed[first] <= ids[-1]:
                lat_raw = deltas(block.data, parts[8])
                lon_raw = deltas(block.data, parts[9])
                at = first
                for k, node_id in enumerate(ids):
                    while at < n_needed and needed[at] < node_id:
                        at += 1
                    if at >= n_needed:
                        break
                    if needed[at] == node_id:
                        found.append(at)
                        lats.append(block.e7(lat_raw[k], block.lat_offset))
                        lons.append(block.e7(lon_raw[k], block.lon_offset))
            if kv and len(kv) > len(ids):  # some node has tags
                s = block.strings
                k = pos = 0
                while pos < len(kv) and k < len(ids):
                    tags = {}
                    while kv[pos] != 0:
                        if s[kv[pos]] in _KIND.keep_keys:
                            tags[s[kv[pos]]] = s[kv[pos + 1]]
                        pos += 2
                    pos += 1
                    if _KIND.wanted("node", tags):
                        if lat_raw is None:
                            lat_raw = deltas(block.data, parts[8])
                            lon_raw = deltas(block.data, parts[9])
                        tagged.append((ids[k], block.e7(lat_raw[k], block.lat_offset),
                                       block.e7(lon_raw[k], block.lon_offset), tags))  # fmt: skip
                    k += 1
        elif kind == 1:
            node = {number: value for number, _, value in fields(block.data, *span)}
            node_id = _zigzag(node[1])
            lat = block.e7(_zigzag(node[8]), block.lat_offset)
            lon = block.e7(_zigzag(node[9]), block.lon_offset)
            at = bisect_left(needed, node_id)
            if at < n_needed and needed[at] == node_id:
                found.append(at)
                lats.append(lat)
                lons.append(lon)
            tags = block.tags(packed(block.data, node[2]) if 2 in node else [],
                              packed(block.data, node[3]) if 3 in node else [])  # fmt: skip
            if _KIND.wanted("node", tags):
                tagged.append((node_id, lat, lon, tags))
    return found, lats, lons, tagged


# ---------------------------------------------------------------------------------------------------------------
# Extract -> tile lines.


def tile_grid(south: float, west: float, north: float, east: float, deg: float) -> List[Tuple[float, float]]:
    """South-west corners of the tiles (as `import_map.osm_tiles`)."""
    def index(value: float) -> int:
        return int(math.floor(value / deg + 1e-9))

    return [(round(i * deg, 6), round(k * deg, 6)) for i in range(index(south), index(north - 1e-9) + 1)
            for k in range(index(west), index(east - 1e-9) + 1)]  # fmt: skip


def _point(lat: int, lon: int) -> dict:
    return {"lat": lat / 1e7, "lon": lon / 1e7}


class TileWriter:
    """Appends elements as JSON lines to the tile files their geometry box reaches."""

    def __init__(self, folder: Path, tiles: Sequence[Tuple[float, float]], deg: float) -> None:
        self.folder = folder
        self.deg = deg
        self.tiles = set(tiles)
        self.files: Dict[Tuple[float, float], object] = {}
        folder.mkdir(parents=True, exist_ok=True)
        self.written = 0

    def add(self, element: dict, lats: Sequence[int], lons: Sequence[int]) -> None:
        if not lats:
            return
        s, n = min(lats) / 1e7, max(lats) / 1e7
        w, e = min(lons) / 1e7, max(lons) / 1e7
        line = None
        for i in range(int(math.floor(s / self.deg)), int(math.floor(n / self.deg)) + 1):
            for k in range(int(math.floor(w / self.deg)), int(math.floor(e / self.deg)) + 1):
                key = (round(i * self.deg, 6), round(k * self.deg, 6))
                if key not in self.tiles:
                    continue
                if key not in self.files:
                    self.files[key] = open(self.folder / ("%.4f_%.4f.jsonl" % key), "a", encoding="utf-8")
                if line is None:
                    line = json.dumps(element, sort_keys=True, separators=(",", ":")) + "\n"
                self.files[key].write(line)
                self.written += 1

    def close(self) -> None:
        for f in self.files.values():
            f.close()
        self.files = {}


def extract_to_lines(path: Path, writer: TileWriter, jobs: int, kind_of: TileKind = BUILDINGS) -> dict:
    """Streams the elements of one extract that `kind_of` wants into `writer`; returns counts."""
    global _KIND, _NEEDED_WAYS, _NEEDED_NODES
    _KIND = kind_of
    started = time.time()
    data_blobs = [(path, offset, size) for kind, offset, size in blobs(path) if kind == "OSMData"]
    ctx = get_context("fork")
    relations: List[tuple] = []
    with ctx.Pool(jobs) as pool:
        for part in pool.imap(_relations, data_blobs, chunksize=4):
            relations.extend(part)
    _NEEDED_WAYS = frozenset(ref for _, _, members in relations for t, ref, _ in members if t == 1)
    print("  %s: %d blobs, %d relations (%.0f s)" % (path.name, len(data_blobs), len(relations), time.time() - started),
          file=sys.stderr)  # fmt: skip
    ways: Dict[int, tuple] = {}
    with ctx.Pool(jobs) as pool:
        for part in pool.imap(_ways, data_blobs, chunksize=4):
            for way_id, tags, refs in part:
                ways[way_id] = (tags, refs)
    every = array("q")
    for _, refs in ways.values():
        every.extend(refs)
    ordered = sorted(every)
    del every
    refs_all = array("q", (r for k, r in enumerate(ordered) if k == 0 or ordered[k - 1] != r))
    del ordered
    _NEEDED_NODES = refs_all
    print("  %s: %d ways, %d nodes needed (%.0f s)" % (path.name, len(ways), len(refs_all), time.time() - started),
          file=sys.stderr)  # fmt: skip
    lat_of = array("i", bytes(4 * len(refs_all)))
    lon_of = array("i", bytes(4 * len(refs_all)))
    have = bytearray(len(refs_all))
    nodes: List[tuple] = []
    with ctx.Pool(jobs) as pool:
        for found, lats, lons, tagged in pool.imap(_nodes, data_blobs, chunksize=4):
            for at, lat, lon in zip(found, lats, lons):
                lat_of[at] = lat
                lon_of[at] = lon
                have[at] = 1
            nodes.extend(tagged)
    print("  %s: %d of the nodes found, %d tagged nodes (%.0f s)" % (path.name, sum(have), len(nodes),
          time.time() - started), file=sys.stderr)  # fmt: skip

    def geometry(refs: Sequence[int]) -> Tuple[List[int], List[int]]:
        lats, lons = [], []
        for r in refs:
            at = bisect_left(refs_all, r)
            if at < len(refs_all) and refs_all[at] == r and have[at]:
                lats.append(lat_of[at])
                lons.append(lon_of[at])
        return lats, lons

    counts = {"nodes": 0, "ways": 0, "relations": 0}
    for node_id, lat, lon, tags in sorted(nodes, key=lambda n: n[0]):
        writer.add({"type": "node", "id": node_id, "lat": lat / 1e7, "lon": lon / 1e7, "tags": tags}, [lat], [lon])
        counts["nodes"] += 1
    for way_id in sorted(ways):
        tags, refs = ways[way_id]
        if tags is None:
            continue
        lats, lons = geometry(refs)
        writer.add({"type": "way", "id": way_id, "tags": tags,
                    "geometry": [_point(a, b) for a, b in zip(lats, lons)]}, lats, lons)  # fmt: skip
        counts["ways"] += 1
    for rel_id, tags, members in sorted(relations, key=lambda r: r[0]):
        out_members, all_lats, all_lons = [], [], []
        for t, ref, role in members:
            if t != 1 or ref not in ways:
                continue
            lats, lons = geometry(ways[ref][1])
            all_lats += lats
            all_lons += lons
            out_members.append({"type": "way", "ref": ref, "role": role,
                                "geometry": [_point(a, b) for a, b in zip(lats, lons)]})  # fmt: skip
        writer.add({"type": "relation", "id": rel_id, "tags": tags, "members": out_members}, all_lats, all_lons)
        counts["relations"] += 1
    print("  %s: %s written (%.0f s)" % (path.name, counts, time.time() - started), file=sys.stderr)
    _NEEDED_WAYS, _NEEDED_NODES = frozenset(), array("q")
    return counts


def merge_tiles(folder: Path, cache: Path, tiles: Sequence[Tuple[float, float]], deg: float, generator: str,
                kind_of: TileKind = BUILDINGS) -> List[Path]:  # fmt: skip
    """Writes the tile files of `kind_of` from the JSON lines: each element once (the first line of its type and id), sorted
    by type (node, way, relation) and id."""
    order = {"node": 0, "way": 1, "relation": 2}
    out = []
    for key in tiles:
        elements: Dict[Tuple[int, int], str] = {}
        lines = folder / ("%.4f_%.4f.jsonl" % key)
        if lines.exists():
            with open(lines, encoding="utf-8") as f:
                for line in f:
                    head = json.loads(line)
                    elements.setdefault((order[head["type"]], head["id"]), line.rstrip("\n"))
        path = kind_of.tile_path(cache, key[0], key[1], deg)
        path.parent.mkdir(parents=True, exist_ok=True)
        tmp = path.with_name(path.name + ".part")
        with open(tmp, "w", encoding="utf-8", newline="\n") as f:
            f.write('{"version":0.6,"generator":%s,"elements":[\n' % json.dumps(generator))
            f.write(",\n".join(elements[k] for k in sorted(elements)))
            f.write("\n]}\n")
        tmp.replace(path)
        out.append(path)
    return out


# ---------------------------------------------------------------------------------------------------------------
# Download.


def extract_path(cache: Path, region: str) -> Path:
    return cache / "pbf" / (region.rsplit("/", 1)[-1] + "-latest.osm.pbf")


def download(cache: Path, regions: Sequence[str] = REGIONS) -> List[Path]:
    """The extracts in <cache>/pbf/, downloaded once (a `.part` file is resumed with an HTTP range request)."""
    paths = []
    for region in regions:
        path = extract_path(cache, region)
        paths.append(path)
        if path.exists():
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        part = path.with_name(path.name + ".part")
        for attempt in range(4):
            have = part.stat().st_size if part.exists() else 0
            headers = {"User-Agent": USER_AGENT}
            if have:
                headers["Range"] = "bytes=%d-" % have
            try:
                request = urllib.request.Request(GEOFABRIK + region + "-latest.osm.pbf", headers=headers)
                with urllib.request.urlopen(request, timeout=600) as response, open(part, "ab" if have else "wb") as f:
                    if have and response.status != 206:
                        f.truncate(0)
                    while True:
                        chunk = response.read(1 << 20)
                        if not chunk:
                            break
                        f.write(chunk)
                part.replace(path)
                break
            except OSError as error:
                print("%s failed (%s), retrying" % (region, error), file=sys.stderr)
                time.sleep(30 * 2**attempt)
        else:
            raise SystemExit("could not download %s (re-run to continue)" % region)
    return paths


def main(argv: Sequence[str]) -> None:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("command", choices=("download", "tiles", "areas"))
    parser.add_argument("--cache", default=str(DEFAULT_CACHE))
    parser.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2)))
    args = parser.parse_args(argv)
    cache = Path(os.path.expanduser(args.cache))
    paths = download(cache)
    if args.command == "download":
        return
    tiles = tile_grid(*THEATRE, TILE_DEG)
    kind_of = TOWN_AREAS if args.command == "areas" else BUILDINGS
    folder = cache / "pbf" / (kind_of.name + "_lines")
    for old in folder.glob("*.jsonl") if folder.exists() else []:
        old.unlink()
    writer = TileWriter(folder, tiles, TILE_DEG)
    dates = []
    for path in paths:
        stamp = header_timestamp(path)
        dates.append("%s %s" % (path.name, time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(stamp)) if stamp else "?"))
        extract_to_lines(path, writer, args.jobs, kind_of)
    writer.close()
    generator = "Geofabrik extracts (%s), tools/osm_pbf.py" % "; ".join(dates)
    out = merge_tiles(folder, cache, tiles, TILE_DEG, generator, kind_of)
    print("%d tiles, %.1f MB: %s" % (len(out), sum(p.stat().st_size for p in out) / 1e6, generator))


if __name__ == "__main__":
    main(sys.argv[1:])
