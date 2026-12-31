class_name BattleRibbonModel
extends RefCounted
## What the ribbon of the battle shows (TASK-346d): a slot per own unit, or per platoon when there
## are many, how many can still act and the facts of the selected unit. Pure; every number comes
## from the functions the rules use. Two equal models look the same, so the view compares them.

## Up to this many own units each has a slot of its own.
const SINGLE_MAX := 10
const DOTS := StaffMapFormations.SEGMENTS
## Stands after the name of a slot whose units are all placed.
const TICK := "✓"


## {"slots": [slot], "can_act": Vector2i(can act, living), "points": Vector2i(left, per turn; -1 =
## no limit), "nato": bool, "selected": facts or {}, "picked": selected_id,
## "deploying"}; a slot is {"key", "ids" (living), "type",
## "name", "lit", "dots", "spent", "chosen", "next" (the unit a click takes), "members" ({"id",
## "label", "spent"}, only of a group)}. `selected_id` -1 = none. While the units are placed
## (`deploying`) a slot is spent when all its units are placed (named with a tick, a platoon with
## how many are), a click takes its next unit still to place, "can_act" is Vector2i(still to place,
## all) and there are no facts or strength dots.
static func build(
	state: GameState,
	knowledge: BattleKnowledge,
	names: BattleNames,
	selected_id: int,
	deploying := false
) -> Dictionary:
	var own: Array[Unit] = []
	var ready := 0
	for unit in knowledge.units(state):
		if unit.owner_id == knowledge.viewer:
			own.append(unit)
			ready += 0 if UnitStatus.is_done(state, unit) else 1
	var slots: Array[Dictionary] = []
	for group in _groups(own):
		var slot := _slot(state, names, group, own.size() > SINGLE_MAX, selected_id)
		if deploying:
			_to_place(state, slot, selected_id)
		slots.append(slot)
	var points := Vector2i(-1, -1)
	if state.is_command_limited(knowledge.viewer):
		var full := state.command_points_per_turn[knowledge.viewer]
		points = Vector2i(state.command_points if _moves(state, knowledge) else full, full)
	var selected := state.get_unit(selected_id)
	var known := selected != null and selected.is_alive() and selected.owner_id == knowledge.viewer
	if deploying:
		ready = state.unplaced_units(knowledge.viewer).size()
		known = false
	return {
		"slots": slots,
		"picked": selected_id,
		"deploying": deploying,
		"can_act": Vector2i(ready, own.size()),
		"points": points,
		"nato": BattleKnowledge.is_nato(state, knowledge.viewer),
		"selected": facts(state, names, selected) if known else {},
	}


## Numbers of one unit: {"id", "name", "type", "hp", "hp_max", "attack", "defense" (with ground and
## orders), "move_m" (metres of open ground left), "move_share", "range"}.
static func facts(state: GameState, names: BattleNames, unit: Unit) -> Dictionary:
	var full := MovementRules.shipped().budget_of(VehicleCombat.move_points(state, unit))
	return {
		"id": unit.id,
		"name": names.unit_name(unit),
		"type": unit.definition.id,
		"hp": unit.hp,
		"hp_max": BattleKnowledge.max_hp(state, unit),
		"attack": unit.definition.attack,
		"defense": AttackCommand.defence(state, unit),
		"move_m": roundi(float(unit.move_budget_left) / NavGrid.COST_PER_M),
		"move_share": clampf(float(unit.move_budget_left) / maxi(full, 1), 0.0, 1.0),
		"range": RangeText.metres(unit.definition.max_range_m),
	}


static func _to_place(state: GameState, slot: Dictionary, selected_id: int) -> void:
	var ids: Array[int] = slot["ids"]
	var placed := ids.filter(func(id: int) -> bool: return state.is_placed(id)).size()
	var at := ids.find(selected_id)
	var next := ids[(at + 1) % ids.size()]  # all placed: round the slot
	for step in range(1, ids.size() + 1):
		var id := ids[(at + step) % ids.size()]
		if not state.is_placed(id):
			next = id
			break
	slot["next"] = next
	slot["spent"] = placed == ids.size()
	slot["dots"] = 0
	slot["lit"] = 0
	if placed == ids.size():
		slot["name"] = "%s %s" % [slot["name"], TICK]
	elif ids.size() > 1:
		slot["name"] = "%s %d/%d" % [slot["name"], placed, ids.size()]
	for member: Dictionary in slot["members"]:
		member["spent"] = state.is_placed(member["id"])


static func _moves(state: GameState, knowledge: BattleKnowledge) -> bool:
	return state.current_player == knowledge.viewer


## The units of each slot: alone, or by platoon (without platoons by type) when there are many.
static func _groups(own: Array[Unit]) -> Array:
	var groups := {}
	for unit in own:
		var key: Variant = unit.id
		if own.size() > SINGLE_MAX:
			key = unit.platoon if unit.platoon != "" else String(unit.definition.id)
		if not groups.has(key):
			groups[key] = [] as Array[Unit]
		(groups[key] as Array[Unit]).append(unit)
	return groups.values()


static func _slot(
	state: GameState, names: BattleNames, group: Array[Unit], grouped: bool, selected_id: int
) -> Dictionary:
	var first := group[0]
	var ids: Array[int] = []
	var hp := 0
	var hp_max := 0
	var spent := true
	var next := -1
	var members: Array[Dictionary] = []
	for unit in group:
		var done := UnitStatus.is_done(state, unit)
		if next < 0 and not done:
			next = unit.id
		if grouped:
			members.append({"id": unit.id, "label": names.short_number(unit), "spent": done})
		ids.append(unit.id)
		hp += unit.hp
		hp_max += BattleKnowledge.max_hp(state, unit)
		spent = spent and done
	var at := ids.find(selected_id)
	if at >= 0:
		next = ids[(at + 1) % ids.size()]
	var type := first.definition.id
	var words := names.unit_name(first)
	var key := str(first.id)
	if grouped:
		key = first.platoon if first.platoon != "" else String(type)
		words = names.platoon_name(first.platoon)
		if first.platoon != "":
			type = names.platoon_type(first.platoon)
		else:
			words = UnitDrawings.short_name(type)
	return {
		"key": key,
		"ids": ids,
		"type": type,
		"name": words,
		"lit": StaffMapFormations.lit_segments(hp, hp_max),
		"dots": DOTS,
		"spent": spent,
		"chosen": at >= 0,
		"next": next if next >= 0 else ids[0],
		"members": members,
	}
