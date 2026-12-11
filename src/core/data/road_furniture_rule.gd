class_name RoadFurnitureRule
extends Resource
## One row of the road furniture rule table (TASK-218a, data/visuals/road_furniture_rules.tres):
## what one kind of furniture does along roads of one class. Look data only;
## RoadFurniturePlanner turns the rows into stretches of items, the GPU places the items.

## Where along a road the kind stands (RoadFurniturePlanner._mode_stands).
enum Mode {
	NONE,
	## The whole length.
	ALWAYS,
	## Bends tighter than `bend_radius_m`, embankments and the approaches of bridges.
	RISK,
	## The approaches of bridges (not on the deck).
	NEAR_BRIDGE,
	## Where another class-1 carriageway runs close by, on the side that faces it.
	PARALLEL,
	## Where a building stands near the edge (building span + extra), on that side only.
	BUILDING_SPAN,
	## Every `spacing_m`.
	PERIODIC,
	## Next to a junction (one item per junction on the road, class 1: at the junction itself).
	JUNCTION,
	## On the minor arm of a T-junction (an arm of a lower class than another road at the node).
	JUNCTION_MINOR,
	## A set distance after each junction, in the direction of the run.
	JUNCTION_EXIT,
	## Where the road enters or leaves a built-up area.
	SETTLEMENT_TRANSITION,
	## Where the road enters a built-up area (in the run's direction, and from the other end).
	SETTLEMENT_ENTRY,
	## In bends tighter than `bend_radius_m`.
	BEND,
}

## Where a row applies: along the whole road, in open land only or inside settlements only.
enum Context { ANY, OPEN, SETTLEMENT }

## Which sides: both, or one (the right of the direction of travel, or the left).
const SIDES_BOTH := 0
const SIDES_RIGHT := -1
const SIDES_LEFT := 1

@export var kind: RoadFurnitureRules.Kind = RoadFurnitureRules.Kind.GUARDRAIL
## Road class id (RoadStyles: 1 trunk ... 6 path).
@export var road_class: int = 1
@export var mode: Mode = Mode.NONE
@export var context: Context = Context.ANY
## Distance between items along the road, metres (PERIODIC and the continuous kinds).
@export var spacing_m: float = 4.0
## Distance of the item from the carriageway edge, metres (always outside the verge).
@export var offset_m: float = 2.0
## SIDES_BOTH, SIDES_RIGHT or SIDES_LEFT.
@export var sides: int = SIDES_BOTH
## How far an item may move along the road from its slot, metres (0: none).
@export var jitter_m: float = 0.0
## Mode-specific distance, metres: the exit sign's / zebra's distance from the junction or entry.
@export var distance_m: float = 0.0
## Sign atlas ids (RoadFurnitureRules.SignType) a SIGN row picks from per item (by hash).
@export var sign_types: PackedInt32Array = PackedInt32Array()
## ZEBRA rows: the sign id stood next to the crossing (-1: none).
@export var with_sign: int = -1
