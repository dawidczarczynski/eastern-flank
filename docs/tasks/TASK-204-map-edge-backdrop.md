# TASK-204: Map edge and backdrop at real scale – no visible end of the map

- **Status**: ready
- **Layers**: presentation (`BackdropMesh`, `BackdropTypes`, `BackdropHeights`, `BackdropCanopy`, `ForestShell`, `TreeField`, `MapView`), data (`TacticalLayer` / `LandCover` margin beyond the playable rect)
- **Depends on**: TASK-135, TASK-108g, TASK-190, TASK-192b, TASK-189 (all done)
- **Sections**: ARCHITECTURE "Real-scale vegetation", "Chunked lazy world"; docs/GPU_SCATTER_PATTERNS.md (read first); ADR 0024, 0026, 0027, 0028, 0031, 0033; TASK-217 / 221 / 224 (GPU layers whose area the ring extends); TASK-052 (backdrop ring); look reference (TASK-190)
- **Model**: opus (data beyond the playable rect, LOD of a large ring, seams)
- **Tags**: battle-look

## Goal

The end of the playable map does not show: the landscape continues past it as real terrain with the same forests, colours and haze, and fades into the horizon – instead of dense forest stopping at a line in front of a flat, featureless olive plain with a few dots for trees (human, 2026-11-21; `.screenshots/edge/east_edge_a.png`).

**Top requirement (human, 2026-11-23: "above all, the map border must not be hexes like now, raised up like rocks")**: the terrain must not end in a hex-shaped, raised step (a rock-like wall of border hexes above the ring). Heights are continuous across the border and the border outline follows the landscape, not hex edges.

## Decisions (human interview, 2026-11-23)

0. The map border is not a hex-shaped raised step: heights continue smoothly across it and the outline follows the landscape (see the first criterion).

1. Ring width stays `BACKDROP_WIDTH` = 14 units (~2 km); haze (TASK-190) hides the far end.
2. Where no real data exists beyond the theatre layer, keep the current fallback: border copy of the tiles with the same fade.
3. Ring trees: tree impostors (GPU-placed, ADR 0027) in the inner part of the ring up to the impostor range, canopy shell (`BackdropCanopy` / `ForestShell` look) beyond; no step in density, colour or brightness at the map border.
4. Camera clamp stays (`CameraMath.clamp_target`, `CLAMP_MARGIN` 2.0 in `camera_rig.gd`); only verify, change code only if a void shows.

## Already in place (do not redo)

- `BackdropTypes` continues the real land-cover raster beyond the cut (`shares_at` / `forest_at` / `ring_type` via `CoverLook`, TASK-108g, ADR 0028; `LandCover.for_map` takes a margin for the backdrop) and falls back to border-tile copies outside the raster.
- Cause of the rock-like hex step (code read, to confirm by measurement as the first step of the task): the seam itself has no crack (`BackdropMesh` inner row = `TerrainLattice` border heights). The step comes from (a) `TerrainSurface` on authored/real maps: heights flatten around each tile centre (`_CORRECTION_FULL` 0.35, smoothstep blend of 3 centres), so border hexes read as plateaus whose outline is the hex edge; (b) `BackdropHeights.height` does not continue the surface outward: it repeats the nearest border height, eases towards `MEAN_LEVEL` 0.35 (60 % by 12 units) and adds noise of ±`NOISE_AMPLITUDE` 1.1 fading in over 5 units, so a high border hex stands above a lower ring; (c) the ground / forest / village cut follows border hex outlines. The criteria target these three.
- The remaining visual problem: flat olive ring, sparse dots for trees (`BACKDROP_SCATTER_REACH` 4.0 units), ring `BACKDROP_VALUE` 0.85 / `BACKDROP_SATURATION` 0.7 make the border visible, hard step against the dense map forest.

## Performance-led design (refinement 2026-11-29)

Since this task was written, TASK-217 / 221 / 224 made the near world GPU-placed and camera-centred (ADR 0027, 0033, docs/GPU_SCATTER_PATTERNS.md). The best-looking *and* cheapest ring reuses those systems over a larger area. It does not build a second backdrop pipeline. Code read 2026-11-29:

- `ForestField.setup(..., area, ...)` gets the playable mesh rect: GPU impostors and full trees stop exactly at the border. The ring has its own older path: CPU `ScatterPlanner` trees up to `BACKDROP_SCATTER_REACH` 4.0 (`_backdrop_ring`, `BACKDROP_SCATTER_DENSITY` 0.5), then `BackdropCanopy`. Two pipelines with different density, colour and fade cause the visible step.
- `BattleCover.MARGIN` = `MapView.EXTENT + BACKDROP_WIDTH + 2.0` already: land cover and satellite colour cover the ring. Verify this. Do not raise it again.
- The camera target never goes more than `CLAMP_MARGIN` 2.0 past the map. So every ring point farther than `CLAMP_MARGIN + R_imp` from the map (R_imp = the largest impostor band end, `ForestField.max_ranges().y`) is only ever seen from beyond the impostor range. That part needs no per-tree data at all.

Design rules (deviate only with a measured reason, recorded in the notes):

1. **Measure first.** Before you change anything, record a baseline: frame time (`tools/perf.sh --windows`, rows for east / south / corner edge at 1.2 / 5 / 24), ring build ms (`ChunkManager.stats()` and the backdrop / canopy build timings), ring vertex and triangle counts, and the before screenshots. Then confirm the cause of the border step (a / b / c in "Already in place") by measurement: the height profile across the border on the highest and the lowest border hex.
2. **One height source for everything in the ring.** Ring heights come from one function, the tactical-layer DEM tiles beyond the cut run through the same `TerrainSurface` smoothing, with the per-tile correction (`_CORRECTION_FULL`) eased to 0 over the outer playable hexes and the off-map margin. This removes the plateaus at the border. Evaluate it **once, on the worker pool**, into a height raster at ring lattice resolution (~75 µs per `TerrainSurface` call in GDScript, so it must not run per consumer). The ring mesh, the forest height texture (`ForestFill.height_image` extended to the outer rect), the shell and `BackdropSurface` all read that raster. The ground, trees and canopy cannot disagree, and the work is never repeated. Edge-clamp plus noise stays only where the layer has no DEM.
3. **Ring trees = the existing GPU forest over a larger area, no new layer.** Under `true`, extend `ForestField`'s area (stand mask, coverage image, impostor chunk list) from the playable rect to `rect.grow(CLAMP_MARGIN + R_imp)` (the "tree band"). Same hash, same species, same density, same band hand-over, so the ±15 % density criterion holds by construction. Cost scales with trees in view range, not with ring area (ranges already follow the view). Under `true`, remove the CPU ring scatter trees (`_backdrop_ring` trees, `BACKDROP_SCATTER_*`): they are a per-instance CPU plan and the CLAUDE.md budget forbids that. Keep them for `balanced` / LOW.
4. **Beyond the tree band, only the canopy shell.** One shell look: `ForestShell` extended over the ring (or `BackdropCanopy` driven by the same cover raster, coverage texture and `near_fade`, whichever is cheaper to build; state which). The hand-over to impostors is the existing `near_fade`, judged by the same per-tree quantity, with no extra cross-fade pass. Build the outer ring shell at a coarser step than `ForestShell.STEP` 0.125 (0.25–0.5; it is seen from far away only), on the worker pool, and record its triangle count. Target: ring shell ≤ 25 % of the map shell's triangles.
5. **Ground: same material, no extra pass.** The ring already uses the terrain material (satellite colour, splat, WaterField). Under `true`, set the ring value / saturation factors to 1.0 (no desaturation) and let haze (TASK-190) do the distance falloff. Retune only if the screenshot criterion fails. Remove the off-map look blend (`OFF_MAP_VALUE`, `BACKDROP_FADE`) under `true`, because it marks the border. Real water that crosses the border continues in the ring through the same WaterField (extend its extent if needed). If that is not possible, record the finding and open a follow-up; do not draw a separate water mesh in the ring.
6. **Grass / shrubs (TASK-217 / 224 layers) in the ring:** extend their area only as far as their own view-following range can reach from the clamped camera (rect grown by `CLAMP_MARGIN` + their max range). Beyond that, the terrain's far grass tone covers it. No new data.
7. **Villages / buildings in the ring:** ground tone and satellite colour only (no building geometry) unless a building far LOD exists. The hex-shaped village cut must still be gone: the cover raster decides, not the hex type.
8. **Draw calls and culling:** split the ring mesh (and the ring shell) into 8 sectors (4 sides, 4 corners) or reuse ring chunks so frustum culling drops the part behind the camera. Ring meshes cast no shadows (already). Ring impostors cast shadows only inside the shadow distance, as on the map. No transparency for the outer end: it ends in fog plus a skirt that dips below the horizon line, not an alpha fade.
9. **Quality levels:** `true` + HIGH gets everything above. Under `true` + MEDIUM / LOW quality the tree band shrinks to `CLAMP_MARGIN` + full range (shell beyond), so the ring cost scales with the quality level. `balanced` / LOW presets stay byte-identical (golden test).
10. **No new per-chunk CPU plan above ~20 ms** (CLAUDE.md). Any one-time ring work (height raster, shell arrays, masks) runs on `WorkerThreadPool` behind the loading screen (`ChunkManager.loading = true`), and its ms are recorded.

## Acceptance criteria (testable)

- [ ] No hex-shaped raised step at the border: on Suwałki border hexes of differing elevation (test picks the highest and the lowest border hex), the height difference between the last playable mesh vertex row and the first ring row is ≤ 0.1 world unit, and the slope across the seam (|Δh| per unit over 1 unit each side) differs by ≤ 0.15.
- [ ] The ring continues the real DEM outward (or, outside the DEM, extrapolates the border slope) instead of repeating the border height: max |ring height − DEM| ≤ 0.1 within 2 units of the border; noise at the border is 0 and eases in only beyond 2 units, amplitude ≤ 0.3 within 5 units (constants may change; `balanced` / LOW keep today's values).
- [ ] The border outline follows the landscape: the height field within 1 unit of the border has no hex-edge plateau (variance of the height along the border line vs. a hex-agnostic smoothed DEM ≤ 0.1 unit RMS; test on Suwałki), and forest / ground cover crosses the border without a hex-shaped cut.
- [ ] On Suwałki the land-cover raster margin (layer cut margin; `BattleCover.MARGIN` already = EXTENT + 14 + 2, verify only) is ≥ `BACKDROP_WIDTH` (14 units) on all four sides; a test asserts `shares_at` returns raster data (not the fallback) at the outer ring corner points.
- [ ] Where the raster does not cover a ring point (synthetic map at the layer edge), `BackdropTypes` returns the border-tile copy and the fade is identical to today (test, fixed seed).
- [ ] `BackdropHeights` uses real DEM beyond the playable rect where the layer has it (max |height − DEM| ≤ 1 height step at 20 sample points in the ring); outside the DEM it keeps edge-clamp plus noise (test; state the finding in the notes).
- [ ] Tree impostors cover the ring from the map border out to the impostor range (ADR 0027), placed on the GPU with no per-tree nodes; ring forest cells have tree density within ±15 % of the adjacent map cells at the border (test on planned counts).
- [ ] Beyond the impostor range the canopy shell (`BackdropCanopy` / `ForestShell`) covers the ring forest cover; the two zones overlap with a cross-fade, no gap (test: every ring forest cell is covered by impostors or shell).
- [ ] No step at the border: mean luminance of a 32 px strip on each side of the border differs ≤ 10 % at distances 5, 12 and 24 over the east, south and a corner edge (screenshot crop comparison).
- [ ] Ground colour and detail continue across the border: satellite colour / ground splat (TASK-192b) covers the ring; `BACKDROP_VALUE` / `BACKDROP_SATURATION` retuned (target values written in the notes) so the border is not visible at 5, 12, 24.
- [ ] The hex-shaped cut of forest, bare ground and villages at the border is gone; the hex overlay may end at the border, the landscape may not.
- [ ] The ring's outer edge ends in haze (TASK-190) and sky: no rim, seam or hard cut at any camera height and yaw; checked at the lowest pitch.
- [ ] Camera clamp unchanged (verify only): at the widest zoom over all four edges and four corners the view shows landscape to the horizon, no void (screenshots); code changes only if a void shows, and then recorded in the notes.
- [ ] Ring planning stays off the main thread and chunked (ADR 0024): memory and plan cost of the ring recorded; frame time at 1.2 / 5 / 24 over the east, south and a corner edge ≤ 16.7 ms (RX 580, `true`, HIGH, 720p).
- [ ] Baseline recorded before any change (frame time rows, ring build ms, ring vertex / triangle counts, screenshots) and compared in the notes with the result.
- [ ] Ring cost budget (RX 580, `true`, HIGH, 720p, worst case = corner at widest zoom and lowest pitch, plus inside the ring forest at 1.2): ring adds ≤ 1.5 ms GPU frame time over the baseline. Ring load cost ≤ +300 ms wall time behind the loading screen, all off the main thread. Extra memory ≤ 32 MB (stand mask, height raster, shell). All three are recorded in the notes.
- [ ] One ring height raster is the only height source of the ring mesh, ring trees and ring shell (test: the three agree within 1e-4 at 20 ring points); `TerrainSurface` is not called per consumer.
- [ ] Under `true` there is no CPU-planned ring tree (`_backdrop_ring` / ScatterPlanner trees in the ring = 0, test). The ring trees are the `ForestField` impostors / full trees over the tree band (`rect.grow(CLAMP_MARGIN + R_imp)`), and no forest cell beyond the tree band has per-tree mask data (test on the mask extent).
- [ ] The ring mesh and ring shell are split so that frustum culling works (≥ 4 pieces); the outer ring shell's triangle count ≤ 25 % of the map shell's (recorded).
- [ ] `balanced` and LOW look unchanged apart from the shared data path (golden test of the backdrop output, existing values compared).
- [ ] Screenshots Read: four edges and a corner at 5 / 12 / 24 before and after, compared with the reference views (human, 2026-11-21).

## Assumptions

- **[ASSUMPTION]** If the layer cut margin is shorter than 14 units, it is raised to cover the ring (bigger layer cut, accepted memory cost recorded in the notes).
- **[ASSUMPTION]** Only the `true` preset gets the new ring trees and ring colour retune; `balanced` / LOW keep today's look.
- **[ASSUMPTION]** Retuned value / saturation may become per-preset constants in `map_view.gd`; any balance-like numbers stay in constants next to the existing `BACKDROP_*`, not in game rules.
- **[ASSUMPTION]** No GDD change: no rule changes.

## Playtest (for the human)

0. Look at every edge and corner from low pitch: the border is not a rock-like wall of hexes; the ground rises and falls smoothly into the ring.
1. `true` preset, Suwałki: pan to every edge and corner at several zooms – the landscape continues, forests and fields do not stop at a line, the far end fades into haze.
2. Zoom to the widest view over an edge and a corner: no flat plain, no hard rim, no void.
3. Switch to `balanced`: look is as before.

## Player manual

None (look only).

## Out of scope

- Making the ring playable; the operational map's own borders; terrain outside the theatre layer (falls back to the border copy); widening the ring or the camera clamp.

## Implementation notes

_Filled in by the agent when done._
