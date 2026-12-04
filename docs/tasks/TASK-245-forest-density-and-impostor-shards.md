# TASK-245: Forest falls apart – impostor shards from afar, only a few full trees up close

- **Status**: to playtest
- **Layers**: presentation (`ForestField`, `ForestFullTrees` on `CompactedScatterLayer`, forest impostors / canopy shell, `forest_cells.glsl`, `DamageField` channel B reads)
- **Depends on**: TASK-236, TASK-238
- **Sections**: ADR 0027 (GPU-placed forest, amendment 2); ADR 0033; docs/GPU_SCATTER_PATTERNS.md (§3, §7, the CompactedScatterLayer notes); TASK-236 and TASK-238 Implementation notes
- **Model**: opus
- **Tags**: battle-look, perf-scale

## Goal

Human playtest on 2026-12-04 (Suwałki `true`, after TASK-232…238) found three problems.

1. **Far forest impostors fall apart.** From a far zoom, forest stands show loose dark shards and sticks around and inside the crowns. The canopy reads as broken cards scattered over the fields next to the stand, not as a solid canopy.
2. **The forest loses its density when you zoom in.** From afar a stand reads as dense forest (shell or impostors). Close up, the same stand has only a handful of full trees on a dark forest floor, scattered with small dark blobs.
3. **A floating foliage shard up close.** "Sometimes", when zoomed in over a meadow with scattered pines and shrubs, a big dark-green polygon hangs in the air: one stretched card or crown, several metres across, lit like foliage and with no trunk. It looks like one vegetation instance with a broken transform. Candidates:
   - a slot of a compacted list (TASK-236) that holds a stale or garbage transform but is still inside `visible_instance_count`, for example after the jump handling draws "the whole capacity";
   - an impostor card (forest, tree or shrub) drawn at a near distance where its hand-over should have hidden it.

All three are likely regressions from this series. Suspects:
- **TASK-236:**
  - full trees moved onto `CompactedScatterLayer`;
  - frustum rejection with a margin;
  - the stale-count / jump handling;
  - list capacities, where an overflow drops a random set;
  - `visible_instance_count` limited by old counts.
- **TASK-238:**
  - forest impostors and the full-tree compute read channel B, the burnt / removed vegetation, with a per-item threshold;
  - channel A of the field reads back 255 on D3D12, so check that B is really zero where nothing was stamped, also in far ring areas and outside the map + margin.
- **TASK-234:** the shell and impostors read the far shadow slightly higher, and the shell stopped casting.

## Acceptance criteria (testable)

- [ ] **Bisect first.** Take the same close-forest and far-forest screenshots (frozen clouds, `at:` shots) at `8bb7717` (before TASK-236), `ab98f99` (TASK-236) and `3115223` (before TASK-238) and at HEAD, using a git worktree. Do not use stash or checkout in the shared tree. Record which commit introduced each symptom.
- [ ] **Symptom 3 traced.** Reproduce the floating shard with a camera jump and a pan near scattered trees and shrubs (`SCREENSHOT_PAN`, `at:` shots). Then identify the instance: its layer, its slot, and whether its transform was written in this pass.
  - A compacted list never draws a slot that was not written in the pass being shown. Cover this with a test on the layer's count and limit logic.
- [ ] **Root cause fixed** for all three symptoms.
  - Near full trees in a stand are as dense as the impostors / shell show from afar: count the trees per hectare in range against the forest fill's planned density, and they must agree within 10 %.
  - No forest impostor or crown fragment is drawn outside its tree's footprint.
- [ ] **Regression test** on the GDScript reference, for the cause found. For example:
  - capacity never below the planned trees in range;
  - frustum rejection keeps every tree within the view + margin;
  - an untouched damage field gives a vegetation-removed value of 0 everywhere, including outside the map.
- [ ] **Screenshot pairs** before / after for both views, plus a slow zoom from far to near over a stand: the forest keeps its density through the impostor / full-tree hand-over.
- [ ] **No regression in the suite:** `tools/perf.sh --suite --compare` (at most +0.5 ms at `in_forest` / `mid`).

## Playtest (for the human)

1. Far zoom over forest stands: solid canopy, no shards around or inside.
2. Zoom slowly into a stand: it stays a dense forest. No "a few trees on dark ground".
3. Pan and jump around near scattered trees and shrubs at a close zoom: no floating dark polygons.

## Player manual

none

## Implementation notes

**Bisect** (git worktrees, own Windows mirrors; Suwałki `true`, 1600×900, `SCREENSHOT_FREEZE_CLOUDS=1`; shots `at:5;17;0;7` (far stands 900–1400 m from the camera), `at:5;17;0;3`, `at:5;17;0;1.2` (meadow with scattered pines, the floating shard at about px 540,450), `at:5;17;0;0.5`, plus the default 1280×720 `at:8.08;20.97;…` in-forest views; files in `.screenshots/t245/`):

| Commit | Far shards (1) | Thin near forest (2) | Floating shard (3) |
|---|---|---|---|
| 71f0382 (before TASK-234) | present, softer / lighter | not seen | – |
| 8bb7717 (before TASK-236) | present (crop identical to HEAD) | not seen | present |
| ab98f99 (TASK-236) | present | not seen | present (identical) |
| 3115223 (before TASK-238) | present | not seen | present |
| HEAD 1fcbaf6 | present | not seen | present |

None of the three is a regression of TASK-236 or TASK-238 (identical pictures across them; the GPU full-tree lists match the reference, see below). Symptoms 1 and 3 are older canopy-shell faults; TASK-234's far shadow made symptom 1 darker.

**Root causes** (all in the real-scale canopy shell, `ForestShell` + `canopy.gdshader`; hiding the `ForestShell` node removed every shard):
1. *Floating shard (3)*: a crown is dropped by `hash.x > keep`. `hash22` is a float32 fract, so about one crown in two thousand hashes to exactly 0 and was never dropped, even with a share of 0: a lone crown cell of the lifted shell over the meadow. Fix: `>=`.
2. *Far shards (1)*: (a) the shell kept crowns by the land cover's soft share, also over field parcels and the fill's clearings where no tree stands (21042 shell samples of the battle map, 2016 of them with no tree: 1371 off the stand mask, 645 on a parcel); (b) the lifted shell's soft edges slope down to the ground over a cell or two and their crowns, dropped one by one, hung over the fields as tilted cards; (c) TASK-234 lifts the far-shadow receiver by the canopy rise only, so the slopes read the shadow below the canopy top, inside the stand's own baked shadow: dark. Fix: inside the fill area a crown stands only where the fill's tree at its centre may stand (the stand mask and the parcels, the very test of the impostors and the full trees, now one include `forest_stand.gdshaderinc` shared by `forest_cell.gdshaderinc` and the canopy; `ForestField.bind_shell` binds it); faces steeper than `edge_steep` are the stand's side and are drawn whole where trees may stand (beyond the fill area: down to the cover `edge_wall`); every point of the shell reads the far shadow at the canopy height (`below_canopy`).
3. *Thin near forest (2)*: not reproduced in screenshots. `FOREST_FULL_VERIFY=1` (new reference line): GPU 2771 vs reference 2772 trees in view, 7131 in range 270 m; the 250 m disk holds 19.6 ha × 370 /ha = 7265 planned trees: within 2 % of the fill's density. The slow zoom far→near over the `in_forest` stand (`zoom:8.08;20.97;0;7;0.3;240;6`, `.screenshots/t245/after_zoom_*.png`) stays dense through the hand-over. The two contributors found: the coverage mask of built impostor chunks was uploaded only when the camera moved, while the chunks are built within a frame budget after the camera stops, so the shell stood in for trees that were already drawn (now `ForestField.flush_coverage()` every frame from `RealScaleVegetation.process`); and the shell over parcels and clearings made stands look denser from afar than the trees close up (fixed by the footprint rule above). The damage field is not involved (untouched field: 0 everywhere, test).

**Tests**: `tests/unit/test_forest_shell_footprint.gd` (float32 twin of `hash22` finds the exact-zero crowns, the `>=` rule; the shell and the trees share `forest_stands_at`; `CompactedScatterLayer.draw_counts` – refactored out of `_limit_instances` – never draws past a list and the out buffer is cleared before every pass; an untouched `DamageField` gives 0 and INTACT everywhere, also outside its rect); `test_real_scale_vegetation.test_the_shell_takes_the_fills_stand_test_and_fresh_coverage`. Capacity ≥ planned trees and the frustum margin were already covered (`test_forest_full_trees`, `test_compacted_scatter_layer`).

**Perf** (`tools/perf.sh --suite --compare`, RX 580 1920×1061, against the last recorded rows at ab98f99): in_forest +0.25 ms, mid +0.43 ms, shore +0.39, overview +0.10, stress −0.24; first_fight +0.52 ms with +14 draws (draws this task does not add: the baseline predates TASK-238; no new compiles). **Check**: `tools/check.sh` passes except three timing tests on a busy machine (operational map layers fast load, Suwałki shrub masks, unit model cold build); each passes alone. Perf against a clean HEAD worktree (same session, same mirror setup): every suite view within ±0.2 ms. Review: no blockers; the face normal of the tilt test is guarded against a zero-length cross product.

**Tools**: `SCREENSHOT_SHOTS=zoom:…`, `SCREENSHOT_HIDE`, `SCREENSHOT_PICK`, the `Forest full verify` line, `BattleController.debug_move_camera` (docs/TOOLS.md).

**Not fixed**: far impostors beyond ~900 m thin out by design (checkerboard thinning, deciduous species end their band first) and can read as single "sticks" against a field; the shell covers them inside stands now, but a lone impostor at a stand edge is still a single card.

**Playtest**: Suwałki `true`. (1) Zoom out to 5–7 over the stands west of the lakes: stands are solid blocks with clean side walls; no dark cards over the fields next to them, no dark slopes. (2) Zoom slowly into a stand: dense all the way, no "few trees on dark ground". (3) Close zoom (~1.2) over meadows with lone pines, pan and jump: no floating dark-green polygon. Small holes in the far canopy at hex-tile clearings (15 m, where the fill plants no tree) are expected.
