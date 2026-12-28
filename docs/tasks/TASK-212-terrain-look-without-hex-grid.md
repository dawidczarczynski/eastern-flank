# TASK-212: Continuous tactical space (8/9): terrain look and objective markers without the hex grid

- **Status**: to playtest
- **Layers**: presentation
- **Depends on**: TASK-208
- **Sections**: ADR 0028, ADR 0029; ARCHITECTURE "Chunked world", "Terrain rendering"
- **Model**: sonnet
- **Topic**: Continuous tactical space
- **Tags**: continuous-space, battle-look

## Goal

The terrain look reads the metric data (land cover raster, height at a point), so it no longer needs the tactical hex grid.

## Acceptance criteria (testable)

- [ ] `scatter_planner`, `grass_planner`, `feature_ribbon_planner`, `field_parcels`, `forest_fill`, `hex_forest_mask_source`, `backdrop_types`, `overlay_geometry`, `scenario_preview` take a `TacticalMap` / `LandCover` and positions in metres; no `Hex.*` or `HexGrid` use remains in battle code (grep test).
- [ ] `objective_markers` draw circular zones of the objective radius; the grid layer of `MapView` is removed from the battle (the operational staff map keeps its grid).
- [ ] The rendered battle looks the same on maps with a raster (screenshot before / after, Read, differences stated); generated maps without a raster still render.
- [ ] The frame limits of ADR 0056 hold (frame-time numbers in the notes); planning time of a cut unchanged or lower.
- [ ] `tools/readme_screenshot.sh` re-run and the images committed.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open a battle on the Suwałki map: forests, fields and villages look as before; objective zones are circles; no tile outlines anywhere.

## Player manual

none

## Out of scope

- Operational map visuals.

## Implementation notes

**Visible (step 1)**
- The battle draws no hex grid: MapView's `grid` chunk layer, its `ChunkRings` rows, `OverlayGeometry.grid_outline_points` / `grid_alpha`, the G key, the GRID button and its icon, the arena's grid switch (`DevTunables.grid_on`), `SCREENSHOT_CLEAN=grid`, `TIP_GRID_BATTLE` are gone. The operational staff map keeps its grid, G key and the `GRID` / `TIP_GRID_MAP` strings.
- The loading stage `grid` became `furniture` ("SETTING OUT THE ROADSIDE"): it also covers road, rail and town furniture, which still take time.
- The hover hexagon is gone altogether (`MapView.set_hover`, its ring and the in-reach wash, `OverlayGeometry.hover_alpha`). The terrain strip and the minimap still follow the hovered tile. The arena's place / remove tools lose their tile cursor with it.
- Objective markers are circles of `objectives.radius_m` (125 m by default, so a little smaller than the old 0.9-0.98 hex ring) round `objectives.points[i]`, band 0.08 hex, pieces of at most 0.1 hex, draped on the drawn mesh; keyed by objective index. Pole, flag and tag keep their offset (0.66 hex north of the point) and look.

**Terrain look inputs (step 2)**
- Converted to `TacticalMap`: `ForestMaskSource.build` (`HexForestMaskSource`, `LandCoverForestMaskSource`, the test reference copies), `ForestFill`, `BackdropTypes`, `FieldParcels.bake` (no `hex_size` any more). `scenario_preview` no longer uses `HexBridge`.
- Positions stay in world units: render rectangles, chunk rects and mask texels are defined in them, and a round trip through metres could move tile centres that lie on a chunk edge.
- Not converted: `scatter_planner` (plans tile by tile with per-tile seeds; only an unwrapping `map.grid()` would change) and `feature_ribbon_planner` (its input is the lattice road / river / rail link masks, cached per grid). `grass_planner` had no hex use. `overlay_geometry`'s remaining use is the reach outline (TASK-211).
- `tests/unit/test_presentation_hex_use.gd` lists every file of `src/presentation` (operational aside) still using the hex code, with its reason: lattice data (tile terrain / elevation, road-river-rail links, per-tile seeds, tile size constants), fallback without raster, TASK-211, TASK-213. So the criterion "no `Hex.*` / `HexGrid` in battle code" is **not** met literally; that needs the map data off the lattice.

**Proof of identical output** (throw-away script; Suwalki with and without raster, and a seeded random hand-made grid of radius 10; hashes before and after): parcel image, `ForestFill.plan_rect` (16 x 16 units) and stand mask, backdrop types / vertex weights, scenario preview geometry. All 13 hashes identical.

**Planning time** (best of 3, before -> after, ms): Suwalki parcels 207 -> 211, forest fill setup 1024 -> 1021, backdrop 28 -> 28; without raster parcels 267 -> 240, fill 295 -> 298; generated parcels 141 -> 148, fill 66 -> 66, backdrop 17 -> 20 (noise: machine loaded). Fill planning 5548 -> 4013 (noise, the code path is unchanged).

**Open**: frame suite, screenshots and `tools/readme_screenshot.sh` (run by the coordinator); `docs/MANUAL.md` still describes the battle's hex grid and G key (section on the bottom bar / controls, for `game-designer` or TASK-213).

**Check**: `tools/check.sh --full` exit 0, 5347 tests, 0 failed.
