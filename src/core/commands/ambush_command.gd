class_name AmbushCommand
extends Command
## Order Ambush (TASK-081c): an infantry unit waits for the enemy – +1 attack on its
## counterattacks (data/orders/ambush.tres) and a free reaction strike on the first enemy that
## ends a move next to it (AmbushRules). Uses the action slot and the movement (GDD "Unit
## orders"); lasts until the unit moves, the owner's next turn starts or the strike is spent.

var unit_id: int


func _init(p_unit_id: int) -> void:
	unit_id = p_unit_id


func to_dict() -> Dictionary:
	return {"type": "order_ambush", "unit_id": unit_id}


## Codes in order: the common ones (OrderRules.common_problem), already_ambushing, already_acted.
func validate(state: GameState) -> String:
	var problem := OrderRules.common_problem(state, unit_id, OrderRules.AMBUSH)
	if problem != "":
		return problem
	var unit := state.get_unit(unit_id)
	if unit.ambush:
		return "already_ambushing"
	if unit.has_attacked or unit.slot_order != &"":
		return "already_acted"
	return ""


func apply(state: GameState) -> Array[Dictionary]:
	var unit := state.get_unit(unit_id)
	unit.ambush = true
	unit.has_attacked = true
	unit.slot_order = OrderRules.AMBUSH
	unit.end_movement()
	var events: Array[Dictionary] = [
		{
			"type": &"unit_order_issued",
			"unit_id": unit_id,
			"order": OrderRules.AMBUSH,
			"target": unit.position,
		},
	]
	events.append_array(state.activate(unit))
	return events
