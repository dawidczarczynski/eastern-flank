class_name HudModel
extends RefCounted
## Pure HUD data derived from the game state (no scene access). Status strings are untranslated
## keys; the HUD translates them.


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
