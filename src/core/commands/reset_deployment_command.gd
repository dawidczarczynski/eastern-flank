class_name ResetDeploymentCommand
extends Command
## Returns every unit of the player placing now to the place and facing the setup gave it
## (TASK-210). One command: one unit after the other could find its place taken by the next one.
## In a deployment by hand (TASK-346f) it takes every unit back instead: none of them is placed.


func to_dict() -> Dictionary:
	return {"type": "deploy_reset"}


func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	return "" if state.is_deploying() else "not_deploying"


## By id: a `unit_deployed` for every unit that was moved or turned, or by hand a `unit_unplaced`
## for every unit that was placed.
func apply(state: GameState) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for unit in state.living_units():
		if unit.owner_id != state.deploying_player():
			continue
		var place := state.deployment_places[unit.id]
		if state.deploy_by_hand:
			if state.is_placed(unit.id):
				events.append(_take_back(state, unit, place["position"], place["facing"]))
		elif unit.position != place["position"] or unit.facing != place["facing"]:
			events.append(DeployUnitCommand.place(state, unit, place["position"], place["facing"]))
	return events


static func _take_back(state: GameState, unit: Unit, to: Vector2, facing: float) -> Dictionary:
	var from := unit.position
	unit.position = to
	unit.facing = facing
	state.unplaced[unit.id] = true
	return {
		"type": &"unit_unplaced",
		"unit_id": unit.id,
		"from": from,
		"to": unit.position,
		"facing": unit.facing,
	}
