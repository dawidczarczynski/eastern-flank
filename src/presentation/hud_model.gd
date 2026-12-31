class_name HudModel
extends RefCounted
## Pure HUD data derived from the game state (no scene access). Status strings are untranslated
## keys; the HUD translates them.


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


## The battle's turn limit (0 = none).
static func turn_limit_of(state: GameState) -> int:
	return state.objectives.turn_limit
