class_name DeployPlatoonCommand
extends Command
## Puts a whole platoon of the player placing now in its formation round `position`, looking along
## `facing`, during the deployment phase (TASK-359); placed before or not. A unit without room takes
## the nearest legal place (PlatoonPlan). Costs nothing and may be repeated.

var platoon: String
## Metres (TacticalSpace), snapped to 1 cm.
var position: Vector2
## Compass bearing in radians, rounded to milliradians.
var facing: float


func _init(p_platoon: String, p_position: Vector2, p_facing: float) -> void:
	platoon = p_platoon
	position = TacticalSpace.snap(p_position)
	facing = DeployUnitCommand.rounded(p_facing)


func to_dict() -> Dictionary:
	return {
		"type": "deploy_platoon",
		"platoon": platoon,
		"position": TacticalSpace.to_cm(position),
		"facing": roundi(facing * 1000.0),
	}


## Codes in order: game_over, not_deploying, platoon_not_found (none of the player placing now, or
## lost), then those of Deployment.problem for the first unit that finds no place.
func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	if not state.is_deploying():
		return "not_deploying"
	var plan := _plan(state)
	return "platoon_not_found" if plan.units.is_empty() else plan.problem


## A `unit_deployed` per unit, ascending id.
func apply(state: GameState) -> Array[Dictionary]:
	var plan := _plan(state)
	var events: Array[Dictionary] = []
	for i in plan.units.size():
		events.append(DeployUnitCommand.place(state, plan.units[i], plan.positions[i], facing))
	return events


func _plan(state: GameState) -> PlatoonPlan:
	return PlatoonPlan.make(state, state.deploying_player(), platoon, position, facing)
