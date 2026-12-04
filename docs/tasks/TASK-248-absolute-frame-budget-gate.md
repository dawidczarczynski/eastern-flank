# TASK-248: Absolute frame budget in the frame suite – no view over 16.6 ms, `in_forest` brought under it

- **Status**: ready
- **Layers**: tools (`tools/perf_history.py`, `tools/perf_views.json`, `tools/test_perf_history.py`), presentation (whatever `in_forest` and `mid` measure as the cost)
- **Depends on**: TASK-239 (soft: TASK-241 – near caster shadows are likely part of the `in_forest` cost)
- **Sections**: ADR 0036; CLAUDE.md "Performance budget"; docs/TOOLS.md `tools/perf.sh --suite`; docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus (finding and cutting the `in_forest` cost is a measurement-driven trade-off)
- **Tags**: perf-scale

## Goal

The frame suite gate (`--compare`) only catches a view getting worse than its last recorded row, so a view that is already over budget never fails it. On 2026-12-04 (baseline at faa6e7d, RX 580, HIGH/fsr2_quality, 1920×1061) `in_forest` averaged 17.9 ms (max 18.4 ms) – below 60 FPS – and `mid` compiled 51 pipelines inside the view (45 on 2026-12-03: the 21 commits since (TASK-238…246) added 6 that no gate caught, since nothing was recorded in between); `stress` has a 96 ms worst frame. The gate must also hold the absolute 60 FPS line, so the budget in CLAUDE.md is enforced on every visual task, not only relative drift.

## Acceptance criteria (testable)

- [ ] `tools/perf_views.json` gets a top-level `budget_ms` (16.6) and optionally a per-view override; `--compare` (and a plain `--suite` run) flags every view whose avg > its budget and exits 3, with a line naming the view, its avg and the budget (test in `tools/test_perf_history.py`).
- [ ] A view with `compiles` > 0 in a warm run is flagged the same way (test); a cold run keeps today's rules.
- [ ] The gate applies to the device / quality the history was recorded with; another device prints the budget lines as a warning only (test).
- [ ] `in_forest` measured with the `tools/perf.sh` breakdown at its focus, the cost split written in the notes, and cut to avg ≤ 16.0 ms (0.6 ms headroom) on the RX 580 at HIGH without a visible loss the human rejects; cuts follow the GPU-first rule and live in data (`LookPreset` / `GraphicsQuality`).
- [ ] The 51 compiles at `mid` found (which materials / shaders compile when the camera first reaches it) and moved to the loading screen's warm-up, or the reason they can't be stated; warm `mid` has 0 compiles.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 with the new absolute check on every view, the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.
- [ ] docs/TOOLS.md and the header of `tools/perf.sh` describe the absolute budget.

## Playtest (for the human)

1. Suwałki, `true`, HIGH, with an FPS counter (the dev FPS overlay where available, or the GPU driver's overlay): fly down into the forest of the `in_forest` view (world x 8, z 21, west of the `first_fight` area) – the counter stays at 60.
2. Pan from the start to the lake shore (the `mid` view) for the first time after loading – no stutter when the forest and lake come into view.
3. Compare the forest interior with before: same density and shading; anything that looks thinner or flatter is listed in the notes for you to judge.

## Player manual

none

## Out of scope

- Raising the budget or lowering the default quality to pass.
- New suite views (separate task if needed).

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
