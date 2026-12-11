# TASK-263: Unit model pipeline: PBR material calibration against photos

- **Status**: idea
- **Layers**: presentation (materials), tools
- **Depends on**: – (soft: TASK-258)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Matte paint, steel, rubber, glass and lenses use measured PBR values and match the colour / brightness of reference photos under the game light, like the crop palette does with `tools/reference_colours.sh`.

## Context

`Frame.kit_tank_materials` defines the unit materials; `tools/reference_colours.sh` (TASK-250a) measures reference photo regions for fields.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Reference photos: which, licence, how lighting differences are handled?
2. Measured values per faction paint (Polish / Russian green) or per material only?
3. Test that keeps materials inside measured ranges (like `test_crop_palette.gd`)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Camouflage patterns (TASK-029).

## Implementation notes

_Idea only._
