# TASK-197: Landmark buildings and close-up building detail

- **Status**: idea
- **Layers**: presentation (building templates, `src/presentation/buildings/`)
- **Depends on**: TASK-194a, TASK-194b, TASK-196b
- **Sections**: ADR for buildings (TASK-193); `/model-unit` habit for reference images
- **Model**: opus
- **Topic**: Real-scale look
- **Tags**: battle-look

## Goal

The buildings a player recognises – churches, silos and grain elevators, water towers, factory chimneys, town hall / station / school – look like themselves, and ordinary buildings hold up when the camera comes within ~100 m.

## Acceptance criteria (testable)

- [ ] Templates (pure mesh builders on the same API as TASK-194) for: church (nave + tower + steep roof, tower spire / onion by region), grain silo cluster, water tower, factory hall with chimney and ventilators, chimney / cooling tower, barn with ramp, kiosk / shed, petrol station canopy; OSM tags (`building=church`, `man_made=silo|water_tower|chimney`, `amenity=place_of_worship`, `shop`, `railway=station`) choose the template, with footprint fitting rules.
- [ ] Close detail by rule at LOD0 only: window frames and sills as geometry, door steps, gutters and downpipes, chimney caps, roof ridge tiles, satellite dishes on blocks (hashed), TV antennas / masts on some house roofs (hashed, "sometimes", not on every house), other small roof / wall clutter that adds realism; fences are TASK-274f.
- [ ] Close detail exists only for buildings near the camera **and in the frame** (human, 2026-12-13): nothing is built or drawn for buildings outside the view or beyond the LOD0 range; it fades / hands over with the LOD0 detail, no popping.
- [ ] Per template a reference sheet (real photos' proportions from the research, recorded in the task) and a screenshot at 0.4 / 1.2 distance; the agent compares them and states deviations.
- [ ] Triangle budgets per template recorded; LOD1 provided; frame time over the densest village unchanged within 0.5 ms.
- [ ] Tests: each template builds for its sample footprints within bounds; tag selection picks the template; defaults when the tag is missing.

## Playtest (for the human)

1. Find the churches, silos and the factory areas of Suwałki: they read as such from 1 km and from 100 m.

## Player manual

None.

## Notes for refinement

- **Reduced 2026-12-28:** TASK-317d and 317f built part of the close detail on ULTRA, which becomes HIGH (ADR 0056): gutters, downpipes, chimneys, aerials, vents, door steps, canopies, balconies, window depth (traced in the shader, not geometry). Left here: the landmark templates, satellite dishes, and whatever close detail /refine-task still finds missing, built on `SceneParts` / `SceneFacade`.

- Human, 2026-12-13: close up the houses need gutters, sometimes antennas and similar small things for realism, only on close-ups of buildings that are in the frame. Consider splitting at /refine-task: landmark templates vs ordinary-building close-up detail (the latter may be GPU-placed per the performance rules, docs/GPU_SCATTER_PATTERNS.md).
- Follows the building look review after TASK-196b (TASK-196a playtest notes: flat close-ups, too many dark facades).

## Out of scope

- Interiors; destruction; exact copies of real buildings.

## Implementation notes

_Filled in by the agent when done._
