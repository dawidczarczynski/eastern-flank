class_name BattleTimeLineModel
extends RefCounted
## What the time line of the battle shows (TASK-346d): the turn and its limit, whose turn it is, the
## owners of the goals and what is coming. Pure; the rules know two coming events, the last turn and
## the player's own smoke clearing.

## Turns shown in a battle without a limit, and in one whose limit is longer.
const WINDOW := 12
const BEFORE := 2


## Everything HudTimeLine needs, for the turn and player being shown (the state may be ahead while
## events are played): {"title", "steps", "current", "events", "goals", "left_text", "right_text",
## "enemy_turn"}. `deploying` = the units are still being placed.
static func build(
	state: GameState, viewer: int, turn: int, player: int, deploying := false
) -> Dictionary:
	var limit := state.objectives.turn_limit
	var first := 1
	var steps := WINDOW
	if limit > 0 and limit <= WINDOW:
		steps = limit
	elif turn > BEFORE:
		first = turn - BEFORE
	var enemy := player != viewer and not deploying
	return {
		"title": _title(state, turn, player, enemy, deploying),
		"steps": steps,
		"current": clampi(turn - first + 1, 1, steps),
		"events": _events(state, viewer, turn, first, steps),
		"goals": goals(state),
		"left_text": _side_name(state, true),
		"right_text": _side_name(state, false),
		"enemy_turn": enemy,
	}


static func _title(
	state: GameState, turn: int, player: int, enemy: bool, deploying: bool
) -> String:
	if deploying:
		return _t("Deployment, before turn %d") % turn
	if enemy:
		return _t("Turn %d, %s is moving") % [turn, _t(UiPalette.faction_name(state, player))]
	var limit := state.objectives.turn_limit
	return _t("Turn %d of %d") % [turn, limit] if limit > 0 else _t("Turn %d") % turn


## The owner of each goal, in the order of the objectives.
static func goals(state: GameState) -> Array[HudTimeLine.Goal]:
	var out: Array[HudTimeLine.Goal] = []
	for i in state.objectives.points.size():
		var owner := state.objective_owners[i] if i < state.objective_owners.size() else -1
		if owner < 0:
			out.append(HudTimeLine.Goal.NONE)
		elif BattleKnowledge.is_nato(state, owner):
			out.append(HudTimeLine.Goal.NATO)
		else:
			out.append(HudTimeLine.Goal.RUSSIA)
	return out


static func _events(
	state: GameState, viewer: int, turn: int, first: int, steps: int
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var own_smoke := state.smoke.any(func(s: Dictionary) -> bool: return s["owner"] == viewer)
	var limit := state.objectives.turn_limit
	if own_smoke and (limit == 0 or turn + 1 <= limit):
		events.append({"at": float(turn + 1 - first + 1), "text": _t("Smoke clears")})
	if limit > 0:
		var last := {"at": float(limit - first + 1), "text": _t("Last turn")}
		if not events.is_empty() and events[0]["at"] == last["at"]:
			events[0]["text"] = "%s, %s" % [last["text"], events[0]["text"]]
		else:
			events.append(last)
	return events.filter(
		func(e: Dictionary) -> bool: return e["at"] >= 1.0 and e["at"] <= float(steps)
	)


static func _side_name(state: GameState, nato: bool) -> String:
	for player in state.player_count:
		if BattleKnowledge.is_nato(state, player) == nato:
			return _t(UiPalette.faction_name(state, player))
	return ""


static func _t(key: String) -> String:
	return TranslationServer.translate(key)
