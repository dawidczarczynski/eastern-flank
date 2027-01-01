class_name AttackGroupCommand
extends Command
## Every unit of a selection that can fire at `target_id` attacks it, ascending id (TASK-289). Each
## attack is that of AttackCommand, with its own rolls and counter; the others are skipped and may
## still act, also those whose turn comes after the target is destroyed. Costs a command point per
## platoon of the selection (GroupOrders).

## Ascending, each once.
var unit_ids: Array[int]
var target_id: int


func _init(p_unit_ids: Array[int], p_target_id: int) -> void:
	unit_ids = GroupOrders.sorted_once(p_unit_ids)
	target_id = p_target_id


func to_dict() -> Dictionary:
	return {"type": "attack_group", "unit_ids": unit_ids.duplicate(), "target_id": target_id}


## Codes in order: those of GroupOrders.problem, unit_not_found (the target), not_an_enemy, then the
## reason of the first unit when none can fire.
func validate(state: GameState) -> String:
	var problem := GroupOrders.problem(state, unit_ids, false)
	if problem != "":
		return problem
	var target := state.get_unit(target_id)
	if target == null or not target.is_alive():
		return "unit_not_found"
	if target.owner_id == state.current_player:
		return "not_an_enemy"
	var skipped := skipped_units(state, unit_ids, target)
	return "" if skipped.size() < unit_ids.size() else skipped[unit_ids[0]]


## Who of `ids` can not fire at `target` now: unit id -> `already_attacked` or a code of
## AttackCommand.fire_problem.
static func skipped_units(state: GameState, ids: Array[int], target: Unit) -> Dictionary:
	var result := {}
	for id in ids:
		var problem := _problem_of(state, state.get_unit(id), target)
		if problem != "":
			result[id] = problem
	return result


## The events of each attack in turn (command_points_changed after the first unit_attacked), then
## group_attacked.
func apply(state: GameState) -> Array[Dictionary]:
	var target := state.get_unit(target_id)
	var payment := GroupOrders.pay(state, unit_ids, false)
	var events: Array[Dictionary] = []
	var fired: Array[int] = []
	var skipped := {}
	for id in unit_ids:
		var unit := state.get_unit(id)
		var problem := _problem_of(state, unit, target)
		if problem != "" or state.is_over():
			skipped[id] = problem if problem != "" else "game_over"
			continue
		unit.activated = true
		fired.append(id)
		events.append_array(AttackCommand.fire(state, unit, target, payment))
		payment = []
	(
		events
		. append(
			{
				"type": &"group_attacked",
				"attacker_ids": fired,
				"target_id": target_id,
				"skipped": skipped,
			}
		)
	)
	return events


static func _problem_of(state: GameState, unit: Unit, target: Unit) -> String:
	if not target.is_alive():
		return "target_destroyed"
	if unit.has_attacked:
		return "already_attacked"
	return AttackCommand.fire_problem(state, unit.definition, unit.position, target.position)
