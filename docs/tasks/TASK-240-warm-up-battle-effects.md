# TASK-240: Warm up battle effects and map layers during loading – no shader-compile hitch in play

- **Status**: idea
- **Layers**: presentation
- **Depends on**: TASK-239 (soft: TASK-233, TASK-231, TASK-275p)
- **Sections**: ADR 0036, TASK-239 (metrics), TASK-233 (effect pools)
- **Model**: sonnet
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first explosion, smoke, fire, wreck or crater of a battle does not hitch the game, and neither does the first look at a forest, lake or shore: every combat effect and map layer material and pipeline that blocks a frame is compiled behind the loading screen, not on first use.

Measured 2026-12-04 (frame suite baseline at faa6e7d, warm run, RX 580): `mid` 51 compiles inside the view (45 on 2026-12-03 – six more slipped in unrecorded), worst frame 38 ms, 2 frames over 25 ms; `first_fight` 8 compiles; `stress` 2 compiles and a 96 ms worst frame.

## Context

- Loading already shows a `LoadingScreen` and builds chunks with `ChunkManager.loading = true` (all cores); a warm-up step fits there (BattleController `_ready`, TASK-072b share of the progress bar).
- Effect pools are planned in TASK-233 (`SalvoFxPool` pattern, wreck smoke / fire lights): a warm-up should use the pooled instances, so it should know about that design.
- Typical technique: instantiate each effect / mesh / material once, hidden or off-screen (visible for one frame), then release. Forward+ ubershaders reduce but do not remove the cost; MSAA level and render features switched mid-run (TAA, SSAO) cause recompiles.
- Validated by TASK-239: the compile counter must stay flat during play and the worst frame of the combat views must drop.
- Sibling task: TASK-239.
- **Not every compile is a hitch** (to verify on Godot 4.5.1 / D3D12): the suite sums the five `PIPELINE_COMPILATIONS_*` monitors, but in Godot 4.4+ only some kinds block the frame (mainly `DRAW`; `SPECIALIZATION` compiles in the background while the ubershader draws). First step: report the kinds separately in the suite (table + history) and see which of `mid`'s 51 are blocking; the gate is then on the blocking kinds only.
- **Finding the source** at `mid`: the breakdown method of `tools/perf_profile.gd` – keep one layer hidden on the first approach to the view and see which compiles disappear (likely candidates: water, impostor shadows, shrubs).
- **Warm-up technique** for map layers: under the loading screen render one frame from each of a few camera poses (e.g. the views of `tools/perf_views.json`, or a ring of poses around the start), or show every layer's material once in a small off-screen viewport.
- **Evidence from TASK-275p (2026-12-21, RX 580, warm, 20 suite runs):** `first_fight` compiles 8 pipelines in **every** warm run (the D3D12 driver prints "PSO caching is not implemented", so they compile at run time on each launch), and its worst frame falls into two clusters, ~17 ms or ~32–39 ms (8 of 10 runs in the slow cluster, with or without the GPU mask pass). The recorded `first_fight` hitch row came from the fast cluster, so `--compare` flags `first_fight` in most runs of any task: this hitch makes the frame suite's hitch gate unreliable for every task. Acceptance for the effects part: over 5 + 5 warm runs (before / after) the `first_fight` worst frame stays in the fast cluster (< 25 ms) in every run and its compiles drop to 0; then re-record the baseline. Per-run table in TASK-275p's notes.
- Moved here from TASK-248 (2026-12-04, human): the map-layer compiles at `mid` and the warm compile gate ("a warm run with blocking compiles > 0 fails `--compare`").

## Decisions so far

- 2026-12-02 (human): detect **and** fix; this is the fix half, done after TASK-239.
- 2026-12-02 (human): placed in the `perf-scale` tag, after TASK-238.
- 2026-12-04 (human): scope widened to map layers (forest, water, shrubs, shadows – the 51 compiles at `mid`) and the warm-run compile gate; one warm-up mechanism for effects and map layers.

## Open questions (for /refine-task)

1. Which effects are warmed: a fixed list (explosions, muzzle flashes, salvo trails, wreck smoke / fire, craters, burn decals, motion dust) or derived from a registry so a new effect cannot be forgotten? A test that fails for an unregistered effect?
2. How does the warm-up draw: one frame under the loading screen, behind the first real frame, or spread over several frames to keep the loading bar moving? Budget for the added loading time (seconds)?
3. Does it also cover the first use of unit models, quality-level switches and render features (TAA, SSAO, MSAA), or only combat effects?
4. Must it respect the quality levels (warm only what the current level uses), and re-run when the player changes graphics options mid-battle?
5. What if the loading path is skipped (screenshot / perf tools, tests)? Must the suite measure with and without warm-up?
6. GPU-compute layers (ForestFullTrees pipeline): already created at load, or also hitching on first use?
7. Acceptance: which TASK-239 metric thresholds define "no hitch" on the RX 580 (blocking compile count in play = 0 in every warm view, worst frame under N ms)?
8. If only `DRAW` compiles block: does the gate ignore `SPECIALIZATION` entirely, or cap it (they still cost GPU driver time)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- Measurement (TASK-239); the absolute frame-time gate (TASK-248).
- Precompiled shader caches or export-time baking.

## Implementation notes

_Idea only._
