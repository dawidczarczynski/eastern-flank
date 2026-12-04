# TASK-245: Forest falls apart – impostor shards from afar, only a few full trees up close

- **Status**: ready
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

_Filled in by the agent when done._
