# TASK-259: Unit model pipeline: procedural wear from curvature and AO

- **Status**: idea
- **Layers**: presentation (unit material shader)
- **Depends on**: **TASK-258** (soft: TASK-062)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Vehicles look used: paint worn on edges, dirt in crevices, rust streaks under bolts, mud on the lower hull and running gear, dust on horizontal surfaces – driven by the baked curvature / AO maps like smart materials, no hand painting.

## Context

TASK-062 (done) gives a weathering paint on RGB vertex masks – a coarse version of this. TASK-317f added mud on the lower hull (ULTRA, which becomes HIGH, ADR 0056) as a variant of the hull paint; this task replaces or extends it. The battle has weather / terrain look work that could drive mud and dust amount.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Which wear layers and in which order; strength per faction / per unit type?
2. Static per unit or driven by game state (wet weather, distance driven)?
3. Shader cost on the target GPU at company scale; quality levels?
4. Reference photos for calibration (see TASK-263).

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Per-instance variation (TASK-261).

## Implementation notes

_Idea only._
