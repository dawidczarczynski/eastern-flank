class_name GroupMovePlan
extends RefCounted
## Where several units go when they are ordered to one point together (TASK-289, GDD "Vehicle-level
## battle units" -> Control): each keeps its place relative to the middle of those that move. The
## foremost goes first, so a place the one ahead leaves is free. MoveGroupCommand carries it out and
## the view previews it; an enemy that stops one of them changes the rest. Deterministic, no
## randomness. Units without movement left stay and do not count for the middle.

const _RING_POINTS := 16
## Cost per metre the search for a way out of reach may spend on average: slow ground, detours.
const _DETOUR_COST := 3


## One unit's part. `route` is a Movement.route without problem, or empty: it stays where it is.
class Step:
	extends RefCounted
	var unit: Unit
	## Its place in the layout and the one it goes to, metres.
	var wish: Vector2
	var place: Vector2
	var route := {}
	## Its place relative to the middle of those that move.
	var offset: Vector2
	## It is out of reach and stops on the way / stands beside its place, which is not free.
	var short := false
	var aside := false


## The way the group takes together to a target out of reach: that of the unit nearest to its
## middle, past other units. Found when it is first asked for.
class Way:
	extends RefCounted
	var _state: GameState
	var _lead: Step
	var _points: Array[Vector2] = []
	var _known := false
	var _from := Vector2.ZERO

	func _init(state: GameState, steps: Array[Step]) -> void:
		_state = state
		for step in steps:
			if _lead == null or step.offset.length() < _lead.offset.length():
				_lead = step
		if _lead != null:
			_from = _lead.unit.position

	## Points ExpansionRules.slot_ring_m apart, the last one the target; empty: there is no way.
	func points() -> Array[Vector2]:
		if _known:
			return _points
		_known = true
		var nav := _state.map.nav()
		var spot: Variant = GroupMovePlan._free_near(_state, _lead.unit, _lead.wish)
		if spot == null:
			return _points
		# Doubled from one metre up, so that targets near each other share one search.
		var budget := nearest_po2(NavGrid.cost_of(_from.distance_to(spot), _DETOUR_COST))
		var path: PackedVector2Array = nav.find_path(_from, spot, budget)["path"]
		var gap := float(ExpansionRules.shipped().slot_ring_m)
		var along := gap
		for i in range(1, path.size()):
			var length := path[i - 1].distance_to(path[i])
			while along <= length:
				_points.append(path[i - 1].move_toward(path[i], along))
				along += gap
			along -= length
		if not path.is_empty():
			_points.append(path[path.size() - 1])
		return _points


## In the order they move.
var steps: Array[Step] = []
## "", `blocked_destination` (no room for any of them near its place) or `unreachable` (no movement
## left, off the map, nobody can come closer).
var problem := ""


## The plan for `unit_ids` (known, living units). Leaves the state as it was.
static func make(state: GameState, unit_ids: Array[int], target: Vector2) -> GroupMovePlan:
	var plan := GroupMovePlan.new()
	plan.steps = ordered(state, unit_ids, target)
	if plan.steps.is_empty() or not state.map.in_bounds(target):
		plan.problem = "unreachable"
		return plan
	if not plan.steps.any(func(s: Step) -> bool: return _free_near(state, s.unit, s.wish) != null):
		plan.problem = "blocked_destination"
		return plan
	# Everyone stands at its new place while the next one looks for its own.
	var before: Array[Vector2] = []
	var moves := false
	var way := Way.new(state, plan.steps)
	for step in plan.steps:
		before.append(step.unit.position)
		find_way(state, step, way)
		step.unit.position = step.place
		moves = moves or not step.route.is_empty()
	for i in before.size():
		plan.steps[i].unit.position = before[i]
	if not moves:
		plan.problem = "unreachable"
	return plan


## The units that can move with their places round `target`, the foremost on the way there first
## (then ascending id).
static func ordered(state: GameState, unit_ids: Array[int], target: Vector2) -> Array[Step]:
	var result: Array[Step] = []
	var middle := Vector2.ZERO
	for id in unit_ids:
		var unit := state.get_unit(id)
		if unit.move_budget_left > 0:
			var step := Step.new()
			step.unit = unit
			result.append(step)
			middle += unit.position
	if result.is_empty():
		return result
	middle /= result.size()
	var way := (target - middle).normalized()
	for step in result:
		step.offset = step.unit.position - middle
		step.wish = TacticalSpace.snap(target + step.offset)
		step.place = step.unit.position
	result.sort_custom(
		func(a: Step, b: Step) -> bool:
			var ahead := (a.unit.position - b.unit.position).dot(way)
			return ahead > 0.0 if absf(ahead) > 0.01 else a.unit.id < b.unit.id
	)
	return result


## Fills in where the unit of `step` goes with everyone standing where they are now: its place,
## the nearest free point beside it, as far as it gets on the way there, or the nearest point it
## reaches.
static func find_way(state: GameState, step: Step, way: Way) -> void:
	var unit := step.unit
	step.place = unit.position
	step.route = {}
	var budget := unit.move_budget_left
	var rules := PlacementRules.for_unit(state, unit)
	var area := Movement.reachable(state, unit, budget)
	var free: Variant = _free_near(state, unit, step.wish, rules)
	var goal: Variant = null
	if free != null:
		var spot: Vector2 = free
		if spot == unit.position:
			return
		if area.contains(spot):
			goal = spot
		else:
			goal = _on_the_way(step, way, area, rules)
		step.short = goal != spot
	if goal == null:
		goal = _nearest_reached(state, unit, step.wish, area, rules)
		step.short = true
	if goal == null:
		return
	var found := Movement.route(state, unit, goal, budget)
	if found["problem"] != "":
		return
	var path: PackedVector2Array = found["path"]
	step.route = found
	step.place = TacticalSpace.snap(path[path.size() - 1])
	step.aside = not step.short and step.place != step.wish


## `wish`, or the nearest point around it where `unit` may stand (rings of
## ExpansionRules.slot_ring_m up to slot_search_m, as for a platoon that is deployed); null: none.
static func _free_near(
	state: GameState, unit: Unit, wish: Vector2, rules: PlacementRules = null
) -> Variant:
	var place := rules if rules != null else PlacementRules.for_unit(state, unit)
	var settled := place.settled(wish)
	if place.problem(settled) == &"":
		return settled
	var data := ExpansionRules.shipped()
	for ring in range(data.slot_ring_m, data.slot_search_m + 1, data.slot_ring_m):
		for k in _RING_POINTS:
			var p := TacticalSpace.snap(wish + Vector2.from_angle(TAU * k / _RING_POINTS) * ring)
			if place.problem(p) == &"":
				return p
	return null


## The furthest point of the group's way, beside it as in the layout or else on it, that the unit
## reaches (`area`) and may stand at; null when there is none.
static func _on_the_way(step: Step, way: Way, area: NavArea, rules: PlacementRules) -> Variant:
	var points := way.points()
	for i in range(points.size() - 1, -1, -1):
		for p: Vector2 in [points[i] + step.offset, points[i]]:
			var q := TacticalSpace.snap(p)
			if area.contains(q) and rules.problem(q) == &"":
				return q
	return null


## The reached cell centre nearest to `wish` where `unit` may stand, if that is nearer than where it
## stands now; else null.
static func _nearest_reached(
	state: GameState, unit: Unit, wish: Vector2, area: NavArea, rules: PlacementRules
) -> Variant:
	var nav := state.map.nav()
	var now := unit.position.distance_to(wish)
	var near: Array[Vector3] = []  # distance, then the cell centre
	for cell in area.cells:
		var p := nav.cell_centre(cell)
		if p.distance_to(wish) < now:
			near.append(Vector3(p.distance_to(wish), p.x, p.y))
	near.sort()
	for entry in near:
		var p := TacticalSpace.snap(Vector2(entry.y, entry.z))
		if area.contains(p) and rules.problem(p) == &"":
			return p
	return null
