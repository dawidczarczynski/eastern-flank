# TASK-301: Grade-separated crossings follow-ups: build budget, furniture and trees on raised roads, embankment tint, shared embankments

- **Status**: blocked
- **Layers**: presentation (road elevation solver, road furniture / scatter placement, embankment shading)
- **Depends on**: TASK-255
- **Sections**: TASK-255 Implementation notes ("What is left", decisions, measurements)
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Split from TASK-255 ([NIGHT DECISION] 2026-12-23): the first slice is merged (height profile, raised ribbons, decks, piers, abutments, embankments). This task covers what that slice left open.

## Acceptance criteria (testable)

- [ ] Elevation solve within the TASK-255 budget of 50 ms. Ground sampling is the cost (~95 ms), so use one bulk query; tighten `test_road_elevation_timing`.
- [ ] Road furniture (lights, delineators, signs, guardrails) on raised stretches sits on the raised road, not at the old ground level.
- [ ] Trees and shrubs are cleared from the embankment footprint, not only from the road width.
- [ ] Parallel carriageways share one embankment, with no V-shaped gully between them.
- [ ] The embankment colour matches the surrounding ground. In the 32:37 cut it reads saturated green next to dry yellow grass (orchestrator's look at `t255_sbs_node_1.2.png`).
- [ ] A short slip road meets the lower road smoothly (optional).
- [ ] Frame suite `--compare` exits 0, then `--record`.

## Playtest (for the human)

Terrain viewer → hex 32,37. Look along the ramps of the cloverleaf at world (35.6, 36.1):
- lamps and guardrails stand on the raised road;
- no half-buried trees on the slopes;
- one embankment under both carriageways;
- the slope colour blends with the field.

## Player manual

The real-scale look section of the manual mentions overpasses (game-designer).

## Out of scope

- Railway overpasses (needs rail polylines, TASK-219b / TASK-299).

## Implementation notes

