# TASK-226b: Water past the map edge (2/2, view): off-map river and lake surfaces and banks over the ring

- **Status**: ready
- **Layers**: presentation (`WaterSurfaces`, `WaterField`, `WaterBankLook`, `RingSurface`, `MapView`) – presentation-engineer
- **Depends on**: TASK-226a
- **Sections**: ADR 0034 (water network), ADR 0035 (continuous map edge); ARCHITECTURE "The `true` ring"; TASK-204 "Implementation notes" (water); docs/GPU_SCATTER_PATTERNS.md not needed
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

A river that crosses the map border keeps flowing past it and an off-map lake is real water with a shore, not flat ground painted water-blue – so the water no longer gives away the edge of the map. This part draws the enlarged network of TASK-226a.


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

- [ ] (From TASK-226a, [NIGHT DECISION] 2026-12-22) Load time: `WaterTerrain.for_grid_ring` costs ≈ 2 s more than `for_grid` on Suwałki (TASK-226a only allowed +0.3 s). Build it on a worker behind the loading screen, or make the lake pull in the ring coarser or the margin smaller, so that battle load time grows by ≤ 0.3 s, measured with the load stage timings. Call `grid.ring()` on the main thread before any worker reads the theatre layer, because its caches take no lock.
- [ ] (From TASK-226a) The ring ground reads `WaterTerrain` off the map, so off-map water does not float above it. `TheatreMargin` / `RingSurface.corners` delegate to `MapRing`, so the drawn ring and the water use one DEM.
- [ ] Every river of the layer that crosses the playable rect continues as a water surface over the whole ring (14 units); polygon continuous across the border and width ratio across it ≤ 1.1 (test on a shipped Suwałki cut with a river at the edge).
- [ ] Off-map lakes of the layer are water surfaces at the layer's lake level with the shoreline cut from the ring height (test: lake level ≥ ring height inside the polygon edge, bed below level).
- [ ] The ring ground is shaped by the off-map water like the map (banks, no water on bank slopes – TASK-223e playtest 2 rules): `RingSurface` and `WaterTerrain` heights agree at the border, |Δh| ≤ 0.01 (test along the border incl. a river crossing).
- [ ] Frame Δ ≤ 0.5 ms at the edge (east, south, SE corner at 1.2 / 5 / 24, `tools/perf.sh`), numbers before / after in the notes; screenshots vs TASK-204 `after_*`.
- [ ] Generated maps and `balanced` / LOW: the view is unchanged (golden backdrop test).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Battle on Suwałki; find a river and a lake at the map border; look across the edge at zoom 5 and 24.
2. Expect: the river runs on past the edge without a cut, step or width jump, banks look like on the map; the off-map lake is water with a shore, not blue-painted flat ground; nothing floats above or sinks below the ring ground at the border.
3. Check a river that only runs outside the map: it stays as before (no new water).
4. Pan along the whole edge at 60 FPS; check the load time against before.

## Player manual

none (visual continuity only; no rule or control changes).

## Out of scope

- The enlarged network itself (TASK-226a).

- Riparian belt, reeds, lilies, alder carr off the map (TASK-223g / 223k layers): possible follow-up.
- Rivers wholly outside the playable map (assumption 5); generated maps; crossing rules (TASK-223f).

## Implementation notes

_Filled in by the agent when done._
