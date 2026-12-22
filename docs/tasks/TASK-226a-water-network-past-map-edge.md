# TASK-226a: Water past the map edge (1/2, core): water network and render heightfield over map + ring from the real DEM

- **Status**: ready
- **Layers**: core (`WaterTerrain` / `WaterNetwork` / `RenderHeightfield` over map + ring, `RegionWater` margin) – gameplay-engineer
- **Depends on**: TASK-204, TASK-223e, TASK-223h, TASK-223j
- **Sections**: ADR 0034 (water network), ADR 0035 (continuous map edge); ARCHITECTURE "The `true` ring"; TASK-204 "Implementation notes" (water); docs/GPU_SCATTER_PATTERNS.md not needed
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A river that crosses the map border keeps flowing past it and an off-map lake is real water with a shore, not flat ground painted water-blue – so the water no longer gives away the edge of the map. This part builds the water model over the ring; TASK-226b draws it.


## Decisions (human interview, 2026-11-30)

0. **Split** (2026-11-30): TASK-226a core network over map + ring, TASK-226b drawing it.
1. **One bigger network**: `WaterNetwork` / `WaterTerrain` are built over map + ring (`RegionWater.cut` with a margin of at least the ring width + 1 unit, in metres, instead of `Scenario.WATER_MARGIN_M`), so levels, widths, confluences and banks stay consistent across the border. No second ring-only model.
2. **Layers**: the enlarged network stays pure in `src/core` (no Node); presentation only draws surfaces and banks. Game rules still look only at the playable map: off-map water has no gameplay effect, determinism kept.
3. **In scope**: rivers that cross the border (continue over the whole ring, same width / bank rules incl. TASK-223j) and off-map lakes (real polygon at the layer's lake level, shoreline from the ring height).
4. **Out of scope**: riparian belt, reeds, lilies, alder carr off the map (TASK-223g / 223k layers); crossing rules (TASK-223f); generated maps (no layer – behaviour unchanged).
5. **[ASSUMPTION]** Only lakes are taken from everywhere in the ring; rivers lying wholly outside the playable map and not crossing it stay out.

## Notes for the implementer

- Today `RenderHeightfield` reads the nearest edge tile off the grid bounds, so the ring would get clamped, not real, heights. The enlarged field must sample the same real DEM as `RingSurface` / `TheatreMargin` (e.g. `RenderHeightfield.from_dem` over map + ring), otherwise the border agreement below fails.
- Thread-safety: build and `prime` stay on the worker before the field is shared; afterwards read-only (as today). Memory: the render heightfield (25 m cells) grows with the larger rect – measure it and keep it within a small, stated budget (report MB before/after).
- Presentation must read the heightfield / network through the existing queries; no rules or river maths in the view layer.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 rebuilt the ring, chunk and ground-height paths. Before any change, re-check the problem and its numbers against today's code (re-measure / re-shoot as the criteria below describe) and update this task's Context and numbers; if the problem is gone or changed, stop and report to the human instead of implementing.
- [ ] `WaterNetwork` / `WaterTerrain` / `RenderHeightfield` are built over map + ring (14 units + 1) from `RegionWater.cut` with that margin; off-map heights come from the real DEM (same source as `RingSurface` / `TheatreMargin`), not the clamped edge tile (test: |field − layer DEM| over the ring away from water ≤ 0.06, as TASK-204).
- [ ] Rivers wholly outside the playable rect and not crossing it get no reach in the network (assumption 5).
- [ ] Water inside the playable map is unchanged by the enlargement: for a fixed cut, reach levels, widths, bed depths and `height_at` / `water_level_at` / `shore_at` on a sample grid over the map rect differ from the pre-change network by ≤ ε (ε stated in the test, e.g. 0.01 m; golden values recorded before the change). If a deliberate difference appears near the border, document its extent.
- [ ] `WaterValidator` passes on the enlarged network of every shipped map the validator / shipped-map tests already cover; no new violations.
- [ ] Rules untouched: no hex, pathfinding, visibility or combat result changes (existing tests green); same seed gives byte-identical network (determinism test).
- [ ] Generated maps (no layer) and `balanced` / LOW quality: behaviour unchanged (golden / existing tests).
- [ ] Every river crossing the playable rect continues in the network over the whole ring and every off-map lake of the ring is a water body at the layer's lake level; width ratio across the border ≤ 1.1 (test on Suwałki).
- [ ] Build cost: the enlargement adds ≤ 0.3 s to the battle load (on a worker, measured); heightfield memory before / after stated.

## Playtest (for the human)

none (core only; see TASK-226b)

## Player manual

none (visual continuity only; no rule or control changes).

## Out of scope

- Drawing the off-map surfaces and banks (TASK-226b).

- Riparian belt, reeds, lilies, alder carr off the map (TASK-223g / 223k layers): possible follow-up.
- Rivers wholly outside the playable map (assumption 5); generated maps; crossing rules (TASK-223f).

## Implementation notes

_Filled in by the agent when done._
