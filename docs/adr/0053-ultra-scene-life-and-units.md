# ADR 0053: Signs of life and grounded units on the ULTRA level

- **Status**: accepted (2026-12-26, decided during TASK-317f; the human delegated the choices)
- **Date**: 2026-12-26
- **Task**: TASK-317f. Extends ADR 0049 to 0052; ADR 0040 (`ModelSizeFloor`) stays as it is.

## Context

The town of the ULTRA level was handsome and dead: empty car parks, bare balconies. The units stood on the hex-sized slope of the terrain lattice and not on the ground the player sees, drove through standing grass, and their hulls were clean. Nothing may touch the rules (cover, movement, line of sight), HIGH stays as it is in picture and cost, and new materials cost sampler descriptors (ADR 0052).

## Decision

1. **Civilian cars are our own meshes, one mesh for all types** (`SceneCarModels`). No CC0 / CC-BY set of ordinary cars with matching quality, far models and without brand marks was found (Poly Haven has a single covered car). Six types are rows of numbers in `SceneLife` (length, width, pillars, roof line), lofted into one vertex table texture per level of detail; the instance says which type it is. So a town of cars is two materials and a few draws.
2. **Cars are planned on the CPU, per tile, on workers** (`SceneCarPlan`, `SceneCars`). Bays exist only as map geometry cut on the CPU (`TownParking`, `TownPavingLook`), so a shader hash cannot know them. What stands in a place follows from the place alone, so any tiling gives the same cars. Bays keep clear of poles, fences and street furniture by their own rules; only cars in yards ask for those. So there are two chunk layers: bays, seen from 1.7 km, and yards, which end at about 500 m, where the fences end too, so no fence is planned for a car's sake alone. Every tile is planned in four short jobs; the rows of a yard are kept per cell, and the roads, pavings and rail beds round a job are gathered once (`SceneCarRoads`). Yards of the outskirts hold no cars: they would need all power lines planned (6.5 s of worker time).
3. **No car on a carriageway.** A parked row on a street without bays would stand on ground vehicles drive on; such streets stay empty.
4. **A car a unit stands on or drives over is gone for the rest of the battle** (`SceneCars.clear_way`). `CarClearance` follows every moving vehicle and squad and clears its outline, a strip beside it and two metres ahead. Look only: no rule knows the cars, so they may not stand where a unit is. A crushed car would be war damage, which this step leaves out.
5. **Run-over ground is channel A of the damage field** (`DamageStamp.Kind.LANE`, `TrackLanes`). Every grass and crop layer reads that field already, so flat grass costs no texture, no sampler and no pass; it is 22 % as high as before. Channel A was kept for rubble (TASK-195), which now needs another place. It is read only where `damage_on` is 2, which only ULTRA sets. Lanes stay out of the field's CPU reference (`stamps()`, `depth_at`, `item_at`), which only knows craters and scorch; they have their own bounded list for redrawing (the oldest are forgotten).
6. **Units stand on the drawn ground with their own wheelbase** (`UnitView.footing`, `Locomotion.stand_height`, `UnitModels.stance`): the hull takes the slope between its own first and last road wheel, and its height is the one that makes the largest gap or sinking smallest, also where the slope is steeper than the hull may tilt. Every soldier of a squad has a height of his own (`UnitFooting`). Over water the ground is the water level, as on HIGH, and a bridge deck counts before both. Markers drape over the same ground.
7. **Mud is a variant of the hull paint** (`SCENE_LOOK` in `camo_paint.gdshaderinc`), swapped into the shared materials when a model is made (`ModelMerge.use_look`), so the models themselves are untouched.
8. **Life on balconies**: loggias are painted, so washing, flower boxes and cupboards there are drawn by the facade shader; on balconies that stand out they are one more mesh over the same instance rows and the same material as the balconies (`SceneParts.home_mesh`), folded away in the vertex shader where a balcony has nothing.
9. **Benches, bins and bin shelters are the same planner with a denser table** (`SceneLife.furniture_of`): where they may stand stays with `TownFurnitureRules`.
10. **Rowing boats belong to the jetties** (`ShoreProps.plan_boats`) and share their wood material.

11. **The light a unit keeps far away belongs to the battle mood** (`BattleMood`, group "Units"): strength, edges, reach in metres, and how far pale paint is pulled down. A storm needs much of it, haze and clear weather little; one constant in the shader made units glow in bright moods and desert camouflage shine in the shade.

## Consequences

- Cars in yards appear at about 500 m, bays from far: from further away a yard is empty. The far end is spread over the last third, so they come one by one.
- With the size floor a unit seen from further away is larger than life, a car is not. Beyond the distance in the task's notes the two may not be compared by eye.
- A lane is as fine as a texel of the damage field (4 m), so it is a little wider than the vehicle.
- A warm-up counts pairs of material and vertex format: the boats share the jetties' wood but not its vertices, and compiled in play until `ShoreProps` looked at both.
