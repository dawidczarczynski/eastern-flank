class_name MoveUnitCommand
extends Command

var unit_id: int
var target: Vector2i


func _init(p_unit_id: int, p_target: Vector2i) -> void:
	unit_id = p_unit_id
	target = p_target


func to_dict() -> Dictionary:
	return {"type": "move", "unit_id": unit_id, "target": [target.x, target.y]}


func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	var unit := state.get_unit(unit_id)
	if unit == null or not unit.is_alive():
		return "unit_not_found"
	if unit.owner_id != state.current_player:
		return "not_your_unit"
	if not state.can_activate(unit):
		return "no_command_points"
	if target == unit.coord or not _reach(state, unit).has(target):
		return "unreachable"
	return ""


func apply(state: GameState) -> Array[Dictionary]:
	var unit := state.get_unit(unit_id)
	var from := unit.coord
	# Computed before the state changes; the search never re-enters its origin, so the
	# moving unit's own (occupied) tile doesn't block it – same as `_reach`.
	var path := state.grid.path_to(from, target, unit.moves_left, state.occupied())
	unit.moves_left -= _reach(state, unit)[target]
	unit.coord = target
	var events: Array[Dictionary] = [
		{"type": &"unit_moved", "unit_id": unit_id, "from": from, "to": target, "path": path},
	]
	events.append_array(MoveUnitCommand.clear_on_move(unit))
	# command_points_changed (first activation of a limited player) follows unit_moved directly.
	events.append_array(state.activate(unit))
	events.append_array(MoveUnitCommand.after_arrival(state, unit))
	return events


## Moving (a move or a Scoot) ends Dig in and Ambush: clears them and returns their
## `unit_order_cleared {reason: moved}` events (Dig in first).
static func clear_on_move(unit: Unit) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if unit.dug:
		unit.dug = false
		events.append(_cleared(unit, OrderRules.DIG_IN))
	if unit.ambush:
		unit.ambush = false
		events.append(_cleared(unit, OrderRules.AMBUSH))
	return events


## What follows the arrival of `unit` on its new hex (after unit_moved): enemy ambush reaction
## strikes (AmbushRules.react), then – when the unit survived and the battle goes on – the
## capture of an objective hex.
static func after_arrival(state: GameState, unit: Unit) -> Array[Dictionary]:
	var events := AmbushRules.react(state, unit)
	if unit.is_alive() and not state.is_over():
		events.append_array(BattleRules.capture(state, unit))
	return events


static func _cleared(unit: Unit, order: StringName) -> Dictionary:
	return {"type": &"unit_order_cleared", "unit_id": unit.id, "order": order, "reason": &"moved"}


func _reach(state: GameState, unit: Unit) -> Dictionary:
	return state.grid.reachable(unit.coord, unit.moves_left, state.occupied())
