# TASK-240b: Warm up map layers behind the loading screen – no shader-compile hitch at the first look at a forest, lake or shore

- **Status**: blocked
- **Layers**: presentation (+ tools)
- **Depends on**: TASK-240 (soft: TASK-239 done)
- **Sections**: ADR 0036, TASK-239 (metrics), TASK-240 (compile-kind split, per-effect warm_up), docs/GPU_SCATTER_PATTERNS.md
- **Model**: opus
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first look at a forest, lake, shore or shrub field does not hitch the game: the map-layer materials and pipelines that block a frame are compiled behind the loading screen, not on first use, and the frame suite fails when a warm run still has a blocking compile.

Split off from TASK-240 (2026-12-22, human), which covers battle effects only. Measured 2026-12-04 / 2026-12-21 (RX 580, warm): `mid` 25 compiles (51 on 2026-12-04), `town` 25, `overview` 2; none hitches in today's runs, so this is a gate-and-hygiene task, not an urgent fix.

## Context

- **Technique (decided):** under the loading screen render a few frames from camera poses taken from the views of `tools/perf_views.json` (or a ring of poses around the start); not an off-screen material showcase.
- Loading already shows a `LoadingScreen` with `ChunkManager.loading = true`; the pose frames fit in BattleController `_ready` after the chunks are built, before the loading screen is removed.
- **Reuse, do not duplicate:** existing warm-up nodes `CropsWarmUp`, `GrassWarmUp`, `WarmUp_<kind>` in road_furniture_field.gd and the `WarmUp` class in src/presentation/warm_up.gd (grep CODEMAP); TASK-240's per-effect `warm_up()`.
- **Finding the source:** breakdown method of `tools/perf_profile.gd` / `SCREENSHOT_HIDE` – hide one layer at a time on the first approach to `mid` / `town` / `overview` and see which compiles disappear (candidates: forest, water, shrubs, shadows, grass, crops).
- TASK-240 adds the compile-kind split (DRAW blocking; SPECIALIZATION background) to `tools/perf_history.py` / `tools/perf_suite.gd`; this task builds the gate on it. Not every compile is a hitch: only blocking kinds count.
- GPU-compute layers (ForestFullTrees, GrassFar, CropsFar, ShrubsNear, FarSunShadow, terrain macro) go into the same table: are their pipelines created at load or compiled on first use? (docs/GPU_SCATTER_PATTERNS.md)
- Paths that skip the loading screen (screenshot / perf tools, tests) keep their own settle frames; the suite measures warm runs, so it depends on this warm-up.

## Decisions

- 2026-12-22 (human): technique = camera poses under the loading screen.
- 2026-12-22 (human): gate = a warm run of any view with blocking-kind (DRAW) compiles > 0 fails `--compare` (exit 3); SPECIALIZATION and other non-blocking kinds are only reported. Moved here from TASK-248 on 2026-12-04.
- 2026-12-22 (human): limits = "scene built" within +1 s; current quality level only (no re-warm after a mid-battle graphics change); skip-loading paths keep their own settle frames.
- **[ASSUMPTION]** Model opus (GPU pipeline / driver behaviour, timing between systems).
- **[ASSUMPTION]** Measure first (as TASK-240): the cause table is written before the fix.

## Acceptance criteria (testable)

- [ ] Measure-first table in Implementation notes, before the fix: for `mid` (25), `town` (25), `overview` (2) each compile source by layer, its kind (blocking DRAW / background SPECIALIZATION), found by hiding one layer at a time.
- [ ] The same table lists the GPU-compute layer pipelines (ForestFullTrees, GrassFar, CropsFar, ShrubsNear, FarSunShadow, terrain macro): created at load or compiled on first use.
- [ ] Every blocking compile source listed for `mid`, `town` and `overview` is warmed by camera-pose frames under the loading screen, reusing the existing warm-up nodes.
- [ ] After loading nothing is left drawn or changed: chunk / ring state equals the state without warm-up, simulation untouched, no RNG use outside `GameState.rng` (test where checkable).
- [ ] Gate (`tools/perf_history.py` / `tools/perf_suite.gd`), unit-tested in `tools/test_perf_history.py`: a warm run with a blocking compile > 0 in any view fails `--compare` (exit 3); a run with only SPECIALIZATION compiles passes (reported); old history rows without kinds still parse; `--cold` runs are not gated.
- [ ] Over 5 + 5 warm runs (before / after) on the RX 580: every view of `tools/perf_views.json` (incl. `first_fight`, `mid`, `town`, `overview`) has 0 blocking compiles in every after-run, and no view's worst frame (hitch ms) is worse than before (per-run table in notes).
- [ ] `tools/load_time.sh` "scene built" at the 3 hexes (47:45, town, 64:17) is within +1 s of the numbers at task start (median of 3; baseline recorded first).
- [ ] Warm-up covers only what the current quality level uses; a graphics change mid-battle is not re-warmed.
- [ ] Headless test: the pose warm-up is a no-op (no error, no leaked node) without a GPU / outside the tree; headless tests need no GPU.
- [ ] Frame suite gate (the task changes what the scene renders during loading): `tools/perf.sh --suite --compare` exits 0 on the target GPU, `--record`, `docs/perf/history.csv` committed, table rows in Implementation notes.
- [ ] `tools/readme_screenshot.sh` output `docs/images/gameplay.png` looks unchanged (Read it).

## Playtest (for the human)

1. Load Suwalki; the loading screen is not noticeably longer than before.
2. Fly the camera over a forest, a lake, a shore and a village for the first time.
3. Expect no stutter at the first look at any of them.

## Player manual

None.

## Out of scope

- Battle effects (TASK-240).
- Precompiled shader caches or export-time baking; the D3D12 driver's PSO cache itself.
- Mid-battle quality changes (no re-warm).
- Unit-model first use.

## Implementation notes

_Not started._
