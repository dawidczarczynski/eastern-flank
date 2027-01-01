class_name MoveGroupCommand
extends Command
## Moves several units to a point together, keeping their layout (GroupMovePlan, TASK-289). Each
## moves as by MoveUnitCommand, one after the other, and may be stopped by an enemy; who has no
## movement left stays. Costs a command point per platoon (GroupOrders).

## Ascending, each once.
var unit_ids: Array[int]
## Metres (TacticalSpace), snapped to 1 cm.
var target: Vector2


func _init(p_unit_ids: Array[int], p_target: Vector2) -> void:
	unit_ids = GroupOrders.sorted_once(p_unit_ids)
	target = TacticalSpace.snap(p_target)


func to_dict() -> Dictionary:
	return {
		"type": "move_group",
		"unit_ids": unit_ids.duplicate(),
		"target": TacticalSpace.to_cm(target),
	}


## Codes in order: those of GroupOrders.problem, then those of GroupMovePlan.
func validate(state: GameState) -> String:
	var problem := GroupOrders.problem(state, unit_ids, true)
	return problem if problem != "" else GroupMovePlan.make(state, unit_ids, target).problem


## The events of each move in turn; command_points_changed after the first.
func apply(state: GameState) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var payment := GroupOrders.pay(state, unit_ids, true)
	var steps := GroupMovePlan.ordered(state, unit_ids, target)
	var way := GroupMovePlan.Way.new(state, steps)
	for step in steps:
		if state.is_over():
			break
		if not step.unit.is_alive():
			continue
		GroupMovePlan.find_way(state, step, way)
		if step.route.is_empty():
			continue
		step.unit.activated = true
		events.append_array(MoveUnitCommand.walk(state, step.unit, step.route))
		events.append_array(payment)
		payment = []
		events.append_array(MoveUnitCommand.after_arrival(state, step.unit))
	events.append_array(payment)
	return events
