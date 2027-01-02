class_name EndTurnCommand
extends Command
## Ends the current player's turn. BattleRules.at_turn_end may end the battle first (take hexes,
## turn limit): then only turn_ended + game_over are emitted and the turn does not pass.


func to_dict() -> Dictionary:
	return {"type": "end_turn"}


func validate(state: GameState) -> String:
	var closed := state.closed_problem()
	if closed != "":
		return closed
	return ""


func apply(state: GameState) -> Array[Dictionary]:
	var events: Array[Dictionary] = [{"type": &"turn_ended", "player": state.current_player}]
	events.append_array(BattleRules.end_of_turn_captures(state))
	events.append_array(BattleRules.at_turn_end(state))
	if state.is_over():
		return events
	state.current_player = (state.current_player + 1) % state.player_count
	if state.current_player == 0:
		state.turn += 1
	state.fire_support_used_turn[state.current_player] = false
	for unit in state.units_of(state.current_player):
		unit.move_budget_left = MovementRules.shipped().budget_of(
			VehicleCombat.move_points(state, unit)
		)
		unit.move_interrupted = false
		unit.has_attacked = false
		unit.activated = false
		unit.slot_order = &""
		unit.scoot_used = false
	events.append({"type": &"turn_started", "player": state.current_player, "turn": state.turn})
	# An ambush lasts through the enemy's turn and ends as the owner's next turn starts.
	for unit in state.units_of(state.current_player):
		if unit.ambush:
			unit.ambush = false
			(
				events
				. append(
					{
						"type": &"unit_order_cleared",
						"unit_id": unit.id,
						"order": OrderRules.AMBUSH,
						"reason": &"turn_started",
					}
				)
			)
	# The owner's smoke lasts through the enemy's turn and ends as the owner's next turn starts.
	for i in range(state.smoke.size() - 1, -1, -1):
		var smoke := state.smoke[i]
		if smoke["owner"] == state.current_player:
			state.smoke.remove_at(i)
			(
				events
				. append(
					{
						"type": &"smoke_cleared",
						"position": smoke["position"],
						"radius_m": smoke["radius_m"],
						"owner": smoke["owner"],
					}
				)
			)
	state.command_points = state.command_points_per_turn[state.current_player]
	if state.is_command_limited(state.current_player):
		(
			events
			. append(
				{
					"type": &"command_points_changed",
					"player": state.current_player,
					"remaining": state.command_points,
				}
			)
		)
	return events
