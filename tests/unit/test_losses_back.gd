extends TestCase
## TASK-281 (ADR 0046, GDD "Losses back"): company strength from the units it entered with
## (CompanyExpansion.strength_back), the expanded battle start (Scenario.from_setup with the
## vehicle-level flag: deployment one unit per hex, platoons in the snapshot, the carriers
## fielded since TASK-284 / TASK-286)
## and the strengths BattleResult / AutoResolve.resolve_from report with the flag on.

const Fixtures := preload("res://tests/fixtures.gd")


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


static func _definition(unit_class: StringName, max_hp: int) -> UnitDefinition:
	var definition := UnitDefinition.new()
	definition.id = StringName("test_%s" % unit_class)
	definition.unit_class = unit_class
	definition.max_hp = max_hp
	definition.element_hp = max_hp
	return definition


## Units of `definition`, one per entry of `hps`.
static func _units(definition: UnitDefinition, hps: Array) -> Array[Unit]:
	var result: Array[Unit] = []
	for hp: int in hps:
		var unit := Unit.new(result.size() + 1, 0, definition, Fixtures.at(Vector2i.ZERO))
		unit.hp = hp
		result.append(unit)
	return result


static func _strength(s_in: int, groups: Array) -> int:
	var units: Array[Unit] = []
	for group: Array[Unit] in groups:
		units.append_array(group)
	return CompanyExpansion.strength_back(s_in, units)


# --- the formula -----------------------------------------------------------------------------


func test_all_weight_one_companies() -> void:
	var tank4 := _definition(&"tank", 4)
	var tank3 := _definition(&"tank", 3)
	# Abrams company 10: 5 full, 1 at 1 / 4, 2 destroyed -> 10 x 5.25 / 8 = 6.56 -> 7.
	assert_eq(_strength(10, [_units(tank4, [4, 4, 4, 4, 4, 1, 0, 0])]), 7)
	# T-72B3 company 8: 1 full, 1 at 1 / 3, 1 destroyed -> 8 x 1.33 / 3 = 3.56 -> 4.
	assert_eq(_strength(8, [_units(tank3, [3, 1, 0])]), 4)


func test_mechanised_company_weights_squads_two() -> void:
	var squad := _definition(&"infantry", 4)
	var ifv := _definition(&"ifv", 2)
	# s_in 10, 5 pairs, sum of weights 15.
	assert_eq(_strength(10, [_units(squad, [4, 4, 4, 4, 2]), _units(ifv, [2, 2, 1, 0, 0])]), 8)
	assert_eq(_strength(10, [_units(squad, [4, 4, 4, 4, 4]), _units(ifv, [0, 0, 0, 0, 0])]), 7)
	assert_eq(_strength(10, [_units(squad, [0, 0, 0, 0, 0]), _units(ifv, [2, 2, 2, 2, 2])]), 3)
	assert_eq(_strength(10, [_units(squad, [0, 0, 0, 0, 0]), _units(ifv, [1, 0, 0, 0, 0])]), 1)
	assert_eq(_strength(10, [_units(squad, [0, 0, 0, 0, 0]), _units(ifv, [0, 0, 0, 0, 0])]), 0)


func test_zero_losses_return_the_entry_strength() -> void:
	var squad := _definition(&"infantry", 4)
	var ifv := _definition(&"ifv", 2)
	# k = 1: 9 pairs + the command vehicle (sum of weights 28).
	var full := [
		_units(squad, [4, 4, 4, 4, 4, 4, 4, 4, 4]), _units(ifv, [2, 2, 2, 2, 2, 2, 2, 2, 2, 2])
	]
	assert_eq(_strength(10, full), 10)
	# Entered at 5 with 3 pairs (sum of weights 9): 5; one squad lost -> 5 x 7 / 9 = 3.89 -> 4.
	assert_eq(_strength(5, [_units(squad, [4, 4, 4]), _units(ifv, [2, 2, 2])]), 5)
	assert_eq(_strength(5, [_units(squad, [4, 4, 0]), _units(ifv, [2, 2, 2])]), 4)
	for s_in in range(1, 11):
		assert_eq(_strength(s_in, [_units(_definition(&"tank", 10), [10, 10, 10])]), s_in)


func test_no_units_is_zero() -> void:
	assert_eq(CompanyExpansion.strength_back(10, [] as Array[Unit]), 0)


# --- the expanded battle -----------------------------------------------------------------------


static func _expanded_suwalki(seed_value := 5) -> BattleSetup:
	var setup := Scenario.suwalki_battle_setup(seed_value)
	setup.vehicle_level = true
	return setup


func test_flag_on_expands_the_default_battle() -> void:
	var setup := _expanded_suwalki()
	var state := Scenario.from_setup(setup)
	assert_true(state != null)
	# Poland: 2 x (5 squads + 5 Rosomak), 8 Abrams, 3 Homar-K; Russia: 4 x (3 squads +
	# 3 BTR-82A), 3 T-72B3, 2 Uragan.
	assert_eq(state.units_of(0).size(), 31)
	assert_eq(state.units_of(1).size(), 29)
	var standing: Array[Unit] = []
	for unit: Unit in state.units.values():
		assert_true(unit.platoon.begins_with(unit.company_key + "/p"), unit.platoon)
		assert_true(unit.company_index >= 0)
		assert_eq(unit.company_key, CompanyExpansion.company_key(setup, unit.company_index))
		assert_eq(unit.hp, unit.definition.element_hp)
		for other in standing:
			var apart := unit.position.distance_to(other.position)
			assert_true(apart >= state.min_distance(unit, other), "room to stand")
		standing.append(unit)
		assert_true(state.map.grid().has_tile(Fixtures.hex(unit.position)))
	var first := state.snapshot()["units"][0] as Dictionary
	assert_eq(first["company"], "s0c1")
	assert_eq(first["platoon"], "s0c1/p1")
	# The first unit of each company stands on the company's tile.
	assert_eq(Fixtures.hex(state.get_unit(1).position), Fixtures.hex(setup.companies[0].position))


func test_flag_off_keeps_todays_battle() -> void:
	var state := Scenario.from_setup(Scenario.suwalki_battle_setup(5))
	assert_eq(state.units.size(), 10)
	var first := state.snapshot()["units"][0] as Dictionary
	assert_false(first.has("company"))
	assert_false(first.has("platoon"))


func test_expanded_battle_is_deterministic() -> void:
	var a := Scenario.from_setup(_expanded_suwalki(9))
	var b := Scenario.from_setup(_expanded_suwalki(9))
	assert_eq(a.snapshot(), b.snapshot())


func test_flag_survives_the_setup_json() -> void:
	var setup := _expanded_suwalki()
	setup.unit_cap = 40
	var d: Dictionary = JSON.parse_string(JSON.stringify(setup.to_dict()))
	var loaded := BattleSetup.from_dict(d)
	assert_true(loaded.vehicle_level)
	assert_eq(loaded.unit_cap, 40)
	var off := Scenario.suwalki_battle_setup(5).to_dict()
	assert_false(off.has("vehicle_level"))
	assert_false(off.has("unit_cap"))
	for bad_cap: int in [0, -5]:
		var capped := d.duplicate(true)
		capped["unit_cap"] = bad_cap
		assert_true(BattleSetup.from_dict(capped) == null, "unit_cap %d" % bad_cap)
	var default_cap := d.duplicate(true)
	default_cap.erase("unit_cap")
	assert_eq(BattleSetup.from_dict(default_cap).unit_cap, 0)
	d["vehicle_level"] = "yes"
	assert_true(BattleSetup.from_dict(d) == null)


func test_deploy_fails_on_a_map_too_small() -> void:
	var grid := HexGrid.new()
	for c: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1)]:
		grid.set_terrain(c, Terrain.Type.PLAINS)
	var map := TacticalMap.from_grid(grid)
	var rules := ExpansionRules.shipped().duplicate() as ExpansionRules
	rules.deploy_spacing_m = 240
	var setup := BattleSetup.new()
	setup.factions = [&"poland", &"russia"] as Array[StringName]
	var company := BattleSetup.Company.new()
	company.player = 0
	company.unit_type = &"homar_k"
	company.strength = 6
	setup.companies.append(company)
	setup.conditions.append(BattleSetup.Conditions.new())
	setup.conditions.append(BattleSetup.Conditions.new())
	setup.vehicle_level = true
	var plan := CompanyExpansion.plan(setup)
	assert_eq(plan.elements.size(), 6)
	assert_eq(CompanyExpansion.deploy(map, setup, plan.elements, rules).size(), 3)
	setup.unit_cap = 3
	plan = CompanyExpansion.plan(setup)
	var places := CompanyExpansion.deploy(map, setup, plan.elements, rules)
	assert_eq(places.size(), 3)
	assert_eq(places[0], Vector2.ZERO)


# --- results with the flag on ------------------------------------------------------------------


func test_result_reports_losses_back_strengths() -> void:
	var setup := _expanded_suwalki()
	var state := Scenario.from_setup(setup)
	var result := BattleResult.from_battle(setup, state)
	for i in setup.companies.size():
		assert_eq(result.companies[i].strength_end, setup.companies[i].strength)
	# Company 0 (5 squads of weight 2 + 5 Rosomak of weight 1): one squad lost -> 10 x 13 / 15 =
	# 8.67 -> 9. Company 1 (Abrams): all destroyed -> 0.
	var squads := _company_units(state, 0)
	squads[0].hp = 0
	for unit in _company_units(state, 1):
		unit.hp = 0
	result = BattleResult.from_battle(setup, state)
	assert_eq(result.companies[0].strength_end, 9)
	assert_eq(result.companies[1].strength_end, 0)
	assert_eq(result.companies[2].strength_end, 10)
	assert_eq(BattleResult.company_strengths(setup, state)[0], 9)


func test_resolve_from_starts_from_losses_back_strengths() -> void:
	var setup := _expanded_suwalki()
	var state := Scenario.from_setup(setup)
	for unit in _company_units(state, 1):
		unit.hp = 0
	var result := AutoResolve.resolve_from(setup, state)
	assert_true(result != null)
	assert_eq(result.resolution, BattleResult.CONCLUDED)
	assert_eq(result.companies.size(), setup.companies.size())
	assert_eq(result.companies[1].strength_end, 0)
	for company in result.companies:
		assert_true(company.strength_end <= company.strength_start)


static func _company_units(state: GameState, index: int) -> Array[Unit]:
	var result: Array[Unit] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = state.units[id]
		if unit.company_index == index:
			result.append(unit)
	return result


func test_flag_default_expands_the_contact_battle() -> void:
	BattleSetup.vehicle_level_default = true  # reset by after_each
	var setup := Scenario.contact_battle_setup(3)
	BattleSetup.vehicle_level_default = false
	assert_true(setup.vehicle_level)
	assert_eq(setup.unit_cap, 60)
	var state := Scenario.from_setup(setup)
	assert_true(state != null)
	# pl_mech_battalion: 4 x (5 squads + 5 Rosomak), 2 x 8 Abrams, 3 Homar-K;
	# ru_motor_rifle_battalion: 3 x (6 squads + 6 BTR-82A), 3 x 6 T-72B3, 4 Uragan.
	assert_eq(state.units_of(0).size(), 59)
	assert_eq(state.units_of(1).size(), 58)
	assert_false(BattleSetup.new().vehicle_level)
