# TASK-256d: Unit model pipeline: massing editor over the blueprints

- **Status**: idea
- **Layers**: tools (editor UI), presentation (live preview)
- **Depends on**: **TASK-256a**, **TASK-256b** (soft: TASK-256c)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: opus
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

The human shapes a unit's massing directly and simply: four orthographic views over the calibrated blueprints, drag points, type exact lengths and angles, see the 3D result live, and approve the massing when it is right.

## Context

Human (2026-12-11): wants a very simple editor for manual corrections of the procedural models, and asked specifically to set exact angles such as the front armour slope. No mockup exists: needs `/design-ui` before implementation (CLAUDE.md).

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).
- Must-keep (human, 2026-12-11): very simple to use; blueprint behind each view with an opacity control; segment length and angle readout, angle typed as an exact number; 3D preview; an 'approve massing' action that locks it (hash) for the detail stage.

## Open questions (for /refine-task)

1. Where it runs: Godot tool scene (real model renderer, live rebuild) or the unit catalog web page (three.js preview, no Godot)?
2. Angle reference: from vertical (armour convention) or from horizontal; which end of the segment stays fixed when an angle is typed?
3. Snapping (to blueprint edges, to grid, to symmetric points), undo / redo, symmetry left / right.
4. Editing round primitives (wheels, barrel) and pivots (turret ring, trunnions) in the same views?
5. Lock: who can unlock (human only), what happens to the detail stage after an unlock (re-anchor, re-run the gate)?
6. Mockup via `/design-ui` – which variants?

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none (developer tooling), unless the editor is later exposed to modders

## Out of scope

- Detail editing (TASK-256e); vertex sculpting (never: breaks regeneration).

## Implementation notes

_Idea only._
