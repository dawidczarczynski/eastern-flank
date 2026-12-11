# TASK-256c: Unit model pipeline: automatic first massing from blueprints or a reference GLB

- **Status**: idea
- **Layers**: tools, presentation (massing data)
- **Depends on**: **TASK-256a**, **TASK-256b** (soft: TASK-180, TASK-181)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: opus
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

A unit's first massing is generated automatically from its calibrated blueprints (visual hull from the view silhouettes) or from its reference GLB, so the human only corrects it instead of starting from nothing.

## Context

`tools/glb_measurements.gd` already extracts section profiles and constants (DECK_H, TURRET_X, ROAD_WHEELS …) from a GLB; `tools/silhouette.gd` computes per-view IoU. The fit would move massing outline points to maximise IoU against the blueprint / GLB silhouettes.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Silhouette extraction from line drawings (filled outline vs hatching, text, dimension lines) – automatic, or the human paints a mask?
2. Which bodies are found automatically (hull, turret, gun, wheels) and which come from a template per vehicle type (tracked / wheeled / launcher)?
3. Fit target: IoU threshold per view, maximum number of outline points per body (simple, editable outlines over exact ones)?
4. Run time budget (the GLB measurement takes ~20 s)?
5. Triggered from the unit catalog as a job (like `analyze`)?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none (developer tooling)

## Out of scope

- Manual editing (TASK-256d); details (TASK-256e).

## Implementation notes

_Idea only._
