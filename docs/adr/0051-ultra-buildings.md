# ADR 0051: Buildings of the ULTRA level

- **Status**: accepted (2026-12-26, decided during TASK-317d; the human delegated the choices)
- **Date**: 2026-12-26
- **Task**: TASK-317d. Extends ADR 0050, 0049 and 0043.

## Context

On ULTRA the ground and trees of TASK-317c stood beside smooth boxes with one even grid of flat windows. The blocks need the rhythm of real Polish estates, readable from 700 m, without changing the footprints and heights of the map, without a jump between the levels of detail and without any cost on HIGH.

## Decision

1. **A facade is data**: strings of column letters (`SceneBuildings`, `data/visuals/scene_buildings.tres`). `SceneFacade` picks a string per wall from type, storeys, length, side and building id; the choice travels as one packed number per vertex. The shader (`building_scene.gdshaderinc`) and the geometry (`SceneParts`) read the same number.
2. **Balcony stacks in the outline are used as such.** OSM footprints of the Suwalki estates contain them as pieces 2 to 4 m wide, 1 to 2 m before the wall; those walls become loggias (`SceneFacade.is_bay`).
3. **Depth is traced in the shader** (view ray to the pane or into the loggia, sun ray back out through the opening), not built. Geometry is only what changes silhouette or casts shadow: parapets, roof houses, vents, chimneys, balconies, canopies, gutters, the paved strip.
4. **No distance fade of the facade.** Openings are box-filtered by the pixel's footprint, so LOD0 and LOD1 draw the same wall; flat-roofed buildings keep their whole outline at LOD1 on ULTRA.
5. **Parts are one more chunk layer** of instanced unit boxes, planned on the workers. It is a CPU plan because every item follows from the outline's edges and the wall patterns (map geometry, not a hash scatter); it does not grow with the screen. A six-storey balcony stack is one instance.
6. **ULTRA compiles its own shader variants** (`SceneGround.variant_of`, `#define SCENE_LOOK`); HIGH's code paths are untouched.
7. **Untagged high buildings get a flat roof** at their full height on ULTRA; HIGH draws them as gabled barns. One rule (`BuildingMass.made_flat`) decides it for the mass, the roof colours and the silhouette's height; a tagged roof shape or a tagged material of a pitched roof keeps the pitch.
8. **A balcony that would reach into a neighbour becomes a loggia**, for the whole wall. `BuildingMeshes.scene_plans` decides it once for LOD0, LOD1 and the parts, so the painted wall and the geometry agree.
9. **Lawn meets the strip along the walls.** The 4 m paving the importer lays around estate blocks and detached houses is drawn as lawn on ULTRA (`TownGroundMap.lay_lawn_to_walls`, a second picture for the terrain shader alone). Paved OSM areas and the inner city keep theirs; every other reader of the classes sees the baked ones.

## Consequences

- A new kind of facade is a line of data; more than 96 patterns or 256 letters need larger arrays in the shader (a test compares the sizes).
- The parts are view only: no game rule knows balconies or parapets.
- The stills and the frame suite of battles that start far out did not switch LOD0 and the near terrain on; `SCREENSHOT_NEAR=1` does. The recorded history stays without it until a task moves it over; `tools/perf.sh` refuses to record or compare with it.
