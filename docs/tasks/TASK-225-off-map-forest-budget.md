# TASK-225: Off-map forest frame budget – the ring and the off-map margin cost ≤ 1.5 ms at the closest zoom

- **Status**: ready
- **Layers**: presentation (`ForestField` impostor LOD / density off the map, `RealScaleVegetation` stand mask, `MapBackdrop.forest_band`)
- **Depends on**: TASK-204
- **Sections**: TASK-204 "Implementation notes" (frame rows, paired breakdown); ADR 0035; docs/GPU_SCATTER_PATTERNS.md (read first); CLAUDE.md performance budget
- **Model**: sonnet
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

Looking at the map edge from up close costs no more frame time than before TASK-204, while the landscape past the edge still reads as the same forest.

## Acceptance criteria (testable)

- [ ] **Verify first (2026-12-22, human):** this task was written before the TASK-275 load series (275a–275q, 275f) and TASK-278 rebuilt the ring, chunk and ground-height paths. Before any change, re-check the problem and its numbers against today's code (re-measure / re-shoot as the criteria below describe) and update this task's Context and numbers; if the problem is gone or changed, stop and report to the human instead of implementing.
- [ ] Paired breakdown at corner 1.2 (`tools/perf.sh --only=...`, baseline = TASK-204 "before" snapshot vs after): frame Δ ≤ +1.0 ms (TASK-204 ended at +1.36 ms; forest field 0.47 → 1.46 ms, 324 k → 1001 k triangles). Rows east / south / corner at 1.2, 5, 24 recorded before / after (avg and GPU ms, triangles).
- [ ] Lever chosen by measurement, e.g. impostor thinning past the hexes (per-item phase, no wave; keeps canopy coverage via the shell), a lower density in the playable mesh's 6-unit off-map margin + ring band, or a band measured from the hexes (CLAMP_MARGIN + R_imp) instead of the playable mesh; the rejected options and their numbers in the notes.
- [ ] Off-map canopy still closed: no visible gaps in forest past the border at 1.2 / 5 (screenshots east, south, SE corner vs TASK-204 `after_*`); test that planned trees per stand-mask area off the map stay within the chosen share of the map's density.
- [ ] Inside the hexes nothing changes (density test on map stands, golden test unchanged).
- [ ] Frame suite gate: `tools/perf.sh --suite --compare` exits 0 on the target GPU (no view > 0.5 ms avg, > 10 % draws, a new compile or a hitch regression), the run is recorded (`--record`, `docs/perf/history.csv` committed with the task) and the table rows are in Implementation notes.

## Playtest (for the human)

1. Battle on Suwałki, zoom to the closest level at the east edge and the SE corner, pan along the border.
2. Expect: forest past the edge looks as dense as before, no thinning wave or pop-in, frame rate as smooth as over the map centre.

## Player manual

none

## Out of scope

- The map's own forest cost (the 16.7 ms rows already failed at zoom 5 before TASK-204).

## Implementation notes

_Filled in by the agent when done._
