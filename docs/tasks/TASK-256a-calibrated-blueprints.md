# TASK-256a: Unit model pipeline: calibrated blueprints per view in the unit catalog

- **Status**: idea
- **Layers**: tools (unit catalog web tool), data (unit.json)
- **Depends on**: – (soft: TASK-037, TASK-179)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: sonnet
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Each unit gets one reference drawing per orthographic view (side, front, rear, top), calibrated to metres, so the massing editor and the agents work on the same measured background instead of each agent measuring a drawing by eye.

## Context

Today a unit has free-form reference images (e.g. `docs/design/units/units/t72b3/drawing_1.jpg` with side, front and rear on one sheet) and the agent measures it itself ("~162 px/m, ground at y 456" in `blueprint.md`). The GLB route (TASK-179) already renders ortho views at known scale – those could be one source of calibrated views.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Calibration UI: click the ground line and two points, type the known length (e.g. road wheel spacing 0.82 m)? Plus a vertical reference / rotation fix for skewed scans?
2. One sheet with several views (crop rectangles per view) or one image per view only?
3. Where is the calibration stored: `unit.json` (schema change in `unit.schema.json`) or a separate `blueprints.json`?
4. Common origin across views: hull nose (x = 0) and ground (h = 0) as in vehicle_frame.gd – how does the human mark the hull nose in each view?
5. Are GLB-rendered ortho views (`reference_views/glb_*.png`) accepted as calibrated blueprints automatically?
6. Licence of blueprint images (CC / own drawings) – recorded like the reference photos?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none (developer tooling)

## Out of scope

- The massing editor itself (TASK-256d).
- Automatic massing from the drawings (TASK-256c).

## Implementation notes

_Idea only._
