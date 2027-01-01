class_name GroupOrders
extends RefCounted
## What orders to several units share (TASK-289, GDD "Command points per platoon"): the checks of
## the selection and its price, one point per platoon. A move that an enemy interrupted goes on
## without a point, as for a single unit; so do units already activated in a battle where only the
## first order of a unit costs (GameState.per_order_points off).


static func sorted_once(ids: Array[int]) -> Array[int]:
	var result: Array[int] = []
	for id in ids:
		if not result.has(id):
			result.append(id)
	result.sort()
	return result


## Codes in order: those of GameState.closed_problem, empty_selection, unit_not_found,
## not_your_unit, no_command_points; "" when the selection may get the order.
static func problem(state: GameState, ids: Array[int], moving: bool) -> String:
	var closed := state.closed_problem()
	if closed != "":
		return closed
	if ids.is_empty():
		return "empty_selection"
	for id in ids:
		var unit := state.get_unit(id)
		if unit == null or not unit.is_alive():
			return "unit_not_found"
		if unit.owner_id != state.current_player:
			return "not_your_unit"
	return state.group_problem(payers(state, ids, moving))


## The units of `ids` whose platoons pay for the order.
static func payers(state: GameState, ids: Array[int], moving: bool) -> Array[int]:
	var result: Array[int] = []
	for id in ids:
		var unit := state.get_unit(id)
		if moving and unit.move_interrupted:
			continue
		if unit.activated and not state.per_order_points:
			continue
		result.append(id)
	return result


## Takes the points; returns the command_points_changed event, [] when nothing was paid.
static func pay(state: GameState, ids: Array[int], moving: bool) -> Array[Dictionary]:
	var paying := payers(state, ids, moving)
	return [] as Array[Dictionary] if paying.is_empty() else state.spend_group(paying)
