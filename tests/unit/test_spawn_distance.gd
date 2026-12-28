extends TestCase
## Turn-1 spawn distance with realistic weapon ranges (TASK-131a): no enemy pair starts within
## the 8-hex effective range of the tank guns, so the first turn is spent moving into position.

const Fixtures := preload("res://tests/fixtures.gd")
## The longest direct-fire effective range of the shipped units (tank guns, 2000 m).
const TANK_EFFECTIVE_HEXES := 8


func _closest_enemy_pair_m(state: GameState) -> float:
	var best := INF
	for a: Unit in state.units.values():
		for b: Unit in state.units.values():
			if a.owner_id < b.owner_id:
				best = minf(best, a.position.distance_to(b.position))
	return best


func test_tank_effective_range_is_the_longest_direct_one() -> void:
	var longest := 0
	for faction in FactionRegistry.all():
		for definition: UnitDefinition in faction.default_force:
			if not definition.is_indirect():
				longest = maxi(longest, definition.effective_hexes())
	assert_eq(longest, TANK_EFFECTIVE_HEXES)


func test_suwalki_battle_spawns_out_of_effective_range() -> void:
	for factions: Array[StringName] in [
		[&"poland", &"russia"] as Array[StringName], [&"russia", &"poland"] as Array[StringName]
	]:
		var state := Scenario.suwalki_battle(1, factions)
		assert_true(_closest_enemy_pair_m(state) > TANK_EFFECTIVE_HEXES * 250.0, str(factions))


func test_artillery_spawns_nearer_the_back_column() -> void:
	var setup := Scenario.suwalki_battle_setup(1)
	var width := ImportedMap.find(Scenario.SUWALKI_MAP_ID).width
	for company in setup.companies:
		var definition := FactionRegistry.get_faction(setup.factions[company.player]).find_unit(
			company.unit_type
		)
		var column := MapTiles.axial_to_offset(Fixtures.hex(company.position)).x
		var back := Scenario.SUWALKI_BACK_COLUMN
		var front := Scenario.SUWALKI_FRONT_COLUMN
		if company.player == 1:
			back = width - 1 - back
			front = width - 1 - front
		var near_back := absi(column - back) < absi(column - front)
		assert_eq(near_back, definition.is_indirect(), String(company.unit_type))
