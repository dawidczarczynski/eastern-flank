class_name DeployUnitCommand
extends Command
## Puts an own unit at `position` looking along `facing` during the deployment phase (TASK-210).
## Costs nothing and may be repeated. Taking an objective's ground this way does not capture it, as
## for the places of the setup.

var unit_id: int
## Metres (TacticalSpace), snapped to 1 cm.
var position: Vector2
## Compass bearing in radians, rounded to milliradians.
var facing: float


func _init(p_unit_id: int, p_position: Vector2, p_facing: float) -> void:
	unit_id = p_unit_id
	position = TacticalSpace.snap(p_position)
	facing = rounded(p_facing)


## A bearing as the commands store it: in [0, TAU), whole milliradians; 0 when it is no number.
static func rounded(bearing: float) -> float:
	return roundi(fposmod(bearing, TAU) * 1000.0) / 1000.0 if is_finite(bearing) else 0.0


func to_dict() -> Dictionary:
	return {
		"type": "deploy_unit",
		"unit_id": unit_id,
		"position": TacticalSpace.to_cm(position),
		"facing": roundi(facing * 1000.0),
	}


## Codes in order: game_over, not_deploying (no phase runs), unit_not_found, not_your_unit (not of
## the player placing now), then those of Deployment.problem.
func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	if not state.is_deploying():
		return "not_deploying"
	var unit := state.get_unit(unit_id)
	if unit == null or not unit.is_alive():
		return "unit_not_found"
	if unit.owner_id != state.deploying_player():
		return "not_your_unit"
	return Deployment.problem(state, unit, position)


func apply(state: GameState) -> Array[Dictionary]:
	return [DeployUnitCommand.place(state, state.get_unit(unit_id), position, facing)]


## Moves `unit` there and marks it placed; returns the `unit_deployed` event.
static func place(state: GameState, unit: Unit, to: Vector2, p_facing: float) -> Dictionary:
	var from := unit.position
	unit.position = to
	unit.facing = p_facing
	return {
		"type": &"unit_deployed",
		"unit_id": unit.id,
		"from": from,
		"to": unit.position,
		"facing": unit.facing,
		"newly_placed": state.unplaced.erase(unit.id),
	}
