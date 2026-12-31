class_name EndDeploymentCommand
extends Command
## The player placing now is done (TASK-210): the next deploying player follows, or the phase ends
## and the first turn can be played.


func to_dict() -> Dictionary:
	return {"type": "deploy_end"}


## Codes in order: game_over, not_deploying, units_unplaced (the player placing now still has units
## to place).
func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	if not state.is_deploying():
		return "not_deploying"
	return "" if state.unplaced_units(state.deploying_player()).is_empty() else "units_unplaced"


func apply(state: GameState) -> Array[Dictionary]:
	var player: int = state.deploying.pop_front()
	return [
		{"type": &"deployment_ended", "player": player, "next": state.deploying_player()},
	]
