class_name BattleSummaryModel
extends RefCounted
## What the result screen of a finished battle shows (TASK-346f): the outcome and why, both sides'
## units with those lost, strength left and strength lost in each turn. Own side first. Pure; the
## strength numbers come from BattleLosses, which adds up to BattleResult. The battle is over, so
## the enemy's true losses are shown.

const OUTCOMES := {"VICTORY": "Victory", "DEFEAT": "Defeat", "DRAW": "Draw"}
## GameState.end_reason -> [the human won, the human lost]; %d = the turn it ended.
const REASONS := {
	&"eliminated":
	["Every enemy unit was destroyed by turn %d.", "All your units were destroyed by turn %d."],
	&"enemy_destroyed":
	["The enemy lost too many units on turn %d.", "You lost too many units on turn %d."],
	&"objective_taken": ["You took the goals on turn %d.", "The enemy took the goals on turn %d."],
	&"turn_limit": ["Time ran out on turn %d and you held the goals.", "Time ran out on turn %d."],
}
const DRAW_REASON := "Time ran out on turn %d with no winner."
## A turn limit decided by the number of goals (HOLD_MOST): [the human won, the human lost].
const MOST_REASONS := [
	"Time ran out on turn %d and you held more goals.",
	"Time ran out on turn %d and the enemy held more goals.",
]
const HELD := "Holds the field"
const RETREATS := "Retreats"
## Turns the chart has room for in a battle without a limit.
const WINDOW := 12


## {"outcome" (translation key), "reason" (translated), "note" (translated, "" = none), "sides"
## [own, enemy], "turns" (played), "slots" (places of the chart)}. A side is {"nato", "name",
## "types" [{"type", "total", "left"}] in unit order, "units_total", "units_left",
## "strength_start", "strength_left", "lost" (PackedInt32Array per turn), "fate" (key, "" = none)}.
## `result`: BattleResult.from_battle of a campaign battle, else null. `fire_start`: the fire
## support missions the viewer began with.
static func build(
	state: GameState,
	losses: BattleLosses,
	viewer: int,
	setup: BattleSetup = null,
	result: BattleResult = null,
	fire_start := 0
) -> Dictionary:
	var enemy := 1 - viewer
	var turns := maxi(state.turn, losses.turns())
	var limit := state.objectives.turn_limit
	return {
		"outcome": OUTCOMES.get(HudModel.result_banner(state, viewer), "Draw"),
		"reason": _reason(state, viewer),
		"note": FireSupportModel.report_text(state, viewer, fire_start),
		"sides":
		[_side(state, losses, viewer, setup, result), _side(state, losses, enemy, setup, result)],
		"turns": turns,
		"slots": maxi(turns, limit if limit > 0 else WINDOW),
	}


static func _reason(state: GameState, viewer: int) -> String:
	if not REASONS.has(state.end_reason):
		return ""
	var key: String = DRAW_REASON
	if state.winner >= 0:
		var at := 0 if state.winner == viewer else 1
		key = REASONS[state.end_reason][at]
		var most := state.objectives.conditions.any(
			func(c: VictoryCondition) -> bool: return c.kind == VictoryCondition.Kind.HOLD_MOST
		)
		if most and state.end_reason == BattleRules.REASON_TURN_LIMIT:
			key = MOST_REASONS[at]
	return String(TranslationServer.translate(key)) % state.turn


static func _side(
	state: GameState, losses: BattleLosses, player: int, setup: BattleSetup, result: BattleResult
) -> Dictionary:
	var types := {}  # type -> {"type", "total", "left"}
	var total := 0
	var left := 0
	var ids := state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = state.units[id]
		if unit.owner_id != player:
			continue
		var type := unit.definition.id
		if not types.has(type):
			types[type] = {"type": type, "total": 0, "left": 0}
		var alive := 1 if unit.is_alive() else 0
		types[type]["total"] += 1
		types[type]["left"] += alive
		total += 1
		left += alive
	var fate := ""
	if result != null and result.retreat == player:
		fate = RETREATS
	elif result != null and result.field_holder == player:
		fate = HELD
	return {
		"nato": BattleKnowledge.is_nato(state, player),
		"name": _name(state, player, setup),
		"types": types.values(),
		"units_total": total,
		"units_left": left,
		"strength_start": losses.strength_start(player),
		"strength_left": losses.strength_left(player),
		"lost": losses.per_turn(player),
		"fate": fate,
	}


## The formation's name in a campaign battle, else the faction's.
static func _name(state: GameState, player: int, setup: BattleSetup) -> String:
	if BattleBriefing.has_mission(setup, player):
		var formation: String = setup.missions[player].formation_name
		if formation != "":
			return TranslationServer.translate(formation)
	return TranslationServer.translate(UiPalette.faction_name(state, player))
