extends TestCase
## Scenario: the scenario battles built by name and the Suwalki battle's forces (its map and
## deployment are covered by test_real_map_battle.gd).

const Fixtures := preload("res://tests/fixtures.gd")


## Russia since TASK-131a: 4 squads, 1 T-72B3, 1 Uragan (GDD "Balance of the default battle").
func test_suwalki_battle_has_four_polish_and_six_russian_units() -> void:
	var state := Scenario.suwalki_battle(12345)
	assert_eq(state.units.size(), 10)
	assert_eq(state.units_of(0).size(), 4)
	assert_eq(state.units_of(1).size(), 6)


func test_suwalki_battle_has_one_rocket_artillery_per_player() -> void:
	var state := Scenario.suwalki_battle(12345)
	for player in 2:
		var artillery := 0
		for unit in state.units_of(player):
			if unit.definition.unit_class == &"mlrs":
				artillery += 1
		assert_eq(artillery, 1)


func test_units_on_open_ground_and_distinct_tiles() -> void:
	var state := Scenario.suwalki_battle(7)
	var seen: Dictionary = {}
	for unit: Unit in state.units.values():
		var t := state.map.grid().get_terrain(Fixtures.hex(unit.position))
		assert_true(t == Terrain.Type.PLAINS or t == Terrain.Type.FIELDS, str(unit.id))
		assert_false(seen.has(Fixtures.hex(unit.position)))
		seen[Fixtures.hex(unit.position)] = true


func test_unit_ids_follow_the_spawn_order() -> void:
	var state := Scenario.suwalki_battle(12345)
	for id in range(1, 11):
		assert_true(state.get_unit(id) != null)
	assert_eq(state.get_unit(4).definition.id, &"homar_k")
	assert_eq(state.get_unit(4).owner_id, 0)
	assert_eq(state.get_unit(5).owner_id, 1)
	assert_eq(state.get_unit(10).definition.id, &"bm27_uragan")


func test_suwalki_battle_assigns_poland_and_russia() -> void:
	var state := Scenario.suwalki_battle(12345)
	assert_eq(state.player_factions, [&"poland", &"russia"] as Array[StringName])
	assert_eq(state.faction_of(0).id, &"poland")
	assert_eq(state.faction_of(1).id, &"russia")


func test_suwalki_battle_with_swapped_factions() -> void:
	var state := Scenario.suwalki_battle(12345, [&"russia", &"poland"])
	assert_eq(state.faction_of(0).id, &"russia")
	assert_eq(state.faction_of(1).id, &"poland")
	assert_eq(state.units_of(0).size(), 6)
	assert_eq(state.units_of(1).size(), 4)


## Factions pick the units; the map stays the same.
func test_swapped_factions_keep_the_map() -> void:
	var a := Scenario.suwalki_battle(12345)
	var b := Scenario.suwalki_battle(12345, [&"russia", &"poland"])
	for c in a.map.grid().coords():
		assert_eq(a.map.grid().get_terrain(c), b.map.grid().get_terrain(c))


func test_every_spawned_unit_is_in_its_owners_roster() -> void:
	var state := Scenario.suwalki_battle(12345)
	for unit: Unit in state.units.values():
		assert_true(state.faction_of(unit.owner_id).has_unit(unit.definition), str(unit.id))


func test_player_with_unknown_faction_gets_no_units() -> void:
	# Expected engine output: push_error about the unknown faction.
	var state := Scenario.suwalki_battle(12345, [&"poland", &"atlantis"])
	assert_eq(state.units_of(0).size(), 4)
	assert_eq(state.units_of(1).size(), 0)


func test_suwalki_battle_has_an_operation_name() -> void:
	assert_eq(Scenario.suwalki_battle(12345).operation_name, Scenario.SUWALKI_OPERATION_NAME)


func test_replayed_match_keeps_the_operation_name() -> void:
	var record := MatchRecord.new()
	record.seed = 99
	var result := Replay.run(record)
	assert_eq(result["simulation"].state.operation_name, Scenario.SUWALKI_OPERATION_NAME)


func test_suwalki_battle_keeps_eliminate_and_no_turn_limit() -> void:
	var state := Scenario.suwalki_battle(12345)
	assert_eq(state.objectives.to_dict(), BattleObjectives.default_objectives().to_dict())
	assert_eq(state.objective_owners, [] as Array[int])
	assert_eq(state.snapshot()["objectives"], [])


func test_build_by_name() -> void:
	assert_eq(Scenario.NAMES, ["suwalki_battle"] as Array[String])
	assert_eq(
		Scenario.build("suwalki_battle", 3, FactionRegistry.DEFAULT_IDS).snapshot(),
		Scenario.suwalki_battle(3).snapshot()
	)
	for removed in [
		"default_battle", "objective_battle", "command_points_battle", "fire_support_battle"
	]:
		assert_true(Scenario.build(removed, 3, FactionRegistry.DEFAULT_IDS) == null, removed)
	assert_true(Scenario.build("atlantis", 3, FactionRegistry.DEFAULT_IDS) == null)


func test_a_setup_without_a_map_is_rejected() -> void:
	# Expected engine output: push_error "unknown map".
	var setup := Scenario.suwalki_battle_setup(1)
	setup.map_id = &""
	assert_true(Scenario.from_setup(setup) == null)
	assert_eq(BattleSetup.new().map_id, &"", "no map until one is named")


func test_from_setup_carries_position_bonus_per_player() -> void:
	var setup := Scenario.suwalki_battle_setup(1)
	setup.conditions[0].position_bonus = 1
	setup.conditions[1].position_bonus = -1
	var state := Scenario.from_setup(setup)
	assert_eq(state.position_bonus_per_player, [1, -1] as Array[int])
	assert_eq(Scenario.suwalki_battle(1).position_bonus_per_player, [0, 0] as Array[int])
