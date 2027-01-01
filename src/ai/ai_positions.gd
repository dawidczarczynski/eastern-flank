class_name AiPositions
extends RefCounted
## The positions one unit can take up now, and the ones worth weighing (TASK-209): the reachable
## area is searched once; every point offered is snapped, reachable within the budget and free to
## stand on, so a move to it is a valid command. The candidates are a bounded, deterministic list:
## where the unit stands, rings around the nearest enemies, points in reachable objectives and
## samples of the ground, those with the best cover first (AiProfile "Battle positions"). In a
## vehicle-level battle a point beside a tree, a house or water is replaced by the free one next to
## it (`near`), as the move itself would. Valid while no unit moves; no randomness.

## Shares of an objective's radius on which its points lie.
const _GOAL_CIRCLES: Array[float] = [0.5, 0.98]
## The outermost part of the reachable area that counts as its rim: the last cells / _RIM_SHARE.
const _RIM_SHARE := 8
const _BUCKET_M := 100.0

var unit: Unit
var ground: AiGround
## Straight metres the budget pays for at most.
var reach_m := 0.0
var _profile: AiProfile
var _map: TacticalMap
var _nav: NavGrid
var _area: NavArea
var _start_cell := -1
## The circles of other units (GameState.obstacle_circles) that lie within reach.
var _circles := PackedVector3Array()
## Square of _BUCKET_M -> those of _circles that touch it.
var _buckets := {}
## What stands on the ground (PlacementRules.obstacle).
var _place: PlacementRules
var _vehicles := false
var _usable := {}
## What the candidates asked for must have in range (candidates).
var _targets := PackedVector2Array()
var _range_m := INF


func _init(
	state: GameState, p_unit: Unit, budget: int, p_ground: AiGround, profile: AiProfile
) -> void:
	unit = p_unit
	ground = p_ground
	_profile = profile
	_map = state.map
	_vehicles = state.vehicle_level
	if budget <= 0:
		return
	_nav = _map.nav()
	_start_cell = _nav.cell_of(unit.position)
	reach_m = float(budget) / NavGrid.COST_PER_M + _nav.cell_size_m * 2.0
	_area = Movement.reachable(state, unit, budget)
	_place = PlacementRules.for_unit(state, unit)
	for circle in _place.circles():
		if unit.position.distance_to(Vector2(circle.x, circle.y)) - circle.z <= reach_m:
			_circles.append(circle)


## Whether the unit stands at `p` or can move there. Other points of its own navigation cell do not
## count: a path inside one cell may be refused, and the few metres are worth nothing.
func can_use(p: Vector2) -> bool:
	if p == unit.position:
		return true
	if _area == null or p.distance_to(unit.position) > reach_m:
		return false
	if not _usable.has(p):
		_usable[p] = _is_usable(p)
	return _usable[p]


## `p` when the unit can use it, else the free point beside the obstacle there it can use; null when
## there is none.
func near(p: Vector2) -> Variant:
	if can_use(p):
		return p
	if p.distance_to(unit.position) > reach_m:
		return null
	var q := _place.settled(p, can_use)
	return q if q != p else null


## Reached and free: NavArea.contains and PlacementRules.problem in one pass (the circles to stand
## outside of are the larger ones).
func _is_usable(p: Vector2) -> bool:
	var cell := _nav.cell_of(p)
	if cell == _start_cell or _area.cost_of_cell(cell) < 0:
		return false
	for circle: Vector3 in _circles_at(p):
		if Movement.inside(circle, p):
			return false
	return _map.passable_at(p) and _place.obstacle(p) == &""


func _circles_at(p: Vector2) -> PackedVector3Array:
	var bucket := Vector2i((p / _BUCKET_M).floor())
	if not _buckets.has(bucket):
		var near_by := PackedVector3Array()
		var box := Rect2(Vector2(bucket) * _BUCKET_M, Vector2.ONE * _BUCKET_M)
		for circle in _circles:
			if box.grow(circle.z).has_point(Vector2(circle.x, circle.y)):
				near_by.append(circle)
		_buckets[bucket] = near_by
	return _buckets[bucket]


## The positions to weigh, at most AiProfile.max_candidates, the unit's own first. `rings` holds
## (x, y, radius) circles to stand on (nearest enemy first), `goals` the objectives of radius
## `goal_radius_m`. With `targets` only points within `range_m` metres of one of them count.
func candidates(
	rings: PackedVector3Array,
	goals: Array[Vector2],
	goal_radius_m: float,
	targets := PackedVector2Array(),
	range_m := INF
) -> Array[Vector2]:
	_targets = targets
	_range_m = range_m
	for target in targets:
		if unit.position.distance_to(target) + reach_m <= range_m:
			_targets = PackedVector2Array()  # in range of every point in reach
			break
	var found := {unit.position: true}
	if _area != null:
		# Rings and objectives leave room for the ground samples: in a close fight they would fill
		# the whole list and no cover would be weighed.
		var most := _profile.max_candidates
		@warning_ignore("integer_division")
		var room := maxi(most / 2, most - _profile.cover_points - _profile.open_points)
		for ring in rings:
			_add(found, ring_points(Vector2(ring.x, ring.y), ring.z), room)
		for goal in goals:
			if goal.distance_to(unit.position) - goal_radius_m <= reach_m:
				_add(found, _free_goal_points(goal, goal_radius_m), room)
		_add_samples(found)
	var result: Array[Vector2] = []
	result.assign(found.keys())
	return result


## Points `radius` metres from `centre`, the first towards the unit, the others to both sides.
func ring_points(centre: Vector2, radius: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var offset := unit.position - centre
	if radius <= 0.0 or absf(offset.length() - radius) > reach_m:
		return result
	var bearing := offset.angle()
	var step := _profile.ring_spacing_m / radius
	for k in _profile.ring_points:
		# 0, +1, -1, +2, -2, ...
		@warning_ignore("integer_division")
		var side := (k + 1) / 2 * (1 if k % 2 == 1 else -1)
		if absf(side * step) <= PI:
			result.append(
				TacticalSpace.snap(centre + Vector2.from_angle(bearing + side * step) * radius)
			)
	return result


## The centre of the objective circle and points inside it.
func goal_points(goal: Vector2, radius_m: float) -> Array[Vector2]:
	var result: Array[Vector2] = [TacticalSpace.snap(goal)]
	for share in _GOAL_CIRCLES:
		for k in _profile.goal_points:
			var way := Vector2.from_angle(TAU * k / _profile.goal_points)
			result.append(TacticalSpace.snap(goal + way * radius_m * share))
	return result


func _free_goal_points(goal: Vector2, radius_m: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for point in goal_points(goal, radius_m):
		var p: Variant = standing(point)
		if p != null:
			result.append(p)
	return result


## Points spread over the rim of the reachable area (its most expensive cells), farthest first; they
## may not be usable.
func rim() -> Array[Vector2]:
	var result: Array[Vector2] = []
	if _area == null or _profile.rim_points <= 0:
		return result
	var count := _area.cells.size()
	@warning_ignore("integer_division")
	var stride := maxi(1, count / _RIM_SHARE / _profile.rim_points)
	for k in _profile.rim_points:
		var i := count - 1 - k * stride
		if i < 0:
			break
		result.append(TacticalSpace.snap(_nav.cell_centre(_area.cells[i])))
	return result


## Indices of the lattice points (AiGround) inside the reachable area, by (y, x); another unit may
## stand there.
func lattice() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if _area == null:
		return result
	var pitch := _profile.sample_pitch_m
	var low := Vector2i(((unit.position - Vector2.ONE * reach_m) / pitch).ceil())
	var high := Vector2i(((unit.position + Vector2.ONE * reach_m) / pitch).floor())
	for y in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var i := Vector2i(x, y)
			var p := ground.lattice_point(i)
			if p.distance_to(unit.position) <= reach_m and _area.cost_of_cell(_nav.cell_of(p)) >= 0:
				result.append(i)
	return result


## The lattice points with the best cover, then others spread over the area.
func _add_samples(found: Dictionary) -> void:
	var ranked: Array = []
	for i in lattice():
		if not _has_target(ground.lattice_point(i)):
			continue
		ranked.append([-ground.cover_rank(i), i.y, i.x])
	ranked.sort()
	var cover: Array[Vector2] = []
	var next := 0
	while next < ranked.size() and cover.size() < _profile.cover_points:
		var p: Variant = _ranked_point(ranked[next])
		next += 1
		if p != null and can_use(p):
			cover.append(p)
	_add(found, cover, _profile.max_candidates)
	if _profile.open_points <= 0:
		return
	@warning_ignore("integer_division")
	var stride := maxi(1, ceili(float(ranked.size() - next) / _profile.open_points))
	var open: Array[Vector2] = []
	for k in range(next, ranked.size(), stride):
		var p: Variant = _ranked_point(ranked[k])
		if p != null:
			open.append(p)
	_add(found, open, _profile.max_candidates)


func _ranked_point(entry: Array) -> Variant:
	return standing(ground.lattice_point(Vector2i(entry[2], entry[1])))


## Where the unit would stand at `p`, a point many units weigh, other units not looked at
## (AiGround.standing_point; company-level units stand anywhere); null when it cannot.
func standing(p: Vector2) -> Variant:
	return ground.standing_point(p, unit.definition) if _vehicles else p


## Adds the usable ones of `points` while `found` holds fewer than `limit`.
func _add(found: Dictionary, points: Array[Vector2], limit: int) -> void:
	for p in points:
		if found.size() >= limit:
			return
		if found.has(p) or not _has_target(p):
			continue
		var free: Variant = near(p)
		if free != null:
			found[free] = true


func _has_target(p: Vector2) -> bool:
	for target in _targets:
		if p.distance_to(target) <= _range_m:
			return true
	return _targets.is_empty()
