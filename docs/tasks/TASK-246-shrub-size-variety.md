# TASK-246: Shrubs all one size – real variety of height, width and shape

- **Status**: ready
- **Layers**: presentation (`ShrubRules` + `shrub_rules.gdshaderinc`, `ShrubField` / `shrub_cells.glsl` / `shrub_compacted.gdshader` / shrub impostors)
- **Depends on**: TASK-236 (shrubs on the compacted layer)
- **Sections**: ADR 0033; TASK-217a (shrub rules) and TASK-236 notes; docs/GPU_SCATTER_PATTERNS.md
- **Model**: sonnet
- **Tags**: battle-look, playtest-fix

## Goal

Human playtest, 2026-12-04, Suwałki `true`, a meadow beside a forest edge and a lake: every shrub looks the same size, small round blobs evenly spread. This reads as artificial.

The rules already vary the size:
- **Height:** `KIND_HEIGHT_M` per kind, for example a low bush 0.5–1.0 m, hazel 1.5–3 m, alder 7–12 m, with a per-shrub hash.
- **Width:** `KIND_WIDTH_SHARE` × 0.85–1.15.

So either that variety does not reach the screen, or it is too small to read.

Two suspects for the variety not reaching the screen:
- TASK-236 passes `kind_heights` through its own std430 block. A vec2 array stride or layout mismatch would flatten the heights.
- The compacted shader may ignore the per-instance scale.

## Acceptance criteria (testable)

- [ ] **Measured first.** Read back, for a meadow view, the drawn instances' heights and widths per kind (`SHRUB_VERIFY` or a readback). Compare them with `ShrubRules` for the same cells. Record whether the GPU path matches the reference.
  - If it does not match, fix the layout or scale bug.
  - Add a test of the std430 block layout of `kind_heights` / `kind_widths` against the shader declaration.
- [ ] **Clear variety in size and form, within real ranges.**
  - A per-shrub size spread that reads at game distance, for example a wider height range per kind and a skew toward small, with a few large ones.
  - Clusters: shrubs in small groups of mixed sizes, not evenly spread.
  - Per-shrub squash / stretch and lean.
  - The change stays in the hash-based GPU rules (GPU-first), with the GDScript reference kept in step and tested (the size distribution over a fixture of cells).
- [ ] **Screenshot pairs** (frozen clouds), before and after: the human's meadow view and a shore belt. Shrubs differ visibly in size. Forest edges and riparian belts keep their look.
- [ ] **Perf budget:** `tools/perf.sh --suite --compare` shows at most +0.3 ms at `shore` / `mid`.

## Playtest (for the human)

1. On a meadow beside a forest, and along a lake shore, shrubs come in many sizes and groupings, like real scrub.

## Player manual

none

## Implementation notes

_Filled in by the agent when done._
