class_name TacticalLineOfSight
extends RefCounted
## Line of sight of direct fire on the continuous battle map (TASK-207, ADR 0029 decision 4):
## a straight ray between two metre points (GameState.has_line_of_sight). The hex LineOfSight is
## kept for its height rules and the comparison tests until TASK-213. Pure and static; no
## randomness.
##
## The sight line runs from ground(a) + eye_a_m to ground(b) + target_m (TacticalMap.ground_m_at,
## metres). It is sampled every SAMPLE_STEP_M; a sample blocks when the ground there plus the
## trees or buildings standing there (TacticalMap.obstacle_m_at, from the land cover) is above
## the sight line. Samples within ENDPOINT_CLEAR_M of either end and off the map never block (a
## unit at the edge of a wood or in a town sees out and is seen – LineOfSight's "the endpoints
## never block"). Units never block [ASSUMPTION, as LineOfSight]. The ray is always traced from the
## end with the lower (y, x), so swapping the ends (with their heights) gives the same answer.
##
## Smoke is circles (x, y, radius in metres): a ray that passes more than 1 cm inside a circle is
## blocked at any height (a tangent ray, e.g. along the edge of a smoke hex, passes), unless one
## end lies inside that circle (a unit standing in smoke still sees and is seen – the Smoke
## screen rule).
##
## Differences from LineOfSight at hex centres (documented in TASK-207): the ray tests the real
## straight path, so it can be blocked by a hex beside Hex.line that the path crosses (a corner)
## and, where ground steps between hexes, by the part of a line hex nearer the lower end (the hex
## rule tests one sight height per hex); smoke circles of radius 125 m cover the inscribed circle
## of a hex, so a ray clipping a smoke hex's corner is not blocked, and one through the middle of
## a smoke hex beside the hex line is.

## Spacing of the samples along the ray in metres: the land-cover raster of imported maps.
const SAMPLE_STEP_M := 16.0
## Samples this close to either end never block [ASSUMPTION]: the circumradius of a 250 m hex
## (TILE_PITCH_M / sqrt(3) = 144.34 m), so at a hex centre the observer's and the target's whole
## own hex is clear, as in LineOfSight.
const ENDPOINT_CLEAR_M := TacticalSpace.TILE_PITCH_M / Hex.SQRT3
## Tolerance of the clearance and smoke tests (positions are snapped to 1 cm).
const _EPSILON_M := 0.01


## True when nothing between `a` and `b` blocks the sight line from `eye_a_m` metres above the
## ground at `a` to `target_m` metres above the ground at `b`. `smoke_zones`: (x, y, radius)
## circles in metres (GameState.smoke_zones).
static func visible(
	map: TacticalMap,
	a: Vector2,
	b: Vector2,
	eye_a_m: float,
	target_m: float,
	smoke_zones: PackedVector3Array
) -> bool:
	if b.y < a.y or (b.y == a.y and b.x < a.x):
		return _trace(map, b, a, target_m, eye_a_m, smoke_zones)
	return _trace(map, a, b, eye_a_m, target_m, smoke_zones)


## `visible` from the canonical end `a` (lower y, then lower x).
static func _trace(
	map: TacticalMap,
	a: Vector2,
	b: Vector2,
	eye_a_m: float,
	target_m: float,
	smoke_zones: PackedVector3Array
) -> bool:
	if smoke_blocks(a, b, smoke_zones):
		return false
	if a.distance_to(b) <= 2.0 * (ENDPOINT_CLEAR_M + _EPSILON_M):
		return true
	var start := map.ground_m_at(a) + eye_a_m
	var end := map.ground_m_at(b) + target_m
	return blocker(map, a, b, start, end, 0.0) < 0.0


## Metres from `a` (the canonical end: lower y, then lower x) of a sample that blocks the ray to `b`
## whose sight line runs from height `start` to `end` (metres); -1 when none does. Smoke is not
## looked at. The samples are tried outwards from the one nearest `first_m` metres from `a`: the
## answer blocked / clear does not depend on it, but a good guess (where a ray beside this one was
## blocked, SightLines) finds a blocker at once.
static func blocker(
	map: TacticalMap, a: Vector2, b: Vector2, start: float, end: float, first_m: float
) -> float:
	var length := a.distance_to(b)
	var clear := ENDPOINT_CLEAR_M + _EPSILON_M
	if length <= 2.0 * clear:
		return -1.0
	var bounds := map.sight_bounds()
	var n := ceili(length / SAMPLE_STEP_M)
	var up := clampi(roundi(first_m / length * n), 1, n - 1)
	var down := up - 1
	var upwards := true
	while up < n or down > 0:
		var k := up
		if down <= 0 or (upwards and up < n):
			up += 1
		else:
			k = down
			down -= 1
		upwards = not upwards
		var t := float(k) / n
		var along := t * length
		if along <= clear or length - along <= clear:
			continue
		var p := a.lerp(b, t)
		var sight := lerpf(start, end, t)
		if bounds != null:
			var x := (p.x / bounds.metres_per_unit - bounds.origin.x) / bounds.cell_size
			var z := (p.y / bounds.metres_per_unit - bounds.origin.y) / bounds.cell_size
			var i := clampi(floori(x + 0.5), 0, bounds.columns - 1)
			var j := clampi(floori(z + 0.5), 0, bounds.rows - 1)
			var cell := j * bounds.columns + i
			if bounds.cell_top[cell] <= sight:
				continue
			if bounds.cell_bottom[cell] > sight:
				return along
			var block := (j >> SightBounds.BLOCK_SHIFT) * bounds.block_columns
			block += i >> SightBounds.BLOCK_SHIFT
			var obstacle := bounds.obstacle_m[bounds.cells[cell]]
			if bounds.high[block] + obstacle <= sight:
				continue
			if bounds.cell_top[cell] == INF and bounds.learn(i, j, block):
				if bounds.cell_top[cell] <= sight:
					continue
				if bounds.cell_bottom[cell] > sight:
					return along
			if bounds.is_inner(block):  # on the map: top_m_at without its look-ups
				var ground := bounds.ground_at(p.x / map.metres_per_unit, p.y / map.metres_per_unit)
				if ground + obstacle > sight:
					return along
				continue
		if map.top_m_at(p) > sight:
			return along
	return -1.0


## Smoke hexes ({coord, owner}, the form LineOfSight takes) as smoke circles, to compare the two
## rules (removed with the tactical hex code in TASK-213): the hex centre and the Smoke
## order's radius_m (data/orders/smoke.tres).
static func smoke_circles(map: TacticalMap, smoke_hexes: Array[Dictionary]) -> PackedVector3Array:
	var result := PackedVector3Array()
	var radius := float(OrderRules.definition(OrderRules.SMOKE).radius_m)
	for s in smoke_hexes:
		var centre := map.hex_centre(s["coord"])
		result.append(Vector3(centre.x, centre.y, radius))
	return result


## Whether the segment a-b passes inside a circle that contains neither end; "inside" = more than
## _EPSILON_M within the rim, so float noise never decides a tangent ray.
static func smoke_blocks(a: Vector2, b: Vector2, zones: PackedVector3Array) -> bool:
	for z in zones:
		var centre := Vector2(z.x, z.y)
		var radius := z.z - _EPSILON_M
		if a.distance_to(centre) < radius or b.distance_to(centre) < radius:
			continue
		if Geometry2D.get_closest_point_to_segment(centre, a, b).distance_to(centre) < radius:
			return true
	return false
