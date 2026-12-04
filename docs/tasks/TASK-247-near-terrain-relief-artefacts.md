# TASK-247: Terrain relief artefacts up close – flat from afar, plateaus with cliffs and pits when zoomed in

- **Status**: ready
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

_Filled in by the agent when done._
