class_name BeginDeploymentCommand
extends Command
## Opens the deployment phase (TASK-210): `players`, one after the other, may move and turn their
## units inside their DeploymentArea before the first turn. The other sides keep the places of the
## setup. Only as the first order of a battle and only once; a battle without this command has no
## such phase.
## With `by_hand` (TASK-346f) every unit of `players` starts not placed (GameState.is_placed): the
## player places them one by one or with PlaceRemainingCommand.

var players: Array[int] = []
var by_hand: bool


func _init(p_players: Array[int], p_by_hand := false) -> void:
	players = p_players.duplicate()
	by_hand = p_by_hand


func to_dict() -> Dictionary:
	var d := {"type": "deploy_begin", "players": players.duplicate()}
	# Only when on, so records of battles without it stay unchanged.
	if by_hand:
		d["by_hand"] = true
	return d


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
			if by_hand:
				state.unplaced[unit.id] = true
	state.deploy_by_hand = by_hand
	state.deploying = players.duplicate()
	state.deployment_used = true
	return [
		{
			"type": &"deployment_started",
			"players": players.duplicate(),
			"player": state.deploying_player(),
			"by_hand": by_hand,
		},
	]


## Whether any order of a turn was given (each one activates its unit, uses a mission or passes the
## turn).
static func _is_under_way(state: GameState) -> bool:
	if state.turn != 1 or state.current_player != 0 or state.fire_support_used_turn.has(true):
		return true
	return state.living_units().any(func(unit: Unit) -> bool: return unit.activated)
