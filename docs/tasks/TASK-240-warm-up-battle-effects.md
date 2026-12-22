# TASK-240: Warm up battle effects behind the loading screen – no shader-compile hitch at the first fight

- **Status**: ready
- **Layers**: presentation (+ tools)
- **Depends on**: TASK-239 (done) (soft: TASK-233, TASK-231, TASK-275p)
- **Sections**: ADR 0036, TASK-239 (metrics), TASK-233 (effect pools)
- **Model**: opus
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The first shot, explosion, wreck smoke, fire or crater of a battle does not hitch the game: every combat effect material and pipeline that blocks a frame is compiled behind the loading screen, not on first use.

Measured (RX 580, warm): `first_fight` 8 compiles in every run although `MuzzleFlash`, `SalvoFxPool` and `InfantryFire` already have `warm_up()`; `stress` 2 compiles and a 96 ms worst frame (2026-12-04). Map-layer compiles (`mid`, `town`, `overview`) moved to TASK-240b.

## Context

- Loading already shows a `LoadingScreen` and builds chunks with `ChunkManager.loading = true`; warm-up steps fit in BattleController `_ready` (TASK-072b share of the progress bar).
- Existing pattern: per-effect `warm_up()` (src/presentation/muzzle_flash.gd, salvo_fx_pool.gd, infantry_fire.gd off-map spot). Other effect owners to check: wreck_smoke_pool.gd, fire_light_pool.gd, motion_fx_pool.gd, ground_marks_view.gd, particle_fx.gd, wreck_view.gd; `debug_first_fight` in battle_controller.gd (~line 1856) is the suite's scripted fight.
- Reuse the pooled instances of TASK-233 for warming where possible.
- **Not every compile is a hitch** (to verify on Godot 4.5.1 / D3D12): the suite sums the five `PIPELINE_COMPILATIONS_*` monitors, but in Godot 4.4+ only some kinds block the frame (mainly `DRAW`; `SPECIALIZATION` compiles in the background while the ubershader draws).
- **Finding the source:** breakdown method of `tools/perf_profile.gd` / `SCREENSHOT_HIDE` – hide one effect at a time in `first_fight` and see which compiles disappear.
- **Evidence from TASK-275p (2026-12-21, RX 580, warm, 20 suite runs):** `first_fight` compiles 8 pipelines in **every** warm run (the D3D12 driver prints "PSO caching is not implemented", so they compile at run time on each launch), and its worst frame falls into two clusters, ~17 ms or ~32–39 ms (8 of 10 runs in the slow cluster, with or without the GPU mask pass). The recorded `first_fight` hitch row came from the fast cluster, so `--compare` flags `first_fight` in most runs of any task: this hitch makes the frame suite's hitch gate unreliable for every task. Per-run table in TASK-275p's notes.
- Recorded baseline: `first_fight` 28.8 ms hitch, 8 compiles at commit b005598. `--compare` gates compiles +1, so 8 -> 0 is an improvement.

## Decisions so far

- 2026-12-02 (human): detect **and** fix; this is the fix half, done after TASK-239.
- 2026-12-02 (human): placed in the `perf-scale` tag, after TASK-238.
- 2026-12-22 (human): scope split – effects only here; map layers and the warm compile gate go to TASK-240b.
- 2026-12-22 (human): mechanism is **measured, not a registry**: keep per-effect `warm_up()` calls; a forgotten new effect is caught by the frame suite (`first_fight` must show 0 compiles). No registry, no scripted replay.
- 2026-12-22 (human): bar – `first_fight` 0 compiles and worst frame < 25 ms in every one of 5 warm runs, at most +1 s loading time.

## Acceptance criteria (testable)

- [ ] Diagnostic first: the suite reports compile kinds separately (table column or note); `docs/perf/history.csv` stays backward compatible (old rows still parse); `tools/test_perf_history.py` covers the split and old rows.
- [ ] Using that report and the hide-one-effect breakdown, the source of each of `first_fight`'s 8 compiles (and `stress`' 2) is listed in Implementation notes **before** the fix (which are blocking DRAW, which background SPECIALIZATION).
- [ ] Each identified effect / material / light variant is warmed under the loading screen via its `warm_up()` (new ones added where missing); no gameplay change, nothing visible after loading.
- [ ] **[ASSUMPTION]** Warm-up covers only what the current quality level uses; a graphics change mid-battle is not re-warmed.
- [ ] **[ASSUMPTION]** Where a pool exists (TASK-233), warm-up draws through the pooled instances and returns them idle.
- [ ] Headless test: every `warm_up()` is a no-op (no error, no leaked node) when called outside the tree / without a viewport.
- [ ] Over 5 + 5 warm runs (before / after) on the RX 580: `first_fight` compiles 8 -> 0 in every after-run and its worst frame < 25 ms in every after-run (per-run table in Implementation notes).
- [ ] `tools/load_time.sh` "scene built" at the 3 hexes (47:45, town, 64:17) is within +1 s of the current numbers (median of 3).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Start a Suwalki battle; the loading screen should not be noticeably longer than before.
2. Fire the first volley, then watch the first explosion and the first wreck smoke / fire.
3. Expect no stutter at the first shot, explosion or wreck smoke.

## Player manual

None.

## Out of scope

- Map-layer compiles (TASK-240b) and the warm compile gate.
- Unit-model first use; render-feature switches (TAA / SSAO / MSAA); mid-battle quality changes.
- The D3D12 driver's PSO cache itself; precompiled shader caches or export-time baking.
- Measurement infrastructure beyond the kind split (TASK-239).

## Implementation notes

_Not started._
