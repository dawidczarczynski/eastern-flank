# TASK-275: Terrain load time – measure every stage of the terrain viewer load and cut the biggest ones

- **Status**: idea
- **Layers**: presentation (map build, chunk prebuild, loading), tooling (measurement)
- **Depends on**: – (soft: TASK-270)
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; ADR 0044 appendix ("Today's map build headless"); Implementation notes of TASK-266
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

The terrain of a battle cut appears on screen much sooner: the time from picking a hex to "scene built" is attributed stage by stage, and the biggest stages are cut at runtime – without the full map bake.

## Context

- TASK-272a / ADR 0044: a full bake of the campaign area is ~14.3 GB for only −5 s (Suwałki battle) / −21 s (town cut). Not worth it now; savings must come from the runtime build.
- The devtools terrain viewer (`TerrainViewController`, `TerrainViewSetup`) loads only the terrain of a contact-battle cut – no units, no HUD, no portraits – so its load time is pure terrain / map build. It is the measuring instrument for this task.
- Known numbers: terrain viewer at Suwałki 47:45 `MapView.build` 113 s headless, "scene built" 197 s on Windows / RX 580, measured before the last TASK-266 fix (not re-measured since). Town cut after TASK-266: `MapView.build` ~23 s headless (ribbons 11.8, water 2.5, tree lines 1.1, buildings 1.0, backdrop 0.7, ~6 s unlisted); `suwalki_battle` `MapView.build` 14.5 s with only 2.6 s ribbons (~12 s unlisted); chunk prebuild ~9 s; terrain macro 1.9 s; the rest to "scene built" unmeasured (terrain rings, scatter warm-up, shader compiles).
- TASK-270 (town road ribbon cuts) already removes part of the town ribbons.

## Decisions so far

- 2026-12-17, human: savings must come from outside the map bake ("musimy szukać innych oszczędności").
- 2026-12-17, human: TASK-272b / 272c (map bake) withdrawn.
- 2026-12-17, human: no battle-vs-viewer comparison now – focus only on cutting the terrain load time ("skupiamy się na cięciu czasu renderowania terenu"). Units, portraits and HUD are out of scope.

## Open questions (for /refine-task)

1. Which hexes are the reference set (e.g. Suwałki 47:45, the town cut, a forest/lake hex, Vilnius 64:17) and the target in seconds to "scene built" for each.
2. Measurement: a per-stage timeline to "scene built" on the target GPU (main-thread time vs. worker time, what blocks the loading screen vs. what could finish after it), logged by the viewer itself or by a tool – which.
3. What the ~6–12 s "unlisted" part of `MapView.build` is, and the ~20+ s between `MapView.build` and "scene built".
4. Which stages may move behind the first frame (show the near ring, finish far rings / prebuild in the background) without visible pop-in – what pop-in is acceptable.
5. Split: measurement + quick wins in this task, one follow-up task per big stage – or one task.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

None (load time only).

## Out of scope

- The full map bake (ADR 0044, TASK-272b / 272c).
- Units, unit portraits, battle HUD load.
- Comparing battle load with the viewer load.

## Implementation notes

_Idea only._
