# TASK-264: Unit model pipeline: model life – suspension, track dust, exhaust, antenna sway

- **Status**: idea
- **Layers**: presentation (mechanisms, effects)
- **Depends on**: – (soft: TASK-256b)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Vehicles feel alive in motion: tracks and suspension follow the terrain, dust behind the tracks, exhaust smoke, antennas sway.

## Context

Mechanisms exist (ADR 0014: wheels, turret traverse, gun recoil); TASK-137 sized dust / smoke effects to real scale.

**Reduced 2026-12-28:** TASK-317f did part of this on ULTRA, which becomes HIGH (ADR 0056): hulls stand on the drawn ground by their own wheelbase, mud on the lower hull, tracks and flattened grass; the dust rises but is the old effect and large beside the vehicle. Left here: suspension that moves wheel by wheel, exhaust, antenna sway, and the look of the dust. No geometry change – a separate follow-up of the epic.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Suspension follow: per-wheel ground sampling cost at company scale?
2. Dust and exhaust: particle budget, tied to speed / terrain / weather?
3. Antenna sway: shader (vertex) or bone?
4. Frame suite gate.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Model geometry.

## Implementation notes

_Idea only._
