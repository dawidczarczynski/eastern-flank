class_name BattleRules
extends RefCounted
## Victory rules of a battle (TASK-088, ADR 0016) in one place: the commands call these pure
## helpers at fixed points and append the returned events. Every helper returns [] while the
## battle goes on; a battle end sets GameState.winner / end_reason (GameState.finish) and returns
## a `game_over` event {"winner", "reason"}.
##   MoveUnitCommand → capture() after unit_moved (objective ownership).
##   EndTurnCommand  → end_of_turn_captures(), then at_turn_end(), after turn_ended, before the turn
##                     passes.
##   AttackCommand   → after_strike() after each strike, the counter included.

const REASON_ELIMINATED := &"eliminated"
const REASON_ENEMY_DESTROYED := &"enemy_destroyed"
const REASON_OBJECTIVE_TAKEN := &"objective_taken"
const REASON_TURN_LIMIT := &"turn_limit"


## `unit` ended a move: every objective whose circle holds its centre and that another side owns
## becomes its owner's, in index order (`objective_captured` {index, position, player,
## previous_owner}). In a vehicle-level battle many units share a circle, so it is only taken
## when no living enemy is left in it (TASK-295); end_of_turn_captures() looks again later.
static func capture(state: GameState, unit: Unit) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	for i in state.objectives_at(unit.position):
		var previous := state.objective_owners[i]
		if previous == unit.owner_id:
			continue
		if state.vehicle_level and _is_contested(state, unit.owner_id, i):
			continue
		state.objective_owners[i] = unit.owner_id
		(
			events
			. append(
				{
					"type": &"objective_captured",
					"index": i,
					"position": state.objectives.points[i],
					"player": unit.owner_id,
					"previous_owner": previous,
				}
			)
		)
	return events


## Vehicle-level battles: the current player ends their turn and takes every objective in which
## only they have units, also units that did not move (the last defender in it fell).
static func end_of_turn_captures(state: GameState) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if not state.vehicle_level or state.is_over():
		return events
	for unit in state.units_of(state.current_player):
		events.append_array(capture(state, unit))
	return events


## Whether a living unit of another side than `player` stands in objective `index`.
static func _is_contested(state: GameState, player: int, index: int) -> bool:
	return state.units_near(state.objectives.points[index], state.objectives.radius_m).any(
		func(u: Unit) -> bool: return u.owner_id != player
	)


## After a strike by a unit of `striker_owner` (`victim_died`: the victim was killed). Players are
## checked striker's side first, then in id order; per player ELIMINATE (only after a death),
## then DESTROY_SHARE.
static func after_strike(
	state: GameState, striker_owner: int, victim_died: bool
) -> Array[Dictionary]:
	var order: Array[int] = [striker_owner]
	for player in state.player_count:
		if player != striker_owner:
			order.append(player)
	for player in order:
		if victim_died and _eliminated_all_others(state, player):
			return [_finish(state, player, REASON_ELIMINATED)]
		if _destroyed_share(state, player):
			return [_finish(state, player, REASON_ENEMY_DESTROYED)]
	return []


## The current player ends their turn: TAKE_HEXES for that player, then – when the last player
## ends turn `turn_limit` – the turn limit (HOLD_HEXES decides; one qualifying player wins,
## otherwise a draw; with no holder, HOLD_MOST: the player owning strictly most goals).
static func at_turn_end(state: GameState) -> Array[Dictionary]:
	var player := state.current_player
	for condition in state.objectives.conditions_for(player, VictoryCondition.Kind.TAKE_HEXES):
		if _occupies_all(state, player, condition.points):
			return [_finish(state, player, REASON_OBJECTIVE_TAKEN)]
	var limit := state.objectives.turn_limit
	if limit <= 0 or player != state.player_count - 1 or state.turn < limit:
		return []
	var holders: Array[int] = []
	for candidate in state.player_count:
		for condition in state.objectives.conditions_for(
			candidate, VictoryCondition.Kind.HOLD_HEXES
		):
			if _owns_all(state, candidate, condition.points):
				holders.append(candidate)
				break
	if holders.is_empty():
		holders = _most_goals(state)
	var winner := holders[0] if holders.size() == 1 else -1
	return [_finish(state, winner, REASON_TURN_LIMIT)]


## The player with a HOLD_MOST condition that owns strictly more of its points than the others
## with one, as a list of one; empty on a tie (also when nobody owns any).
static func _most_goals(state: GameState) -> Array[int]:
	var best := 0
	var result: Array[int] = []
	for player in state.player_count:
		for condition in state.objectives.conditions_for(player, VictoryCondition.Kind.HOLD_MOST):
			var owned := 0
			for p in condition.points:
				if _owns_all(state, player, [p]):
					owned += 1
			if owned > best:
				best = owned
				result = [player]
			elif owned == best and owned > 0:
				result.append(player)
			break
	if result.size() != 1:
		result.clear()
	return result


## Starting total HP and living HP of every player but `player_id`: Vector2i(start, left).
static func enemy_hp(state: GameState, player_id: int) -> Vector2i:
	var start := 0
	var left := 0
	for other in state.player_count:
		if other == player_id:
			continue
		start += state.starting_hp[other] if other < state.starting_hp.size() else 0
		for unit in state.units_of(other):
			left += unit.hp
	return Vector2i(start, left)


static func _finish(state: GameState, winner: int, reason: StringName) -> Dictionary:
	state.finish(winner, reason)
	return {"type": &"game_over", "winner": winner, "reason": reason}


static func _eliminated_all_others(state: GameState, player_id: int) -> bool:
	if state.objectives.conditions_for(player_id, VictoryCondition.Kind.ELIMINATE).is_empty():
		return false
	for other in state.player_count:
		if other != player_id and not state.units_of(other).is_empty():
			return false
	return not state.units_of(player_id).is_empty()


static func _destroyed_share(state: GameState, player_id: int) -> bool:
	var conditions := state.objectives.conditions_for(
		player_id, VictoryCondition.Kind.DESTROY_SHARE
	)
	if conditions.is_empty():
		return false
	var hp := enemy_hp(state, player_id)
	if hp.x <= 0:
		return false
	for condition in conditions:
		# Integer comparison: lost / start >= share / 100.
		if (hp.x - hp.y) * 100 >= condition.share_percent * hp.x:
			return true
	return false


## Whether `player_id` alone stands on every objective of `points`: a living own unit inside the
## circle and no living enemy in it (a defender still holding on there denies it).
static func _occupies_all(state: GameState, player_id: int, points: Array[Vector2]) -> bool:
	for p in points:
		var inside := state.units_near(p, state.objectives.radius_m)
		if inside.is_empty():
			return false
		for unit in inside:
			if unit.owner_id != player_id:
				return false
	return true


static func _owns_all(state: GameState, player_id: int, points: Array[Vector2]) -> bool:
	for p in points:
		var i := state.objectives.points.find(p)
		if i < 0 or state.objective_owners[i] != player_id:
			return false
	return true
