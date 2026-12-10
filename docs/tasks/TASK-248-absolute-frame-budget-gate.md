# TASK-248: Absolute frame budget in the frame suite – no view over 16.6 ms, the rest of `in_forest` brought under it

- **Status**: done
- **Layers**: tools (`tools/perf_history.py`, `tools/perf_views.json`, `tools/test_perf_history.py`), presentation (whatever `in_forest` still measures as the cost after TASK-241)
- **Depends on**: TASK-239, TASK-241 (impostor and full-tree shadows at `in_forest` are cut there; this task measures what is left) (soft: TASK-240 – map-layer compiles)
- **Sections**: ADR 0036; CLAUDE.md "Performance budget"; docs/TOOLS.md `tools/perf.sh --suite`; docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (finding and cutting the `in_forest` cost is a measurement-driven trade-off)
- **Tags**: perf-scale

## Goal

The frame suite gate (`--compare`) only catches a view getting worse than its last recorded row, so a view that is already over budget never fails it. On 2026-12-04 (baseline at faa6e7d, RX 580, HIGH/fsr2_quality, 1920×1061) `in_forest` averaged 17.9 ms (max 18.4 ms) – below 60 FPS – and `mid` compiled 51 pipelines inside the view (45 on 2026-12-03: the 21 commits since (TASK-238…246) added 6 that no gate caught, since nothing was recorded in between); `stress` has a 96 ms worst frame. Split 2026-12-04 (human): the shadow part of `in_forest` (impostor shadows 2.50 ms, full-tree shadows 1.07 ms) is TASK-241, the compiles at `mid` and the compile gate are TASK-240; this task adds the absolute frame-time gate and closes whatever `in_forest` still lacks after TASK-241.

Handed over by TASK-241 (2026-12-10, human): `in_forest` now averages 15.7–15.9 ms, but forest impostor shadows are still ~1.5 ms (target ≤ 0.8 ms). 0.56 ms is the vertex floor of the impostor layer's shadow pass (4 vertices per cell, no shader rule removes it), the rest is first-cascade fill at 250–400 m; the remaining lever is moving forest impostors onto the compute-compacted layer (TASK-236 pattern). Shrubs got no cheaper shadow geometry either (a shorter range did not pay).

The gate must also hold the absolute 60 FPS line, so the budget in CLAUDE.md is enforced on every visual task, not only relative drift.

## Acceptance criteria (testable)

- [ ] `tools/perf_views.json` gets a top-level `budget_ms` (16.6) and optionally a per-view override; `--compare` (and a plain `--suite` run) flags every view whose avg > its budget and exits 3, with a line naming the view, its avg and the budget (test in `tools/test_perf_history.py`).
- [ ] The gate applies to the device / quality the history was recorded with; another device prints the budget lines as a warning only (test).
- [ ] `in_forest` re-measured after TASK-241 with the `tools/perf.sh` breakdown at its focus (2026-12-04 before TASK-241: forest field 7.29 ms, full trees 3.25 ms, impostor shadows 2.50 ms, terrain 1.77 ms on 31 draws / 79 k tris), the split written in the notes, and cut to avg ≤ 16.0 ms (0.6 ms headroom) on the RX 580 at HIGH without a visible loss the human rejects; cuts follow the GPU-first rule and live in data (`LookPreset` / `GraphicsQuality`). Candidates in order: (1) LOD for full trees from ~50 m (fewer triangles inside the full-tree range); (2) the terrain fragment cost under the canopy – find which part (macro texture, satellite colour, damage field) and skip or cheapen it where the ground is covered, or rely on a depth prepass / early-z; (3) Hi-Z occlusion culling of full trees in the existing compute pass (most trees in a dense forest are hidden behind the nearest trunks and crowns; biggest gain, most work – only if 1–2 fall short). A lower render scale is not a candidate at HIGH.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 with the new absolute check on every view, the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.
- [ ] docs/TOOLS.md and the header of `tools/perf.sh` describe the absolute budget.

## Playtest (for the human)

1. Suwałki, `true`, HIGH, with an FPS counter (the dev FPS overlay where available, or the GPU driver's overlay): fly down into the forest of the `in_forest` view (world x 8, z 21, west of the `first_fight` area) – the counter stays at 60.
2. Compare the forest interior with before: same density and shading; anything that looks thinner or flatter is listed in the notes for you to judge.

## Player manual

none

## Out of scope

- Shadow casting of impostors and full trees (TASK-241); compile warm-up and the compile gate (TASK-240).

- Raising the budget or lowering the default quality to pass.
- New suite views (separate task if needed).

## Implementation notes

**Absolute budget gate** (`tools/perf_history.py`, `tools/perf_views.json`, tests in `tools/test_perf_history.py`, docs in TOOLS.md and the `tools/perf.sh` header): `budget_ms` 16.6 at the top of perf_views.json, optional per-view `budget_ms` (kept out of `view_hash`). Every `--suite` report prints `OVER BUDGET group/view: avg X ms > budget Y ms` and exits 3 when the run's device + quality appear in `docs/perf/history.csv`; on another device (or an empty history) the same lines are a warning only. An over-budget run is still recorded with `--record` (and exits 3), like a relative regression.

**`in_forest` split** (before, `tools/perf.sh` breakdown at the focus, 15.84 ms / 576 draws / 6103 k tris): forest field 6.15 ms, all sun shadows 4.86, full trees 3.03 (2.7 M tris, 2.26 M of them in shadow cascades – vertex-bound, not fill), map + backdrop trees 1.66, impostor shadows 1.55, full-tree shadows 1.49, terrain 1.35 (terrain shadow casting 0.28), SSIL 0.61, glow 0.58, SSAO 0.51, forest shell 0.44.

**Cut: lite full-tree mesh beyond ~50 m** (candidate 1; 2 and 3 not needed). `TreeMeshes.lite()` keeps every other leaf card at twice the area (same leaf area and outline), no twigs, 5-sided trunk: about half the triangles (pine 293→149 … oak 395→209). The compute pass (`forest_cells.glsl`) sends a tree beyond its own point of a ±8 % band around `LookPreset` `full_tree_lite_from_m` (50 m) to one of 5 per-species lite lists (variant 0's shape scaled to each variant's height / width; per-variant lists would cost ~+13 % draws). The CPU reference `ForestField.full_trees_around` follows the same rule. At the focus: 15.84 → 14.03 ms; full trees 3.03 → 1.62, full-tree shadows 1.49 → 1.03; impostor shadows unchanged (1.58 ms, the remainder TASK-241 noted – moving impostors to the compute-compacted layer stays a lever for later). Docs: GPU_SCATTER_PATTERNS §4, ARCHITECTURE, ADR 0027 amendment.

**Frame suite** (`tools/perf.sh --suite --compare` exit 0, recorded at eecdbdf+dirty, RX 580, 1920×1061, HIGH/fsr2_quality, warm):

| group | view | avg ms | max ms | GPU ms | draws | k tris | hitch ms | compiles | vs last row |
|---|---|---|---|---|---|---|---|---|---|
| default_battle | overview | 6.74 | 7.24 | 6.19 | 303 | 165 | 7.24 | 0 | +0.02 |
| suwalki | overview | 8.37 | 8.85 | 7.76 | 370 | 408 | 8.85 | 0 | +0.03 |
| suwalki | mid | 14.10 | 14.60 | 13.50 | 657 | 3038 | 35.44 | 45 | +0.03, +15 draws |
| suwalki | shore | 13.42 | 14.39 | 12.81 | 645 | 3045 | 24.50 | 0 | −0.04 |
| suwalki | in_forest | **14.08** | 14.67 | 13.40 | 591 | 4744 | 32.20 | 0 | **−1.84** (was 15.92) |
| suwalki | crop_field | 12.58 | 13.22 | 11.99 | 473 | 1854 | 28.63 | 0 | −0.12 |
| suwalki | first_fight | 13.99 | 15.33 | 13.40 | 614 | 2729 | 15.33 | 8 | +0.01 |
| suwalki | stress | 16.26 | 16.93 | 15.51 | 812 | 3963 | 84.86 | 2 | +0.23 |

Every view is under 16.6 ms; `stress` is the closest (16.26). The +15 draws (lite lists) are +2–3 %.

**Look change for the human to judge**: trees beyond ~50 m have half as many (twice as big) leaf cards, no twigs and coarser trunks; their shadows on the far forest floor are a little coarser. Screenshot diffs (`.screenshots/t248/`) show no visible change at `mid` and in the close in-forest views; the 50–250 m forest interior is not shown large in any suite view – check it by eye. README screenshot not re-rendered: full trees exist only under the `true` preset, the README shot is the default battle.
