class_name BeginDeploymentCommand
extends Command
## Opens the deployment phase (TASK-210): `players`, one after the other, may move and turn their
## units inside their DeploymentArea before the first turn. The other sides keep the places of the
## setup. Only as the first order of a battle and only once; a battle without this command has no
## such phase.

var players: Array[int] = []


func _init(p_players: Array[int]) -> void:
	players = p_players.duplicate()


func to_dict() -> Dictionary:
	return {"type": "deploy_begin", "players": players.duplicate()}


## Codes in order: game_over, deployment_closed (begun before, or an order was already given),
## invalid_players (none, unknown or twice), no_deployment_area (DeploymentArea.of_player).
func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	if state.deployment_used or _is_under_way(state):
		return "deployment_closed"
	var seen := {}
	for player in players:
		if player < 0 or player >= state.player_count or seen.has(player):
			return "invalid_players"
		seen[player] = true
	if players.is_empty():
		return "invalid_players"
	for player in players:
		if DeploymentArea.of_player(state, player) == null:
			return "no_deployment_area"
	return ""


func apply(state: GameState) -> Array[Dictionary]:
	for player in players:
		state.deployment_areas[player] = DeploymentArea.of_player(state, player)
		for unit in state.units_of(player):
			state.deployment_places[unit.id] = {"position": unit.position, "facing": unit.facing}
	state.deploying = players.duplicate()
	state.deployment_used = true
	return [
		{
			"type": &"deployment_started",
			"players": players.duplicate(),
			"player": state.deploying_player(),
		},
	]


## Whether any order of a turn was given (each one activates its unit, uses a mission or passes the
## turn).
static func _is_under_way(state: GameState) -> bool:
	if state.turn != 1 or state.current_player != 0 or state.fire_support_used_turn.has(true):
		return true
	return state.living_units().any(func(unit: Unit) -> bool: return unit.activated)
