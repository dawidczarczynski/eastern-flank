# TASK-204: Map edge and backdrop at real scale – no visible end of the map

- **Status**: done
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

All numbers: Suwałki, `true` preset, HIGH; frame rows RX 580, 1280x720, `tools/perf.sh --no-breakdown --windows`, camera `SCREENSHOT_FOCUS` east (52, 17, yaw -90), south (26, 35.5, 180), SE corner (52, 35.5, -135); build timings headless on the WSL box (noisy: parallel sessions used the CPU).

**Baseline (before any change, 2026-11-29)** – screenshots `.screenshots/t204/before_{east,south,corner}_{5,12,24}.png`, `before_ne_46.png`.
- Cause of the step, measured: not (a) / (b) / the seam. `TerrainSurface` returns **0 off the map on an authored map**: the highest land border tile (-4, 8), elevation 1.196, stays at 1.15–1.16 to 0.5 units from its centre, 0.54 at 0.75 and **0.00 from its hex edge on**; the lowest (19, 0), 0.159, drops from 0.17 to 0 the same way. The whole 6-unit off-map margin of the playable mesh is flat 0 and the ring starts there (its noise dips below the water plane: the dark "sea" in the before shots). Worst step over all land border tiles: 1.196. The map's land cover and colour rasters end ~0.05 units outside the hexes (no margin for the ring; `BattleCover.MARGIN` only applies to tactical cuts).
- Ring build (threaded): ground 1.14–1.62 s, `BackdropCanopy` 0.16–0.42 s, ring tile grid 9–30 ms, plus lazily planned CPU ring trees / bushes / rocks. Ring ground 16 472 vertices / 31 808 triangles (one mesh), canopy 31 808 triangles, map shell 79 182 triangles.
- Frame (avg ms, GPU ms, tris): east 1.2: 15.53 / 15.06 / 11.2 M; east 5: 28.42 / 27.88 / 26.0 M; east 24: 7.01 / 6.67 / 0.96 M; south 1.2: 9.93 / 9.55 / 3.0 M; south 5: 21.57 / 21.14 / 15.6 M; south 24: 6.92 / 6.58 / 0.70 M; corner 1.2: 9.55 / 9.19 / 2.6 M; corner 5: 19.74 / 19.38 / 10.3 M; corner 24: 6.65 / 6.30 / 0.60 M. **Already over 16.7 ms at 5 before this task** (east 28.4, south 21.6, corner 19.7: 10–26 M triangles of map forest / grass, not the ring).

**What changed** (ADR 0035; ARCHITECTURE "Terrain rendering", "The `true` ring")
- `RingSurface` (new, presentation subclass of `TerrainSurface`): map surface inside, triangulated DEM of tile elevations (linear barycentric, no plateau) over the map and virtual off-map tiles, blended inside border tiles from centre to edge. Under `true` MapView draws it for authored maps (generated maps keep their field, which already continues).
- `TheatreMargin` (new): finds the tactical layer holding an imported map (CRS + hex spacing; `suwalki` -> `suwalki_tactical`, frame shift (-25.11, -27.12)) or uses a cut's own layer; gives the virtual tiles' real DEM, the continued land cover (963 x 818 cells of 16 m, covers -26..81 x -28..62) and colour (layer read every 120 m, feathered 12 px into the map's 10 m raster; 1548 x 1308). `BattleCover.theatre_for_battle` + one line in `BattleController`. Made on a worker (`MapBackdrop.land_beyond_job`) while the main thread shapes the water.
- `MapBackdrop` (new, the backdrop code moved out of `MapView`, which was at its 1000-line limit): `ring_height` (the one ring height function), `forest_band`, `build_ground` (8 sector meshes under `true`), `build_shell`, plus the unchanged balanced canopy / scatter tiles. `BackdropMesh`: optional ring height callable filled on the worker pool, `mesh_height_at` (the drawn triangles), `sector_rects`, `build_sector_meshes`. `BackdropTypes.continuous` (look 1.0 / 1.0, no seam blend), `forest_at_point`. `MapView.off_map_value()` (1.0 under `true`; `TerrainChunks` uses it). `BackdropHeights.true_noise` (0.45 max, 0 within 2, full at 9 units; only where the DEM is not real).
- Forest: `ForestGround` (new: lattice heights continued by the ring raster, the impostor / compute height texture); `ForestField.setup(..., ground)`, `ForestField.impostor_reach`; `RealScaleVegetation.prepare / build_forest(..., forest_rect, ground)` with a separate stand-mask job over the tree band (shrubs keep the lattice mask). `ForestShell.build_arrays(..., step, cover_fn)`, `ForestShell.material()`, `RING_STEP` 0.5.
- Under `true`: no `_backdrop_ring` scatter (trees, bushes, rocks) and no `BackdropCanopy`.

**Per criterion**
- No raised step: worst over **all** land border tiles: step across the hex edge 0.067 (was 1.196), slope change over 1 unit each side 0.128 (≤ 0.15). The seam of the playable mesh and the ring shares vertices (0 step). Test `test_ring_suwalki.gd:test_no_raised_step_at_the_border` (highest + lowest border tile, hex edge and lattice seam).
- Ring continues the real DEM: within 2 units of the playable mesh worst |ring − layer DEM| 0.060 over 400 points; no noise where the DEM is real (Suwałki: the whole ring); the fallback noise is 0 within 2 units and ≤ 0.3 within 5 (test). The two DEMs (map tiles GLO-30, layer GLO-90) differ by mean 0.4 m, RMS 3.8 m, worst 27 m (a lake); the border-tile blend hides it.
- Outline: RMS of the drawn height vs the triangulated DEM over the border tiles' outer halves 0.015 (≤ 0.1); cover / forest / villages come from the continued raster, so no hex-shaped cut.
- Raster margin: cover and colour enclose the whole ring (verified; `BattleCover.MARGIN` unchanged); `shares_at` returns raster data at the 4 outer ring corners (test).
- Fallback beyond the raster unchanged (test with a small raster) and balanced golden test (`test_backdrop_golden.gd`, hashes recorded before the change, HIGH and LOW).
- `BackdropHeights` real DEM / edge clamp: tests above; with no layer the virtual tiles copy the nearest map tile (+ `true_noise`).
- Ring trees: `ForestField` over the tree band. **Review fix:** the band is measured from the *clamped camera target* – `CameraMath.clamp_target` keeps the target CLAMP_MARGIN 2 *inside* the hexes and the playable mesh reaches EXTENT 6 beyond them – so it is the playable mesh grown by R_imp 12.22 − 2 − 6 = 4.22 -> 4.5 units (whole RING_STEPs), not the whole ring (first version: 14). Rule 9: on a level without `backdrop_scatter` the reach is the full-tree band end (2.2 units) -> grow 0 (no ring trees, shell only); LOW builds no forest at all today. Ring / map density at the east and south border 1.012 / 0.989 (±15 %, test on planned trees per stand-mask area). No CPU ring trees (count 0, test); no impostor chunk beyond the band and every ring point beyond it at least R_imp from any clamped target and past the shell's fade-in (test); forest cells across the band edge drawn by impostors or the shell (test; ≤ 2 % slivers narrower than the shell's 72 m step have no crown).
- One stand mask: `prepare` builds the stand mask once over the band and crops it to the lattice for the shrubs (`RealScaleVegetation.crop_mask`), instead of a second job.
- Ring shell sectors no longer overshoot: `ForestShell.build_arrays` counted ceil(14.000005 / 0.5) = 29 cells for a 28-cell sector (float rounding), so a sector reached half a cell into its neighbour / the map shell; now whole cells (−1e-3), test that every ring shell vertex stays in its sector and outside the map shell rectangle.
- Thread safety: `BackdropTypes.forest_at_point` (ring shell workers) reads only the cached border shares (every key it derives is one of `BackdropMesh.border_keys()`, which are pre-filled: the nearest border point lies on the playable rectangle's edge, so ca ∈ {0, inner.x} or cb ∈ {0, inner.y}); an unknown key now reads as no forest instead of filling the cache from a worker.
- `TheatreMargin` lookup on the main thread (`BattleCover.theatre_for_battle`: the `data/maps` folder scan, `layer.tres` load, the cut rectangle): 0.8 ms on Suwałki; everything heavy (chunk loads, cover, colour, DEM) runs in the worker job.
- Shell: ring shell over all ring forest cells (test), sharing the map shell's material (near_fade, coverage); "cross-fade" is the existing near_fade / coverage, no extra pass. Ring shell 12 412 triangles, 8 pieces, no shadow = **10 %** of the map shell (122 472; the map shell grew from 79 182 because the off-map margin now has real forest).
- Split: ring ground 8 sector meshes (16 704 vertices / 31 808 triangles total), ring shell 8.
- Build cost: theatre job 0.56 s cover + colour, 0.08 s DEM, on a worker overlapping the water shaping (0.5 s); main-thread wait 0–0.86 s measured (0 on an idle machine; it is one worker task, so a loaded machine queues it – 14 s once while a Windows render ran in parallel). Ring ground 1.2–1.6 s (same as before), forest ground 42–114 ms, ring shell 95–206 ms, ring stand mask on a worker during `prepare`. `BackdropCanopy` and the CPU ring scatter are gone.
- Memory (extra; first version, the band now narrower): stand mask 7.0 MB over the whole ring (was 3.1 MB over the lattice; with the 4.5-unit band 2368 x 1856 = 4.2 MB), forest ground 0.44 MB, colour 5.8 MB (RGB8, was 1.2 MB), cover 0.75 MB: ~10 MB extra, ≤ 32 MB.
- Frame after (avg / GPU ms, tris): east 1.2: 17.32 / 16.92 / 12.7 M (+1.8); east 5: 29.24 / 29.15 / 27.0 M (+0.8); east 24: 7.48 / 7.09 (+0.5); south 1.2: 11.99 / 11.62 / 4.4 M (+2.1); south 5: 22.69 / 22.30 (+1.1); south 24: 7.09 / 6.72 (+0.2); corner 1.2: 11.58 / 11.41 / 3.9 M (+2.0); corner 5: 20.46 / 20.10 (+0.7); corner 24: 6.62 / 6.28 (0). **Not met: at the closest zoom over an edge the ring adds ~2 ms** (the ring now has real GPU forest within the impostor range where it had sparse CPU trees: +1.4 M triangles) – the same cost as looking at the map's own forest; options for a follow-up: a band of CLAMP_MARGIN + R_imp measured from the map's hexes instead of the playable mesh (~8 units narrower, impostors only), or impostor thinning in the ring. The 16.7 ms row criterion fails at 5 already in the baseline (map content).
- Grass / shrubs (rule 6): not extended. The camera target is clamped ≥ 2 units *inside* the map hexes and the playable mesh reaches 6 units beyond them, so the ring is ≥ 8 units from the target; shrubs reach 600 m (4.2 units) and the near grass less, so they cannot reach the ring.
- Water: rivers do not continue past the map (WaterTerrain covers the map only); off-map lakes are flat ground at the layer's lake level with the satellite's water colour. Follow-up needed (extend WaterTerrain / WaterField over the margin – core, gameplay-engineer).
- Outer end: no rim or cut at 5 / 12; at 24 over a corner and at the widest zoom (46) the ring's rectangle still reads as a soft edge where the landscape gives way to the haze (the ring stays 14 units, widening it is out of scope); the white dotted outlines beyond the ring at 46 are pre-existing (in `before_ne_46.png` too) – follow-up.
- Camera clamp: unchanged in code. Widest zoom (46) looking out over the NE / SW corners shows landscape out to the haze. **Finding:** at 46 looking *inwards* over the SE corner (`after_inward_46.png`) the camera stands ~40 units outside the map, beyond the 14-unit ring: the foreground is the hazed water plane with the ring's corner as a V-shaped edge – the same in the baseline geometry (the ring was never wider). Not fixed here (widening the ring / clamping the camera position are out of scope); follow-up: clamp the camera position (not only the target) to the ring, or a cheap far plane beyond it.
- Luminance strip criterion (32 px each side of the border): not measured – the border's screen position is not known to the screenshot tool; by eye (`after_*` vs `before_*`) the hex step and the olive plain are gone. Human check.

**After the review fixes (narrow band, one mask, shell sectors)** – frame avg / GPU ms (Δ avg vs baseline): east 1.2: 17.29 / 16.91 (+1.76); east 5: 29.33 / 28.95 (+0.91); south 1.2: 11.27 / 10.91 (+1.34); south 5: 22.69 / 22.32 (+1.12); corner 1.2: 11.54 / 11.16 (+1.99); corner 5: 20.51 / 20.10 (+0.77). The narrower band barely changed it, so the band was not the cause. A paired breakdown at corner 1.2 (baseline snapshot vs now, same run, `tools/perf.sh --only=...`; rows "forest shell", "ring shell", "forest field" added to `tools/perf_profile.gd`): frame 9.79 -> 11.15 ms (+1.36). Of that, the forest field (impostors + full trees) costs 0.47 -> 1.46 ms (324 k -> 1001 k triangles), map trees 0.10 -> 0.41, the terrain 1.98 -> 2.59. The backdrop ground went 0.64 -> 0.32, the ring shell costs ~0, and the old canopy (0.13) is gone. The new cost is mostly the **real forest in the playable mesh's 6-unit off-map margin**, which had no land cover before (edge-clamped raster), and the 4.5-unit band, both seen at full density from the edge. Run-to-run spread is ~0.5 ms.

**Open / not met / not measured**
- Ring frame budget ≤ 1.5 ms: borderline. The paired measurement is +1.36 ms at corner 1.2; the unpaired rows give +1.3–2.0 ms at 1.2 and ≤ 1.1 ms at 5 / 24. Options: impostor thinning off the map, or a lower density in the off-map margin + ring.
- Rows ≤ 16.7 ms: fail at 5 already in the baseline (map content).
- Luminance strip criterion (32 px each side of the border): not measured.
- Outer end: at 24 over a corner and at the widest zoom the ring's rectangle reads as a soft edge into the haze. Looking inwards from outside the ring at 46 shows the hazed water plane (pre-existing, dotted outlines too).
- Water does not continue past the map (follow-up, core).

**Not verifiable by the agent**: motion (pop-in of ring impostors / shell hand-over while panning), the seam of the colour feather at all angles, the real-GPU cost in play, lowest pitch at every yaw.
