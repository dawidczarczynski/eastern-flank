# TASK-223b: Water network (2/7): importer keeps real water geometry – polylines with flow direction, water polygons, bridges, fords, lake levels

- **Status**: done
- **Layers**: importer (`tools/import_map.py`, python tests) + data (theatre, tactical layer, battle map)
- **Depends on**: –
- **Sections**: ADR 0034 decisions 1, 2, 7; data/maps/CREDITS (re-import commands)
- **Model**: sonnet
- **Tags**: battle-look

## Goal

The game gets the real course, width and shape of every river and lake instead of hex-to-hex links, so nothing downstream has to guess.

## Acceptance criteria (testable)

- [x] Rivers: every `waterway` way (river / stream / canal / ditch ≥ named or ≥ 2 m) as a polyline in the map CRS, simplified (Douglas–Peucker 5 m), **vertex order = OSM way order (downstream)**; ways joined at shared nodes into reaches; `tunnel=*` / `culvert` parts dropped; attributes: class, name, `width` (parsed as TASK-216), `intermittent`.
- [x] Water polygons: `natural=water` (any `water=*`), `waterway=riverbank`, with inner rings (islands) kept; each with `ele` when tagged.
- [x] Width per river vertex: measured across the matching water polygon when one covers it (shortest chord through the vertex), else the tag, else the class default (stream 3, river 8, canal 10 m).
- [x] Lake level: OSM `ele`, else the 10th percentile of the DEM along the shore ring.
- [x] Bridges (`bridge=*` on roads and railways crossing water) and fords (`ford=*` nodes / ways) with position, length, road id.
- [x] Written into the theatre / tactical layer data in a compact form (per chunk for the layer); old `river_rows` / `river_width_rows` still written and readable.
- [x] Python tests: flow direction kept, a reversed way flipped only when the way is tagged as reversed (no height guessing), an island survives, widths from polygon vs tag vs class, same input twice → identical output.
- [x] Suwałki re-imported (theatre, `suwalki_tactical`, `suwalki`); counts of reaches, polygons, bridges, fords in the notes; `tools/check.sh --full` passes.

## Playtest (for the human)

None visible yet (data only); 223a's report must still run.

## Player manual

None.

## Out of scope

- Using the data in the game (223c onwards).

## Implementation notes

Importer: new module `tools/import_map_water.py` (`WaterCollector`) plus `--water` in `tools/import_map.py` (opt-in, any profile, so the golden fixtures stay byte-identical). It is a second pass over the **cached** OSM answers (`osm_*`, `op1_*`); no new Overpass query. Data: `WaterGeometry` (`src/core/data/water_geometry.gd`), sub-resource `water` of `ImportedMap` and of every `TacticalChunk`. `river_rows` / `river_width_rows` are untouched.

- **Reaches**: ways with `waterway=river|canal` always, `stream|ditch` only when named or width >= 2 m; `tunnel` / `culvert` dropped; Douglas-Peucker 5 m; ways joined at a node where exactly one ends and one starts (same class). A way is flipped **only** for `flow_direction=backward|reverse|reversed`; no height guessing. Names, `intermittent` flag, width per vertex with its source (polygon chord / tag / class default).
- **Polygons**: `natural=water`, `waterway=riverbank`, `landuse=reservoir`, closed ways and multipolygons with islands, outer rings counter-clockwise (water on the left of every edge), areas under 25 m2 dropped. Level from `ele`, else the DEM 10th percentile along the shore.
- **Bridges / fords**: `bridge=*` on roads and railways, kept only when they cross a reach or polygon; fords from ways and nodes. Position, length, OSM way id. The cached queries contain only major roads and railways, so minor-road bridges and fords are not there yet.
- **Layer**: per chunk, the *runs* of consecutive reach vertices whose segments touch the chunk, each with `reach_starts` (index of its first vertex in the whole reach), so neighbours share vertices and `merged_reach` rebuilds the reach exactly (no clipping artefacts). Polygons whole in every chunk their bbox touches; bridges and fords in the chunk of their hex.
- **Determinism**: everything keyed by OSM id and sorted; the same input twice gives identical output (Python test).

Counts (reaches / polygons / bridges / fords):
- `suwalki_theatre.tres`: 230 (7420 km) / 177 (1147 km2) / 186 / 138. **Scaled to the 5 km hexes** (deviation from "DP 5 m", needed for the 2.5 MB and 0.3 s budgets of `test_operational_map_layers`): rivers of 15 km and more, simplified to 250 m; lakes of 2 km2 and more. The first, full-detail import (3294 reaches, 49 445 polygons) made the file 21 MB and the load 3.5 s.
- `suwalki_tactical` (whole layer, chunks overlap): 3297 (14973 km, 5 m) / 11 465 (ponds under 0.5 ha dropped; 49 519 without the cut) / 813 / 140. The cut brought the contact-map budget back.
- `suwalki.tres`: all water at 5 m (min 25 m2); loads with `problem() == ""` (`tests/unit/test_water_geometry.gd`).

Op1 tiles hold only rivers, canals and major roads, so the theatre / layer have no streams. The layer is about 62 MB in total (63.65 MB written); 223c should measure the chunk load.

Tests: 235 Python tests (13 `WaterTest`, `WaterMapTest`, `WaterLayerTest`), `tests/unit/test_water_geometry.gd` (8, including the shipped data). Fixtures `sample_water_osm.json` and `tests/fixtures/maps/sample_water_map.tres`. Re-import commands in `data/maps/CREDITS`, `--water` in docs/TOOLS.md.
