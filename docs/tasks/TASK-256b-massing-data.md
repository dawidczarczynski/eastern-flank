# TASK-256b: Unit model pipeline: massing as data, T-72B3 builds from it

- **Status**: idea
- **Layers**: presentation (src/presentation/models/), data
- **Depends on**: **TASK-256a** (soft: TASK-062)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: opus
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

The coarse shape of a vehicle (hull, turret, gun, wheels, bins) lives in a data file instead of numbers in code, so a human can edit it and a detail agent can rely on it; the T-72B3 is rebuilt from it as the pilot with no visible change.

## Context

Today shape and detail are mixed in one GDScript file per unit (e.g. `t72b3.gd`, 876 lines): profile points like `Vector2(1.2, 1.47)` define the glacis, so its angle (~73° from vertical) exists only implicitly. The idea: a massing = bodies, each the intersection of its side / top / front outline extrusions (what `Frame.profile` already does for one view), plus round primitives (wheels, barrel, drums: centre, radius, length) and pivots (turret ring, trunnions).

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).
- Must-keep (human, 2026-12-11): exact angles must be settable, e.g. the upper glacis at an exact angle from vertical – the massing format has to express segment angles, not only point coordinates.

## Open questions (for /refine-task)

1. File format: `.tres` resource class in `src/core/data/`-like place (but presentation-only) or JSON next to the catalog entry? Who loads it (UnitModels)?
2. Body representation: 3-view outline intersection only, or also revolve / loft bodies (cast turret dome)?
3. Named segments with locked angles (`upper_glacis: 68° from vertical, pivot at nose`) – stored as constraints or resolved to points?
4. Chamfers: part of the massing or a detail parameter?
5. How do detail parts reference the massing (body + face + u/v)? Shared with TASK-256e.
6. Pilot acceptance: pixel / IoU equality of the T-72B3 before and after (compare_silhouette against the old model), same draws and triangle budget?
7. Cache invalidation of `ModelParts.cached_meshes` when the massing changes (editor live preview).

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Other vehicles (TASK-257); infantry.
- The editor (TASK-256d).

## Implementation notes

_Idea only._
