# TASK-260: Unit model pipeline: shared library of parametric detail parts

- **Status**: idea
- **Layers**: presentation (src/presentation/models/parts/)
- **Depends on**: **TASK-256e**
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Common details – hatches, periscopes, smoke grenade launchers, machine guns (NSVT, M2), antennas, jerrycans, ERA bricks, tow hooks, lights – are built once very well as parametric parts; the detail agent only places them on a massing, so quality grows with every unit instead of depending on one agent run.

## Context

`model_parts.gd` and `weapons/` already share some parts; most details are rebuilt inside each model file.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. List of parts for the first pass and their parameters.
2. Each part checked by its own render sheet / reference (`tools/render_unit.sh`-like)?
3. LOD behaviour per part (dropped at which screen size, ADR 0040)?
4. Placement API on massing anchors (TASK-256e).

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Unit-specific unique parts.

## Implementation notes

_Idea only._
