# TASK-240: Warm up battle effects during loading – no shader-compile hitch in the first fight

- **Status**: idea
- **Layers**: presentation
- **Depends on**: TASK-239 (soft: TASK-233, TASK-231)
- **Sections**: ADR 0036, TASK-239 (metrics), TASK-233 (effect pools)
- **Model**: sonnet
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first explosion, smoke, fire, wreck or crater of a battle does not hitch the game: every combat effect material and pipeline is compiled behind the loading screen, not on first use.

## Context

- Loading already shows a `LoadingScreen` and builds chunks with `ChunkManager.loading = true` (all cores); a warm-up step fits there (BattleController `_ready`, TASK-072b share of the progress bar).
- Effect pools are planned in TASK-233 (`SalvoFxPool` pattern, wreck smoke / fire lights): a warm-up should use the pooled instances, so it should know about that design.
- Typical technique: instantiate each effect / mesh / material once, hidden or off-screen (visible for one frame), then release. Forward+ ubershaders reduce but do not remove the cost; MSAA level and render features switched mid-run (TAA, SSAO) cause recompiles.
- Validated by TASK-239: the compile counter must stay flat during play and the worst frame of the combat views must drop.
- Sibling task: TASK-239.

## Decisions so far

- 2026-12-02 (human): detect **and** fix; this is the fix half, done after TASK-239.
- 2026-12-02 (human): placed in the `perf-scale` tag, after TASK-238.

## Open questions (for /refine-task)

1. Which effects are warmed: a fixed list (explosions, muzzle flashes, salvo trails, wreck smoke / fire, craters, burn decals, motion dust) or derived from a registry so a new effect cannot be forgotten? A test that fails for an unregistered effect?
2. How does the warm-up draw: one frame under the loading screen, behind the first real frame, or spread over several frames to keep the loading bar moving? Budget for the added loading time (seconds)?
3. Does it also cover the first use of unit models, quality-level switches and render features (TAA, SSAO, MSAA), or only combat effects?
4. Must it respect the quality levels (warm only what the current level uses), and re-run when the player changes graphics options mid-battle?
5. What if the loading path is skipped (screenshot / perf tools, tests)? Must the suite measure with and without warm-up?
6. GPU-compute layers (ForestFullTrees pipeline): already created at load, or also hitching on first use?
7. Acceptance: which TASK-239 metric thresholds define "no hitch" on the RX 580 (compile count in play = 0, worst frame under N ms)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None.

## Out of scope

- Measurement and gating (TASK-239).
- Precompiled shader caches or export-time baking.

## Implementation notes

_Idea only._
