class_name StaffMapEndModel
extends RefCounted
## Texts of the end-of-operation notice (TASK-107b): headline for the viewer's side, the ending
## reason, the points table and the round count. Pure functions of the state and the
## `operation_ended` event (the `score` payload, recomputed from the state for a resumed record).

const HEADLINE_VICTORY := "Victory"
const HEADLINE_DEFEAT := "Defeat"
const HEADLINE_DRAW := "Draw"
const HEADLINE_NOBODY := "Nobody wins"
const REASONS := {
	&"corridor_closed": "Russia held the Kaliningrad–Belarus link long enough. The operation ends.",
	&"round_limit": "The round limit was reached. The operation is scored.",
	&"nuclear_use": "%s used a nuclear weapon. The operation ends.",
}
const ANNIHILATION_WON := "Enemy forces destroyed. The operation ends."
const ANNIHILATION_LOST := "Your forces were destroyed. The operation ends."
const ANNIHILATION_BOTH := "Both sides were destroyed. The operation ends."
const GENERIC_REASON := "The operation has ended."


## Victory / Defeat / Draw / Nobody wins for `viewer`. A -1 winner is a draw, except after
## `nuclear_use`, where it is a defeat for the side that used the weapon (the human playing it) and
## "Nobody wins" for the other one.
static func headline(_state: OperationalState, event: Dictionary, viewer: int) -> String:
	var winner: int = event.get("winner", -1)
	if winner >= 0:
		return _t(HEADLINE_VICTORY if winner == viewer else HEADLINE_DEFEAT)
	if event.get("reason") == &"nuclear_use":
		return _t(HEADLINE_DEFEAT if int(event.get("by", -1)) == viewer else HEADLINE_NOBODY)
	return _t(HEADLINE_DRAW)


static func reason_line(state: OperationalState, event: Dictionary, viewer := 0) -> String:
	var reason: StringName = event.get("reason", &"")
	if reason == &"annihilation":
		var winner: int = event.get("winner", -1)
		if winner < 0:
			return _t(ANNIHILATION_BOTH)
		return _t(ANNIHILATION_WON if winner == viewer else ANNIHILATION_LOST)
	if not REASONS.has(reason):
		return _t(GENERIC_REASON)
	var text := _t(REASONS[reason])
	if reason == &"nuclear_use":
		return text % StaffMapFormations.side_name(state, int(event.get("by", 0)))
	return text


## The second line: "Nobody wins." after a nuclear attack, else what the war was: turns, battles
## and the viewer's brigades lost (counted from the journal).
static func detail_line(state: OperationalState, event: Dictionary, viewer := 0) -> String:
	if event.get("reason") == &"nuclear_use":
		return _t("Nobody wins.")
	var battles := 0
	var won := 0
	var lost := 0
	for entry in state.journal.entries_for(viewer):
		if entry.kind == &"battle_resolved":
			battles += 1
			won += 1 if int(entry.args.get("winner", -1)) == viewer else 0
		elif _lost_brigade(entry, viewer):
			lost += 1
	var left := state.formations.filter(
		func(f: Formation) -> bool: return f.owner_id == viewer and f.strength() > 0
	)
	return (
		_t("Turns: %d. Battles: %d, won: %d. Your brigades lost: %d of %d.")
		% [rounds_played(state, event), battles, won, lost, left.size() + lost]
	)


## Whether `entry` tells of a formation of `viewer` destroyed: in a battle, or by a strike of the
## other side (which the journal keeps within the entry of the strike).
static func _lost_brigade(entry: OperationalJournal.Entry, viewer: int) -> bool:
	if entry.kind == &"formation_destroyed":
		return int(entry.args.get("player", -1)) == viewer
	return (
		entry.kind == &"strike"
		and entry.actor != viewer
		and entry.args.get("target_destroyed", false)
		and entry.args.has("formation_id")
	)


## The operation ends at a round boundary after `turn` was raised, except by a nuclear attack or
## an annihilation (both end mid-round).
static func rounds_played(state: OperationalState, event: Dictionary) -> int:
	var reason: StringName = event.get("reason", &"")
	if reason == &"nuclear_use" or reason == &"annihilation":
		return state.turn
	return maxi(state.turn - 1, 0)


## The score payload of the event, or the score recomputed from the state (a resumed record).
static func scores(state: OperationalState, event: Dictionary) -> Dictionary:
	var payload: Dictionary = event.get("score", {})
	if not payload.is_empty() or state.definition == null:
		return payload
	return OperationVictory.score(state, state.definition)


## Table rows [label, the viewer's points, the enemy's points] (strings, "" for none): the names of
## the sides, one row per goal that brought points, what raising the war cost and the sum. Empty
## without a score.
static func table_rows(
	state: OperationalState, event: Dictionary, viewer := 0
) -> Array[PackedStringArray]:
	var payload := scores(state, event)
	var rows: Array[PackedStringArray] = []
	if payload.is_empty():
		return rows
	var order: Array[int] = [viewer, 1 - viewer]
	rows.append(PackedStringArray(["", _t("You"), StaffMapFormations.side_name(state, 1 - viewer)]))
	var ids: Array[StringName] = []
	for side in order:
		for line in payload[side]["lines"]:
			if not ids.has(line["id"]):
				ids.append(line["id"])
	for id in ids:
		var row := PackedStringArray([_line_label(state, id)])
		for side in order:
			var points := ""
			for line in payload[side]["lines"]:
				if line["id"] == id:
					points = str(int(line["points"]))
			row.append(points)
		rows.append(row)
	var cost := PackedStringArray([_t("Raising the war")])
	var sum := PackedStringArray([_t("Points")])
	for side in order:
		var penalty := int(payload[side]["escalation_penalty"])
		cost.append(_signed(penalty) if penalty != 0 else "")
		sum.append(_signed(int(payload[side]["total"])))
	rows.append(cost)
	rows.append(sum)
	return rows


static func _line_label(state: OperationalState, id: StringName) -> String:
	if id == &"gap_open":
		return _t("Road to Kaunas open")
	if id == &"corridor":
		return _t("Road to Belarus open")
	if state.definition != null:
		for objective in state.definition.objectives:
			if objective.id == id:
				return _t(objective.display_name)
	return String(id)


## With a real minus sign.
static func _signed(value: int) -> String:
	return str(value) if value >= 0 else "−%d" % -value


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
