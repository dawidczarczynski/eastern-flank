# TASK-274a: Real-scale look: Towns (1/6): town zones and ground classes baked into the map data

- **Status**: ready
- **Layers**: tooling (importer, OSM extract reader), core data (packed raster and polygons, rules in `.tres`); no presentation
- **Depends on**: –
- **Sections**: ADR 0043 (packed block, "Research", footprints), ADR 0028; ADR 0044 only its status; `tools/import_map.py` docstring; `data/maps/CREDITS` "suwalki_tactical"
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

The map data knows, for every 4 m of a town or village, what the ground is (setts, slabs, asphalt, gravel, lawn, rough grass, scrub, trodden path) and which town zone it lies in, so TASK-274e can draw it and TASK-274b, c, d and f can build on it. Nothing changes in the battle yet.

## Decisions (interview with the human, 2026-12-24)

- Ground classes are baked at import; villages get a light version; look only (no rule, AI or balance effect); six zones; import all town area polygons now; trodden ground only from OSM footpaths; split into 274a (data) and 274e (drawing).
- Cycle paths come only from OSM, so this import records which ways they are (needed by TASK-274b). Lamps, benches, stops, fences and power lines come from rules: nothing is imported for them.
- Earlier: the OSM polygon wins where there is one, the derived zone fills the rest; outwards less hard surface, mown → unmown → scrub; no bare earth between town buildings.

## Defaults **[ASSUMPTION]**

- **One bake for both battles**: it is stored in the theatre layer chunks (`data/maps/suwalki_tactical`); the Suwałki battle map reads it from there, as it already does for buildings (`RegionBuildings.for_imported`). `suwalki.tres` and the operational map stay byte-identical.
- **Format**: 4 m class cells (4 × 4 per land-cover cell) and 32 m zone cells, in sparse 256 m blocks: 64 × 64 class bytes + 8 × 8 zone bytes, blocks without town ground not stored, zlib per chunk like `BGZ1`. Each block is in exactly one chunk (the one that owns its north-west cover cell).
- **Classes** (append-only ids): 0 none (today's look), 1 setts, 2 slabs, 3 asphalt, 4 gravel, 5 lawn, 6 rough grass, 7 scrub ground, 8 trodden earth.
- **Zones**: 0 none, 1 old town / market square, 2 tenement inner city, 3 block estate, 4 detached houses, 5 outskirts, 6 wasteland, 7 village, 8 large village (a village of ≥ 30 ha built-up; same ground as 7, TASK-274b gives it a sidewalk).
- **Cycle paths**: a sorted list of OSM way ids per chunk, matched at runtime with `RoadGeometry.run_way_ids`, so the committed roads are not touched. A cycle path is `highway=cycleway`, or `path` / `footway` with `bicycle=designated`.
- **Settlements**: one row per settlement (kind, centre, built-up ha) in the chunk that holds its centre, for "one per village" rules.
- All numbers below live in `data/map/town_ground.tres` (`TownGroundRules`), parsed by the importer like `building_tags.tres`.

| Rule | Default |
|---|---|
| Built-up zone cell | half of it URBAN land cover, or a footprint within 32 m |
| Settlement | 8-connected built-up cells with ≥ 3 buildings or any URBAN cover; else no town ground |
| Town | holds a `place=city\|town` node; without any place node: ≥ 100 ha. Else village |
| Town reach | cells > 5 km (city) / 2.5 km (town) from the centre and nearer to a `place=village` node are village |
| Centre | the largest `place=square` polygon within 500 m of the place node, else the node, else the densest cell |
| Coverage | footprint share of the 160 m window around the cell |

Zone of a town cell, first match wins:

| Zone | Default rule |
|---|---|
| 1 old town | the centre square itself, or ≤ 250 m (city 400 m) from the centre with coverage ≥ 0.25 |
| 5 outskirts | ≥ half in industrial / railway / garages / allotments land use |
| 6 wasteland | brownfield / scrub / landfill polygon, or no building within 64 m |
| 3 block estate | ≥ half of the window's footprint area is blocks: type apartments, ≥ 4 levels, ≥ 12 m high, or untagged ≥ 400 m² in residential land use |
| 2 inner city | ≤ 700 m (city 1200 m) from the centre, coverage ≥ 0.20 |
| 4 detached houses | the rest |

Ground where no polygon lies (apron = within that distance of a footprint; the share is a hash per 16 m patch):

| Zone | Apron | Fill |
|---|---|---|
| 1 | – | setts |
| 2 | slabs 6 m | asphalt 60 %, lawn 40 % |
| 3 | slabs 4 m | lawn |
| 4 | slabs 2 m | lawn 80 %, rough grass 20 % |
| 5 | asphalt 8 m | rough grass 80 %, gravel 20 % |
| 6 | – | rough grass 60 %, scrub ground 40 % |
| 7, 8 | 8 m: gravel 20 %, trodden earth 15 %, else lawn | lawn |

Polygon classes: parking and garages asphalt; square and pedestrian area slabs (setts in zone 1); park, garden, grass, village green, recreation ground, playground, pitch, cemetery lawn; allotments, greenfield, brownfield, landfill rough grass; scrub scrub ground; construction gravel. A `surface` tag overrides the class. Residential, retail, commercial, industrial and railway areas only feed the zones.

## Acceptance criteria (testable)

Importer (Python tests in `tools/test_import_map.py`, synthetic extract and fixture layer):
- [ ] `tools/osm_pbf.py` writes area tiles `ta1_<lat>_<lon>_<deg>.json` from the Geofabrik extracts: every polygon kind above, `place` nodes, and `path` / `footway` / `cycleway` ways with `surface` and `bicycle`; the `bu1` tiles it makes are byte-identical to before. No Overpass request is made.
- [ ] `import_map.py --profile=layer --town-ground-only` adds the bake to the existing layer from its **committed** cover and buildings (a headless dump of the chunks; this machine no longer has the other OSM tiles) and the `ta1` tiles; `--offline` fails naming a missing tile.
- [ ] Two runs give byte-identical output; only integer hashes of position, never `GameState.rng`.
- [ ] After the re-import every other field of all 121 chunks equals the committed one.
- [ ] A fixture town gives each of zones 1–6 at a named cell; a tall-block cell is 3 and a small-house cell is 4 at the same distance from the centre.
- [ ] A `cycleway` and a `path` + `bicycle=designated` are in the cycle path list, a plain `footway` is not; the share of list ids missing from the committed roads is printed and recorded (the extract is newer than the roads).
- [ ] A fixture village has only zone 7 (only 8 from 30 ha), no slabs, setts or asphalt outside polygons, and gravel or trodden earth only within 8 m of a footprint or on an unpaved OSM footpath.
- [ ] The hard share (classes 1–4) falls strictly from zone 1 to 2 to 3 to 4, and is 0 in zone 6 without polygons.
- [ ] Overlapping polygons: the smallest wins, ties by lower OSM id; a polygon beats the zone fill; a `surface=grass` parking is lawn.
- [ ] Trodden earth in a town lies only on cells crossed by a `path` / `footway` with an unpaved `surface`, or a `path` without the tag.
- [ ] Forest, water, marsh, field and orchard cover gives class 0, except inside a town area polygon (allotments); forest and water always win. Cells under footprints take the ground around them; roads are not in the raster (drawn on top).
- [ ] No cell of a town settlement on open or URBAN cover has class 0.

Core data (GDScript tests in `tests/unit/`):
- [ ] `TacticalChunk` carries the packed raster, the cycle path ids, the settlement rows and the packed area polygons (every kind above with its own id, also the land-use areas that only feed zones; surface; rings simplified to 1 m); null in an old layer. Truncated data gives a `problem()` text and no ground, never a crash.
- [ ] `TownGround` (pure) answers class and zone at a world point for a layer cut and for the imported Suwałki map, equal within one cell for the same real place, and equal on both sides of a chunk border; 0 off the settlements and on maps without data.
- [ ] Loading a chunk does not decode the raster; the first read is thread-safe. Timing test: the Suwałki contact cut with its margin is read in ≤ 100 ms.
- [ ] Hex terrain, movement cost, defence and line of sight are unchanged (existing tests and goldens untouched).

Output for the human:
- [ ] `--town-ground-png=<file>` with a centre and size draws zones (left) and classes (right) with footprints and a legend; made for Suwałki town centre (4 × 4 km) and the village of the perf view `village` (2 × 2 km).
- [ ] Added disk size recorded in the ADR; estimate 20–60 MB. No cap, but above 120 MB stop and ask the human before committing.
- [ ] New ADR (next free number, 0048 today): format, zone rules, polygon precedence, source. `data/maps/CREDITS` gets the extract timestamp, counts and rebuild commands.

## Playtest (for the human)

1. Open the two debug images. Suwałki: do old town, tenements, estates, houses, outskirts and wasteland lie where you expect them? Village: grass yards with a few gravel or bare patches at the houses?
2. Start `suwalki_battle` and `contact_battle`: they look exactly as before.

## Player manual

None (map data only).

## Out of scope

- Any drawing (TASK-274e); kerbs, sidewalks, parking bays (TASK-274b); plants (TASK-274c); furniture (TASK-274d); fences and power lines (TASK-274f).
- Desire paths that are not in OSM; building categories of TASK-273.
- Re-importing roads, water, buildings or land cover.

## Implementation notes

_Filled in by the agent when done._
