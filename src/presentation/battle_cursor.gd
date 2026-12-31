class_name BattleCursor
extends RefCounted
## Pure maths of the battle cursor (TASK-210): from a ray through the mouse to the drawn ground and
## the unit under it, and between the view's world and the rules' metre points (TacticalSpace). No
## nodes, no rules: a point goes to the commands, which decide what it means.

## A ray starts this high above the ground, moves in STEP pieces up to MAX_DISTANCE (world units).
const START_HEIGHT := 3.0
const STEP := 0.25
const MAX_DISTANCE := 120.0
const _BISECTIONS := 12
const _REFINEMENTS := 12
## Refining the hit to the finer ground stops when the ray's height misses it by less (world units,
## about 5 cm).
const _REFINED := 0.0003


## Snapped metre point under the world point `hit` (null stays null) in a view of tile size
## `hex_size`; null off the map.
static func point_at(state: GameState, hit: Variant, hex_size: float) -> Variant:
	if hit == null:
		return null
	var p := TacticalSpace.from_world(
		(hit as Vector3) * (Hex.SIZE / hex_size), state.map.metres_per_unit
	)
	return p if state.map.in_bounds(p) else null


## World point (y = 0) of metre point `p` in a view of tile size `hex_size`.
static func world_of(state: GameState, p: Vector2, hex_size: float) -> Vector3:
	return TacticalSpace.to_world(p, state.map.metres_per_unit) * (hex_size / Hex.SIZE)


## Model yaw (a model at yaw 0 looks along +X) of the compass bearing `facing` (Unit.facing).
static func yaw_of(facing: float) -> float:
	return wrapf(PI / 2.0 - facing, -PI, PI)


## The living unit whose footprint circle holds metre point `p`: the nearest, then the lowest id;
## null when there is none. `only_player` >= 0 looks at that side's units only.
static func footprint_unit(state: GameState, p: Vector2, only_player := -1) -> Unit:
	var best: Unit = null
	var best_distance := INF
	for unit in state.living_units():
		if only_player >= 0 and unit.owner_id != only_player:
			continue
		if not state.is_placed(unit.id):
			continue  # not on the map yet (TASK-346f)
		var distance := unit.position.distance_to(p)
		if distance <= state.radius_of(unit) and distance < best_distance:
			best = unit
			best_distance = distance
	return best


## Distance along the ray (`direction` of length 1) to the box `box` placed by `xform`; INF when it
## misses. A ray from inside the box hits at 0.
static func ray_box(origin: Vector3, direction: Vector3, box: AABB, xform: Transform3D) -> float:
	var inverse := xform.affine_inverse()
	var from := inverse * origin
	var along := inverse.basis * direction  # not normalised: lengths along the ray stay the world's
	var near := 0.0
	var far := INF
	for axis in 3:
		var low := box.position[axis]
		var high := box.end[axis]
		if is_zero_approx(along[axis]):
			if from[axis] < low or from[axis] > high:
				return INF
			continue
		var a := (low - from[axis]) / along[axis]
		var b := (high - from[axis]) / along[axis]
		near = maxf(near, minf(a, b))
		far = minf(far, maxf(a, b))
	return near if near <= far else INF


## Where the ray first meets the ground, null when it points up or misses. `coarse` and `fine` are
## (x, z) -> height: the march looks for the ground with the cheap `coarse`, the hit is then moved
## along the ray onto `fine` (the ground the player sees). Kept on `coarse` where that does not
## settle (a ray along a slope).
static func ground_hit(
	origin: Vector3, direction: Vector3, coarse: Callable, fine := Callable()
) -> Variant:
	if direction.y >= 0.0:
		return null
	var d := direction.normalized()
	var start := maxf(0.0, (origin.y - START_HEIGHT) / -d.y)
	var above := start
	var t := start
	while t < start + MAX_DISTANCE:
		var p := origin + d * t
		if p.y <= coarse.call(p.x, p.z):
			var below := t
			for _i in _BISECTIONS:
				var middle := (above + below) * 0.5
				var q := origin + d * middle
				if q.y <= coarse.call(q.x, q.z):
					below = middle
				else:
					above = middle
			return _refined(origin, d, below, fine)
		above = t
		t += STEP
	return null


static func _refined(origin: Vector3, d: Vector3, t: float, fine: Callable) -> Vector3:
	if fine.is_valid():
		var s := t
		for _i in _REFINEMENTS:
			var p := origin + d * s
			var height: float = fine.call(p.x, p.z)
			if absf(p.y - height) <= _REFINED:
				return p
			s = (origin.y - height) / -d.y
	return origin + d * t
