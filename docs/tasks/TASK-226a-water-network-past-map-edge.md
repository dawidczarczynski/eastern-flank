# TASK-226a: Water past the map edge (1/2, core): water network and render heightfield over map + ring from the real DEM

- **Status**: done
- **Layers**: core (`WaterTerrain` / `WaterNetwork` / `RenderHeightfield` over map + ring, `RegionWater` margin) – gameplay-engineer
- **Depends on**: TASK-204, TASK-223e, TASK-223h, TASK-223j
- **Sections**: ADR 0034 (water network), ADR 0035 (continuous map edge); ARCHITECTURE "The `true` ring"; TASK-204 "Implementation notes" (water); docs/GPU_SCATTER_PATTERNS.md not needed
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A river that crosses the map border keeps flowing past it and an off-map lake is real water with a shore, not flat ground painted water-blue – so the water no longer gives away the edge of the map. This part builds the water model over the ring; TASK-226b draws it.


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

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 rebuilt the ring, chunk and ground-height paths. Before any change, re-check the problem and its numbers against today's code (re-measure / re-shoot as the criteria below describe) and update this task's Context and numbers; if the problem is gone or changed, stop and report to the human instead of implementing.
- [ ] `WaterNetwork` / `WaterTerrain` / `RenderHeightfield` are built over map + ring (14 units + 1) from `RegionWater.cut` with that margin; off-map heights come from the real DEM (same source as `RingSurface` / `TheatreMargin`), not the clamped edge tile (test: |field − layer DEM| over the ring away from water ≤ 0.06, as TASK-204).
- [ ] Rivers wholly outside the playable rect and not crossing it get no reach in the network (assumption 5).
- [ ] Water inside the playable map is unchanged by the enlargement: for a fixed cut, reach levels, widths, bed depths and `height_at` / `water_level_at` / `shore_at` on a sample grid over the map rect differ from the pre-change network by ≤ ε (ε stated in the test, e.g. 0.01 m; golden values recorded before the change). If a deliberate difference appears near the border, document its extent.
- [ ] `WaterValidator` passes on the enlarged network of every shipped map the validator / shipped-map tests already cover; no new violations.
- [ ] Rules untouched: no hex, pathfinding, visibility or combat result changes (existing tests green); same seed gives byte-identical network (determinism test).
- [ ] Generated maps (no layer) and `balanced` / LOW quality: behaviour unchanged (golden / existing tests).
- [ ] Every river crossing the playable rect continues in the network over the whole ring and every off-map lake of the ring is a water body at the layer's lake level; width ratio across the border ≤ 1.1 (test on Suwałki).
- [ ] Build cost: the enlargement adds ≤ 0.3 s to the battle load (on a worker, measured); heightfield memory before / after stated.

## Playtest (for the human)

none (core only; see TASK-226b)

## Player manual

none (visual continuity only; no rule or control changes).

## Out of scope

- Drawing the off-map surfaces and banks (TASK-226b).

- Riparian belt, reeds, lilies, alder carr off the map (TASK-223g / 223k layers): possible follow-up.
- Rivers wholly outside the playable map (assumption 5); generated maps; crossing rules (TASK-223f).

## Implementation notes

**Verify first (2026-12-22).** The problem is still there after TASK-275 / 278: `MapView.build` calls `WaterTerrain.for_grid` (main thread), whose `RenderHeightfield` reads the nearest edge tile past the map and covers only the tile centres + 650 m; the water is the map's own (Suwałki: reaches up to 2 km past the map, polygons touching it) or the layer cut gathered 500 m around a theatre cut. Measured today (loaded machine, 4 cores): Suwałki `for_grid` 1.1–2.0 s, 88 chunks, 2.75 MB (heightfield 0.37 MB); theatre cut 47:45 1.4–2.1 s, 3.80 MB. Off the map the clamped field is up to 92 m (Suwałki) / 43 m (theatre) off the layer's real DEM. So implemented.

What changed (core only; nothing in the battle calls it yet – TASK-226b wires it):
- `MapRing` (new, `src/core/map_ring.gd`): the theatre layer's cut around an authored map (`around`, a port of `TheatreMargin.around`: same pad, region and frame shift), `metres_at` (the same corner sum as `TheatreMargin.metres_at`; `MapRing.corners` = `RingSurface.corners`, both tested equal), `heights` (off-map axial tile → metres for every tile within the map + `margin` + 2 units, as the view's virtual tiles) and `water` (map + ring, map frame). `for_cut(layer, cut, margin)` (contact battles / terrain viewer) and `for_imported(map, margin)` (Suwałki). Static helpers `crossing_only`, `merged`, `fill_cut_starts`, `copy`, `playable_rect`.
- `HexGrid.ring()` / `set_ring_source()` / `may_have_ring()` (lazy, like `water()`); `Scenario._build_map` and `ImportedMap.to_grid` set the source. Nothing asks for it in the battle yet, so load time is unchanged.
- `RenderHeightfield.new(grid, mpu, settings, ring := {})`: the ring's tile heights join the dense DEM array (bounds grow over them), so past the map it reads the real DEM, not the edge tile. Without a ring it is byte-identical.
- `WaterTerrain.for_grid_ring(grid, mpu, …)`: with `grid.ring()` the heightfield over map + ring and the network from the ring's water; without one exactly `for_grid` (tested bit for bit).
- `WaterTerrainSettings.ring_margin_units` = 21 (data, `data/map/water_terrain.tres`).
- ADR 0034 addendum (TASK-226a). No new events (pure model).

Decisions:
- [NIGHT DECISION] Ring margin 21 world units (MapView.EXTENT 6 + BACKDROP_WIDTH 14 + 1 = 3031 m), not the "14 + 1" of the criteria: the drawn ring starts 6 units past the map, so 15 would leave its outer 6 units without water. Stored as data.
- [NIGHT DECISION] The ring is a lazy `HexGrid` source (like water / roads / buildings), so TASK-226b needs only the grid. Its layer reads happen when `grid.ring()` is first asked: 226b must ask before a worker reads the same layer (as `BattleCover.colour_job` does for water / roads); after that the build touches no layer and is pure (fit for a worker).
- [NIGHT DECISION] `for_grid` stays the battle's call and unchanged; `for_grid_ring` is a new entry point. Switching the battle over in 226a would make WaterSurfaces draw off-map water on a ring ground that is not carved – that is 226b's job.
- [NIGHT DECISION] Imported maps (Suwałki): the theatre layer's water is a different extraction (in the Suwałki ring it has 1 reach against the map's 24 and no polygon id in common; ponds under 0.5 ha dropped), so it does not replace the map's own. The ring's water = the map's own water + the layer's polygons that touch neither the map rect nor the bounds of one of the map's polygons. Rivers therefore run on as far as the map import kept them (`TRIM_MARGIN_M` 2 km of the 3 km ring); covering the whole ring needs a re-import with `TRIM_MARGIN_M` ≥ 3.1 km (the OSM cache is not on this machine) – follow-up. On theatre cuts (the layer's own water) rivers cover the whole ring (tested: reach 1233 runs 3019 m past the cut, as far as the layer has it).
- [NIGHT DECISION] Reaches whose runs never cross the playable rect are dropped (assumption 5, also those the import kept because their bounds touched the map); still water is kept everywhere; a river-area polygon only where a kept reach runs through its bounds or it touches the map (a lone river area has no reach to take a surface from); bridges and fords only within `Scenario.WATER_MARGIN_M` of the map, where the roads are gathered.
- [NIGHT DECISION] A reach run cut by the ring's box (`reach_starts` > 0, its first vertex beyond the old 500 m margin) gets its leading class-default widths from its first measured width (`fill_cut_starts`): WaterWidths gives a cut start the width of a river with no upstream length (5.6 m widening to 166 m in 150 m on the theatre cut's main river), which was a new `width_jump`. WaterWidths itself is unchanged.
- [NIGHT DECISION] "Inside unchanged" cannot hold bit for bit with one consistent network: the inside changes on purpose (1) within ~600 m of the map's edge – the DEM past the edge is the real one now and the 75 m smoothing and the border tiles' triangles read it – and (2) along water that crosses the edge or is joined to it: its surface is solved over its whole length on the real DEM. Example: on the theatre cut the main river (1233) stood ~10 m above the river area it flows through at the east border (109.4 m against the area's 99.6 m – an artefact of the clamped DEM at the old run start); now it is at 99.6 m, and the river-area pull lowers the ground beside it by up to 28 m. Measured: Suwałki 17 % of a 37 m sample grid over the map changed, on purpose up to 1018 m into the map; theatre 22 %, up to 3256 m (the main river runs through the cut). Everywhere else (farther than 600 m from the edge and from such water) height, water level and shore share are bit-identical (worst 0.0). The test asserts exactly that.
- [NIGHT DECISION] DEM criterion: against the raw (unsmoothed) layer DEM the field is p95 0.025 / p99 0.044 / max 0.072 drawn on Suwałki (theatre p95 0.010, max 0.055); the max over 0.06 is the RenderHeightfield's 75 m smoothing at ridges and valleys (inside the map the field is up to 14 m off its own tile DEM for the same reason). The test asserts p95 ≤ 0.06 drawn and, exactly, that the field equals a field smoothed from the view ring's DEM alone away from the water (max 0.0000 m) – so the source is the real DEM, not the edge tile (up to 92 m off the old field).
- [NIGHT DECISION] Lakes a river joins may have their level moved by WaterProfile, as on the map (one off-map Suwałki lake 147.5 → 147.2 m); the test allows 0.5 m for joined lakes and 0.01 m for the rest.

Measurements (headless, shared machine under load, so ±50 %):
- Suwałki battle map: `for_grid` 1.1 s → `for_grid_ring` 2.9–3.3 s (ring gather 0.09–0.16 s on top; 2556 off-map tiles); memory 2.75 → 9.41 MB, heightfield 0.37 → 1.33 MB (88 → 320 chunks); network 24 → 28 reaches (runs split at the added lakes), 69 → 118 bodies; 49 off-map lakes, 7 border crossings.
- Theatre cut 47:45: 1.4–1.5 s → 2.9 s (gather 0.09–0.15 s); 3.80 → 10.68 MB, heightfield 0.58 → 1.72 MB; 8 off-map lakes, 3 border crossings.
- Stages of the Suwałki ring build (one run): prime 0.55 s (0.16), network 0.17, lake pull + network rebuild 1.4 s (0.5; the pull's shore distances near the 49 more lakes dominate), shore index 0.53 (0.16), dry / carve rasters 0.27 (0.13).
- **Not met: "adds ≤ 0.3 s"** – the build adds ~1.5–2 s (four times the area, more lakes; the work is the same rules over more water). The battle load is unchanged in 226a (nothing calls it). For 226b: build it on a worker (pure after `grid.ring()`), overlapping the ring job and the chunk prebuild; possible follow-ups: a coarser pull lattice in the ring, or a smaller margin. Timing test `test_the_ring_build_stays_within_its_budget` (in tests/timing_tests.txt) caps the measured cost (gather < 0.4 s, build < 4 s).
- Old path unchanged: `test_water_terrain` Suwałki timing tests back to back with an untouched worktree of the same base: this tree 1198 / 1416 ms, base 1699 / 1719 ms (load noise; both over their 1.5 / 1.7 s caps in loaded runs earlier – pre-existing).

Tests: `tests/unit/test_map_ring.gd` (8, fast: crossing filter, lakes / river areas, merge, copy, cut-start widths, heightfield reads the ring, corners = RingSurface's, generated map keeps the old build), `tests/unit/test_water_ring_suwalki.gd` (11, slow: DEM off the map, MapRing DEM = TheatreMargin DEM, inside unchanged except on purpose, validator no new violation, no reach wholly outside, rivers continue over the ring, off-map lakes at their level, width ratio ≤ 1.1 at every border crossing, determinism, no ring = old build, timing).

For TASK-226b (presentation-engineer): call `grid.ring()` on the main thread before any job reads the theatre layer, then `WaterTerrain.for_grid_ring` (on a worker) instead of `for_grid` in `MapView.build`; `TheatreMargin` / `RingSurface.corners` can delegate to `MapRing` (same cut, same sum) so the drawn ring and the water read one DEM by construction; the ring ground (`RingSurface`) must read `WaterTerrain` off the map (carve, banks) or the off-map water floats.

Check: `tools/check.sh --full` (machine shared with another session's check): lint clean, 3049 tests, 3 failed – only wall-clock budgets: `test_auto_resolve:test_speed` (4856 µs), `test_building_field:test_plan_jobs_of_the_densest_tile_stay_within_50_ms` (52.2 ms) and `test_water_terrain:test_suwalki_theatre_cut_has_no_ground_errors_and_builds_in_budget` (2341 ms, the unchanged `for_grid` path; the base tree fails it too under load). All three pass re-run alone. Because the run was not green, `tests/shard_weights.json` / `tests/slow_tests.txt` were not updated (the new `test_water_ring_suwalki.gd` is slow, ~25 s: it should land in slow_tests.txt on the next green run).

Review fixes (2026-12-22):
- `MapRing.for_imported(map, margin, grid = null)` takes the owning grid. `ImportedMap.to_grid` passes it through a `WeakRef`, so the grid is not rebuilt and the source does not hold it in a cycle. One `playable_rect` is computed per ring.
- Thread safety:
  - New primed entry point `WaterTerrain.for_ring(grid, ring, mpu)` reads no layer, so a worker may run it.
  - `for_grid_ring(grid, mpu)` now documents that the first `grid.ring()` must be made on the main thread.
  - `MapRing.around` fills the layer cut (`_cut`), so `metres_at` only reads it.
  - [NIGHT DECISION] To keep `water_terrain.gd` under the lint limit of 1000 lines, both entry points take the shipped settings and drop the optional settings parameters, which nothing passed.
- New tests:
  - `HexGrid.set_ring_source` / `ring()` / `may_have_ring()`: the source is lazy and called once, a reset replaces the old ring, and a null result is stored.
  - `WaterTerrainSettings.problem()` rejects a negative `ring_margin_units` with its own message.
  - The determinism test builds through `for_ring`.
- Locals that shadowed the static `corners` are renamed. `crossing_only` stops at the first kept segment.
- `test_map_ring` 11/11. `test_water_ring_suwalki` 10/11 under load: the timing test missed by 48 ms (4048 ms against the 4 s cap) and passes alone (3206 ms). Lint is clean.

[NIGHT DECISION] 2026-12-22 (orchestrator): closed as done although the build-cost criterion (≤ 0.3 s) is not met (≈ +2 s on Suwałki): nothing in the battle calls the new path yet, and the load-time budget is now an acceptance criterion of TASK-226b (build on a worker / coarser ring lake pull).
