class_name StaffMapObjectivesModel
extends RefCounted
## Texts of the objectives window of the staff map: what the viewer's side is scored on, who holds
## each objective now and the round counter. Pure functions of the state (OperationVictory is the
## one scoring rule); the words are translated here.

const MINE := &"mine"
const THEIRS := &"theirs"
const NONE := &"none"

const MAIN := &"main"
const SIDE := &"side"
## The two main objectives (`kind` of a MAIN row): NATO's Suwałki - Kaunas link, Russia's
## Kaliningrad - Belarus link (the corridor).
const GAP := &"gap"
const CORRIDOR := &"corridor"
## The side whose main objective each link is (GDD "Sides": NATO 0 keeps Suwałki connected with
## Kaunas, Russia 1 connects Kaliningrad with Belarus).
const OWNER := {GAP: 0, CORRIDOR: 1}


## Rows for `viewer`: only what the viewer's own side plays for (TASK-177: the enemy's objectives
## are never shown) - the viewer's main objective (tier `main`), then the side objectives of the
## viewer's side and the neutral ones (holder rule `any`, tier `side`). Each is {label, tier, hex
## (a main row: its first end), hexes (what a click frames: the hex, a main row: both ends),
## status (MINE / THEIRS / NONE), title and lines (what the goals window writes), points, yours
## (always true)}; the main row adds {kind (GAP / CORRIDOR), connected (bool), alert (the link is in
## the state that hurts NATO: cut, or the corridor connected), closed_rounds, need (0: no counter),
## progress ("2 of 5 turns in a row", "" without a counter), tag and words (the map layer's)}. No
## route is part of a row: any route counts (connection objectives).
static func rows(state: OperationalState, viewer: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var def := state.definition
	if def == null:
		return result
	var own := CORRIDOR if viewer == 1 else GAP
	if _exists(def, own):
		result.append(_main_row(state, own))
	for objective in def.objectives:
		var any := objective.holder_rule == OperationObjective.ANY
		if not any and objective.side != viewer:
			continue
		var hex := objective.hex_in(state)
		var holder := HexControl.holder(state, hex)
		(
			result
			. append(
				{
					"label": _t(objective.display_name),
					"tier": SIDE,
					"hex": hex,
					"hexes": [hex] as Array[Vector2i],
					"status": _status(holder, viewer),
					"title": _t(objective.display_name),
					"lines": _side_lines(state, holder, viewer, any),
					"points": objective.points,
					"yours": true,
				}
			)
		)
	return result


## The goals window for `viewer`: {heading, line (the turn and how the operation is won), points
## (what the viewer's side would have if the war ended today), most (all it can have), rows, cost
## (what raising the war takes)}. Never the enemy's points.
static func window(state: OperationalState, viewer: int) -> Dictionary:
	var def := state.definition
	var all := rows(state, viewer)
	if def == null:
		return {"heading": _t("Goals"), "line": "", "points": 0, "most": 0, "rows": all, "cost": ""}
	var most := 0
	for row in all:
		most += int(row["points"])
	var penalty := -OperationVictory.penalty(state, def, viewer)
	var has_main: bool = not all.is_empty() and all[0]["tier"] == MAIN
	return {
		"heading": all[0]["label"] if has_main else _t("Goals"),
		"line":
		(
			_t("Turn %d of %d. Who is at least %d points ahead at the end wins.")
			% [maxi(state.turn, 1), def.round_limit, maxi(def.draw_margin, 1)]
		),
		"points": OperationVictory.side_score(state, def, viewer)["total"],
		"most": most,
		"rows": all,
		"cost":
		(
			_t("Each level you raise the war costs %d points. So far: %d.")
			% [def.escalation_penalty, penalty]
		),
	}


## The two hexes that stand for the ends of a main objective's link on the map: NATO's
## `nato_link_from` / `nato_link_to`; for the corridor a hex of each country - the biggest place of
## the map's place data inside it (Kaliningrad, Grodno), else the country's first land hex. [] when
## the objective does not exist.
static func link_ends(state: OperationalState, kind: StringName) -> Array[Vector2i]:
	var ends: Array[Vector2i] = []
	var def := state.definition
	if def == null or not _exists(def, kind):
		return ends
	if kind == GAP:
		ends.append(def.nato_link_from)
		ends.append(def.nato_link_to)
		return ends
	var map := ImportedMap.find(state.map_id)
	for country in [def.corridor_from_country, def.corridor_to_country]:
		var hex := _main_place_hex(state, map, country)
		if hex == Vector2i.MAX:
			var hexes := OperationVictory.country_hexes(state, country)
			if hexes.is_empty():
				return [] as Array[Vector2i]
			hex = hexes[0]
		ends.append(hex)
	return ends


## The hex of the highest-ranked place (then the first listed: the biggest) on a land hex of
## `country`; Vector2i.MAX when the map has none.
static func _main_place_hex(
	state: OperationalState, map: ImportedMap, country: StringName
) -> Vector2i:
	if map == null:
		return Vector2i.MAX
	var best := Vector2i.MAX
	var best_rank := 1 << 30
	for i in map.place_count():
		var place := map.place_at(i)
		var rank := int(place["rank"])
		if rank >= best_rank:
			continue
		var position: Vector2 = place["position"]
		var hex := Hex.from_world(Vector3(position.x, 0.0, position.y), 1.0)
		if state.country_at(hex) != country or not state.grid.has_tile(hex):
			continue
		if state.grid.move_cost(hex) == Terrain.IMPASSABLE:
			continue
		best = hex
		best_rank = rank
	return best


static func _exists(def: OperationDefinition, kind: StringName) -> bool:
	return OperationVictory.has_gap_link(def) if kind == GAP else OperationVictory.has_corridor(def)


static func _main_row(state: OperationalState, kind: StringName) -> Dictionary:
	var def := state.definition
	var gap := kind == GAP
	var connected: bool
	var status: StringName
	var chip: String
	if gap:
		connected = OperationVictory.gap_status(state, def) == OperationVictory.OPEN
		chip = _t("CONNECTED") if connected else _t("CUT")
		status = MINE if connected else THEIRS
	else:
		connected = OperationVictory.corridor_status(state, def) == OperationVictory.CLOSED
		chip = _t("CONNECTED") if connected else _t("NOT CONNECTED")
		status = MINE if connected else NONE
	var need := 0 if gap else def.closed_rounds_to_win
	var points := def.gap_open_points if gap else def.corridor_points
	var ends := link_ends(state, kind)
	var ends_text := _t("SUWAŁKI ↔ KAUNAS") if gap else _t("KALININGRAD ↔ BELARUS")
	var progress := (
		"" if gap else _t("%d of %d turns in a row") % [state.corridor_closed_rounds, need]
	)
	var title: String
	if gap:
		title = _t("Road to Kaunas open") if connected else _t("Road to Kaunas cut")
	else:
		title = _t("Road to Belarus open") if connected else _t("No road to Belarus yet")
	var tag := (
		"%s ▪ %s +%d" % [ends_text, chip, points]
		if gap
		else "%s ▪ %d/%d" % [ends_text, state.corridor_closed_rounds, need]
	)
	return {
		"label":
		_t("Keep Suwałki connected with Kaunas") if gap else _t("Connect Kaliningrad with Belarus"),
		"tier": MAIN,
		"kind": kind,
		"hex": ends[0] if not ends.is_empty() else Vector2i.MAX,
		"hexes": ends,
		"status": status,
		"title": title,
		"lines": [_main_rule(gap, points, need)] as Array[String],
		"points": points,
		"yours": true,
		"connected": connected,
		"alert": connected != gap,
		"closed_rounds": 0 if gap else state.corridor_closed_rounds,
		"need": need,
		"progress": progress,
		"tag": tag,
		"words": _main_words(state, gap, connected, points, need),
	}


static func _main_rule(gap: bool, points: int, need: int) -> String:
	if gap:
		return (
			_t("Any land route without enemy hexes counts. +%d at the end while connected.")
			% points
		)
	var rule := (
		"Any route of land held by us counts. Connected %d rounds in a row: "
		+ "we win at once; otherwise +%d at the end while connected."
	)
	return _t(rule) % [need, points]


## The main objective in plain words for the HUD v4 map (it stands beside the dotted road).
static func _main_words(
	state: OperationalState, gap: bool, connected: bool, points: int, need: int
) -> String:
	if not gap:
		return (
			_t("Join Kaliningrad with Belarus, %d of %d turns")
			% [state.corridor_closed_rounds, need]
		)
	if connected:
		return _t("Keep this road open, +%d") % points
	return _t("This road is cut, open it for +%d") % points


## Who holds a side objective, how to take it and for whom it counts.
static func _side_lines(
	state: OperationalState, holder: int, viewer: int, any: bool
) -> Array[String]:
	var lines: Array[String] = []
	if holder == viewer:
		lines.append(_t("You hold it."))
	else:
		var who := (
			_t("Nobody holds it.")
			if holder < 0
			else _t("%s holds it.") % StaffMapTurnBar.side_name(state, holder)
		)
		lines.append("%s %s" % [who, _t("Move a brigade there to take it.")])
	lines.append(
		_t("Counts for whoever holds it at the end.") if any else _t("Counts only for your side.")
	)
	return lines


## Whether `viewer` follows the objective of an `objective_changed` event (TASK-177): each side sees
## only its own objectives - NATO the Suwałki - Kaunas link (kind `gap`), Russia the corridor (kinds
## `corridor` / `corridor_counter`), a side objective when it is the viewer's or neutral.
static func concerns(state: OperationalState, viewer: int, event: Dictionary) -> bool:
	match event.get("kind"):
		&"gap":
			return viewer == OWNER[GAP]
		&"corridor", &"corridor_counter":
			return viewer == OWNER[CORRIDOR]
		&"holder":
			var objective := _objective(state, event.get("objective_id"))
			return (
				objective != null
				and (objective.holder_rule == OperationObjective.ANY or objective.side == viewer)
			)
	return false


## Toast / journal text of an `objective_changed` event as `viewer` reads it; "" when the event is
## not understood or concerns an objective of the other side only (`concerns`).
static func event_text(state: OperationalState, viewer: int, event: Dictionary) -> String:
	var def := state.definition
	if def == null or not concerns(state, viewer, event):
		return ""
	match event.get("kind"):
		&"holder":
			var objective := _objective(state, event.get("objective_id"))
			var taker := int(event.get("new", -1))
			var who := _t("you") if taker == viewer else StaffMapTurnBar.side_name(state, taker)
			return _t("%s taken by %s") % [_t(objective.display_name), who]
		&"gap":
			if event.get("new") == OperationVictory.CUT:
				return _t("The Suwałki–Kaunas link is cut")
			return _t("The Suwałki–Kaunas link is restored")
		&"corridor":
			if event.get("new") == OperationVictory.CLOSED:
				return _t("The Kaliningrad–Belarus link is established")
			return _t("The Kaliningrad–Belarus link is broken")
		&"corridor_counter":
			var count := int(event.get("new", 0))
			if count == 0:
				return _t("Kaliningrad–Belarus link broken - counter reset")
			return (
				_t("Kaliningrad–Belarus link held %d/%d rounds") % [count, def.closed_rounds_to_win]
			)
	return ""


## Journal line of an `objective_changed` event as `viewer` reads it: like `event_text` but with no
## bloc named (the journal's rule), "us" / "the enemy" instead.
static func journal_text(state: OperationalState, viewer: int, event: Dictionary) -> String:
	if state.definition == null or not concerns(state, viewer, event):
		return ""
	if event.get("kind") == &"holder":
		var objective := _objective(state, event.get("objective_id"))
		var taker := _t("us") if int(event.get("new", -1)) == viewer else _t("the enemy")
		return _t("%s taken by %s") % [_t(objective.display_name), taker]
	return event_text(state, viewer, event)


static func _objective(state: OperationalState, id: Variant) -> OperationObjective:
	if state.definition == null:
		return null
	for objective in state.definition.objectives:
		if objective.id == id:
			return objective
	return null


static func _status(holder: int, viewer: int) -> StringName:
	if holder < 0:
		return NONE
	return MINE if holder == viewer else THEIRS


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
