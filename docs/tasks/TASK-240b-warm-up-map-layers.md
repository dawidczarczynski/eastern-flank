# TASK-240b: Warm up map layers behind the loading screen – no shader-compile hitch at the first look at a forest, lake or shore

- **Status**: idea
- **Layers**: presentation
- **Depends on**: TASK-240
- **Sections**: ADR 0036, TASK-239 (metrics)
- **Model**: sonnet
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first look at a forest, lake, shore or shrub field does not hitch the game: the map-layer materials and pipelines that block a frame are compiled behind the loading screen, not on first use.

Split off from TASK-240 (2026-12-22, human), which now covers battle effects only. Measured 2026-12-04 / 2026-12-21 (RX 580, warm): `mid` 25 compiles (51 on 2026-12-04), `town` 25, `overview` 2; none hitches in today's runs, so this is a gate-and-hygiene task, not an urgent fix.

## Context

- **Warm-up technique** for map layers: under the loading screen render one frame from each of a few camera poses (e.g. the views of `tools/perf_views.json`, or a ring of poses around the start), or show every layer's material once in a small off-screen viewport.
- **Finding the source** at `mid`: the breakdown method of `tools/perf_profile.gd` – keep one layer hidden on the first approach to the view and see which compiles disappear (likely candidates: water, impostor shadows, shrubs).
- TASK-240 adds the compile-kind split to the suite (DRAW vs SPECIALIZATION etc.) and the measured-not-registry approach; reuse both here.
- Decision 2026-12-04 (human, moved from TASK-248): the warm compile gate ("a warm run with blocking compiles > 0 fails `--compare`") belongs in this task, once the map layers are warmed.

## Open questions (for /refine-task)

1. Camera-pose warm-up vs an off-screen material showcase: which costs less loading time? Budget?
2. Which kinds does the gate cover (DRAW only, or a cap on SPECIALIZATION)?
3. GPU-compute layers (ForestFullTrees pipeline): already created at load, or also hitching on first use?
4. Quality levels: warm only what the current level uses?
5. What if the loading path is skipped (screenshot / perf tools, tests)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- Battle effects (TASK-240).
- Precompiled shader caches or export-time baking.

## Implementation notes

_Idea only._
