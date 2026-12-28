# TASK-261: Unit model pipeline: per-vehicle variation and battle damage

- **Status**: idea
- **Layers**: presentation (UnitModels), maybe core events
- **Depends on**: **TASK-256e** (soft: TASK-260, TASK-259)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Ten tanks on the field do not look like copies: stowage, tarps and camouflage nets (draped over the massing by a simple cloth relaxation), mud amount vary by a per-vehicle seed; battle damage from the game state (lost skirts, scorch, wreck) shows on the model.

## Context

Presentation must stay deterministic and read-only (CLAUDE.md rules 3 and 4): the seed comes from the unit id, damage from events / state. TASK-254 made each vehicle its own unit. Mud on the lower hull exists since TASK-317f (ULTRA, which becomes HIGH, ADR 0056).

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Which variation items; how many variants per unit type?
2. Cloth relaxation: build time per vehicle, cached per seed?
3. Damage states: which ones, from which state values (hp, destroyed) or events?
4. Draw budget with variation (ModelMerge, ≤ 8 draws).
5. Frame suite gate.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

probably a line about vehicle damage looks

## Out of scope

- Camouflage schemes and markings (TASK-029, TASK-063).

## Implementation notes

_Idea only._
