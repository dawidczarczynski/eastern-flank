class_name PlatoonFormation
extends RefCounted
## Where the vehicles and squads of a vehicle-level battle start (TASK-291, GDD "Placement and
## deployment"): every platoon in the formation of its kind, facing the enemy, the platoons of a
## company side by side around the company's position; a place that is not free is replaced by the
## nearest free one. Distances: ExpansionRules. Pure and deterministic, no randomness.
##
## - Tanks: a wedge – the leader in front, the others by turns to the right and left, each step
##   farther out and back.
## - Carriers and squads: a line of carriers, each squad behind its own.
## - Rocket artillery and self-propelled guns: a column straight back.
##
## A place is free when the unit may stand there (PlacementRules' obstacles, Deployment.is_ground)
## with its distance to every unit placed before and to the position of every company still to come.
## Search: rings of slot_ring_m around the place up to slot_search_m, _RING_POINTS each, the first
## towards the enemy; then the nearest free point of the side's zone (DeploymentArea of its company
## positions).

const NO_DEPLOY_SLOT := "no_deploy_slot"
const _RING_POINTS := 16


## The places of a setup's elements in spawn order; `error` is NO_DEPLOY_SLOT when a side's zone has
## no room for one (then `positions` ends before it), else "".
class Places:
	extends RefCounted
	var positions: Array[Vector2] = []
	var error := ""


## Something that already stands on the map: a unit, or a company position kept free.
class _Taken:
	extends RefCounted
	var position: Vector2
	var definition: UnitDefinition
	var platoon: String

	func _init(p: Vector2, p_definition: UnitDefinition, p_platoon: String) -> void:
		position = p
		definition = p_definition
		platoon = p_platoon


## Places for `elements` (CompanyExpansion.plan, spawn order) of `setup` on `map`; `rules` = the
## shipped ExpansionRules when null.
static func deploy(
	map: TacticalMap,
	setup: BattleSetup,
	elements: Array[CompanyExpansion.Element],
	rules: ExpansionRules = null
) -> Places:
	if rules == null:
		rules = ExpansionRules.shipped()
	var result := Places.new()
	var kept := {}  # company index -> _Taken, until the company's first unit is placed
	for element in elements:
		if not kept.has(element.company_index):
			var at := setup.companies[element.company_index].position
			kept[element.company_index] = _Taken.new(at, element.definition, "")
	var offsets := slots(elements, rules)
	var taken: Array[_Taken] = []
	for i in elements.size():
		var element := elements[i]
		var anchor := setup.companies[element.company_index].position
		var forward := facing(setup, element.company_index)
		kept.erase(element.company_index)
		var right := Vector2(-forward.y, forward.x)
		var slot := anchor + right * offsets[i].x + forward * offsets[i].y
		var others: Array[_Taken] = taken.duplicate()
		others.append_array(kept.values())
		var place: Variant = _nearest_free(map, setup, element, others, slot, forward, rules)
		if place == null:
			result.error = NO_DEPLOY_SLOT
			return result
		result.positions.append(place)
		taken.append(_Taken.new(place, element.definition, element.platoon))
	return result


## Unit vector from company `index` towards the middle of the enemy companies.
static func facing(setup: BattleSetup, index: int) -> Vector2:
	var company := setup.companies[index]
	var sum := Vector2.ZERO
	var count := 0
	for other in setup.companies:
		if other.player != company.player:
			sum += other.position
			count += 1
	var way := sum / count - company.position if count > 0 else Vector2.ZERO
	return Vector2.RIGHT if way.is_zero_approx() else way.normalized()


## The formation offset of every element from its company's position in metres: x to the right, y
## forward (negative = back), seen towards the enemy.
static func slots(
	elements: Array[CompanyExpansion.Element], rules: ExpansionRules
) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var platoons := {}  # company index -> platoon ids seen
	var counts := {}  # [platoon, "squad" / "vehicle"] -> units so far
	for element in elements:
		var seen: Array = platoons.get_or_add(element.company_index, [])
		if not seen.has(element.platoon):
			seen.append(element.platoon)
		var unit_class := element.definition.unit_class
		var key := [element.platoon, unit_class == &"infantry"]
		var n: int = counts.get(key, 0)
		counts[key] = n + 1
		var place := _in_platoon(unit_class, n, rules)
		place.x += _side(seen.find(element.platoon)) * rules.platoon_spacing_m
		result.append(place)
	return result


## The same for the units of one platoon, from the platoon's anchor.
static func offsets(definitions: Array[UnitDefinition], rules: ExpansionRules) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var counts := {false: 0, true: 0}  # vehicles, squads so far
	for definition in definitions:
		var squad := definition.unit_class == &"infantry"
		result.append(_in_platoon(definition.unit_class, counts[squad], rules))
		counts[squad] += 1
	return result


## The offset of unit `n` of its kind in a platoon from the platoon's anchor.
static func _in_platoon(unit_class: StringName, n: int, rules: ExpansionRules) -> Vector2:
	match unit_class:
		&"infantry":
			return Vector2(_side(n) * rules.line_side_m, -rules.squad_back_m)
		&"ifv":
			return Vector2(_side(n) * rules.line_side_m, 0)
		&"mlrs", &"sp_artillery":
			return Vector2(0, -n * rules.column_step_m)
	return Vector2(_side(n) * rules.wedge_side_m, -absi(_side(n)) * rules.wedge_back_m)


## Steps to the side of the n-th of a row that grows by turns to the right and left: 0, 1, -1, 2 ...
static func _side(n: int) -> int:
	@warning_ignore("integer_division")
	return (n + 1) / 2 * (1 if n % 2 == 1 else -1)


static func _nearest_free(
	map: TacticalMap,
	setup: BattleSetup,
	element: CompanyExpansion.Element,
	others: Array[_Taken],
	slot: Vector2,
	forward: Vector2,
	rules: ExpansionRules
) -> Variant:
	var movement := MovementRules.shipped()
	var clearance := PlacementRules.clearance_m(element.definition)
	var circles := PackedVector3Array()
	for other in others:
		var needed := movement.element_distance(
			element.definition, other.definition, other.platoon == element.platoon
		)
		circles.append(Vector3(other.position.x, other.position.y, needed))
	var fits := func(p: Vector2) -> bool:
		for circle in circles:
			if Movement.inside(circle, p):
				return false
		return (
			Deployment.is_ground(map, p) and PlacementRules.ground_blocker(map, p, clearance) == &""
		)
	var start := TacticalSpace.snap(slot)
	if fits.call(start):
		return start
	for ring in range(rules.slot_ring_m, rules.slot_search_m + 1, rules.slot_ring_m):
		for k in _RING_POINTS:
			var p := TacticalSpace.snap(slot + forward.rotated(TAU * k / _RING_POINTS) * ring)
			if fits.call(p):
				return p
	var zone := _zone(setup, element.player)
	return Deployment.nearest_on_lattice(
		slot,
		zone.reach_from(slot),
		func(p: Vector2) -> bool: return zone.contains(p) and fits.call(p)
	)


## The zone of `player` before its units stand: around the positions of its companies.
static func _zone(setup: BattleSetup, player: int) -> DeploymentArea:
	var points := PackedVector2Array()
	for company in setup.companies:
		if company.player == player:
			points.append(company.position)
	var margin := float(MovementRules.shipped().deployment_margin_m)
	return DeploymentArea.new(DeploymentArea.hull_of(points), margin)
