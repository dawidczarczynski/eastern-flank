class_name BattleReadiness
extends RefCounted
## What every unit of a side can still do, read once for a state (TASK-361): the tiles, the order
## of "Next" and the dimmed marks all need it and the lines of sight behind it are not free. Pure.

var _acts := {}  # unit id -> bool
var _targets := {}  # unit id -> Array[int], only those that can fire


## The units of the viewer of `knowledge`; an enemy it does not know is no target.
static func read(state: GameState, knowledge: BattleKnowledge) -> BattleReadiness:
	var result := BattleReadiness.new()
	for unit: Unit in state.units.values():
		if unit.owner_id != knowledge.viewer or not unit.is_alive():
			continue
		var active := state.can_activate(unit)
		if active and not unit.has_attacked:
			var targets := AttackCommand.valid_targets(state, unit.id).filter(
				func(id: int) -> bool: return knowledge.knows(state.get_unit(id))
			)
			if not targets.is_empty():
				result._targets[unit.id] = targets
		var drives := unit.move_budget_left >= MovementRules.shipped().point_cost()
		result._acts[unit.id] = active and (drives or result._targets.has(unit.id))
	return result


## Whether the unit can move or fire (the opposite of UnitStatus.is_done).
func can_act(id: int) -> bool:
	return _acts.get(id, false)


func can_fire(id: int) -> bool:
	return _targets.has(id)


## The enemies the unit can fire at now, by id.
func targets_of(id: int) -> Array[int]:
	var none: Array[int] = []
	return _targets.get(id, none)


## How many of `ids` can fire at each enemy: enemy id -> count.
func targets_of_all(ids: Array[int]) -> Dictionary:
	var counts := {}
	for id in ids:
		for target in targets_of(id):
			counts[target] = counts.get(target, 0) + 1
	return counts
