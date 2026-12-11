# TASK-256e: Unit model pipeline: detail stage on a locked massing

- **Status**: idea
- **Layers**: tools, presentation, agent workflow (.claude)
- **Depends on**: **TASK-256b**, **TASK-256d**
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: opus
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

After the human approves a massing, an agent adds details only (chamfers, bolts, hatches, hinges, ERA, stowage, materials, masks) and cannot change the shape or dimensions; review notes pinned on the render go back to the agent.

## Context

Today `/model-unit` and the `unit-modeler` agent own the whole model. `compare_silhouette.sh` already gates a model against a GLB with per-view IoU; here the same gate compares the detailed model against the approved massing. The unit catalog already queues `/model-unit` jobs.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).
- Must-keep (2026-12-11 proposal accepted): the massing file is read-only for the agent, enforced by a permission rule or hook, not only by the prompt; details anchored to massing surfaces so they follow later massing edits; silhouette gate vs the massing (IoU ≥ ~0.97 per view, outline dimensions ±2 cm) with a declared list of allowed protrusions (antennas, ERA, bins) and their maximum depth.

## Open questions (for /refine-task)

1. Exact gate numbers (IoU, ±cm) and how protrusions are declared and checked.
2. Boundary massing / detail: is anything that sticks out < ~10 cm automatically detail?
3. Anchor format (body + face + u/v + normal offset) shared with TASK-256b.
4. Pinned review notes: UI in the unit catalog (click on the sheet + text), stored where, how the job gets them.
5. Changes to `/model-unit`, `unit-modeler` agent definition and `docs/design/units/README.md` readiness states (e.g. `massing_approved`).
6. The T-72B3 pilot: re-detail on its approved massing and compare with today's model.

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Texture baking and wear (TASK-258, TASK-259).

## Implementation notes

_Idea only._
