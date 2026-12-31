class_name StaffMapBattleResultModel
extends RefCounted
## What the staff map says about a battle that is over (TASK-094c / 095, HUD v4: TASK-346k):
## victory or defeat for the viewer, the reason, and per side the companies left, strength and
## readiness before and after, and where a beaten formation went. Own side first. The battle is
## over, so the enemy's true losses are shown. Pure; the texts are translated.


## {"outcome", "line", "sides" [own, enemy]}. A side is {"nato", "name", "types" for
## BattleFleetStrip, "share" (strength left, 0 to 1), "strength", "readiness", "fate" ("" = none),
## "lost" (its formation is destroyed or cannot retreat), "companies" (company_rows), "before",
## "after"}. `events`: the events of the resolution.
static func build(
	state: OperationalState,
	setup: BattleSetup,
	result: BattleResult,
	events: Array,
	viewer: int,
	namer := Callable()
) -> Dictionary:
	var own := clampi(viewer, 0, 1)
	var rows := sides(setup, result)
	var aftermath := aftermath_rows(setup, events)
	var both: Array[Dictionary] = []
	for player: int in [own, 1 - own]:
		var row: Dictionary = rows.filter(func(r: Dictionary) -> bool: return r["player"] == player)[0]
		var after := aftermath.filter(func(r: Dictionary) -> bool: return r["player"] == player)
		both.append(_side(state, result, row, after[0] if not after.is_empty() else {}, namer))
	var outcome := "Draw"
	if result.winner >= 0:
		outcome = "Victory" if result.winner == own else "Defeat"
	var parts: Array[String] = []
	var battle := battle_name(events, own, namer)
	if battle != "":
		parts.append(battle)
	parts.append(reason_text(result))
	return {"outcome": _t(outcome), "line": ". ".join(parts), "sides": both}


## "Defence: Suwałki, 5 km east" from the `battle_resolved` event; "" without one.
static func battle_name(events: Array, viewer: int, namer: Callable) -> String:
	for event: Dictionary in events:
		if event.get("type") == &"battle_resolved" and event.get("at") is Vector2i:
			var lines := BattleNameText.lines_for(
				BattleNameText.key_of(event, viewer), namer, event["at"]
			)
			return ": ".join(lines)
	return ""


## "Objective taken, turn 7": why and when the battle ended.
static func reason_text(result: BattleResult) -> String:
	var parts: Array[String] = []
	if result.reason != &"":
		parts.append(_t("BATTLE_REASON_" + String(result.reason).to_upper()))
	if result.turns > 0:
		parts.append(_t("turn %d") % result.turns)
	return ", ".join(parts)


static func _side(
	state: OperationalState,
	result: BattleResult,
	row: Dictionary,
	aftermath: Dictionary,
	namer: Callable
) -> Dictionary:
	var player: int = row["player"]
	var types := {}
	for company in result.companies:
		if company.player != player:
			continue
		var type := company.unit_type
		if not types.has(type):
			types[type] = {"type": type, "total": 0, "left": 0}
		types[type]["total"] += 1
		types[type]["left"] += 1 if company.strength_end > 0 else 0
	var lost: int = row["before"] - row["after"]
	var percent := roundi(100.0 * lost / maxi(row["before"], 1))
	var fate := ""
	var beaten: bool = aftermath.get("destroyed", false) or aftermath.get("blocked", false)
	if aftermath.get("destroyed", false):
		fate = _t("BATTLE_RESULT_DESTROYED")
	elif aftermath.get("blocked", false):
		fate = _t("BATTLE_RESULT_RETREAT_BLOCKED")
	elif aftermath.has("retreat_to"):
		fate = _t("Retreats to %s") % BattleNameText.place_line(namer, aftermath["retreat_to"])
	elif result.retreat == player:
		fate = _t("Retreats")
	elif result.field_holder == player:
		fate = _t("Holds the field")
	var readiness := ""
	if not aftermath.is_empty() and not aftermath["destroyed"]:
		readiness = (
			_t("Readiness %d %%, was %d %%") % [aftermath["ready_after"], aftermath["ready_before"]]
		)
	return {
		"nato": player == 0,
		"name": _t(row["formation_name"]),
		"types": types.values(),
		"share": float(row["after"]) / maxi(row["before"], 1),
		"strength":
		_t("Strength %d of %d, %d lost (%d %%)") % [row["after"], row["before"], lost, percent],
		"readiness": readiness,
		"fate": fate,
		"lost": beaten,
		"companies": company_rows(state, result, player),
		"before": row["before"],
		"after": row["after"],
	}


static func _t(key: String) -> String:
	return TranslationServer.translate(key)


## Per side, attacker first: {player, formation_name (translation key), before, after} – the
## summed company strengths of the result.
static func sides(setup: BattleSetup, result: BattleResult) -> Array[Dictionary]:
	var order: Array[int] = [0, 1]
	if setup.attacker >= 0:
		order = [setup.attacker, 1 - setup.attacker]
	var rows: Array[Dictionary] = []
	for player in order:
		var row := {"player": player, "formation_name": "", "before": 0, "after": 0}
		if player < setup.missions.size():
			row["formation_name"] = setup.missions[player].formation_name
		for company in result.companies:
			if company.player == player:
				row["before"] += company.strength_start
				row["after"] += company.strength_end
		rows.append(row)
	return rows


## Per side, attacker first, from the events of one resolution: {player, formation (name key),
## before, after, ready_before, ready_after, destroyed, retreat_to (Vector2i, only when it
## retreated), blocked, lost}. Empty without a `battle_consequences` event.
static func aftermath_rows(setup: BattleSetup, events: Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var info := {}
	var retreats := {}
	for event: Dictionary in events:
		if event.get("type") == &"battle_consequences":
			info = event
		elif event.get("type") == &"formation_retreated":
			retreats[event["formation_id"]] = event
	if info.is_empty():
		return rows
	var order: Array[int] = [setup.attacker, 1 - setup.attacker]
	if setup.attacker < 0:
		order = [0, 1]
	for player in order:
		var strength: Array = info["strength"][player]
		var ready: Array = info["readiness"][player]
		var id: StringName = (
			info["attacker_id"] if player == setup.attacker else info["defender_id"]
		)
		var row := {
			"player": player,
			"formation": "",
			"before": strength[0],
			"after": strength[1],
			"ready_before": ready[0],
			"ready_after": ready[1],
			"destroyed": strength[1] <= 0,
			"blocked": false,
			"lost": info["losses"][player],
		}
		if player < setup.missions.size():
			row["formation"] = setup.missions[player].formation_name
		if retreats.has(id):
			row["blocked"] = retreats[id]["blocked"]
			if not retreats[id]["blocked"]:
				row["retreat_to"] = retreats[id]["to"]
		rows.append(row)
	return rows


## Companies of `player` as {name (translated short name), before, after}, in result order.
static func company_rows(
	state: OperationalState, result: BattleResult, player: int
) -> Array[Dictionary]:
	var faction := FactionRegistry.get_faction(state.player_factions[player])
	var rows: Array[Dictionary] = []
	for company in result.companies:
		if company.player != player:
			continue
		var definition := faction.find_unit(company.unit_type) if faction != null else null
		var unit_name := String(company.unit_type)
		if definition != null:
			unit_name = TranslationServer.translate(definition.display_name)
		rows.append(
			{"name": unit_name, "before": company.strength_start, "after": company.strength_end}
		)
	return rows
