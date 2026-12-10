# TASK-248: Absolute frame budget in the frame suite – no view over 16.6 ms, the rest of `in_forest` brought under it

- **Status**: ready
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

_Filled in by the agent when done: what was done, decisions, known limitations._
