class_name SightLines
extends RefCounted
## Many line-of-sight questions about a few fixed points (the enemies) and many others (the steps of
## a move, the positions the AI weighs): the answers of GameState.has_line_of_sight, faster
## (TASK-209). The ground height at every end and every answer are kept, and a ray starts looking
## where the last ray of the same fixed point was blocked, which is where the next one mostly is
## blocked too. Valid while the terrain and the smoke given stay the same; no randomness.

## What stands in the way of a ray (`first_block`).
const FOREST := &"forest"
const BUILDINGS := &"buildings"
const GROUND := &"ground"
const SMOKE := &"smoke"

var _map: TacticalMap
var _smoke: PackedVector3Array
var _always := false
## Point -> eye height there in metres.
var _eyes := {}
## Fixed point -> metres from it where its last blocked ray was blocked.
var _blocked_at := {}
## Fixed point -> {other point -> bool}.
var _answers := {}


func _init(map: TacticalMap, smoke := PackedVector3Array(), always_visible := false) -> void:
	_map = map
	_smoke = smoke
	_always = always_visible


## The lines of `state` as it is now, smoke included unless `with_smoke` is false.
static func of_state(state: GameState, with_smoke := true) -> SightLines:
	var smoke := state.smoke_zones() if with_smoke else PackedVector3Array()
	return SightLines.new(state.map, smoke, state.ignore_line_of_sight)


## Whether these lines, made without smoke, still answer for `state`'s terrain; false also when they
## hold more than `max_points` points, so that a long battle does not pile them up.
func holds_for(state: GameState, max_points: int) -> bool:
	return (
		_map == state.map
		and _always == state.ignore_line_of_sight
		and _smoke.is_empty()
		and _eyes.size() <= max_points
	)


## Whether `fixed` and `p` see each other.
func visible(fixed: Vector2, p: Vector2) -> bool:
	if not _answers.has(fixed):
		_answers[fixed] = {}
	var known: Dictionary = _answers[fixed]
	if not known.has(p):
		known[p] = trace(fixed, p)
	return known[p]


## `visible` without keeping the answer, for a question asked once (the steps of a move).
func trace(fixed: Vector2, p: Vector2) -> bool:
	if _always:
		return true
	var swapped := p.y < fixed.y or (p.y == fixed.y and p.x < fixed.x)
	var a := p if swapped else fixed
	var b := fixed if swapped else p
	if not _smoke.is_empty() and TacticalLineOfSight.smoke_blocks(a, b, _smoke):
		return false
	var hint: float = _blocked_at.get(fixed, 0.0)
	var length := a.distance_to(b)
	var from_a := length - hint if swapped else hint
	var at := TacticalLineOfSight.blocker(_map, a, b, _eye(a), _eye(b), from_a)
	if at < 0.0:
		return true
	_blocked_at[fixed] = length - at if swapped else at
	return false


## `trace` of many fixed points to one `p` in one call (TASK-292): for each of `fixed`, with `eyes`
## from `eyes_of`, the metres from it where its ray is blocked, or -1 when the two see each other.
## `hints` is where to start looking: the last answer for the same points, or zeros.
func blocked_from(
	fixed: PackedVector2Array, eyes: PackedFloat64Array, hints: PackedFloat64Array, p: Vector2
) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	var bounds := _map.sight_bounds()
	if not _always and bounds != null and SightBounds.use_native and bounds.native != null:
		result = bounds.native.call(&"blocked_from", fixed, eyes, hints, p, _eye(p))
		for i in result.size() if not _smoke.is_empty() else 0:
			if result[i] < 0.0 and TacticalLineOfSight.smoke_blocks(fixed[i], p, _smoke):
				result[i] = 0.0
		return result
	for i in fixed.size():
		_blocked_at[fixed[i]] = maxf(hints[i], 0.0)
		result.append(-1.0 if trace(fixed[i], p) else _blocked_at[fixed[i]])
	return result


## Eye heights over the sea at `points`, for `blocked_from`.
func eyes_of(points: PackedVector2Array) -> PackedFloat64Array:
	var result := PackedFloat64Array()
	for p in points:
		result.append(_eye(p))
	return result


## Where the view from `from` to `to` ends and at what, for a player to read: {"at" (metres),
## "cause" (FOREST, BUILDINGS, GROUND, SMOKE)} of the blocker nearest to `from`; {} exactly when the
## two see each other. Keeps no answer.
func first_block(from: Vector2, to: Vector2) -> Dictionary:
	if _always:
		return {}
	var length := from.distance_to(to)
	var nearest := INF
	var cause := &""
	for zone in _smoke:
		if TacticalLineOfSight.smoke_blocks(from, to, PackedVector3Array([zone])):
			var centre := Vector2(zone.x, zone.y)
			var share := Geometry2D.segment_intersects_circle(from, to, centre, zone.z)
			if share >= 0.0 and share * length < nearest:
				nearest = share * length
				cause = SMOKE
	var swapped := to.y < from.y or (to.y == from.y and to.x < from.x)
	var a := to if swapped else from
	var b := from if swapped else to
	var start := _eye(a)
	var end := _eye(b)
	# Tried outwards from the shooter's end, the first sample found is the nearest one.
	var first := length if swapped else 0.0
	var at := TacticalLineOfSight.blocker(_map, a, b, start, end, first)
	if at >= 0.0 and (length - at if swapped else at) < nearest:
		nearest = length - at if swapped else at
		var p := a.lerp(b, at / length)
		cause = GROUND
		if _map.ground_m_at(p) <= lerpf(start, end, at / length):
			var cover := LandCover.PARENT[_map.cover_at(p)]
			cause = BUILDINGS if cover == LandCover.Kind.URBAN else FOREST
	return {} if cause == &"" else {"at": from.move_toward(to, nearest), "cause": cause}


func _eye(p: Vector2) -> float:
	if not _eyes.has(p):
		_eyes[p] = _map.ground_m_at(p) + LineOfSight.EYE_HEIGHT_M
	return _eyes[p]
