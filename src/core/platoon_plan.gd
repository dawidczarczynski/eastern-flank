class_name PlatoonPlan
extends RefCounted
## Where the units of a platoon stand when it is put down as a whole in the deployment phase
## (TASK-359, GDD "Placement and deployment"): the formation of its kind centred on a point; a unit
## whose place is refused takes the nearest legal one (rings of ExpansionRules.slot_ring_m up to
## slot_search_m, the first point straight ahead). Without one for every unit the platoon is refused
## with the reason of the first that found none. Pure and deterministic, no randomness.

const _RING_POINTS := 16
## More than any two units have to keep between them (GameState.min_distance): units further from a
## place than this and the search are not asked about.
const _NEAR_M := 500.0

## The platoon's living units by ascending id, and a place for each (refused: the formation).
var units: Array[Unit] = []
var positions: Array[Vector2] = []
## "" or a code of Deployment.problem; `culprit` = the unit it is about (null: none), `at` its place
## in the formation, `near_id` the unit it is too close to (-1: none).
var problem := ""
var culprit: Unit
var at := Vector2.ZERO
var near_id := -1
## How many units stand beside their place in the formation.
var moved := 0


## The living units of `player` in `platoon`, ascending id; none for "".
static func units_of(state: GameState, player: int, platoon: String) -> Array[Unit]:
	var result: Array[Unit] = []
	if platoon == "":
		return result
	for unit in state.units_of(player):
		if unit.platoon == platoon:
			result.append(unit)
	result.sort_custom(func(a: Unit, b: Unit) -> bool: return a.id < b.id)
	return result


static func make(
	state: GameState, player: int, platoon: String, point: Vector2, facing: float
) -> PlatoonPlan:
	var plan := PlatoonPlan.new()
	plan.units = units_of(state, player, platoon)
	if plan.units.is_empty():
		return plan
	var rules := ExpansionRules.shipped()
	var forward := TacticalSpace.facing_vector(DeployUnitCommand.rounded(facing))
	var slots := _slots(plan.units, TacticalSpace.snap(point), forward, rules)
	var ids := plan.units.map(func(u: Unit) -> int: return u.id)
	var standing: Array[Unit] = []
	for unit in state.living_units():
		if state.is_placed(unit.id) and not ids.has(unit.id):
			standing.append(unit)
	for i in plan.units.size():
		var unit := plan.units[i]
		var circles := PackedVector3Array()
		var near: Array[Unit] = []  # whose the circles are
		for other in standing:
			var p := other.position
			if p.distance_to(slots[i]) < rules.slot_search_m + _NEAR_M:
				circles.append(Vector3(p.x, p.y, float(state.min_distance(unit, other))))
				near.append(other)
		for j in i:
			var p := plan.positions[j]
			circles.append(Vector3(p.x, p.y, float(state.min_distance(unit, plan.units[j]))))
			near.append(plan.units[j])
		var place: Variant = _place(state, unit, slots[i], forward, circles, rules)
		if place == null:
			plan._refuse(state, i, slots, circles, near)
			return plan
		plan.positions.append(place)
		if place != slots[i]:
			plan.moved += 1
	return plan


## The formation in metres on the map, its middle on `point`.
static func _slots(
	members: Array[Unit], point: Vector2, forward: Vector2, rules: ExpansionRules
) -> Array[Vector2]:
	var definitions: Array[UnitDefinition] = []
	for unit in members:
		definitions.append(unit.definition)
	var offsets := PlatoonFormation.offsets(definitions, rules)
	var middle := Vector2.ZERO
	for offset in offsets:
		middle += offset / offsets.size()
	var right := Vector2(-forward.y, forward.x)
	var result: Array[Vector2] = []
	for offset in offsets:
		var o := offset - middle
		result.append(TacticalSpace.snap(point + right * o.x + forward * o.y))
	return result


static func _place(
	state: GameState,
	unit: Unit,
	slot: Vector2,
	forward: Vector2,
	circles: PackedVector3Array,
	rules: ExpansionRules
) -> Variant:
	if Deployment.fits(state, unit, slot, circles):
		return slot
	for ring in range(rules.slot_ring_m, rules.slot_search_m + 1, rules.slot_ring_m):
		for k in _RING_POINTS:
			var p := TacticalSpace.snap(slot + forward.rotated(TAU * k / _RING_POINTS) * ring)
			if Deployment.fits(state, unit, p, circles):
				return p
	return null


func _refuse(
	state: GameState,
	index: int,
	slots: Array[Vector2],
	circles: PackedVector3Array,
	near: Array[Unit]
) -> void:
	positions = slots
	moved = 0
	culprit = units[index]
	at = slots[index]
	problem = Deployment.ground_problem(state, culprit, at)
	if problem != "":
		return
	problem = "too_close"
	var worst := 0.0
	for i in circles.size():
		var overlap := circles[i].z - at.distance_to(Vector2(circles[i].x, circles[i].y))
		if overlap > worst:
			worst = overlap
			near_id = near[i].id
