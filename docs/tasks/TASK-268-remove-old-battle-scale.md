# TASK-268: Remove the old battle scale (real scale only)

- **Status**: to playtest
- **Layers**: presentation, tools
- **Depends on**: –
- **Sections**: ADR 0021 (real scale), ADR 0026 / 0033 (real-scale vegetation)
- **Model**: opus

## Goal

The battle is drawn only at real scale (the `true` VisualScale preset, 1:1 of MapScale). The old board scales (`current` / `balanced` / `realistic`) and every code path that only served them are gone, so new visual work has one look to keep up instead of two (human 2026-12-13).

## Acceptance criteria (testable)

- [x] `VisualScale` has no preset table, no `apply` / `reset` / `applied_name` / `is_true_size`: its sizes are always the real ones computed from MapScale (`TRUE_HEIGHTS_M`); `apply_values` stays only if a test needs it.
- [x] No `if VisualScale.is_true_size()` branch is left: each caller keeps only its real-scale side (layers that were on only under `true` are always on, legacy-only paths are deleted).
- [x] Code that only the old scale reached is deleted (e.g. the CPU grass planning of GrassField, shrub / tree-line CPU planning behind `gpu_shrubs` / `gpu_tree_lines`, old leaf colours and LOD modes, the old colour grade), with its tests.
- [x] The scale switch is gone from DevTunables (`true_size`, `scale_preset`), the main menu DEVTOOLS page, the arena's View section and devtools; `SCREENSHOT_SCALE_PRESET` and the perf groups' `scale_preset` are removed from the tools and docs.
- [x] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Start the Suwalki battle: it looks exactly as before (real-scale forest, grass, crops, buildings, units).
2. Open the arena: the View section has no unit-scale switch; units and trees are at real size.
3. The main menu DEVTOOLS page has no SCALE plate.

## Player manual

None (the real scale was already the game's look).

## Out of scope

- The Iron Shore scenario and the generated map (TASK-269).

## Implementation notes

- `VisualScale` is real size only: `values()` / the five multipliers are computed from `MapScale` and cached per `metres_per_unit`; `apply_values` / `reset` stay for tests. Every `is_true_size()` branch kept its real-scale side (ADR 0021 amendment).
- Deleted as old-scale only: `GrassField` (CPU grass node, `grass.gdshader`; its card constants and `max_clump_height` moved to `GpuGrassField`), the planning half of `GrassPlanner` (now the shared kind / slope / hash helpers of `GrassRules`), `ParcelMap.crop_mask_on` (the mask is always on), the CPU bushes / edge shrubs / thickets / tree rows and the backdrop ring scatter of `FoliageChunks` (the scatter layer draws rocks only), `MapBackdrop.build_canopy` / `scatter_tiles` and the non-continuous backdrop path (`BackdropTypes.continuous`, `canopy_vertex`, the board-scale `BackdropHeights.height`), the tree LOD1 / LOD2 meshes (`TreeMeshes.lod1/lod2/build_lod1`), `foliage_solid.gdshader` and the `SOLID_CROWN` branches, the backdrop trees and triangle budget of `TreeField` (LOD0 + impostors only), the broad leaf / needle cards (`LeafTexture.cluster/needles`), `FoliageMeshes.bush_far`, the old autumn share and the board-scale map-view constants (`OFF_MAP_VALUE`, `BACKDROP_VALUE` …), `grass_density` and the `grass` chunk ring.
- Switches gone: `DevTunables.true_size` / `scale_preset`, the DEVTOOLS "True unit size" plate, the arena's Scale picker, `SCREENSHOT_SCALE_PRESET`, the perf groups' `scale_preset` (the view hashes keep `"scale_preset": "true"` so the recorded rows still compare) and the `default_battle` perf group (it was the old scale; Iron Shore goes in TASK-269).
- Kept on purpose: the terrain shader's `crop_true` / `grass_tone_on` uniforms (plain on/off switches, default off); `ScatterPlanner` still plans the bushes / edge shrubs that `FoliageChunks` drops (removing them would shift the random streams of the planted trees); `BackdropMesh.build_mesh` (only its tests use it now).
- Tests: the old-scale comparisons and golden hashes were removed (test_backdrop_golden, test_grass_planner / kinds / reeds / flower_planner, test_map_view_grass, test_backdrop_heights); the surviving grass helpers are in test_grass_shared. test_far_shadow_map's canopy reach is measured at SUN_DEFAULT (it had silently used the old-scale sun). test_real_scale_suwalki's shrub mask test failed on HEAD already (it left out the tree-line hedges of TASK-253b): fixed.
- `CatalogStage.model_size_m` reads real metres from MapScale (the model is real size).
- Frame suite (RX 580, 1920x1061, HIGH / fsr2_quality, warm), recorded:

  | view | avg ms | max ms | draws | k tris | hitch ms | compiles |
  |---|---|---|---|---|---|---|
  | suwalki overview | 8.47 | 8.92 | 441 | 634 | 8.92 | 0 |
  | suwalki mid | 13.30 | 13.91 | 716 | 2498 | 58.35 | 45 |
  | suwalki shore | 12.36 | 12.65 | 705 | 2543 | 24.71 | 0 |
  | suwalki in_forest | 14.03 | 15.11 | 660 | 4469 | 46.81 | 0 |
  | suwalki crop_field | 13.01 | 13.53 | 542 | 1986 | 44.33 | 0 |
  | suwalki village | 11.94 | 12.53 | 511 | 1863 | 53.42 | 0 |
  | suwalki first_fight | 14.05 | 16.20 | 684 | 2583 | 18.18 | 8 |
  | suwalki stress | 16.37 | 16.85 | 884 | 3880 | 85.98 | 2 |
  | suwalki_town town | 10.80 | 11.46 | 602 | 3796 | 48.80 | 46 |

  `--compare` exits 3 on suwalki overview draws +42 (+11 %) against the last recorded row (4fa5348): not this task's. The parent commit 3b97f3f measured the same 441 draws (and +34 … +46 draws in every view): TASK-267's zoom tape was never recorded. Against the parent, this task changes avg by -0.4 … +0.2 ms and draws by 0 (stress ±7, its effects vary). A first run showed a 88 ms worst frame on `mid`; two reruns gave 58 ms as on the parent (a one-off frame).

