# TASK-239: Frame suite hitch metrics – worst frame, hitch count and shader-compile counter, with a relative regression gate

- **Status**: done
- **Layers**: tools / presentation (perf suite; debug hook for first_fight) – core: none
- **Depends on**: TASK-230 (done); soft: TASK-231, TASK-233
- **Sections**: ADR 0036, docs/TOOLS.md `tools/perf.sh --suite` (no GDD section: tooling)
- **Model**: sonnet
- **Topic**: Frame budget for a dense battlefield (ADR 0036)
- **Tags**: perf-scale

## Goal

The frame suite shows hitches that an average hides: a first-use shader or pipeline compile can cost one frame tens of milliseconds while avg stays at 60 FPS. The suite reports, per view, the worst frame of the whole view, the number of frames over a threshold and the compiles that happened, and `--compare` fails when they regress. TASK-240 (warm-up) is validated by these numbers.

## Context

- Today `PerfSuite.step()` samples only after the 40 settle frames, so a compile when a view's content first appears is never measured. avg / max / gpu / cpu stay on the 150 steady frames (history stays comparable).
- Godot counters: `Performance.PIPELINE_COMPILATIONS_CANVAS/MESH/SURFACE/DRAW/SPECIALIZATION`.
- `stress` must be the last view of its group (it builds a crowd). New view `first_fight` plays effects through real event paths (like `debug_salvo` / `debug_wreck_demo` / StressBattle; simulation untouched).

## Decisions (2026-12-02, human interview)

1. Metrics are "whole-view": every frame of a view incl. the 40 settle frames is timed. New values per view: `hitch_ms` (worst frame of the whole view), `hitches` (frames over the threshold), `compiles` (rise of the summed PIPELINE_COMPILATIONS_* monitors since the view began).
2. Triggers: the stress build is measured with the whole-view window, and a new view `first_fight` (one scripted salvo + explosion + wreck) is added to group `suwalki`. Order: `overview, mid, shore, in_forest, first_fight, stress` – `first_fight` is the first view that shows any effect (fresh scene), directly before `stress`, which stays last (it then mainly times craters, fire and burns; the rest was shown by `first_fight`). No separate group/process.
3. Gate (`--compare`, exit 3): compiles +1 or more vs the last matching row, OR (`hitch_ms` > 10 ms AND > 20 % worse). The 0.5 ms avg / 10 % draws rule stays. The absolute "zero compiles in play" gate is TASK-240's job.
4. `perf.sh --suite --cold`: every compile really happens (throw-away user dir, Godot pipeline cache disabled via override, e.g. `rendering/rendering_device/pipeline_cache/enable=false`). Limit, to be stated in docs: the GPU driver's own shader cache cannot be cleared portably. History gets a `mode` column (`warm` | `cold`).
5. Hitch threshold 25 ms, one top-level value `hitch_ms` in `tools/perf_views.json`.
6. If the compile counters are unusable on the Windows / D3D12 build: `compiles` prints `n/a` (blank in history, not gated); hitch_ms / hitches keep working and gating; finding noted in Implementation notes.

## **[ASSUMPTION]** list

- **[ASSUMPTION]** New history columns are appended at the end: `hitch_ms,hitches,compiles,mode`. Old rows stay valid: blank new fields, a missing `mode` counts as `warm`, no gate against a blank old value.
- **[ASSUMPTION]** `view_hash` includes the `first_fight` settings of a view; the threshold is NOT part of it.
- **[ASSUMPTION]** `SUITE_ROW` gets `hitch_ms hitches compiles` appended (12 fields; `compiles` is an int or `n/a`); `parse_log` still accepts old 9-field rows.
- **[ASSUMPTION]** "Counter unusable" = the monitors are not exposed, or a `--cold` run reports 0 compiles in every view (a cold run with zero compiles is implausible); then compiles are `n/a` for the run and a note says why.
- **[ASSUMPTION]** The hitch bookkeeping is a small pure class (`src/presentation/frame_hitches.gd`, RefCounted) tested in `tests/unit/`; `perf_suite.gd` stays thin. Python parts are tested in `tools/test_perf_history.py` (run by `tools/check.sh`, step "perf history tests"). `check.sh` has no GPU, so the suite itself is verified by recorded runs on the RX 580.
- **[ASSUMPTION]** `first_fight` is a view entry with `"first_fight": true` and a `focus`; a new hook `debug_first_fight()` in `src/presentation/battle_controller.gd` picks a volley-capable unit and an enemy target, plays `debug_salvo`, then `debug_wreck_demo` on the target, and returns a note. `PerfSuite.parse` rejects a `first_fight` view that is not directly before a `stress` view or the group's last view, or that follows a `stress` view.

## Acceptance criteria (testable)

- [ ] `SUITE_ROW` has 12 fields: the old 9 plus `hitch_ms` (%.2f), `hitches` (int), `compiles` (int or `n/a`); `parse_log` reads it, and still reads an old 9-field row (new values blank / None).
- [ ] A SUITE_ROW with 10 or 11 fields, or a non-numeric `hitches`, raises ValueError.
- [ ] The whole-view window covers frames 1..190 (40 settle + 150 sampled): a 60 ms frame at settle frame 3 gives `hitch_ms` 60.00 and `hitches` 1 while `max_ms` and `avg_ms` still use only frames 41..190 (helper test).
- [ ] The helper counts a frame as a hitch only when it is strictly over the threshold: with 25 ms, frames of 25.0 and 25.1 ms give `hitches` 1.
- [ ] The threshold is read from the top-level `hitch_ms` of `tools/perf_views.json` (25); a missing or non-positive value makes `PerfSuite.parse` return an error.
- [ ] `compiles` = (sum of the five PIPELINE_COMPILATIONS_* monitors at the view's end) - (sum when it began), never negative (helper test with fake counter values 4 -> 7 gives 3).
- [ ] Counters not exposed, or a `--cold` run with 0 compiles in every view: every row prints / reports `compiles` as `n/a`, history field blank, no compiles gate, one SUITE_NOTE / table note says why.
- [ ] `tools/perf_views.json` group `suwalki` lists the views in the order overview, mid, shore, in_forest, first_fight, stress; `PerfSuite.parse` rejects `first_fight` after `stress`, `first_fight` not followed only by `stress`, and `stress` not last.
- [ ] `first_fight` runs on a scene where no effect was shown before: no earlier view of the group has `first_fight` or `stress`, and its hook plays the salvo and the wreck only when the view begins (test: parse order; hook leaves `GameState` unchanged).
- [ ] `view_hash` of `first_fight` changes when its `first_fight` / `focus` entry changes and does not change when `hitch_ms` in the views file changes.
- [ ] History: `COLUMNS` ends with `hitch_ms,hitches,compiles,mode`; appending to an old file (14-column header, 6 rows) rewrites the header with the 18 columns and keeps the 6 rows readable (blank new fields).
- [ ] `--record` still refuses a run with a missing view, or a run mixing device / viewport / quality, and now also a run mixing modes (exit 1, nothing written).
- [ ] `perf.sh --suite --cold` passes `--mode=cold` to `perf_history.py report`, sets the pipeline cache off via override and uses a throw-away user dir; without it the mode is `warm`; `mode` is written to every recorded row and printed in the table header.
- [ ] `compare`: a row with compiles 2 vs a matching old row with compiles 1 is flagged (exit 3); compiles 1 vs 1 or 0 vs 3 is not.
- [ ] `compare`: `hitch_ms` 12 vs old 9 (+33 %, > 10 ms) is flagged; 9 vs 6 (<= 10 ms) is not; 40 vs 35 (+14 %) is not; 100 vs 70 is flagged.
- [ ] `compare`: a view identical to its old row (same avg, draws, hitch_ms, compiles) is not flagged; the 0.5 ms / 10 % draws rule still flags as before.
- [ ] `compare` never matches a row of another `mode` or another `view_hash`; an old row without `mode` matches `warm` only; a blank old `hitch_ms` / `compiles` is never gated against.
- [ ] `format_table` shows `hitch ms`, `hitches` and `compiles` columns (`n/a` when unusable).
- [ ] docs/TOOLS.md (suite line: new columns, `first_fight`, `--cold` and its driver-cache limit, new gate) and the header comments of `perf.sh` / `perf_history.py` are updated; ADR 0036 gets a consequences note on hitch metrics; `docs/perf/history.csv` is migrated.
- [ ] `tools/check.sh` passes.

## Playtest (for the human)

1. `tools/perf.sh --suite --record`; then `tools/perf.sh --suite --cold --record`.
2. Both tables list six suwalki views (incl. `first_fight`) plus `default_battle`, with `hitch ms`, `hitches`, `compiles`. The cold run should show compiles > 0 at least on `first_fight` / `stress`; the warm run usually fewer.
3. Judge: `hitch_ms` under ~25 ms and `hitches` 0 = smooth; `hitch_ms` far above `max_ms` of the same row = a hitch in the settle frames (a compile or load). A second warm run unchanged should pass `--suite --compare` (exit 0).
4. Report whether `compiles` showed `n/a` on the Windows build.

## Player manual

None.

## Out of scope

- Fixing hitches / warming up effects (TASK-240); Shader Baker / export presets.
- An absolute zero-compile gate; running the GPU suite from `tools/check.sh`.

## Implementation notes

- `src/presentation/frame_hitches.gd` (`FrameHitches`, tested in `tests/unit/test_frame_hitches.gd`): whole-view window of 190 frames (worst frame, frames strictly over the threshold) next to the 150 sampled frames for avg / max; `compiles` = rise of the summed `PIPELINE_COMPILATIONS_*` monitors, never negative. `tools/perf_suite.gd` stays thin: it feeds every frame to the helper, reads the counter before the view's content is built (a stress build / the first effects count; the build's own CPU time is not a frame), prints a 12-field `SUITE_ROW` plus `SUITE_INFO mode warm|cold`; `parse` reads the top-level `hitch_ms` (25) and rejects a missing / non-positive one and a misplaced or focus-less `first_fight`.
- `first_fight`: `BattleController.debug_first_fight()` (small hook) plays `debug_salvo` and `debug_wreck_demo` for the pair of `StressBattle.first_fight_pair(state)` (volley / barrage-capable unit, nearest enemy vehicle; pure, tested not to touch the state). The hook itself needs the whole battle scene, so "GameState unchanged" is verified only via the pure selector (state snapshot test) and the view-only debug paths it calls (a state-hash test of the hook itself only if a cheap battle fixture appears); it was verified on the GPU run (note `first_fight played: unit 4 fires at 6`).
- `tools/perf_history.py`: `COLUMNS` +`hitch_ms,hitches,compiles,mode`; an old file is rewritten with the 18 columns on the next append (old rows keep blank new fields and a blank mode = warm); `--mode`, `SUITE_INFO mode` mixing check (exit 1); gate: compiles +1, or `hitch_ms` > 10 ms and > 20 % worse; blank old values never gated; compare key includes mode. `mark_unusable_compiles` makes compiles `n/a` when a row lacks them or a cold run counted 0 everywhere. Tests in `tools/test_perf_history.py` (42 tests).
- `perf.sh --cold` -> `SCREENSHOT_COLD=1` -> `tools/screenshot.sh` rsyncs the Windows mirror to its own copy `<mirror>-cold` and writes an `override.cfg` only there (never into the shared mirror or the repo; a normal run deletes a stale one in its run dir; Windows build and mirror required, else exit 2; `/override.cfg` is gitignored) with `rendering/rendering_device/pipeline_cache/enable=false` and a custom user dir name (`%APPDATA%\eastern-flank-cold-<pid>`); both are removed at exit (INT / TERM included; `%APPDATA%` unresolved or an override write failure aborts with exit 2; leftovers older than a day are swept at the next cold start).
- Measured on the RX 580 (Windows D3D12 build, 1920x1061, HIGH/fsr2_quality): **the compile counters work on the Windows build (no `n/a`)**. Input for TASK-240: compiles appear when content first shows (mid 45, first_fight 8, stress 2), not later. `--cold` ~ warm on D3D12 ("PSO caching is not implemented"; the driver cache stays). Warm and cold runs are practically identical (mid 45 compiles, first_fight 8, stress 2, others 0; hitch ms mid ~38, shore ~21, in_forest ~35, first_fight ~35 warm / 16 cold, stress ~100 / 87): Godot's pipeline cache is not implemented on D3D12 (the engine prints "PSO caching is not implemented"), and the driver's own cache stays, so `--cold` mostly guards against a future cache. The compiles happen when a view's content first appears (mid: 45), in the first frames after a camera jump, so most hitches sit in the settle frames. The warm re-run `--suite --compare` exits 0 (counts stable between runs); baseline recorded (one warm, one cold).
