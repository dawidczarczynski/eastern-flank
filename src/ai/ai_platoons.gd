class_name AiPlatoons
extends RefCounted
## The goals of one side's platoons for one turn of a vehicle-level battle (TASK-292), made before
## any unit moves: an objective nobody holds yet goes to the nearest platoon (one each) that is not
## nearer to an enemy; a platoon worn down to fall_back_share of its strength falls back; the others
## fight where they are best placed (SUPPORT). AiPlayer then finds each unit's place and target.
## Also remembers what the platoon fires at this turn, so that its units finish one target first.
## Pure; no randomness, ties go to the earlier objective and the platoon with the lowest unit id.

enum Goal { SUPPORT, OBJECTIVE, FALL_BACK }


class Plan:
	extends RefCounted
	var goal := Goal.SUPPORT
	## The objective's point (OBJECTIVE only).
	var objective := Vector2.ZERO
	## Living units, by id, and their middle.
	var units: Array[Unit] = []
	var middle := Vector2.ZERO
	## Hit points left of what the platoon started with, 0 .. 1.
	var strength := 1.0
	## Id of the enemy the platoon fired at last in this turn; -1 = none.
	var focus := -1
	## UnitDefinition -> the place its units close in on, so that the platoon stays together.
	var approach := {}


## By lowest living unit id.
var plans: Array[Plan] = []
## False when every direct-fire unit left is worn down: then all of them fight on, or two beaten
## sides would hide from each other until the turn limit (TASK-295).
var may_fall_back := false
var _of_unit := {}


static func make(
	state: GameState, player: int, goals: Array[Vector2], profile: AiProfile
) -> AiPlatoons:
	var result := AiPlatoons.new()
	result._gather(state, player)
	result._send_to_objectives(state, player, goals)
	result._fall_back(profile)
	return result


## The plan of `unit`'s platoon; null for a unit that was not there when the plans were made.
func plan_of(unit: Unit) -> Plan:
	return _of_unit.get(unit.id)


## Every planned unit, platoon by platoon: those with an objective first, those that fall back last.
func units_in_order() -> Array[Unit]:
	var result: Array[Unit] = []
	for goal: Goal in [Goal.OBJECTIVE, Goal.SUPPORT, Goal.FALL_BACK]:
		for plan in plans:
			if plan.goal == goal:
				result.append_array(plan.units)
	return result


func _gather(state: GameState, player: int) -> void:
	var by_key := {}
	var most := {}
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = state.units[id]
		if unit.owner_id != player:
			continue
		var key := unit.platoon if unit.platoon != "" else "unit:%d" % id
		most[key] = most.get(key, 0) + unit.definition.element_hp
		if not unit.is_alive():
			continue
		if not by_key.has(key):
			by_key[key] = Plan.new()
			plans.append(by_key[key])
		var plan: Plan = by_key[key]
		plan.units.append(unit)
		_of_unit[id] = plan
	for key: String in by_key:
		var plan: Plan = by_key[key]
		var left := 0
		var sum := Vector2.ZERO
		for unit in plan.units:
			left += unit.hp
			sum += unit.position
		plan.middle = sum / plan.units.size()
		plan.strength = float(left) / most[key]


func _send_to_objectives(state: GameState, player: int, goals: Array[Vector2]) -> void:
	var radius := state.objectives.radius_m
	var free: Array[Plan] = []
	var nearest_enemy := {}
	for plan in plans:
		if plan.units.all(func(u: Unit) -> bool: return u.definition.is_indirect()):
			continue
		var best := INF
		for unit: Unit in state.units.values():
			if unit.owner_id != player and unit.is_alive():
				best = minf(best, plan.middle.distance_to(unit.position))
		nearest_enemy[plan] = best
		free.append(plan)
	var keyed: Array = []
	for g in goals.size():
		var holder := _holder_of(goals[g], radius)
		if holder != null:
			_give(holder, goals[g])
			free.erase(holder)
			continue
		for plan in free:
			var d := plan.middle.distance_to(goals[g])
			if d <= nearest_enemy[plan]:
				keyed.append([roundi(d), g, plan.units[0].id])
	keyed.sort()
	var given := {}
	for entry: Array in keyed:
		var plan: Plan = _of_unit[entry[2]]
		if not given.has(entry[1]) and free.has(plan):
			given[entry[1]] = true
			_give(plan, goals[entry[1]])
			free.erase(plan)


## The platoon with a unit in the objective at `goal`, the first one of several; null without one.
func _holder_of(goal: Vector2, radius: float) -> Plan:
	for plan in plans:
		for unit in plan.units:
			if unit.position.distance_to(goal) <= radius:
				return plan
	return null


func _give(plan: Plan, goal: Vector2) -> void:
	if plan.goal == Goal.OBJECTIVE:
		return
	plan.goal = Goal.OBJECTIVE
	plan.objective = goal


## Worn-down platoons fall back while another unit still fights; an objective is not given up.
func _fall_back(profile: AiProfile) -> void:
	var worn: Array[Plan] = plans.filter(
		func(plan: Plan) -> bool:
			return plan.goal == Goal.SUPPORT and plan.strength <= profile.fall_back_share
	)
	for plan in plans:
		if not worn.has(plan) and plan.units.any(_fights.bind(profile)):
			may_fall_back = true
	if may_fall_back:
		for plan in worn:
			plan.goal = Goal.FALL_BACK


## Whether `unit` can carry on the fight for the others: direct fire, not worn down itself.
func _fights(unit: Unit, profile: AiProfile) -> bool:
	return not unit.definition.is_indirect() and not is_worn(unit, profile)


## Worn down: at most pull_back_share of the hit points of a whole vehicle or squad.
static func is_worn(unit: Unit, profile: AiProfile) -> bool:
	return unit.hp <= unit.definition.element_hp * profile.pull_back_share
