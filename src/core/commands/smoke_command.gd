class_name SmokeCommand
extends Command
## Order Smoke screen (TASK-081b): a tank lays smoke on a point 250-500 m away. The cloud (a circle
## of the order's radius_m) blocks direct-fire line of sight through it until the start of the
## owner's next turn. A second screen on exactly the same point adds nothing (the first one keeps
## its owner); overlapping screens on different points are independent. Uses the unit's action
## slot and its movement (GDD "Unit orders").

var unit_id: int
## Metres (TacticalSpace), snapped to 1 cm.
var target: Vector2


func _init(p_unit_id: int, p_target: Vector2) -> void:
	unit_id = p_unit_id
	target = TacticalSpace.snap(p_target)


func to_dict() -> Dictionary:
	return {"type": "order_smoke", "unit_id": unit_id, "target": TacticalSpace.to_cm(target)}


func validate(state: GameState) -> String:
	var problem := unit_problem(state)
	if problem != "":
		return problem
	if not state.map.in_bounds(target):
		return "invalid_target"
	var unit := state.get_unit(unit_id)
	return OrderRules.range_problem(unit, OrderRules.SMOKE, unit.position.distance_to(target))


## The common checks on the unit alone (target not looked at).
func unit_problem(state: GameState) -> String:
	return OrderRules.slot_problem(state, unit_id, OrderRules.SMOKE)


func apply(state: GameState) -> Array[Dictionary]:
	var unit := state.get_unit(unit_id)
	var has_smoke := state.smoke.any(func(s: Dictionary) -> bool: return s["position"] == target)
	if not has_smoke:
		var radius := OrderRules.definition(OrderRules.SMOKE).radius_m
		state.smoke.append({"position": target, "radius_m": radius, "owner": unit.owner_id})
	unit.has_attacked = true
	unit.slot_order = OrderRules.SMOKE
	unit.end_movement()
	var events: Array[Dictionary] = [
		{
			"type": &"unit_order_issued",
			"unit_id": unit_id,
			"order": OrderRules.SMOKE,
			"target": target,
		},
	]
	events.append_array(state.activate(unit))
	return events
