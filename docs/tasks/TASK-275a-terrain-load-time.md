# TASK-275a: Terrain load time – a per-stage load timeline of the terrain viewer, plus the cheap wins

- **Status**: ready
- **Layers**: presentation (map build, chunk prebuild, loading), tooling (measurement)
- **Depends on**: – (soft: TASK-270)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; ADR 0044 appendix ("Today's map build headless"); Implementation notes of TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The terrain viewer's time from picking a hex to "scene built" is attributed stage by stage by the game itself, the cheap stages are cut, and the big ones become follow-up tasks (275b, 275c, ...) aimed at **≤ 30 s on every reference hex** (the goal of the series, not necessarily of 275a).

## Context

- TASK-272a / ADR 0044: a full bake is ~14.3 GB for only -5 s / -21 s. Savings come from the runtime build; no bake.
- The terrain viewer (`TerrainViewController`, `TerrainViewSetup`) loads only the terrain of a contact-battle cut (no units, HUD, portraits), so its load is pure terrain / map build: the measuring instrument.
- Known (TASK-266): viewer at Suwałki 47:45 "scene built" ~197 s (Windows, RX 580, before the last fix, not re-measured); town cut `MapView.build` ~23 s headless (ribbons 11.8, water 2.5, tree lines 1.1, buildings 1.0, backdrop 0.7, ~6 s unlisted), 65 s to "scene built" in battle; `suwalki_battle` `MapView.build` 14.5 s (~12 s unlisted); chunk prebuild ~9 s; terrain macro 1.9 s; the rest unmeasured. Vilnius 64:17 (35 640 road runs) hung before TASK-266 and was not re-measured.
- TASK-270 (town road ribbon cuts) removes part of the town ribbons.
- Hooks: `BattleController` logs `Map build: %d ms; ribbons %s` (`FeatureRibbons.stats`); `ChunkManager.stats()` gives plan/build ms per layer; `ChunkManager.loading = true` behind the loading screen.

## Decisions

- 2026-12-17, human: savings come from outside the map bake; TASK-272b / 272c withdrawn.
- 2026-12-17, human: focus only on cutting terrain load time; units, portraits, HUD and battle-vs-viewer comparison are out of scope.
- 2026-12-17, human: target ≤ 30 s to "scene built" on every reference hex, on the target GPU (RX 580).
- 2026-12-17, human: the terrain may show earlier and far rings / chunks may finish in the background after the loading screen is gone, if far things come in gently (near terrain complete at once, far rings and detail arrive within a few seconds by fade, not pop).
- 2026-12-17, human: reference hexes are Suwałki 47:45 (rural / lakes), Suwałki town (`contact_battle` cut, frame-suite group `suwalki_town`), Vilnius 64:17 (largest town).
- 2026-12-17, human: split = 275a measurement + quick wins; 275b, 275c, ... one task per big stage, defined from 275a's measurement.

**[ASSUMPTION]** "scene built" = the existing moment the loading screen is released in the viewer (the marker TASK-266 reported); 275a names it in the timeline and keeps it unchanged.
**[ASSUMPTION]** A quick win = saves ≥ 1 s on at least one reference hex, ≤ ~150 changed lines, no structural change and no new background-streaming system.
**[ASSUMPTION]** Timings are taken on Windows Godot / RX 580 (as TASK-266), 3 runs per hex, median reported.

## Acceptance criteria (testable)

- [ ] The game logs one permanent load-timeline line per terrain-viewer load (not temporary prints): each stage with start, duration, thread kind (main / worker) and class (blocks the loading screen / could run after the first frame); a unit test checks the recorder (stages nest correctly, sums, ordering).
- [ ] Stages summed cover ≥ 95 % of the total time to "scene built" on each of the three hexes (unattributed remainder ≤ 5 %).
- [ ] The timeline names and times the former "unlisted" parts: ~6 s of the town `MapView.build`, ~12 s of `suwalki_battle`'s, and the stretch between `MapView.build` and "scene built" (rings, prebuild, scatter warm-up, shader compiles).
- [ ] Measured table (before) in Implementation notes for Suwałki 47:45, Suwałki town and Vilnius 64:17: total and per stage, main vs worker time; Vilnius reaches "scene built" at all (no hang; if it does not, the blocking stage is named).
- [ ] The recorder costs ≤ 1 % of the total load time (compare timeline-on vs a build without it, or the stage count × measured per-call cost).
- [ ] Each quick win has before/after ms for its stage and for the total on all three hexes in Implementation notes; each saves ≥ 1 s on at least one hex and none makes any hex slower than 1 % of its total.
- [ ] Output unchanged by quick wins: where a quick win is a pure reorder / cache, a test proves identical arrays (or identical mesh hash) to the previous build; before/after screenshots of the three hexes made with `tools/side_by_side.sh` look identical (tile compare ≤ 0.1 % max tile difference, or differences explained).
- [ ] Existing tests stay green; no new randomness outside `GameState.rng`; the build stays deterministic (same hex twice gives identical stats counts).
- [ ] Hand-off: idea tasks TASK-275b, 275c, ... exist in docs/tasks/ (one per stage costing > 5 s on any hex, plus one "show near terrain first, far rings fade in within N s" if the timeline shows it is needed), each with the measured stage cost per hex, the expected saving and whether it can move behind the first frame.
- [ ] Implementation notes state how far 275a got toward 30 s per hex (the three totals after quick wins) and the sum of expected savings of 275b/c... versus the remaining gap.
- [ ] (Only if a quick win changes what the battle scene draws – keep this line, add the layer's own budget in ms above it) Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU, the run is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Open the terrain viewer at Suwałki 47:45, Suwałki town and Vilnius 64:17; time each from click to the picture and read the timeline log line.
2. Expect each to be faster than the numbers in Context (or equal where no quick win applied), Vilnius to load, and the timeline to account for nearly all of the wait.
3. Compare the terrain with a screenshot from before the change: nothing looks different (terrain, roads, water, forest, buildings).

## Player manual

None (load time only).

## Out of scope

- The full map bake (ADR 0044, TASK-272b / 272c).
- Units, unit portraits, battle HUD load.
- Comparing battle load with the viewer load.
- The background ring-streaming system itself (follow-up task, if the timeline justifies it).
- Structural changes (per-chunk ribbons, shader drape): they become 275b/c...

## Implementation notes

_Filled in by the agent when done: what was done, decisions, known limitations._
