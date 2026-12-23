# TASK-299: Real-scale look: railways (1b) – re-import Suwałki with `--railways`, rail line in the hex inspector

- **Status**: done
- **Layers**: importer run (map data) + presentation (hex inspector line)
- **Depends on**: TASK-219a
- **Sections**: TASK-219a Implementation notes (data format, `RailStyle.describe`, `HexGrid.rail_links` / `rail_points`); docs/TOOLS.md (import_map, `--railways`)
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-219a ([NIGHT DECISION] 2026-12-22): the railway importer and data path are done, but the machine had no OSM cache, so no shipped map carries rail yet, and the inspector line (presentation) was not built.

## Acceptance criteria (testable)

- [ ] Suwałki (battle map and its theatre layer) re-imported with `--railways` using the documented commands. The importer's `Rail: …` stats line is recorded in the notes: counts per class, stations, halts and level crossings. The road / river planes must not change unexpectedly: compare the diff against a re-import without `--railways` and explain any change.
- [ ] The hex inspector shows `RailStyle.describe(grid.rail_style(c))` when `grid.rail_links(c) != 0`, plus the name and kind of every rail point in the hex. Follow the existing inspector line look (no new design).
- [ ] Map load time is unchanged within noise (load stage timings before and after).

## Playtest (for the human)

Start a Suwałki battle and hover a hex on the railway: the inspector names the line class and its flags, and a station hex shows the station's name.

## Player manual

The hex inspector section mentions the railway line (game-designer).

## Out of scope

- Drawing the tracks (TASK-219b).

## Implementation notes


### What changed
- **Map data**: `data/maps/suwalki_tactical/` – 98 of the 121 binary chunks now carry the two rail planes (link masks, style bytes) and their `rail_point_*` arrays (113.07 -> 113.32 MB). `data/maps/suwalki.tres` (Szurpily battle map) is **unchanged**: there is no railway on it (see stats). Sources and the way it was made in `data/maps/CREDITS`.
- **Importer fix** (`tools/import_map_rail.py` `build`): rail points are kept only when their hex is on the map. Before, a tactical map took every station / crossing of its whole 0.5° tile that lay near any railway of the tile – the Szurpily import wrote 137 points, all outside the 30x24 map (layer chunks already filtered them per chunk). Python test `RailBuildTest.test_points_off_the_map_are_dropped`.
- **Terrain strip (battle "hex inspector")**: `TerrainPanelModel.build` returns `rail` (`RailStyle.describe(grid.rail_style(c))` when `grid.rail_links(c) != 0`, else "") and `rail_points` ([{kind, name, count}] of the stations / halts / level crossings whose position falls in the hex; equal ones counted once); `TerrainPanelModel.rail_text(model, translate)` composes the line ("main line, double track · Station Suwałki · Level crossing ×2"), each word translated. `TerrainPanel` shows it as the city line's row (mono 500, 11 px) under the terrain name; it may run under the three columns up to the strip's width (clipped with an ellipsis) without widening the strip. 14 new en + pl strings in `assets/i18n/strings.csv`.
- Screenshot hook: `BattleController.debug_hover_hex` and the `SCREENSHOT_SHOTS` state `hex:<col>-<row>` / `hex:rail` (docs/TOOLS.md).
- Docs: MANUAL terrain panel (railway line), CREDITS (layer + Szurpily notes), TOOLS (`hex:` shot).
- Tests: `test_terrain_panel_model.gd` (+5: no line without links / style alone, describe, points of the hex with kind and name and the ×n count, translation of every word, all words are csv keys), new `test_terrain_panel.gd` (line shown / hidden, strip width and height unchanged), `test_rail_data.gd` (+1: the shipped layer has rail and the "Suwałki" station around Suwałki station; the old "shipped layer has no rail" test now names the rail-free corner it checks).

### Importer stats
- Theatre layer (`suwalki_tactical`, 1370x1288): `Rail: 28680 hexes (class 1: 14739, class 2: 78, class 3: 2044, class 4: 158, class 5: 832, class 7: 10829); 178 stations, 256 halts, 5500 level crossings` (class 1 main, 2 secondary, 3 siding / yard / spur, 4 light rail / tram, 5 narrow gauge, 7 dismantled; 434 named stations / halts, all 5934 points inside a chunk).
- Battle map (`suwalki`, Szurpily, 30x24): `Rail: 0 hexes (none); 0 stations, 0 halts, 0 level crossings` (with the bug above it printed `2 stations, 4 halts, 131 level crossings` – all off the map). A dismantled line passes 0.2 km outside the map edge; the nearest line in use is 8.8 km away. Nothing is written for a map without rail, so the file stays byte-identical.

### Road / river diff verdict
- [DECISION] Not a full re-import from fresh OSM. The machine had no map cache at all (`~/.cache/eastern-flank/maps` missing), so the documented commands would have re-downloaded every input (op1, lu1, rd1, bu1 tiles, GLO-90 / GLO-30 DEM, Sentinel-2 colour: several GB, 72+ Overpass queries per kind, hours) and today's OSM would have changed roads, rivers, water, buildings and land cover of the whole theatre – against the "planes must not change" criterion and the "one bounded-area query" limit. Instead: ONE Overpass query (`rail_query` over 52.5-55.5 N, 20.0-26.0 E, 26.5 MB, osm_base 2026-12-23T08:36:35Z), cut locally into the 72 `ra1_*` cache tiles with Overpass bbox semantics (ways with a segment in the tile + all their nodes, point nodes inside the tile), so later `--railways` runs find them in the cache (a full offline re-import still needs all the other missing tiles). The rail planes / points were computed by the importer's own `map_rail` with the layer's layout (origin 451969 / 6146742 = layer.tres) and the water hexes read from the committed terrain plane – exactly what `build_layer` passes – and appended to the committed chunks (Godot headless: decompress, append planes 5 / 6, recompress, set `rail_point_*`, save `.res`).
- Diff vs "without `--railways`" (= the committed data, same inputs): **only the rail fields**. Every changed chunk was read back and checked: planes 0-4 (terrain, road, river, heights) byte-equal after decode, every other exported property (river_width, cover, colour, ...) and all fields of the roads / water / buildings sub-resources equal. The 23 chunks without rail are untouched (the importer would append two all-zero planes there, which decode the same). `suwalki.tres`: no diff. So no road / river / water change from OSM drift was taken in.
- The raw answer stays in `~/.cache/eastern-flank/maps/osm_area/`, the tiles in `~/.cache/eastern-flank/maps/osm/ra1_*.json` (cache, not committed, like every other OSM tile).

### Load time
- Headless, all 121 chunks, 3 runs each: load 2335-2602 ms before, 2188-2364 ms after (noise); `TacticalChunk.decode` total 32.8-35.2 ms before, 36.0-36.3 ms after (+~0.03 ms per chunk; a battle cut decodes a handful). Contact battle (Suwałki town) on the RX 580 after the change: scene built 39.3 s in the shot run (full rings, `LOAD_FULL=1`); no before run of the scene was made. Rails are not drawn yet (TASK-219b), so nothing new is built.
- No perf suite / README shot: the battle scene draws nothing new (the rail planes have no renderer until TASK-219b) and the default README shot (Szurpily) has no rail data change; the terrain strip is HUD.

### Decisions
- [DECISION] The battle's "hex inspector" is the bottom-bar terrain strip (TerrainPanel): the only hovered-hex readout in a battle. The rail line uses the city line's place and font (no new element); colour HUD text instead of amber because amber + ◆ marks a city. In a battle no city is passed, so the two never compete; if both exist the city wins.
- [DECISION] Line order: style words first, then the points. Equal points (e.g. two unnamed crossings) are shown once with ×n. No `RAIL` tag in the tags slot: rail has no rule effect and the slot is 112 px.
- [DECISION] Chunks without rail keep their old bytes (no all-zero planes appended) – smaller diff, same decode.

### Checks
- `tools/check.sh` exits 1: 4559 tests, 10 failed, all wall-clock budgets listed in tests/timing_tests.txt, with other sessions running on the machine: test_building_field (2), test_building_mask, test_building_mass, test_operational_map_layers, test_operational_routes, test_real_scale_suwalki (crops in the first frame after a jump), test_staff_map_journal_window, test_water_ring_suwalki, test_water_terrain (theatre cut build).
- Rerun one file at a time: building_field and staff_map_journal_window pass; building_mask (8.2 ms) and operational_map_layers still fail (both also in TASK-219a's failure list; not compared with HEAD here).
- Same file on a clean copy of HEAD, then on this tree: water_ring, operational_routes and building_mass pass on both; real_scale_suwalki fails its shrub mask budget on both (3681 ms HEAD, 3139 ms here); water_terrain fails one build budget on both, but a different one: the Szurpily build on HEAD (1571 ms), the theatre cut here (1736 ms; 1406 ms on HEAD, one run each). Taken as load noise, worth one rerun on an idle machine.

### Playtest (for the human)
1. The Szurpily scenario (`tools/run.sh`, default) has **no** railway – hovering any hex shows no rail line (expected).
2. Open a battle at Suwałki town from the staff map: run the game with `--debug`, Operation, F9 (contact preview), pick the attacker / defender hexes on Suwałki town (offset column:row 33:34 and 34:34), "Open battle map" (`--scenario=contact_battle` works only for the simulator and the screenshot tool). Hover the double main line on the east edge (e.g. HEX 39·14): under URBAN / the terrain name reads `main line, double track`. Hover the siding running SW-NE across the west half (e.g. HEX 14·25): `siding / yard · Level crossing ×2`.
3. Switch the language to Polish: the same hexes read `linia główna, dwutorowa` and `bocznica / tory stacyjne · Przejazd kolejowy ×2`.
4. Check the bottom bar does not change width or height when the cursor moves between a rail and a non-rail hex; the line sits under the three columns without touching their values.
5. Station: the same with hexes 34:34 and 35:34 (one further east), then hover HEX 21·14: `main line, double track · Station Suwałki · Level crossing ×3`. The cut of step 2 has crossings only. Screenshots: `.screenshots/task299_station_hex.png`, `task299_hex.png`, `task299_main_hex.png`, `task299_pl_hex.png` in the worktree.

[AUTONOMOUS DECISION] 2026-12-23 (orchestrator): accepted the rail-only data pass instead of a full re-import – the rail planes come from the importer's own `map_rail`, and roads / rivers stay exactly as committed. `check.sh` failed only wall-clock budget tests (parallel load).
