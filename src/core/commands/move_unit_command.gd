class_name MoveUnitCommand
extends Command
## Moves a unit to a metre point along the path of Movement.route; the path cost comes off its
## movement budget. The move stops early when an enemy comes into sight or can fire (Movement):
## then only the walked part is paid and the rest of the move may be ordered again without another
## command point (Unit.move_interrupted).

var unit_id: int
## Metres (TacticalSpace), snapped to 1 cm.
var target: Vector2
## The route validate found and the GameState.revision it holds for: the apply that follows, and a
## second validate before anything else was ordered, need no new search. {} = none.
var _route := {}
var _route_at := Vector2i.ZERO


func _init(p_unit_id: int, p_target: Vector2) -> void:
	unit_id = p_unit_id
	target = TacticalSpace.snap(p_target)


func to_dict() -> Dictionary:
	return {"type": "move", "unit_id": unit_id, "target": TacticalSpace.to_cm(target)}


## Codes in order: game_over, unit_not_found, not_your_unit, no_command_points, then those of
## Movement.route (unreachable, blocked_destination).
func validate(state: GameState) -> String:
	var closed := state.closed_problem()
	if closed != "":
		return closed
	var unit := state.get_unit(unit_id)
	if unit == null or not unit.is_alive():
		return "unit_not_found"
	if unit.owner_id != state.current_player:
		return "not_your_unit"
	if not state.can_move(unit):
		return "no_command_points"
	if _route.is_empty() or _route_at != _stamp(state):
		_route = Movement.route(state, unit, target, unit.move_budget_left)
		_route_at = _stamp(state)
	return _route["problem"]


static func _stamp(state: GameState) -> Vector2i:
	return Vector2i(state.get_instance_id() & 0x7FFFFFFF, state.revision)


func apply(state: GameState) -> Array[Dictionary]:
	var unit := state.get_unit(unit_id)
	var continued := unit.move_interrupted
	var route := _route
	if route.is_empty() or _route_at != _stamp(state):
		route = Movement.route(state, unit, target, unit.move_budget_left)
	var events := MoveUnitCommand.walk(state, unit, route)
	# command_points_changed (first activation of a limited player) follows the move directly.
	if not continued:
		events.append_array(state.activate(unit))
	events.append_array(MoveUnitCommand.after_arrival(state, unit))
	return events


## Walks `unit` along `route` (a Movement.route without problem) and pays for the way: unit_moved,
## move_interrupted when it was stopped, and what clear_on_move returns.
static func walk(state: GameState, unit: Unit, route: Dictionary) -> Array[Dictionary]:
	var budget := unit.move_budget_left
	var done := Movement.execute(state, unit, route, budget)
	var events: Array[Dictionary] = done["events"]
	unit.move_budget_left = budget - (done["spent"] as int)
	unit.move_interrupted = events.size() > 1
	events.append_array(MoveUnitCommand.clear_on_move(unit))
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


## What follows the arrival of `unit` where it stopped (after unit_moved): enemy ambush reaction
## strikes (AmbushRules.react), then – when the unit survived and the battle goes on – the
## capture of the objectives it stands on.
static func after_arrival(state: GameState, unit: Unit) -> Array[Dictionary]:
	var events := AmbushRules.react(state, unit)
	if unit.is_alive() and not state.is_over():
		events.append_array(BattleRules.capture(state, unit))
	return events


static func _cleared(unit: Unit, order: StringName) -> Dictionary:
	return {"type": &"unit_order_cleared", "unit_id": unit.id, "order": order, "reason": &"moved"}
