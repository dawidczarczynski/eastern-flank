# TASK-258: Unit model pipeline: bake high-detail geometry into normal / AO / curvature maps

- **Status**: idea
- **Layers**: presentation (models, materials), tools
- **Depends on**: **TASK-256b** (soft: TASK-256e)
- **Sections**: ARCHITECTURE "Unit visuals", GDD "Visual direction"
- **Model**: opus
- **Topic**: Unit model pipeline v3
- **Tags**: units

## Goal

Small details (weld seams along plate edges, bolts, cast-steel turret texture, rubber texture) come from a procedurally built high-detail version baked into normal, AO and curvature maps on the low game mesh: much more visible detail with fewer triangles.

## Context

Today details are geometry or absent; AO is analytic per vertex (`occlusion_bake.gd`, TASK-085), wear uses RGB vertex masks (TASK-062). Budgets: ADR 0010, ADR 0040, ≤ 8 draws (ADR 0037). The frame limits of ADR 0056 apply.

Epic (human, 2026-12-11): "most realistic, visually attractive unit models while staying procedural – no hand 3D modelling". Flow: the human shapes the massing over calibrated blueprints, then an agent adds details only. Siblings: TASK-256a blueprints → 256b massing data → 256c auto massing → 256d massing editor → 256e detail agent stage; then 257 migration, 258 bake, 259 wear, 260 parts library, 261 variation / damage, 262 game-distance evaluation, 263 PBR calibration, 264 model life. Existing pipeline: MeshKit (ADR 0012), ModelMerge (ADR 0037), MeshLods (ADR 0023), unit budgets (ADR 0010, 0040), unit catalog (TASK-037), GLB reference + measurements + silhouette IoU (TASK-179 … 182).

## Decisions so far

- 2026-12-11: split into foundation TASK-256a–e plus separate follow-ups; T-72B3 is the pilot, the other vehicles migrate later in one task (TASK-257), infantry stays as is.
- 2026-12-11: camouflage schemes and markings are not part of this epic (TASK-029 camo shader and TASK-063 markings stay as they are).
- 2026-12-11: placed at the end of the backlog (units are not the current focus; buildings first).


## Open questions (for /refine-task)

1. Bake on the GPU in Godot at build / load time, or offline with the result committed (data size is not a constraint, load time is)?
2. UV unwrapping of procedural meshes: automatic box / triplanar projection, or atlas per MeshKit primitive?
3. Texture resolution per vehicle and memory budget; one atlas per unit to keep ≤ 8 draws?
4. Which details move from geometry into the maps (and the triangle saving)?
5. Shared across factions (geometry is faction-independent, materials differ)?
6. Frame suite gate (`tools/perf.sh --suite --compare`).

## Acceptance criteria (testable)

To be written in /refine-task.

## Player manual

none

## Out of scope

- Wear rules (TASK-259).

## Implementation notes

_Idea only._
