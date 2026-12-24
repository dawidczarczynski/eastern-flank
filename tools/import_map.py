#!/usr/bin/env python3
"""Tactical and operational hex maps from real geography (TASK-087, TASK-092a, ADR 0018). Python 3.8, stdlib only.

Usage:
  tools/import_map.py [<min_lon,min_lat,max_lon,max_lat>] [--profile=tactical|operational] [--center=<lat,lon>]
                      [--size=30x24] [--hex=250] [--sample=25] [--tile-deg=0.5] [--sea-seed=<lat,lon> ...]
                      --name=<id> --out=data/maps/<id>.tres [--display-name=<text>]
                      [--cache=~/.cache/eastern-flank/maps] [--offline] [--dem=<file.tif> ...] [--osm=<file.json>]
                      [--countries=<ISO>:<lat,lon>[,<ISO>:<lat,lon>...]]

The map is a rectangle of `--size` columns x rows of pointy-top hexes (offset layout, odd rows shifted east, like
MapTiles) whose neighbouring centres are `--hex` metres apart, centred on `--center` (or the bbox centre; without
`--size` the bbox extent decides it). It lies in the UTM zone of its centre (34N for the Suwalki Gap).

Inputs (downloaded once into the cache, outside git; the game never goes online):
- Elevation: Copernicus GLO-30 DEM tiles, the original Cloud Optimized GeoTIFFs from the public AWS bucket, kept
  as `<cache>/dem/Copernicus_DSM_COG_10_N<lat>_00_E<lon>_00_DEM.tif` (any GeoTIFF in geographic WGS84 degrees with
  float32 / int16 samples, uncompressed or deflate, predictor 1-3, works when passed with `--dem`).
- Land cover: the raw OpenStreetMap answer of the Overpass API to `overpass_query(bbox)` (JSON, `out body` with
  all nodes), kept as `<cache>/osm/osm_<s>_<w>_<n>_<e>.json` (bbox of the map plus `OSM_MARGIN_M`).
Missing cache files are downloaded unless `--offline`; `--dem` / `--osm` read the given files instead of the
cache (tests use the committed fixtures in tools/import_map_fixtures/).

Method (ADR 0018): a lattice of sample points every `SAMPLE_M` metres covers the map; each point gets the DEM
height (bilinear) and an OSM cover class (polygons rasterised by scanline, the later `LAND_COVER_PRIORITY` class wins).
The cover counts of a tactical hex come from the land-cover raster below (the cells inside the hex), its heights
from the lattice points. Per hex (`classify`, TASK-108 / ADR 0019): the dominant group of its points (water / forest / open, ties prefer open,
then forest) makes WATER or FOREST; an open hex is URBAN when built-up cover reaches `--urban-share` of its points,
MARSH when wetland reaches `--marsh-share`, HILLS when its relief (90th - 10th percentile of its heights) reaches
`--hills-relief` metres, FIELDS when farmland is its largest open cover class, else PLAINS.
Roads and rivers (`line_links`): rule road ways (`ROAD_HIGHWAYS`) and river ways (`RIVER_WATERWAYS`, named streams)
are densified every `LINE_STEP_M` metres and turned into links between consecutive hexes (a 6-bit mask per hex, bit i
towards the neighbour in `HEX_DIRECTIONS[i]`); a stretch shorter than `CLIP_M` that only clips a hex corner between
two neighbouring hexes is skipped. Links are stored on both land hexes, on the land side only towards water or off
the map, never on water (`store_links`).
The hex elevation is the mean DEM height of its open points (a DSM: forest canopy and buildings are skipped when
at least a quarter of the hex is open; a hex that is mostly forest takes the mean minus `--canopy`). Game
elevation: land = land_min + (metres - lowest land hex) x vertical scale (`--exaggeration` x true scale, reduced
so the highest hex stays at `TOP_ELEVATION`), water = `WATER_ELEVATION` (the game has one water plane at 0).

Profiles (`--profile`, TASK-092a, ADR 0018 "Operational maps"): `tactical` (default) is everything above;
`operational` is for the 5 km theatre map: hex 5000 m, lattice 250 m (`--sample`), Copernicus GLO-90 tiles
(`<cache>/dem/Copernicus_DSM_COG_30_N<lat>_00_E<lon>_00_DEM.tif`; `--dem=glo30|glo90` picks the cached DEM),
`classify_operational` (water / urban / forest / marsh shares, hills by relief, else plains - never fields), only
major roads (`OP_ROAD_HIGHWAYS`) and rivers / canals, the corner clip scaled with the hex (`clip_length`). Its OSM
input is fetched in `--tile-deg` tiles on a grid aligned to multiples of the tile size (`osm_tile_paths`, each
tile its own cache file `<cache>/osm/op1_<lat>_<lon>_<deg>.json`, retried and resumable); tiles are read one at a
time and areas / lines that appear in several tiles give the same result again (highest class per point, link
masks OR-ed). OSM has no sea polygons: `natural=coastline` ways are rasterised as a barrier and the sea is filled
from `--sea-seed` points (`fill_sea`; the theatre's defaults `OP_SEA_SEEDS` apply when they lie on the map).

Countries (TASK-113, operational only; ADR 0018 "Countries"): `--countries=PL:54.10,22.93,LT:54.90,23.90,...` gives each
country an ISO code and a seed point inside it (the operational defaults `OP_COUNTRIES` apply when they lie on the map).
The country-border ways are rasterised as barrier points on the lattice (`border_barrier`, supercover: every lattice
cell a segment crosses), a 4-connected flood fill from each seed owns its region (`fill_countries`; two seeds in one
region = a gap in the border line = error), barrier points take the majority of their 4 neighbours (ties: the first
country), and a hex takes the country with the most land points (`hex_country`; water hexes none). The border ways
come from the tagged `admin_level=2` ways of the land-cover tiles plus the borders-only tiles
`<cache>/osm/bd1_<lat>_<lon>_<deg>.json` (`border_query`: the member ways of the country relations touching the tile;
fetched like the land-cover tiles, `--offline` fails naming a missing tile). Written as `countries` and `country_rows`.
The borders are also written as lines for drawing (`border_lines`, `border_polylines`): the ways clipped to the map, chained
and Douglas-Peucker simplified (0.1 hex), in world units (x east, z south, hex size 1) - never snapped to hexes.

Places (TASK-112, operational only): the named OSM `place=city|town|village` nodes for the staff map's labels, fetched in
their own tiles `<cache>/osm/pl1_<lat>_<lon>_<deg>.json` (`places_query`; `--offline` fails naming a missing one) and
written as `place_names` (the local `name` tag, diacritics kept), `place_positions` (world units like `border_lines`)
and `place_ranks` (0 city, 1 town, 2 village), ordered by rank, then population, name and OSM id (`select_places`).
Cities and towns are all kept, villages only with `population` >= PLACE_MIN_VILLAGE_POPULATION, and the villages are
capped so that all places together are at most PLACE_MAX_TOTAL (largest first).

Graphic layers (TASK-126, operational only; GDD "Operational map", map principle): the drawn staff map is not made
of hexes, so the importer also writes three images of the whole lattice (one pixel per lattice point, `--sample`
= 250 m, row 0 north): `water` (1-bit: the water class of the lattice - lakes, reservoirs, riverbanks and the sea
fill), `cover` (8-bit: the lattice's COVER_CLASSES index, `LAYER_COVER_*`) and `relief` (8-bit hillshade of the
DEM heights at the lattice points, forest canopy removed, on every `--relief-step`-th point = 500 m (tent filtered,
`downsample`), sun from the north-west at 45 degrees, `--relief-z` vertical exaggeration; flat ground =
`RELIEF_FLAT`). They are stored as grayscale PNGs (deterministic: water and
cover unfiltered, relief with a fixed adaptive filter rule, zlib level 9), base64 `PackedByteArray`s in the `.tres` (`layer_*` fields). The rules grid
is computed exactly as without them (`Settings.layers`).

Tactical layer (`--profile=layer`, TASK-094b; ADR 0018 "Tactical layer"): the tactical terrain of a whole theatre for
contact battles, from the operational inputs (op1 OSM tiles, GLO-90, sea fill): 250 m hexes, a land-cover raster of
`--cover-cell` (16 m) cells (`_scanline_fill_fast`), per hex the counts of the raster cells inside it (`cell_counts`)
and the DEM at the centre and six points `LAYER_DEM_RADIUS_M` around it, the tactical `classify` (hills from
`LAYER_HILLS_RELIEF`); the sea is flood-filled on the `--sample` (50 m) lattice and copied into the raster. The op1
tiles have no farmland or grass, so the layer also reads land-use tiles `<cache>/osm/lu1_<lat>_<lon>_<deg>.json`
(`landuse_query`: the A / G areas of the tactical tag table, same grid, fetched like the op1 tiles with
`LANDUSE_PAUSE_S` between downloads): FIELDS where farmland is the largest open class, as in the tactical profile.
The op1 tiles have major roads only, so the layer also reads road tiles `<cache>/osm/rd1_<lat>_<lon>_<deg>.json`
(`roads_query`: the highway ways of `LAYER_ROAD_HIGHWAYS`, same grid, `ROADS_PAUSE_S` between downloads); they feed
only the real road geometry (`map_roads`, de-duplicated by way id with the op1 ways) and never the hex road links.
Written into the folder `--out` as `layer.tres` (TacticalLayer) and one zlib-compressed `chunk_<cx>_<cy>.tres`
(TacticalChunk) per `LAYER_CHUNK` square (`write_layer`), each with its window of the raster (`cover_windows`).

Land-cover raster (TASK-108g, ADR 0028 "Sub-hex land cover; hexes are mechanics only"): tactical maps and the
tactical layer keep the rasterised OSM areas as one LAND_COVER code per `--cover-cell` cell (0-6 the COVER_CLASSES,
7 orchard, 8 scrub / heath, 9 bare ground; the sub-classes count as their parent in the hex rules), row 0 north,
zlib in `land_cover` (ImportedMap) or per chunk in `cover` (TacticalChunk). The hex terrain is classified from the
counts of the raster cells inside each hex, so the view can draw the real outlines and the rules still see one type
per hex. Operational maps have no raster.

Field parcels (TASK-215a, ADR 0032; tactical only, opt-in `--parcels`): the real farmland / meadow / orchard polygons
split by roads, tracks, hedges and fences (tools/import_map_parcels.py; splitters from `<cache>/osm/pc1_<bbox>.json`
or `--parcel-osm`), written as the `parcel_*` fields. Without the flag the output is unchanged.

Tree features (TASK-199a; tactical only, opt-in `--trees`): the real single trees, tree rows, orchards and farmyards
(tools/import_map_trees.py; from `<cache>/osm/tr1_<bbox>.json` or `--tree-osm`), written as the `tree_*`,
`orchard_*` and `farmyard_*` fields after the parcels. Without the flag the output is unchanged.

Railways (TASK-219a, opt-in `--railways`): hex rail links, style bytes and points (tools/import_map_rail.py, tiles
`<cache>/osm/ra1_<lat>_<lon>_<deg>.json`) and the real lines (TASK-305, tools/import_map_rail_lines.py) as a packed
`RailGeometry` sub-resource `rails`, cut to the map or per layer chunk like the roads. `--rail-lines-only` makes just the
lines of a layer that exists (layout and bbox from its layer.tres).

Town ground (TASK-274a, ADR 0048; layer only, `--town-ground-only`): ground classes, town zones, area polygons, cycle
path ids and settlements of a layer that exists (tools/import_map_town.py), from its own committed chunks (dumped by
tools/layer_dump.sh, or `--layer-dump=<dir>`) and the town area tiles `<cache>/osm/ta1_<lat>_<lon>_<deg>.json` that
`tools/osm_pbf.py areas` makes; a missing tile always fails, nothing is downloaded. Written as one `town_<cx>_<cy>.tres`
per chunk for tools/layer_to_res.sh. `--town-ground-png=<file>` with `--center=<lat,lon>` and `--size=<metres>x<metres>`
draws the zones (left) and classes (right) of the layer's town ground instead.

Buildings (TASK-193, ADR 0043; layer only, opt-in `--buildings`): the real building footprints and their tags
(tools/import_map_buildings.py; from the building tiles `<cache>/osm/bu1_<lat>_<lon>_<deg>.json`, same grid as the
lu1 / rd1 tiles, `BUILDINGS_PAUSE_S` between downloads, `--offline` fails naming a missing one), one packed
`BuildingGeometry` sub-resource `buildings` per chunk. Without the flag the output is unchanged.

Output: a Godot text resource of class ImportedMap (src/core/data/imported_map.gd). The same inputs give a
byte-identical file: elements are processed in sorted order and every number is written with fixed decimals.
"""
from __future__ import annotations

import argparse
import base64
import json
import math
import os
import re
import struct
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import time
import zlib
from array import array
from collections import deque
from itertools import accumulate
from operator import itemgetter
from pathlib import Path
from typing import Callable, Dict, List, Optional, Sequence, Tuple

sys.path.insert(0, str(Path(__file__).resolve().parent))
import import_map_buildings as buildings  # noqa: E402
import import_map_colour as colour  # noqa: E402
import import_map_parcels as parcels  # noqa: E402
import import_map_rail as rail  # noqa: E402
import import_map_rail_lines as rail_lines  # noqa: E402
import import_map_roads as roads  # noqa: E402
import import_map_town as town  # noqa: E402
import import_map_trees as trees  # noqa: E402
import import_map_water as water  # noqa: E402

DEFAULT_CACHE = Path(os.path.expanduser("~/.cache/eastern-flank/maps"))
DEM_URL = "https://copernicus-dem-30m.s3.amazonaws.com/{name}/{name}.tif"
DEM_URLS = {"glo30": DEM_URL, "glo90": "https://copernicus-dem-90m.s3.amazonaws.com/{name}/{name}.tif"}
OVERPASS_URL = "https://overpass-api.de/api/interpreter"
USER_AGENT = "eastern-flank-map-import/1 (offline game map builder; one-off download)"
SQRT3 = math.sqrt(3.0)
SAMPLE_M = 25.0  # lattice step of the sample points (the DEM has ~30 m pixels)
OSM_MARGIN_M = 500.0  # land cover fetched around the map, so polygons crossing the edge are complete
# Game elevation bands (data/map/elevation_bands.tres): land starts at land_min, the camera ray starts at 3.0.
LAND_MIN = 0.12
TOP_ELEVATION = 2.2
WATER_ELEVATION = -0.4
SOURCES = (
    "Elevation: Copernicus GLO-30 DEM, produced using Copernicus WorldDEM-30 (c) DLR e.V. 2010-2014 and "
    "(c) Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA; "
    "all rights reserved. Land cover: (c) OpenStreetMap contributors, ODbL 1.0 (openstreetmap.org/copyright). "
    "See data/maps/CREDITS."
)
SOURCES_GLO90 = SOURCES.replace("GLO-30 DEM", "GLO-90 DEM").replace("WorldDEM-30", "WorldDEM-90")

# Cover classes in priority order (a later class wins where polygons overlap) and their map characters.
# Terrain (`classify`): W -> WATER, F -> FOREST by dominance; in an open hex U -> URBAN and M -> MARSH by share,
# then HILLS by relief, A -> FIELDS when it is the largest open class, else PLAINS.
COVER_CLASSES = ".GAUFMW"  # . unmapped, G grass/meadow/scrub, A fields, U urban, F forest, M marsh, W water
OPEN, FOREST, WATER = "open", "forest", "water"
TERRAIN_CHARS = {"plains": "P", "forest": "F", "hills": "H", "water": "W", "fields": "A", "urban": "U", "marsh": "M"}
# Land-cover raster (TASK-108g, ADR 0028 "Sub-hex land cover"): the stored cell codes. 0-6 are the COVER_CLASSES;
# 7-9 are finer classes of the open ground that count as their parent class (LAND_COVER_PARENT) in every per-hex
# rule. Overlapping areas keep the class that comes later in LAND_COVER_PRIORITY (the COVER_CLASSES order with the
# sub-classes right after their parent), so the parents win exactly as before.
LAND_COVER = ".GAUFMWOSB"  # + O orchard / vineyard / nursery, S scrub / heath, B bare (quarry, landfill, brownfield)
LAND_COVER_PARENT = ".GAUFMWAGG"
LAND_COVER_PRIORITY = ".GSBAOUFMW"
COVER_PRIORITY = [LAND_COVER_PRIORITY.index(c) for c in LAND_COVER]
PARENT_CODES = bytes(COVER_CLASSES.index(LAND_COVER_PARENT[k]) if k < len(LAND_COVER) else k for k in range(256))
COVER_CELL_M = 16.0  # cell of the land-cover raster of tactical maps and the tactical layer
URBAN_SHARE = 0.20  # a village core (~1 ha) of the 5.4 ha hex
MARSH_SHARE = 0.25

# Roads and rivers (TASK-108). Links per hex side: bit i of a hex's mask = a link towards the neighbour
# axial + HEX_DIRECTIONS[i] (the order of Hex.DIRECTIONS in the game).
HEX_DIRECTIONS = ((1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1))
LINK_CHARS = ".123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ#@"  # LINK_CHARS[mask], ImportedMap
ROAD_HIGHWAYS = ("motorway", "trunk", "primary", "secondary", "tertiary", "unclassified", "residential")
RIVER_WATERWAYS = ("river", "canal")  # plus `stream` with a name; ditches, drains and unnamed streams are ignored
LINE_STEP_M = 10.0  # densification of road / river lines
CLIP_M = 40.0  # a shorter stretch through a hex between two neighbouring hexes is a clipped corner
ROAD, RIVER = "road", "river"
# River water width in metres (TASK-216): the OSM `width` tag when valid, else by waterway class.
RIVER_WIDTH_BY_CLASS = {"stream": 3.0, "river": 8.0, "canal": 10.0}
RIVER_WIDTH_MIN_M, RIVER_WIDTH_MAX_M = 1.0, 60.0

_TAG_CLASSES: List[Tuple[str, Dict[str, str]]] = [
    # (tag key, {value: class}); "*" matches any value. First match in this order wins for one element.
    ("natural", {"water": "W", "bay": "W", "wetland": "M", "wood": "F", "grassland": "G", "heath": "S", "scrub": "S"}),
    ("waterway", {"riverbank": "W", "dock": "W"}),
    ("water", {"*": "W"}),
    ("landuse", {
        "reservoir": "W", "basin": "W", "forest": "F",
        "residential": "U", "commercial": "U", "industrial": "U", "retail": "U", "farmyard": "U",
        "garages": "U", "construction": "U", "railway": "U", "military": "U",
        "farmland": "A", "orchard": "O", "vineyard": "O", "allotments": "A", "plant_nursery": "O",
        "greenhouse_horticulture": "A",
        "meadow": "G", "grass": "G", "village_green": "G", "recreation_ground": "G", "cemetery": "G",
        "brownfield": "B", "greenfield": "G", "quarry": "B", "landfill": "B",
    }),
]  # fmt: skip

# Operational profile (TASK-092a, GDD "Operational map"): 5 km hexes read only major features. Urban areas without
# the large military training grounds (mostly forest and heath, they would make whole 5 km hexes urban); fields and
# grass are not told apart at this scale, so they are not downloaded (unmapped = plains).
OP_URBAN_LANDUSE = ("residential", "commercial", "industrial", "retail", "farmyard", "garages", "construction",
                    "railway")  # fmt: skip
_OP_TAG_CLASSES: List[Tuple[str, Dict[str, str]]] = [
    ("natural", {"water": "W", "bay": "W", "wetland": "M", "wood": "F"}),
    ("waterway", {"riverbank": "W", "dock": "W"}),
    ("water", {"*": "W"}),
    ("landuse", dict([("reservoir", "W"), ("basin", "W"), ("forest", "F")] + [(v, "U") for v in OP_URBAN_LANDUSE])),
]
# Tactical layer land use (follow-up of TASK-094b): the open cover classes the op1 tiles lack (A fields, G grass),
# with exactly the tactical tag mapping (`_TAG_CLASSES` restricted to A / G), fetched in their own `lu1` tiles.
_LANDUSE_TAG_CLASSES: List[Tuple[str, Dict[str, str]]] = [
    (key, {v: c for v, c in values.items() if LAND_COVER_PARENT[LAND_COVER.index(c)] in "AG"})
    for key, values in _TAG_CLASSES if key in ("natural", "landuse")
]
LANDUSE_QUERY_VERSION = "lu1"
LANDUSE_PAUSE_S = 5.0  # between two land-use tile downloads: the public Overpass server is shared
ROADS_QUERY_VERSION = "rd1"  # road tile files of the tactical layer (TASK-202), next to the `op1` / `lu1` tiles
ROADS_PAUSE_S = 5.0  # between two road tile downloads
LAYER_ROAD_HIGHWAYS = ("tertiary", "unclassified", "residential", "service", "track", "path", "footway", "cycleway")
OP_ROAD_HIGHWAYS = ("motorway", "trunk", "primary", "secondary")
OP_SEA_SEEDS = ((55.30, 20.60), (55.10, 21.05))  # the open Baltic west of the Curonian Spit; the Curonian Lagoon
OP_QUERY_VERSION = "op1"  # part of the tile file names: a changed query must not reuse old tiles
BORDER_QUERY_VERSION = "bd1"  # borders-only tile files (TASK-113), next to the `op1` land-cover tiles
PLACES_QUERY_VERSION = "pl1"  # place-node tile files (TASK-112), next to the `op1` land-cover tiles
PLACE_RANKS = {"city": 0, "town": 1, "village": 2}  # `place=` value -> rank written in `place_ranks`
PLACE_MIN_VILLAGE_POPULATION = 1000  # a village needs a `population` tag of at least this to get a label
PLACE_MAX_TOTAL = 400  # all places together; the smallest villages are dropped first, never a city or a town
OP_COUNTRIES = (("PL", 54.10, 22.93), ("LT", 54.90, 23.90), ("BY", 53.68, 23.83), ("RU", 54.71, 20.51))
# Suwalki, Kaunas, Grodno, Kaliningrad: the operational defaults of `--countries` (skipped when off the map)
NO_COUNTRY = 255
OSM_TILE_DEG = 0.5
DOWNLOAD_RETRIES = 3
RETRY_PAUSE_S = 60.0
# GDD "Operational map" thresholds (shares of a hex's sample points, relief in metres).
OP_WATER_SHARE = 0.50
OP_URBAN_SHARE = 0.15
OP_FOREST_SHARE = 0.50
OP_MARSH_SHARE = 0.25
OP_HILLS_RELIEF = 35.0  # GDD start 60 m gave 0.5 % hills on the real theatre; tuned (TASK-092a)
# Graphic layers (TASK-126): hillshade light and vertical exaggeration (the theatre's slopes over 250 m pixels are
# a few percent, true scale would leave the shading almost flat).
RELIEF_AZIMUTH = 315.0  # degrees clockwise from north: the sun in the north-west (cartographic convention)
RELIEF_ALTITUDE = 45.0
RELIEF_Z = 4.0
RELIEF_STEP = 2  # relief pixel = 2 x 2 lattice points (500 m): a 250 m hillshade made the theatre file load 0.2 s slower
RELIEF_FLAT = int(255.0 * math.sin(math.radians(RELIEF_ALTITUDE)) + 0.5)  # 180: the hillshade of flat ground


LAYER_SAMPLE_M = 50.0  # tactical layer (TASK-094b): cover lattice of the whole theatre at 250 m hexes
LAYER_LINE_STEP_M = 20.0
LAYER_CHUNK = 128  # hexes per chunk side (even, so every chunk starts on an even row)
LAYER_DEM_RADIUS_M = 110.0  # the six DEM points around a hex centre (GLO-90 pixels are ~90 m)
LAYER_HILLS_RELIEF = 10.0  # GLO-90 at 7 points: 10 m gives 142 hills on the suwalki.tres area (GLO-30, 15 m: 129)
LAYER_ELEVATION_OFFSET_M = 100.0  # stored height = round((metres + offset) / step), uint16
LAYER_ELEVATION_STEP_M = 0.1
LAYER_TERRAIN_CODES = {"plains": 0, "forest": 1, "hills": 2, "water": 3, "fields": 4, "urban": 5,
                       "marsh": 6}  # Terrain.Type  # fmt: skip


class Profile:
    """What a map scale reads: hex and lattice spacing, DEM, classifier, tag table, line classes, OSM tiling."""

    def __init__(self, name: str, hex_m: float, sample_m: float, dem: str, tag_classes: list,
                 road_highways: Tuple[str, ...], named_streams: bool, line_step_m: float, tiled: bool) -> None:  # fmt: skip
        self.name = name
        self.hex_m = hex_m
        self.sample_m = sample_m
        self.dem = dem
        self.tag_classes = tag_classes
        self.road_highways = road_highways
        self.named_streams = named_streams
        self.line_step_m = line_step_m
        self.tiled = tiled


PROFILES = {
    "tactical": Profile("tactical", 250.0, SAMPLE_M, "glo30", _TAG_CLASSES, ROAD_HIGHWAYS, True, LINE_STEP_M, False),
    "operational": Profile("operational", 5000.0, 250.0, "glo90", _OP_TAG_CLASSES, OP_ROAD_HIGHWAYS, False, 50.0, True),
}
PROFILES["layer"] = Profile("layer", 250.0, LAYER_SAMPLE_M, "glo90", _OP_TAG_CLASSES, OP_ROAD_HIGHWAYS, False,
                            LAYER_LINE_STEP_M, True)  # fmt: skip
TACTICAL = PROFILES["tactical"]
OPERATIONAL = PROFILES["operational"]
LAYER = PROFILES["layer"]


class Settings:
    """Everything `build_map` needs besides the layout and the inputs (the CLI options, resolved per profile)."""

    def __init__(self, profile: Profile = TACTICAL, sample_m: Optional[float] = None,
                 hills_relief: Optional[float] = None, canopy: float = 15.0, exaggeration: float = 1.5, water_share: float = OP_WATER_SHARE,
                 urban_share: Optional[float] = None, forest_share: float = OP_FOREST_SHARE,
                 marsh_share: float = MARSH_SHARE, sea_seeds: Sequence[Tuple[float, float]] = (),
                 default_seeds: Sequence[Tuple[float, float]] = (),
                 countries: Sequence[Tuple[str, float, float]] = (),
                 default_countries: Sequence[Tuple[str, float, float]] = (),
                 layers: Optional[bool] = None, relief_z: float = RELIEF_Z,
                 relief_step: int = RELIEF_STEP, cover_m: Optional[float] = None) -> None:  # fmt: skip
        operational = profile is OPERATIONAL
        self.profile = profile
        self.sample_m = sample_m if sample_m is not None else profile.sample_m
        default_relief = OP_HILLS_RELIEF if operational else LAYER_HILLS_RELIEF if profile.name == "layer" else 15.0
        self.hills_relief = hills_relief if hills_relief is not None else default_relief
        self.canopy = canopy
        self.exaggeration = exaggeration
        self.water_share = water_share
        self.urban_share = urban_share if urban_share is not None else (OP_URBAN_SHARE if operational else URBAN_SHARE)
        self.forest_share = forest_share
        self.marsh_share = marsh_share
        self.sea_seeds = list(sea_seeds)  # explicit: each must lie on the map's lattice, on the sea side
        self.default_seeds = list(default_seeds)  # the profile's: skipped when off the lattice
        self.countries = list(countries)  # (ISO code, lat, lon of a seed point): explicit, each must lie on the map
        self.default_countries = list(default_countries)  # the profile's: skipped when off the map
        self.layers = operational if layers is None else layers  # graphic layers (TASK-126): operational maps
        self.relief_z = relief_z
        self.relief_step = relief_step
        # Land-cover raster cell (TASK-108g): tactical maps and the tactical layer; 0 = none (operational maps).
        self.cover_m = cover_m if cover_m is not None else (0.0 if operational else COVER_CELL_M)


# ---------------------------------------------------------------------------------------------------------------
# Projection: WGS84 <-> UTM (transverse Mercator, Krueger series to n^3; millimetre accuracy within a zone).

_A = 6378137.0
_F = 1.0 / 298.257223563
_N = _F / (2.0 - _F)
_RECT = _A / (1.0 + _N) * (1.0 + _N**2 / 4.0 + _N**4 / 64.0)
_ALPHA = (_N / 2 - 2 * _N**2 / 3 + 5 * _N**3 / 16, 13 * _N**2 / 48 - 3 * _N**3 / 5, 61 * _N**3 / 240)
_BETA = (_N / 2 - 2 * _N**2 / 3 + 37 * _N**3 / 96, _N**2 / 48 + _N**3 / 15, 17 * _N**3 / 480)
_DELTA = (2 * _N - 2 * _N**2 / 3 - 2 * _N**3, 7 * _N**2 / 3 - 8 * _N**3 / 5, 56 * _N**3 / 15)
_K0 = 0.9996
_E0 = 500000.0
_C = 2.0 * math.sqrt(_N) / (1.0 + _N)


def utm_zone(lon: float) -> int:
    return int(math.floor((lon + 180.0) / 6.0)) + 1


def _central_meridian(zone: int) -> float:
    return math.radians(zone * 6.0 - 183.0)


def to_utm(lat: float, lon: float, zone: int) -> Tuple[float, float]:
    """(easting, northing) in metres of a WGS84 point in UTM zone `zone`, northern hemisphere."""
    phi = math.radians(lat)
    dlam = math.radians(lon) - _central_meridian(zone)
    t = math.sinh(math.atanh(math.sin(phi)) - _C * math.atanh(_C * math.sin(phi)))
    xi_p = math.atan2(t, math.cos(dlam))
    eta_p = math.atanh(math.sin(dlam) / math.sqrt(1.0 + t * t))
    xi = xi_p
    eta = eta_p
    for j, a in enumerate(_ALPHA, 1):
        xi += a * math.sin(2 * j * xi_p) * math.cosh(2 * j * eta_p)
        eta += a * math.cos(2 * j * xi_p) * math.sinh(2 * j * eta_p)
    return _E0 + _K0 * _RECT * eta, _K0 * _RECT * xi


def from_utm(easting: float, northing: float, zone: int) -> Tuple[float, float]:
    """(lat, lon) in degrees of a UTM point (inverse of `to_utm`)."""
    xi = northing / (_K0 * _RECT)
    eta = (easting - _E0) / (_K0 * _RECT)
    xi_p = xi
    eta_p = eta
    for j, b in enumerate(_BETA, 1):
        xi_p -= b * math.sin(2 * j * xi) * math.cosh(2 * j * eta)
        eta_p -= b * math.cos(2 * j * xi) * math.sinh(2 * j * eta)
    chi = math.asin(math.sin(xi_p) / math.cosh(eta_p))
    phi = chi
    for j, d in enumerate(_DELTA, 1):
        phi += d * math.sin(2 * j * chi)
    lam = _central_meridian(zone) + math.atan2(math.sinh(eta_p), math.cos(xi_p))
    return math.degrees(phi), math.degrees(lam)


# ---------------------------------------------------------------------------------------------------------------
# GeoTIFF reader (the subset DEMs use): tiles or strips, no compression or deflate, predictor 1/2/3.

_TIFF_TYPES = {1: "B", 2: "s", 3: "H", 4: "I", 6: "b", 8: "h", 9: "i", 11: "f", 12: "d", 16: "Q"}


class GeoTiff:
    """One-band GeoTIFF in geographic degrees; decodes only the blocks that are sampled."""

    def __init__(self, path: Path) -> None:
        self.path = Path(path)
        self._data = self.path.read_bytes()
        head = self._data[:2]
        if head not in (b"II", b"MM"):
            raise ValueError("%s: not a TIFF" % path)
        self._bo = "<" if head == b"II" else ">"
        (magic, ifd) = struct.unpack(self._bo + "HI", self._data[2:8])
        if magic != 42:
            raise ValueError("%s: BigTIFF / unknown TIFF variant" % path)
        tags = self._read_ifd(ifd)
        self.width = tags[256][0]
        self.height = tags[257][0]
        bits = tags.get(258, (1,))[0]
        fmt = tags.get(339, (1,))[0]
        self._compression = tags.get(259, (1,))[0]
        self._predictor = tags.get(317, (1,))[0]
        if tags.get(277, (1,))[0] != 1:
            raise ValueError("%s: only one-band rasters are supported" % path)
        if (fmt, bits) == (3, 32):
            self._sample = "f"
        elif (fmt, bits) in ((1, 16), (2, 16)):
            self._sample = "H" if fmt == 1 else "h"
        else:
            raise ValueError("%s: unsupported sample format %s/%s bits" % (path, fmt, bits))
        if self._compression not in (1, 8, 32946):
            raise ValueError("%s: unsupported compression %s" % (path, self._compression))
        if 322 in tags:
            self._block_w, self._block_h = tags[322][0], tags[323][0]
            self._offsets, self._counts = tags[324], tags[325]
        else:
            self._block_w, self._block_h = self.width, tags.get(278, (self.height,))[0]
            self._offsets, self._counts = tags[273], tags[279]
        self._blocks_across = -(-self.width // self._block_w)
        scale = tags[33550]
        tie = tags[33922]
        keys = tags.get(34735, ())
        pixel_is_point = any(keys[i] == 1025 and keys[i + 3] == 2 for i in range(4, len(keys), 4))
        half = 0.0 if pixel_is_point else 0.5
        self.dx, self.dy = scale[0], scale[1]
        # Degrees of the centre of pixel (0, 0).
        self.lon0 = tie[3] + (half - tie[0]) * self.dx
        self.lat0 = tie[4] - (half - tie[1]) * self.dy
        self._cache: Dict[int, Sequence[float]] = {}

    def _read_ifd(self, offset: int) -> Dict[int, tuple]:
        bo = self._bo
        count = struct.unpack(bo + "H", self._data[offset : offset + 2])[0]
        tags: Dict[int, tuple] = {}
        for i in range(count):
            entry = self._data[offset + 2 + i * 12 : offset + 14 + i * 12]
            tag, typ, n = struct.unpack(bo + "HHI", entry[:8])
            code = _TIFF_TYPES.get(typ)
            if code is None:
                continue
            size = struct.calcsize(code) * n
            raw = entry[8 : 8 + size] if size <= 4 else self._data[struct.unpack(bo + "I", entry[8:12])[0] :][:size]
            tags[tag] = (raw,) if code == "s" else struct.unpack(bo + code * n, raw)
        return tags

    def _block(self, index: int) -> Sequence[float]:
        if index in self._cache:
            return self._cache[index]
        raw = self._data[self._offsets[index] : self._offsets[index] + self._counts[index]]
        if self._compression != 1:
            raw = zlib.decompress(raw)
        size = struct.calcsize(self._sample)
        w = self._block_w
        rows = len(raw) // (w * size)
        if self._predictor == 3:  # floating point: per row, byte-wise differences of byte planes (MSB first)
            out = bytearray(rows * w * size)
            stride = w * size
            for r in range(rows):
                row = bytes(v & 0xFF for v in accumulate(raw[r * stride : (r + 1) * stride]))
                for p in range(size):
                    out[r * stride + p : (r + 1) * stride : size] = row[p * w : (p + 1) * w]
            values = list(struct.unpack(">%d%s" % (rows * w, self._sample), bytes(out)))
        else:
            values = list(struct.unpack("%s%d%s" % (self._bo, rows * w, self._sample), raw[: rows * w * size]))
            if self._predictor == 2:  # horizontal integer differences
                for r in range(rows):
                    for i in range(1, w):
                        values[r * w + i] += values[r * w + i - 1]
        # Compact storage, the same values: float32 samples stay float32, integers fit a double exactly.
        self._cache[index] = array("f" if self._sample == "f" else "d", values)
        return values

    def pixel(self, i: int, j: int) -> float:
        i = min(max(i, 0), self.width - 1)
        j = min(max(j, 0), self.height - 1)
        bw, bh = self._block_w, self._block_h
        block = self._block((j // bh) * self._blocks_across + i // bw)
        return float(block[(j % bh) * bw + i % bw])

    def contains(self, lat: float, lon: float) -> bool:
        fi = (lon - self.lon0) / self.dx
        fj = (self.lat0 - lat) / self.dy
        return -0.5 <= fi <= self.width - 0.5 and -0.5 <= fj <= self.height - 0.5

    def sample(self, lat: float, lon: float) -> float:
        """Bilinear height between the four nearest pixel centres."""
        fi = (lon - self.lon0) / self.dx
        fj = (self.lat0 - lat) / self.dy
        i = int(math.floor(fi))
        j = int(math.floor(fj))
        u = fi - i
        v = fj - j
        top = self.pixel(i, j) * (1 - u) + self.pixel(i + 1, j) * u
        bottom = self.pixel(i, j + 1) * (1 - u) + self.pixel(i + 1, j + 1) * u
        return top * (1 - v) + bottom * v


class Dem:
    """Several DEM tiles; a point is read from the first tile (sorted by path) that contains it."""

    def __init__(self, paths: Sequence[Path]) -> None:
        self.tiles = [GeoTiff(p) for p in sorted(paths, key=lambda p: Path(p).name)]
        self._candidates: Dict[Tuple[int, int], List[GeoTiff]] = {}

    def _cell(self, lat: float, lon: float) -> List[GeoTiff]:
        """The tiles (in order) that may contain a point of the 1-degree cell of (lat, lon)."""
        key = (int(math.floor(lat)), int(math.floor(lon)))
        found = self._candidates.get(key)
        if found is None:
            found = []
            for t in self.tiles:
                west, east = t.lon0 - t.dx, t.lon0 + t.width * t.dx
                north, south = t.lat0 + t.dy, t.lat0 - t.height * t.dy
                if west <= key[1] + 1 and east >= key[1] and south <= key[0] + 1 and north >= key[0]:
                    found.append(t)
            self._candidates[key] = found
        return found

    def sample(self, lat: float, lon: float) -> float:
        for tile in self._cell(lat, lon):
            if tile.contains(lat, lon):
                return tile.sample(lat, lon)
        raise ValueError("no DEM tile covers %.5f, %.5f" % (lat, lon))


def copernicus_tile_name(lat: int, lon: int, dem: str = "glo30") -> str:
    """Copernicus COG tile name; GLO-30 tiles are `_10_` (1 arc second), GLO-90 tiles `_30_` (3 arc seconds)."""
    ns = "N" if lat >= 0 else "S"
    ew = "E" if lon >= 0 else "W"
    res = {"glo30": "10", "glo90": "30"}[dem]
    return "Copernicus_DSM_COG_%s_%s%02d_00_%s%03d_00_DEM" % (res, ns, abs(lat), ew, abs(lon))


# ---------------------------------------------------------------------------------------------------------------
# OpenStreetMap land cover.


def overpass_query(south: float, west: float, north: float, east: float) -> str:
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    return "\n".join([
        "[out:json][timeout:180];",
        "(",
        '  wr["natural"~"^(water|bay|wetland|wood|grassland|heath|scrub)$"](%s);' % bbox,
        '  wr["landuse"](%s);' % bbox,
        '  wr["water"](%s);' % bbox,
        '  wr["waterway"](%s);' % bbox,
        '  way["highway"~"^(motorway|trunk|primary|secondary|tertiary|unclassified|residential|track)$"](%s);' % bbox,
        ");",
        "(._;>;);",
        "out body;",
    ])  # fmt: skip


def border_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one borders-only tile (TASK-113): the member ways of the country-border relations
    (`boundary=administrative`, `admin_level=2`) that touch the bbox, with their nodes. Most of the Poland - Russia and
    Lithuania - Russia borders are untagged members of these relations, so the tagged `admin_level=2` ways of the land-cover
    tiles miss them. Whole ways come back (no clipping), but only ways touching the bbox, never whole countries."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    return "\n".join([
        "[out:json][timeout:900];",
        'rel["boundary"="administrative"]["admin_level"="2"](%s);' % bbox,
        "way(r)(%s);" % bbox,
        "(._;>;);",
        "out body;",
    ])  # fmt: skip


def places_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one place tile (TASK-112): the named `place=city|town|village` nodes of the bbox."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    return "\n".join([
        "[out:json][timeout:900];",
        'node["place"~"^(%s)$"]["name"](%s);' % ("|".join(PLACE_RANKS), bbox),
        "out body;",
    ])  # fmt: skip


def operational_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one operational tile: only what the operational profile reads (forest, water, wetland,
    urban land use, major roads, rivers and canals) plus the coastline (sea fill) and the country borders
    (`admin_level=2` ways, read by TASK-113)."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    landuse = "|".join(["forest", "reservoir", "basin"] + list(OP_URBAN_LANDUSE))
    return "\n".join([
        "[out:json][timeout:900];",
        "(",
        '  wr["natural"~"^(water|bay|wetland|wood)$"](%s);' % bbox,
        '  wr["landuse"~"^(%s)$"](%s);' % (landuse, bbox),
        '  wr["water"](%s);' % bbox,
        '  wr["waterway"~"^(riverbank|dock)$"](%s);' % bbox,
        '  way["highway"~"^(%s)(_link)?$"](%s);' % ("|".join(OP_ROAD_HIGHWAYS), bbox),
        '  way["waterway"~"^(river|canal)$"](%s);' % bbox,
        '  way["natural"="coastline"](%s);' % bbox,
        '  way["boundary"="administrative"]["admin_level"="2"](%s);' % bbox,
        ");",
        "(._;>;);",
        "out body;",
    ])  # fmt: skip


def landuse_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one land-use tile of the tactical layer: the farmland and grass areas (the A / G values of
    `_LANDUSE_TAG_CLASSES`) that the operational `op1` tiles do not have."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    tables = dict(_LANDUSE_TAG_CLASSES)
    return "\n".join([
        "[out:json][timeout:900];",
        "(",
        '  wr["natural"~"^(%s)$"](%s);' % ("|".join(sorted(tables["natural"])), bbox),
        '  wr["landuse"~"^(%s)$"](%s);' % ("|".join(sorted(tables["landuse"])), bbox),
        ");",
        "(._;>;);",
        "out body;",
    ])  # fmt: skip


def roads_query(south: float, west: float, north: float, east: float) -> str:
    """Overpass query of one road tile of the tactical layer (TASK-202): the highway ways the operational `op1` tiles do
    not have (`LAYER_ROAD_HIGHWAYS` and their `_link`s) with all their tags (highway, surface, width, lanes, oneway,
    bridge, tunnel, layer) and nodes."""
    bbox = "%.5f,%.5f,%.5f,%.5f" % (south, west, north, east)
    return "\n".join([
        "[out:json][timeout:900];",
        "(",
        '  way["highway"~"^(%s)(_link)?$"](%s);' % ("|".join(LAYER_ROAD_HIGHWAYS), bbox),
        ");",
        "(._;>;);",
        "out body;",
    ])  # fmt: skip


def cover_class(tags: Dict[str, str], table: Optional[list] = None) -> Optional[str]:
    """Cover class character of an OSM area's tags, or None when the area does not set the cover."""
    for key, values in _TAG_CLASSES if table is None else table:
        value = tags.get(key)
        if value is None:
            continue
        if value in values:
            return values[value]
        if "*" in values:
            return values["*"]
    return None


def _assemble_rings(ways: List[List[int]]) -> List[List[int]]:
    """Closed node rings from way node lists, joined end to end in list order; open leftovers are dropped."""
    unused = [w for w in ways if len(w) >= 2]
    rings = []
    while unused:
        ring = list(unused.pop(0))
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
            rings.append(ring)
    return rings


def osm_areas(osm: dict, table: Optional[list] = None) -> List[Tuple[str, List[List[Tuple[float, float]]]]]:
    """(cover class, rings of (lat, lon)) of every land-cover area, sorted by priority, then element type and id.
    Closed ways are areas; multipolygon relations assemble all member ways into rings (filled even-odd)."""
    nodes: Dict[int, Tuple[float, float]] = {}
    ways: Dict[int, dict] = {}
    relations = []
    for el in osm.get("elements", []):
        if el.get("type") == "node":
            nodes[el["id"]] = (el["lat"], el["lon"])
        elif el.get("type") == "way":
            ways[el["id"]] = el
        elif el.get("type") == "relation":
            relations.append(el)
    areas = []

    def rings_of(node_rings: List[List[int]]) -> List[List[Tuple[float, float]]]:
        return [[nodes[n] for n in ring] for ring in node_rings if all(n in nodes for n in ring)]

    for way_id in sorted(ways):
        way = ways[way_id]
        cls = cover_class(way.get("tags", {}), table)
        refs = way.get("nodes", [])
        if cls and len(refs) >= 4 and refs[0] == refs[-1]:
            rings = rings_of([refs])
            if rings:
                areas.append((COVER_PRIORITY[LAND_COVER.index(cls)], 0, way_id, cls, rings))
    for rel in sorted(relations, key=lambda r: r["id"]):
        tags = rel.get("tags", {})
        cls = cover_class(tags, table)
        if not cls or tags.get("type") not in ("multipolygon", "boundary"):
            continue
        members = [ways[m["ref"]]["nodes"] for m in rel.get("members", []) if m.get("type") == "way" and m.get("ref") in ways]
        rings = rings_of(_assemble_rings(members))
        if rings:
            areas.append((COVER_PRIORITY[LAND_COVER.index(cls)], 1, rel["id"], cls, rings))
    areas.sort(key=lambda a: a[:3])
    return [(a[3], a[4]) for a in areas]


def line_kind(tags: Dict[str, str], profile: Optional[Profile] = None) -> Optional[str]:
    """ROAD, RIVER or None for an OSM way's tags (rule roads and rivers only, TASK-108; the operational profile
    reads only major roads and no streams, TASK-092a)."""
    profile = profile or TACTICAL
    if tags.get("area") == "yes":
        return None
    highway = tags.get("highway", "")
    roads = profile.road_highways
    if highway in roads or (highway.endswith("_link") and highway[: -len("_link")] in roads):
        return ROAD
    waterway = tags.get("waterway", "")
    if waterway in RIVER_WATERWAYS or (profile.named_streams and waterway == "stream" and tags.get("name")):
        return RIVER
    return None


def river_width_m(tags: Dict[str, str]) -> int:
    """Water width in whole metres of a river way (TASK-216): the `width` tag when it holds a positive number
    ("12", "12 m", "12.5", a decimal comma), clamped to RIVER_WIDTH_MIN_M..RIVER_WIDTH_MAX_M; junk, zero and
    negative values fall back to the class default (stream 3, river 8, canal 10; anything else 8)."""
    raw = tags.get("width", "").strip().lower().replace(",", ".")
    if raw.endswith("m"):
        raw = raw[:-1].strip()
    try:
        value = float(raw)
    except ValueError:
        value = 0.0
    if not (value > 0.0 and math.isfinite(value)):
        value = RIVER_WIDTH_BY_CLASS.get(tags.get("waterway", ""), RIVER_WIDTH_BY_CLASS["river"])
    return int(round(min(RIVER_WIDTH_MAX_M, max(RIVER_WIDTH_MIN_M, value))))


def tile_river_widths(layout: "HexLayout", link_widths: Dict[tuple, int], masks: Dict[Tuple[int, int], int]
                      ) -> Dict[Tuple[int, int], int]:  # fmt: skip
    """(col, row) -> water width in metres of every river hex of `masks`: the widest river link that touches it
    (both ends of a link), so a tributary joining a big river keeps the big one's width in that hex."""
    widths: Dict[Tuple[int, int], int] = {}
    for (a, b), width in sorted(link_widths.items()):
        for end in (a, b):
            tile = layout.offset(*end)
            if masks.get(tile, 0):
                widths[tile] = max(widths.get(tile, 0), width)
    return widths


def road_style_byte(tags: Dict[str, str]) -> int:
    """Road style byte of an OSM road way (TASK-202, RoadStyles.make_style): low 4 bits = class id from the `highway`
    tag (motorway / trunk 1, primary 2, secondary / tertiary 3, residential / unclassified 4, service / track 5,
    path / footway / cycleway 6; `*_link` takes the parent class), high 4 bits = surface id from the `surface` tag
    (asphalt / paved / concrete 1, gravel / compacted / fine_gravel 2, dirt / ground / earth / unpaved / grass /
    sand 3). 0 = unknown (class or surface): readers use the default look."""
    return roads.class_id(tags) | (roads.surface_id(tags) << 4)


def osm_coastlines(osm: dict) -> List[Tuple[int, List[Tuple[float, float]]]]:
    """(way id, [(lat, lon), ...]) of every `natural=coastline` way, sorted by id (land on the left, OSM rule)."""
    nodes: Dict[int, Tuple[float, float]] = {}
    ways = []
    for el in osm.get("elements", []):
        if el.get("type") == "node":
            nodes[el["id"]] = (el["lat"], el["lon"])
        elif el.get("type") == "way" and el.get("tags", {}).get("natural") == "coastline":
            ways.append(el)
    lines = []
    for way in sorted(ways, key=lambda w: w["id"]):
        points = [nodes[n] for n in way.get("nodes", []) if n in nodes]
        if len(points) >= 2:
            lines.append((way["id"], points))
    return lines


def osm_borders(osm: dict, all_ways: bool = False) -> Dict[int, List[Tuple[float, float]]]:
    """Way id -> [(lat, lon), ...] of the country-border ways of an Overpass answer: the ways tagged
    `boundary=administrative` + `admin_level=2`, or - in a borders-only tile (`all_ways`) - every way."""
    nodes: Dict[int, Tuple[float, float]] = {}
    ways = []
    for el in osm.get("elements", []):
        if el.get("type") == "node":
            nodes[el["id"]] = (el["lat"], el["lon"])
        elif el.get("type") == "way":
            tags = el.get("tags", {})
            if all_ways or (tags.get("boundary") == "administrative" and tags.get("admin_level") == "2"):
                ways.append(el)
    lines = {}
    for way in ways:
        points = [nodes[n] for n in way.get("nodes", []) if n in nodes]
        if len(points) >= 2:
            lines[way["id"]] = points
    return lines


def _population(tags: Dict[str, str]) -> int:
    """The `population` tag as a number (digits only, so "1 200" and "1,200" count); 0 when missing or unreadable."""
    digits = "".join(ch for ch in tags.get("population", "") if ch.isdigit())
    return int(digits) if digits else 0


def osm_places(osm: dict) -> List[dict]:
    """The named city / town / village nodes of an Overpass answer as dicts `id`, `rank` (PLACE_RANKS), `name` (the
    local `name` tag unchanged, no `name:en`), `population` (0 = unknown), `lat`, `lon`, sorted by id."""
    places = []
    for el in osm.get("elements", []):
        if el.get("type") != "node":
            continue
        tags = el.get("tags", {})
        name = tags.get("name", "").strip()
        if tags.get("place") in PLACE_RANKS and name:
            places.append({"id": el["id"], "rank": PLACE_RANKS[tags["place"]], "name": name,
                           "population": _population(tags), "lat": el["lat"], "lon": el["lon"]})  # fmt: skip
    return sorted(places, key=lambda p: p["id"])


def select_places(places: Sequence[dict], layout: "HexLayout", zone: int) -> List[dict]:
    """The places that get a label (TASK-112): each OSM node once, inside the map's rectangle; every city and town,
    villages only with a population of at least PLACE_MIN_VILLAGE_POPULATION and - to keep the total at most
    PLACE_MAX_TOTAL - the largest first (then name, then OSM id). Result: dicts `name`, `rank`, `x`, `z` (world units
    like `border_lines`: x east, z south, hex size 1, tile (0, 0) centre = (0, 0)), ordered by rank, then population
    (largest first), name and OSM id - the order the file keeps and a view may rely on."""
    m = layout.metres_per_unit
    min_e, min_n, max_e, max_n = layout.bounds()
    unique: Dict[int, dict] = {}
    for place in places:
        unique.setdefault(place["id"], place)
    kept = []
    for place in unique.values():
        if place["rank"] == PLACE_RANKS["village"] and place["population"] < PLACE_MIN_VILLAGE_POPULATION:
            continue
        e, n = to_utm(place["lat"], place["lon"], zone)
        if min_e <= e <= max_e and min_n <= n <= max_n:
            kept.append(dict(place, x=(e - layout.origin_e) / m, z=(layout.origin_n - n) / m))
    kept.sort(key=lambda p: (p["rank"], -p["population"], p["name"], p["id"]))
    villages = [p for p in kept if p["rank"] == PLACE_RANKS["village"]]
    if len(kept) > PLACE_MAX_TOTAL:
        drop = {p["id"] for p in villages[max(0, PLACE_MAX_TOTAL - (len(kept) - len(villages))):]}
        kept = [p for p in kept if p["id"] not in drop]
    return kept


def osm_lines(osm: dict, profile: Optional[Profile] = None) -> List[Tuple[str, List[Tuple[float, float]]]]:
    """(ROAD or RIVER, [(lat, lon), ...]) of every road and river way, sorted by (kind, way id)."""
    return [(kind, points) for kind, _, points in osm_tagged_lines(osm, profile)]


def osm_tagged_lines(osm: dict, profile: Optional[Profile] = None
                     ) -> List[Tuple[str, Dict[str, str], List[Tuple[float, float]]]]:  # fmt: skip
    """`osm_lines` with the way's tags: (ROAD or RIVER, tags, [(lat, lon), ...]), sorted by (kind, way id)."""
    nodes: Dict[int, Tuple[float, float]] = {}
    ways = []
    for el in osm.get("elements", []):
        if el.get("type") == "node":
            nodes[el["id"]] = (el["lat"], el["lon"])
        elif el.get("type") == "way":
            ways.append(el)
    lines = []
    for way in ways:
        kind = line_kind(way.get("tags", {}), profile)
        points = [nodes[n] for n in way.get("nodes", []) if n in nodes]
        if kind and len(points) >= 2:
            lines.append((kind, way["id"], way.get("tags", {}), points))
    lines.sort(key=lambda line: line[:2])
    return [(kind, tags, points) for kind, _, tags, points in lines]


ROAD_CLASS_BY_HIGHWAY = {"motorway": 1, "trunk": 1, "primary": 2}  # drawn road class; the rest (secondary) is 3
RIVER_MAJOR_M = 80000.0  # a river with a course (length from its source) of at least this is class 2 (major)
ROAD_T1_MIN_M = 80000.0  # a connected class-1 road network shorter than this is drawn as class 2
RIVER_NAMED_M = 30000.0  # ... at least this is class 1
LINE_TOLERANCE = 0.04  # Douglas-Peucker tolerance of the drawn road / river lines, hex units (~115 m at 5 km hexes)


def osm_line_ways(osm: dict, profile: Optional[Profile] = None) -> List[Tuple[str, int, Dict[str, str], list, tuple]]:
    """(ROAD or RIVER, way id, tags, [(lat, lon), ...], (first node id, last node id)) of every road and river way,
    like `osm_lines` but keeping what the drawn lines need (the tags, the end nodes that join the ways)."""
    nodes: Dict[int, Tuple[float, float]] = {}
    ways = []
    for el in osm.get("elements", []):
        if el.get("type") == "node":
            nodes[el["id"]] = (el["lat"], el["lon"])
        elif el.get("type") == "way":
            ways.append(el)
    found = []
    for way in ways:
        tags = way.get("tags", {})
        kind = line_kind(tags, profile)
        points = [nodes[n] for n in way.get("nodes", []) if n in nodes]
        if kind and len(points) >= 2:
            found.append((kind, way["id"], tags, points, (way["nodes"][0], way["nodes"][-1])))
    found.sort(key=lambda line: line[:2])
    return found


def road_classes(ways: Dict[int, tuple]) -> Dict[int, int]:
    """Class of every road way: 1 = motorway / trunk, 2 = primary, 3 = secondary, then a way takes the better class of a
    neighbour it continues without a junction (two ways of class <= 2 meet at an end node), repeated until stable - so
    a road that changes its tag along its course (a trunk bypass between primary stretches) is one class from end to
    end and never shows up alone when the lesser classes are hidden."""
    cls = {}
    for way_id, (tags, _, _) in ways.items():
        highway = tags.get("highway", "")
        if highway.endswith("_link"):
            highway = highway[: -len("_link")]
        cls[way_id] = ROAD_CLASS_BY_HIGHWAY.get(highway, 3)
    at_node: Dict[int, List[int]] = {}
    for way_id, (_, _, ends) in ways.items():
        if cls[way_id] <= 2:
            for node in set(ends):
                at_node.setdefault(node, []).append(way_id)
    changed = True
    while changed:
        changed = False
        for owners in at_node.values():
            if len(owners) == 2:
                best = min(cls[owners[0]], cls[owners[1]])
                for way_id in owners:
                    if cls[way_id] != best:
                        cls[way_id] = best
                        changed = True
    # A short, unconnected class-1 corridor (an expressway bypass whose neighbours are lesser roads) would stand
    # alone on the far zoom level: it is shown with the primary roads instead.
    parent = {w: w for w in ways if cls[w] == 1}

    def find(w: int) -> int:
        while parent[w] != w:
            parent[w] = parent[parent[w]]
            w = parent[w]
        return w

    first_at: Dict[int, int] = {}
    for way_id in sorted(parent):
        for node in set(ways[way_id][2]):
            if node in first_at:
                parent[find(way_id)] = find(first_at[node])
            else:
                first_at[node] = way_id
    total: Dict[int, float] = {}
    for way_id in parent:
        line = ways[way_id][1]
        total[find(way_id)] = total.get(find(way_id), 0.0) + sum(math.dist(p, q) for p, q in zip(line, line[1:]))
    for way_id in parent:
        if total[find(way_id)] < ROAD_T1_MIN_M:
            cls[way_id] = 2
    return cls


def river_classes(ways: Dict[int, tuple]) -> Dict[int, int]:
    """Class of every river way from the length of its course (projected metres, the longest way up the river from
    its far end, which OSM draws downstream): 2 = at least RIVER_MAJOR_M, 1 = at least RIVER_NAMED_M, 0 = the rest.
    The class never drops downstream, so a river does not vanish where its name or country changes."""
    length = {w: sum(math.dist(a, b) for a, b in zip(line, line[1:])) for w, (_, line, _) in ways.items()}
    ending_at: Dict[int, List[int]] = {}
    for way_id, (_, _, ends) in ways.items():
        ending_at.setdefault(ends[1], []).append(way_id)
    course: Dict[int, float] = {}
    for start in sorted(ways):
        stack = [start]
        on_path = {start}
        while stack:
            way_id = stack[-1]
            if way_id in course:
                stack.pop()
                continue
            pending = [u for u in ending_at.get(ways[way_id][2][0], []) if u not in course and u not in on_path]
            if pending:
                stack.append(pending[0])
                on_path.add(pending[0])
                continue
            up = [course[u] for u in ending_at.get(ways[way_id][2][0], []) if u in course and u != way_id]
            course[way_id] = length[way_id] + (max(up) if up else 0.0)
            on_path.discard(way_id)
            stack.pop()
    return {w: 2 if c >= RIVER_MAJOR_M else (1 if c >= RIVER_NAMED_M else 0) for w, c in course.items()}


def drawn_lines(layout: "HexLayout", ways: Dict[int, tuple], kind: str) -> Tuple[List[list], List[int]]:
    """The real roads (`kind` ROAD, classes by `road_classes`) or rivers (RIVER, `river_classes`) for drawing: way id ->
    (tags, projected points, end node ids), clipped, chained and simplified per class like the borders
    (`border_polylines`). Returns the lines in world units and their classes, ordered by class, then like
    `border_polylines`."""
    cls_of = road_classes(ways) if kind == ROAD else river_classes(ways)
    by_class: Dict[int, Dict[int, list]] = {}
    for way_id, (_, line, _) in ways.items():
        by_class.setdefault(cls_of[way_id], {})[way_id] = line
    lines: List[list] = []
    classes: List[int] = []
    for cls in sorted(by_class):
        for line in border_polylines(layout, by_class[cls], LINE_TOLERANCE):
            lines.append(line)
            classes.append(cls)
    return lines, classes


# ---------------------------------------------------------------------------------------------------------------
# Hex grid in projected metres.


class HexLayout:
    """Pointy-top hexes, offset layout (odd rows shifted east), `spacing` metres between neighbouring centres.
    Game world units (Hex.SIZE = 1, centre to corner) are `metres_per_unit` = spacing / sqrt(3);
    world x grows east, world z grows south: E = origin_e + x * m, N = origin_n - z * m."""

    def __init__(self, width: int, height: int, spacing: float, origin_e: float, origin_n: float) -> None:
        self.width = width
        self.height = height
        self.spacing = spacing
        self.metres_per_unit = spacing / SQRT3
        self.origin_e = origin_e
        self.origin_n = origin_n

    @staticmethod
    def centred(width: int, height: int, spacing: float, centre_e: float, centre_n: float) -> "HexLayout":
        m = spacing / SQRT3
        cx = SQRT3 * (width - 1) / 2.0 + (SQRT3 / 4.0 if height > 1 else 0.0)
        cz = 1.5 * (height - 1) / 2.0
        return HexLayout(width, height, spacing, round(centre_e - cx * m), round(centre_n + cz * m))

    @staticmethod
    def axial(col: int, row: int) -> Tuple[int, int]:
        return col - (row // 2), row

    def centre(self, col: int, row: int) -> Tuple[float, float]:
        q, r = self.axial(col, row)
        x = SQRT3 * (q + r / 2.0)
        z = 1.5 * r
        return self.origin_e + x * self.metres_per_unit, self.origin_n - z * self.metres_per_unit

    @staticmethod
    def offset(q: int, r: int) -> Tuple[int, int]:
        return q + (r // 2), r

    def axial_at(self, e: float, n: float) -> Tuple[int, int]:
        """Axial (q, r) of the hex containing the point, also off the map (Hex.from_world rounding)."""
        x = (e - self.origin_e) / self.metres_per_unit
        z = (self.origin_n - n) / self.metres_per_unit
        qf = SQRT3 / 3.0 * x - z / 3.0
        rf = 2.0 / 3.0 * z
        sf = -qf - rf
        q, r, s = round(qf), round(rf), round(sf)
        dq, dr, ds = abs(q - qf), abs(r - rf), abs(s - sf)
        if dq > dr and dq > ds:
            q = -r - s
        elif dr > ds:
            r = -q - s
        return int(q), int(r)

    def on_map(self, col: int, row: int) -> bool:
        return 0 <= col < self.width and 0 <= row < self.height

    def tile_at(self, e: float, n: float) -> Optional[Tuple[int, int]]:
        """(col, row) of the hex containing the point, None off the map."""
        col, row = self.offset(*self.axial_at(e, n))
        return (col, row) if self.on_map(col, row) else None

    def bounds(self, margin: float = 0.0) -> Tuple[float, float, float, float]:
        """(min_e, min_n, max_e, max_n) of the map's hexes plus `margin` metres."""
        m = self.metres_per_unit
        half_w = SQRT3 / 2.0 * m
        xs = [self.centre(c, r)[0] for r in range(min(2, self.height)) for c in (0, self.width - 1)]
        return (min(xs) - half_w - margin, self.origin_n - 1.5 * (self.height - 1) * m - m - margin,
                max(xs) + half_w + margin, self.origin_n + m + margin)  # fmt: skip


def _scanline_fill(grid: List[bytearray], value: int, rings: List[List[Tuple[float, float]]],
                   min_e: float, min_n: float, step: float) -> None:  # fmt: skip
    """Raises lattice points (row j at N = min_n + j*step, column i at E = min_e + i*step) inside the rings
    (even-odd) to `value` (a LAND_COVER code): a point keeps the class of all areas covering it that comes last in
    LAND_COVER_PRIORITY, whatever the order the areas
    come in (idempotent, so areas that appear in several OSM tiles may be filled again)."""
    rows = len(grid)
    cols = len(grid[0]) if rows else 0
    edges = []
    lo, hi = float("inf"), float("-inf")
    for ring in rings:
        for k in range(len(ring) - 1):
            (e1, n1), (e2, n2) = ring[k], ring[k + 1]
            if n1 != n2:
                edges.append((e1, n1, e2, n2))
                lo, hi = min(lo, n1, n2), max(hi, n1, n2)
    if not edges:
        return
    j0 = max(0, int(math.ceil((lo - min_n) / step)))
    j1 = min(rows - 1, int(math.floor((hi - min_n) / step)))
    for j in range(j0, j1 + 1):
        n = min_n + j * step
        xs = []
        for e1, n1, e2, n2 in edges:
            if (n1 <= n < n2) or (n2 <= n < n1):
                xs.append(e1 + (n - n1) * (e2 - e1) / (n2 - n1))
        xs.sort()
        row = grid[j]
        for k in range(0, len(xs) - 1, 2):
            i0 = max(0, int(math.ceil((xs[k] - min_e) / step)))
            i1 = min(cols - 1, int(math.floor((xs[k + 1] - min_e) / step)))
            for i in range(i0, i1 + 1):
                if COVER_PRIORITY[row[i]] < COVER_PRIORITY[value]:
                    row[i] = value


def _percentile(sorted_values: List[float], p: float) -> float:
    k = (len(sorted_values) - 1) * p
    f = int(math.floor(k))
    c = min(f + 1, len(sorted_values) - 1)
    return sorted_values[f] + (sorted_values[c] - sorted_values[f]) * (k - f)


def classify(counts: Sequence[int], relief: float, hills_relief: float = 15.0, urban_share: float = URBAN_SHARE,
             marsh_share: float = MARSH_SHARE) -> str:  # fmt: skip
    """Terrain of a hex from its points per COVER_CLASSES index and its relief in metres (first match
    wins): water / forest by dominance, then urban share, marsh share, hills by relief, fields when farmland is
    the largest open class, else plains."""
    total = sum(counts)
    group = dominant_group(counts)
    if group == WATER:
        return "water"
    if group == FOREST:
        return "forest"
    if counts[COVER_CLASSES.index("U")] >= urban_share * total - 1e-9:
        return "urban"
    if counts[COVER_CLASSES.index("M")] >= marsh_share * total - 1e-9:
        return "marsh"
    if relief >= hills_relief:
        return "hills"
    if dominant_open_class(counts) == "A":
        return "fields"
    return "plains"


def classify_operational(counts: Sequence[int], relief: float, water_share: float = OP_WATER_SHARE,
                         urban_share: float = OP_URBAN_SHARE, forest_share: float = OP_FOREST_SHARE,
                         marsh_share: float = OP_MARSH_SHARE, hills_relief: float = OP_HILLS_RELIEF) -> str:  # fmt: skip
    """Terrain of a 5 km hex (GDD "Operational map", first match wins): water share -> water, urban share ->
    urban, forest share -> forest, marsh share -> marsh, relief -> hills, else plains (never fields)."""
    total = sum(counts)

    def reaches(cls: str, share: float) -> bool:
        return counts[COVER_CLASSES.index(cls)] >= share * total - 1e-9

    if reaches("W", water_share):
        return "water"
    if reaches("U", urban_share):
        return "urban"
    if reaches("F", forest_share):
        return "forest"
    if reaches("M", marsh_share):
        return "marsh"
    if relief >= hills_relief:
        return "hills"
    return "plains"


def fold_counts(counts: Sequence[int]) -> List[int]:
    """Counts per LAND_COVER code -> counts per COVER_CLASSES index (each sub-class added to its parent)."""
    folded = [0] * len(COVER_CLASSES)
    for code, count in enumerate(counts):
        folded[PARENT_CODES[code]] += count
    return folded


def cell_counts(cover: List[bytearray], e: float, n: float, spacing: float, min_e: float, min_n: float,
                step: float) -> List[int]:  # fmt: skip
    """Counts per LAND_COVER code of the raster cells (lattice points of `cover`, `step` apart, row j at N = min_n +
    j * step) whose centre lies inside the pointy-top hex of `spacing` centred at (e, n): the hex's share of every
    class, read as whole row runs."""
    counts = [0] * len(LAND_COVER)
    radius = spacing / SQRT3
    half_w = spacing / 2.0
    rows = len(cover)
    cols = len(cover[0]) if rows else 0
    j0 = max(0, int(math.floor((n - radius - min_n) / step)) + 1)
    j1 = min(rows - 1, int(math.ceil((n + radius - min_n) / step)) - 1)
    for j in range(j0, j1 + 1):
        dn = abs(min_n + j * step - n)
        hw = half_w if dn <= radius / 2.0 else SQRT3 * (radius - dn)
        if hw <= 0.0:
            continue
        i0 = max(0, int(math.floor((e - hw - min_e) / step)) + 1)
        i1 = min(cols - 1, int(math.ceil((e + hw - min_e) / step)) - 1)
        if i0 > i1:
            continue
        run = cover[j][i0 : i1 + 1]
        first = run[0]
        if run.count(first) == len(run):
            counts[first] += len(run)
        else:
            for code in set(run):
                counts[code] += run.count(code)
    return counts


def raster_rows(cover: List[bytearray], i0: int, i1: int, j0: int, j1: int) -> bytes:
    """Cells of columns i0 .. i1 - 1 and north rows j0 .. j1 - 1 of the lattice `cover` (south row first), row-major,
    row 0 north: one window of the stored land-cover raster."""
    rows = len(cover)
    return b"".join(bytes(cover[rows - 1 - j][i0:i1]) for j in range(j0, j1))


def dominant_group(counts: Sequence[int]) -> str:
    """WATER, FOREST or OPEN: the group with the most points; ties prefer open, then forest."""
    forest_i, water_i = COVER_CLASSES.index("F"), COVER_CLASSES.index("W")
    groups = {WATER: counts[water_i], FOREST: counts[forest_i]}
    groups[OPEN] = sum(counts) - groups[WATER] - groups[FOREST]
    return max((OPEN, FOREST, WATER), key=lambda g: groups[g])  # max keeps the first on ties


def dominant_open_class(counts: Sequence[int]) -> str:
    """The open cover class (not forest or water) with the most points; ties prefer the later class."""
    forest_i, water_i = COVER_CLASSES.index("F"), COVER_CLASSES.index("W")
    open_classes = [k for k in range(len(COVER_CLASSES)) if k not in (forest_i, water_i)]
    return COVER_CLASSES[max(reversed(open_classes), key=lambda k: counts[k])]


def _densify(points: Sequence[Tuple[float, float]], step: float) -> List[Tuple[float, float, float]]:
    """(e, n, distance along the line) every `step` metres or less, the vertices included."""
    out = [(points[0][0], points[0][1], 0.0)]
    along = 0.0
    for (e1, n1), (e2, n2) in zip(points, points[1:]):
        length = math.hypot(e2 - e1, n2 - n1)
        if length == 0.0:
            continue
        parts = max(1, int(math.ceil(length / step - 1e-9)))
        for k in range(1, parts + 1):
            t = k / parts
            out.append((e1 + (e2 - e1) * t, n1 + (n2 - n1) * t, along + length * t))
        along += length
    return out


def _hex_distance(a: Tuple[int, int], b: Tuple[int, int]) -> int:
    dq, dr = a[0] - b[0], a[1] - b[1]
    return (abs(dq) + abs(dr) + abs(dq + dr)) // 2


def clip_length(layout: HexLayout) -> float:
    """Corner-clip length of the layout: CLIP_M at the 250 m tactical hex, scaled with the hex (800 m at 5 km)."""
    return CLIP_M * layout.spacing / 250.0


def line_links(layout: HexLayout, points: Sequence[Tuple[float, float]],
               step: float = LINE_STEP_M) -> List[Tuple[Tuple[int, int], Tuple[int, int]]]:  # fmt: skip
    """Links (axial a, axial b) between consecutive hexes along a projected polyline (also off the map), after
    dropping stretches shorter than `clip_length` that clip a hex corner between two neighbouring hexes (or leave
    and re-enter the same hex). The line is densified every `step` metres."""
    clip = clip_length(layout)
    samples = _densify(points, step)
    runs: List[list] = []  # [axial, distance where the line enters, distance where it leaves]
    for e, n, along in samples:
        tile = layout.axial_at(e, n)
        if runs and runs[-1][0] == tile:
            runs[-1][2] = along
        else:
            if runs:
                runs[-1][2] = along
            runs.append([tile, along, along])
    changed = True
    while changed:
        changed = False
        for i in range(1, len(runs) - 1):
            prev, run, nxt = runs[i - 1], runs[i], runs[i + 1]
            if run[2] - run[1] < clip and _hex_distance(prev[0], nxt[0]) <= 1:
                del runs[i]
                if prev[0] == nxt[0]:
                    prev[2] = nxt[2]
                    del runs[i]
                changed = True
                break
    links = []
    for a, b in zip(runs, runs[1:]):
        if _hex_distance(a[0], b[0]) == 1:
            links.append((a[0], b[0]))
    return links


def store_links(layout: HexLayout, links: Sequence[Tuple[Tuple[int, int], Tuple[int, int]]],
                water: Sequence[Tuple[int, int]]) -> Dict[Tuple[int, int], int]:  # fmt: skip
    """(col, row) -> link mask of the map's land hexes: each link (axial a, b) sets the bit towards the other
    hex on both ends; water hexes and hexes off the map keep none (so land -> water / off-map links stay on the
    land side only)."""
    water_set = set(water)
    masks: Dict[Tuple[int, int], int] = {}
    for a, b in links:
        for src, dst in ((a, b), (b, a)):
            tile = layout.offset(*src)
            if not layout.on_map(*tile) or tile in water_set:
                continue
            bit = HEX_DIRECTIONS.index((dst[0] - src[0], dst[1] - src[1]))
            masks[tile] = masks.get(tile, 0) | (1 << bit)
    return masks


def _coast_barrier(rows: int, cols: int, coastlines: Sequence[Sequence[Tuple[float, float]]],
                   min_e: float, min_n: float, step: float) -> bytearray:  # fmt: skip
    """Lattice points (row-major, 1 = barrier) on the projected coastlines: each segment is walked every quarter
    step and the nearest lattice point marked, so the marks form an 8-connected chain no 4-connected fill crosses."""
    barrier = bytearray(rows * cols)
    for line in coastlines:
        for (e1, n1), (e2, n2) in zip(line, line[1:]):
            parts = max(1, int(math.ceil(math.hypot(e2 - e1, n2 - n1) / (step / 4.0))))
            for k in range(parts + 1):
                t = k / parts
                i = int(round((e1 + (e2 - e1) * t - min_e) / step))
                j = int(round((n1 + (n2 - n1) * t - min_n) / step))
                if 0 <= i < cols and 0 <= j < rows:
                    barrier[j * cols + i] = 1
    return barrier


def sea_side(coastlines: Sequence[Sequence[Tuple[float, float]]], e: float, n: float) -> bool:
    """True when the projected point lies on the sea side (right, OSM: land is on the left) of the nearest
    coastline segment."""
    best = None
    for line in coastlines:
        for (e1, n1), (e2, n2) in zip(line, line[1:]):
            de, dn = e2 - e1, n2 - n1
            length2 = de * de + dn * dn
            t = 0.0 if length2 == 0.0 else min(1.0, max(0.0, ((e - e1) * de + (n - n1) * dn) / length2))
            dist = math.hypot(e - (e1 + de * t), n - (n1 + dn * t))
            if best is None or dist < best[0]:
                best = (dist, de * (n - n1) - dn * (e - e1))
    return best is not None and best[1] < 0.0  # cross product < 0: the point is right of the segment


def fill_sea(cover: List[bytearray], coastlines: Sequence[Sequence[Tuple[float, float]]],
             seeds: Sequence[Tuple[float, float]], min_e: float, min_n: float, step: float) -> int:  # fmt: skip
    """Marks as water every lattice point 4-connected to a projected seed point without crossing a coastline
    (OSM has no sea polygons). A seed off the lattice, on land or on the coastline is an error. Returns the number
    of points reached."""
    rows = len(cover)
    cols = len(cover[0]) if rows else 0
    barrier = _coast_barrier(rows, cols, coastlines, min_e, min_n, step)
    water = COVER_CLASSES.index("W")
    seen = bytearray(rows * cols)
    reached = 0
    for e, n in seeds:
        i = int(round((e - min_e) / step))
        j = int(round((n - min_n) / step))
        if not (0 <= i < cols and 0 <= j < rows):
            raise ValueError("sea seed E %.0f N %.0f is off the map" % (e, n))
        if not coastlines or barrier[j * cols + i] or not sea_side(coastlines, e, n):
            raise ValueError("sea seed E %.0f N %.0f is not on the sea side of a coastline" % (e, n))
        queue = deque([j * cols + i])
        seen[j * cols + i] = 1
        while queue:
            k = queue.popleft()
            cover[k // cols][k % cols] = water
            reached += 1
            ki, kj = k % cols, k // cols
            for nk, ok in ((k - 1, ki > 0), (k + 1, ki < cols - 1), (k - cols, kj > 0), (k + cols, kj < rows - 1)):
                if ok and not seen[nk] and not barrier[nk]:
                    seen[nk] = 1
                    queue.append(nk)
    return reached


def border_barrier(rows: int, cols: int, lines: Sequence[Sequence[Tuple[float, float]]],
                   min_e: float, min_n: float, step: float) -> bytearray:  # fmt: skip
    """Lattice points (row-major, 1 = barrier) that projected border lines pass through. Supercover: every lattice
    cell (the `step` square around a point) a segment crosses is marked, so the barrier is a 4-connected chain and
    neither a 4- nor an 8-connected fill leaks through a diagonal border; a segment through exactly a cell corner
    marks both cells that touch it."""
    barrier = bytearray(rows * cols)

    def mark(i: int, j: int) -> None:
        if 0 <= i < cols and 0 <= j < rows:
            barrier[j * cols + i] = 1

    for line in lines:
        for (e1, n1), (e2, n2) in zip(line, line[1:]):
            x1, y1 = (e1 - min_e) / step + 0.5, (n1 - min_n) / step + 0.5  # cell (i, j) is [i, i+1) x [j, j+1)
            x2, y2 = (e2 - min_e) / step + 0.5, (n2 - min_n) / step + 0.5
            if (max(x1, x2) < 0 or min(x1, x2) > cols or max(y1, y2) < 0 or min(y1, y2) > rows):
                continue
            i, j = int(math.floor(x1)), int(math.floor(y1))
            end_i, end_j = int(math.floor(x2)), int(math.floor(y2))
            dx, dy = x2 - x1, y2 - y1
            sx = 1 if dx > 0 else -1
            sy = 1 if dy > 0 else -1
            inf = float("inf")
            t_x = ((i + (1 if dx > 0 else 0)) - x1) / dx if dx != 0 else inf
            t_y = ((j + (1 if dy > 0 else 0)) - y1) / dy if dy != 0 else inf
            d_x = abs(1.0 / dx) if dx != 0 else inf
            d_y = abs(1.0 / dy) if dy != 0 else inf
            mark(i, j)
            for _ in range(abs(end_i - i) + abs(end_j - j) + 2):
                if (i, j) == (end_i, end_j):
                    break
                if abs(t_x - t_y) < 1e-12:  # through a cell corner: both cells beside it are touched
                    mark(i + sx, j)
                    mark(i, j + sy)
                    i += sx
                    j += sy
                    t_x += d_x
                    t_y += d_y
                elif t_x < t_y:
                    i += sx
                    t_x += d_x
                else:
                    j += sy
                    t_y += d_y
                mark(i, j)
    return barrier


BORDER_TOLERANCE = 0.1  # Douglas-Peucker tolerance of the drawn border lines, in hex units (world units)


def _clip_runs(line: Sequence[Tuple[float, float]], rect: Tuple[float, float, float, float]) -> List[list]:
    """The parts of a polyline inside the rectangle (min_x, min_y, max_x, max_y), Liang-Barsky per segment; a run
    continues across segments that stay inside and ends where the line leaves."""
    runs: List[list] = []
    run: list = []
    for (x1, y1), (x2, y2) in zip(line, line[1:]):
        t0, t1 = 0.0, 1.0
        dx, dy = x2 - x1, y2 - y1
        inside = True
        for p, q in ((-dx, x1 - rect[0]), (dx, rect[2] - x1), (-dy, y1 - rect[1]), (dy, rect[3] - y1)):
            if p == 0:
                if q < 0:
                    inside = False
                    break
            elif p < 0:
                t0 = max(t0, q / p)
            else:
                t1 = min(t1, q / p)
        if not inside or t0 >= t1:
            if len(run) >= 2:
                runs.append(run)
            run = []
            continue
        a = (x1, y1) if t0 == 0.0 else (x1 + t0 * dx, y1 + t0 * dy)
        b = (x2, y2) if t1 == 1.0 else (x1 + t1 * dx, y1 + t1 * dy)
        if t0 > 0.0 and len(run) >= 2:
            runs.append(run)
            run = []
        if not run:
            run = [a]
        run.append(b)
        if t1 < 1.0:
            runs.append(run)
            run = []
    if len(run) >= 2:
        runs.append(run)
    return runs


def simplify_line(points: Sequence[Tuple[float, float]], tolerance: float) -> List[Tuple[float, float]]:
    """Douglas-Peucker; the end points stay (a closed ring keeps its first point as the last)."""
    if len(points) < 3:
        return list(points)
    keep = [False] * len(points)
    keep[0] = keep[-1] = True
    stack = [(0, len(points) - 1)]
    while stack:
        lo, hi = stack.pop()
        (ax, ay), (bx, by) = points[lo], points[hi]
        length = math.hypot(bx - ax, by - ay)
        best, at = -1.0, lo
        for i in range(lo + 1, hi):
            px, py = points[i]
            if length == 0.0:
                d = math.hypot(px - ax, py - ay)
            else:
                d = abs((bx - ax) * (ay - py) - (ax - px) * (by - ay)) / length
            if d > best:
                best, at = d, i
        if best > tolerance:
            keep[at] = True
            stack += [(lo, at), (at, hi)]
    return [p for p, k in zip(points, keep) if k]


def border_polylines(layout: "HexLayout", lines: Dict[int, List[Tuple[float, float]]],
                     tolerance: float = BORDER_TOLERANCE) -> List[List[Tuple[float, float]]]:  # fmt: skip
    """The real country borders for drawing (TASK-113): projected border ways (way id -> [(E, N), ...]) clipped to the
    map's rectangle, chained end to end where exactly two ways meet, converted to world units (x east, z south, hex
    size 1, world (0, 0) = the centre of tile (0, 0)) and simplified (`tolerance` in hex units). Deterministic: ways
    in id order, each line starts at its smaller end point (x, then z), lines sorted by their first point."""
    m = layout.metres_per_unit
    min_e, min_n, max_e, max_n = layout.bounds()
    rect = ((min_e - layout.origin_e) / m, (layout.origin_n - max_n) / m,
            (max_e - layout.origin_e) / m, (layout.origin_n - min_n) / m)  # fmt: skip
    pieces: List[list] = []
    for way_id in sorted(lines):
        world = [((e - layout.origin_e) / m, (layout.origin_n - n) / m) for e, n in lines[way_id]]
        pieces += _clip_runs(world, rect)
    ends: Dict[Tuple[float, float], list] = {}
    for index, piece in enumerate(pieces):
        ends.setdefault(piece[0], []).append(index)
        ends.setdefault(piece[-1], []).append(index)
    used = [False] * len(pieces)

    def extend(chain: list) -> None:
        while chain[0] != chain[-1] or len(chain) < 3:
            owners = ends.get(chain[-1], [])
            if len(owners) != 2:
                return
            nxt = [i for i in owners if not used[i]]
            if not nxt:
                return
            used[nxt[0]] = True
            piece = pieces[nxt[0]]
            chain.extend((piece if piece[0] == chain[-1] else piece[::-1])[1:])

    result = []
    for index, piece in enumerate(pieces):
        if used[index]:
            continue
        used[index] = True
        chain = list(piece)
        extend(chain)
        if chain[0] != chain[-1]:
            chain.reverse()
            extend(chain)
        if chain[-1] < chain[0] and chain[0] != chain[-1]:
            chain.reverse()
        simple = simplify_line(chain, tolerance)
        if len(simple) >= 2:
            result.append(simple)
    result.sort(key=lambda line: (line[0], len(line)))
    return result


def fill_countries(rows: int, cols: int, barrier: bytearray, seeds: Sequence[Tuple[str, float, float]],
                   min_e: float, min_n: float, step: float) -> bytearray:  # fmt: skip
    """Country index (position in `seeds`, NO_COUNTRY = none) of every lattice point. `seeds` are (ISO code, easting,
    northing). A 4-connected flood fill from each seed over the non-barrier points owns its region; a barrier point
    then takes the country of the majority of its 4 neighbours (ties: the first country; none when no neighbour has
    one). A seed off the map or on a barrier point is an error, and so are two seeds in one region (a gap in the
    border line)."""
    owner = bytearray([NO_COUNTRY]) * (rows * cols)
    for index, (iso, e, n) in enumerate(seeds):
        i = int(round((e - min_e) / step))
        j = int(round((n - min_n) / step))
        if not (0 <= i < cols and 0 <= j < rows):
            raise ValueError("country %s: the seed point is off the map" % iso)
        start = j * cols + i
        if barrier[start]:
            raise ValueError("country %s: the seed point lies on the border line" % iso)
        if owner[start] != NO_COUNTRY:
            raise ValueError("countries %s and %s: two seeds in one region (a gap in the border line?)"
                             % (seeds[owner[start]][0], iso))  # fmt: skip
        owner[start] = index
        queue = deque([start])
        while queue:
            k = queue.popleft()
            ki, kj = k % cols, k // cols
            for nk, ok in ((k - 1, ki > 0), (k + 1, ki < cols - 1), (k - cols, kj > 0), (k + cols, kj < rows - 1)):
                if ok and not barrier[nk] and owner[nk] == NO_COUNTRY:
                    owner[nk] = index
                    queue.append(nk)
    settled = bytes(owner)  # barrier points read the fill, not each other
    for k in range(rows * cols):
        if not barrier[k]:
            continue
        ki, kj = k % cols, k // cols
        votes: Dict[int, int] = {}
        for nk, ok in ((k - 1, ki > 0), (k + 1, ki < cols - 1), (k - cols, kj > 0), (k + cols, kj < rows - 1)):
            if ok and settled[nk] != NO_COUNTRY:
                votes[settled[nk]] = votes.get(settled[nk], 0) + 1
        if votes:
            owner[k] = max(sorted(votes), key=lambda c: votes[c])  # first of the best: sorted, max keeps the first
    return owner


def hex_country(land_by_country: Sequence[int]) -> int:
    """Country index with the most land sample points of a hex (ties: the first), NO_COUNTRY without any."""
    best = NO_COUNTRY
    for index, count in enumerate(land_by_country):
        if count > 0 and (best == NO_COUNTRY or count > land_by_country[best]):
            best = index
    return best


# ---------------------------------------------------------------------------------------------------------------
# Graphic layers (TASK-126).

LAYER_WATER, LAYER_COVER, LAYER_RELIEF = "water", "cover", "relief"


def hillshade(heights: Sequence[float], cols: int, rows: int, cell_m: float, z: float = RELIEF_Z,
              azimuth: float = RELIEF_AZIMUTH, altitude: float = RELIEF_ALTITUDE) -> bytearray:  # fmt: skip
    """8-bit hillshade of a height grid (row-major, row 0 north, `cell_m` apart): Horn's 3 x 3 gradient (edge
    cells repeat the border), heights times `z`, Lambert shading towards the sun at `azimuth` (clockwise from
    north) and `altitude` degrees; flat ground is 255 * sin(altitude), facing away from the sun steeply is 0."""
    az, alt = math.radians(azimuth), math.radians(altitude)
    lx, ly, lz = math.cos(alt) * math.sin(az), math.cos(alt) * math.cos(az), math.sin(alt)  # x east, y north
    scale = z / (8.0 * cell_m)
    out = bytearray(cols * rows)
    for r in range(rows):
        north = heights[max(r - 1, 0) * cols : max(r - 1, 0) * cols + cols]
        mid = heights[r * cols : r * cols + cols]
        south = heights[min(r + 1, rows - 1) * cols : min(r + 1, rows - 1) * cols + cols]
        base = r * cols
        for c in range(cols):
            w, e = max(c - 1, 0), min(c + 1, cols - 1)
            a, b, cc = north[w], north[c], north[e]
            d, f = mid[w], mid[e]
            g, h, i = south[w], south[c], south[e]
            dx = ((cc + 2.0 * f + i) - (a + 2.0 * d + g)) * scale  # rise per metre towards the east
            dy = ((a + 2.0 * b + cc) - (g + 2.0 * h + i)) * scale  # rise per metre towards the north
            shade = (lz - dx * lx - dy * ly) / math.sqrt(dx * dx + dy * dy + 1.0)
            out[base + c] = 0 if shade <= 0.0 else min(255, int(255.0 * shade + 0.5))
    return out


def _png_filter_rows(width_bytes: int, height: int, data: bytes, adaptive: bool) -> bytes:
    """PNG scanlines (bpp 1): unfiltered, or (`adaptive`) each with the filter of the smallest sum of |signed
    bytes| (the usual heuristic; ties take the lower filter type), so the bytes depend only on the image."""
    out = bytearray()
    prior = bytes(width_bytes)
    for r in range(height):
        row = data[r * width_bytes : (r + 1) * width_bytes]
        if not adaptive:
            out.append(0)
            out.extend(row)
            continue
        left = b"\0" + row[:-1]
        up_left = b"\0" + prior[:-1]
        candidates = [
            bytes(row),
            bytes((x - a) & 0xFF for x, a in zip(row, left)),
            bytes((x - b) & 0xFF for x, b in zip(row, prior)),
            bytes((x - ((a + b) >> 1)) & 0xFF for x, a, b in zip(row, left, prior)),
            bytes((x - _paeth(a, b, c)) & 0xFF for x, a, b, c in zip(row, left, prior, up_left)),
        ]
        costs = [sum(v if v < 128 else 256 - v for v in cand) for cand in candidates]
        best = costs.index(min(costs))
        out.append(best)
        out.extend(candidates[best])
        prior = row
    return bytes(out)


def _paeth(a: int, b: int, c: int) -> int:
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    return b if pb <= pc else c


def png_gray(width: int, height: int, pixels: bytes, bit_depth: int = 8, filtered: bool = True) -> bytes:
    """Grayscale PNG of `pixels` (row-major, one byte per pixel). `bit_depth` 1 stores nonzero as white (decoders
    expand it to 0 / 255), 8 stores the bytes. `filtered` = adaptive PNG filters (smooth images such as the
    relief); class images (water, cover) compress better unfiltered (theatre cover: 219 KB instead of 341 KB)."""
    if bit_depth == 1:
        width_bytes = (width + 7) // 8
        packed = bytearray(width_bytes * height)
        for r in range(height):
            row = pixels[r * width : (r + 1) * width]
            for c in range(width):
                if row[c]:
                    packed[r * width_bytes + (c >> 3)] |= 0x80 >> (c & 7)
        data, row_bytes = bytes(packed), width_bytes
    elif bit_depth == 8:
        data, row_bytes = bytes(pixels), width
    else:
        raise ValueError("bit depth %d" % bit_depth)

    def chunk(kind: bytes, body: bytes) -> bytes:
        return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", width, height, bit_depth, 0, 0, 0, 0)
    idat = zlib.compress(_png_filter_rows(row_bytes, height, data, filtered), 9)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", idat) + chunk(b"IEND", b"")


def downsample(values: Sequence[float], cols: int, rows: int, step: int) -> Tuple[List[float], int, int]:
    """Every `step`-th point of a row-major grid in both directions (from point 0), each the tent-weighted mean
    (weight step - |offset| per axis, edges clamped) of the points around it, so a coarser grid keeps its pixel
    centres on grid points without aliasing. Returns (values, cols, rows) of the coarse grid."""
    if step <= 1:
        return list(values), cols, rows
    out_cols, out_rows = (cols - 1) // step + 1, (rows - 1) // step + 1
    offsets = [(d, step - abs(d)) for d in range(1 - step, step)]
    across: List[float] = []  # pass 1: along the rows, at every row
    for r in range(rows):
        row = values[r * cols : (r + 1) * cols]
        for i in range(out_cols):
            c = i * step
            total = weight = 0.0
            for d, w in offsets:
                total += row[min(max(c + d, 0), cols - 1)] * w
                weight += w
            across.append(total / weight)
    out: List[float] = []
    for j in range(out_rows):
        r = j * step
        for i in range(out_cols):
            total = weight = 0.0
            for d, w in offsets:
                total += across[min(max(r + d, 0), rows - 1) * out_cols + i] * w
                weight += w
            out.append(total / weight)
    return out, out_cols, out_rows


def graphic_layers(cover: List[bytearray], heights: Sequence[float], min_e: float, min_n: float, step: float,
                   canopy: float = 0.0, relief_z: float = RELIEF_Z, relief_step: int = RELIEF_STEP) -> dict:  # fmt: skip
    """The three layers of the lattice as raw bytes (row-major, row 0 = the northernmost lattice row): `water`
    (1 / 0) and `cover` (COVER_CLASSES index) one pixel per lattice point, `relief` the hillshade of `heights` (the
    row-major lattice heights, south row first like `cover`, minus `canopy` on forest points - the DEM is a surface
    model) on every `relief_step`-th lattice point (`downsample`; relief pixel (i, j) lies on lattice pixel
    (i * relief_step, j * relief_step)). `origin_e` / `origin_n` are the projected metres of the centre of pixel
    (0, 0), the north-west one, of all three."""
    rows = len(cover)
    cols = len(cover[0]) if rows else 0
    water_class, forest_class = COVER_CLASSES.index("W"), COVER_CLASSES.index("F")
    cover_px = bytearray()
    ground: List[float] = []
    for r in range(rows):
        j = rows - 1 - r
        line = cover[j]
        cover_px.extend(line)
        base = j * cols
        ground.extend(heights[base + i] - (canopy if line[i] == forest_class else 0.0) for i in range(cols))
    water_px = bytearray(1 if v == water_class else 0 for v in cover_px)
    coarse, relief_cols, relief_rows = downsample(ground, cols, rows, relief_step)
    return {"width": cols, "height": rows, "pixel_m": step, "origin_e": min_e, "origin_n": min_n + (rows - 1) * step,
            "relief_step": relief_step, "relief_width": relief_cols, "relief_height": relief_rows,
            LAYER_WATER: water_px, LAYER_COVER: cover_px,
            LAYER_RELIEF: hillshade(coarse, relief_cols, relief_rows, step * relief_step, relief_z)}  # fmt: skip


def _load_osm(source: object) -> dict:
    if isinstance(source, dict):
        return source
    with open(str(source), encoding="utf-8") as f:
        return json.load(f)


def build_map(layout: HexLayout, zone: int, dem: Dem, osm: object, settings: Optional[Settings] = None,
              borders: object = None, places: object = None, rail_sources: Sequence[object] = ()) -> dict:  # fmt: skip
    """Per-hex terrain, cover and elevation of the layout (see the module docstring). `osm` is one Overpass
    answer (dict or path) or a list of them (OSM tiles, loaded one at a time; areas and lines that appear in several
    tiles give the same result again, `_scanline_fill` and link masks are idempotent). `borders` is a list of
    borders-only answers (TASK-113) whose ways all count as country borders, added to the tagged border ways of `osm`.
    `places` is a list of place-node answers (TASK-112, `places_query`), written as `result["places"]`."""
    settings = settings or Settings()
    profile = settings.profile
    step = settings.sample_m
    operational = profile is OPERATIONAL
    min_e, min_n, max_e, max_n = layout.bounds()
    cols = int(math.floor((max_e - min_e) / step)) + 1
    rows = int(math.floor((max_n - min_n) / step)) + 1
    cover = [bytearray(cols) for _ in range(rows)]
    fine_step = settings.cover_m
    fine: List[bytearray] = []
    if fine_step > 0.0:  # the land-cover raster (TASK-108g): the hex classes are counted on it
        fine = [bytearray(int(math.floor((max_e - min_e) / fine_step)) + 1)
                for _ in range(int(math.floor((max_n - min_n) / fine_step)) + 1)]  # fmt: skip
    links: Dict[str, set] = {ROAD: set(), RIVER: set()}
    link_widths: Dict[tuple, int] = {}  # river link -> water width in metres (TASK-216)
    coastlines: Dict[int, List[Tuple[float, float]]] = {}
    sources = osm if isinstance(osm, list) else [osm]
    country_seeds = [(iso, *to_utm(lat, lon, zone)) for iso, lat, lon in settings.countries]
    for iso, lat, lon in settings.default_countries:
        e, n = to_utm(lat, lon, zone)
        if min_e <= e <= max_e and min_n <= n <= max_n:
            country_seeds.append((iso, e, n))
    if len(country_seeds) > 10:
        raise ValueError("at most 10 countries (one digit each in country_rows)")
    border_lines: Dict[int, List[Tuple[float, float]]] = {}
    line_ways: Dict[str, Dict[int, tuple]] = {ROAD: {}, RIVER: {}}  # operational: the ways drawn as real lines
    for index, source in enumerate(sources):
        if len(sources) > 1:
            print("OSM tile %d/%d %s" % (index + 1, len(sources), getattr(source, "name", "")), file=sys.stderr)
        data = _load_osm(source)
        for cls, rings in osm_areas(data, profile.tag_classes):
            projected = [[to_utm(lat, lon, zone) for lat, lon in ring] for ring in rings]
            _scanline_fill(cover, LAND_COVER.index(cls), projected, min_e, min_n, step)
            if fine:
                _scanline_fill_fast(fine, LAND_COVER.index(cls), projected, min_e, min_n, fine_step)
        for kind, tags, line in osm_tagged_lines(data, profile):
            found = line_links(layout, [to_utm(lat, lon, zone) for lat, lon in line], profile.line_step_m)
            links[kind].update(found)
            if kind == RIVER:
                width = river_width_m(tags)
                for link in found:
                    link_widths[link] = max(link_widths.get(link, 0), width)
        if operational:
            for kind, way_id, tags, line, ends in osm_line_ways(data, profile):
                line_ways[kind][way_id] = (tags, [to_utm(lat, lon, zone) for lat, lon in line], ends)
            for way_id, line in osm_coastlines(data):
                coastlines[way_id] = [to_utm(lat, lon, zone) for lat, lon in line]
        if country_seeds:
            for way_id, line in osm_borders(data).items():
                border_lines[way_id] = [to_utm(lat, lon, zone) for lat, lon in line]
        del data
    for source in (borders if country_seeds and borders else []):
        for way_id, line in osm_borders(_load_osm(source), True).items():
            border_lines[way_id] = [to_utm(lat, lon, zone) for lat, lon in line]
    found_places: List[dict] = []
    for source in (places or []):
        found_places += osm_places(_load_osm(source))
    seeds = [to_utm(lat, lon, zone) for lat, lon in settings.sea_seeds]
    for lat, lon in settings.default_seeds:
        e, n = to_utm(lat, lon, zone)
        if min_e <= e <= max_e and min_n <= n <= max_n:
            seeds.append((e, n))
    sea_points = 0
    if seeds:
        sea_points = fill_sea(cover, [coastlines[k] for k in sorted(coastlines)], seeds, min_e, min_n, step)
        if fine:
            fill_sea(fine, [coastlines[k] for k in sorted(coastlines)], seeds, min_e, min_n, fine_step)
    owner = bytearray()
    drawn: List[List[Tuple[float, float]]] = []
    if country_seeds:
        if not border_lines:
            raise ValueError("countries given but no border ways found (borders-only tiles missing?)")
        barrier = border_barrier(rows, cols, [border_lines[k] for k in sorted(border_lines)], min_e, min_n, step)
        owner = fill_countries(rows, cols, barrier, country_seeds, min_e, min_n, step)
        del barrier
        drawn = border_polylines(layout, border_lines)
    water_class = COVER_CLASSES.index("W")
    land_by_country: Dict[Tuple[int, int], List[int]] = {}
    samples: Dict[Tuple[int, int], List[Tuple[float, int]]] = {}
    heights = array("d", bytes(8 * rows * cols)) if settings.layers else None  # every lattice point (TASK-126)
    last_height = 0.0
    for j in range(rows):
        n = min_n + j * step
        cover_row = cover[j]
        for i in range(cols):
            e = min_e + i * step
            tile = layout.tile_at(e, n)
            if tile is None:
                if heights is not None:  # off the hexes (the jagged map edge): only drawn
                    lat, lon = from_utm(e, n, zone)
                    try:
                        last_height = dem.sample(lat, lon)
                    except ValueError:
                        pass  # no DEM there: repeat the last height
                    heights[j * cols + i] = last_height
                continue
            lat, lon = from_utm(e, n, zone)
            height = dem.sample(lat, lon)
            samples.setdefault(tile, []).append((height, cover_row[i]))
            if heights is not None:
                heights[j * cols + i] = last_height = height
            if country_seeds and cover_row[i] != water_class:
                index = owner[j * cols + i]
                if index != NO_COUNTRY:
                    land_by_country.setdefault(tile, [0] * len(country_seeds))[index] += 1
    tiles = {}
    for row in range(layout.height):
        for col in range(layout.width):
            points = samples.get((col, row), [])
            if not points:
                raise ValueError("hex %d,%d has no sample points (hex smaller than the lattice step?)" % (col, row))
            if fine:
                counts = fold_counts(cell_counts(fine, *layout.centre(col, row), layout.spacing, min_e, min_n,
                                                 fine_step))  # fmt: skip
            else:
                counts = [0] * len(COVER_CLASSES)
                for _, c in points:
                    counts[PARENT_CODES[c]] += 1
            open_heights = sorted(h for h, c in points if LAND_COVER_PARENT[c] not in "FUW")
            all_heights = sorted(h for h, _ in points)
            group = dominant_group(counts)
            if len(open_heights) >= len(points) / 4.0:
                mean = sum(open_heights) / len(open_heights)
                relief = _percentile(open_heights, 0.9) - _percentile(open_heights, 0.1)
            else:
                mean = sum(all_heights) / len(all_heights) - (settings.canopy if group == FOREST else 0.0)
                relief = _percentile(all_heights, 0.9) - _percentile(all_heights, 0.1)
            if operational:
                terrain = classify_operational(counts, relief, settings.water_share, settings.urban_share,
                                               settings.forest_share, settings.marsh_share, settings.hills_relief)  # fmt: skip
            else:
                terrain = classify(counts, relief, settings.hills_relief, settings.urban_share, settings.marsh_share)
            cover_char = "W" if group == WATER else "F" if group == FOREST else dominant_open_class(counts)
            tiles[(col, row)] = {"terrain": terrain, "cover": cover_char, "metres": round(mean, 1),
                                 "relief": round(relief, 1)}  # fmt: skip
    del samples
    unassigned = []
    for (col, row), t in sorted(tiles.items(), key=lambda item: (item[0][1], item[0][0])):
        t["country"] = hex_country(land_by_country.get((col, row), [])) if t["terrain"] != "water" else NO_COUNTRY
        if country_seeds and t["terrain"] != "water" and t["country"] == NO_COUNTRY:
            unassigned.append("%d,%d" % (col, row))
    if unassigned:
        raise ValueError("%d land hexes have no country (a leak in the border line or a missing seed); first: %s"
                         % (len(unassigned), "; ".join(unassigned[:5])))  # fmt: skip
    water = [tile for tile, t in tiles.items() if t["terrain"] == "water"]
    masks = {kind: store_links(layout, sorted(links[kind]), water) for kind in (ROAD, RIVER)}
    for tile, t in tiles.items():
        t["road"] = masks[ROAD].get(tile, 0)
        t["river"] = masks[RIVER].get(tile, 0)
    for tile, width in tile_river_widths(layout, link_widths, masks[RIVER]).items():
        tiles[tile]["river_width"] = width
    rail_data = map_rail(layout, zone, rail_sources, water) if rail_sources else None
    if rail_data:
        for tile, t in tiles.items():
            t["rail"] = rail_data["links"].get(tile, 0)
            t["rail_style"] = rail_data["style"].get(tile, 0)
    land = [t["metres"] for t in tiles.values() if t["terrain"] != "water"]
    low = min(land) if land else 0.0
    high = max(land) if land else 0.0
    scale = settings.exaggeration / layout.metres_per_unit
    if high > low:
        scale = min(scale, (TOP_ELEVATION - LAND_MIN) / (high - low))
    for t in tiles.values():
        if t["terrain"] == "water":
            t["elevation"] = WATER_ELEVATION
        else:
            t["elevation"] = LAND_MIN + (t["metres"] - low) * scale
    layers = None
    if heights is not None:
        layers = graphic_layers(cover, heights, min_e, min_n, step, settings.canopy, settings.relief_z,
                                settings.relief_step)  # fmt: skip
    lines_out = {}
    if operational:
        for kind, key in ((ROAD, "road"), (RIVER, "river")):
            lines_out[key] = drawn_lines(layout, line_ways[kind], kind)
    land_cover = None
    if fine:
        land_cover = {"width": len(fine[0]), "height": len(fine), "cell_m": fine_step, "origin_e": min_e,
                      "origin_n": min_n + (len(fine) - 1) * fine_step,
                      "cells": raster_rows(fine, 0, len(fine[0]), 0, len(fine))}  # fmt: skip
    return {"tiles": tiles, "reference_m": low, "drawn_lines": lines_out, "vertical_scale": scale, "sea_points": sea_points,
            "land_cover": land_cover,
            "countries": [iso for iso, _, _ in country_seeds], "border_lines": drawn, "layers": layers,
            "places": select_places(found_places, layout, zone), "rail": rail_data}  # fmt: skip


# ---------------------------------------------------------------------------------------------------------------
# Tactical layer of a whole theatre (TASK-094b, ADR 0018 "Tactical layer"): 250 m hexes everywhere, in chunks.


_RAISE_TABLES = [bytes(k if k >= len(LAND_COVER) or v >= len(LAND_COVER) or COVER_PRIORITY[k] >= COVER_PRIORITY[v]
                       else v for k in range(256)) for v in range(256)]  # fmt: skip


def _scanline_fill_fast(grid: List[bytearray], value: int, rings: List[List[Tuple[float, float]]],
                        min_e: float, min_n: float, step: float) -> None:  # fmt: skip
    """`_scanline_fill` with edges bucketed by lattice row and spans raised by slice translation: the same points
    (half-open edge rule, even-odd), fast enough for a theatre-wide 50 m lattice."""
    rows = len(grid)
    cols = len(grid[0]) if rows else 0
    starts: Dict[int, list] = {}
    for ring in rings:
        for k in range(len(ring) - 1):
            (e1, n1), (e2, n2) = ring[k], ring[k + 1]
            if n1 == n2:
                continue
            lo, hi = (n1, n2) if n1 < n2 else (n2, n1)
            j0 = max(0, int(math.ceil((lo - min_n) / step)))
            j1 = min(rows - 1, int(math.ceil((hi - min_n) / step)) - 1)  # n < hi: the half-open rule
            if j0 <= j1:
                starts.setdefault(j0, []).append((j1, e1, n1, (e2 - e1) / (n2 - n1)))
    if not starts:
        return
    table = _RAISE_TABLES[value]
    active: list = []
    for j in range(min(starts), rows):
        if j in starts:
            active.extend(starts.pop(j))
        if not active:
            if not starts:
                break
            continue
        n = min_n + j * step
        xs = []
        keep = []
        for edge in active:
            j1, e1, n1, slope = edge
            xs.append(e1 + (n - n1) * slope)
            if j1 > j:
                keep.append(edge)
        active = keep
        xs.sort()
        row = grid[j]
        for k in range(0, len(xs) - 1, 2):
            i0 = max(0, int(math.ceil((xs[k] - min_e) / step)))
            i1 = min(cols - 1, int(math.floor((xs[k + 1] - min_e) / step)))
            if i0 <= i1:
                row[i0 : i1 + 1] = row[i0 : i1 + 1].translate(table)


def build_layer(layout: HexLayout, zone: int, dem: Dem, osm: object, settings: Settings,
                landuse: Sequence[object] = (), rail_sources: Sequence[object] = ()) -> dict:  # fmt: skip
    """Per-hex terrain, road / river links and DEM height (metres) of a theatre-wide tactical layout, as flat
    row-major arrays (`terrain` LAYER_TERRAIN_CODES, `road`, `river` link masks, `metres`), plus the land-cover
    raster (`cover`: the lattice of `settings.cover_m` cells, south row first, LAND_COVER codes; `cover_min_e`,
    `cover_min_n`, `cover_step`). Same inputs as the operational profile (OSM tiles loaded one at a time, the sea
    filled from the coastline on a `settings.sample_m` lattice and copied into the raster); per hex the counts of
    the raster cells inside it (`cell_counts`) and the DEM at the centre and six points LAYER_DEM_RADIUS_M around
    it give `classify` (the tactical rules) and the height (open points, or all minus the canopy for a forest hex).
    The `landuse` tiles (`landuse_query`) add the fields and grass areas with `_LANDUSE_TAG_CLASSES`; every cell
    keeps its class of highest LAND_COVER_PRIORITY, so the tile order does not matter and fields never cover
    forest, urban, marsh or water."""
    step = settings.cover_m if settings.cover_m > 0.0 else settings.sample_m
    min_e, min_n, max_e, max_n = layout.bounds()
    cols = int(math.floor((max_e - min_e) / step)) + 1
    rows = int(math.floor((max_n - min_n) / step)) + 1
    cover = [bytearray(cols) for _ in range(rows)]
    links: Dict[str, set] = {ROAD: set(), RIVER: set()}
    link_widths: Dict[tuple, int] = {}  # river link -> water width in metres (TASK-216)
    coastlines: Dict[int, List[Tuple[float, float]]] = {}
    sources = [(s, settings.profile.tag_classes) for s in (osm if isinstance(osm, list) else [osm])]
    sources += [(s, _LANDUSE_TAG_CLASSES) for s in landuse]
    for index, (source, table) in enumerate(sources):
        if len(sources) > 1:
            print("OSM tile %d/%d %s" % (index + 1, len(sources), getattr(source, "name", "")), file=sys.stderr)
        data = _load_osm(source)
        for cls, rings in osm_areas(data, table):
            projected = [[to_utm(lat, lon, zone) for lat, lon in ring] for ring in rings]
            _scanline_fill_fast(cover, LAND_COVER.index(cls), projected, min_e, min_n, step)
        for kind, tags, line in osm_tagged_lines(data, settings.profile):
            projected_line = [to_utm(lat, lon, zone) for lat, lon in line]
            found = line_links(layout, projected_line, settings.profile.line_step_m)
            links[kind].update(found)
            if kind == RIVER:
                width = river_width_m(tags)
                for link in found:
                    link_widths[link] = max(link_widths.get(link, 0), width)
        for way_id, line in osm_coastlines(data):
            coastlines[way_id] = [to_utm(lat, lon, zone) for lat, lon in line]
        del data
    seeds = [to_utm(lat, lon, zone) for lat, lon in settings.sea_seeds]
    for lat, lon in settings.default_seeds:
        e, n = to_utm(lat, lon, zone)
        if min_e <= e <= max_e and min_n <= n <= max_n:
            seeds.append((e, n))
    sea_points = 0
    if seeds:
        sea_points = _fill_sea_coarse(cover, [coastlines[k] for k in sorted(coastlines)], seeds, min_e, min_n, step,
                                      max(step, settings.sample_m))  # fmt: skip
    width, height = layout.width, layout.height
    ring = [(0.0, 0.0)] + [(LAYER_DEM_RADIUS_M * math.cos(math.radians(30 + 60 * k)),
                            LAYER_DEM_RADIUS_M * math.sin(math.radians(30 + 60 * k))) for k in range(6)]  # fmt: skip
    terrain = bytearray(width * height)
    metres = array("f", bytes(4 * width * height))
    reliefs = array("f", bytes(4 * width * height))  # open hexes' relief, for tuning --hills-relief
    closed = {k for k in range(len(LAND_COVER)) if LAND_COVER_PARENT[k] in "FUW"}
    for row in range(height):
        if row % 128 == 0:
            print("layer row %d/%d" % (row, height), file=sys.stderr)
        for col in range(width):
            e, n = layout.centre(col, row)
            fi = (e - min_e) / step + 0.5
            fj = (n - min_n) / step + 0.5
            counts = fold_counts(cell_counts(cover, e, n, layout.spacing, min_e, min_n, step))
            lat, lon = from_utm(e, n, zone)
            lat_e, lon_e = from_utm(e + 100.0, n, zone)
            lat_n, lon_n = from_utm(e, n + 100.0, zone)
            open_heights = []
            all_heights = []
            for de, dn in ring:
                h = dem.sample(lat + ((lat_e - lat) * de + (lat_n - lat) * dn) / 100.0,
                               lon + ((lon_e - lon) * de + (lon_n - lon) * dn) / 100.0)  # fmt: skip
                all_heights.append(h)
                if cover[int(fj + dn / step)][int(fi + de / step)] not in closed:
                    open_heights.append(h)
            group = dominant_group(counts)
            if len(open_heights) >= len(ring) / 4.0:
                open_heights.sort()
                mean = sum(open_heights) / len(open_heights)
                relief = _percentile(open_heights, 0.9) - _percentile(open_heights, 0.1)
            else:
                all_heights.sort()
                mean = sum(all_heights) / len(all_heights) - (settings.canopy if group == FOREST else 0.0)
                relief = _percentile(all_heights, 0.9) - _percentile(all_heights, 0.1)
            kind = classify(counts, relief, settings.hills_relief, settings.urban_share, settings.marsh_share)
            terrain[row * width + col] = LAYER_TERRAIN_CODES[kind]
            metres[row * width + col] = mean
            reliefs[row * width + col] = relief
    masks = {}
    water = LAYER_TERRAIN_CODES["water"]
    for kind in (ROAD, RIVER):
        mask = bytearray(width * height)
        for a, b in sorted(links[kind]):
            for src, dst in ((a, b), (b, a)):
                col, row = layout.offset(*src)
                if not layout.on_map(col, row) or terrain[row * width + col] == water:
                    continue
                mask[row * width + col] |= 1 << HEX_DIRECTIONS.index((dst[0] - src[0], dst[1] - src[1]))
        masks[kind] = mask
    river_width = bytearray(width * height)  # metres per river hex, 0 = none (TacticalChunk.river_width)
    for (a, b), metres_wide in sorted(link_widths.items()):
        for end in (a, b):
            col, row = layout.offset(*end)
            if layout.on_map(col, row) and masks[RIVER][row * width + col]:
                river_width[row * width + col] = max(river_width[row * width + col], metres_wide)
    rail_data = None
    rail_mask = rail_style = None
    if rail_sources:
        water_tiles = [(i % width, i // width) for i in range(width * height) if terrain[i] == water]
        rail_data = map_rail(layout, zone, rail_sources, water_tiles)
        rail_mask, rail_style = bytearray(width * height), bytearray(width * height)
        for (col, row), mask in rail_data["links"].items():
            if layout.on_map(col, row):
                rail_mask[row * width + col] = mask
                rail_style[row * width + col] = rail_data["style"].get((col, row), 0)
    return {"terrain": terrain, "road": masks[ROAD], "river": masks[RIVER], "river_width": river_width,
            "rail": rail_data, "rail_mask": rail_mask, "rail_style": rail_style,
            "metres": metres, "relief": reliefs, "sea_points": sea_points,
            "cover": cover if settings.cover_m > 0.0 else None, "cover_min_e": min_e, "cover_min_n": min_n,
            "cover_step": step}  # fmt: skip


def _fill_sea_coarse(cover: List[bytearray], coastlines: Sequence[Sequence[Tuple[float, float]]],
                     seeds: Sequence[Tuple[float, float]], min_e: float, min_n: float, step: float,
                     coarse_step: float) -> int:  # fmt: skip
    """`fill_sea` on a `coarse_step` lattice over the same origin (a theatre's sea at 16 m cells would be tens of
    millions of flood-fill steps), copied into `cover` (each cell takes the sea of its nearest coarse point).
    Returns the number of coarse points reached."""
    if coarse_step <= step:
        return fill_sea(cover, coastlines, seeds, min_e, min_n, step)
    rows, cols = len(cover), len(cover[0])
    coarse_rows = int(math.floor((rows - 1) * step / coarse_step)) + 1
    coarse_cols = int(math.floor((cols - 1) * step / coarse_step)) + 1
    sea = [bytearray(coarse_cols) for _ in range(coarse_rows)]
    reached = fill_sea(sea, coastlines, seeds, min_e, min_n, coarse_step)
    water = LAND_COVER.index("W")
    mark = bytes(1 if k == water else 0 for k in range(256))
    pick = itemgetter(*[min(coarse_cols - 1, int(round(i * step / coarse_step))) for i in range(cols)])
    for j in range(rows):
        source = sea[min(coarse_rows - 1, int(round(j * step / coarse_step)))]
        if water not in source:
            continue
        row_mask = bytes(pick(source.translate(mark)))
        row = cover[j]
        a = row_mask.find(1)
        while a >= 0:
            b = row_mask.find(0, a)
            b = cols if b < 0 else b
            row[a:b] = bytes([water]) * (b - a)
            a = row_mask.find(1, b)
    return reached


def layer_chunk_bytes(result: dict, width: int, x0: int, y0: int, w: int, h: int) -> bytes:
    """One chunk (columns x0 .. x0 + w - 1, rows y0 .. y0 + h - 1), zlib level 9 of the planes: terrain codes,
    road masks, river masks, then the heights as uint16 (LAYER_ELEVATION_OFFSET_M / _STEP_M) low bytes, high
    bytes, then (layers with railways, TASK-219a) the rail link masks and rail style bytes; each plane row-major, row 0
    north (TacticalChunk)."""
    terrain, road, river = bytearray(), bytearray(), bytearray()
    rail_mask, rail_style = bytearray(), bytearray()
    low, high = bytearray(), bytearray()
    for row in range(y0, y0 + h):
        a, b = row * width + x0, row * width + x0 + w
        terrain += result["terrain"][a:b]
        road += result["road"][a:b]
        river += result["river"][a:b]
        if result.get("rail_mask") is not None:
            rail_mask += result["rail_mask"][a:b]
            rail_style += result["rail_style"][a:b]
        for m in result["metres"][a:b]:
            v = min(65535, max(0, int(round((m + LAYER_ELEVATION_OFFSET_M) / LAYER_ELEVATION_STEP_M))))
            low.append(v & 0xFF)
            high.append(v >> 8)
    return zlib.compress(bytes(terrain + road + river + low + high + rail_mask + rail_style), 9)


def cover_windows(layout: HexLayout, result: dict) -> Tuple[List[int], List[int]]:
    """Raster tiling of the layer's land cover (TASK-108g): the first cell column of every chunk column and the
    first north cell row of every chunk row, plus the raster's width / height at the end. Chunk column cx starts at
    the west edge of hex column cx * LAYER_CHUNK, chunk row cy halfway between hex rows cy * LAYER_CHUNK - 1 and
    cy * LAYER_CHUNK; the windows tile the raster without overlap, so chunk (cx, cy) stores cells (columns[cx] ..
    columns[cx + 1] - 1) x (rows[cy] .. rows[cy + 1] - 1)."""
    cover, step = result["cover"], result["cover_step"]
    min_e, min_n = result["cover_min_e"], result["cover_min_n"]
    width, height = len(cover[0]), len(cover)
    top_n = min_n + (height - 1) * step
    m = layout.metres_per_unit
    columns, rows = [0], [0]
    for c in range(LAYER_CHUNK, layout.width, LAYER_CHUNK):
        edge = layout.origin_e + (c - 0.5) * layout.spacing
        columns.append(min(width, max(0, int(math.ceil((edge - min_e) / step - 1e-9)))))
    for r in range(LAYER_CHUNK, layout.height, LAYER_CHUNK):
        edge = layout.origin_n - (1.5 * r - 0.75) * m
        rows.append(min(height, max(0, int(math.ceil((top_n - edge) / step - 1e-9)))))
    return columns + [width], rows + [height]


def chunk_water(layout: HexLayout, features: dict, cx: int, cy: int, w: int, h: int) -> dict:
    """The water features (`water.chunk_features`) of the layer chunk whose first hex is (cx, cy) and size w x h: a
    loose rectangle of its hexes (x east, z south of tile (0, 0)'s centre) for the reach runs and polygons, the hex
    that contains a bridge or ford for the owner."""
    rect = chunk_rect(layout, cx, cy, w, h)

    def owns(position: Tuple[float, float]) -> bool:
        tile = layout.tile_at(layout.origin_e + position[0], layout.origin_n - position[1])
        return tile is not None and cx <= tile[0] < cx + w and cy <= tile[1] < cy + h

    return water.chunk_features(features, rect, owns)


def chunk_roads(layout: HexLayout, features: dict, cx: int, cy: int, w: int, h: int) -> dict:
    """The road runs (`roads.build`) of the layer chunk whose first hex is (cx, cy) and size w x h: the runs of
    consecutive vertices whose segments touch the chunk's loose rectangle, with their start index in the whole way."""
    return roads.chunk_features(features, chunk_rect(layout, cx, cy, w, h))


def chunk_rect(layout: HexLayout, cx: int, cy: int, w: int, h: int) -> Tuple[float, float, float, float]:
    """Loose rectangle (x0, z0, x1, z1: x east, z south of tile (0, 0)'s centre) around the hexes of a layer chunk."""
    centres = [layout.centre(c, r) for r in {cy, min(cy + 1, cy + h - 1), cy + h - 1, max(cy, cy + h - 2)}
               for c in (cx, cx + w - 1)]  # fmt: skip
    xs = [e - layout.origin_e for e, _ in centres]
    zs = [layout.origin_n - n for _, n in centres]
    return (min(xs) - layout.spacing, min(zs) - layout.spacing, max(xs) + layout.spacing, max(zs) + layout.spacing)


def rail_chunk_lines(layout: HexLayout, points: Sequence[dict], cx: int, cy: int, w: int, h: int) -> List[str]:
    """The `rail_point_*` properties of the layer chunk whose first hex is (cx, cy) and size w x h: the rail points
    (`import_map_rail`) whose hex lies in it, in the layer's frame; empty when there is none."""
    mine = []
    for p in points:
        col, row = layout.offset(*layout.axial_at(layout.origin_e + p["x"], layout.origin_n - p["z"]))
        if cx <= col < cx + w and cy <= row < cy + h:
            mine.append(p)
    return rail_point_lines(mine) if mine else []


def rail_point_lines(points: Sequence[dict]) -> List[str]:
    """`rail_point_kinds`, `rail_point_names` and `rail_point_positions` lines of a resource (ImportedMap or
    TacticalChunk)."""
    return [
        "rail_point_kinds = PackedInt32Array(%s)" % ", ".join(str(p["kind"]) for p in points),
        "rail_point_names = PackedStringArray(%s)" % ", ".join(_string(p["name"]) for p in points),
        "rail_point_positions = PackedVector2Array(%s)" % ", ".join("%s, %s" % (_f(p["x"], 1), _f(p["z"], 1))
                                                                    for p in points),  # fmt: skip
    ]


def write_layer(out_dir: Path, name: str, display_name: str, layout: HexLayout, zone: int, result: dict,
                bbox: Tuple[float, float, float, float], settings: Settings, sources: str) -> int:  # fmt: skip
    """`<out_dir>/layer.tres` (TacticalLayer) and one `chunk_<cx>_<cy>.tres` (TacticalChunk) per LAYER_CHUNK square;
    old chunk files (.tres and the binary .res of tools/layer_to_res.sh) are removed first. Returns the total size in bytes."""
    out_dir.mkdir(parents=True, exist_ok=True)
    for old in [*out_dir.glob("chunk_*.tres"), *out_dir.glob("chunk_*.res")]:
        old.unlink()
    lines = [
        '[gd_resource type="Resource" script_class="TacticalLayer" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://src/core/data/tactical_layer.gd" id="1_layer"]',
        "",
        "[resource]",
        'script = ExtResource("1_layer")',
        "id = &%s" % _string(name),
        "display_name = %s" % _string(display_name),
        "width = %d" % layout.width,
        "height = %d" % layout.height,
        "chunk_size = %d" % LAYER_CHUNK,
        "hex_spacing_m = %s" % _f(layout.spacing, 1),
        "crs = %s" % _string("EPSG:%d" % (32600 + zone)),
        "origin_easting = %s" % _f(layout.origin_e, 1),
        "origin_northing = %s" % _f(layout.origin_n, 1),
        "bbox_wgs84 = PackedFloat64Array(%s)" % ", ".join(_f(v, 5) for v in bbox),
        "elevation_offset_m = %s" % _f(LAYER_ELEVATION_OFFSET_M, 1),
        "elevation_step_m = %s" % _f(LAYER_ELEVATION_STEP_M, 2),
        "land_min = %s" % _f(LAND_MIN, 3),
        "top_elevation = %s" % _f(TOP_ELEVATION, 3),
        "water_elevation = %s" % _f(WATER_ELEVATION, 3),
        "exaggeration = %s" % _f(settings.exaggeration, 3),
        "sources = %s" % _string(sources),
        "",
    ]
    columns: List[int] = []
    cover_rows: List[int] = []
    if result.get("cover") is not None:
        columns, cover_rows = cover_windows(layout, result)
        top_n = result["cover_min_n"] + (len(result["cover"]) - 1) * result["cover_step"]
        lines[-1:-1] = [
            "land_cover_cell_m = %s" % _f(result["cover_step"], 1),
            "land_cover_width = %d" % columns[-1],
            "land_cover_height = %d" % cover_rows[-1],
            "land_cover_origin_easting = %s" % _f(result["cover_min_e"], 3),
            "land_cover_origin_northing = %s" % _f(top_n, 3),
        ]
    raster = result.get("colour")
    colour_columns: List[Tuple[int, int]] = []
    colour_rows: List[Tuple[int, int]] = []
    if raster:
        lines[-1:-1] = colour_fields(raster)
        colour_columns, colour_rows = colour_windows(layout, raster)
    index = out_dir / "layer.tres"
    with open(index, "w", encoding="utf-8", newline="\n") as out:
        out.write("\n".join(lines))
    total = index.stat().st_size
    for cy in range(0, layout.height, LAYER_CHUNK):
        for cx in range(0, layout.width, LAYER_CHUNK):
            w = min(LAYER_CHUNK, layout.width - cx)
            h = min(LAYER_CHUNK, layout.height - cy)
            data = layer_chunk_bytes(result, layout.width, cx, cy, w, h)
            chunk = [
                '[gd_resource type="Resource" script_class="TacticalChunk" load_steps=2 format=3]',
                "",
                '[ext_resource type="Script" path="res://src/core/data/tactical_chunk.gd" id="1_chunk"]',
                "",
                "[resource]",
                'script = ExtResource("1_chunk")',
                "column = %d" % cx,
                "row = %d" % cy,
                "width = %d" % w,
                "height = %d" % h,
                'data = PackedByteArray("%s")' % base64.b64encode(data).decode("ascii"),
                "",
            ]
            if result.get("rail"):
                chunk[-1:-1] = rail_chunk_lines(layout, result["rail"]["points"], cx, cy, w, h)
            widths = bytearray()
            for row in range(cy, cy + h):
                widths += result["river_width"][row * layout.width + cx:row * layout.width + cx + w]
            if any(widths):
                chunk[-1:-1] = ['river_width = PackedByteArray("%s")' % base64.b64encode(
                    zlib.compress(bytes(widths), 9)).decode("ascii")]  # fmt: skip
            if columns:
                kx, ky = cx // LAYER_CHUNK, cy // LAYER_CHUNK
                i0, i1, j0, j1 = columns[kx], columns[kx + 1], cover_rows[ky], cover_rows[ky + 1]
                cells = zlib.compress(raster_rows(result["cover"], i0, i1, j0, j1), 9)
                chunk[-1:-1] = [
                    "cover_column = %d" % i0,
                    "cover_row = %d" % j0,
                    "cover_width = %d" % (i1 - i0),
                    "cover_height = %d" % (j1 - j0),
                    'cover = PackedByteArray("%s")' % base64.b64encode(cells).decode("ascii"),
                ]
            if raster:
                (i0, w_px), (j0, h_px) = colour_columns[cx // LAYER_CHUNK], colour_rows[cy // LAYER_CHUNK]
                jpg = colour.jpeg_rgb(w_px, h_px, colour.interleave(raster["planes"], raster["width"], i0, j0, w_px,
                                                                    h_px), raster.get("quality", colour.COLOUR_QUALITY))  # fmt: skip
                chunk[-1:-1] = [
                    "colour_column = %d" % i0,
                    "colour_row = %d" % j0,
                    "colour_width = %d" % w_px,
                    "colour_height = %d" % h_px,
                    'colour_jpg = PackedByteArray("%s")' % base64.b64encode(jpg).decode("ascii"),
                ]
            if result.get("water"):
                water.inject(chunk, chunk_water(layout, result["water"], cx, cy, w, h), packed=True)
            if result.get("roads"):
                roads.inject(chunk, chunk_roads(layout, result["roads"], cx, cy, w, h), packed=True)
            if result.get("rail_lines"):
                rail_lines.inject(chunk, roads.chunk_features(result["rail_lines"], chunk_rect(layout, cx, cy, w, h)))
            if result.get("buildings_by_chunk") is not None:
                buildings.inject(chunk, [buildings.decode_record(r) for r in result["buildings_by_chunk"].pop(
                    (cx // LAYER_CHUNK, cy // LAYER_CHUNK), [])])  # fmt: skip
            path = out_dir / ("chunk_%d_%d.tres" % (cx // LAYER_CHUNK, cy // LAYER_CHUNK))
            with open(path, "w", encoding="utf-8", newline="\n") as out:
                out.write("\n".join(chunk))
            total += path.stat().st_size
    return total


# ---------------------------------------------------------------------------------------------------------------
# Output.


def _f(value: float, decimals: int) -> str:
    text = "%.*f" % (decimals, value)
    return "0." + "0" * decimals if text.startswith("-") and float(text) == 0.0 else text


def _string(text: str) -> str:
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"')


def write_tres(path: Path, name: str, display_name: str, layout: HexLayout, zone: int, result: dict,
               bbox: Tuple[float, float, float, float], sources: str = SOURCES) -> None:  # fmt: skip
    tiles = result["tiles"]
    terrain_rows, cover_rows, road_rows, river_rows, metres, elevation = [], [], [], [], [], []
    for row in range(layout.height):
        terrain_rows.append("".join(TERRAIN_CHARS[tiles[(c, row)]["terrain"]] for c in range(layout.width)))
        cover_rows.append("".join(tiles[(c, row)]["cover"] for c in range(layout.width)))
        road_rows.append("".join(LINK_CHARS[tiles[(c, row)].get("road", 0)] for c in range(layout.width)))
        river_rows.append("".join(LINK_CHARS[tiles[(c, row)].get("river", 0)] for c in range(layout.width)))
        metres.append(", ".join(_f(tiles[(c, row)]["metres"], 1) for c in range(layout.width)))
        elevation.append(", ".join(_f(tiles[(c, row)]["elevation"], 3) for c in range(layout.width)))
    lines = [
        '[gd_resource type="Resource" script_class="ImportedMap" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://src/core/data/imported_map.gd" id="1_map"]',
        "",
        "[resource]",
        'script = ExtResource("1_map")',
        "id = &%s" % _string(name),
        "display_name = %s" % _string(display_name),
        "width = %d" % layout.width,
        "height = %d" % layout.height,
        "hex_spacing_m = %s" % _f(layout.spacing, 1),
        "crs = %s" % _string("EPSG:%d" % (32600 + zone)),
        "origin_easting = %s" % _f(layout.origin_e, 1),
        "origin_northing = %s" % _f(layout.origin_n, 1),
        "bbox_wgs84 = PackedFloat64Array(%s)" % ", ".join(_f(v, 5) for v in bbox),
        "reference_m = %s" % _f(result["reference_m"], 1),
        "vertical_scale = %s" % _f(result["vertical_scale"], 6),
        "terrain_rows = PackedStringArray(%s)" % ", ".join(_string(r) for r in terrain_rows),
        "cover_rows = PackedStringArray(%s)" % ", ".join(_string(r) for r in cover_rows),
        "road_rows = PackedStringArray(%s)" % ", ".join(_string(r) for r in road_rows),
        "river_rows = PackedStringArray(%s)" % ", ".join(_string(r) for r in river_rows),
        "elevation_m = PackedFloat32Array(%s)" % ", ".join(metres),
        "elevation = PackedFloat32Array(%s)" % ", ".join(elevation),
        "sources = %s" % _string(sources),
        "",
    ]
    if any(t.get("river_width") for t in tiles.values()):
        at = lines.index("elevation_m = PackedFloat32Array(%s)" % ", ".join(metres))
        lines[at:at] = ["river_width_rows = PackedStringArray(%s)" % ", ".join(
            _string("".join(LINK_CHARS[tiles[(c, row)].get("river_width", 0)] for c in range(layout.width)))
            for row in range(layout.height))]  # fmt: skip
    if result.get("countries"):
        country_rows = ["".join("." if tiles[(c, row)]["country"] == NO_COUNTRY else str(tiles[(c, row)]["country"])
                                for c in range(layout.width)) for row in range(layout.height)]  # fmt: skip
        at = lines.index("elevation_m = PackedFloat32Array(%s)" % ", ".join(metres))
        lines[at:at] = [
            "countries = PackedStringArray(%s)" % ", ".join(_string(c) for c in result["countries"]),
            "country_rows = PackedStringArray(%s)" % ", ".join(_string(r) for r in country_rows),
        ]
        if result.get("border_lines"):
            lines[at + 2:at + 2] = ["border_lines = Array[PackedVector2Array]([%s])" % ", ".join(
                "PackedVector2Array(%s)" % ", ".join("%s, %s" % (_f(x, 3), _f(z, 3)) for x, z in line)
                for line in result["border_lines"])]  # fmt: skip
    for key in ("road", "river"):
        drawn_key = result.get("drawn_lines", {}).get(key)
        if drawn_key and drawn_key[0]:
            at = lines.index("elevation_m = PackedFloat32Array(%s)" % ", ".join(metres))
            lines[at:at] = [
                "%s_lines = Array[PackedVector2Array]([%s])" % (key, ", ".join(
                    "PackedVector2Array(%s)" % ", ".join("%s, %s" % (_f(x, 3), _f(z, 3)) for x, z in line)
                    for line in drawn_key[0])),
                "%s_line_classes = PackedInt32Array(%s)" % (key, ", ".join(str(c) for c in drawn_key[1])),
            ]  # fmt: skip
    if result.get("rail") and result["rail"]["links"]:
        at = lines.index("elevation_m = PackedFloat32Array(%s)" % ", ".join(metres))
        style = bytearray(tiles[(c, row)].get("rail_style", 0) for row in range(layout.height)
                          for c in range(layout.width))  # fmt: skip
        lines[at:at] = [
            "rail_rows = PackedStringArray(%s)" % ", ".join(
                _string("".join(LINK_CHARS[tiles[(c, row)].get("rail", 0)] for c in range(layout.width)))
                for row in range(layout.height)),
            'rail_style = PackedByteArray("%s")' % base64.b64encode(bytes(style)).decode("ascii"),
        ]  # fmt: skip
        if result["rail"]["points"]:
            lines[at + 2:at + 2] = rail_point_lines(result["rail"]["points"])
    if result.get("places"):
        at = lines.index("elevation_m = PackedFloat32Array(%s)" % ", ".join(metres))
        places = result["places"]
        lines[at:at] = [
            "place_names = PackedStringArray(%s)" % ", ".join(_string(p["name"]) for p in places),
            "place_positions = PackedVector2Array(%s)" % ", ".join("%s, %s" % (_f(p["x"], 3), _f(p["z"], 3))
                                                                   for p in places),  # fmt: skip
            "place_ranks = PackedInt32Array(%s)" % ", ".join(str(p["rank"]) for p in places),
        ]
    land_cover = result.get("land_cover")
    if land_cover:
        at = lines.index("sources = %s" % _string(sources))
        lines[at:at] = [
            "land_cover_cell_m = %s" % _f(land_cover["cell_m"], 1),
            "land_cover_width = %d" % land_cover["width"],
            "land_cover_height = %d" % land_cover["height"],
            "land_cover_origin_easting = %s" % _f(land_cover["origin_e"], 3),
            "land_cover_origin_northing = %s" % _f(land_cover["origin_n"], 3),
            'land_cover = PackedByteArray("%s")' % base64.b64encode(zlib.compress(land_cover["cells"], 9)).decode(
                "ascii"),
        ]  # fmt: skip
    colour = result.get("colour")
    if colour:
        at = lines.index("sources = %s" % _string(sources)) + 1
        lines[at:at] = colour_fields(colour) + [
            'colour_jpg = PackedByteArray("%s")' % base64.b64encode(colour["jpg"]).decode("ascii")]
    if result.get("parcels"):
        lines[-1:-1] = parcels.parcel_fields(result["parcels"])
    if result.get("trees"):
        lines[-1:-1] = trees.tree_fields(result["trees"])
    layers = result.get("layers")
    if layers:
        at = lines.index("sources = %s" % _string(sources)) + 1
        width, height = layers["width"], layers["height"]
        lines[at:at] = [
            "layer_width = %d" % width,
            "layer_height = %d" % height,
            "layer_pixel_m = %s" % _f(layers["pixel_m"], 3),
            "layer_origin_easting = %s" % _f(layers["origin_e"], 3),
            "layer_origin_northing = %s" % _f(layers["origin_n"], 3),
            "layer_relief_step = %d" % layers["relief_step"],
        ] + [
            "layer_%s_png = PackedByteArray(\"%s\")" % (kind, base64.b64encode(png).decode("ascii")) for kind, png in (
                (LAYER_WATER, png_gray(width, height, layers[LAYER_WATER], 1, False)),
                (LAYER_COVER, png_gray(width, height, layers[LAYER_COVER], 8, False)),
                (LAYER_RELIEF, png_gray(layers["relief_width"], layers["relief_height"], layers[LAYER_RELIEF])))
        ]  # fmt: skip
    water.inject(lines, result.get("water"))
    roads.inject(lines, result.get("roads"))
    rail_lines.inject(lines, result.get("rail_lines"))
    path.parent.mkdir(parents=True, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as out:
        out.write("\n".join(lines))


# ---------------------------------------------------------------------------------------------------------------
# Field parcels (TASK-215a, ADR 0032; tools/import_map_parcels.py).

PARCEL_TAG_TABLE = [("landuse", {"farmland": "A", "meadow": "G", "orchard": "O"})]
PARCEL_LANDUSE_BY_CLASS = {"A": "farmland", "G": "meadow", "O": "orchard"}


def map_parcels(layout: HexLayout, zone: int, osm: dict, splitter_osm: dict) -> List[dict]:
    """The parcels (`parcels.build_parcels`) of every farmland / meadow / orchard area of the land-cover answer that
    reaches into the map's hexes, cut by the splitters of both answers; vertices in whole metres east / south of tile
    (0, 0)'s centre. Parcels wholly outside the hexes are dropped."""
    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return e - layout.origin_e, n - layout.origin_n

    min_e, min_n, max_e, max_n = layout.bounds()
    x0, x1, y0, y1 = min_e - layout.origin_e, max_e - layout.origin_e, min_n - layout.origin_n, max_n - layout.origin_n
    areas = []
    for cls, rings in osm_areas(osm, PARCEL_TAG_TABLE):
        local = [[project(lat, lon) for lat, lon in ring] for ring in rings]
        xs, ys = [p[0] for r in local for p in r], [p[1] for r in local for p in r]
        if max(xs) >= x0 and min(xs) <= x1 and max(ys) >= y0 and min(ys) <= y1:
            areas.append((PARCEL_LANDUSE_BY_CLASS[cls], local))
    found = parcels.build_parcels(areas, parcels.osm_splitters([osm, splitter_osm], project))
    return [p for p in found if max(x for x, _ in p["rings"][0]) >= x0 and min(x for x, _ in p["rings"][0]) <= x1
            and max(-z for _, z in p["rings"][0]) >= y0 and min(-z for _, z in p["rings"][0]) <= y1]  # fmt: skip


# ---------------------------------------------------------------------------------------------------------------
# Real water geometry (TASK-223b, ADR 0034; tools/import_map_water.py).


def map_water(layout: HexLayout, zone: int, osm: object, dem: Dem, simplify_m: float = water.SIMPLIFY_M,
              min_area_m2: float = water.MIN_AREA_M2, min_reach_m: float = 0.0) -> dict:  # fmt: skip
    """The water features (`water.WaterCollector`) of the OSM answers `osm` (one answer or a list, loaded one at a
    time) that reach into the map's hexes; vertices in metres east / south of tile (0, 0)'s centre, polygon levels
    from the DEM where OSM has no `ele`."""
    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return e - layout.origin_e, n - layout.origin_n

    def dem_at(x: float, y: float) -> Optional[float]:
        lat, lon = from_utm(layout.origin_e + x, layout.origin_n + y, zone)
        try:
            return dem.sample(lat, lon)
        except ValueError:
            return None

    collector = water.WaterCollector(project, _assemble_rings, simplify_m, min_area_m2, min_reach_m)
    sources = osm if isinstance(osm, list) else [osm]
    for index, source in enumerate(sources):
        if len(sources) > 1:
            print("Water: OSM tile %d/%d %s" % (index + 1, len(sources), getattr(source, "name", "")), file=sys.stderr)
        collector.add(_load_osm(source))
    min_e, min_n, max_e, max_n = layout.bounds()
    rect = (min_e - layout.origin_e, min_n - layout.origin_n, max_e - layout.origin_e, max_n - layout.origin_n)
    return collector.build(rect, dem_at)


# ---------------------------------------------------------------------------------------------------------------
# Real buildings (TASK-193; tools/import_map_buildings.py).


def layer_chunk_of(layout: HexLayout) -> Callable[[int, int], Optional[Tuple[int, int]]]:
    """(x, z) decimetres east / south of tile (0, 0)'s centre -> the key of the layer chunk whose hex holds the point,
    None off the layer."""
    def chunk_of(x_dm: int, z_dm: int) -> Optional[Tuple[int, int]]:
        tile = layout.tile_at(layout.origin_e + x_dm / 10.0, layout.origin_n - z_dm / 10.0)
        return None if tile is None else (tile[0] // LAYER_CHUNK, tile[1] // LAYER_CHUNK)

    return chunk_of


def map_buildings(layout: HexLayout, zone: int, sources: Sequence[Path], overlay: Optional[Path] = None) -> dict:
    """The buildings (`buildings.BuildingCollector`) of the building tiles `sources` that reach into the layer's
    hexes, one tile at a time (an element several tiles repeat is kept from the first): {"by_chunk": chunk key ->
    the chunk's buildings as `buildings.encode_record` bytes, sorted}. Prints the statistics; `overlay` = a debug
    PNG of the built-up area."""
    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return e - layout.origin_e, n - layout.origin_n

    chunk_of = layer_chunk_of(layout)

    def keep(rings: List[List[Tuple[int, int]]]) -> bool:
        outer = rings[0]
        xs, zs = [p[0] for p in outer], [p[1] for p in outer]
        probes = list(outer) + [(min(xs), min(zs)), (max(xs), max(zs)), (min(xs), max(zs)), (max(xs), min(zs))]
        return any(chunk_of(x, z) is not None for x, z in probes)

    tables = buildings.read_tag_tables()
    stats = buildings.BuildingStats(tables)
    picture = BuildingOverlay(layout) if overlay is not None else None
    seen: set = set()
    by_chunk: Dict[Tuple[int, int], List[bytes]] = {}
    for index, source in enumerate(sources):
        if len(sources) > 1:
            print("Buildings: OSM tile %d/%d %s" % (index + 1, len(sources), getattr(source, "name", "")),
                  file=sys.stderr)  # fmt: skip
        collector = buildings.BuildingCollector(project, tables, keep, seen)
        collector.add(_load_osm(source))
        features = collector.build()
        del collector
        stats.add(features)
        if picture is not None:
            picture.add(features["buildings"])
        for key, found in buildings.chunk_index(features["buildings"], chunk_of).items():
            by_chunk.setdefault(key, []).extend(buildings.encode_record(b) for b in found)
    for records in by_chunk.values():
        records.sort()
    print(stats.text({k: len(v) for k, v in by_chunk.items()}))
    if picture is not None:
        overlay.parent.mkdir(parents=True, exist_ok=True)
        overlay.write_bytes(picture.png())
        print("Buildings overlay: %s" % overlay)
    return {"by_chunk": by_chunk}


class BuildingOverlay:
    """A grayscale picture of the layer (north up, `pixel_m` per pixel) with the footprint area of the buildings in
    each pixel (black = none, white = 2 % built over or more; a point structure counts as 20 m2), gathered one tile
    at a time: a debug picture to check that the villages and towns sit where they should (TASK-193)."""

    def __init__(self, layout: HexLayout, pixel_m: float = 100.0) -> None:
        min_e, min_n, max_e, max_n = layout.bounds()
        self.pixel_m = pixel_m
        self.width = int(math.ceil((max_e - min_e) / pixel_m))
        self.height = int(math.ceil((max_n - min_n) / pixel_m))
        self.area = array("d", bytes(8 * self.width * self.height))
        self.x0, self.z0 = min_e - layout.origin_e, layout.origin_n - max_n

    def add(self, found: Sequence[dict]) -> None:
        for b in found:
            x, z = b["rings"][0][0]
            c, r = int((x / 10.0 - self.x0) // self.pixel_m), int((z / 10.0 - self.z0) // self.pixel_m)
            if 0 <= c < self.width and 0 <= r < self.height:
                self.area[r * self.width + c] += max(buildings.footprint_area_m2(b), 20.0)

    def png(self) -> bytes:
        full = 0.02 * self.pixel_m * self.pixel_m
        return png_gray(self.width, self.height, bytes(min(255, int(255.0 * a / full)) for a in self.area))


def _fetch_buildings_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, buildings.buildings_query(lat, lon, lat + deg, lon + deg))


def buildings_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                         deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached building tiles of the tactical layer (`buildings.buildings_query`), same tiling as
    `osm_tile_paths`, BUILDINGS_PAUSE_S between two downloads."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, buildings.buildings_tile_path,
                         _fetch_buildings_tile, "OSM buildings", buildings.BUILDINGS_PAUSE_S)  # fmt: skip


# ---------------------------------------------------------------------------------------------------------------
# Real road geometry (TASK-202; tools/import_map_roads.py).


def map_roads(layout: HexLayout, zone: int, osm: object, profile: Profile, simplify_m: float = roads.SIMPLIFY_M) -> dict:
    """The road runs (`roads.RoadCollector`) of the OSM answers `osm` (one answer or a list, loaded one at a time): the
    ways of the profile's road classes (the ones that make the hex road links; a tactical map or layer also keeps
    every other known class, which is drawn but gives no link) that reach into the map's hexes;
    vertices in metres east / south of tile (0, 0)'s centre, one decimal."""
    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return e - layout.origin_e, n - layout.origin_n

    def accepts(tags: Dict[str, str]) -> bool:
        return line_kind(tags, profile) == ROAD or (profile in (TACTICAL, LAYER) and roads.class_id(tags) != 0)

    min_e, min_n, max_e, max_n = layout.bounds()
    margin = roads.CLIP_MARGIN_M + 1.0
    bounds = (min_e - layout.origin_e - margin, min_n - layout.origin_n - margin, max_e - layout.origin_e + margin,
              max_n - layout.origin_n + margin)  # fmt: skip
    collector = roads.RoadCollector(project, accepts, simplify_m, bounds)
    sources = osm if isinstance(osm, list) else [osm]
    for source in sources:
        collector.add(_load_osm(source))
    rect = (min_e - layout.origin_e, layout.origin_n - max_n, max_e - layout.origin_e, layout.origin_n - min_n)
    return collector.build(rect)


# ---------------------------------------------------------------------------------------------------------------
# Tree features (TASK-199a; tools/import_map_trees.py).

TREE_TAG_TABLE = [("landuse", {"orchard": "O", "farmyard": "U"})]
TREE_AREA_BY_CLASS = {"O": "orchard", "U": "farmyard"}


def map_trees(layout: HexLayout, zone: int, tree_osm: dict) -> dict:
    """The tree features (`trees.build_tree_features`) of the tree answer that reach into the map's hexes; vertices
    in whole metres east / south of tile (0, 0)'s centre."""
    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return e - layout.origin_e, n - layout.origin_n

    min_e, min_n, max_e, max_n = layout.bounds()
    rect = (min_e - layout.origin_e, min_n - layout.origin_n, max_e - layout.origin_e, max_n - layout.origin_n)
    areas = [(TREE_AREA_BY_CLASS[cls], [[project(lat, lon) for lat, lon in ring] for ring in rings])
             for cls, rings in osm_areas(tree_osm, TREE_TAG_TABLE)]  # fmt: skip
    return trees.build_tree_features(trees.osm_tree_points(tree_osm, project), trees.osm_tree_rows(tree_osm, project),
                                     areas, rect)  # fmt: skip


def tree_stats(layout: HexLayout, result: dict) -> str:
    def in_forest(x: int, z: int) -> bool:
        tile = layout.tile_at(layout.origin_e + x, layout.origin_n - z)
        return tile is not None and result["tiles"][tile]["terrain"] == "forest"

    return trees.tree_stats(result["trees"], in_forest)


# ---------------------------------------------------------------------------------------------------------------
# Satellite colour layer (TASK-192a, ADR 0031; tools/import_map_colour.py).


def colour_attribution(years: Sequence[str]) -> str:
    return ("Imagery: Contains modified Copernicus Sentinel data %s (Sentinel-2 L2A, ESA / European Union, "
            "Copernicus Sentinel data terms), from the Sentinel-2 Cloud-Optimized GeoTIFFs on AWS "
            "(registry.opendata.aws/sentinel-2-l2a-cogs)") % " & ".join(years)  # fmt: skip


def colour_raster(layout: HexLayout, zone: int, cell: float, scenes: List[dict], root: Path, offline: bool) -> dict:
    """The colour composite over the map's hexes (`layout.bounds()`): ceil(extent / cell) pixels each way, pixel
    (0, 0) with its north-west corner on the bounds' north-west corner."""
    min_e, min_n, max_e, max_n = layout.bounds()
    width = max(1, int(math.ceil((max_e - min_e) / cell - 1e-9)))
    height = max(1, int(math.ceil((max_n - min_n) / cell - 1e-9)))
    planes, used = colour.composite(width, height, cell, min_e, max_n, zone, scenes, root, offline, from_utm, to_utm)
    by_id = {s["id"]: s for s in scenes}
    years = sorted({by_id[i]["datetime"][:4] for i in used})
    return {"width": width, "height": height, "cell_m": cell, "west_e": min_e, "north_n": max_n,
            "planes": planes, "scenes": used, "sources": colour_attribution(years) + "; scenes " + ", ".join(used)}  # fmt: skip


def colour_fields(raster: dict) -> List[str]:
    """The geometry lines of a colour layer (ImportedMap / TacticalLayer): pixel (0, 0)'s centre."""
    c = raster["cell_m"]
    return [
        "colour_cell_m = %s" % _f(c, 1),
        "colour_width = %d" % raster["width"],
        "colour_height = %d" % raster["height"],
        "colour_origin_easting = %s" % _f(raster["west_e"] + c / 2.0, 3),
        "colour_origin_northing = %s" % _f(raster["north_n"] - c / 2.0, 3),
        "colour_sources = %s" % _string(raster["sources"]),
    ]


def colour_windows(layout: HexLayout, raster: dict) -> Tuple[List[Tuple[int, int]], List[Tuple[int, int]]]:
    """(first, count) of the colour pixels of every chunk column / row of the tactical layer: chunk column cx
    starts at the pixel holding the west edge of hex column cx * LAYER_CHUNK, chunk row cy at the pixel holding
    the line halfway between hex rows cy * LAYER_CHUNK - 1 and cy * LAYER_CHUNK (as `cover_windows`); each window
    also holds the first pixel column / row of the next one, so a bilinear sample never needs two windows."""
    c = raster["cell_m"]
    m = layout.metres_per_unit
    columns, rows = [0], [0]
    for col in range(LAYER_CHUNK, layout.width, LAYER_CHUNK):
        edge = layout.origin_e + (col - 0.5) * layout.spacing
        columns.append(min(raster["width"] - 1, max(0, int(math.floor((edge - raster["west_e"]) / c)))))
    for row in range(LAYER_CHUNK, layout.height, LAYER_CHUNK):
        edge = layout.origin_n - (1.5 * row - 0.75) * m
        rows.append(min(raster["height"] - 1, max(0, int(math.floor((raster["north_n"] - edge) / c)))))
    return colour.windows(columns, raster["width"]), colour.windows(rows, raster["height"])


def colour_scenes(args: argparse.Namespace, cache: Path, bbox: Tuple[float, float, float, float],
                  zone: int) -> Tuple[Path, List[dict]]:  # fmt: skip
    """(band root, scenes) from `--s2-manifest` or the cache's manifest of the map's bbox (lon / lat order)."""
    if args.s2_manifest:
        path = Path(args.s2_manifest)
        return path.parent, json.loads(path.read_text(encoding="utf-8"))["scenes"]
    west, south, east, north = (round(v, 5) for v in bbox)
    path, scenes = colour.scene_manifest(cache, south, west, north, east, zone, args.offline)
    return path.parent, scenes


# ---------------------------------------------------------------------------------------------------------------
# Inputs: cache and download.


def _download(url: str, target: Path, data: Optional[bytes] = None) -> None:
    request = urllib.request.Request(url, data=data, headers={"User-Agent": USER_AGENT})
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(target.suffix + ".part")
    print("Downloading %s -> %s" % (url, target), file=sys.stderr)
    with urllib.request.urlopen(request, timeout=1000) as response, open(tmp, "wb") as out:
        while True:
            chunk = response.read(1 << 20)
            if not chunk:
                break
            out.write(chunk)
    tmp.replace(target)


def dem_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
              dem: str = "glo30") -> List[Path]:  # fmt: skip
    paths = []
    for lat in range(int(math.floor(south)), int(math.floor(north)) + 1):
        for lon in range(int(math.floor(west)), int(math.floor(east)) + 1):
            name = copernicus_tile_name(lat, lon, dem)
            path = cache / "dem" / (name + ".tif")
            if not path.exists():
                if offline:
                    raise SystemExit("missing DEM tile %s (run without --offline to download it)" % path)
                _download(DEM_URLS[dem].format(name=name), path)
            paths.append(path)
    return paths


def osm_path(cache: Path, south: float, west: float, north: float, east: float, offline: bool) -> Path:
    path = cache / "osm" / ("osm_%.5f_%.5f_%.5f_%.5f.json" % (south, west, north, east))
    if not path.exists():
        if offline:
            raise SystemExit("missing OSM extract %s (run without --offline to download it)" % path)
        query = overpass_query(south, west, north, east)
        _download(OVERPASS_URL, path, urllib.parse.urlencode({"data": query}).encode("utf-8"))
    return path


def osm_tiles(south: float, west: float, north: float, east: float, deg: float) -> List[Tuple[float, float]]:
    """South-west corners (lat, lon) of the `deg` x `deg` tiles, on a grid aligned to multiples of `deg`, that
    cover the bbox; sorted south to north, then west to east."""
    def index(value: float) -> int:
        return int(math.floor(value / deg + 1e-9))

    return [(round(i * deg, 6), round(k * deg, 6)) for i in range(index(south), index(north - 1e-9) + 1)
            for k in range(index(west), index(east - 1e-9) + 1)]  # fmt: skip


def osm_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (OP_QUERY_VERSION, lat, lon, deg))


def _check_overpass_answer(path: Path) -> None:
    """Raises when a downloaded Overpass answer is not complete JSON (an error page, or a 200 answer whose
    `remark` reports a runtime error such as a timeout - its data would be cut off)."""
    with open(path, "rb") as f:
        head = f.read(64).lstrip()
        f.seek(0, os.SEEK_END)
        f.seek(max(0, f.tell() - 4096))
        tail = f.read()
    if not head.startswith(b"{") or not tail.rstrip().endswith(b"}"):
        raise ValueError("not an Overpass JSON answer: %r" % head[:40])
    if b'"remark"' in tail and b"error" in tail:
        remark = tail[tail.index(b'"remark"') :][:300].decode("utf-8", "replace")
        raise ValueError("Overpass reported an error: %s" % remark)


def _fetch_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, operational_query(lat, lon, lat + deg, lon + deg))


def _fetch_answer(path: Path, query: str) -> None:
    tmp = path.with_name(path.name + ".check")
    _download(OVERPASS_URL, tmp, urllib.parse.urlencode({"data": query}).encode("utf-8"))
    try:
        _check_overpass_answer(tmp)
    except ValueError:
        tmp.unlink()
        raise
    tmp.replace(path)


def border_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (BORDER_QUERY_VERSION, lat, lon, deg))


def _fetch_border_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, border_query(lat, lon, lat + deg, lon + deg))


def places_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (PLACES_QUERY_VERSION, lat, lon, deg))


def _fetch_places_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, places_query(lat, lon, lat + deg, lon + deg))


def landuse_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (LANDUSE_QUERY_VERSION, lat, lon, deg))


def _fetch_landuse_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, landuse_query(lat, lon, lat + deg, lon + deg))


def roads_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (ROADS_QUERY_VERSION, lat, lon, deg))


def _fetch_roads_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, roads_query(lat, lon, lat + deg, lon + deg))


def _cached_tiles(cache: Path, south: float, west: float, north: float, east: float, offline: bool, deg: float,
                  path_of, fetch, what: str, pause_s: float = 0.0) -> List[Path]:  # fmt: skip
    """The cached tile files of the bbox, downloading missing ones one by one (each retried DOWNLOAD_RETRIES times
    after a pause that doubles each time, `pause_s` between two downloads); finished tiles are never fetched again,
    so a failed run continues where it stopped."""
    paths = []
    tiles = osm_tiles(south, west, north, east, deg)
    fetched = False
    for lat, lon in tiles:
        path = path_of(cache, lat, lon, deg)
        if not path.exists():
            name = "%s tile %.4f N %.4f E (%.4f deg) %s" % (what, lat, lon, deg, path)
            if offline:
                raise SystemExit("missing %s (run without --offline to download it)" % name)
            if fetched and pause_s > 0.0:
                time.sleep(pause_s)
            fetched = True
            for attempt in range(DOWNLOAD_RETRIES + 1):
                try:
                    started = time.time()
                    fetch(path, lat, lon, deg)
                    print("  %d/%d: %.1f MB in %.0f s" % (len(paths) + 1, len(tiles), path.stat().st_size / 1e6,
                          time.time() - started), file=sys.stderr)  # fmt: skip
                    break
                except (OSError, ValueError) as error:
                    if attempt == DOWNLOAD_RETRIES:
                        raise SystemExit("%s failed %d times: %s (re-run to continue)" % (name, attempt + 1, error))
                    pause = RETRY_PAUSE_S * 2**attempt  # 60, 120, 240 s: the public server's 502 / 429 last minutes
                    print("%s failed (%s), retrying in %.0f s" % (name, error, pause), file=sys.stderr)
                    time.sleep(pause)
        paths.append(path)
    return paths


def osm_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                   deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached land-cover OSM tiles of the bbox (see `_cached_tiles`)."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, osm_tile_path, _fetch_tile, "OSM")


def border_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                      deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached borders-only tiles of the bbox (TASK-113), same tiling as `osm_tile_paths`; the land-cover tiles
    are never touched."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, border_tile_path, _fetch_border_tile,
                         "OSM border")  # fmt: skip


def places_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                      deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached place-node tiles of the bbox (TASK-112), same tiling as `osm_tile_paths`."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, places_tile_path, _fetch_places_tile,
                         "OSM places")  # fmt: skip


def landuse_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                       deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached land-use tiles of the tactical layer (`landuse_query`: farmland and grass), same tiling as
    `osm_tile_paths`, LANDUSE_PAUSE_S between two downloads."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, landuse_tile_path, _fetch_landuse_tile,
                         "OSM land-use", LANDUSE_PAUSE_S)  # fmt: skip


def roads_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                     deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached road tiles of the tactical layer (`roads_query`), same tiling as `osm_tile_paths`, ROADS_PAUSE_S
    between two downloads."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, roads_tile_path, _fetch_roads_tile,
                         "OSM roads", ROADS_PAUSE_S)  # fmt: skip


def map_rail(layout: HexLayout, zone: int, sources: Sequence[object], water: Sequence[Tuple[int, int]]) -> dict:
    """The railways of the map (TASK-219a, `import_map_rail.build`) from rail tile answers (`rail.rail_query`): the
    per-hex link masks and style bytes (water hexes keep none), and the station / halt / crossing points. A way or
    node that appears in several tiles counts once."""
    ways: Dict[int, tuple] = {}
    points: Dict[int, tuple] = {}
    for source in sources:
        data = _load_osm(source)
        for way_id, tags, line in rail.osm_rail_ways(data):
            ways[way_id] = (way_id, tags, [to_utm(lat, lon, zone) for lat, lon in line])
        for node_id, kind, name, lat, lon in rail.osm_rail_points(data):
            points[node_id] = (node_id, kind, name, *to_utm(lat, lon, zone))
        del data
    return rail.build(layout, list(ways.values()), list(points.values()),
                      lambda line: line_links(layout, line, LINE_STEP_M),
                      lambda links: store_links(layout, links, water))  # fmt: skip


def map_rail_lines(layout: HexLayout, zone: int, sources: Sequence[object]) -> dict:
    """The railway lines of the map (TASK-305, `import_map_rail_lines.RailCollector`) from the same tile answers as
    `map_rail`: runs in metres, x east and z south of tile (0, 0)'s centre, cut to the map."""
    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return (e - layout.origin_e, layout.origin_n - n)

    collector = rail_lines.RailCollector(project)
    for source in sources:
        collector.add(_load_osm(source))
    return collector.build(chunk_rect(layout, 0, 0, layout.width, layout.height))


def layer_layout(index: str) -> Tuple[HexLayout, int, Tuple[float, float, float, float], int]:
    """(layout, UTM zone, bbox south / west / north / east, hexes per chunk side) of a tactical layer from the text of its `layer.tres`."""
    def field(name: str) -> str:
        found = re.search(r"^%s = (.*)$" % name, index, re.M)
        if not found:
            raise SystemExit("layer.tres has no '%s'" % name)
        return found.group(1)

    layout = HexLayout(int(field("width")), int(field("height")), float(field("hex_spacing_m")),
                       float(field("origin_easting")), float(field("origin_northing")))  # fmt: skip
    west, south, east, north = [float(v) for v in field("bbox_wgs84").split("(")[1].rstrip(")").split(",")]
    return layout, int(re.sub(r"\D", "", field("crs"))[-2:]), (south, west, north, east), int(field("chunk_size"))


def write_rail_lines(folder: Path, cache: Path, offline: bool, deg: float = OSM_TILE_DEG) -> int:
    """`--rail-lines-only`: the railway lines of the existing layer in `folder`, one `rails_<cx>_<cy>.tres`
    (RailGeometry) per chunk with railways, for tools/layer_to_res.sh to put into the chunks. Nothing else of the layer
    is read or made. Returns the number of files."""
    layout, zone, bbox, side = layer_layout((folder / "layer.tres").read_text(encoding="utf-8"))
    features = map_rail_lines(layout, zone, rail_tile_paths(cache, *bbox, offline, deg))
    print(rail_lines.line_stats(features))
    for old in folder.glob("rails_*.tres"):
        old.unlink()
    count = 0
    for cy in range(0, layout.height, side):
        for cx in range(0, layout.width, side):
            mine = roads.chunk_features(features, chunk_rect(
                layout, cx, cy, min(side, layout.width - cx), min(side, layout.height - cy)))  # fmt: skip
            if roads.has_features(mine):
                path = folder / ("rails_%d_%d.tres" % (cx // side, cy // side))
                with open(path, "w", encoding="utf-8", newline="\n") as out:
                    out.write(rail_lines.resource_text(mine))
                count += 1
    return count


def layer_grid(index: str, dump: Path) -> "town.Grid":
    """The town ground's grid of a layer: its land-cover raster in the layer frame."""
    layout = layer_layout(index)[0]

    def field(name: str) -> float:
        return float(re.search(r"^%s = (.*)$" % name, index, re.M).group(1))

    cell = field("land_cover_cell_m")
    if cell != town.COVER_M:
        raise SystemExit("town ground needs a land cover of %g m cells, not %g m" % (town.COVER_M, cell))
    return town.Grid(field("land_cover_origin_easting") - cell / 2 - layout.origin_e,
                     layout.origin_n - field("land_cover_origin_northing") - cell / 2,
                     int(field("land_cover_width")), int(field("land_cover_height")), town.read_dump(dump))  # fmt: skip


def dump_layer(folder: Path, out: Path) -> None:
    script = Path(__file__).resolve().parent / "layer_dump.sh"
    if subprocess.run([str(script), str(folder), str(out)]).returncode != 0:
        raise SystemExit("could not read the chunks of %s" % folder)


def town_tile_paths(cache: Path, south: float, west: float, north: float, east: float,
                    deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached town area tiles of the bbox; they are only ever made by `tools/osm_pbf.py areas`."""
    paths = [town.tile_path(cache, lat, lon, deg) for lat, lon in osm_tiles(south, west, north, east, deg)]
    for path in paths:
        if not path.exists():
            raise SystemExit("missing town area tile %s (make it with tools/osm_pbf.py areas)" % path)
    return paths


def write_town_ground(folder: Path, cache: Path, dump: Path, deg: float = OSM_TILE_DEG, jobs: int = 1) -> int:
    """`--town-ground-only`: the town ground of the existing layer in `folder`, one `town_<cx>_<cy>.tres` (TownData)
    per chunk, for tools/layer_to_res.sh to put into the chunks. Returns the number of files."""
    index = (folder / "layer.tres").read_text(encoding="utf-8")
    layout, zone, bbox, side = layer_layout(index)
    sources = town_tile_paths(cache, *bbox, deg)

    def project(lat: float, lon: float) -> Tuple[float, float]:
        e, n = to_utm(lat, lon, zone)
        return e - layout.origin_e, n - layout.origin_n

    def rect(key: Tuple[int, int]) -> Tuple[float, float, float, float]:
        cx, cy = key[0] * side, key[1] * side
        return chunk_rect(layout, cx, cy, min(side, layout.width - cx), min(side, layout.height - cy))

    def write(key: Tuple[int, int], text: str) -> None:
        with open(folder / ("town_%d_%d.tres" % key), "w", encoding="utf-8", newline="\n") as out:
            out.write(text)

    grid = layer_grid(index, dump)
    for old in folder.glob("town_*.tres"):
        old.unlink()
    stats = town.bake(grid, dump, sources, project, rect, town.read_rules(), jobs, write)
    print(town.stats_text(stats, town.road_way_ids(dump, list(grid.chunks))))
    return stats["chunks"]


def rail_tile_path(cache: Path, lat: float, lon: float, deg: float) -> Path:
    return cache / "osm" / ("%s_%.4f_%.4f_%.4f.json" % (rail.QUERY_VERSION, lat, lon, deg))


def _fetch_rail_tile(path: Path, lat: float, lon: float, deg: float) -> None:
    _fetch_answer(path, rail.rail_query(lat, lon, lat + deg, lon + deg))


def rail_tile_paths(cache: Path, south: float, west: float, north: float, east: float, offline: bool,
                    deg: float = OSM_TILE_DEG) -> List[Path]:  # fmt: skip
    """The cached rail tiles (`rail.rail_query`) of the bbox, same tiling as `osm_tile_paths`."""
    return _cached_tiles(cache, south, west, north, east, offline, deg, rail_tile_path, _fetch_rail_tile,
                         "OSM railways", rail.PAUSE_S)  # fmt: skip


def parse_countries(values: Sequence[str]) -> List[Tuple[str, float, float]]:
    """`ISO:lat,lon[,ISO:lat,lon...]` (the option is repeatable) -> [(ISO, lat, lon)] in the given order."""
    result = []
    for value in values:
        tokens = [t.strip() for t in value.split(",") if t.strip()]
        k = 0
        while k < len(tokens):
            if ":" not in tokens[k] or k + 1 >= len(tokens):
                raise ValueError("--countries expects ISO:lat,lon, got %r" % value)
            iso, lat = tokens[k].split(":", 1)
            try:
                result.append((iso, float(lat), float(tokens[k + 1])))
            except ValueError:
                raise ValueError("--countries expects ISO:lat,lon, got %r" % value)
            k += 2
    for iso, _, _ in result:
        if len(iso) != 2 or not iso.isalpha() or not iso.isupper():
            raise ValueError("country code %r is not two upper-case letters" % iso)
    if len({iso for iso, _, _ in result}) != len(result):
        raise ValueError("duplicate country code in --countries")
    return result


def _countries_on_map(countries: Sequence[Tuple[str, float, float]], layout: HexLayout, zone: int) -> bool:
    min_e, min_n, max_e, max_n = layout.bounds()
    for _, lat, lon in countries:
        e, n = to_utm(lat, lon, zone)
        if min_e <= e <= max_e and min_n <= n <= max_n:
            return True
    return False


def _pair(text: str, sep: str, kind: type) -> Tuple:
    parts = text.split(sep)
    if len(parts) != 2:
        raise argparse.ArgumentTypeError("expected two values separated by '%s': %s" % (sep, text))
    return kind(parts[0]), kind(parts[1])


def run(argv: Sequence[str]) -> Path:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("bbox", nargs="?", help="min_lon,min_lat,max_lon,max_lat (WGS84 degrees)")
    parser.add_argument("--profile", choices=sorted(PROFILES), default="tactical",
                        help="map scale: tactical (250 m hexes) or operational (5 km hexes, TASK-092a)")  # fmt: skip
    parser.add_argument("--center", help="lat,lon of the map centre (default: the bbox centre)")
    parser.add_argument("--size", help="columns x rows, e.g. 30x24 (default: from the bbox extent)")
    parser.add_argument("--hex", type=float, help="metres between neighbouring hex centres (250 / 5000)")
    parser.add_argument("--sample", type=float, help="metres between lattice sample points (25 / 250)")
    parser.add_argument("--name", required=True, help="map id (data/maps/<id>.tres)")
    parser.add_argument("--display-name", default="", help="name shown to the player (default: the id)")
    parser.add_argument("--out", required=True)
    parser.add_argument("--cache", default=str(DEFAULT_CACHE))
    parser.add_argument("--offline", action="store_true", help="never download; fail on a missing cache file")
    parser.add_argument("--dem", action="append", default=[],
                        help="glo30 / glo90 (the cached Copernicus DEM, default per profile), or a DEM GeoTIFF "
                             "instead of the cache (repeatable)")  # fmt: skip
    parser.add_argument("--osm", help="Overpass JSON instead of the cache")
    parser.add_argument("--tile-deg", type=float, default=OSM_TILE_DEG, help="OSM tile size in degrees (operational)")
    parser.add_argument("--sea-seed", action="append", default=[],
                        help="lat,lon of a sea point; the sea is filled from it up to the coastline (repeatable; "
                             "operational default: %s)" % "; ".join("%.2f,%.2f" % s for s in OP_SEA_SEEDS))  # fmt: skip
    parser.add_argument("--hills-relief", type=float, help="metres of in-hex relief that make HILLS (15 / 35)")
    parser.add_argument("--canopy", type=float, default=15.0, help="metres a mostly forested hex's DSM is lowered")
    parser.add_argument("--exaggeration", type=float, default=1.5, help="vertical exaggeration of the 3D relief")
    parser.add_argument("--urban-share", type=float, help="built-up share of a hex for URBAN (0.20 / 0.15)")
    parser.add_argument("--marsh-share", type=float, default=MARSH_SHARE, help="wetland share of a hex for MARSH")
    parser.add_argument("--water-share", type=float, default=OP_WATER_SHARE, help="water share for WATER (operational)")
    parser.add_argument("--forest-share", type=float, default=OP_FOREST_SHARE,
                        help="forest share for FOREST (operational)")  # fmt: skip
    parser.add_argument("--countries", action="append", default=[],
                        help="ISO:lat,lon[,ISO:lat,lon...] - the countries to assign to the hexes, each with a seed "
                             "point inside it (repeatable; operational default: %s; tactical maps have none)"
                             % ",".join("%s:%.2f,%.2f" % c for c in OP_COUNTRIES))  # fmt: skip
    parser.add_argument("--relief-z", type=float, default=RELIEF_Z,
                        help="vertical exaggeration of the relief layer's hillshade (operational, TASK-126)")  # fmt: skip
    parser.add_argument("--relief-step", type=int, default=RELIEF_STEP,
                        help="lattice points per relief pixel (operational, TASK-126; 2 = 500 m)")  # fmt: skip
    parser.add_argument("--cover-cell", type=float,
                        help="metres of a land-cover raster cell (tactical / layer, TASK-108g; default %.0f, "
                             "0 = no raster)" % COVER_CELL_M)  # fmt: skip
    parser.add_argument("--colour", action="store_true",
                        help="add the Sentinel-2 colour layer (tactical / layer, TASK-192a, ADR 0031)")
    parser.add_argument("--colour-cell", type=float,
                        help="metres of a colour pixel (default %.0f tactical, %.0f layer)" % (
                            colour.COLOUR_CELL_TACTICAL_M, colour.COLOUR_CELL_LAYER_M))  # fmt: skip
    parser.add_argument("--colour-quality", type=int, default=colour.COLOUR_QUALITY, help="JPEG quality (1-100)")
    parser.add_argument("--s2-manifest", help="Sentinel-2 scene manifest instead of the cache (band files next to it)")
    parser.add_argument("--parcels", action="store_true",
                        help="add the real field parcel polygons (tactical only, TASK-215a, ADR 0032)")
    parser.add_argument("--parcel-osm", help="Overpass JSON of the parcel splitters instead of the cache")
    parser.add_argument("--trees", action="store_true",
                        help="add the real trees, tree rows, orchards and farmyards (tactical only, TASK-199a)")
    parser.add_argument("--tree-osm", help="Overpass JSON of the tree features instead of the cache")
    parser.add_argument("--water", action="store_true",
                        help="add the real water geometry: river reaches, water polygons, bridges, fords (TASK-223b)")
    parser.add_argument("--railways", action="store_true",
                        help="add the railways: per-hex rail links and style, station / halt / crossing points "
                             "(tactical and layer profiles, TASK-219a; own tiles ra1_*.json)")
    parser.add_argument("--buildings", action="store_true",
                        help="add the real building footprints and tags per chunk (layer only, TASK-193, ADR 0043)")
    parser.add_argument("--buildings-png", help="with --buildings: also write a debug PNG of the built-up area")
    parser.add_argument("--rail-lines-only", action="store_true",
                        help="only the railway lines (TASK-305) of the existing layer folder --out, as rails_*.tres that "
                             "tools/layer_to_res.sh puts into its chunks; everything else of the layer stays as it is")
    parser.add_argument("--town-ground-only", action="store_true",
                        help="only the town ground (TASK-274a, ADR 0048) of the existing layer folder --out, as "
                             "town_*.tres that tools/layer_to_res.sh puts into its chunks")  # fmt: skip
    parser.add_argument("--town-ground-png", help="draw the town ground of the layer folder --out around --center "
                                                  "(lat,lon), --size metres wide x high, e.g. 4000x4000")  # fmt: skip
    parser.add_argument("--layer-dump", help="with --town-ground-*: the chunks as tools/layer_dump.sh wrote them")
    parser.add_argument("--jobs", type=int, default=max(1, os.cpu_count() or 1),
                        help="worker processes of --town-ground-only (the output does not depend on it)")
    args = parser.parse_args(argv)
    profile = PROFILES[args.profile]
    if args.town_ground_only or args.town_ground_png:
        if profile is not LAYER:
            parser.error("--town-ground-only and --town-ground-png need --profile=layer")
        folder = Path(args.out)
        with tempfile.TemporaryDirectory() as made:
            dump = Path(args.layer_dump or made)
            if not args.layer_dump:
                dump_layer(folder, dump)
            if args.town_ground_only:
                count = write_town_ground(folder, Path(os.path.expanduser(args.cache)), dump, args.tile_deg, args.jobs)
                print("Wrote %d town_*.tres; now run tools/layer_to_res.sh %s" % (count, args.out))
            if args.town_ground_png:
                if not (args.center and args.size):
                    parser.error("--town-ground-png needs --center=<lat,lon> and --size=<metres>x<metres>")
                index = (folder / "layer.tres").read_text(encoding="utf-8")
                layout, zone = layer_layout(index)[:2]
                e, n = to_utm(*_pair(args.center, ",", float), zone)
                size = _pair(args.size.lower(), "x", int)
                picture = town.picture(layer_grid(index, dump), dump, folder, e - layout.origin_e, layout.origin_n - n, *size)
                Path(args.town_ground_png).parent.mkdir(parents=True, exist_ok=True)
                Path(args.town_ground_png).write_bytes(picture)
                print("Town ground picture: %s" % args.town_ground_png)
        return folder
    if args.rail_lines_only:
        if profile is not LAYER:
            parser.error("--rail-lines-only needs --profile=layer")
        count = write_rail_lines(Path(args.out), Path(os.path.expanduser(args.cache)), args.offline, args.tile_deg)
        print("Wrote %d rails_*.tres; now run tools/layer_to_res.sh %s" % (count, args.out))
        return Path(args.out)
    if args.buildings and profile is not LAYER:
        parser.error("--buildings needs --profile=layer")
    if args.colour and profile is OPERATIONAL:
        parser.error("--colour needs --profile=tactical or layer")
    if args.railways and profile is OPERATIONAL:
        parser.error("--railways needs --profile=tactical or layer")
    if args.parcels and profile is not TACTICAL:
        parser.error("--parcels needs --profile=tactical")
    if args.trees and profile is not TACTICAL:
        parser.error("--trees needs --profile=tactical")
    try:
        countries = parse_countries(args.countries)
    except ValueError as error:
        parser.error(str(error))
    if countries and profile is not OPERATIONAL:
        parser.error("--countries needs --profile=operational")
    hex_m = args.hex if args.hex is not None else profile.hex_m
    dem_kind = profile.dem
    dem_files = []
    for value in args.dem:
        if value in DEM_URLS:
            dem_kind = value
        else:
            dem_files.append(Path(value))
    bbox = tuple(float(v) for v in args.bbox.split(",")) if args.bbox else None
    if bbox is not None and len(bbox) != 4:
        parser.error("bbox needs four numbers")
    if args.center:
        lat, lon = _pair(args.center, ",", float)
    elif bbox:
        lat, lon = (bbox[1] + bbox[3]) / 2.0, (bbox[0] + bbox[2]) / 2.0
    else:
        parser.error("give a bbox or --center")
    zone = utm_zone(lon)
    centre_e, centre_n = to_utm(lat, lon, zone)
    if args.size:
        width, height = _pair(args.size.lower(), "x", int)
    elif bbox:
        w_e, s_n = to_utm(bbox[1], bbox[0], zone)
        e_e, n_n = to_utm(bbox[3], bbox[2], zone)
        width = max(1, int(round((e_e - w_e) / hex_m)))
        height = max(1, int(round((n_n - s_n) / (hex_m * SQRT3 / 2.0))))
    else:
        parser.error("give --size with --center")
    if width < 1 or height < 1:
        parser.error("size must be positive")
    layout = HexLayout.centred(width, height, hex_m, centre_e, centre_n)
    min_e, min_n, max_e, max_n = layout.bounds()
    corners = [from_utm(e, n, zone) for e in (min_e, max_e) for n in (min_n, max_n)]
    map_bbox = (min(c[1] for c in corners), min(c[0] for c in corners),
                max(c[1] for c in corners), max(c[0] for c in corners))  # fmt: skip
    min_e, min_n, max_e, max_n = layout.bounds(OSM_MARGIN_M)
    corners = [from_utm(e, n, zone) for e in (min_e, max_e) for n in (min_n, max_n)]
    south = round(min(c[0] for c in corners), 5)
    west = round(min(c[1] for c in corners), 5)
    north = round(max(c[0] for c in corners), 5)
    east = round(max(c[1] for c in corners), 5)
    cache = Path(os.path.expanduser(args.cache))
    started = time.time()
    dem_files = dem_files or dem_paths(cache, south, west, north, east, args.offline, dem_kind)
    osm: object
    landuse_files: List[Path] = []
    road_files: List[Path] = []
    if args.osm:
        osm = Path(args.osm)
    elif profile.tiled:
        osm = osm_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
        if profile is LAYER:
            landuse_files = landuse_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
            road_files = roads_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
    else:
        osm = osm_path(cache, south, west, north, east, args.offline)
    rail_files: List[Path] = []
    if args.railways:
        rail_files = rail_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
    building_files: List[Path] = []
    if args.buildings:
        building_files = buildings_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
    border_files = None
    if profile.tiled and not args.osm and (countries or (profile is OPERATIONAL and _countries_on_map(
            OP_COUNTRIES, layout, zone))):  # fmt: skip
        border_files = border_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
    place_files = None
    if profile is OPERATIONAL and not args.osm:
        place_files = places_tile_paths(cache, south, west, north, east, args.offline, args.tile_deg)
    parcel_osm = None
    if args.parcels:
        parcel_osm = Path(args.parcel_osm) if args.parcel_osm else parcels.parcel_osm_path(
            cache, south, west, north, east, args.offline, _fetch_answer)  # fmt: skip
    tree_osm = None
    if args.trees:
        tree_osm = Path(args.tree_osm) if args.tree_osm else trees.tree_osm_path(
            cache, south, west, north, east, args.offline, _fetch_answer)  # fmt: skip
    downloaded = time.time()
    settings = Settings(profile, args.sample, args.hills_relief, args.canopy, args.exaggeration, args.water_share,
                        args.urban_share, args.forest_share, args.marsh_share,
                        [_pair(s, ",", float) for s in args.sea_seed],
                        OP_SEA_SEEDS if profile in (OPERATIONAL, LAYER) and not args.sea_seed else (),
                        countries, OP_COUNTRIES if profile is OPERATIONAL and not countries else (),
                        relief_z=args.relief_z, relief_step=args.relief_step, cover_m=args.cover_cell)  # fmt: skip
    out = Path(args.out)
    sources = SOURCES_GLO90 if dem_kind == "glo90" else SOURCES
    colour_input = None
    if args.colour:
        colour_input = colour_scenes(args, cache, map_bbox, zone)
    colour_cell = args.colour_cell or (colour.COLOUR_CELL_LAYER_M if profile is LAYER else colour.COLOUR_CELL_TACTICAL_M)
    if profile is LAYER:
        layer = build_layer(layout, zone, Dem(dem_files), osm, settings, landuse_files, rail_files)
        if colour_input:
            layer["colour"] = colour_raster(layout, zone, colour_cell, colour_input[1], colour_input[0], args.offline)
            layer["colour"]["quality"] = args.colour_quality
        if args.water:
            layer["water"] = map_water(layout, zone, osm, Dem(dem_files), water.SIMPLIFY_M, water.LAYER_MIN_AREA_M2)
            print(water.water_stats(layer["water"]))
        if layer.get("rail"):
            print(rail.rail_stats(layer["rail"]))
            layer["rail_lines"] = map_rail_lines(layout, zone, rail_files)
            print(rail_lines.line_stats(layer["rail_lines"]))
        layer["roads"] = map_roads(layout, zone, (osm if isinstance(osm, list) else [osm]) + road_files, profile,
                                   roads.LAYER_SIMPLIFY_M)  # fmt: skip
        print(roads.road_stats(layer["roads"]))
        if args.buildings:
            layer["buildings_by_chunk"] = map_buildings(layout, zone, building_files, Path(args.buildings_png)
                                                        if args.buildings_png else None)["by_chunk"]  # fmt: skip
        size = write_layer(out, args.name, args.display_name or args.name, layout, zone, layer, map_bbox, settings,
                           sources)  # fmt: skip
        counts = [layer["terrain"].count(code) for code in range(len(LAYER_TERRAIN_CODES))]
        print("Wrote %s: %dx%d hexes of %.0f m in chunks of %d, %s; %d hexes with roads, %d river hexes; %.2f MB; "
              "%d sea points; inputs %.0f s, import %.0f s" % (out, width, height, hex_m, LAYER_CHUNK, ", ".join(
                  "%s %d" % (k, counts[v]) for k, v in sorted(LAYER_TERRAIN_CODES.items())),
                  sum(1 for m in layer["road"] if m), sum(1 for m in layer["river"] if m), size / 1e6,
                  layer["sea_points"], downloaded - started, time.time() - downloaded))  # fmt: skip
        return out
    result = build_map(layout, zone, Dem(dem_files), osm, settings, border_files, place_files, rail_files)
    if result.get("rail"):
        print(rail.rail_stats(result["rail"]))
        result["rail_lines"] = map_rail_lines(layout, zone, rail_files)
        print(rail_lines.line_stats(result["rail_lines"]))
    if colour_input:
        raster = colour_raster(layout, zone, colour_cell, colour_input[1], colour_input[0], args.offline)
        raster["jpg"] = colour.jpeg_rgb(raster["width"], raster["height"],
                                        colour.interleave(raster["planes"], raster["width"], 0, 0, raster["width"],
                                                          raster["height"]), args.colour_quality)  # fmt: skip
        result["colour"] = raster
        print("Colour layer: %dx%d px of %.0f m from %s; %.2f MB" % (raster["width"], raster["height"], colour_cell,
              ", ".join(raster["scenes"]), len(raster["jpg"]) / 1e6))  # fmt: skip
    if parcel_osm is not None:
        result["parcels"] = map_parcels(layout, zone, _load_osm(osm), _load_osm(parcel_osm))
        print(parcels.parcel_stats(result["parcels"]))
    if tree_osm is not None:
        result["trees"] = map_trees(layout, zone, _load_osm(tree_osm))
        print(tree_stats(layout, result))
    if args.water:
        if profile is OPERATIONAL:
            result["water"] = map_water(layout, zone, osm, Dem(dem_files), water.OPERATIONAL_SIMPLIFY_M,
                                        water.OPERATIONAL_MIN_AREA_M2, water.OPERATIONAL_MIN_REACH_M)  # fmt: skip
        else:
            result["water"] = map_water(layout, zone, osm, Dem(dem_files))
        print(water.water_stats(result["water"]))
    # The operational theatre keeps no road geometry: nothing draws it there yet and it would triple
    # the theatre file (its size / load budget); battles cut their roads from the tactical layer.
    if profile is not OPERATIONAL:
        result["roads"] = map_roads(layout, zone, osm, profile, roads.SIMPLIFY_M)
        print(roads.road_stats(result["roads"]))
    write_tres(out, args.name, args.display_name or args.name, layout, zone, result, map_bbox, sources)
    counts: Dict[str, int] = {}
    for t in result["tiles"].values():
        counts[t["terrain"]] = counts.get(t["terrain"], 0) + 1
    road_hexes = sum(1 for t in result["tiles"].values() if t["road"])
    rivers = sum(1 for t in result["tiles"].values() if t["river"])
    print("Wrote %s: %dx%d hexes of %.0f m, %s; %d hexes with roads, %d river hexes" % (out, width, height,
          hex_m, ", ".join("%s %d" % (k, counts[k]) for k in sorted(counts)), road_hexes, rivers))  # fmt: skip
    if result["countries"]:
        owned = [sum(1 for t in result["tiles"].values() if t["country"] == k) for k in range(len(result["countries"]))]
        print("Countries: %s" % ", ".join("%s %d" % (iso, n) for iso, n in zip(result["countries"], owned)))
    if result.get("places"):
        ranks = [sum(1 for p in result["places"] if p["rank"] == k) for k in range(len(PLACE_RANKS))]
        print("Places: %d (%s)" % (len(result["places"]), ", ".join("%s %d" % (k, n) for k, n in zip(PLACE_RANKS, ranks))))
    if result.get("layers"):
        layers = result["layers"]
        print("Graphic layers: %dx%d px of %.0f m, water %d px; file %.2f MB" % (layers["width"], layers["height"],
              layers["pixel_m"], sum(layers[LAYER_WATER]), out.stat().st_size / 1e6))  # fmt: skip
    if profile is OPERATIONAL:
        print("Operational import: %d sea points filled; inputs %.0f s, import %.0f s" % (result["sea_points"],
              downloaded - started, time.time() - downloaded))  # fmt: skip
    return out


if __name__ == "__main__":
    run(sys.argv[1:])
