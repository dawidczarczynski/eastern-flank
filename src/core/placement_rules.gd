class_name PlacementRules
extends RefCounted
## Where a unit may stand (TASK-291, GDD "Placement and deployment"). `is_clear` is the plain query
## of a circle; `problem` and `settled` answer for one unit. Moves, the move preview, the AI and the
## deployment all ask here, so they always agree. Valid while no unit moves; no randomness.
##
## In a vehicle-level battle (GameState.vehicle_level) a unit stands clear of
## - the other units: GameState.min_distance;
## - water, buildings, wrecks and single trees: a vehicle with its whole footprint, a squad – loose
##   soldiers – with MovementRules.squad_clearance_m;
## - the trunks of a dense wood: MovementRules.trunk_clearance_m. They stand about 5 m apart, so no
##   whole footprint fits between them; a wood stays usable cover this way.
## Only standing is limited: units drive through woods and past wrecks as the navigation allows.
## Company-level battles keep their rule: open ground and the distance to other units.

const TOO_CLOSE := &"too_close"
const BLOCKED_GROUND := &"blocked_ground"
const WRECK := &"wreck"
## Search rings of `settled`: metres apart, points per ring.
const _RING_STEP_M := 2.0
const _RING_POINTS := 12

var _map: TacticalMap
## Null in a company-level battle.
var _ground: StandingGround
## The battle and the unit in it, for is_clear; null for a bare map.
var _state: GameState
var _unit: Unit
## The circles the unit's centre stays out of: other units, wrecks.
var _circles := PackedVector3Array()
var _wrecks := PackedVector3Array()
var _clearance_m := 0.0
var _trunk_m := 0.0


## The rules for `unit` in `state` as it is now.
static func for_unit(state: GameState, unit: Unit) -> PlacementRules:
	var rules := PlacementRules.new()
	rules._map = state.map
	rules._state = state
	rules._unit = unit
	rules._circles = state.obstacle_circles(unit)
	if not state.vehicle_level:
		return rules
	rules._ground = state.map.standing()
	rules._clearance_m = clearance_m(unit.definition)
	rules._trunk_m = minf(MovementRules.shipped().trunk_clearance_m, rules._clearance_m)
	rules._wrecks = _wrecks_of(state, rules._clearance_m)
	return rules


## The rules of the bare map: no units, only is_clear answers.
static func of_map(map: TacticalMap) -> PlacementRules:
	var rules := PlacementRules.new()
	rules._map = map
	rules._ground = map.standing()
	return rules


## Metres a unit of `definition` in a vehicle-level battle keeps from water, buildings, single trees
## and wrecks.
static func clearance_m(definition: UnitDefinition) -> float:
	if definition.unit_class == &"infantry":
		return MovementRules.shipped().squad_clearance_m
	return float(definition.footprint_radius_m)


## What keeps a unit that needs `clearance` metres from standing at `p` on the bare map: &"" or
## StandingGround's WATER, BUILDINGS, TREES.
static func ground_blocker(map: TacticalMap, p: Vector2, clearance: float) -> StringName:
	var trunk := minf(MovementRules.shipped().trunk_clearance_m, clearance)
	return map.standing().blocker(p, clearance, trunk)


## The circles of the other units (GameState.obstacle_circles) these rules were made with.
func circles() -> PackedVector3Array:
	return _circles


## Whether a circle of `radius` metres at `p` lies on the map and touches no trunk, water, building
## or footprint of another living unit.
func is_clear(p: Vector2, radius: float) -> bool:
	if not _map.in_bounds(p):
		return false
	for other in _state.living_units() if _state != null else ([] as Array[Unit]):
		if other != _unit and p.distance_to(other.position) < _state.radius_of(other) + radius:
			return false
	return _map.standing().blocker(p, radius, radius) == &""


## Why the unit may not stand at `p`, &"" when it may: TOO_CLOSE (another unit), BLOCKED_GROUND
## (impassable, off the map), then in a vehicle-level battle WRECK, WATER, BUILDINGS or TREES.
func problem(p: Vector2) -> StringName:
	if not Movement.can_stand(_map, PackedVector3Array(), p):
		return BLOCKED_GROUND
	for circle in _circles:
		if Movement.inside(circle, p):
			return TOO_CLOSE
	return obstacle(p)


## The part of `problem` that asks what stands on the ground.
func obstacle(p: Vector2) -> StringName:
	if _ground == null:
		return &""
	for circle in _wrecks:
		if Movement.inside(circle, p):
			return WRECK
	return _ground.blocker(p, _clearance_m, _trunk_m)


## `p` where the unit may stand there or where something else than an obstacle is wrong; beside an
## obstacle the nearest point around it, at most MovementRules.settle_m away, for which `accepts`
## (Callable(Vector2) -> bool; default: `problem` is empty) holds; `p` when there is none.
func settled(p: Vector2, accepts := Callable()) -> Vector2:
	if _ground == null or obstacle(p) == &"":
		return p
	return ring_search(p, accepts if accepts.is_valid() else _may_stand)


## The nearest point around `p`, at most MovementRules.settle_m away, for which `fits`
## (Callable(Vector2) -> bool) holds; `p` when there is none.
static func ring_search(p: Vector2, fits: Callable) -> Vector2:
	for ring in range(1, floori(MovementRules.shipped().settle_m / _RING_STEP_M) + 1):
		for k in _RING_POINTS:
			var way := Vector2.from_angle(TAU * k / _RING_POINTS)
			var q := TacticalSpace.snap(p + way * _RING_STEP_M * ring)
			if fits.call(q):
				return q
	return p


func _may_stand(p: Vector2) -> bool:
	return problem(p) == &""


## The wrecks – destroyed vehicles where they stood; a squad leaves none – as circles for a unit
## that keeps `clearance` metres.
static func _wrecks_of(state: GameState, clearance: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	for unit: Unit in state.units.values():
		if not unit.is_alive() and unit.definition.unit_class != &"infantry":
			var at := unit.position
			result.append(Vector3(at.x, at.y, state.radius_of(unit) + clearance))
	return result
