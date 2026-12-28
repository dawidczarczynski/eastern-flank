class_name Deployment
extends RefCounted
## Places units at the start of a battle (TASK-208, ADR 0029 decision 5): an area plus a spacing
## instead of tiles; and the rules of the deployment phase in which a player moves them by hand
## (TASK-210: problem, check). Pure and deterministic, no randomness.

## Ground this far around a position must be passable: a little more than the distance from a point
## to the centre of its navigation cell, so a deployed unit never stands on a closed cell.
const _GROUND_CLEAR_M := 8.0
const _CLEAR_DIRECTIONS := 8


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


## The free point nearest `anchor` on the square lattice of `spacing_m` around it (ties: lowest y,
## then x) that is deployable ground; null when the map has none. The lattice keeps `spacing_m`
## between the points of one anchor; `taken` keeps it to everything else.
static func nearest_free(
	map: TacticalMap, anchor: Vector2, taken: Array[Vector2], spacing_m: float
) -> Variant:
	# A ring's points lie between ring x spacing and that times sqrt(2) away, so the best point so
	# far wins once the next ring starts beyond it.
	var last_ring := ceili(maxf(map.size_m.x, map.size_m.y) / spacing_m)
	var best: Variant = null
	var best_key: Array = []
	for ring in range(1, last_ring + 1):
		if best != null and ring * spacing_m > best_key[0]:
			break
		for y in range(-ring, ring + 1):
			var step := 1 if absi(y) == ring else 2 * ring
			for x in range(-ring, ring + 1, step):
				var p := TacticalSpace.snap(anchor + Vector2(x, y) * spacing_m)
				var key := [snappedf(Vector2(x, y).length() * spacing_m, 0.001), y, x]
				if best != null and not key < best_key:
					continue
				if is_free(p, taken, spacing_m) and is_ground(map, p):
					best = p
					best_key = key
	return best


## Why `unit` may not be deployed at `p` in the running deployment phase, "" when it may. Codes in
## order: outside_area, off_map, blocked_ground (impassable, or too near impassable ground),
## too_close (inside another unit's circle, GameState.min_distance). Turning on the spot is always
## allowed.
static func problem(state: GameState, unit: Unit, p: Vector2) -> String:
	return check(state, unit, p)["problem"]


## `problem` with what a player needs to read it: {"problem", "position" (`p` snapped),
## "distance_m", "needed_m", "unit_id"}. outside_area: metres to the area's edge; too_close: metres
## to the unit `unit_id` (the one that overlaps most) and the metres that are needed. Else 0, 0, -1.
static func check(state: GameState, unit: Unit, p: Vector2) -> Dictionary:
	var to := TacticalSpace.snap(p)
	var result := {"problem": "", "position": to, "distance_m": 0.0, "needed_m": 0.0, "unit_id": -1}
	if to == unit.position:
		return result
	var area: DeploymentArea = state.deployment_areas.get(unit.owner_id)
	if area == null or not area.contains(to):
		result["problem"] = "outside_area"
		result["distance_m"] = area.outside_m(to) if area != null else INF
	elif not state.map.in_bounds(to):
		result["problem"] = "off_map"
	elif (
		not is_ground(state.map, to) or not Movement.can_stand(state.map, PackedVector3Array(), to)
	):
		result["problem"] = "blocked_ground"
	else:
		var worst := 0.0
		for other in state.living_units():
			var circle := Vector3(other.position.x, other.position.y, 0.0)
			circle.z = state.min_distance(unit, other)
			var overlap := circle.z - to.distance_to(other.position)
			if other.id == unit.id or overlap <= worst or not Movement.inside(circle, to):
				continue
			worst = overlap
			result["problem"] = "too_close"
			result["distance_m"] = to.distance_to(other.position)
			result["needed_m"] = circle.z
			result["unit_id"] = other.id
	return result
