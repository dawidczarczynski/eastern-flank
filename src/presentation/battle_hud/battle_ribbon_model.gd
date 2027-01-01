class_name BattleRibbonModel
extends RefCounted
## What the ribbon of the battle shows (TASK-346d): a slot per own unit, or per platoon when there
## are many, how many can still act and the facts of the selected unit. Pure; every number comes
## from the functions the rules use. Two equal models look the same, so the view compares them.

## Up to this many own units each has a slot of its own.
const SINGLE_MAX := 10
const DOTS := StaffMapFormations.SEGMENTS


## {"slots": [slot], "can_act": Vector2i(can act, living), "points": Vector2i(left, per turn; -1 =
## no limit), "nato": bool, "selected": facts or {}, "picked": selected_id}; a slot is {"key", "ids"
## (living), "type", "name", "second" (under the name: "2nd platoon", else ""), "lit", "dots",
## "spent", "chosen", "next" (the unit a click takes), "members" ({"id", "label", "spent"}, only of
## a group)}. `selected_id` -1 = none.
static func build(
	state: GameState, knowledge: BattleKnowledge, names: BattleNames, selected_id: int
) -> Dictionary:
	var own: Array[Unit] = []
	var ready := 0
	for unit in knowledge.units(state):
		if unit.owner_id == knowledge.viewer:
			own.append(unit)
			ready += 0 if UnitStatus.is_done(state, unit) else 1
	var slots: Array[Dictionary] = []
	for group in _groups(own):
		slots.append(_slot(state, names, group, own.size() > SINGLE_MAX, selected_id))
	var points := Vector2i(-1, -1)
	if state.is_command_limited(knowledge.viewer):
		var full := state.command_points_per_turn[knowledge.viewer]
		points = Vector2i(state.command_points if _moves(state, knowledge) else full, full)
	var selected := state.get_unit(selected_id)
	var known := selected != null and selected.is_alive() and selected.owner_id == knowledge.viewer
	return {
		"slots": slots,
		"picked": selected_id,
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
	var second := ""
	if grouped:
		key = first.platoon if first.platoon != "" else String(type)
		if first.platoon != "":
			type = names.platoon_type(first.platoon)
			second = names.platoon_ordinal(first.platoon)
		words = UnitDrawings.short_name(type)
	return {
		"key": key,
		"ids": ids,
		"type": type,
		"name": words,
		"second": second,
		"lit": StaffMapFormations.lit_segments(hp, hp_max),
		"dots": DOTS,
		"spent": spent,
		"chosen": at >= 0,
		"next": next if next >= 0 else ids[0],
		"members": members,
	}
