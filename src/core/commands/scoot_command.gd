class_name ScootCommand
extends Command
## Order Scoot (TASK-081c): rocket artillery that fired this turn (an attack or Blind fire)
## relocates along a path costing at most the order's move budget (data/orders/scoot.tres, 2
## movement points), once per turn. It uses no second action slot and no extra command point;
## its movement is 0 afterwards. Like a move it ends Dig in / Ambush, may trigger enemy ambush
## reactions and captures an objective on arrival (MoveUnitCommand.after_arrival). A Scoot that is
## interrupted (Movement) is over: the rest of its budget is lost.

var unit_id: int
## Metres (TacticalSpace), snapped to 1 cm.
var target: Vector2


func _init(p_unit_id: int, p_target: Vector2) -> void:
	unit_id = p_unit_id
	target = TacticalSpace.snap(p_target)


func to_dict() -> Dictionary:
	return {"type": "order_scoot", "unit_id": unit_id, "target": TacticalSpace.to_cm(target)}


func validate(state: GameState) -> String:
	var problem := unit_problem(state)
	if problem != "":
		return problem
	var unit := state.get_unit(unit_id)
	return Movement.route(state, unit, target, ScootCommand.budget())["problem"]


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
	var route := Movement.route(state, unit, target, ScootCommand.budget())
	var walk := Movement.execute(state, unit, route, ScootCommand.budget())
	unit.end_movement()
	unit.scoot_used = true
	var events: Array[Dictionary] = [
		{
			"type": &"unit_order_issued",
			"unit_id": unit_id,
			"order": OrderRules.SCOOT,
			"target": target,
		},
	]
	events.append_array(walk["events"] as Array[Dictionary])
	events.append_array(MoveUnitCommand.clear_on_move(unit))
	events.append_array(MoveUnitCommand.after_arrival(state, unit))
	return events


## The order's own movement budget in navigation cost units (`move_budget` movement points).
static func budget() -> int:
	return MovementRules.shipped().budget_of(OrderRules.definition(OrderRules.SCOOT).move_budget)
