class_name PlaceRemainingCommand
extends Command
## "Place for me" (TASK-346f): places every unit the player placing now has not placed yet. Units
## placed by hand never move. First each unit whose setup place is free gets it (ascending id), then
## every other one the nearest valid point to its setup place (Deployment.nearest_valid); all face
## as the setup said. A unit with no valid place in the area stays unplaced and is reported. No
## randomness.


func to_dict() -> Dictionary:
	return {"type": "deploy_rest"}


## Codes in order: game_over, not_deploying, nothing_to_place.
func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	if not state.is_deploying():
		return "not_deploying"
	return "nothing_to_place" if state.unplaced_units(state.deploying_player()).is_empty() else ""


## A `unit_deployed` per placed unit, in the order of placing, then `units_not_placed` when some
## found no place.
func apply(state: GameState) -> Array[Dictionary]:
	var player := state.deploying_player()
	var events: Array[Dictionary] = []
	var displaced: Array[Unit] = []
	for unit in state.unplaced_units(player):
		var place := state.deployment_places[unit.id]
		if Deployment.problem(state, unit, place["position"]) == "":
			events.append(DeployUnitCommand.place(state, unit, place["position"], place["facing"]))
		else:
			displaced.append(unit)
	var not_placed: Array[int] = []
	# Once a unit finds no point in the whole area, none of its size or larger will: skip them.
	var full_from_radius := -1
	for unit in displaced:
		var place := state.deployment_places[unit.id]
		var radius := state.radius_of(unit)
		var to: Variant = null
		if full_from_radius < 0 or radius < full_from_radius:
			to = Deployment.nearest_valid(state, unit, place["position"])
		if to == null:
			not_placed.append(unit.id)
			full_from_radius = radius if full_from_radius < 0 else mini(full_from_radius, radius)
		else:
			events.append(DeployUnitCommand.place(state, unit, to, place["facing"]))
	if not not_placed.is_empty():
		events.append({"type": &"units_not_placed", "player": player, "unit_ids": not_placed})
	return events
