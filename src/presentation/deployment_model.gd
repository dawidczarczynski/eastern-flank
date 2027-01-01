class_name DeploymentModel
extends RefCounted
## Pure model of the deployment screen (TASK-210, TASK-359, docs/design/hud_v4/deployment.html): the
## slots of the list, the order of Tab, what is still to place and the words at the cursor.
## Rules come from Deployment.check. Never tells anything about the enemy, who stays hidden until
## the start.

## Translation keys of the words at the cursor.
const OUTSIDE := "Outside your zone"
const OFF_MAP := "Off the map"
const WATER := "Water"
const TREES := "Too many trees"
const BUILDINGS := "Buildings"
const BLOCKED := "Blocked ground"
const TOO_CLOSE := "Too close to %s"
## unit class -> the counted word of a platoon's make-up (BrigadeBuilderText.counted), in the order
## they are read.
const PARTS := {
	&"ifv": "PLATOON_CARRIERS",
	&"tank": "PLATOON_TANKS",
	&"sp_artillery": "PLATOON_GUNS",
	&"mlrs": "PLATOON_LAUNCHERS",
	&"infantry": "PLATOON_SQUADS",
}
## Looks this far around a refused point for the ground that blocks it (metres).
const _BLOCKER_SEARCH_M := 20.0


## What the list shows (TASK-359): a slot per platoon, or per unit when there are few or it has no
## platoon. In the order of the list and of Tab, the slots of one type together: {"key", "platoon"
## ("" = a single unit), "ids", "type" (drawn), "group" (the heading's type), "name" (in full),
## "short" (under the heading), "parts" (Array of [word key, count], a platoon's make-up), "placed"
## (how many of `ids`)}.
static func slots(state: GameState, player: int, names: BattleNames) -> Array[Dictionary]:
	var own := state.units_of(player)
	var members := {}  # key -> Array[Unit]
	for unit in own:
		var single := unit.platoon == "" or own.size() <= BattleRibbonModel.SINGLE_MAX
		var key := str(unit.id) if single else unit.platoon
		(members.get_or_add(key, [] as Array[Unit]) as Array[Unit]).append(unit)
	var by_type := {}  # type -> Array[Dictionary]
	for key: String in members:
		var slot := _slot(
			state, names, key, members[key], own.size() > BattleRibbonModel.SINGLE_MAX
		)
		(by_type.get_or_add(slot["group"], []) as Array).append(slot)
	var result: Array[Dictionary] = []
	for type: StringName in by_type:
		result.append_array(by_type[type])
	return result


static func _slot(
	state: GameState, names: BattleNames, key: String, units: Array[Unit], grouped: bool
) -> Dictionary:
	var first := units[0]
	var platoon := first.platoon if grouped else ""
	var ids: Array[int] = []
	var counts := {}  # word key -> units
	for unit in units:
		ids.append(unit.id)
		var word: String = PARTS.get(unit.definition.unit_class, "")
		if word != "":
			counts[word] = counts.get(word, 0) + 1
	var parts: Array = []
	for word: String in PARTS.values():
		if counts.has(word) and platoon != "":
			parts.append([word, counts[word]])
	var type := names.platoon_type(platoon) if platoon != "" else first.definition.id
	var words := names.platoon_name(platoon) if platoon != "" else names.unit_name(first)
	return {
		"key": key,
		"platoon": platoon,
		"ids": ids,
		"type": type,
		"group": type,
		"name": words,
		"short": names.platoon_ordinal(platoon) if platoon != "" else words,
		"parts": parts,
		"placed": ids.filter(func(id: int) -> bool: return state.is_placed(id)).size(),
	}


static func is_placed(slot: Dictionary) -> bool:
	return slot["placed"] == (slot["ids"] as Array).size()


static func slot_by_key(list: Array[Dictionary], key: String) -> Dictionary:
	for slot in list:
		if slot["key"] == key:
			return slot
	return {}


static func slot_of(list: Array[Dictionary], unit_id: int) -> Dictionary:
	for slot in list:
		if (slot["ids"] as Array).has(unit_id):
			return slot
	return {}


## The slot Tab takes after `key` ("" = none yet): the next one still to place, round again after
## the last; with all placed simply the next one. {} when there is none.
static func next_slot(list: Array[Dictionary], key: String) -> Dictionary:
	if list.is_empty():
		return {}
	var at := list.find(slot_by_key(list, key))
	for step in range(1, list.size() + 1):
		var slot := list[(at + step) % list.size()]
		if not is_placed(slot):
			return slot
	return list[(at + 1) % list.size()]


## The slot still to place that is taken by itself after `key` was put down; {} when all are placed.
static func next_unplaced(list: Array[Dictionary], key: String) -> Dictionary:
	var next := next_slot(list, key)
	return next if not next.is_empty() and not is_placed(next) else {}


## What BattleHud.set_deployment shows: {"slots", "hand" (key of the slot in hand or whose unit is,
## "" = none), "hand_name" (what is in hand), "picked_id", "left" (slots still to place), "platoons"
## (any slot is one), "nato", "turn"}.
static func hud_view(
	state: GameState, player: int, names: BattleNames, hand := "", unit_id := -1
) -> Dictionary:
	var list := slots(state, player, names)
	var held := slot_by_key(list, hand)
	var hand_name := ""
	var picked := -1
	if not held.is_empty():
		hand_name = names.unit_name(state.get_unit(unit_id)) if unit_id >= 0 else held["name"]
		picked = unit_id if unit_id >= 0 else held["ids"][0]
	return {
		"slots": list,
		"hand": held.get("key", ""),
		"hand_name": hand_name,
		"picked_id": picked,
		"left": list.filter(func(s: Dictionary) -> bool: return not is_placed(s)).size(),
		"platoons": list.any(func(s: Dictionary) -> bool: return s["platoon"] != ""),
		"nato": BattleKnowledge.is_nato(state, player),
		"turn": state.turn,
	}


## The line under the list's title: what to do now.
static func hint(view: Dictionary) -> String:
	if view["hand"] != "":
		return String(TranslationServer.translate("DEPLOY_HINT_HAND %s")) % view["hand_name"]
	var nothing_placed: bool = view["left"] == (view["slots"] as Array).size()
	var key := "DEPLOY_HINT_PLATOONS" if nothing_placed else "DEPLOY_HINT_MOVE"
	if not view["platoons"]:
		key = "DEPLOY_HINT_UNITS" if nothing_placed else "DEPLOY_HINT_MOVE_UNITS"
	return TranslationServer.translate(key)


## "3 carriers, 3 squads"; "" for a single unit.
static func parts_text(parts: Array) -> String:
	var words := PackedStringArray()
	for part: Array in parts:
		words.append(BrigadeBuilderText.counted(part[0], part[1]))
	return ", ".join(words)


## tag() for a platoon put down as `plan`.
static func platoon_tag(state: GameState, plan: PlatoonPlan, point: Vector2) -> Dictionary:
	if plan.problem == "":
		return {"ok": true, "key": ground_name(state, point), "args": [], "position": point}
	return _verdict(state, plan.culprit, plan.at, plan.problem, plan.near_id)


## The verdict on placing `unit` at metre point `point`: {"ok", "key" (translation key), "args"
## (for the key; strings are translation keys or unit names), "position"}.
static func tag(state: GameState, unit: Unit, point: Vector2) -> Dictionary:
	var check := Deployment.check(state, unit, point)
	var result := _verdict(state, unit, point, check["problem"], check["unit_id"])
	result["position"] = check["position"]
	return result


static func _verdict(
	state: GameState, unit: Unit, point: Vector2, problem: String, near_id: int
) -> Dictionary:
	var result := {"ok": problem == "", "key": "", "args": [], "position": point}
	match problem:
		"":
			result["key"] = ground_name(state, point)
		"outside_area":
			result["key"] = OUTSIDE
		"off_map":
			result["key"] = OFF_MAP
		"blocked_ground":
			result["key"] = _blocker(state, point)
		"water":
			result["key"] = WATER
		"trees":
			result["key"] = TREES
		"buildings":
			result["key"] = BUILDINGS
		"too_close":
			var other := state.get_unit(near_id)
			if other == null or other.owner_id != unit.owner_id:
				# The area keeps clear of the enemy (DeploymentArea); should that ever fail, the
				# words must not give a hidden unit away.
				result["key"] = BLOCKED
			else:
				result["key"] = TOO_CLOSE
				result["args"] = ["UNIT_SHORT_" + String(other.definition.id).to_upper()]
	return result


## The words of a tag() with every part through `translate` (String -> String).
static func words(model: Dictionary, translate: Callable) -> String:
	var args: Array = []
	for value: Variant in model["args"]:
		args.append(translate.call(value))
	var text: String = translate.call(model["key"])
	return text % args if not args.is_empty() else text


## Terrain name (key) at `point`.
static func ground_name(state: GameState, point: Vector2) -> String:
	return Terrain.definition(state.map.terrain_at(point)).display_name


static func _blocker(state: GameState, point: Vector2) -> String:
	var at := point
	if state.map.passable_at(point):
		if state.map.river_at(point):
			return WATER
		for i in 8:
			var near := point + Vector2.from_angle(TAU * i / 8.0) * _BLOCKER_SEARCH_M
			if state.map.in_bounds(near) and not state.map.passable_at(near):
				at = near
				break
	match state.map.terrain_at(at):
		Terrain.Type.WATER:
			return WATER
		Terrain.Type.FOREST:
			return TREES
	return BLOCKED
