# TASK-193: Buildings from OpenStreetMap – import into the tactical layer chunks

- **Status**: done
- **Layers**: tools (`tools/import_map.py`, new `tools/import_map_buildings.py`, `tools/layer_to_res.sh`) + core data (`TacticalChunk`, `TacticalLayer`, new `BuildingGeometry` and `RegionBuildings` in `src/core/data/`, building type / material / roof tables in `data/`)
- **Depends on**: –
- **Sections**: ADR 0018 (maps from real geography) and its "Tactical layer"; ADR 0034 (water: the packed-chunk pattern); ARCHITECTURE "Terrain"; read the notes of TASK-199a, TASK-202, TASK-223b / 223c; consumers TASK-194, TASK-195 (`buildings_in(rect)`), TASK-196, TASK-197, TASK-198
- **Model**: opus (byte-identical import, compact packed format, load time)
- **Tags**: battle-look

## Goal

The Suwałki tactical layer carries the real buildings of the area (footprint, type, levels, height, material, roof tags) in its chunks, so villages and towns can later be drawn as they really are (TASK-194 .. 198). Hexes stay mechanics only: buildings are appearance and independent of the hex terrain. No visual change in this task.

## Decisions (2026-12-11)

- **Storage**: the `TacticalLayer` chunks (binary `.res`, 128 x 128 tiles each; a chunk loads only its own buildings; the whole Suwałki theatre is covered). New field(s) in `TacticalChunk`, written by the importer and converted by `tools/layer_to_res.sh`. Not `ImportedMap` `.tres` (the old wording is dropped).
- **Size** (changed 2026-12-11 by the human; was a +8 MB cap): no size cap – a desktop game; the whole theatre is committed at full footprint precision (0.1 m snap, packed delta-coded and zlib-compressed like `WaterGeometry.packed`), no size-driven reduction. The real sizes are recorded in ADR 0043 and the notes. Load time still matters (lazy decode, chunk timing test).
- **Data source** (2026-12-11, the human): Geofabrik `.osm.pbf` extracts turned into the `bu1_*` tiles by `tools/osm_pbf.py` (overpass-api.de banned this machine); not Overpass.
- **Features**: all `building=*` ways and relations (including `building:part`) plus `man_made=silo|storage_tank|tower|chimney|water_tower` (footprints or points).
- **Tags** are stored as normalised enums and numbers: type id, levels, height in dm, material id, roof shape id, roof colour (0 = untagged). Raw OSM strings are not kept. The type / material / roof tables live in `data/` (rule 5: no constants in code). Defaulting of missing tags is TASK-194 / 196, not the importer: it keeps what OSM says.
- **Access**: `RegionBuildings` is a cut like `RegionRoads` / `RegionWater` (footprints in the frame of the cut), plus layer-level `buildings_in(rect)` for tests and tools.
- **[ASSUMPTION]** opt-in importer flag `--buildings`; without it the output is byte-identical and all existing goldens stay unchanged.
- **[ASSUMPTION]** a separate cache file per tile like the other layers (`bu1_<tile>.json`; `bd1_` are the border tiles); `--offline` fails naming a missing tile; the game never goes online.
- **[ASSUMPTION]** a building crossing a chunk border is stored in every chunk it touches, with a stable id (the OSM way / relation id, plus part index), so consumers dedupe.
- **[ASSUMPTION]** multipolygon holes (courtyards) are kept; self-intersecting rings and footprints under 4 m2 are dropped; winding is fixed (outer counter-clockwise, holes clockwise, north up, as the parcels and water).
- **[ASSUMPTION]** the ADR is the next free number (0043), written FIRST, with the research.

## Acceptance criteria (testable)

- [x] ADR 0043 written before the code, with: tag coverage counts on the Suwałki theatre (buildings total; with `building:levels`, `height`, `building:material`, `roof:shape`, `roof:material` / `roof:colour`, `start_date`; per `building=*` value top 20), query cost (tiles, seconds, MB; since 2026-12-11 the Geofabrik download and conversion), ODbL attribution, size per chunk and total, and the defaulting rule (belongs to TASK-194 / 196).
- [x] `tools/import_map.py --buildings` writes the buildings into the layer chunks; without the flag the output is byte-identical (existing goldens unchanged, test).
- [x] Re-import from the cache twice (`--offline`) gives byte-identical chunks (Python test on a fixture + manual check on Suwałki); `--offline` with a missing tile exits non-zero naming the tile (test).
- [x] Fixture test (`tools/test_import_map.py`, fixture in `tools/import_map_fixtures/`, re-made with `--make-fixtures`): a 10 x 8 m house way keeps 4 vertices and area 80 m2 (+- 0.5); a courtyard multipolygon keeps its hole; a clockwise way is stored counter-clockwise.
- [x] Fixture test: a bow-tie ring and a 3 m2 shed are dropped; a 4.0 m2 square is kept; a `building:part` is kept with its own tags; a point `man_made=chimney` is stored as a point with its height.
- [x] Fixture test: tags map to ids from the data table: `building=house`, `building:levels=2`, `height=7.5`, `building:material=brick`, `roof:shape=gabled`, `roof:colour=#aa3322` give type id of house, levels 2, height 75 dm, brick id, gabled id, that colour; an unknown value gives 0; an untagged building gives all 0.
- [x] Fixture test: a building straddling a chunk border appears in both chunks with the same id; `buildings_in(rect)` over both returns it once after the id dedupe.
- [x] Footprint coordinates are on the 0.1 m grid and the packed round trip (pack, unpack) is exact on 1000 random rings (GDScript test).
- [x] `TacticalChunk` gets the buildings field; old chunks without it load as before (`buildings` empty, `problem() == ""`); mismatched array sizes are rejected by `problem()` (test).
- [x] `RegionBuildings` for a cut (rect in tiles): footprints in the frame of the cut, count / total footprint area / first vertex / tag ids equal the golden fixture; `TacticalLayer.buildings_in(rect)` returns the same set for the same rect (tests).
- [x] `tools/layer_to_res.sh` carries the buildings through (binary `.res` read back equal to the text chunk, as for the other fields); `TacticalLayer` loads them from `.res` first, `.tres` as fallback.
- [x] Size (no cap since 2026-12-11): record `suwalki_tactical` before / after bytes and the per-building average; loading one chunk's buildings <= 20 ms (add to `tests/timing_tests.txt` if asserted).
- [x] Attribution in `data/maps/CREDITS` (OSM / ODbL for buildings, re-import command).
- [x] Stats in Implementation notes: building count by type (top 10), coverage of levels / height / material / roof shape / roof colour / `start_date` (counts and %), total footprint area (ha), points vs footprints, dropped counts (slivers, self-intersections), chunks with the most buildings, size.
- [x] No frame-suite gate: nothing is drawn by this task (data only).

## Playtest (for the human)

1. `tools/import_map.py ... --buildings --offline` reproduces the committed Suwałki chunks byte-identically.
2. A debug dump or overlay screenshot of the footprints over the Suwałki map shows the real villages and the town where they should be (Read by the agent, checked by the human).

## Player manual

None.

## Out of scope

- Drawing the buildings (TASK-194 .. 198); building mechanics (cover, destruction); operational maps; defaulting of missing tags (TASK-194 / 196).

## Implementation notes

**Data source.** overpass-api.de banned this machine after the first building tile (HTTP 502, then *"permanently banned"*); the human chose the Geofabrik extracts. `tools/osm_pbf.py` (stdlib PBF reader: zlib blobs, dense nodes, ways, relations; three passes per extract, 4 worker processes, memory bounded to the needed node ids) downloads podlaskie, warmińsko-mazurskie, mazowieckie, Lithuania, Belarus and Kaliningrad (1.07 GB, timestamp 2026-12-10T21:21:06Z) into `~/.cache/eastern-flank/maps/pbf/` and writes the 72 `bu1_*` tiles in the Overpass `out geom` shape (10 min 14 s, 2.5 GB peak, 1049 MB of tiles), so the importer is unchanged. Check: tile 54.0/22.5 has 44 591 elements against Overpass's 44 499.

Done:
- ADR [0043](../adr/0043-osm-buildings-in-layer-chunks.md) (accepted): source, cost, coverage and top 20 over the 72 tiles, format, tags, chunk rule, defaulting rule (TASK-194 / 196), ODbL, no size cap, real size and load numbers.
- `tools/import_map_buildings.py` (new): `read_tag_tables` (parses `data/map/building_tags.tres`, the one source of truth, also the game's `BuildingTags`), `building_tags`, footprint cleaning (`finish_polygon`: 0.1 m snap, Douglas-Peucker 0.2 m, bow-tie / < 4 m2 / degenerate dropped, holes kept, winding fixed), `BuildingCollector` (ways, multipolygons per outer, `man_made` points, dedupe across tiles and of a way tagged like its multipolygon), `pack_buildings` / `unpack_buildings` (`BGZ1`), compact sorted per-chunk byte records (`encode_record`) so the theatre streams one tile at a time, `inject`, `BuildingStats`, `coverage` (`--coverage <tiles>`).
- `tools/osm_pbf.py` (new, see above). `tools/import_map.py`: `--buildings` (layer only), `--buildings-png=<file>`, `map_buildings`, `BuildingOverlay`; without the flag the output is byte-identical (test).
- Core: `BuildingGeometry` (packed, decoded on the first read of an array, `pack()` in GDScript, `rings` / `outer_ring` / `anchor` / `bounds` / `footprint_area` / `problem()`), `BuildingTags`, `RegionBuildings` (`cut` in the cut's frame, `gather`), `TacticalChunk.buildings` + `problem()`, `TacticalLayer.buildings_chunk(key)` / `buildings_in(region, margin_m)`; `tools/layer_to_res_main.gd` compares `buildings` too.
- Tests: Python `BuildingFootprintTest`, `BuildingTagsTest`, `BuildingPackTest`, `BuildingLayerTest`, `OsmPbfTest` (a synthetic PBF through the reader to tiles to the collector); golden `tests/fixtures/maps/sample_building_layer/`; GDScript `tests/unit/test_building_geometry.gd` (13 tests; the timing one in `tests/timing_tests.txt`).
- Suwałki layer re-imported (`--offline --colour --water --buildings`, 64 min, 4.6 GB peak RSS – the building pass stays flat at the 3.3 GB the water / road passes leave), converted with `tools/layer_to_res.sh` (29 s). A second `--offline` run into a scratch folder gave byte-identical text chunks (all 121 + `layer.tres`). Every chunk equals the committed one before outside `buildings` (planes, cover, colour, roads, water, compared in Godot). Overlay `.screenshots/buildings_suwalki.png` (100 m pixels; not committed) Read: the large towns sit where Kaunas (with the Neman), Vilnius, Olsztyn, Grodno and Białystok are, smaller towns and a dense village grid between them, and the big forests (e.g. Augustów), the marshes and the Vistula Lagoon stay empty – to be checked by the human against a map.

Stats (Suwałki theatre layer, 1370 x 1288 hexes):
- **2 507 367 buildings**: 2 501 780 footprints, 5 587 `man_made` points, 4 723 `building:part`s, 711 with holes; 42 155.8 ha of footprints; 13 442 667 vertices.
- By type (top 10): untagged (`yes` / unknown) 1 824 245 (72.8 %), house 226 213, outbuilding 118 071, detached 63 740, residential 58 614, farm_auxiliary 55 664, apartments 29 460, bungalow 19 156, garage 11 945, greenhouse 10 360.
- Tagged: levels 496 389 (19.8 %), height 4 341 (0.2 %), material 1 965 (0.1 %), roof shape 22 750 (0.9 %), roof material 2 695 (0.1 %), roof colour 6 208 (0.2 %); `start_date` is not stored – over the 72 tiles 46 726 of 3 400 762 elements (1.4 %).
- Dropped: outside the layer 891 710, small (< 4 m2) 1 741, duplicate 103, self-intersecting 67, degenerate 65, other relation types 26, unclosed 4.
- Most buildings: chunk_10_2 107 303 (Kaunas), chunk_7_2 101 521, chunk_5_9 67 711, chunk_9_2 62 203, chunk_6_9 58 968.
- **Size**: `suwalki_tactical` 63 744 575 -> 113 069 969 bytes (+49.3 MB, 19.7 bytes per building); packed block per chunk median 336 KB, largest 2.36 MB.
- **Load**: chunk `.res` load time unchanged (median 14.5 ms, mean 17.0 ms before and after; the building bytes are only kept). Decode on the first read of an array: median 20 ms per chunk, densest chunk ~150 ms (Kaunas). The criterion's "<= 20 ms" holds for loading a chunk's buildings (the bytes) and for the median decode; the asserted timing test uses a 22 000-building rural chunk (load <= 20 ms, decode <= 60 ms). City chunks decode in up to ~150 ms, so TASK-194 should read them off the main thread (noted in ADR 0043).

Review fixes: the first decode of `BuildingGeometry` is guarded by a `Mutex` (test with four threads on one fresh block); a block that does not decode is a `problem()` ("packed buildings do not decode"); `RegionBuildings.gather` copies kept rings as slices and documents its cost; `layer_to_res_main.gd` `same` skips private fields.

Not done here: committing (coordinator); BACKLOG / Status untouched.
