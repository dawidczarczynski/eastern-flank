# TASK-226b: Water past the map edge (2/2, view): off-map river and lake surfaces and banks over the ring

- **Status**: done
- **Layers**: presentation (`WaterSurfaces`, `WaterField`, `WaterBankLook`, `RingSurface`, `MapView`) – presentation-engineer
- **Depends on**: TASK-226a
- **Sections**: ADR 0034 (water network), ADR 0035 (continuous map edge); ARCHITECTURE "The `true` ring"; TASK-204 "Implementation notes" (water); docs/GPU_SCATTER_PATTERNS.md not needed
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A river that crosses the map border keeps flowing past it and an off-map lake is real water with a shore, not flat ground painted water-blue – so the water no longer gives away the edge of the map. This part draws the enlarged network of TASK-226a.


## Decisions (human interview, 2026-11-30)

0. **Split** (2026-11-30): TASK-226a core network over map + ring, TASK-226b drawing it.
1. **One bigger network**: `WaterNetwork` / `WaterTerrain` are built over map + ring (`RegionWater.cut` with a margin of at least the ring width + 1 unit, in metres, instead of `Scenario.WATER_MARGIN_M`), so levels, widths, confluences and banks stay consistent across the border. No second ring-only model.
2. **Layers**: the enlarged network stays pure in `src/core` (no Node); presentation only draws surfaces and banks. Game rules still look only at the playable map: off-map water has no gameplay effect, determinism kept.
3. **In scope**: rivers that cross the border (continue over the whole ring, same width / bank rules incl. TASK-223j) and off-map lakes (real polygon at the layer's lake level, shoreline from the ring height).
4. **Out of scope**: riparian belt, reeds, lilies, alder carr off the map (TASK-223g / 223k layers); crossing rules (TASK-223f); generated maps (no layer – behaviour unchanged).
5. **[ASSUMPTION]** Only lakes are taken from everywhere in the ring; rivers lying wholly outside the playable map and not crossing it stay out.

## Notes for the implementer

- Today `RenderHeightfield` reads the nearest edge tile off the grid bounds, so the ring would get clamped, not real, heights. The enlarged field must sample the same real DEM as `RingSurface` / `TheatreMargin` (e.g. `RenderHeightfield.from_dem` over map + ring), otherwise the border agreement below fails.
- Thread-safety: build and `prime` stay on the worker before the field is shared; afterwards read-only (as today). Memory: the render heightfield (25 m cells) grows with the larger rect – measure it and keep it within a small, stated budget (report MB before/after).
- Presentation must read the heightfield / network through the existing queries; no rules or river maths in the view layer.

## Acceptance criteria (testable)

- [ ] (From TASK-226a, [NIGHT DECISION] 2026-12-22) Load time: `WaterTerrain.for_grid_ring` costs ≈ 2 s more than `for_grid` on Suwałki (TASK-226a only allowed +0.3 s). Build it on a worker behind the loading screen, or make the lake pull in the ring coarser or the margin smaller, so that battle load time grows by ≤ 0.3 s, measured with the load stage timings. Call `grid.ring()` on the main thread before any worker reads the theatre layer, because its caches take no lock.
- [ ] (From TASK-226a) The ring ground reads `WaterTerrain` off the map, so off-map water does not float above it. `TheatreMargin` / `RingSurface.corners` delegate to `MapRing`, so the drawn ring and the water use one DEM.
- [ ] Every river of the layer that crosses the playable rect continues as a water surface over the whole ring (14 units); polygon continuous across the border and width ratio across it ≤ 1.1 (test on a shipped Suwałki cut with a river at the edge).
- [ ] Off-map lakes of the layer are water surfaces at the layer's lake level with the shoreline cut from the ring height (test: lake level ≥ ring height inside the polygon edge, bed below level).
- [ ] The ring ground is shaped by the off-map water like the map (banks, no water on bank slopes – TASK-223e playtest 2 rules): `RingSurface` and `WaterTerrain` heights agree at the border, |Δh| ≤ 0.01 (test along the border incl. a river crossing).
- [ ] Frame Δ ≤ 0.5 ms at the edge (east, south, SE corner at 1.2 / 5 / 24, `tools/perf.sh`), numbers before / after in the notes; screenshots vs TASK-204 `after_*`.
- [ ] Generated maps and `balanced` / LOW: the view is unchanged (golden backdrop test).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Battle on Suwałki; find a river and a lake at the map border; look across the edge at zoom 5 and 24.
2. Expect: the river runs on past the edge without a cut, step or width jump, banks look like on the map; the off-map lake is water with a shore, not blue-painted flat ground; nothing floats above or sinks below the ring ground at the border.
3. Check a river that only runs outside the map: it stays as before (no new water).
4. Pan along the whole edge at 60 FPS; check the load time against before.

## Player manual

none (visual continuity only; no rule or control changes).

## Out of scope

- The enlarged network itself (TASK-226a).

- Riparian belt, reeds, lilies, alder carr off the map (TASK-223g / 223k layers): possible follow-up.
- Rivers wholly outside the playable map (assumption 5); generated maps; crossing rules (TASK-223f).

## Implementation notes

What changed (2026-12-23, night run):
- `MapView`: the water terrain is shaped on a worker (`_start_water_job`): over the map and its ring (`WaterTerrain.for_ring`) when `_wants_ring_water` (quality `ring_water`, HIGH, on a map that may have a `MapRing`), else the map's own (`for_grid`, the old water). `grid.ring()`, `grid.water()`, the shipped settings and the static corner tables are made on the main thread first. `BattleController` starts the job right after the map scale is known (`MapView.start_water`, timeline stage `water_start`), so it runs while the loading screen, HUD and cover are made; `build` takes it over (or starts it at `start_jobs`, or after the colour join when a colour job reads the layer and the ring is not made yet). `BattleCover.colour_job(..., ring)` makes the ring before the colour worker starts. The ribbon plans now run before the water join (they read no water terrain); the loading-screen stage order is unchanged.
- `RingSurface.use_ring_water()`: inside the ring water's heightfield bounds the ground (height, drawn height, the batch `drawn_heights_at`, shore, the off-map `ground_height`) is that `WaterTerrain` on and off the map, with no border blend – the ring is carved by the off-map rivers and lakes and agrees with the water exactly. `RingSurface.corners` delegates to `MapRing.corners`; `RingSurface.of_map(..., ring)` reads the ring's tile heights (bit-identical to the old theatre read, max diff 0.0); `TheatreMargin.metres_at` delegates to `MapRing.over_cut` (new, a DEM-only MapRing) – one DEM sum for the drawn ring and the water. `MapBackdrop.land_beyond_job` passes the ring.
- `WaterField.prepare(water, clip_m)`: over the ring the field covers only the drawn map and ring (`outer`), and the lakes and mouths are stamped on two side workers (`_lake_planes`, `_stamp_mouths`; `_finish` joins them) instead of the main thread.
- `ShoreField.build(..., clip_m)` / `RealScaleVegetation.shore_clip_m`: with the ring water the reeds' shore field keeps the lakes touching the map's hexes (the map's own lakes, the same set and rect as before); the "Lake shores" job is now high priority (it was the last long pole of the vegetation stage).
- Core additions (small, view data): `HexGrid.ring_made()`, `MapRing.over_cut()`.
- `RING_WATER_OFF=1` (MapView.ring_water_on, passed through by tools/screenshot.sh; docs/TOOLS.md) keeps the map's own water at HIGH for A/B shots, frame and load runs.
- ADR 0035 addendum. Tests: `tests/unit/test_ring_water_view.gd` (7: ring surface reads the ring's DEM, ring ground = water terrain along the whole border and at every river crossing with no step, batch = single drawn heights, crossing rivers stamped past the border with width ratio ≤ 1.1, off-map lakes have a surface at their level over a bed below it, LOW / generated maps keep the old water, the shore clip keeps exactly the map's lakes); `test_ring_suwalki.test_ring_follows_the_real_dem` now skips points where the water shapes the ground within a ring mesh cell (at most a quarter of the points).

Criteria:
- Rivers: every crossing river is drawn past the border (field stamped up to 600 m out as far as its run goes) with drawn width ratio ≤ 1.1 (test). On Suwałki the rivers are narrow streams (2.8–6.2 m, 7 crossings on the north and west edges) painted by the field, and they stop ~2 km past the map: the import trims reaches 2 km out (`TRIM_MARGIN_M`); there is no OSM cache on this machine, so no re-import (≥ 3.1 km needed) – accepted.
- Off-map lakes: 49, each a lake surface at its level, ground inside the outline ≤ level + 0.01 m and the bed below it (test).
- Border agreement: |RingSurface − WaterTerrain| = 0 along the whole border incl. the crossings (≤ 0.01 tested), step across the border ≤ 0.05.
- LOW / generated maps: `for_grid` and the old RingSurface path (tested decision); the shore field without a clip.
- Load time ≤ +0.3 s: **not met** (see below).

Load time (Suwałki battle, `tools/screenshot.sh`, LOAD_FULL=1, Windows RX 580, the machine shared with other sessions; "scene built"):
- The first "before" run (original code) read 31.25 s, but it was the worktree's first run (ground textures packed, not cached: "Land beyond the map" took 6.2 s on the starved pool), so it is not a fair baseline. The warm reference is this code with `RING_WATER_OFF=1` and the old Lake shores priority: 24.94 / 25.06 s (two runs; its water and theatre stages match the original's).
- Ring water before the scheduling fixes: 31.31 / 31.12 s (+6.2 s): water job 3.25 s vs 1.29 s on the critical path, water field join +0.75 s, Lake shores (low priority) started 2.8 s later and ran 3.4 s longer.
- With the shore clip: 29.77 s. With Lake shores high priority: on 26.60 / off 23.16 s. With the early water start: **on 26.27 s, off 23.25 s**.
- Result: ring water costs +3.0 s against the same code without it and ≈ +1.2 s against the warm original (≈ 25.0 s); LOW / ring-off loads ≈ 1.7 s faster than before. Remaining cost in the final timeline (on vs off): water_terrain wait 2.64 s vs 0.64 s (the `for_ring` build: prime 0.54 s, lake pull 1.10 s, shore index 0.47 s, dry raster 0.23 s, two network builds 0.39 s against 0.16 / 0.31 / 0.14 / 0.10 / 0.29 s for the map alone), water field join 0.80 s vs 0.07 s.
- Memory: the water field over the drawn ring is 6844 × 5665 texels (2 × R8 = 78 MB + levels / mouths ~19 MB) against 4338 × 3140 (27 MB + 7 MB) before; WaterTerrain 2.75 → 9.41 MB (TASK-226a).
- Follow-ups to reach +0.3 s: a coarser lake pull outside the playable rect (core, `_pull_heightfield`: 1.1 s), priming the ring heightfield in parallel bands, or a coarser second water field for the ring (8 m texels) instead of one 2 m field.

Frame suite (`tools/perf.sh --suite --compare`, exit 0, then `--record`; AMD Radeon RX 580, 1920x1061, HIGH/fsr2_quality, warm):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| suwalki | start | 9.41 | 9.71 | 8.84 | 1.35 | 546 | 1184 | 9.71 | 0 | 0 |
| suwalki | overview | 8.25 | 8.41 | 7.68 | 1.34 | 523 | 565 | 10.03 | 0 | 0 |
| suwalki | mid | 12.38 | 12.78 | 11.78 | 1.62 | 726 | 1947 | 14.97 | 0 | 0 |
| suwalki | shore | 11.44 | 11.62 | 10.89 | 1.60 | 703 | 1992 | 11.64 | 0 | 0 |
| suwalki | in_forest | 12.68 | 13.15 | 11.98 | 1.47 | 614 | 3424 | 15.53 | 0 | 0 |
| suwalki | crop_field | 12.14 | 12.52 | 11.53 | 1.39 | 545 | 1430 | 13.11 | 0 | 0 |
| suwalki | village | 11.43 | 11.86 | 10.59 | 1.29 | 519 | 1338 | 11.99 | 0 | 0 |
| suwalki | first_fight | 12.83 | 14.13 | 12.11 | 1.50 | 657 | 1655 | 14.13 | 0 | 0 |
| suwalki | stress | 15.27 | 15.95 | 14.50 | 2.08 | 851 | 2955 | 82.71 | 2 | 0 |
| suwalki_town | town | 9.65 | 10.18 | 8.98 | 1.70 | 691 | 2354 | 11.48 | 0 | 0 |

Change against the last rows: −0.12 … +0.29 ms avg (village +0.29), draws ±3, no compiles, hitches unchanged.

Edge views (a temporary `edges` group of the suite, same build; ring water on / `RING_WATER_OFF=1`; avg ms): east 1.2 / 5 / 24: 6.77 / 5.82 / 4.83 vs 6.69 / 5.74 / 4.70; south: 6.00 / 5.29 / 4.39 vs 5.88 / 5.25 / 4.55; SE corner: 6.34 / 5.94 / 3.97 vs 6.27 / 5.88 / 4.08 – Δ −0.16 … +0.13 ms, within the 0.5 ms criterion. (North river crossing at 5 / 24 with the water off: 6.92 / 4.23 ms; the "on" run timed out before those two views.)

Border seam (`tools/border_seam.sh`, after; TASK-300 values in brackets): east 5 / 12 / 24 11.6 [11.3] / 0.2 [0.8] / 1.0 [0.8] %; south 7.3 [7.2] / 5.1 [5.4] / 0.8 [0.8] %; corner 5.5 [5.5] / 8.5 [9.8] / 4.0 [4.3] %. East 5 still fails as before (landscape content, TASK-300); nothing got worse beyond noise.

Screenshots (`.screenshots/`, not committed): side by side before | after in `sbs/north_5.png`, `sbs/north_24.png`, `sbs/west_5.png`, `sbs/north_1.2.png` (north edge river crossing at 27, −1; west at −0.9, 34). The off-map lakes in the ring are now water surfaces with shores (bright, reflective) instead of grey-blue painted ground; the map itself is unchanged. `docs/images/gameplay.png` refreshed (ring lakes at the top right are water now).

Decisions:
- [NIGHT DECISION] Ring water only at HIGH (`GraphicsQuality` feature `ring_water`): LOW keeps the map's own water and pays nothing (the "balanced" preset no longer exists).
- [NIGHT DECISION] Inside the ring water's heightfield the ground is the WaterTerrain everywhere, including the border tiles (no blend into the DEM field): one surface by construction, so the border agreement is exact; the DEM field stays beyond (outside the drawn ring).
- [NIGHT DECISION] `TheatreMargin.metres_at` delegates to a DEM-only `MapRing.over_cut` of its own cut (lazy, as before) instead of making TheatreMargin hold the water ring: its 22-unit cut and the water ring's 21-unit cut give the same tile values (tested 0.0 difference), and the land cover / colour keep their own cut.
- [NIGHT DECISION] The water job starts in `BattleController` right after `MapScale.apply_map_id` (`MapView.start_water`), before the colour job exists, so the ring is made on the main thread with no other layer reader; `build` takes the job over (same grid) or starts its own.
- [NIGHT DECISION] The water field is clipped to the drawn map and ring (map + 21 units), not the whole area the ring's water is shaped over (+650 m beyond the heightfield): −26 % texels, nothing drawn is lost.
- [NIGHT DECISION] The field's lakes and mouths moved to two side workers (same planes; the river-area merge stays in `_finish`); without a prepare (`build`) the old sequential path is kept.
- [NIGHT DECISION] Reeds and lilies stay on the map's own lakes (shore clip = the map's hexes, only with the ring water): out of scope off the map, and the shore field kept the same lake set and rect.
- [NIGHT DECISION] The "Lake shores" job is high priority now: with or without the ring it was the job the vegetation stage waited for last (−3.2 s on, −1.7 s off).
- [NIGHT DECISION] The load budget (≤ +0.3 s) is not met (+1.2 s against the warm original, +3.0 s against ring water off). Landed anyway: the view criteria hold, LOW got faster, the frame cost is within budget; the remaining cost is the core `for_ring` build (follow-ups above).
- [NIGHT DECISION] Rivers past the import trim (~2 km) are accepted as they are (no OSM cache, no re-import).
- [NIGHT DECISION] The TASK-204 test "ring follows the real DEM" skips points where the off-map water shapes the ground (lake beds, banks): the ring is meant to differ from the raw DEM there now.
- [NIGHT DECISION] The perf suite was run before the last three load-only changes (shore clip, Lake shores priority, early water start); they change no drawn geometry except reeds on six ring lakes within 500 m of the map, which the final code no longer draws (as before the task), so the recorded rows stand.

Playtest (human):
1. Battle on Suwałki at HIGH. Go to the north edge near the middle (village with the stream, world ≈ 27, −1) and look north at zoom 5 and 24; then the west edge at the south-west (≈ −1, 34).
2. Expect: lakes beyond the map border are real water (sky reflection, wet shore band), sitting in the ground without floating or clipping; streams crossing the border keep going (they end ~2 km out where the map import trimmed them); no step or seam at the border line.
3. Pan along all four edges at zoom 5 and 24 and watch the FPS (should stay at 60).
4. Compare the load time with a LOW start and with `RING_WATER_OFF=1`: expect HIGH ≈ 3 s longer than ring-water-off.
5. Reeds should still appear only on lakes of the map itself.

Check: `tools/check.sh` (machine shared with other sessions): lint clean, 4509 tests, 1 failed – only the wall-clock budget `test_building_field:test_plan_jobs_of_the_densest_tile_stay_within_50_ms` (80.1 ms; tests/timing_tests.txt, code not touched by this task). Because the run was not green, `tests/shard_weights.json` / `tests/slow_tests.txt` were not updated (`test_ring_water_view.gd` takes ~15 s and should join slow_tests.txt on the next green run).

[NIGHT DECISION] 2026-12-23 (orchestrator): merged with the load criterion unmet (+1.2 s vs ≤ +0.3 s) – the view criteria hold and the overnight rule is to merge with perf regressions; the load work is split into TASK-303.

Closed as done 2026-12-23 on the human's instruction (autonomous run; the human reviews everything later – playtest steps above).
