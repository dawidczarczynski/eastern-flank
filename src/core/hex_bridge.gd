class_name HexBridge
extends RefCounted
## Temporary bridge between the hex tiles the battle view (and part of the AI) still thinks in and
## the metre positions of the battle rules (TASK-208). The rules never use it; TASK-209 to TASK-212
## replace its callers and TASK-213 removes it. Pure and static.


## Tile under `unit`.
static func hex_of(state: GameState, unit: Unit) -> Vector2i:
	return state.map.hex_at(unit.position)


## Snapped centre of tile `c` in metres.
static func centre(state: GameState, c: Vector2i) -> Vector2:
	return TacticalSpace.snap(state.map.hex_centre(c))


## The living unit standing on tile `c` nearest its centre (ties: the lowest id); null when the tile
## is empty.
static func unit_at(state: GameState, c: Vector2i) -> Unit:
	var middle := centre(state, c)
	var best: Unit = null
	for unit in state.living_units():
		if hex_of(state, unit) != c:
			continue
		if best == null or (unit.position.distance_to(middle) < best.position.distance_to(middle)):
			best = unit
	return best


## Tiles whose centre `unit` can move to within `budget` cost units: Vector2i -> path cost, in
## (y, x) order. Each of them is a valid move target.
static func reachable(state: GameState, unit: Unit, budget: int) -> Dictionary:
	var result := {}
	if budget <= 0:
		return result
	var area := Movement.reachable(state, unit, budget)
	# No path is shorter than its cost on cost-1 ground.
	var reach := float(budget) / NavGrid.COST_PER_M
	var row_m := 1.5 * Hex.SIZE * state.map.metres_per_unit
	var rows := ceili(reach / row_m) + 1
	var columns := ceili(reach / TacticalSpace.TILE_PITCH_M) + 1
	var own := hex_of(state, unit)
	var circles := state.obstacle_circles(unit)
	for dr in range(-rows, rows + 1):
		@warning_ignore("integer_division")
		var skew := -dr / 2
		for dq in range(skew - columns - 1, skew + columns + 2):
			var c := own + Vector2i(dq, dr)
			var p := centre(state, c)
			if p == unit.position or not area.contains(p):
				continue
			if Movement.can_stand(state.map, circles, p):
				result[c] = area.cost_at(p)
	return result


## The tiles a metre polyline crosses, in order, without its first tile and without repeats in a
## row.
static func tiles_along(state: GameState, path: PackedVector2Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if path.is_empty():
		return result
	var last := state.map.hex_at(path[0])
	for i in range(1, path.size()):
		var steps := maxi(1, ceili(path[i - 1].distance_to(path[i]) / 25.0))
		for k in range(1, steps + 1):
			var c := state.map.hex_at(path[i - 1].lerp(path[i], float(k) / steps))
			if c != last:
				result.append(c)
				last = c
	return result


## Every tile whose centre the unit could hit from where it stands (AttackCommand.fire_problem is
## ""), its own tile excluded.
static func tiles_in_range(state: GameState, unit: Unit) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var own := hex_of(state, unit)
	for c in state.map.grid().coords():
		if c == own:
			continue
		var p := centre(state, c)
		if AttackCommand.fire_problem(state, unit.definition, unit.position, p) == "":
			result.append(c)
	return result
