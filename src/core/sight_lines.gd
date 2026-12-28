class_name SightLines
extends RefCounted
## Many line-of-sight questions about a few fixed points (the enemies) and many others (the steps of
## a move, the positions the AI weighs): the answers of GameState.has_line_of_sight, faster
## (TASK-209). The ground height at every end and every answer are kept, and a ray starts looking
## where the last ray of the same fixed point was blocked, which is where the next one mostly is
## blocked too. Valid while the terrain and the smoke given stay the same; no randomness.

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


func _eye(p: Vector2) -> float:
	if not _eyes.has(p):
		_eyes[p] = _map.ground_m_at(p) + LineOfSight.EYE_HEIGHT_M
	return _eyes[p]
