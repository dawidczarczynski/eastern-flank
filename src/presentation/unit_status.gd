class_name UnitStatus
extends RefCounted
## Pure helpers for unit marker/label state. No scene access.


## A unit is "done" when it cannot move and has nothing left to attack.
## With command points (TASK-091) a not yet activated unit of the player to move is done too
## once no point is left: it cannot act, while activated units keep their normal look.
static func is_done(state: GameState, unit: Unit) -> bool:
	if unit.owner_id == state.current_player and not state.can_activate(unit):
		return true
	# Moves are ordered by tile (TASK-208): with less than one point the unit stays where it is.
	if unit.move_budget_left >= MovementRules.shipped().point_cost():
		return false
	return unit.has_attacked or AttackCommand.valid_targets(state, unit.id).is_empty()


## Movement points left as the whole number the HUD shows: rounded up, so the few per cent a path
## costs above the straight line do not hide a point.
static func shown_moves(unit: Unit) -> int:
	return ceili(unit.move_points_left())
