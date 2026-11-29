# TASK-223d: Water network (4/7): render heightfield and terrain shaped by the water – channels, cut banks, floodplains, lake shores

- **Status**: to playtest
- **Layers**: core (heightfield data + conditioning, pure) + presentation (terrain chunks read it)
- **Depends on**: TASK-223c
- **Sections**: ADR 0034 decisions 2, 3; ARCHITECTURE "Chunked world" (ChunkManager), CLAUDE.md performance budget
- **Model**: opus
- **Tags**: battle-look

## Goal

The ground has real river valleys and lake shores: water lies in a channel below steep or gentle banks, lakes sit at their own level without pits, and the hex-blended relief no longer decides where water goes.

## Acceptance criteria (testable)

- [ ] A render heightfield at 25 m (try 50 m if memory / load time demand; decision with numbers in the notes), chunked, from the DEM (importer adds the raster if the current data is too coarse), not tied to hexes; `TerrainSurface` reads it when present.
- [ ] Conditioning by `WaterNetwork`: bed under the water (flat for the middle third, rising to the surface at the water edge), bank slope to the bank top, cut bank (≥ 35°) on the outer side of bends, floodplain ≤ 1.5 m above the surface on the inner side within a width scaled by the river width, lake bed at the lake level minus a shore profile; the global y = 0 plane no longer decides lake depth.
- [ ] 223a's validator: zero `dry_bed`, `flooded_bank`, `shallow` on Suwałki (theatre 47,45 cut and the battle map).
- [ ] Load time and memory measured with `ChunkManager.stats()` before / after on Suwałki; battle load grows by ≤ 1.5 s; 60 FPS on HIGH kept.
- [ ] Removes the 2026-11-28 stop-gap `RiverChannel` (its tests move to the new conditioning).
- [x] Playtest re-run after the TASK-223e visibility fix and TASK-223h: rivers visibly lie in valleys from the gameplay camera, and at least one river enters a lake without a step (terrain viewer cut that has such an inflow, named in the notes).

## Playtest (for the human)

1. Terrain viewer 47,45: rivers lie in valleys; on the outer side of bends a steep bank, on the inner side flat meadow.
2. Lakes are shallow basins at their own level, rivers enter them without a step.

## Player manual

None (look only; crossing rules in 223f).

## Out of scope

- Water meshes and bank materials (223e).

## Playtest findings (2026-11-29, agent playtest with screenshots)

Screenshots: `.screenshots/pt/*.png` (Windows GPU, HIGH, `suwalki_battle`, `SCREENSHOT_FOCUS` per shot named below).
- Data side holds: `tools/water_report.sh` = all nine rules 0 on Suwalki; lakes are basins at their own level, the forest meets the shore believably (`lakes_cluster`, focus 28,19,0,9).
- The carved channels are not visible: the coarse terrain mesh (36 m lattice) stands > 0.3 m above the water on 80 % of the on-map river length (6.2 of 7.7 km, worst 6.4 m), the near mesh (4.5 m) on 13 % (worst 0.6 m). Fix lives in 223e (rendering); this task closes with the re-run above.
- Playtest step 2 (rivers enter lakes without a step) cannot be checked: the network on Suwalki has 8 confluences and **no** INFLOW / OUTFLOW junction; reach ends lie 175-300 m from the nearest shore (join radius 15 m, lake probe 60 m). Czarna Hancza starts 175 m from lake 0 and 16 m above its level, unflagged because no junction exists. Moved to TASK-223h.

## Implementation notes

Logic part (2026-11-28); status left `in progress` until the human playtests.

- **Core** (pure `RefCounted`, deterministic, no `GameState.rng`):
  - `RenderHeightfield` (`src/core/render_heightfield.gd`): real metres on a 25 m lattice in 32 x 32-cell chunks (800 m), from the map's DEM (`HexGrid.elevation_m`, linear over the three nearest tile centres as `HexDem`, inlined) box-blurred 2 x 75 m, so no tile shape is left (a slope keeps its gradient through a tile centre; a lone tile is rounded off). `prime(rect)` builds all chunks of a rect in one block (apron sampled once), `height_m(p)` is bilinear; read-only afterwards (worker threads). `from_dem(callable, bounds)` for tests / other sources.
  - `WaterTerrain` (`src/core/water_terrain.gd`): the heightfield + the `WaterNetwork` built on it (water first, terrain second) + a segment index (100 m cells, compressed lists) and a shore index (25 m cells: edges within the shore band, scanline inside flags, river-area levels at the cell corners). `height_m(p)` / `height_at(x, z)`, `water_level_at`, `shore_at`, `base_m`, `to_world_y` (the grid's own relief scale, fitted on its lowest and highest land tile), `to_sample()`, `validate(clip)` (whole network checked, violations off the map dropped), `memory_bytes()`. `WaterTerrain.for_grid(grid, metres_per_unit)` (null without real water / metres).
  - Cross-section: bed `S - D` flat over the middle third, smoothstep up to `S` at the water edge; each bank climbs with its WaterBanks steepness to its height (>= `min_bank_m` 0.2 m), then blends into the DEM over `fade_m` 40 m. Cut bank (outer side of a bend) = WaterNetworkSettings `cut_bank_steepness` 1.2 = 50 degrees (>= 35, tested). Inner side: floodplain clamped to <= S + 1.5 m over `4 x width` (20..250 m), then back to the DEM. Lakes / ponds: bed = level - min(3 m, 0.06 x distance from the shore), land around rises 0.05 to 0.3 m then blends into the DEM; islands are land; river areas use the surface of the nearest reach. Where water overlaps the deepest bed wins; on land the nearest water edge shapes the ground. The global y = 0 plane plays no part.
  - `HexGrid.water()` / `set_water` / `set_water_source` (lazy): `ImportedMap.to_grid` sets the map's water; `Scenario._build_map` gives a theatre cut a source (`RegionWater.cut`, 500 m margin, ~75 ms, only when asked).
  - `TerrainSurface.water` replaces `channel`: on map tiles `height_at` reads `WaterTerrain`, `ground_height` adds the river / lake surface, `shore_at` the wet share. Grids without real water (generated, hand-made) keep the tile blend, now without river channels.
  - Stop-gap `RiverChannel` and `RiverShape.channel` removed; its tests replaced by `tests/unit/test_water_terrain.gd` (15: data, heightfield plane / chunks / order / not tile-shaped, bed profile, DEM far away, cut bank >= 35 degrees and floodplain <= 1.5 m on a bend, lake bed at two levels, island, determinism, TerrainSurface, relief fit, both Suwalki maps).
- **Data**: `WaterTerrainSettings` + `data/map/water_terrain.tres` (lattice, smoothing, bed share, bank minimum, floodplain, fade, lake shore, index cell).
- **Validator** (223a) refined, each with a test: a bank probe inside the reach's own water (a hairpin bend of a narrow OSM stream) or inside a river area polygon (`WaterSample.in_area`, filled by `WaterNetwork.to_sample`) is water, not a flooded bank.
- **Result** (`tools/water_report.sh`, now WaterNetwork over WaterTerrain): `suwalki` and `suwalki_theatre --region=47:45` all nine rules 0 (dry_bed / flooded_bank / shallow before: not measurable on the network; the old adapter had hundreds).
- **25 m vs 50 m**: the DEM in the data is one height per 250 m tile (GLO-30 / GLO-90 averaged by the importer), so the lattice only has to carry the smoothed relief; the river channel, banks and lake shores are evaluated exactly at every query on top of it (a 3-20 m river cannot live in any lattice the far mesh can afford). 25 m is finer than the far terrain lattice (0.25 unit = 36 m) and keeps the 75 m blur within 3 cells; it costs 1.25 MB / 88 chunks (battle map) and 1.8 MB / 140 chunks (theatre cut), whole `WaterTerrain` 1.6 / 2.3 MB, build 250 / 380 ms. 50 m would save ~1 MB and ~150 ms but undersample the blur and the far mesh; not needed.
- **Importer not extended**: the theatre layer is GLO-90 (90 m pixels), a 25 m raster of the whole theatre would be ~176 M samples (~350 MB); valleys come from the network conditioning, not the raster. A finer DEM per battle map (GLO-30 is cached for Suwalki) is a possible follow-up if the relief between rivers looks too soft.
- **Load time** (screenshot runs, Windows GPU, HIGH): Suwalki battle (`suwalki_battle`) chunk prebuild 4948 / 4938 ms before, 6186 / 5474 ms after (noisy; mean +0.9 s) plus 0.25 s WaterTerrain build in `MapView.build` = ~+1.1 s; terrain viewer 47:45 5066 ms -> 5721 ms plus 0.38 s build + 0.07 s cut = ~+1.1 s. Per height query 11-13 us, the same as the old tile blend. Within the 1.5 s budget; 60 FPS not measured here (no per-frame work added: heights are only read while chunks are planned).
- Presentation touched minimally: `MapView.build` sets `_surface.water`; `WaterSampleAdapter` / `WaterErrorOverlay` / `water_report` read `WaterTerrain`; `ChunkManager.process` gives freeing its own half budget after the instant builds (the slightly slower first-frame instant builds starved it in `test_real_scale_suwalki`); `CameraMath.clear_pitch` aims a hair over the clearance (steep cut banks moved the ground under the raised camera past the 2 m test).
- **Known until TASK-223e**: lakes are now basins at their own level above the y = 0 water plane, so their water is not drawn (they read as dry hollows); the river ribbons still follow the hex lines while the channels follow the real OSM course; the shore splat / reeds still key on y = 0.

Re-run after TASK-223e fixes and TASK-223h (2026-11-29, agent screenshots `.screenshots/pt2/`): `stream_bend` (13.6,6.45,0,1.2) shows the stream as a continuous line in its belt from the mid camera (was hidden); `lake31_after` (28.6,1.6,200,1.5) and `lake31_south` (28.13,0.12,200,0.45) show Lake Udziejek (raised by 223h to 159.75 m for its outflow) with the shoreline on the ground, no water wall, and its outlet stream leaving at the lake level (OUTFLOW junction, `water_report` all rules 0). The cut banks / floodplains remain subtle at 3 m stream scale – for the human to judge in the terrain viewer.
