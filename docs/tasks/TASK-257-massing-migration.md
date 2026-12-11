# TASK-257: Unit model pipeline: move the other vehicles to massing data

- **Status**: idea
- **Layers**: presentation (models), data
- **Depends on**: **TASK-256e**
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

M1A2 SEPv3, K9, 2S19 Msta-S, BM-27 Uragan and Homar-K are rebuilt on approved massings like the T-72B3 pilot, so every vehicle can be corrected in the editor.

## Context

Decided 2026-12-11: only the T-72B3 moves in the foundation; the rest after the pilot is accepted. Infantry (`pl_mech_infantry`, `ru_motor_rifle`) stays as is.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Order of the vehicles; one task or one per vehicle?
2. Does each vehicle need calibrated blueprints first (TASK-256a) or can its massing be extracted from today's code?
3. Acceptance per vehicle: no visible change, or the human corrects the massing in the editor on the way?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Infantry.

## Implementation notes

_Idea only._
