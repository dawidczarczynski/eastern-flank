class_name StaffMapContactModel
extends RefCounted
## What the "battle begins" screen says (TASK-346k): the battle's name and place, both formations
## with role, strength and support, the odds and the attacker's order. Own side first. Of the
## enemy it tells the unit types, the strength and the posture, never how many companies of a type
## there are. Pure; the texts are translated.

const ROLES := {
	&"attacker": ["You attack.", "attacks"],
	&"defender": ["You defend.", "defends"],
	&"hold_out": ["You are caught on the march.", "caught on the march"],
}


## {"title", "line", "sides" [own, enemy], "odds", "order"}. A side is {"nato", "name", "who",
## "posture", "strength" (text), "units" (text, "" for the enemy), "support", "reduced", "total"
## (strength of its companies), "types" for BattleFleetStrip}. `at`: the battle hex.
static func build(
	state: OperationalState,
	setup: BattleSetup,
	attacker: Formation,
	defender: Formation,
	at: Vector2i,
	viewer: int,
	namer := Callable()
) -> Dictionary:
	var own := attacker if attacker.owner_id == viewer else defender
	var enemy := defender if own == attacker else attacker
	var phrase := BattleNameText.phrase(BattleName.situation(setup, viewer))
	if phrase == "":
		phrase = _t("CONTACT")
	var terrain := terrain_name(setup.terrain)
	var sides: Array[Dictionary] = [
		_side(state, setup, own, true), _side(state, setup, enemy, false)
	]
	var intent := intent_text(setup.missions[setup.attacker], namer)
	if intent == "":
		intent = _t("MISSION_TASK_" + String(setup.missions[setup.attacker].task).to_upper())
	return {
		"title": "%s: %s" % [phrase, BattleNameText.place_line(namer, at)],
		"line": "%s. %s" % [terrain, _t(ROLES[_role(setup, own)][0])],
		"sides": sides,
		"odds":
		(
			_t("Strength %d to %d, odds %s")
			% [
				sides[0]["total"],
				sides[1]["total"],
				odds_text(sides[0]["total"], sides[1]["total"])
			]
		),
		"order": _t("Your order: %s" if own == attacker else "Enemy order: %s") % intent,
	}


## "1 : 1.4": how much strength stands against one point of the first side; "–" when it has none.
static func odds_text(first: int, second: int) -> String:
	if first <= 0:
		return "–"
	return "1 : %.1f" % (float(second) / first)


## Offset hex text "06·01" of an axial coordinate.
static func hex_text(c: Vector2i) -> String:
	var offset := MapTiles.axial_to_offset(c)
	return "%02d·%02d" % [offset.x + 1, offset.y + 1]


## Translated name of the terrain with this id ("" id: "?").
static func terrain_name(id: StringName) -> String:
	for type: Terrain.Type in Terrain.Type.values():
		var definition := Terrain.definition(type)
		if definition != null and definition.id == id:
			return _t(definition.display_name)
	return "?"


## "Advance to hex 06·01" – the leader's order behind a mission (its intent); "" without one.
static func intent_text(mission: BattleSetup.Mission, namer := Callable()) -> String:
	if mission == null or mission.intent_key == "":
		return ""
	var intent := _t(mission.intent_key)
	if mission.intent_args.size() >= 2:
		var hex := Vector2i(int(mission.intent_args[0]), int(mission.intent_args[1]))
		var named := StaffMapPlaceName.named(namer, hex)
		intent += " " + (named if named != "" else hex_text(hex))
	return intent


## The waiting battles: [{"place", "when"}], the active one first.
static func queue(places: Array[Vector2i], namer := Callable()) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for i in places.size():
		var when := "CONTACT_NOW" if i == 0 else ("CONTACT_NEXT" if i == 1 else "CONTACT_LATER")
		rows.append({"place": BattleNameText.place_line(namer, places[i]), "when": _t(when)})
	return rows


static func _role(setup: BattleSetup, formation: Formation) -> StringName:
	if formation.owner_id == setup.attacker:
		return &"attacker"
	if setup.missions[formation.owner_id].task == &"hold_out":
		return &"hold_out"
	return &"defender"


static func _side(
	state: OperationalState, setup: BattleSetup, formation: Formation, own: bool
) -> Dictionary:
	var player := formation.owner_id
	var types := {}
	var total := 0
	for company in setup.companies:
		if company.player != player:
			continue
		total += company.strength
		var type := company.unit_type
		if not types.has(type):
			types[type] = {"type": type, "total": 0, "left": 0}
		if own or types[type]["total"] == 0:  # the enemy: that the type is there, not how many
			types[type]["total"] += 1
			types[type]["left"] += 1
	var conditions := setup.conditions[player]
	var support := ConditionsModel.fire_support_text(conditions)
	var reduced := ConditionsModel.fire_support_reduced(conditions)
	var units := StaffMapForcesModel.units(formation)
	return {
		"nato": player == 0,
		"name": _t(formation.display_name),
		"who": "%s, %s" % [country(state, formation), _t(ROLES[_role(setup, formation)][1])],
		"posture":
		_t("Posture: %s") % _t("POSTURE_" + String(conditions.posture).to_upper()).to_lower(),
		"strength":
		(
			"%s %d %%"
			% [_t("Strength"), 100 * formation.strength() / maxi(formation.max_strength(), 1)]
		),
		"units": _t("%d of %d units") % [units.x, units.y] if own else "",
		"support": support + (", " + _t("reduced") if reduced else ""),
		"reduced": reduced,
		"total": total,
		"types": types.values(),
	}


## The country a formation fights for when it has its own (TASK-160), else its side.
static func country(state: OperationalState, formation: Formation) -> String:
	var national := FactionRegistry.get_faction(formation.faction)
	if national != null:
		return _t(national.display_name)
	var side := SideDefinition.find(state.player_sides[formation.owner_id])
	return _t(side.display_name) if side != null else "?"


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
