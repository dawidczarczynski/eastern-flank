# TASK-317f: Model scene (5/6) – life and units

- **Status**: blocked
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317e, including the human's answers to review 1
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Unit visuals", "Terrain rendering", "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA the town feels inhabited, and tanks and infantry of the right size stand on its ground and stay readable.

## Context

Overview, shared decisions and limits: TASK-317b. Start with what review 1 marked bad. Trap: a TASK-317a study picture showed units up to 8x too large and the human noticed at once; check every size against a house. Code: `town_parking`, `town_furniture*`, `unit_view`, `ground_marks_view`.

## Acceptance criteria (testable)

- [ ] Review 1 remarks are each fixed or answered with a reason in the notes.
- [ ] Sizes (test on model bounds × 144.34 m): every unit model within ±10 % of its real dimensions, soldiers 1.6–1.9 m, cars 3.8–5.0 m; a pair shows the platoon beside a house.
- [ ] Parked civilian cars (ready-made CC0 / CC-BY models without brand marks where they are better, else own ones; military vehicles stay our own; ≥ 3 types, muted colours, intact) only in the bays and yards of the existing parking rules, deterministic, hidden where a unit stands **[ASSUMPTION]**.
- [ ] Bins and small props (e.g. washing on carpet frames) only where the existing street furniture rules allow them.
- [ ] A tank platoon and infantry touch the ground: no gap or sinking over 0.1 m on the scene's slopes **[ASSUMPTION]**.
- [ ] Moving vehicles leave tracks, flatten grass and raise dust; vehicles carry mud on the lower hull.
- [ ] Readability: unit-to-surroundings luminance contrast ≥ 0.8 × today's HIGH at 0.2 / 0.7 / 1.5 km, with and without unit markers, ≥ 6 units, ≥ 1 in shadow (mask from renders with and without units); numbers in the notes.
- [ ] No rule changes: cover, movement and line of sight stay (no test of `src/core/` changes).
- [ ] ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 12.0 ms per view **[ASSUMPTION]**.
- [ ] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [ ] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [ ] Before / after pairs incl. the platoon at 0.2 / 0.7 / 1.5 km; new assets credited; notes list what still falls short of the reference stills (never committed).
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. `contact_battle` with `--quality=ultra`: move a tank platoon down the main street and across the park grass.
2. Size against houses and cars, tracks, dust, no sinking; units findable at 1.5 km.

## Player manual

none (look only, ULTRA).

## Out of scope

- Explosions, smoke, wrecks (TASK-326), new military unit models (TASK-256a and later), civilians, markers and HUD (TASK-327), HIGH.

## Implementation notes

_Filled in by the agent when done._
