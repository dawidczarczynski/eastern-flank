class_name HudModel
extends RefCounted
## Pure HUD data derived from the game state (no scene access). Status strings are untranslated
## keys; the HUD translates them.

## Untranslated subtitle of the result banner for each GameState.end_reason, as
## [winner is the human, otherwise] (a draw counts as "otherwise").
const REASON_TEXTS := {
	&"eliminated": ["ENEMY ELIMINATED", "OUR FORCES ELIMINATED"],
	&"enemy_destroyed": ["ENEMY DESTROYED", "OUR FORCES DESTROYED"],
	&"objective_taken": ["OBJECTIVES TAKEN", "OBJECTIVES LOST"],
	&"turn_limit": ["TURN LIMIT REACHED", "TURN LIMIT REACHED"],
}


## Flags next to a player's name (TASK-130): their side's flag, then their faction's. One flag when
## both are the same picture (Russia), only the faction's when no side fields it, none for null.
static func flags_of(faction: FactionDefinition) -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	if faction == null:
		return result
	var side := SideDefinition.find_for_faction(faction.id)
	if side != null and side.flag != null:
		result.append(side.flag)
	var own := faction.flag
	if own != null and (result.is_empty() or result[0].resource_path != own.resource_path):
		result.append(own)
	return result


## "" while the game runs, otherwise "VICTORY" / "DEFEAT" from the human's point of view, or
## "DRAW" when the battle ended without a winner.
static func result_banner(state: GameState, human_player: int) -> String:
	if not state.is_over():
		return ""
	if state.winner == -1:
		return "DRAW"
	return "VICTORY" if state.winner == human_player else "DEFEAT"


## A turn with the battle's limit: "03", or "03 / 08" when there is one (the result caption).
static func turn_text(turn: int, turn_limit: int) -> String:
	if turn_limit > 0:
		return "%02d / %02d" % [turn, turn_limit]
	return "%02d" % turn


## The battle's turn limit (0 = none).
static func turn_limit_of(state: GameState) -> int:
	return state.objectives.turn_limit


## "" while the game runs, otherwise why it ended (untranslated key, REASON_TEXTS) from the
## human's point of view; "" for an unknown reason.
static func result_reason(state: GameState, human_player: int) -> String:
	if not state.is_over() or not REASON_TEXTS.has(state.end_reason):
		return ""
	var texts: Array = REASON_TEXTS[state.end_reason]
	return texts[0] if state.winner == human_player else texts[1]
