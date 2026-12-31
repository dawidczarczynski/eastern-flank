extends TestCase
## TASK-291 (GDD "Placement and deployment"): the platoons of a vehicle-level battle start in
## formation – offsets in metres –, on free ground, and a side without room is a setup error.

const Fixtures := preload("res://tests/fixtures.gd")
const Rules := preload("res://tests/unit/test_placement_rules.gd")

## The enemy stands due east, so forward is +x and right is +y.
const ENEMY := Vector2(1100, 0)


static func _company(player: int, type: StringName, at: Vector2) -> BattleSetup.Company:
	var company := BattleSetup.Company.new()
	company.player = player
	company.unit_type = type
	company.strength = (
		FactionRegistry.get_faction(&"poland" if player == 0 else &"russia").find_unit(type).max_hp
	)
	company.position = at
	return company


static func _setup(type: StringName, at := Vector2.ZERO) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.factions = [&"poland", &"russia"] as Array[StringName]
	setup.vehicle_level = true
	setup.unit_cap = 60
	setup.companies = (
		[_company(0, type, at), _company(1, &"t72b3", ENEMY)] as Array[BattleSetup.Company]
	)
	setup.companies[1].strength = 1
	return setup


## The positions of company 0 by platoon and kind of unit: "<n>/<unit id>" -> positions.
static func _places(map: TacticalMap, setup: BattleSetup) -> Dictionary:
	var plan := CompanyExpansion.plan(setup)
	var made := PlatoonFormation.deploy(map, setup, plan.elements)
	var result := {}
	for i in made.positions.size():
		var element := plan.elements[i]
		if element.company_index == 0:
			var key := "%s/%s" % [element.platoon.get_slice("/p", 1), element.unit_type]
			(result.get_or_add(key, []) as Array).append(made.positions[i])
	return result


static func _plains() -> TacticalMap:
	# Company-sized open ground: the odd trees of open land are left out by a town's land cover.
	var grid := Fixtures.plains_grid(6)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.URBAN)
	return TacticalMap.from_grid(grid)


func _near(actual: float, expected: float, tolerance: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= tolerance, "%s: %f, not %f" % [message, actual, expected]
	)


func test_tanks_start_in_a_wedge() -> void:
	var places := _places(_plains(), _setup(&"m1a2_sepv3"))
	assert_eq(
		places["1/m1a2_sepv3"],
		[Vector2(0, 0), Vector2(-30, 50), Vector2(-30, -50), Vector2(-60, 100)]
	)
	# Platoon anchors 200 m apart, side by side.
	assert_eq(places["2/m1a2_sepv3"][0], Vector2(0, 200))
	assert_eq(places["3/m1a2_sepv3"][0], Vector2(0, -200))
	assert_eq(places["4/m1a2_sepv3"][0], Vector2(0, 400))


func test_carriers_start_in_a_line_with_their_squads_behind() -> void:
	var places := _places(_plains(), _setup(&"pl_mech_infantry"))
	assert_eq(places["1/rosomak"], [Vector2(0, 0), Vector2(0, 60), Vector2(0, -60)])
	assert_eq(places["1/pl_mech_infantry"], [Vector2(-20, 0), Vector2(-20, 60), Vector2(-20, -60)])
	assert_eq(places["2/rosomak"][0], Vector2(0, 200))


func test_launchers_and_guns_start_in_a_column() -> void:
	for type: StringName in [&"homar_k", &"k9_thunder"]:
		var places := _places(_plains(), _setup(type))
		assert_eq(places["1/%s" % type], [Vector2(0, 0), Vector2(-40, 0), Vector2(-80, 0)])


func test_the_formation_faces_the_enemy() -> void:
	var setup := _setup(&"homar_k")
	setup.companies[1].position = Vector2(0, -1100)
	var places := _places(_plains(), setup)
	assert_eq(places["1/homar_k"], [Vector2(0, 0), Vector2(0, 40), Vector2(0, 80)])


func test_a_taken_place_moves_to_the_nearest_ring() -> void:
	# A house over the leader, a row of trees and a pond across the wedge.
	for at: Vector2 in [
		Rules.HOUSE.get_center(), Vector2(Rules.ROW_X, 0), Vector2(Rules.POND.position.x + 25, 0)
	]:
		var map := Rules.map(Fixtures.plains_grid(6))
		var setup := _setup(&"m1a2_sepv3", at)
		var plan := CompanyExpansion.plan(setup)
		var made := PlatoonFormation.deploy(map, setup, plan.elements)
		assert_eq(made.error, "")
		assert_eq(made.positions.size(), plan.elements.size())
		var clear := PlacementRules.of_map(map)
		var offsets := PlatoonFormation.slots(plan.elements, ExpansionRules.shipped())
		for i in made.positions.size():
			var p := made.positions[i]
			assert_true(clear.is_clear(p, 6.0), "%s of %s" % [p, at])
			if plan.elements[i].company_index == 0:
				var forward := PlatoonFormation.facing(setup, 0)
				var right := Vector2(-forward.y, forward.x)
				var slot := at + right * offsets[i].x + forward * offsets[i].y
				var off := p.distance_to(slot)
				assert_true(off <= 100.1, "%.1f m from its slot" % off)
				_near(off, roundf(off / 10.0) * 10.0, 0.05, "on a ring of 10 m")
		assert_true(made.positions[0] != at, "the leader's place is taken")
		assert_eq(PlatoonFormation.deploy(map, setup, plan.elements).positions, made.positions)


func test_beyond_the_rings_the_nearest_free_point_of_the_zone() -> void:
	var grid := Fixtures.plains_grid(6)
	var water := WaterGeometry.new()
	Fixtures._water_polygon(
		water, [Fixtures.rect_ring(Vector2(-160, -160), Vector2(160, 160))], 90.0
	)
	grid.set_water(water)
	var map := TacticalMap.from_grid(grid)
	var setup := _setup(&"homar_k")
	var plan := CompanyExpansion.plan(setup)
	var made := PlatoonFormation.deploy(map, setup, plan.elements)
	assert_eq(made.error, "")
	var leader := made.positions[0]
	assert_true(leader.length() > 160.0 and leader.length() < 190.0, "%s" % leader)


func test_a_zone_without_room_is_a_setup_error() -> void:
	var grid := Fixtures.plains_grid(6)
	var water := WaterGeometry.new()
	Fixtures._water_polygon(
		water, [Fixtures.rect_ring(Vector2(-450, -450), Vector2(450, 450))], 90.0
	)
	grid.set_water(water)
	var setup := _setup(&"homar_k")
	var plan := CompanyExpansion.plan(setup)
	var made := PlatoonFormation.deploy(TacticalMap.from_grid(grid), setup, plan.elements)
	assert_eq(made.error, "no_deploy_slot")
	assert_eq(made.positions.size(), 0)


func test_shipped_battles_start_clear_and_can_be_deployed_by_hand() -> void:
	var setup := Scenario.suwalki_battle_setup(5)
	setup.vehicle_level = true
	var state := Scenario.from_setup(setup)
	for unit in state.living_units():
		var clearance := PlacementRules.clearance_m(unit.definition)
		var blocker := PlacementRules.ground_blocker(state.map, unit.position, clearance)
		assert_eq(blocker, &"", "unit %d" % unit.id)
	for player in 2:
		assert_true(DeploymentArea.of_player(state, player) != null)
	var game := GameSimulation.new(state)
	assert_true(game.execute(BeginDeploymentCommand.new([0] as Array[int], true)))
	var places := {}
	for unit in state.units_of(0):
		places[unit.id] = unit.position
	assert_true(game.execute(PlaceRemainingCommand.new()))
	for unit in state.units_of(0):
		assert_eq(unit.position, places[unit.id], "Place for me keeps the formation")


func test_the_numbers_come_from_data() -> void:
	var rules := ExpansionRules.shipped()
	assert_eq([rules.wedge_side_m, rules.wedge_back_m, rules.line_side_m], [50, 30, 60])
	assert_eq([rules.squad_back_m, rules.column_step_m, rules.platoon_spacing_m], [20, 40, 200])
	assert_eq([rules.slot_ring_m, rules.slot_search_m], [10, 100])
	var bad := rules.duplicate() as ExpansionRules
	bad.slot_ring_m = 0
	assert_true(bad.problem() != "")
