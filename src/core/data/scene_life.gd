class_name SceneLife
extends Resource
## What shows that people live in the towns of the ULTRA quality level (TASK-317f, ADR 0053): parked
## cars, things on the balconies, more benches and bins, rowing boats at the jetties.
## data/visuals/scene_life.tres, part of SceneLook; lengths in metres, colours sRGB. Look data, read
## by the presentation layer (SceneCarPlan, SceneCars, SceneParts, ShoreProps); no rule reads it.

## The body of one car type, metres from its front bumper: the wheel centres, the foot and the head
## of the windscreen, the head and the foot of the rear window, the pillar behind the front door.
const SHAPE_FIELDS := 16

## Share of the bays taken in a car park (least and most: every park has its own) and beside a
## street, and of the cars that stand nose out.
@export_group("Cars")
@export var park_fill := Vector2(0.28, 0.72)
@export_range(0.0, 1.0) var street_fill := 0.55
@export_range(0.0, 1.0) var nose_out := 0.22
## Share of the cars beside a street that stand with the traffic.
@export_range(0.0, 1.0) var street_with_traffic := 0.85
## How far a car stands from the middle of its bay (metres) and from its direction (degrees).
@export var stray_m := Vector2(0.12, 0.3)
@export var stray_deg := 3.5
## Yards: share of the hard ground cells that hold cars, side of a cell, cars in a row, clear ground
## around a car, to a wall, to a tree or a thing of the street furniture, farthest road.
@export_range(0.0, 1.0) var yard_fill := 0.9
@export var yard_cell_m := 10.0
@export var yard_row := Vector2i(1, 4)
@export var yard_margin_m := 0.35
@export var yard_wall_m := 1.6
@export var yard_thing_m := 0.8
@export var yard_road_m := 80.0
## From car to car on a narrow lane, one behind the other.
@export var yard_lane_step_m := 6.0
## Room across a car takes in a row, the places a row tries about the middle of its cell (ahead,
## across), how near a wall it turns to, how near two rows can touch, the size of a trunk.
@export var yard_step_m := 2.7
@export var yard_shifts_m: PackedVector2Array = [
	Vector2(0, 0), Vector2(3.5, 0), Vector2(-3.5, 0), Vector2(0, 3.5), Vector2(0, -3.5)
]
@export var yard_face_wall_m := 25.0
@export var yard_near_m := 9.0
@export var trunk_m := 0.6
## Town zones (TownGroundRules.Zone) whose yards hold cars: not the zones with power lines
## (TownFenceRules.pole_zones), whose poles take seconds to plan as far as cars are seen.
@export var yard_zones: PackedByteArray = [1, 2, 3]
## A unit removes the cars it touches: room beside its hull, how far ahead of its nose, and how
## far it moves (metres) or turns (degrees) before it is asked again.
@export var clear_beside_m := 0.4
@export var clear_ahead_m := 2.0
@export var clear_step_m := 2.0
@export var clear_turn_deg := 8.0
## The near model gives way to the far one, which ends at the second, in a yard at the third
## (not beyond the fences of the towns, which the yards ask for: TownFenceRules.wall_range_m). Over
## the last share of its reach the cars go one by one.
@export var car_near_m := 170.0
@export var car_reach_m := 1700.0
@export var yard_reach_m := 500.0
@export_range(0.0, 1.0) var car_thin := 0.35
## Paints and how common each is.
@export var car_colours: PackedColorArray = []
@export var car_colour_weights: PackedFloat32Array = []
## Types: SHAPE_FIELDS numbers each (SceneCarModels.Shape) and how common each is.
@export var car_shapes: PackedFloat32Array = []
@export var car_type_weights: PackedFloat32Array = []

## Share of the balconies with washing, flower boxes, stored things; how far they are drawn.
@export_group("Homes")
@export_range(0.0, 1.0) var washing_share := 0.2
@export_range(0.0, 1.0) var flowers_share := 0.22
@export_range(0.0, 1.0) var stored_share := 0.35
@export_range(0.0, 1.0) var dish_share := 0.12
@export var home_reach_m := 330.0
@export var home_colours: PackedColorArray = []
## Benches and litter bins along the walks (metres apart) and blocks of flats per bin shelter, in
## place of the numbers of TownFurnitureRules; where they may stand stays with those rules.
@export var bench_every_m := 34.0
@export var bin_every_m := 42.0
@export var blocks_per_bin_shelter := 2

## Rowing boats moored at the jetties: at most so many at one, share of jetties with any, length,
## width and height of the hull.
@export_group("Boats")
@export var boats_at_most := 2
@export_range(0.0, 1.0) var boat_share := 1.0
@export var boat_m := Vector3(3.9, 1.45, 0.55)
@export var boat_colours: PackedColorArray = []


func car_types() -> int:
	return car_shapes.size() / SHAPE_FIELDS


## The number `field` (SceneCarModels.Shape) of car type `type`.
func shape(type: int, field: int) -> float:
	return car_shapes[type * SHAPE_FIELDS + field]


## `rules` with this many benches, bins and bin shelters.
func furniture_of(rules: TownFurnitureRules) -> TownFurnitureRules:
	var out := rules.duplicate() as TownFurnitureRules
	out.bench_every_m = bench_every_m
	out.bin_every_m = bin_every_m
	out.blocks_per_bin_shelter = blocks_per_bin_shelter
	return out


## The index a roll in [0, 1) picks from `weights`.
static func pick(weights: PackedFloat32Array, roll: float) -> int:
	var total := 0.0
	for w in weights:
		total += w
	var at := roll * total
	for k in weights.size():
		at -= weights[k]
		if at < 0.0:
			return k
	return maxi(weights.size() - 1, 0)
