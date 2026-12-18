# TASK-275n: Terrain load time (4c/n) – terrain and buildings fade in and go near-first

- **Status**: blocked
- **Layers**: presentation (terrain / terrain_near / buildings / buildings_far chunk layers, `ChunkRings`, fade)
- **Depends on**: TASK-275m
- **Sections**: ARCHITECTURE "Chunked world", "Terrain rendering"; TASK-275b (fade); TASK-275j Implementation notes §1, §3
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look, perf-scale

## Goal

Fine terrain and buildings are built only in the start view behind the loading screen; beyond it coarse terrain shows until the fine chunk fades in, and far buildings fade in. With 275k/275l/275m (and later 275g) "scene built" reaches <= 30 s.

## Context

- 275j bounds ("scene built"): terrain + terrain_near layers off −3.4 s (47:45) / −4.6 s (Vilnius), buildings* −2.3 / −10.7 s. Terrain plan 12.4 / 15.3 s worker time (~115 µs per vertex, 84 fine chunks = the whole cut); buildings 9.2 / ~43 s.
- Terrain and buildings do not fade in yet; reuse 275b's fade (instance uniform / transparency 0 → 1 over 0.6 s) so no new pipeline compiles.
- Start rules (frustum ∩ reach + 300 m, no 1.5 factor while loading) come from TASK-275m (mechanism folded in from TASK-275d), which leaves these layers as "full".
- Siblings: TASK-275m (4b, roads + the near-first mechanism folded in from TASK-275d).

## Decisions so far (2026-12-18, human)

- Terrain layers go near-first too; far ground stays coarse until the fine chunk fades in.
- Load gate: >= 70 % of the terrain + buildings layers-off bound, re-measured at task start.
- The stretch goal lives only here.

## Acceptance criteria (testable)

- [ ] Before any change: with a throwaway switch (not committed) that skips far terrain and building chunks, time the three hexes with `tools/load_time.sh` (median of 3); record the re-measured bound. If it is < half of the 275j figures, stop and ask the human.
- [ ] Chunks of `terrain`, `terrain_near`, `buildings`, `buildings_far` built after the first frame start at fade 0, rise monotonically and reach 1 within 1 s; chunks built behind the loading screen start at 1; frame suite +0 pipeline compiles.
- [ ] The `terrain` / `terrain_near` / `buildings` / `buildings_far` rows in `chunk_rings.tres` use the 275m start rule; the set built before the first frame = chunks touching (start frustum ∩ reach + 300 m) (test per layer).
- [ ] No hole: every ground point of the cut has coarse or fine terrain at the first frame and during the fade (test: sample a grid over the cut); fine and coarse do not z-fight while fading (fine fades over coarse, then coarse hidden).
- [ ] Terrain seams between a fine chunk and the coarse terrain stay within the existing skirt / seam tolerance (existing seam test still passes).
- [ ] The view ring completes <= 10 s after the first frame at 60 FPS; an early pan builds the nearest unbuilt chunk first.
- [ ] `LOAD_FULL=1` (275m) waits for these layers too.
- [ ] Load gate: "scene built" drops by >= 70 % of the re-measured terrain + buildings bound at 47:45, town and Vilnius (median of 3, RX 580 / i5-2500K).
- [ ] Stretch, not a gate: 47:45 <= 35 s, town <= 22 s, Vilnius <= 45 s; with 275k/275l/275m (275g later) "scene built" <= 30 s.
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (views start, overview, mid, in_forest, village, town), recorded (`--record`, `docs/perf/history.csv` committed), rows in Implementation notes; first-second hitch after the loading screen not worse than the last recorded row.

## Playtest (for the human)

1. Load 47:45, the town and Vilnius; read `Load timeline:`.
2. In the first 10 s zoom out, tilt and pan: coarse ground at worst, never holes; fine terrain and far buildings fade in without popping or flicker where coarse meets fine.
3. After ~15 s the picture equals the old fully built scene.

## Player manual

None (load time only).

## Out of scope

- Cheaper terrain / building plans (TASK-275e); road chunks (TASK-275m); vegetation masks (TASK-275g).

## Implementation notes

_Filled in by the agent when done._
