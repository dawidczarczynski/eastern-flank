class_name ResetDeploymentCommand
extends Command
## Returns every unit of the player placing now to the place and facing the setup gave it
## (TASK-210). One command: one unit after the other could find its place taken by the next one.


func to_dict() -> Dictionary:
	return {"type": "deploy_reset"}


func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	return "" if state.is_deploying() else "not_deploying"


## A `unit_deployed` for every unit that was moved or turned, by id.
func apply(state: GameState) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for unit in state.living_units():
		if unit.owner_id != state.deploying_player():
			continue
		var place := state.deployment_places[unit.id]
		if unit.position != place["position"] or unit.facing != place["facing"]:
			events.append(DeployUnitCommand.place(unit, place["position"], place["facing"]))
	return events
