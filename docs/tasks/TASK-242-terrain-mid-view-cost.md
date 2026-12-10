# TASK-242: Terrain cost at the `mid` view – lake bed, coarser far texels, every chunk baked

- **Status**: to playtest
- **Layers**: presentation (`TerrainMacro`, `TerrainMacroSlots`, `terrain.gdshader`, `terrain_material.gdshaderinc`, `GraphicsQuality` / look-preset keys)
- **Depends on**: TASK-235 (done)
- **Sections**: ADR 0036 (decision 5); ADR 0038 (terrain macro bake); docs/GPU_SCATTER_PATTERNS.md not needed
- **Model**: opus
- **Tags**: battle-look, perf-scale

## Goal

Finish TASK-235's missed target (≥ 1 ms saved at `mid`; terrain row 2.55 -> 2.48 ms): at the `mid` suite view the terrain row ("without terrain saves", `tools/perf.sh` breakdown) is ~2.5 ms of a 14.1 ms frame (docs/perf/history.csv, 2026-12-10, eecdbdf: 657 draws, 3038 k tris, 2 hitches, 45 compiles; RX 580, HIGH / fsr2_quality, 1920x1061). Most of it is near ground and the lake bed seen through transparent water, both on the full material; only 32 of 63 Suwałki chunks fit the 128 MB macro budget at 2 m a texel. The look stays the same.

## Levers (all in scope; measured one at a time)

- (a) Lake bed under deep water reads the macro texture or a cheap bed material, not the full ground material.
- (b) Coarser texels (4–8 m) for the farthest chunks, so all 63 Suwałki chunks get a bake within the 128 MB budget.
- (c) Cheaper near material where detail is sub-pixel: per-pixel LOD of anti-tiling and crop rows by screen-space derivative.
- (d) Closer macro band 300–400 m. TASK-235 measured only −0.19 ms (2.48 -> 2.29) with a softness risk in motion: **last resort, only if (a)–(c) fall short**; the notes must say whether it was used.

## Acceptance criteria (testable)

- [ ] Baseline first: the `mid` terrain row and `mid` avg / draws are re-measured on the current HEAD (`tools/perf.sh --suite`, 2 runs) and written in Implementation notes before any change; all targets below are against this row.
- [ ] Layer budget: `mid` terrain row ≤ 2.5 ms (from 2.70 re-measured; lowered from ≤ 1.5 ms on 2026-12-10, see Decisions).
- [ ] `mid` avg not above the re-measured baseline (lowered from a ≥ 0.8 ms drop on 2026-12-10); draws at `mid` ≤ baseline + 10 %.
- [ ] (a) Pixels under deep water (lake depth > `bed_depth` below the water level, data key) run no `ground_surface` layer blend: they read the macro texture or a bed material of ≤ 3 texture reads; bed colour, depth darkening (`bed_darkening`) and the shoreline blend look as before.
- [ ] (b) Texel size per chunk tier is data (`terrain_macro_texel_m` becomes a tier list, e.g. near 2 m / far 4–8 m, with the near-slot count or distance in data); on Suwałki all 63 chunks have a finished bake after loading (`TerrainMacro.stats()` baked = 63, none left on the full material).
- [ ] (b) VRAM: arrays + the loading's bake pairs ≤ 128 MB at the loading peak (`stats()["peak_mb"]`), and the in-play figure is recorded in the notes.
- [ ] (b) Slot sizing and budget math per texel tier are pure logic with tests in `tests/unit/test_terrain_macro.gd`: slot size and bytes for 2, 4 and 8 m; capacity per tier for a 128 MB budget; a tier mix that does not fit gives fewer near slots, never > 128 MB; a chunk crossing from the far to the near tier is re-baked and its old slot freed.
- [ ] (b) The hand-over between a 2 m chunk and a 4–8 m chunk shows no seam: the band / phase uses the same share for both (test: `share()` is independent of the tier) and the tile compare below stays within threshold.
- [ ] (c) Anti-tiling and crop rows are skipped per pixel when their screen-space footprint is below a data threshold (derivative of the world position; GPU only, no CPU work); near ground at close range (`crop_field`, `shore`, `in_forest`) is unchanged.
- [ ] New switches are data keys in `GraphicsQuality` / the look preset (default on at HIGH + `true` scale, except the anti-tiling footprint LOD, which stays off: it changed tiles by > 2 % for no measurable gain); LOW and the board scale are unchanged (their screenshots and `perf.sh` rows do not move).
- [ ] Look: `tools/tile_compare.sh` before / after (clouds frozen with `SCREENSHOT_FREEZE_CLOUDS=1`) at `mid`, `shore`, `overview`, `in_forest` and `crop_field`: max 64 px tile difference < 2 %, 0 tiles ≥ 2 % (the TASK-235 shore noise of 4 % from reeds / water animation is checked against two macro-off runs, as there).
- [ ] No view in the suite gets worse: `overview` terrain row not above its re-measured baseline (2.03 ms on HEAD; the 1.44 ms from TASK-235 no longer holds), other views pass the `--compare` thresholds (avg ≤ baseline + 0.5 ms; GPU numbers drift ~0.3 ms between sessions, TASK-235).
- [ ] The notes list the measured `mid` terrain-row gain per lever (a, b, c, and d if used) so it is visible which pulled weight.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Suwałki, `true`: fly over the lakes at mid distance (zoom as in the `mid` view): the lake bed colour, its darkening with depth and the shoreline blend look as before.
2. Pan quickly across the map, stop, and pan again: no softness, pop or flicker where the ground changes to the baked one (near band 450–600 m) and no seam between near and far texel tiers; no stutter while panning.
3. Zoom slowly from close to wide over fields and forest edges: no band where the cheaper near material takes over, crop rows and anti-tiling still look right close up.
4. Look at the far half of the map: it now has the baked ground too (same look as before).
5. After a long pan, stop: a near chunk that lost its 2 m slot to a nearer one runs the full material until its 4 m bake lands (a few frames after the camera stood still 15 frames). Look for a pop or a hitch at that moment.

## Player manual

none

## Out of scope

- Forest / impostor shadows (TASK-248).
- New suite views.
- Lowering the render scale or quality levels.

## Decisions

- 2026-12-10 (human interview): target is terrain row at `mid` ≤ 1.5 ms (finishes TASK-235's ≥ 1 ms saving); re-measure the baseline first.
- 2026-12-10: all four levers are in scope; the closer band (d) is the last resort only.
- 2026-12-10 (human, after implementation): the ≤ 1.5 ms target is out of reach without a visible trade-off (the rest is near ground within ~200 m, depth prepass and terrain shadow casting); the target is lowered to the achieved ~2.45 ms and the task closes without a follow-up. The look-changing levers (terrain shadows only in the first cascade, anti-tiling LOD at 0.06 m) are not pursued.
- 2026-12-10: the look stays unchanged (tile compare within 2 %, bed colour / darkening / shoreline match); the human judges in playtest.
- [ASSUMPTION] Levers follow the GPU-first rule and live in data (`GraphicsQuality` / look-preset keys), not code constants; LOW and the board scale are unchanged.
- [ASSUMPTION] `--compare` exit 0 means no view gets worse; near ground stays full quality.
- [ASSUMPTION] Unit tests cover new pure logic (slot sizing per tier, budget math) in `tests/unit/test_terrain_macro.gd`.

## Implementation notes

**Result: the 1.5 ms layer budget is NOT met.** The `mid` terrain row went from 2.70 to ~2.45 ms (−0.25), `mid` avg −0.15 ms; `shore` avg −0.7 ms (the lake bed); every Suwałki chunk is now baked. The rest of the `mid` terrain cost is the near ground inside ~200 m of the camera, which no lever of this task can make cheaper without a visible change (see "Why not more").

**Baseline** (HEAD de7ac31 + this task's docs only, 2 runs of `tools/perf.sh --suite`; breakdown `tools/perf.sh --only=terrain`):

| view | avg ms (2 runs) | draws | terrain row ("without terrain saves") |
|---|---|---|---|
| suwalki mid | 14.06 / 14.13 | 657 | 2.70 ms |
| suwalki overview | 8.34 / 8.33 | 370 | 2.03 ms |
| suwalki shore | 13.15 / 13.33 | 645 | – |

The `overview` row is 2.03 ms on HEAD already, not TASK-235's 1.44 (later tasks); it is compared against this baseline.

**What was done**
- (b) Texel tiers. `terrain_macro_texel_m` is a tier list (`[2.0, 4.0]`), `terrain_macro_tier_slots` (`[32]`) the near tier's wish. `TerrainMacroSlots.tier_capacities` gives the last tier every other chunk of the map and moves near slots to it until the budget holds; on Suwałki 21 x 2 m + 42 x 4 m. Slots are global numbers (the near tier first), so the R8 table stays; one pair of arrays per tier. A 4 m bake renders into the first 305 columns of the same 593-wide strip viewports. A chunk moving to the near tier keeps its far slot until its new bake landed, then frees it. The shader picks the arrays after computing the share (one share for both tiers). ADR 0038 amended.
- (a) Lake bed. A pixel more than `terrain_bed_inset_m` (2 m) inside a lake's outline (beyond the shoreline blend, where the water paint covers 94 % of it) reads the macro texture, or without a bake `bed_surface`: the strongest layer's last mip, albedo + roughness / AO (2 reads); no layer blend, no detail stage. Deviation: the real-water maps set `water_level` = -1000 (the water surface shader darkens the beds), so "depth below the water level" does not exist on Suwałki; the inset into the lake outline (water field) is the depth proxy. `bed_darkening` is untouched (it is off on these maps anyway).
- (c) Crop rows skip their row maths (plant mask, ridge slope) wherever they are already their mean: a row under `row_fade.y` px or beyond `row_distance_m.y` (data, footprint by the position's derivatives; exactly the same result, the bake included). An anti-tiling footprint LOD (the variant photoscan faded out by footprint) was tried and **removed**: at 0.1 m it saved nothing measurable at `mid` and moved 64 px tiles by up to 3.5 %; at 0.25 m still 2.2-2.5 %; at 0.06 m it saved ~0.4 ms but shows the base layer's tiling.
- (d) **Not used.** Measured again (whole map baked): band 300-400 m −0.16 ms, 200-300 m −0.27 ms, macro everywhere −1.35 ms; the first two are too little for the softness risk of 2 m texels that close.
- Data keys in `GraphicsQuality` (HIGH; LOW off) and `TerrainGround.set_cheap_ground` (`true` preset only, so LOW and the board scale keep the full material). `TERRAIN_CHEAP_OFF=bed` (tools/terrain_macro_debug.gd, after the build) switches the lake bed path off; the `tiers` / `lod` switches used for the measurements below were removed with the review clean-up (a tier switch cannot be applied after the build); `SCREENSHOT_FREEZE_WIND=1` stops the wind for compares. Tests: 7 new in `tests/unit/test_terrain_macro.gd` (slot size / bytes at 2, 4, 8 m; all 63 chunks in 128 MB; a mix that does not fit gives fewer near slots; far -> near crossing re-bakes and frees the old slot; share independent of the tier; preset keys; the bed path is the drawn ground's only).

**Per-lever `mid` terrain row** (80-frame breakdowns; run-to-run noise ±0.1-0.15 ms):

| state | mid terrain row | overview terrain row |
|---|---|---|
| baseline | 2.70 | 2.03 |
| + (b) tiers | 2.43 | 1.82 |
| + (a) lake bed | 2.42 (bed alone toggled in one run: 0.19) | 1.83 |
| + (c) rows (LOD off) | 2.30 / 2.49 / 2.44 (3 runs) | 1.91-1.98 |

Breakdown experiments at `mid` (each switched off on the material, after a + b): parcels 0.54, anti-tiling 0.45-0.61, terrain shadow casting 0.36-0.46, detail 0.21, far scale cross-fade 0.20, crop rows 0.20, height blending 0.18, grass tone 0.18.

**VRAM** (`TerrainMacro.stats()` after loading): arrays 114.7 MB (21 x 3.59 + 42 x 0.94), loading peak with the three bake pairs **127.1 MB ≤ 128**, in play (one pair) 118.9 MB. **Baked 63 of 63**, pending 0 (`baked_per_tier` [21, 42]); loading bakes 65 frames (~1.1 s) instead of 39.

**Look** (`tools/tile_compare.sh`, clouds and wind frozen, 1280x720; "before" = this code with the bed, tier and LOD switches off (the switches of the measurement runs), which is HEAD's path – checked against a HEAD shot: overview 0.06 %, mid 0.22 %):

| shot | full picture | vegetation hidden (ground only) |
|---|---|---|
| overview | 0.01 %, 0 tiles | 0.01 %, 0 |
| mid | 0.88 %, 0 tiles | 0.19 %, 0 |
| shore | 2.20 %, 1 tile (16, 9) | 0.09 %, 0 |
| in_forest | 12.6 %, 13 tiles | 0.00 %, 0 |
| crop_field | 0.29 %, 0 tiles | 0.00 %, 0 |

The full-picture differences at shore / in_forest are near trees: two runs of the same code differ by 2.3 % (4 tiles) at in_forest and other pairs of identical-ground runs by 12-22 % (a close birch changes between runs: tree LOD / sway, not wind); with the vegetation hidden every view is ≤ 0.19 %. Shots in the scratchpad were not kept in the repo.

**Suite** (`tools/perf.sh --suite --compare`, 3 runs, exit 0 each; the third `--record`ed):

| view | baseline avg | after (3 runs) | draws | k tris | hitch ms / hitches / compiles (recorded) |
|---|---|---|---|---|---|
| default_battle overview | 6.74 / 6.79 | 6.85 / 6.87 / 6.86 | 303 | 165 | 8.13 / 0 / 0 |
| suwalki overview | 8.34 / 8.33 | 8.34 / 8.31 / 8.27 | 370 | 408 | 9.20 / 0 / 0 |
| suwalki mid | 14.06 / 14.13 | 13.97 / 13.96 / 13.90 | 657 | 3038 | 35.42 / 2 / 45 |
| suwalki shore | 13.15 / 13.33 | 12.71 / 12.72 / 12.66 | 645 | 3045 | 23.34 / 0 / 0 |
| suwalki in_forest | 14.08 / 14.10 | 14.19 / 14.39 / 14.38 | 591 | 4744 | 31.89 / 2 / 0 |
| suwalki crop_field | 12.64 / 12.49 | 12.58 / 12.66 / 12.75 | 473 | 1854 | 29.14 / 2 / 0 |
| suwalki first_fight | 13.94 / 13.90 | 14.02 / 14.17 / 13.97 | 614 | 2729 | 17.00 / 0 / 8 |
| suwalki stress | 16.17 / 16.10 | 16.13 / 16.13 / 16.13 | 812 | 3963 | 86.49 / 2 / 2 |

After the review clean-up (anti-tiling LOD and the `tiers` / `lod` switches removed) the suite was run again and recorded (`--compare` exit 0; one earlier run exited 3 on single-frame hitches in `default_battle` overview, 20.7 ms, and `first_fight`, 52.9 ms, which did not repeat): default_battle overview 6.90, suwalki overview 8.28, mid 13.88, shore 12.70, in_forest 14.25, crop_field 12.63, first_fight 14.02, stress 16.07 ms avg; draws and compiles unchanged.

`in_forest` +0.1-0.3 ms is within the gate (+0.5) and is not the ground (no lake, no field: the ground there is unchanged and the change does not touch its shader path beyond moving one water-field read up); default_battle overview +0.1 (macro and the cheap paths are off at board scale).

**Criteria** (as lowered on 2026-12-10): baseline – met; layer budget ≤ 2.5 ms – met (~2.45; the original ≤ 1.5 was not); `mid` avg not above the baseline – met (−0.15); draws unchanged – met; (a) – met with the inset proxy (see deviation); (b) tier data, 63 baked, peak 127.1 MB, tests, share – met; (c) rows skip – met (exact), anti-tiling LOD – tried and removed (it showed); switches in data, LOW / board unchanged – met (keys off there; board overview within noise); tile compare – met on the ground (vegetation hidden), full shots at shore / in_forest show vegetation run-to-run noise as TASK-235's shore did; overview terrain row not above its baseline – met (2.03 -> 1.91-1.98); suite `--compare` exit 0 and recorded – met.

**Why not more / follow-ups**: at `mid` the camera is 87 m from the target, so most of the ground on screen is within ~200 m; the whole ground material there is ~1.3 ms of the row (`macro everywhere` saves 1.35), the remaining ~1.1 ms is the depth prepass, terrain shadow casting (0.36-0.46 ms into both near cascades) and the per-pixel stages. Look-changing candidates (not pursued, see Decisions): terrain casting only into the first cascade; an anti-tiling LOD at ~0.06 m (−0.4 ms); a cheaper variant read (its mip is ~2 levels finer than the base layer's, where the anti-tiling cost comes from).

