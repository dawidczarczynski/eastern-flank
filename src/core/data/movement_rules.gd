class_name MovementRules
extends Resource
## Numbers of movement on the continuous battle map (TASK-208, ADR 0029 decisions 5 and 6), kept in
## data/battle/movement.tres; read by Movement, GameState and EndTurnCommand.

const PATH := "res://data/battle/movement.tres"

static var _default: MovementRules

## Metres of cost-1 ground one movement point (UnitDefinition.move_points) pays for.
@export var metres_per_move_point: int = 250
## Length of one step of a move along its path: sight and range are checked after each step.
@export var step_m: float = 25.0
## A move stops when an enemy that was not in sight comes into line of sight.
@export var stop_on_sight: bool = true
## A move stops when an enemy that could not fire at the mover now can.
@export var stop_on_fire: bool = true
## Metres kept between the footprints of two units, on top of their radii: company-level units and
## the single vehicles / squads of a vehicle-level battle.
@export var company_spacing_m: int = 0
@export var element_spacing_m: int = 10
## Vehicle-level battles: least metres between the centres of a squad and a vehicle of its own
## platoon (its carrier), instead of the footprints and the spacing (TASK-291).
@export var carrier_distance_m: int = 18
## Vehicle-level battles (PlacementRules, TASK-291): metres a squad keeps from water, buildings,
## single trees and wrecks (a vehicle keeps its footprint radius) and any unit from the trunks of a
## wood, whose trees stand about 5 m apart.
@export var squad_clearance_m: float = 4.0
@export var trunk_clearance_m: float = 2.0
## A move that would end in an obstacle ends at the nearest free point this near instead.
@export var settle_m: float = 16.0
## Metres between the centres of two companies when a scenario deploys them.
@export var deployment_spacing_m: int = 250
## Metres from the foremost place the setup gave a side's units to the front line of its deployment
## area (DeploymentArea, TASK-210, TASK-354); less where the enemy's places are near.
@export var deployment_margin_m: int = 300


## The shipped data/battle/movement.tres, loaded once.
static func shipped() -> MovementRules:
	if _default == null:
		_default = load(PATH) as MovementRules
	return _default


## Navigation cost units (NavGrid.COST_PER_M) of one movement point.
func point_cost() -> int:
	return NavGrid.cost_of(metres_per_move_point, 1)


## Budget in navigation cost units of `points` movement points.
func budget_of(points: int) -> int:
	return points * point_cost()


## Smallest distance in metres between the centres of a unit of `a` and one of `b` in a vehicle-
## level battle; `one_platoon`: both belong to the same platoon.
func element_distance(a: UnitDefinition, b: UnitDefinition, one_platoon: bool) -> int:
	if one_platoon:
		var classes: Array[StringName] = [a.unit_class, b.unit_class]
		if &"infantry" in classes and &"ifv" in classes:
			return carrier_distance_m
	return a.footprint_radius_m + b.footprint_radius_m + element_spacing_m


## "" when the data is valid, otherwise the first problem found.
func problem() -> String:
	if metres_per_move_point < 1:
		return "metres_per_move_point must be at least 1"
	if step_m < 1.0:
		return "step_m must be at least 1"
	var spacings := mini(mini(company_spacing_m, element_spacing_m), carrier_distance_m)
	var clearances := minf(minf(squad_clearance_m, trunk_clearance_m), settle_m)
	if spacings < 0 or clearances < 0.0:
		return "spacings and clearances must not be negative"
	if deployment_spacing_m < 1:
		return "deployment_spacing_m must be at least 1"
	if deployment_margin_m < 0:
		return "deployment_margin_m must not be negative"
	return ""
