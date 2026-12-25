# TASK-317e: Model scene (4/6) – lake shore and review 1

- **Status**: blocked
- **Layers**: presentation + tools + data
- **Depends on**: TASK-317d
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality", "Terrain rendering"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA the town lake looks like water with a living shore, and the human can judge landscape and buildings.

## Context

Overview, shared decisions, limits and review plan: TASK-317b. Code: `water_surfaces.gd`, `water_surface.gdshader` (lake path), `water_bank_look.gd`. Look only: water outline, level and rules stay.

## Acceptance criteria (testable)

- [ ] Water colour follows depth: shallows show the bed within 2–8 m of the shore, deep water is dark **[ASSUMPTION]**.
- [ ] Ripples move with the wind direction of the clouds and do not repeat visibly in `scene_lake_700`.
- [ ] The far bank, island, trees and sky are reflected; the reflection technique is chosen with ms and MB numbers for ≥ 2 candidates.
- [ ] Reed beds 1.5–2.5 m high in irregular clumps replace the yellow tufts on the shore; GPU placed **[ASSUMPTION]**.
- [ ] A 0.5–2 m wet, darker bank band; stones where they help (CC0 / CC-BY).
- [ ] At least one jetty 8–20 m long on the park shore, placed deterministically, none inside buildings or on land only **[ASSUMPTION]**.
- [ ] ULTRA (1920x1080): every suite and scene view avg ≤ 28 ms and p95 ≤ 33.3 ms (hard), no hitch worse than HIGH, ULTRA − HIGH ≤ 11.5 ms per view **[ASSUMPTION]**.
- [ ] Load time and video memory of `contact_battle` noted before / after, within the series limit (TASK-317b).
- [ ] HIGH unchanged in picture (same test as 317b) and cost; optimisation failing twice → numbers noted, new optimisation task, move on.
- [ ] Before / after pairs for the lake views (same camera, ULTRA, HUD off); new assets credited; notes list what still falls short of the reference stills (never committed).
- [ ] REVIEW 1: `/home/dawid/eastern-flank-grafika/scena-1.html` (Polish, opens from disk) with today's HIGH / ULTRA pairs for all eight scene views, sliders, OK / bad + note per area (light and sky, ground, streets, vegetation, buildings, water), a copy button and the ms / load / memory table.
- [ ] Frame suite gate (HIGH budget of this part: 0 ms): `tools/perf.sh --suite --compare` exits 0 on the target GPU, is recorded (`--record`, `docs/perf/history.csv` committed) and the table rows are in Implementation notes; the ULTRA run is recorded separately.

## Playtest (for the human)

1. Open `scena-1.html`, mark each area OK / bad, copy the notes back.
2. In game (`--quality=ultra`), look at the lake shore at 200 and 700 m and move the camera: reflections and ripples stay stable.

## Player manual

none (look only, ULTRA).

## Out of scope

- Rivers elsewhere, water rules, boats, HIGH.

## Implementation notes

_Filled in by the agent when done._
