class_name ScootCommand
extends Command
## Order Scoot (TASK-081c): rocket artillery that fired this turn (an attack or Blind fire)
## relocates along a path costing at most the order's move budget (data/orders/scoot.tres, 2
## movement points), once per turn. It uses no second action slot and no extra command point;
## its movement is 0 afterwards. Like a move it ends Dig in / Ambush, may trigger enemy ambush
## reactions and captures an objective hex on arrival (MoveUnitCommand.after_arrival).

var unit_id: int
var target: Vector2i


func _init(p_unit_id: int, p_target: Vector2i) -> void:
	unit_id = p_unit_id
	target = p_target


func to_dict() -> Dictionary:
	return {"type": "order_scoot", "unit_id": unit_id, "target": [target.x, target.y]}


func validate(state: GameState) -> String:
	var problem := unit_problem(state)
	if problem != "":
		return problem
	var unit := state.get_unit(unit_id)
	if target == unit.coord or not _reach(state, unit).has(target):
		return "unreachable"
	return ""


## The checks on the unit alone (destination not looked at): the common codes, not_fired,
## already_scooted.
func unit_problem(state: GameState) -> String:
	var problem := OrderRules.common_problem(state, unit_id, OrderRules.SCOOT)
	if problem != "":
		return problem
	var unit := state.get_unit(unit_id)
	var fired := (
		unit.has_attacked and (unit.slot_order == &"" or unit.slot_order == OrderRules.BLIND_FIRE)
	)
	if not fired:
		return "not_fired"
	if unit.scoot_used:
		return "already_scooted"
	return ""


func apply(state: GameState) -> Array[Dictionary]:
	var unit := state.get_unit(unit_id)
	var from := unit.coord
	var budget := OrderRules.definition(OrderRules.SCOOT).move_budget
	var path := state.grid.path_to(from, target, budget, state.occupied())
	unit.coord = target
	unit.moves_left = 0
	unit.scoot_used = true
	var events: Array[Dictionary] = [
		{
			"type": &"unit_order_issued",
			"unit_id": unit_id,
			"order": OrderRules.SCOOT,
			"target": target,
		},
		{"type": &"unit_moved", "unit_id": unit_id, "from": from, "to": target, "path": path},
	]
	events.append_array(MoveUnitCommand.clear_on_move(unit))
	events.append_array(MoveUnitCommand.after_arrival(state, unit))
	return events


## Hexes the unit can reach within the order's move budget (free ones only).
static func _reach(state: GameState, unit: Unit) -> Dictionary:
	var budget := OrderRules.definition(OrderRules.SCOOT).move_budget
	return state.grid.reachable(unit.coord, budget, state.occupied())
