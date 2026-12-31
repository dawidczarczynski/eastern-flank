class_name DebugPlaces
extends RefCounted
## Debug only: free places near a unit for the screenshot hooks of the battle (tools/screenshot.gd).


## The first free point for `moved_id` on the smallest legal circle round `centre_id`, clockwise
## from the east.
static func free_point(state: GameState, centre_id: int, moved_id: int) -> Vector2:
	var centre := state.get_unit(centre_id)
	var moved := state.get_unit(moved_id)
	var away := state.min_distance(centre, moved) + 1.0
	for i in 24:
		var p := TacticalSpace.snap(centre.position + Vector2.from_angle(TAU * i / 24.0) * away)
		if Movement.stand_problem(state, moved, p) == "":
			return p
	return moved.position
