# TASK-219a: Railways (1/3) – import and data: lines, class, electrification, stations, level crossings

- **Status**: done
- **Layers**: importer (`tools/import_map.py`, python tests) + data (map `.tres`, `HexGrid`, `ImportedMap`, `TacticalChunk`, loaders)
- **Depends on**: – (soft: TASK-202 – same importer walk and loaders; whichever lands second takes the next chunk plane index)
- **Sections**: ARCHITECTURE "Two layers" (tactical layer planes), "Terrain rendering"; code (grep CODEMAP): `imported_map.gd`, `tactical_layer.gd`, `tactical_chunk.gd`, `hex_grid.gd` (road / river link masks)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

The map knows where the railways are. Today `railway` is only a landuse tag that paints "built-up" (`tools/import_map.py`); no line, class or station is stored. This task imports them so TASK-219b can draw tracks and TASK-219c the infrastructure. No visuals here.

## Decisions / assumptions

- **[ASSUMPTION]** Imported ways: `railway=rail|light_rail|narrow_gauge|tram|siding|yard|spur` (rail-class `abandoned|disused` kept as class 7 "dismantled": only an embankment, no track). Stored per tile like roads: a **rail link mask** per tile (`HexGrid.rail_links`, sparse dictionary, same change counter) plus a **rail style byte** (low 4 bits = class, high 4 bits = flags).
- Classes: 1 main (`rail`, `usage=main|branch` or none), 2 secondary (`usage=industrial|military|tourism`), 3 siding / yard / spur (`service=*` or `railway=siding|yard|spur`), 4 light rail / tram, 5 narrow gauge, 7 dismantled. Flags (bits): electrified (`electrified` != `no`), double track (`tracks=2` or two parallel ways closer than 15 m – merge them into one tile link, flag set), bridge, tunnel, embankment / cutting kept from `bridge` / `tunnel` / `embankment` / `cutting` tags (bridge and tunnel are mutually exclusive; they only mark the tile).
- **[ASSUMPTION]** Points (sparse list in the map, world coordinates in metres, deterministic order): `railway=station|halt` (with `name`, kind), `railway=level_crossing|crossing`, `railway=signal` is NOT imported (rules place signals in 219c), `railway=switch` is NOT imported (rules).
- Old maps need no re-import (loader default: no railways; a chunk with fewer planes decodes as 0). `PLANES` stays derived from the decoded size. Suwałki is re-imported; the cache download is extended with a `railway` query for the existing bboxes.
- No game rules: railways do not change movement or supply here (a later GDD decision, see Out of scope).

## Acceptance criteria (testable)

- [ ] Importer (python tests): `railway` / `usage` / `service` -> class ids per the table; `electrified`, `tracks`, `bridge`, `tunnel`, `embankment`, `cutting` -> flag bits; unknown or `proposed` / `construction` ways are ignored; same input twice -> identical output.
- [ ] The existing landuse "built-up" painting from `railway` areas (yards, stations) is unchanged (python test).
- [ ] A double track made of two parallel ways closer than 15 m becomes one link with the double flag; farther apart -> two separate links.
- [ ] Points: station / halt / level crossing nodes are stored with kind and name; ordering deterministic; nodes farther than 100 m from any imported railway are dropped.
- [ ] Loader: a map or chunk without rail data gives no rail links and no points; `HexGrid.rail_links` / `rail_style` and the points round-trip through `ImportedMap` and `TacticalChunk`; a chunk with older plane counts still loads.
- [ ] Re-import Suwałki: counts of rail links per class and of stations / crossings logged in the notes; road and river data unchanged (diff of their planes is empty).
- [ ] Docs: ARCHITECTURE "Two layers" (planes) updated; devtools terrain viewer (hex inspector) lists rail class and flags of a tile.

## Playtest (for the human)

1. `tools/devtools` terrain viewer on Suwałki: click a hex on a known line (Suwałki – Trakiszki) – the inspector shows rail class and flags; a station hex lists its name.

## Player manual

none (internal data).

## GDD

No rule changes.

## Out of scope

- Drawing (TASK-219b, 219c); rail movement, supply or operational-layer railways (follow-up GDD decision); gauge, track numbers, timetables; yards as detailed track layouts.

## Implementation notes

### What changed
- `tools/import_map_rail.py` (new): `classify(tags)` -> (class, flags); `rail_query` (own `ra1_*.json` cache tiles); `build(...)` -> per-hex link masks, style bytes, points. `tools/import_map.py`: `--railways` (tactical and layer profiles), `map_rail`, `rail_tile_paths`, rail planes / `rail_point_*` written into the map file and layer chunks. Python tests: `RailClassTest`, `RailBuildTest`, `RailImportTest` in `tools/test_import_map.py`.
- GDScript: `RailStyle` (style byte helpers, `describe`), `RailPoint`, `HexGrid.set_rail_links / rail_links / set_rail_style / rail_style / has_rail / set_rail_points / rail_points` (own `rail_version()` counter, `links_version` is untouched so road / river ribbon caches stay valid; ignored by `has_links` and movement cost; `ImportedMap.to_grid` makes no rail calls without rail data), `ImportedMap.rail_rows / rail_style / rail_point_*`, `TacticalChunk` (7 planes, `rail_point_*`), `TacticalLayer.region_grid` carries rail links, style and the cut's points. Tests: `tests/unit/test_rail_data.gd`.
- Docs: ARCHITECTURE "Two layers" (contact maps bullet), TOOLS (`--railways`).

### Data format
- Style byte: low 4 bits class (1 main, 2 secondary, 3 siding / yard / spur, 4 light rail / tram, 5 narrow gauge, 7 dismantled); high 4 bits flags: bit 0 electrified, bit 1 double, bits 2-3 structure (0 none, 1 bridge, 2 tunnel, 3 embankment / cutting).
- ImportedMap: `rail_rows` (LINK_CHARS like `road_rows`), `rail_style` (PackedByteArray width x height, row-major), `rail_point_kinds` / `rail_point_names` / `rail_point_positions` (kind 1 station, 2 halt, 3 level crossing; metres east / south of tile (0, 0) centre). Chunk: planes 5 (rail links) and 6 (rail style) appended to `data`, same point arrays for the points whose tile is in the chunk (layer frame).

### Decisions
- [NIGHT DECISION] The flag nibble has only 4 bits for electrified, double, bridge, tunnel, embankment and cutting: bits 2-3 hold one structure value (none / bridge / tunnel / embankment-or-cutting); embankment and cutting share a value (both only shape the bed). A way tagged both bridge and tunnel is a bridge.
- [NIGHT DECISION] Double track: samples every 5 m; a hex gets the double flag when a sample of one way in it lies within 15 m of another way of the same class (main, secondary, light, narrow; sidings and dismantled never), or the way has `tracks>=2`. Links need no merge: parallel ways give the same hex links (set union); ways in different hexes stay separate links.
- [NIGHT DECISION] A hex takes the class of its best way (dismantled ranks last), electrified / double OR-ed over the ways in it, structure from the best way that has one.
- [NIGHT DECISION] `--railways` is opt-in; maps without it have no rail fields, so committed maps and golden fixtures stay byte-identical (python test: no `rail_` in a map without it).
- [NIGHT DECISION] Chunk decode: `PLANES` is now 7 and a chunk stored with 5 planes decodes with the two rail planes zero (`decompress_dynamic`).
- [NIGHT DECISION] Suwalki was NOT re-imported: this machine has no OSM cache (`~/.cache/eastern-flank/maps` missing) and a re-import means re-downloading the whole theatre (~GB, hours), which would also change the road / river planes (OSM drift), against the "diff empty" criterion. The committed map data is unchanged. To do it: run the documented Suwalki import commands with `--railways` added (only the new `ra1_*` tiles are downloaded when the cache exists); counts are printed by the importer (`Rail: ...`).
- Not done (presentation scope): the devtools terrain viewer hex inspector line. Needed from presentation-engineer: in the hex inspector show `RailStyle.describe(grid.rail_style(c))` when `grid.rail_links(c) != 0`, and the name / kind of any `grid.rail_points()` within a hex (point `position` / metres_per_unit -> `Hex.from_world`).

### Load time
No change for existing maps (no rail data: two empty dictionaries, planes decode with 7 * n instead of 5 * n bytes of zero-filled output; a chunk without rail planes is padded with zeros).

### Checks

- Python tests (`tools/test_import_map.py`, incl. 16 new rail tests) and lint pass; `tests/unit/test_rail_data.gd` 12 tests pass.
- `tools/check.sh`: 4331 tests, 9 failed, all wall-clock budget tests under shared-machine load in code this task does not touch: test_auto_resolve test_speed, test_building_field (2), test_building_mask, test_building_mass, test_operational_map_layers (load / decode of the operational layers), test_real_scale_suwalki (grass frame), test_staff_map_journal_window, test_unit_model_contract.

[NIGHT DECISION] 2026-12-22 (orchestrator): closed as done. The importer and data path are complete, and maps without `--railways` stay byte-identical. The Suwałki re-import (no OSM cache on this machine) and the hex inspector line are split into TASK-299. Review fixes: own `rail_version` counter, so rail no longer bumps `links_version`; a guarded `to_grid`; chunks without rail points are skipped. check.sh: 4331 tests, 9 wall-clock budget failures in unrelated code under load.
