# TASK-262: Unit model pipeline: evaluate models at game camera distance and light

- **Status**: idea
- **Layers**: tools
- **Depends on**: – (soft: TASK-256e)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Models are judged the way the player sees them – game camera distance, game sun, on the battle terrain – next to a reference photo, not only on the close-up render sheet; a model that reads well at game distance wins over one with more detail.

## Context

`tools/render_unit.sh` renders on a neutral grid; `tools/screenshot.sh` renders the battle. The detail agent (TASK-256e) could use this view in its render-compare loop.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Which camera distances and angles (game zoom levels), which terrain / light setups?
2. Scoring: image metrics (silhouette contrast, mean colour vs photo) and / or a vision-model critique with a fixed rubric?
3. Where the result appears (render sheet column, unit catalog screen)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none (developer tooling)

## Out of scope

- Changing game camera or lighting.

## Implementation notes

_Idea only._
