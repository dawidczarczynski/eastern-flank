class_name EndDeploymentCommand
extends Command
## The player placing now is done (TASK-210): the next deploying player follows, or the phase ends
## and the first turn can be played.


func to_dict() -> Dictionary:
	return {"type": "deploy_end"}


func validate(state: GameState) -> String:
	if state.is_over():
		return "game_over"
	return "" if state.is_deploying() else "not_deploying"


func apply(state: GameState) -> Array[Dictionary]:
	var player: int = state.deploying.pop_front()
	return [
		{"type": &"deployment_ended", "player": player, "next": state.deploying_player()},
	]
