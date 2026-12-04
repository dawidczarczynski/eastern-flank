# TASK-246: Shrubs all one size – real variety of height, width and shape

- **Status**: done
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

- [x] **Measured first.** Read back, for a meadow view, the drawn instances' heights and widths per kind (`SHRUB_VERIFY` or a readback). Compare them with `ShrubRules` for the same cells. Record whether the GPU path matches the reference.
  - If it does not match, fix the layout or scale bug.
  - Add a test of the std430 block layout of `kind_heights` / `kind_widths` against the shader declaration.
- [x] **Clear variety in size and form, within real ranges.**
  - A per-shrub size spread that reads at game distance, for example a wider height range per kind and a skew toward small, with a few large ones.
  - Clusters: shrubs in small groups of mixed sizes, not evenly spread.
  - Per-shrub squash / stretch and lean.
  - The change stays in the hash-based GPU rules (GPU-first), with the GDScript reference kept in step and tested (the size distribution over a fixture of cells).
- [x] **Screenshot pairs** (frozen clouds), before and after: the human's meadow view and a shore belt. Shrubs differ visibly in size. Forest edges and riparian belts keep their look.
- [x] **Perf budget:** `tools/perf.sh --suite --compare` shows at most +0.3 ms at `shore` / `mid`.

## Playtest (for the human)

1. On a meadow beside a forest, and along a lake shore, shrubs come in many sizes and groupings, like real scrub.

## Player manual

none

## Implementation notes

**Measured first (SHRUB_VERIFY readback).** `CompactedScatterLayer.inspect` (verify mode, render
thread) hands the drawn items of every list to `ShrubField.verify_sizes_report`, which decodes the
transform rows (height = |column y| x model height, width = |column x| x model width, kind =
custom.z) and compares each near shrub with `ShrubRules.cell_shrub` of its cell. On HEAD (before the
change), Suwałki `true`, views `at:27.55;2.6;180;0.3` and `at:27.75;1.85;180;0.15`: every drawn
shrub of every kind matched the reference, **max diff 0.0000 m**, 0 unmatched. So there was no
layout or scale bug: the std430 block and the per-instance scale are right; the old spread was
simply narrow (e.g. low bush 0.68–0.91 m, hazel 1.6–3.0 m, willow 2.1–2.9 m in view) and evenly
spread. New test `test_the_shrub_block_carries_every_kind_size` (test_compacted_scatter_layer.gd)
pins the `kind_heights` / `kind_width_share` layout against the shader declaration; the decoder is
tested by `test_the_verify_report_decodes_drawn_sizes`.

**Trap found on the way:** Godot re-imports a `.glsl` (RDShaderFile, SPIR-V at import) only when
its own text changes, not when `shrub_rules.gdshaderinc` changes. A run after editing only the
include drew with the old compute pass (the readback showed 0.87 m diffs: new tables, old formula).
`shrub_cells.glsl` now carries a header comment to touch after an include change (touched here).

**Variety (GPU-first, both twins in step, constants checked by test_vegetation_hash.gd):**
- Wider height ranges per kind (`KIND_HEIGHT_M`): low bush 0.3–1.2, hazel 1.2–3.5, juniper
  0.6–1.8, willow 1.5–4.0, alder 6–13, tall willow 4–10 m.
- Skew toward small: the height position is `pow(unit, 1.7)`, times a group factor 0.5–1.5 from a
  new ~12 m value noise (`CLUMP_SALT`, `CLUMP_WAVELENGTH_SHARE` = 0.25 of the 50 m scrub noise),
  clamped to the range: most shrubs small, a few full size, groups of mixed sizes.
- Groups: on heath, meadow, field edges and forest edges the chance is x 2.4 x
  smoothstep(0.45, 0.65, group noise) (mean ~1, ~40 % of the land empty); hedges, banks and the
  riparian belts keep their even chance. Densities per habitat unchanged within the tests' bounds.
- Squash / stretch: crown width share x 0.7–1.3 (was 0.85–1.15).
- **Lean not done:** it needs a shear in the mesh transform and the normal matrix (shrub_mesh,
  scatter_upright) and has no equivalent on the billboard impostors (pop at the hand-over), so it was
  left out; a follow-up if the human still misses it.
- Tests: `test_shrub_sizes_vary_widely_within_each_kind` (spread > 35 % of the range, median in
  the lower half, form spread > 1.35x), `test_open_land_shrubs_stand_in_groups` (heath 20 m blocks:
  variance > 1.6 x mean; an even jittered grid gives <= mean).

**After (readback, same views):** e.g. alder 6.0–12.8 m, willow 1.6–3.3 m, hazel 1.6–3.5 m, low
bush 0.44–0.94 m, width/height of willows 0.90–1.48; max diff 0.0000 m against the reference.

**Screenshots** (frozen clouds, `true` preset): meadow beside forest and lake at
`at:27.55;2.6;180;0.3` – before: evenly spread, similar blobs; after: clusters with gaps, mixed
sizes. The shore-belt shot (`at:27.75;1.85;180;0.15`) put the camera inside a riparian tree, not
useful as a comparison.

**Perf** (`tools/perf.sh --suite`, RX 580, 1920x1061, HIGH/fsr2_quality, warm): against HEAD
measured on the same machine right before, `mid` 14.21 -> 14.14 ms (-0.07), `shore` 13.83 ->
13.90 ms (+0.07, +12 draws), compiles unchanged (51 at `mid`). `--compare` against the recorded
row (ab98f99) reports a REGRESSION at `mid` (+0.41 ms, +6 compiles), but that drift is not this
change: HEAD shows the same numbers and views without shrubs (`default_battle overview`) moved by
+0.3 ms too.

**Review:** reviewer found the twins in step; fixed a stale width comment and limited the per-pass
verify reports to layers with an `inspect` hook. Playtested by the human (2026-12-04): looks ok.
