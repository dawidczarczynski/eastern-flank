class_name Movement
extends RefCounted
## Movement of units on the continuous battle map (TASK-208, ADR 0029 decisions 3, 5 and 6): where a
## unit may stand, what it can reach and the stepped execution of a move. MoveUnitCommand and
## ScootCommand share it; the AI and the view query it. Pure and static; no randomness.
##
## Standing: a unit's centre must lie on open ground and at least GameState.min_distance from every
## other living unit (obstacle circles); in a vehicle-level battle also clear of trees, water,
## buildings and wrecks (PlacementRules, TASK-291). A move to a point beside such an obstacle ends
## at the nearest free point within MovementRules.settle_m, so the end of the route's path – not
## the point asked for – is where the unit goes.
##
## Passing: the search (NavGrid) closes every cell a circle overlaps, which makes a circle up to one
## cell diagonal wider. It therefore gets the circles reduced by that diagonal
## (`search_circles`): every point where a unit may stand can be entered, and a unit standing next
## to others (at exactly the minimum distance) can always walk away. While passing, a unit may come
## up to one cell diagonal (~11 m) closer to another one than it may stand.
##
## A move walks the smoothed path of NavGrid.find_path in steps of MovementRules.step_m. After each
## step before the last one it looks for enemies that now see it, or can now fire at it, and did not
## when the move started or at an earlier step; then it stops there (`move_interrupted`). If the
## unit may not stand at that point (it passes close to another unit) it halts at the next step
## where it may; a move that reaches its target that way is complete.


## Route of `unit` to `target` within `budget` cost units: {"problem": "" or the rejection code,
## "path": PackedVector2Array from its position to `target` (or the free point beside it, class
## comment), "cost": int}. Codes: `unreachable` (its
## own position, off the map, no movement left, no path within the budget) and
## `blocked_destination` (impassable ground, an obstacle or too close to another unit), checked
## first.
static func route(state: GameState, unit: Unit, target: Vector2, budget: int) -> Dictionary:
	var place := PlacementRules.for_unit(state, unit)
	var to := TacticalSpace.snap(target)
	if to != unit.position and state.map.in_bounds(to):
		to = place.settled(to)
	var problem := ""
	if to == unit.position or not state.map.in_bounds(to):
		problem = "unreachable"
	else:
		problem = "" if place.problem(to) == &"" else "blocked_destination"
	if problem == "" and budget <= 0:
		problem = "unreachable"
	if problem != "":
		return {"problem": problem, "path": PackedVector2Array(), "cost": -1}
	var circles := _shrunk(state, unit, place.circles(), budget)
	var found := state.map.nav().find_path(unit.position, to, budget, circles)
	var path: PackedVector2Array = found["path"]
	if path.is_empty():
		return {"problem": "unreachable", "path": path, "cost": -1}
	return {"problem": "", "path": path, "cost": found["cost"]}


## Why `route` finds no way to `target`, finer than its two codes, for a player to read:
## `own_place`, `off_map`, `water`, `blocked_ground` (also trees, buildings or a wreck with no free
## point beside them), `too_close` (another unit's circle), `no_movement` (none left this turn) or
## `out_of_reach` (no path within what is left). "" for a target with a route is the caller's to
## know: call it only after a `route` with a problem.
static func refusal(state: GameState, unit: Unit, target: Vector2, budget: int) -> StringName:
	var to := TacticalSpace.snap(target)
	if to == unit.position:
		return &"own_place"
	if not state.map.in_bounds(to):
		return &"off_map"
	if not can_stand(state.map, PackedVector3Array(), to):
		var water := state.map.terrain_at(to) == Terrain.Type.WATER or state.map.river_at(to)
		return &"water" if water else &"blocked_ground"
	var place := PlacementRules.for_unit(state, unit)
	to = place.settled(to)
	if to == unit.position:
		return &"own_place"
	match place.problem(to):
		&"":
			return &"no_movement" if budget <= 0 else &"out_of_reach"
		PlacementRules.TOO_CLOSE:
			return &"too_close"
		StandingGround.WATER:
			return &"water"
	return &"blocked_ground"


## "" when `unit` may stand at `p`, else `blocked_destination` (PlacementRules.problem says why).
static func stand_problem(state: GameState, unit: Unit, p: Vector2) -> String:
	var free := PlacementRules.for_unit(state, unit).problem(p) == &""
	return "" if free else "blocked_destination"


## Whether `p` is open ground outside the obstacle circles (GameState.obstacle_circles); what stands
## on the ground is PlacementRules' part.
static func can_stand(map: TacticalMap, circles: PackedVector3Array, p: Vector2) -> bool:
	for circle in circles:
		if inside(circle, p):
			return false
	var nav := map.nav()
	return map.passable_at(p) and nav.is_open(nav.cell_of(p))


## Whether `p` lies inside the circle (x, y, radius); up to 1 cm of overlap (snapping) is allowed.
static func inside(circle: Vector3, p: Vector2) -> bool:
	return (
		p.distance_to(Vector2(circle.x, circle.y)) < circle.z - 1.0 / TacticalSpace.SNAP_PER_METRE
	)


## The area `unit` can reach within `budget`: exactly the points `route` finds a path to, except
## that points where it may not stand (stand_problem) are still inside.
static func reachable(state: GameState, unit: Unit, budget: int) -> NavArea:
	var circles := search_circles(state, unit, budget)
	return state.map.nav().reachable_area(unit.position, budget, circles)


## The obstacle circles of `unit` as the path search gets them: one cell diagonal smaller (class
## comment); circles that vanish are left out. With a `budget`, so are those no path within it can
## touch: the search is the same and its cached area survives moves of far units (TASK-209).
static func search_circles(
	state: GameState, unit: Unit, budget := NavArea.UNREACHED
) -> PackedVector3Array:
	return _shrunk(state, unit, state.obstacle_circles(unit), budget)


## search_circles of the circles `standing` (GameState.obstacle_circles of `unit`).
static func _shrunk(
	state: GameState, unit: Unit, standing: PackedVector3Array, budget: int
) -> PackedVector3Array:
	var slack := state.map.nav().cell_size_m * sqrt(2.0)
	# A metre costs at least COST_PER_M; the ends lie in the cells the search joins.
	var reach := float(budget) / NavGrid.COST_PER_M + 3.0 * slack
	var result := PackedVector3Array()
	for circle in standing:
		if circle.z <= slack:
			continue
		if unit.position.distance_to(Vector2(circle.x, circle.y)) - circle.z <= reach:
			result.append(Vector3(circle.x, circle.y, circle.z - slack))
	return result


## Walks `unit` along `found` (a `route` without problem). Moves and turns the unit; the caller pays
## `spent`. Returns {"spent": int, "events": [unit_moved, move_interrupted when it was stopped]}.
static func execute(state: GameState, unit: Unit, found: Dictionary, budget: int) -> Dictionary:
	var path: PackedVector2Array = found["path"]
	var cost: int = found["cost"]
	var from := unit.position
	var target := TacticalSpace.snap(path[path.size() - 1])
	var stop := _first_stop(state, unit, path)
	var walked := PackedVector2Array()
	for p in path if stop.is_empty() else path_until(path, stop["along"]):
		walked.append(TacticalSpace.snap(p))
	var spent := cost if stop.is_empty() else partial_cost(state.map.nav(), path, walked, cost)
	unit.position = walked[walked.size() - 1]
	unit.facing = _end_facing(walked, unit.facing)
	var events: Array[Dictionary] = [
		{
			"type": &"unit_moved",
			"unit_id": unit.id,
			"from": from,
			"to": target,
			"path": walked,
			"stopped_at": unit.position,
		},
	]
	if not stop.is_empty():
		(
			events
			. append(
				{
					"type": &"move_interrupted",
					"unit_id": unit.id,
					"at": unit.position,
					"target": target,
					"reason": stop["reason"],
					"enemy_ids": stop["enemy_ids"],
					"budget_left": budget - spent,
				}
			)
		)
	return {"spent": spent, "events": events}


## Cost units of the part `walked` of a move along `path` that costs `cost` in full: `cost` times
## the walking cost of the part over that of the whole path (NavGrid.walk_cost), rounded up, at
## least 1 and at most `cost`.
static func partial_cost(
	nav: NavGrid, path: PackedVector2Array, walked: PackedVector2Array, cost: int
) -> int:
	var whole := _walk_cost(nav, path)
	if whole <= 0:
		return cost
	var part := mini(_walk_cost(nav, walked), whole)
	@warning_ignore("integer_division")
	return clampi((cost * part + whole - 1) / whole, mini(1, cost), cost)


## The first `along` metres of the polyline `path`, ending at that point.
static func path_until(path: PackedVector2Array, along: float) -> PackedVector2Array:
	var result := PackedVector2Array([path[0]])
	var left := along
	for i in range(1, path.size()):
		var length := path[i - 1].distance_to(path[i])
		if left <= length:
			result.append(path[i - 1].move_toward(path[i], left))
			return result
		result.append(path[i])
		left -= length
	return result


## Where the move along `path` stops early: {"along" (metres), "reason", "enemy_ids"}; {} when it
## runs to its end. The start position's sight and fire are the baseline.
static func _first_stop(state: GameState, unit: Unit, path: PackedVector2Array) -> Dictionary:
	var length := 0.0
	for i in range(1, path.size()):
		length += path[i - 1].distance_to(path[i])
	var step := MovementRules.shipped().step_m
	var steps := ceili(length / step - 1e-6)
	var watch := _Watch.new(state, unit)
	if steps <= 1 or watch.is_done():
		return {}
	var place := PlacementRules.for_unit(state, unit)
	for k in range(1, steps):
		var points := path_until(path, k * step)
		var p := TacticalSpace.snap(points[points.size() - 1])
		watch.look(p)
		if not watch.triggers.is_empty() and place.problem(p) == &"":
			return {"along": k * step, "reason": watch.reason(), "enemy_ids": watch.trigger_ids()}
	return {}


static func _walk_cost(nav: NavGrid, points: PackedVector2Array) -> int:
	var total := 0
	for i in range(1, points.size()):
		var cost := nav.walk_cost(points[i - 1], points[i])
		if cost < 0:  # snapping put the segment on a closed cell's edge: count plain metres
			cost = NavGrid.cost_of(points[i - 1].distance_to(points[i]), 1)
		total += cost
	return total


## Bearing of the last segment walked; `facing` when there is none.
static func _end_facing(walked: PackedVector2Array, facing: float) -> float:
	var last := walked.size() - 1
	for i in range(last - 1, -1, -1):
		if walked[i] != walked[last]:
			return TacticalSpace.facing_of(walked[i], walked[last])
	return facing


## The enemies of a moving unit that can still interrupt it: those that did not see it (or could not
## fire at it) where it started. `look` records the ones that do at the next step.
class _Watch:
	extends RefCounted
	const SIGHT := &"sight"
	const FIRE := &"range"
	## Enemy id -> SIGHT or FIRE (sight wins when both happen at one step).
	var triggers := {}
	## Enemies (ascending id) whose sight / fire is still news.
	var _unseen: Array[Unit] = []
	var _harmless: Array[Unit] = []
	## Of each of _unseen: where it stands, its eye height and where its last ray was blocked.
	var _unseen_at := PackedVector2Array()
	var _unseen_eyes := PackedFloat64Array()
	var _blocked_at := PackedFloat64Array()
	## Metres beyond which each of _harmless is out of range whatever the rounding.
	var _far_m := PackedFloat64Array()
	## No one of _harmless has `_quiet_at` and the points less than _quiet_m around it in range.
	var _quiet_at := Vector2.INF
	var _quiet_m := 0.0
	var _sight: SightLines

	func _init(state: GameState, mover: Unit) -> void:
		_sight = SightLines.of_state(state)
		var rules := MovementRules.shipped()
		var enemies: Array[Unit] = []
		var at := PackedVector2Array()
		for enemy in state.living_units():
			if enemy.owner_id != mover.owner_id:
				enemies.append(enemy)
				at.append(enemy.position)
		var eyes := _sight.eyes_of(at)
		var hints := PackedFloat64Array()
		hints.resize(at.size())
		var blocked := _sight.blocked_from(at, eyes, hints, mover.position)
		for i in enemies.size():
			var enemy := enemies[i]
			var sees := blocked[i] < 0.0
			if rules.stop_on_sight and not sees:
				_unseen.append(enemy)
				_unseen_at.append(at[i])
				_unseen_eyes.append(eyes[i])
				_blocked_at.append(blocked[i])
			var far := enemy.definition.max_range_m + 1.0
			var beyond := at[i].distance_to(mover.position) > far
			if rules.stop_on_fire and (beyond or not _can_fire(enemy, mover.position, sees)):
				_harmless.append(enemy)
				_far_m.append(far)

	func is_done() -> bool:
		return _unseen.is_empty() and _harmless.is_empty()

	func look(p: Vector2) -> void:
		_blocked_at = _sight.blocked_from(_unseen_at, _unseen_eyes, _blocked_at, p)
		if _blocked_at.has(-1.0):
			for i in range(_unseen.size() - 1, -1, -1):
				if _blocked_at[i] < 0.0:
					triggers[_unseen[i].id] = SIGHT
					_unseen.remove_at(i)
					_unseen_at.remove_at(i)
					_unseen_eyes.remove_at(i)
					_blocked_at.remove_at(i)
		if p.distance_to(_quiet_at) >= _quiet_m:
			_look_for_fire(p)

	func _look_for_fire(p: Vector2) -> void:
		_quiet_at = p
		_quiet_m = INF
		for i in range(_harmless.size() - 1, -1, -1):
			var enemy := _harmless[i]
			# Range first: a ray is only traced for an enemy that could reach the point.
			var beyond := enemy.position.distance_to(p) - _far_m[i]
			_quiet_m = minf(_quiet_m, beyond)
			if beyond > 0.0 or not _can_fire(enemy, p, true):
				continue
			if not enemy.definition.is_indirect():
				if _unseen.has(enemy) or not _sight.trace(enemy.position, p):
					continue
			_harmless.remove_at(i)
			_far_m.remove_at(i)
			if not triggers.has(enemy.id):
				triggers[enemy.id] = FIRE

	func trigger_ids() -> Array[int]:
		var ids: Array[int] = []
		ids.assign(triggers.keys())
		ids.sort()
		return ids

	## The trigger of the primary (lowest id) enemy.
	func reason() -> StringName:
		return triggers[trigger_ids()[0]]

	func _can_fire(enemy: Unit, p: Vector2, sees: bool) -> bool:
		var distance := enemy.position.distance_to(p)
		return AttackCommand.fire_problem_m(enemy.definition, distance, sees) == ""
