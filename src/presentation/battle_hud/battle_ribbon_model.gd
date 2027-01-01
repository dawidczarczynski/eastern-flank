class_name BattleRibbonModel
extends RefCounted
## What the ribbon of the battle shows (TASK-361, docs/design/hud_v4/battle_ribbon.html, variant A):
## a tile per group of the side (BattleGroups), the chosen one with its vehicles, and what Next and
## End turn say. Pure; every number comes from the functions the rules use, words are translated.
## Two equal models look the same, so the view compares them.

## One vehicle of a platoon; of a single unit one part of its strength.
enum Mark { READY, READY_DAMAGED, DONE, DONE_DAMAGED, LOST }

const DOTS := StaffMapFormations.SEGMENTS
const WEAPON_KEY := "WEAPON_"


## {"tiles": [tile], "chosen": {} or _chosen(), "can_act", "can_fire" (groups in the queue), "next"
## (key, "" = none), "next_words", "points": Vector2i(left, per turn; -1 = no limit), "nato"}. A
## tile is {"key", "type", "type_words", "number", "marks" ([Mark]), "fires", "spent", "chosen",
## "tip"}; they stand by type and never change their place.
static func build(
	state: GameState,
	knowledge: BattleKnowledge,
	names: BattleNames,
	selection: BattleSelection,
	readiness: BattleReadiness
) -> Dictionary:
	var player := knowledge.viewer
	var tiles: Array[Dictionary] = []
	for group in selection.groups.of_player(player):
		tiles.append(_tile(state, names, selection, readiness, group))
	var queue := selection.queue(player, readiness)
	var next := selection.next(player, readiness)
	return {
		"tiles": tiles,
		"chosen": _chosen(state, names, selection, readiness),
		"can_act": queue.size(),
		"can_fire": queue.filter(_fires.bind(selection, readiness)).size(),
		"next": next,
		"next_words": _next_words(state, names, selection.groups.by_key(next)),
		"points": _points(state, player),
		"nato": BattleKnowledge.is_nato(state, player),
	}


## Numbers of one unit: {"id", "name", "type", "hp", "hp_max", "attack", "defense" (with ground and
## orders), "move_m" (metres of open ground left), "range"}.
static func facts(state: GameState, names: BattleNames, unit: Unit) -> Dictionary:
	return {
		"id": unit.id,
		"name": names.unit_name(unit),
		"type": unit.definition.id,
		"hp": unit.hp,
		"hp_max": BattleKnowledge.max_hp(state, unit),
		"attack": unit.definition.attack,
		"defense": AttackCommand.defence(state, unit),
		"move_m": move_m(unit),
		"range": RangeText.metres(unit.definition.max_range_m),
	}


static func move_m(unit: Unit) -> int:
	return roundi(float(unit.move_budget_left) / NavGrid.COST_PER_M)


## "Abrams, 2nd platoon", of a single unit "Abrams 2"; "" for null.
static func group_name(state: GameState, names: BattleNames, group: BattleGroups.Group) -> String:
	if group == null:
		return ""
	if group.platoon != "":
		return names.platoon_name(group.platoon)
	return names.unit_name(state.get_unit(group.ids[0]))


## Who takes the orders: the group, "Abrams 2.3" for one picked vehicle, "Abrams, 2nd platoon: 1, 3"
## for several.
static func selection_name(
	state: GameState, names: BattleNames, selection: BattleSelection
) -> String:
	var ids := selection.ids()
	var whole := group_name(state, names, selection.group())
	if not selection.is_picked() or ids.is_empty():
		return whole
	if ids.size() == 1:
		return names.unit_name(state.get_unit(ids[0]))
	var numbers := PackedStringArray()
	for id in ids:
		numbers.append(names.short_number(state.get_unit(id)))
	return "%s: %s" % [whole, ", ".join(numbers)]


static func _points(state: GameState, player: int) -> Vector2i:
	if not state.is_command_limited(player):
		return Vector2i(-1, -1)
	var full := state.command_points_per_turn[player]
	return Vector2i(state.command_points if state.current_player == player else full, full)


static func _fires(key: String, selection: BattleSelection, readiness: BattleReadiness) -> bool:
	return selection.groups.by_key(key).ids.any(readiness.can_fire)


## The group `key` can act and was not left.
static func _waits(key: String, selection: BattleSelection, readiness: BattleReadiness) -> bool:
	return not selection.is_left(key) and selection.groups.by_key(key).ids.any(readiness.can_act)


static func _next_words(state: GameState, names: BattleNames, group: BattleGroups.Group) -> String:
	if group == null:
		return ""
	if group.platoon == "":
		return names.unit_name(state.get_unit(group.ids[0]))
	var type := UnitDrawings.short_name(group.type)
	return "%s %s" % [type, names.platoon_number(group.platoon)]


static func _tile(
	state: GameState,
	names: BattleNames,
	selection: BattleSelection,
	readiness: BattleReadiness,
	group: BattleGroups.Group
) -> Dictionary:
	var left := selection.is_left(group.key)
	var acting := 0
	var living := 0
	var marks: Array[int] = []
	for id in group.ids:
		var unit := state.get_unit(id)
		var ready := readiness.can_act(id)
		acting += 1 if ready else 0
		living += 1 if unit.is_alive() else 0
		if group.platoon != "":
			marks.append(_mark(unit.hp, BattleKnowledge.max_hp(state, unit), ready and not left))
		else:
			marks = _strength_marks(state, unit, ready and not left)
	var single := group.platoon == ""
	return {
		"key": group.key,
		"type": group.type,
		"type_words": UnitDrawings.short_name(group.type),
		"number":
		(
			names.short_number(state.get_unit(group.ids[0]))
			if single
			else str(names.platoon_number(group.platoon))
		),
		"marks": marks,
		"fires": not left and group.ids.any(readiness.can_fire),
		"spent": left or acting == 0,
		"chosen": selection.keys().has(group.key),
		"tip": _tip(state, names, readiness, group, Vector2i(acting, living), left),
	}


static func _mark(hp: int, hp_max: int, ready: bool) -> Mark:
	if hp <= 0:
		return Mark.LOST
	if hp < hp_max:
		return Mark.READY_DAMAGED if ready else Mark.DONE_DAMAGED
	return Mark.READY if ready else Mark.DONE


static func _strength_marks(state: GameState, unit: Unit, ready: bool) -> Array[int]:
	var lit := StaffMapFormations.lit_segments(unit.hp, BattleKnowledge.max_hp(state, unit))
	var marks: Array[int] = []
	for i in DOTS:
		if i >= lit:
			marks.append(Mark.LOST)
		else:
			marks.append(Mark.READY if ready else Mark.DONE)
	return marks


## The name, who can act, and per type of enemy how many can fire at one of it.
static func _tip(
	state: GameState,
	names: BattleNames,
	readiness: BattleReadiness,
	group: BattleGroups.Group,
	acting: Vector2i,
	left: bool
) -> String:
	var lines := PackedStringArray([group_name(state, names, group)])
	if acting.y == 0:
		lines.append(_t("Lost"))
	elif left:
		lines.append(_t("Stays where it is"))
	elif acting.x == 0:
		lines.append(_t("Done this turn"))
	elif acting.y > 1:
		lines.append(_t("%d of %d can act") % [acting.x, acting.y])
	else:
		lines.append(_t("can act"))
	if left or acting.y == 0:
		return "\n".join(lines)
	var in_range := {}  # name of the enemy -> ids of those that can fire at one
	for id in group.ids:
		for target in readiness.targets_of(id):
			var words := names.unit_name(state.get_unit(target))
			if not in_range.has(words):
				in_range[words] = {}
			(in_range[words] as Dictionary)[id] = true
	for words: String in in_range:
		if group.platoon == "":
			lines.append(_t("%s in range") % words)
		else:
			lines.append(_t("%s in range of %d") % [words, (in_range[words] as Dictionary).size()])
	return "\n".join(lines)


## {"title", "type", "vehicles" ([{"label", "share", "on" (takes the orders), "done", "lost"}]),
## "weapon", "range", "fire" (words or ""), "move", "movers" (words or ""), "can_leave"}; {} when
## nothing is chosen.
static func _chosen(
	state: GameState, names: BattleNames, selection: BattleSelection, readiness: BattleReadiness
) -> Dictionary:
	var ids := selection.ids()
	if ids.is_empty():
		return {}
	var group := selection.group()
	var mixed := selection.is_mixed()
	var vehicles: Array[Dictionary] = []
	for id in [] if mixed else group.ids:
		var unit := state.get_unit(id)
		(
			vehicles
			. append(
				{
					"label": names.short_number(unit),
					"share": clampf(float(unit.hp) / BattleKnowledge.max_hp(state, unit), 0.0, 1.0),
					"on": ids.has(id),
					"done": not readiness.can_act(id),
					"lost": not unit.is_alive(),
				}
			)
		)
	# Weapon and range are those of the type the platoon is drawn as, if one of it is chosen.
	var shown := state.get_unit(ids[0])
	var move := -1
	var movers := 0
	for id in ids:
		var unit := state.get_unit(id)
		if unit.definition.id == group.type and shown.definition.id != group.type:
			shown = unit
		if unit.move_budget_left >= MovementRules.shipped().point_cost():
			movers += 1
			move = move_m(unit) if move < 0 else mini(move, move_m(unit))
	var firing := ids.filter(readiness.can_fire).size()
	var several := ids.size() > 1
	var fire := ""
	if firing > 0:
		fire = _t("%d of %d can fire") % [firing, ids.size()] if several else _t("can fire")
	var movers_words := ""
	if several and movers > 0:
		movers_words = _t("%d of %d can move") % [movers, ids.size()]
	var keys := selection.keys()
	return {
		"title":
		(
			_t("Platoons chosen: %d") % keys.size()
			if mixed
			else selection_name(state, names, selection)
		),
		"type": shown.definition.id,
		"vehicles": vehicles,
		"weapon":
		(
			_t("Vehicles: %d") % ids.size()
			if mixed
			else _t(WEAPON_KEY + String(shown.definition.id).to_upper())
		),
		"range":
		"" if mixed else "%s %s" % [_t("Range"), RangeText.metres(shown.definition.max_range_m)],
		"fire": fire,
		"move": "%s %d m" % [_t("Move"), maxi(move, 0)],
		"movers": movers_words,
		"can_leave": keys.any(_waits.bind(selection, readiness)),
	}


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
