# TASK-226: Water continues past the map edge – rivers and lakes in the off-map ring

- **Status**: idea
- **Layers**: core (`WaterTerrain` / water network over the theatre margin), presentation (`WaterField`, water surfaces, `RingSurface`)
- **Depends on**: TASK-204, TASK-223e
- **Sections**: ADR 0034, ADR 0035; ARCHITECTURE "The `true` ring"; TASK-204 "Implementation notes" (water)
- **Model**: opus
- **Tags**: battle-look

## Goal

A river that crosses the map border keeps flowing past it and an off-map lake is water, not flat ground painted water-blue – so the edge of the map is not given away by the water.

## Acceptance criteria (testable)

- [ ] Every river of the tactical layer that crosses the playable rect continues as a water surface over the whole ring (14 units), with the same width / shape rules (TASK-223j) and no step or gap at the border (test: water polygon continuous across the border, width ratio across it ≤ 1.1).
- [ ] Off-map lakes of the layer are water surfaces at the layer's lake level with shoreline from the ring height (today: flat ground at lake level with the satellite colour).
- [ ] The ring ground is shaped by the off-map water like the map (banks, no water on bank slopes – TASK-223e playtest 2 rules); `RingSurface` and `WaterTerrain` agree at the border (test: |Δh| ≤ 0.01).
- [ ] Rules are untouched: off-map water has no gameplay effect (no hexes there); determinism kept.
- [ ] Build cost: off-map water adds ≤ 0.3 s to the battle load (worker), frame Δ ≤ 0.5 ms at the edge.

## Playtest (for the human)

1. Battle on Suwałki, find a river or lake at the map border, look across the edge at zoom 5 and 24.
2. Expect: the water runs on past the edge without a cut, banks look like on the map.

## Player manual

none

## Out of scope

- Crossing rules (TASK-223f).

## Implementation notes

_Filled in by the agent when done._
