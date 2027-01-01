class_name DeploymentArea
extends RefCounted
## Where one side may place its units before the battle (TASK-210, TASK-354): a convex shape grown
## by `margin_m`. For the deployment phase (`of_player`) it is the side's part of the map, from the
## map edge to a straight front line. Pure geometry in TacticalSpace metres; whether the ground is
## passable and free is Deployment's question.

## Corners in order around it; one point for a single place, two for places in a line.
var hull := PackedVector2Array()
var margin_m := 0.0


func _init(p_hull := PackedVector2Array(), p_margin_m := 0.0) -> void:
	hull = p_hull
	margin_m = p_margin_m


## The area of `player` in `state`, from where the living units stand now: the whole map on its side
## of a straight front line (one per enemy side), so it reaches the map edge behind the units.
## The line lies MovementRules.deployment_margin_m before the foremost unit, less where the enemy is
## near: two areas never come closer than two units of the sides may stand, so nobody can place a
## unit next to the enemy, and no refusal hints at one. Null when the player has no unit or the
## sides already stand that close.
static func of_player(state: GameState, player: int) -> DeploymentArea:
	var own_units := state.units_of(player)
	if own_units.is_empty():
		return null
	var own_hull := hull_of(_places_of(own_units))
	var bounds := state.map.bounds_m
	var ring := PackedVector2Array(
		[
			bounds.position,
			Vector2(bounds.end.x, bounds.position.y),
			bounds.end,
			Vector2(bounds.position.x, bounds.end.y),
		]
	)
	for other in state.player_count:
		var enemies := state.units_of(other)
		if other == player or enemies.is_empty():
			continue
		var clearance := 0
		for unit in enemies:
			for mine in own_units:
				clearance = maxi(clearance, state.min_distance(mine, unit))
		var wanted := float(MovementRules.shipped().deployment_margin_m)
		var front := _front(own_hull, hull_of(_places_of(enemies)), 2.0 * wanted + clearance)
		var room: float = front["gap"] - clearance
		if room <= 0.0:
			return null
		var normal: Vector2 = front["normal"]
		var line := _support(own_hull, normal) + minf(wanted, room / 2.0)
		ring = _cut(ring, normal, line)
	return DeploymentArea.new(ring, 0.0)


static func _places_of(units: Array[Unit]) -> PackedVector2Array:
	var result := PackedVector2Array()
	for unit in units:
		result.append(unit.position)
	return result


## Which way the front line between two hulls faces: {"normal" (own -> enemy), "gap" (metres between
## the hulls along it)}. Along a map axis when that leaves `enough` metres (the wider of the two):
## the area is a plain strip; else along the shortest way between the hulls. Both sides get the same
## line direction.
static func _front(own: PackedVector2Array, enemy: PackedVector2Array, enough: float) -> Dictionary:
	var best := {"normal": Vector2.ZERO, "gap": 0.0}
	for normal: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var gap := -_support(enemy, -normal) - _support(own, normal)
		if gap > best["gap"]:
			best = {"normal": normal, "gap": gap}
	if best["gap"] >= enough:
		return best
	var pair := _closest_pair(own, enemy)
	return {"normal": pair[0].direction_to(pair[1]), "gap": hull_distance(own, enemy)}


## How far `points` reach along `normal`.
static func _support(points: PackedVector2Array, normal: Vector2) -> float:
	var result := -INF
	for p in points:
		result = maxf(result, p.dot(normal))
	return result


## The part of the convex `ring` with p.dot(normal) <= limit (same winding).
static func _cut(ring: PackedVector2Array, normal: Vector2, limit: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i + 1) % ring.size()]
		var over_a := a.dot(normal) - limit
		var over_b := b.dot(normal) - limit
		if over_a <= 0.0:
			result.append(a)
		if (over_a < 0.0 and over_b > 0.0) or (over_a > 0.0 and over_b < 0.0):
			result.append(a.lerp(b, over_a / (over_a - over_b)))
	return result


## Whether `p` lies in the area (1 cm of snapping allowed at the edge).
func contains(p: Vector2) -> bool:
	return _covers(hull, p) or outside_m(p) <= 1.0 / TacticalSpace.SNAP_PER_METRE


## Metres from `p` to the edge of the area, 0 inside.
func outside_m(p: Vector2) -> float:
	return maxf(0.0, hull_distance(PackedVector2Array([p]), hull) - margin_m)


## Metres from `p` to the edge, positive inside, negative outside (for drawing the area).
func edge_distance(p: Vector2) -> float:
	# Inside a convex ring the nearest line of an edge is the nearest edge (one pass: the area's mesh
	# asks for some 15,000 points).
	var n := hull.size()
	if n > 2:
		var inside := INF
		for i in n:
			var from := hull[i]
			var along := hull[(i + 1) % n] - from
			inside = minf(inside, along.cross(p - from) / along.length())
		if inside >= 0.0:
			return margin_m + inside
	return margin_m - hull_distance(PackedVector2Array([p]), hull)


## Metres from `p` within which the whole area lies.
func reach_from(p: Vector2) -> float:
	var reach := 0.0
	for corner in hull:
		reach = maxf(reach, p.distance_to(corner) + margin_m)
	return reach


## The point of the area nearest `p`: `p` itself inside, else the point of the edge.
func closest(p: Vector2) -> Vector2:
	if contains(p):
		return p
	var on_hull := _closest_on(hull, p)
	return TacticalSpace.snap(on_hull + (p - on_hull).normalized() * margin_m)


## The edge as a closed ring of points (the first is not repeated), corners rounded with a point
## every `arc_step` radians (the hull itself without a margin).
func outline(arc_step := PI / 12.0) -> PackedVector2Array:
	if margin_m <= 0.0:
		return hull
	var result := PackedVector2Array()
	var n := hull.size()
	for i in n:
		var from := 0.0
		var sweep := TAU
		if n > 1:
			# The outer normals of the edges before and after the corner (hull_of's winding).
			var before := (hull[i] - hull[posmod(i - 1, n)]).angle() - PI / 2.0
			var after := (hull[(i + 1) % n] - hull[i]).angle() - PI / 2.0
			from = before
			sweep = fposmod(after - before, TAU)
		var steps := maxi(1, ceili(sweep / arc_step))
		for k in steps + (1 if n > 1 else 0):
			result.append(hull[i] + Vector2.from_angle(from + sweep * k / steps) * margin_m)
	return result


## Convex hull of `points` without repeats, wound so that the outer normal of an edge is its
## direction turned by -90 degrees.
static func hull_of(points: PackedVector2Array) -> PackedVector2Array:
	var sorted: Array[Vector2] = []
	for p in points:
		if not sorted.has(p):
			sorted.append(p)
	sorted.sort()
	if sorted.size() < 3:
		return PackedVector2Array(sorted)
	var result := PackedVector2Array()
	for direction in 2:  # the two chains of the monotone chain algorithm
		var chain := PackedVector2Array()
		for p in sorted:
			while chain.size() > 1 and _turn(chain[-2], chain[-1], p) <= 0.0:
				chain.remove_at(chain.size() - 1)
			chain.append(p)
		chain.remove_at(chain.size() - 1)
		result.append_array(chain)
		sorted.reverse()
	return result


## Smallest distance between two convex hulls (of hull_of); 0 when they overlap.
static func hull_distance(a: PackedVector2Array, b: PackedVector2Array) -> float:
	if _covers(a, b[0]) or _covers(b, a[0]):
		return 0.0
	var pair := _closest_pair(a, b)
	return pair[0].distance_to(pair[1])


## The points of the edges of `a` and of `b` that lie nearest each other.
static func _closest_pair(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var best := PackedVector2Array([a[0], b[0]])
	for i in a.size():
		var a_to := a[(i + 1) % a.size()]
		for k in b.size():
			var pair := Geometry2D.get_closest_points_between_segments(
				a[i], a_to, b[k], b[(k + 1) % b.size()]
			)
			if pair[0].distance_squared_to(pair[1]) < best[0].distance_squared_to(best[1]):
				best = pair
	return best


static func _closest_on(ring: PackedVector2Array, p: Vector2) -> Vector2:
	var best := ring[0]
	for i in ring.size():
		var q := Geometry2D.get_closest_point_to_segment(p, ring[i], ring[(i + 1) % ring.size()])
		if q.distance_squared_to(p) < best.distance_squared_to(p):
			best = q
	return best


## Whether the convex ring contains `p` (never for a point or a line, nor a `p` that is not finite).
static func _covers(ring: PackedVector2Array, p: Vector2) -> bool:
	if ring.size() < 3:
		return false
	for i in ring.size():
		if not _turn(ring[i], ring[(i + 1) % ring.size()], p) >= 0.0:
			return false
	return true


static func _turn(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b - a).cross(c - a)
