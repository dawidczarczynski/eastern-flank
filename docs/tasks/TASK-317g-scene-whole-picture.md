# TASK-317g: Model scene (6/6) – whole picture, moods, carry-over and review 2

- **Status**: blocked
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317f, TASK-331
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering", "Unit visuals"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

The scene looks as one picture in every mood, and it is decided what the whole game takes over.

## Context

Overview, shared decisions, limits and review plan: TASK-317b. Wet surfaces of the morning after rain (TASK-325) are carried on ULTRA here **[ASSUMPTION]**.

## Acceptance criteria (testable)

- [ ] One tonal order in every scene view (ground < road < sunlit wall) and one style; each part that stands out is fixed or listed with a reason.
- [ ] All five moods render on `scene_estate_200`, `scene_estate_700` and `scene_lake_200`; `storm` is tuned first; morning after rain has wet ground, roads and roofs.
- [ ] Every mood stays within the ULTRA limits on the scene views.
- [ ] A table technique by technique: ms (on / off), video memory, load, verdict "goes to HIGH" (fits 60 FPS on the RX 580) / "stays ULTRA" / "dropped".
- [ ] Follow-up tasks for all maps are proposed (one change each, estimated ms, the HIGH sum within +0.8 ms or the optimisation needed first); `game-designer` writes the rows as `idea`.
- [ ] ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 12.0 ms per view **[ASSUMPTION]**.
- [ ] Load time and video memory of `contact_battle` and `suwalki_battle` within the series limit (TASK-317b); ULTRA also starts and plays on `suwalki_battle`.
- [ ] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [ ] REVIEW 2: `/home/dawid/eastern-flank-grafika/scena-2.html` (Polish) with pairs (today's HIGH / final ULTRA) for all scene views and moods, sliders, OK / bad + note, copy button and the technique table.
- [ ] Notes list honestly what still falls short of the reference stills (never committed); new assets credited.
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. Open `scena-2.html`, mark each mood and area, decide what goes to HIGH, copy the notes back.
2. Play one turn of `contact_battle` with `--quality=ultra`: smooth (above 30 FPS) and consistent.

## Player manual

none (moods per battle are described by TASK-324).

## Out of scope

- Changing HIGH (the follow-ups do), a mood per battle (TASK-324), HUD (TASK-327), destruction (TASK-326).

## Implementation notes

_Filled in by the agent when done._
