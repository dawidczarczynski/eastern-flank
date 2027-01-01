class_name StaffMapTimeLineModel
extends RefCounted
## What the time line of the staff map shows (TASK-346g): the day and hours of the turn, the turns
## around it, what is coming for the viewer, the weather and the level of the war. Pure; reads the
## OperationalState.

const STEPS := 8
## Turns shown before the current one.
const BEFORE := 2
## Words for the light and weather a battle is fought in (BattleMood).
const WEATHER := {
	&"storm": "Storm clouds", &"haze": "Haze", &"clear": "Clear", &"rain": "Rain", &"dusk": "Dusk"
}


## {title, current (1 … STEPS), first_turn, day_steps, weather, events ([{at, text}]), war_name,
## war_level, war_levels, enemy_turn} as `viewer` sees it.
static func build(state: OperationalState, viewer: int) -> Dictionary:
	var first := maxi(state.turn - BEFORE, 1)
	var days: Array[int] = []
	for step in range(1, STEPS + 1):
		if OperationalClock.is_day(first + step - 1):
			days.append(step)
	return {
		"title": title(state.turn, state.start_date),
		"first_turn": first,
		"current": state.turn - first + 1,
		"day_steps": days,
		"weather": _t(WEATHER.get(BattleMood.DEFAULT_NAME, "")),
		"events": _events(state, viewer, first),
		"war_name": StaffMapEscalation.level_name(state, state.escalation_level),
		"war_level": state.escalation_level + 1,  # the lowest level is a box of its own
		"war_levels": state.ladder.top() + 1,
		"enemy_turn": state.current_player != viewer,
	}


## Why the move can not be ended now (a rejection of EndOperationalTurnCommand); "" = it can.
static func end_turn_blocker(state: OperationalState) -> String:
	if not state.result.is_empty():
		return "operation_over"
	return EndOperationalTurnCommand.new().validate(state)


## "15 June, 06:00 to 18:00".
static func title(turn: int, start_date: String) -> String:
	var hours := OperationalClock.time_of_day(turn).split("–")
	var span := _t("%s to %s") % [hours[0], hours[1]]
	var date := OperationalClock.date(turn, start_date)
	return span if date == "" else "%s, %s" % [MenuContinuePage.day_text(date), span]


## Arrivals of the viewer's outside support and the last turn of the operation, when they fall
## inside the line. Two events on one turn share its mark.
static func _events(state: OperationalState, viewer: int, first: int) -> Array[Dictionary]:
	var by_turn := {}
	for support in state.support:
		if support.definition.side != viewer or not support.on_its_way():
			continue
		var turn := maxi(support.requested_turn + support.definition.delay_turns, state.turn)
		_add(by_turn, turn, _t(support.definition.display_name))
	if state.definition != null:
		_add(by_turn, state.definition.round_limit, _t("Last turn"))
	var turns := by_turn.keys()
	turns.sort()
	var out: Array[Dictionary] = []
	for turn: int in turns:
		var step := turn - first + 1
		if step >= 1 and step <= STEPS:
			out.append({"at": float(step), "text": ", ".join(by_turn[turn] as PackedStringArray)})
	return out


static func _add(by_turn: Dictionary, turn: int, words: String) -> void:
	var texts: PackedStringArray = by_turn.get(turn, PackedStringArray())
	texts.append(words)
	by_turn[turn] = texts


static func _t(key: String) -> String:
	return TranslationServer.translate(key) if key != "" else ""
