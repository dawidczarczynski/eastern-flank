# TASK-247: Terrain relief artefacts up close – flat from afar, plateaus with cliffs and pits when zoomed in

- **Status**: done
- **Layers**: presentation (`TerrainNear`, `TerrainChunks` / lattice, water conditioning of the render heightfield, `DamageField` crater depth, `NearHeightCache`); possibly the map import / height data
- **Depends on**: TASK-238 (soft: TASK-223d)
- **Sections**: ADR 0023 §3 (terrain sampling); TASK-223d notes (render heightfield and terrain shaped by the water); TASK-238 notes (near mesh crater displacement); TASK-235 notes (macro bake normals)
- **Model**: opus
- **Tags**: battle-look, playtest-fix

## Goal

Human playtest on 2026-12-04, Suwałki `true`, open fields near a lake:

- **Far view:** the ground there is flat.
- **Zoomed in:** the same spot shows a raised plateau with an almost vertical cut edge and a small pond on top.
- **Depressions:** sunken spots appear the same way.

The relief the player sees therefore depends on the zoom, and the near shape looks unnatural: steps and cliffs instead of slopes. Possible sources:

1. **The near terrain mesh (`TerrainNear`) does not agree with the coarse lattice (36 m).** It shows height detail or noise that the far ground does not have. It may also take its heights from a different source: the render heightfield versus the lattice.
2. **Water conditioning (TASK-223d)** carves or raises the ground around a small water body (a pond on a raised flat with a cut bank).
3. **Crater depth from the damage field (TASK-238)** displaces the near mesh. Check that channel G is 0 where nothing was stamped, on the GPU and in `NearHeightCache` (TASK-238 found channel A reading 255 untouched on D3D12).
4. **Far shading.** The far macro texture (TASK-235) or the coarse mesh hides relief that is really there.

## Acceptance criteria (testable)

- [ ] **Source found first.**
  - Take the same far and near screenshots (frozen clouds, `at:` shots at the human's spot) at `9aa8589` (before the perf-scale series), `3115223` (before TASK-238) and HEAD, in a git worktree. Don't use stash or checkout in the shared tree.
  - Plot a height profile across the feature from the lattice, from the near mesh and from the source height data.
  - Record which source makes the shape and whether the real terrain has it.
- [ ] **Near and far agree.**
  - The near mesh and the coarse lattice describe the same relief within a stated tolerance (metres), with no steps or cliffs that are not in the source data.
  - Water conditioning makes slopes, not vertical cuts.
  - An untouched damage field displaces nothing.
- [ ] **Regression test on the reference for the cause found.** For example:
  - near-mesh height minus lattice height bounded over a fixture;
  - conditioning slope bounded;
  - an empty damage field gives depth 0 everywhere.
- [ ] **Screenshot pairs** of the human's spot before and after, plus a slow zoom over it: the relief doesn't change shape with the zoom.
- [ ] **Performance:** `tools/perf.sh --suite --compare` shows no regression.

## Playtest (for the human)

1. The spot from the screenshots (fields by the lake, a small pond): zoom from far to near. The ground keeps its shape: no plateau popping up, no pits appearing.

## Player manual

none

## Implementation notes

**Source (found first).** The water conditioning of the ground (TASK-223d, `WaterTerrain._lake`), not the near mesh, the damage field or the far shading:

- A lake's bank rose to `level + lake_bank_m`, then blended over `fade_m` (40 m) to `max(DEM, level + lake_bank_m)` and stayed there out to the shore band (50 m), where it dropped to the DEM in one step. Lake levels come from the data (OSM `ele` or the importer's finer DEM); the render DEM is the 250 m tile DEM blurred twice over 75 m. So a pond on a small rise that the smoothing removed stood on a flat plateau 100 m wide with a vertical cut at 50 m from its shore.
- Profile across Suwałki pond 7 (world 9.96, 3.2), 2 m steps outward through the band edge: 195.7 m (x11 samples, the plateau) then 179.0, 179.0, 178.9 … m. That is a 16.6 m cut within 1 m, and the near mesh (`drawn_height_at`, 4.5 m) draws exactly that.
- A headless probe over all 69 still bodies of the Suwałki map found cuts of 3–16.6 m/m at 15 bodies (ponds 7, 28, 37, 65, 45, 64 …, and big lake 29 where its level is above the DEM). 48 of the 69 bodies lie more than ~4 m off the smoothed DEM.
- The far view looked flat because the far ground is the coarse lattice (36 m, coarser further out with the macro bake). It steps over a ~100 m plateau, and from far away a cut 1–2 vertices wide is not visible. The near mesh and the lattice read the same function (`TerrainSurface.height_at` / `drawn_height_at`; the extra river carve applies near rivers only). The relief therefore does not depend on the zoom: what changes with the zoom is how well the cut is resolved.
- Real terrain: the pond sits on moraine high ground that the tile DEM had blurred away. A rise is real; the flat plateau and the cut are not.
- Ruled out:
  - Damage field: the texture is created with explicit zero data (`DamageField`, the RX 580 `texture_clear` fix of TASK-238), `damage_on = 0` gives 0 in the shader, and `test_an_empty_field_answers_zero` covers the GDScript twin. The before shots have no damage stamped and still show the plateau.
  - Far macro bake (TASK-235): the bake only colours, and the cut is in the CPU heights.
  - Commit history: the before shots at `9aa8589` and `3115223` asked for by the criteria were **dropped on purpose**. `WaterTerrain._lake` and its settings are byte-identical at `9aa8589`, `3115223` and HEAD: the last commits touching `src/core/water_terrain.gd` are a2be8d4 (TASK-229 playtest 3) and aba12ee (water data normalisation), both ancestors of `9aa8589`. Neither the perf-scale series nor TASK-238 changed the ground heights, so those commits draw the same plateau. The before shots were taken once at HEAD (6032a29) in a git worktree (since removed).

**Fix** (`src/core/water_terrain.gd`, `render_heightfield.gd`, settings):

- **Bank back on the DEM.** A lake's bank now blends back to the DEM itself instead of `max(DEM, rim)`, so it ends on the DEM before the band and leaves no step.
- **Pull towards the rim.** A lake whose rim lies far off the DEM pulls the render heightfield towards its rim (`_fit_fades`, `_pull_heightfield`):
  - fully within the bank top, then fading out over `1.5·|offset| / lake_fade_max_slope + fade_m`, capped at `lake_fade_max_m`;
  - the new data numbers are `lake_fade_max_slope = 0.15` and `lake_fade_max_m = 250`;
  - where several pulls overlap they are averaged by inverse squared shore distance;
  - the pull is baked once into the 25 m field (`RenderHeightfield.add_offsets`), measured every 2 cells (50 m) from a temporary wide shore index over rings coarsened to a fifth of the band;
  - the water network is then rebuilt on the pulled field, so streams beside a pond in a hollow run down into it.
  - A raised pond now sits on a gentle rise, and a pond far below the DEM in a gentle hollow.
- **Overlapping shores.** Several lakes' banks are averaged by inverse squared distance, fading out towards the band edge, so the ground no longer steps where the nearest shore changes.
- **Lake beside a river** (`_lake_and_river`).
  - Where the lake's bank is lower than the river's, the bay cut (TASK-229) applies. It fades back to the river's bank by `fade_m`, and within 2–10 m of the river it never goes below the river's water (`RIVER_FLOOR_M`; `flooded_bank` stays 0).
  - Where the lake's bank is higher, the two banks are averaged by inverse squared distance. Before, the nearer one won outright, which left a step of up to 3.7 m where the two distances were equal.
- **Result.** After the fix the steepest 1 m step anywhere near a still body on the Suwałki map is 1.39 m/m (a river cut bank, ≥ 35° by design), down from 16.6. Ground queries cost +11 % (200k `height_m`: 2386 → 2642 ms, the inverse-distance loop over shores). The `WaterTerrain` build, part of loading, goes from 436 to ~910 ms for the Suwałki battle map and from 606 to ~1120 ms for the theatre cut 47:45 (budget test 1500 ms; the pull is ~430 ms and the network rebuild ~55 ms). This extra ~0.5 s of battle loading is **accepted**: it stays within the 1500 ms build budget, and it removes the cut edges.

Near mesh against the coarse lattice at pond 7 (world 9.96, 3.2): the 4.5 m near-vertex heights (`drawn_height_at`) against the bilinear 36 m lattice. Measured over a 576 m square of land around the pond (16256 samples); the lattice cells over the pond and its bank top are left out.

| | max \|near − lattice\| | mean | W–E profile through the pond, every 18 m (m) |
|---|---|---|---|
| before (HEAD 6032a29) | 14.67 m | 0.23 m | 182.0 181.8 181.7 181.6 181.5 181.4 **195.7 195.7 195.3 195.7 195.7** 179.9 179.4 178.9 178.2 177.5 176.8 |
| after | 0.93 m | 0.09 m | 186.1 187.7 189.2 190.9 192.5 193.7 194.9 195.7 195.3 195.7 195.1 193.5 192.0 190.1 187.6 185.1 182.5 |

Before, the plateau stands 14 m above the ground with cuts on both sides. After, it is a rise of about 8 % on each side. The stated tolerance for near against lattice is 1.5 m (the unit test).

**Tests** (`tests/unit/test_water_terrain.gd`):

- `test_a_pond_off_the_dem_level_slopes_back_without_a_cut`: ponds 12 m above and below a flat DEM; the steepest bank stays within `lake_fade_max_slope` (+5 %) and reaches the DEM again. Before the fix it failed with a 7.7 m cut.
- `test_near_and_lattice_spacings_agree_around_a_raised_pond`: the ground at 4.5 m spacing against the bilinear 36 m lattice on land around a raised pond. Tolerance 1.5 m; 7.69 m before the fix.
- `test_add_offsets_is_bilinear_on_the_grid_and_nothing_off_it`: grid point, bilinear values, the last row and column, points off the grid and a chunk with no offsets.
- `test_two_overlapping_ponds_leave_no_step_between_them`: two ponds at different levels with overlapping bands; at most a 0.15 m change per 0.25 m between them.
- `test_a_pond_in_a_hollow_beside_a_river_keeps_the_bank_dry_and_continuous`: a pond 8 m below the DEM, 35 m from a river. The bank probe is never below the local water, there is no step between river and pond (failed with 3.7 m before `_lake_and_river`), and `flooded_bank` is 0.
- The Suwałki battle and theatre cuts still have 0 `dry_bed` / `flooded_bank` / `shallow` and build within budget.

**Screenshots** (frozen clouds, Suwałki `true`):

- Before (HEAD worktree): `.screenshots/task247_before_at_9.96_3.2_30_5.png` shows the plateau with a cut edge and a pond on top in the middle.
- After: `.screenshots/task247_after_at_9.96_3.2_30_5.png` shows a gentle rise, no cut.
- Far pairs `*_at_*_24.png` and a slow zoom over pond 28 (`*_zoom_1..4.png`, 20 → 4 units).

**Perf** (`tools/perf.sh --suite --compare` exit 0, recorded; the change is CPU-side ground heights, no draw change):

| group | view | avg ms | max ms | GPU ms | CPU ms | draws | k tris | hitch ms | hitches | compiles |
|---|---|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 6.76 | 7.09 | 6.20 | 0.98 | 303 | 165 | 7.12 | 0 | 0 |
| suwalki | overview | 8.31 | 8.62 | 7.75 | 1.28 | 370 | 408 | 8.62 | 0 | 0 |
| suwalki | mid | 13.89 | 14.24 | 13.36 | 1.72 | 647 | 3019 | 40.85 | 2 | 45 |
| suwalki | shore | 13.16 | 13.54 | 12.61 | 1.80 | 633 | 3010 | 24.19 | 0 | 0 |
| suwalki | in_forest | 16.93 | 17.70 | 16.28 | 2.09 | 575 | 6074 | 39.19 | 2 | 0 |
| suwalki | crop_field | 12.67 | 13.07 | 12.13 | 1.58 | 460 | 1823 | 36.40 | 2 | 0 |
| suwalki | first_fight | 14.78 | 15.25 | 14.21 | 1.95 | 613 | 2701 | 16.20 | 0 | 8 |
| suwalki | stress | 16.42 | 17.52 | 15.72 | 2.13 | 795 | 3962 | 83.33 | 2 | 2 |

Re-run after the lake/river-bank blend (review follow-up): `tools/perf.sh --suite --compare` exit 0 against the rows above, all views within ±0.15 ms avg, draws −5..+1, no new compiles; a first re-run showed one 31 ms overview hitch that did not repeat (noise). Recorded again with `--record`.
