class_name Deployment
extends RefCounted
## Places units at the start of a battle (TASK-208, ADR 0029 decision 5): an area plus a spacing
## instead of tiles; and the rules of the deployment phase in which a player moves them by hand
## (TASK-210: problem, check). Pure and deterministic, no randomness.

## Ground this far around a position must be passable: a little more than the distance from a point
## to the centre of its navigation cell, so a deployed unit never stands on a closed cell.
const _GROUND_CLEAR_M := 8.0
const _CLEAR_DIRECTIONS := 8
## Lattice step of nearest_on_lattice.
const _SEARCH_STEP_M := 10.0
## How far nearest_valid looks: a whole brigade fits well within it; the area may be half the map.
const _SEARCH_REACH_M := 1500.0


## Whether a unit may be deployed at `p`: passable ground there and _GROUND_CLEAR_M around it.
static func is_ground(map: TacticalMap, p: Vector2) -> bool:
	if not map.passable_at(p):
		return false
	for i in _CLEAR_DIRECTIONS:
		var q := p + Vector2.from_angle(TAU * i / _CLEAR_DIRECTIONS) * _GROUND_CLEAR_M
		if not map.passable_at(q):
			return false
	return true


## Whether `p` keeps at least `spacing_m` (1 cm of snapping allowed) from every point of `taken`.
static func is_free(p: Vector2, taken: Array[Vector2], spacing_m: float) -> bool:
	for other in taken:
		if p.distance_to(other) < spacing_m - 0.01:
			return false
	return true


## The first of `points` that keeps `spacing_m` from every point of `taken`; null when none does.
static func first_free(points: Array[Vector2], taken: Array[Vector2], spacing_m: float) -> Variant:
	for p in points:
		if is_free(p, taken, spacing_m):
			return p
	return null


## The point nearest `anchor` on the lattice of _SEARCH_STEP_M around it (`anchor` first; ties:
## lowest y, then x), at most `reach` metres to either side, for which `fits` (Callable(Vector2) ->
## bool) holds; null when there is none.
static func nearest_on_lattice(anchor: Vector2, reach: float, fits: Callable) -> Variant:
	var start := TacticalSpace.snap(anchor)
	if fits.call(start):
		return start
	# A ring's points lie between ring x the step and that times sqrt(2) away, so the best point so
	# far wins once the next ring starts beyond it.
	var best: Variant = null
	var best_key: Array = []
	for ring in range(1, ceili(reach / _SEARCH_STEP_M) + 1):
		if best != null and ring * _SEARCH_STEP_M > best_key[0]:
			break
		for y in range(-ring, ring + 1):
			var step := 1 if absi(y) == ring else 2 * ring
			for x in range(-ring, ring + 1, step):
				var key := [snappedf(Vector2(x, y).length() * _SEARCH_STEP_M, 0.001), y, x]
				if best != null and not key < best_key:
					continue
				var p := TacticalSpace.snap(anchor + Vector2(x, y) * _SEARCH_STEP_M)
				if fits.call(p):
					best = p
					best_key = key
	return best


## Why `unit` may not be deployed at `p` in the running deployment phase, "" when it may. Codes in
## order: outside_area, off_map, blocked_ground (impassable, or too near impassable ground), in a
## vehicle-level battle water, buildings or trees (PlacementRules), too_close (inside the circle of
## another placed unit, GameState.min_distance). Turning a placed unit on the spot is always
## allowed.
static func problem(state: GameState, unit: Unit, p: Vector2) -> String:
	return check(state, unit, p)["problem"]


## `problem` with what a player needs to read it: {"problem", "position" (`p` snapped),
## "distance_m", "needed_m", "unit_id"}. outside_area: metres to the area's edge; too_close: metres
## to the unit `unit_id` (the one that overlaps most) and the metres that are needed. Else 0, 0, -1.
static func check(state: GameState, unit: Unit, p: Vector2) -> Dictionary:
	var to := TacticalSpace.snap(p)
	var result := {"problem": "", "position": to, "distance_m": 0.0, "needed_m": 0.0, "unit_id": -1}
	if to == unit.position and state.is_placed(unit.id):
		return result
	result["problem"] = ground_problem(state, unit, to)
	if result["problem"] == "outside_area":
		var area: DeploymentArea = state.deployment_areas.get(unit.owner_id)
		result["distance_m"] = area.outside_m(to) if area != null else INF
	elif result["problem"] == "":
		var worst := 0.0
		for other in state.living_units():
			var circle := Vector3(other.position.x, other.position.y, 0.0)
			circle.z = state.min_distance(unit, other)
			var overlap := circle.z - to.distance_to(other.position)
			if other.id == unit.id or not state.is_placed(other.id):
				continue
			if overlap <= worst or not Movement.inside(circle, to):
				continue
			worst = overlap
			result["problem"] = "too_close"
			result["distance_m"] = to.distance_to(other.position)
			result["needed_m"] = circle.z
			result["unit_id"] = other.id
	return result


## The part of `problem` that asks for the area and the ground, without the other units.
static func ground_problem(state: GameState, unit: Unit, p: Vector2) -> String:
	var area: DeploymentArea = state.deployment_areas.get(unit.owner_id)
	if area == null or not area.contains(p):
		return "outside_area"
	if not state.map.in_bounds(p):
		return "off_map"
	if not is_ground(state.map, p) or not Movement.can_stand(state.map, PackedVector3Array(), p):
		return "blocked_ground"
	return _obstacle(state, unit, p)


## Whether `unit` may be deployed at `p` outside `circles` (x, y, distance kept from a unit): the
## rules of `check`, cheapest first.
static func fits(state: GameState, unit: Unit, p: Vector2, circles: PackedVector3Array) -> bool:
	for circle in circles:
		if circle.z > p.distance_to(Vector2(circle.x, circle.y)) and Movement.inside(circle, p):
			return false
	return ground_problem(state, unit, p) == ""


## The point nearest `anchor` (nearest_on_lattice) where `unit`, not placed yet, may be deployed:
## `problem` is "" there. Null when its player's area has none within _SEARCH_REACH_M. Same rules as
## `check`, with the placed units gathered once.
static func nearest_valid(state: GameState, unit: Unit, anchor: Vector2) -> Variant:
	var area: DeploymentArea = state.deployment_areas.get(unit.owner_id)
	if area == null:
		return null
	var circles := PackedVector3Array()
	for other in state.living_units():
		if other.id != unit.id and state.is_placed(other.id):
			var at := other.position
			circles.append(Vector3(at.x, at.y, float(state.min_distance(unit, other))))
	var may := func(p: Vector2) -> bool: return fits(state, unit, p, circles)
	return nearest_on_lattice(anchor, minf(area.reach_from(anchor), _SEARCH_REACH_M), may)


## What stands in the way of `unit` at `p` in a vehicle-level battle (StandingGround), else "".
static func _obstacle(state: GameState, unit: Unit, p: Vector2) -> String:
	if not state.vehicle_level:
		return ""
	var clearance := PlacementRules.clearance_m(unit.definition)
	return PlacementRules.ground_blocker(state.map, p, clearance)
