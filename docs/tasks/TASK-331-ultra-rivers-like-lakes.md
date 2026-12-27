# TASK-331: ULTRA rivers look like the lakes

- **Status**: ready
- **Layers**: presentation + data
- **Depends on**: TASK-317e, TASK-317f
- **Sections**: GDD "Visual direction"; ARCHITECTURE "Graphics quality"
- **Model**: opus
- **Topic**: Visual realism
- **Tags**: battle-look

## Goal

On ULTRA every water on the map is one family: rivers and streams get the dark, mirroring water and the living shore of the lakes.

## Context

Remark of the human after review 1 (2026-12-26): "the water in the lakes looks sensational, but the rivers stayed as they were, this should probably be unified". TASK-317e gave the lakes their own shader (`water_lake_scene.gdshader`, `SceneWater`, ADR 0052); rivers kept the shipped `water_surface.gdshader` and only got darker. Overview and limits of the series: TASK-317b. Runs before TASK-317g, which judges the whole picture.

## Decisions so far

- Same water for rivers and lakes on ULTRA; HIGH is not changed (human, 2026-12-26: detail stays on ULTRA for now).
- The planar mirror stays off (D3D12 descriptor limit, ADR 0052): analytic sky and tree line, as on the lakes.

## Acceptance criteria (testable)

- [ ] River and stream reaches use the lakes' colour by depth, sky mirror, tree line and Fresnel from the same `SceneWater` data; no second set of colours.
- [ ] Flow stays readable: ripples run downstream along the reach (test on the direction), not with the wind; narrow streams (< 6 m) are calmer **[ASSUMPTION]**.
- [ ] At a mouth no seam: colour and mirror strength differ by ≤ 5 % between the river's end and the lake beside it, on stills of at least two mouths **[ASSUMPTION]**.
- [ ] Reed belts, wet bank band and stones follow the rivers by the lakes' rules, thinner on narrow water; none on bridges, fords or roads (test).
- [ ] Far rivers that are drawn by the terrain (paint) have the same tone as the near mesh; no visible jump at the hand-over at 0.2 to 1.5 km.
- [ ] Water outline, level, fords and rules unchanged.
- [ ] ULTRA within the shared limits of TASK-317b (avg ≤ 28 ms, p95 ≤ 33.3 ms, ULTRA − HIGH ≤ 12.0 ms) and the descriptor step-down test of TASK-317e still passes at 1024.
- [ ] HIGH unchanged in picture and cost; `tools/perf.sh --suite --compare` exits 0 and is recorded, ULTRA recorded separately.
- [ ] Before / after pairs: a river in town, one in open country, two mouths, a stream, and one far view.

## Playtest (for the human)

1. Ultra, Suwałki: follow the Czarna Hańcza from the town lake out of the town. Water, reeds and bank should not change their look at the mouth.
2. Watch the flow for a while: it should run downstream and not flicker.

## Player manual

none (look only, ULTRA).

## Out of scope

- HIGH, water rules, boats, the planar mirror.

## Implementation notes

_Filled in by the agent when done._
