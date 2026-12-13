# ADR 0043: Real buildings from OpenStreetMap in the tactical layer chunks

- **Status**: accepted (2026-12-11; data source and size decided by the human the same day, see "Changes")
- **Date**: 2026-12-11
- **Task**: TASK-193 (consumers TASK-194 .. 198)

## Context

Villages and towns should later be drawn as they really are (TASK-194 .. 198), so the tactical layer (`data/maps/suwalki_tactical`, 121 chunks of 128 x 128 hexes over the whole Suwałki theatre, 1370 x 1288 hexes of 250 m, 63.7 MB of binary `.res` before this task) needs the real buildings: footprint, type, levels, height, material, roof shape / material / colour. Hexes stay mechanics only (ADR 0018, ADR 0028); buildings are appearance. The packed-chunk pattern exists: `WaterGeometry.packed` / `RoadGeometry.packed` (ADR 0034, TASK-202, TASK-223b/c) – zlib of int32 decimetre steps, the arrays not saved again in the binary `.res`.

## Research (Suwałki theatre)

**Source.** The tiles were first to come from Overpass (`buildings_query`, one per 0.5° tile, `out geom`). One count query got through (54.0–54.5 N, 22.5–23.0 E: 44 499 elements); the first tile download then got HTTP 502 three times and `overpass-api.de/api/status` answered *"Your queries are permanently banned from overpass-api.de"* (this machine had already fetched ~3.5 GB of op1 / lu1 / rd1 / bd1 / pl1 tiles from it). The human chose the **Geofabrik extracts** instead: `tools/osm_pbf.py` downloads the `.osm.pbf` of the regions that cover the theatre tiles (52.5–55.5 N, 20–26 E) into `<cache>/pbf/` (resumable) and writes the same `bu1_<lat>_<lon>_<deg>.json` tiles an Overpass `out geom` answer would give (every `building=*` / `building:part=*` way and relation and the `man_made=silo|storage_tank|tower|chimney|water_tower` nodes, ways and relations whose geometry box reaches the tile, only the tags the importer and the coverage count read), so the importer does not care where they came from. Its own stdlib PBF reader decodes zlib blobs, dense nodes, ways and relations in three passes per extract (relations → member ways; ways → the nodes they need as one sorted int64 array; nodes → int32 coordinates of only those), blobs in 4 worker processes, elements streamed into per-tile line files and merged at the end (each element once; the first extract wins).

| extract (Geofabrik, replication timestamp 2026-12-10T21:21:06Z) | MB | building ways in the extract |
|---|---|---|
| europe/poland/podlaskie | 78.2 | 716 064 |
| europe/poland/warminsko-mazurskie | 85.9 | 583 265 |
| europe/poland/mazowieckie | 303.6 | 2 606 801 |
| europe/lithuania | 224.9 | 1 977 377 |
| europe/belarus | 353.4 | 3 023 946 |
| russia/kaliningrad | 29.5 | 164 385 |

Latvia (south of 55.67 N) and kujawsko-pomorskie (east of 19.8 E) do not reach the tiles. **Cost**: 1.07 GB download (~9 min), conversion 10 min 14 s on 4 cores, 2.5 GB peak memory; the 72 `bu1_*` tiles are 1049 MB in the cache (whole extracts include Warsaw and Minsk, the tiles only what reaches them). Check: the Suwałki tile from the extracts has 44 591 elements against Overpass's 44 499 (a day of edits; the extract tiles take every element whose box reaches the tile).

**Tag coverage** (`python3 tools/import_map_buildings.py --coverage`; the 72 tiles, each element once, 3 400 762 elements):

| tag | elements | % |
|---|---|---|
| `building:levels` | 762 919 | 22.4 |
| `height` | 6 111 | 0.18 |
| `building:material` | 2 498 | 0.07 |
| `roof:shape` | 25 934 | 0.76 |
| `roof:material` | 3 017 | 0.09 |
| `roof:colour` / `roof:color` | 7 882 | 0.23 |
| `roof:material` or colour | 9 258 | 0.27 |
| `start_date` | 46 726 | 1.37 |

`building:part` only: 6 554. `man_made`: water_tower 4 195, storage_tank 2 717, tower 2 496, silo 2 103, chimney 1 285.

`building=*` top 20 (208 values): yes 2 432 254, house 286 317, outbuilding 172 184, detached 118 602, farm_auxiliary 109 279, residential 74 647, bungalow 34 224, apartments 33 441, shed 13 688, garage 13 679, greenhouse 11 040, industrial 9 725, retail 9 107, garages 8 431, construction 6 988, service 6 419, roof 3 997, warehouse 3 853, ruins 3 122, school 3 098. All of them are in the type table.

So OSM here is mostly footprints: 72 % are `building=yes`, levels are the only common tag (22 %, mostly Lithuania's cadastre import), roofs and materials are almost never tagged – defaulting (TASK-194 / 196) will decide the look of almost every building.

## Decision

1. **Storage: the layer chunks.** `TacticalChunk.buildings` is a `BuildingGeometry` sub-resource (null in old layers and in chunks without buildings; `TacticalChunk.problem()` checks it). A chunk loads only its own buildings. `tools/layer_to_res.sh` carries it into the binary `.res` (compared like roads and water before the `.tres` is removed); `TacticalLayer` loads `.res` first, `.tres` as fallback.
2. **One packed block per chunk** (`BuildingGeometry.packed`, magic `BGZ1`, zlib level 9): counts, int64 ids, six uint8 tag columns (type, flags, levels, material, roof shape, roof material), int32 height (dm), roof colour, ring counts, ring sizes, then x and z as int32 decimetres, **each the step from the point before it in the block** (one running sum: GDScript decodes it in one flat loop; chaining each ring to the previous ring's first point compressed the same within 0.3 % and needed a nested loop). Buildings are sorted by 512 m cell, then position, so the steps stay small. The `.res` holds only `packed`.
3. **Decoded on first read, not on load.** Setting `packed` only keeps the bytes; the first read of any array decodes them all. The first decode is thread-safe (a `Mutex`, double-checked on a flag set only after every array is filled; the ring index too), because TASK-194 reads off the main thread and the loaded chunk is shared; a block that does not decode leaves no buildings and `problem()` returns "packed buildings do not decode" (`TacticalLayer.buildings_chunk` then gives null). A chunk loaded for its hex planes, roads or water (every contact battle, `TheatreMargin`) does not pay for its buildings (timing test `test_a_chunk_s_buildings_load_and_decode_within_budget`; real numbers under "Size and load").
4. **Footprints** (`BuildingCollector`): closed ways, `type=multipolygon` relations (outer / inner member ways joined end to end, rings grouped even-odd, one footprint per outer with `part`), `man_made` nodes as points (one ring of one vertex, `FLAG_POINT`). Projected to the layer frame (x east, z south of tile (0, 0)'s centre), snapped to **0.1 m**, simplified (Douglas-Peucker 0.2 m, anchored on a corner). Dropped and counted: self-intersecting outer rings, outer rings under 4 m², degenerate and unclosed rings, other relation types; a bad or < 1 m² hole alone. Winding as parcels and water: outer counter-clockwise seen from above with north up, holes clockwise. A way tagged like the multipolygon it is the outer of is stored once (`duplicate`).
5. **Tags as ids** from one table, `data/map/building_tags.tres` (`BuildingTags`, `src/core/data/building_tags.gd`): types (`building` / `building:part`; the `man_made` value when `building` is missing or `yes`), materials, roof shapes, roof materials (each entry a canonical value plus aliases, `"wood|timber"`), named roof colours. **The importer parses this `.tres`** (`read_tag_tables`) instead of mirroring it, so the game and the importer cannot disagree; ids are append-only. Numbers: `levels` (whole, rounded), `height_dm`, `roof_colour` 0xRRGGBB (`#rgb`, `#rrggbb` or a named colour; a tagged black is 0x010101). **0 = untagged or unknown, always; raw strings are not kept.** `FLAG_PART` marks a `building:part`.
6. **Defaulting belongs to TASK-194 / TASK-196**: the importer keeps exactly what OSM says (an untagged house has levels, height, material and roof all 0); the renderer picks defaults by type, region and footprint.
7. **Chunk borders**: a building is stored in every chunk that holds the hex under one of its outer vertices or bounding-box corners, with the same stable id `osm_id * 1024 + kind * 256 + part` (kind 0 way, 1 relation, 2 node). `RegionBuildings.cut(layer, region, margin_m)` (the cut's frame, like `RegionWater` / `RegionRoads`) and `TacticalLayer.buildings_in(region, margin_m)` (the layer's frame, tests and tools) keep a building whose outer ring's bounds touch the area, once per id.
8. **Opt-in**: `tools/import_map.py --profile=layer --buildings` (`--buildings-png=<file>` writes a debug picture of the built-up area); without the flag the output is byte-identical (Python test against a plain import, all goldens unchanged). `--offline` fails naming a missing `bu1_*` tile. The importer reads one tile at a time and keeps each chunk's buildings as compact sorted byte records until the chunk is written, so the theatre fits in memory.
9. **Attribution**: Map data © OpenStreetMap contributors, ODbL 1.0, via the Geofabrik extracts; the footprints are a derivative database, available under the ODbL 1.0 as well (`data/maps/CREDITS`, with the rebuild commands).
10. **No size cap** (the human, 2026-12-11: a desktop game): the whole theatre is committed at full precision; no data is dropped or coarsened for size.

## Size and load

Suwałki theatre re-import (`--offline --colour --water --buildings`, PBF timestamp 2026-12-10T21:21:06Z):

- **2 507 367 buildings** stored (2 501 780 footprints, 5 587 `man_made` points, 4 723 parts, 711 with holes), 42 156 ha of footprints, 13 442 667 vertices; 1 824 245 (73 %) untagged `yes`. Dropped: outside the layer 891 710, small 1 741, duplicate 103, bow-tie 67, degenerate 65, other relation types 26, unclosed 4.
- **Size**: `data/maps/suwalki_tactical` 63 744 575 → 113 069 969 bytes (+49.3 MB, **19.7 bytes per building**; the text chunks 150.65 MB before `layer_to_res`). Packed block per chunk: median 336 KB, largest 2.36 MB (`chunk_10_2`, Kaunas, 107 303 buildings; then `chunk_7_2` 101 521, `chunk_5_9` 67 711). Every chunk is equal to the one before outside `buildings` (planes, cover, colour, roads, water compared).
- **Load**: a chunk `.res` loads in the same time as before (median 14.5 ms, mean 17.0 ms, both folders) – the block is only kept as bytes. **Decode** on first read: median 20 ms, densest chunk ~150 ms (Kaunas; GDScript loop, ~0.15–0.25 µs per vertex). A battle cut touches at most four chunks, so the worst cut pays ~0.6 s once, the typical one < 0.1 s; TASK-194 should decode off the main thread.
- **Import**: 64 min wall for the whole layer with colour and water (the building tiles ~12 min of it, its memory flat at the 3.3 GB the earlier passes leave; peak 4.6 GB); a second `--offline` run is byte-identical.

## Changes

- 2026-12-11: proposed with Overpass as the source and a +8 MB cap; the same day the human chose the Geofabrik extracts (Overpass banned the machine) and first raised the cap to ~+90 MB, then dropped it ("a desktop game, not a web one"): no size-driven reduction, sizes are only recorded. The options this ADR listed for the cap (varints with a coarser snap, committing only some chunks, thinning outside settlements) are not used.
- 2026-12-12 (TASK-195b, amendment): **footprint query and vegetation mask.** `BuildingFootprints` (`src/core/data/`, pure, 64 m cell index over one `BuildingGeometry`) answers `contains(point, margin)`, `overlaps_rect` / `in_rect` and `signed_distance` with exact distances (holes free beyond the margin, a `man_made` point a disc of its type's radius, 4 m untyped) – the query TASK-254 / TASK-263 / TASK-206 will use for placement and paths. The presentation's `BuildingMask` rasterises footprints + 1 m into 256 m bit tiles (0.5 m cells near, 2 m cells dilated by one far) on worker threads; every placing layer of the `true` preset drops an item whose position is blocked before its heavy work – the GPU layers through two camera-following window textures (`building_mask.gdshaderinc`, global uniforms, and the compute passes' bindings 16 / 17), the GDScript twins and CPU planners through `BuildingMask.blocks` (the active mask). A tile's buildings enter the mask on the worker that assembles their LOD tile, before it is drawn. Draped geometry (road ribbons, ground overlays, grid lines) adds `building_flatten_delta` – the near mesh's flattening move interpolated over its triangle from the raw vertex heights now kept in the flatten window's blue channel – so it lies on the flattened ground.
- 2026-12-13 (TASK-196b, amendment): **facade grammar in wall space.** Windows, doors / gates, plinths and weathering are procedural in the LOD0 fragment shader (`building_facade.gdshaderinc`), no geometry, atlas or per-building texture. CUSTOM0 already carries the anchor and phase, so the wall data goes to **CUSTOM1** (LOD0 meshes only, RGBA float: wall length, eaves, role × 64 + floors, style + 32 × wall id); the per style (type × era) grammar values are uniform arrays from `BuildingStyleData`'s `facade_*` / `weather_*` arrays. The wall roles (one door on the street-side wall, a gate on the long wall, blank barn gables) are decided on the planning workers (`BuildingFacadeLayout.wall_roles`); the street side is the direction to the nearest real road within 40 m (`BuildingStreets`, a 50 m cell index of the grid's `RoadGeometry` built once in `BuildingSet.make`). `BuildingFacadeLayout.SHADER_LAYOUT` is the shader's layout block as text; a test evaluates it line by line with `Expression` and compares it with the GDScript twin.
