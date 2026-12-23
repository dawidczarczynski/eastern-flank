extends TestCase
## TASK-284 (GDD "Vehicle-level battle units", "Single-unit rules" → IFV derivation, "Losses back"):
## the KTO Rosomak as a battle unit of its own – data, the Polish roster, the mechanised TO&E pairs
## fielded in the expanded battle and losses back counting the real IFVs.

const ROSOMAK := preload("res://data/units/rosomak.tres")
const SQUAD := preload("res://data/units/pl_mech_infantry.tres")


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


static func _expanded_suwalki(seed_value := 5) -> BattleSetup:
	var setup := Scenario.suwalki_battle_setup(seed_value)
	setup.vehicle_level = true
	return setup


## Units of setup company `index`, ascending id (= spawn order: squad, its Rosomak, …).
static func _company_units(state: GameState, index: int) -> Array[Unit]:
	var result: Array[Unit] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = state.units[id]
		if unit.company_index == index:
			result.append(unit)
	return result


static func _of_type(units: Array[Unit], type: StringName) -> Array[Unit]:
	var result: Array[Unit] = []
	for unit in units:
		if unit.definition.id == type:
			result.append(unit)
	return result


## Sets the HPs of the squads and the Rosomaks of `units` (in id order).
static func _set_hps(units: Array[Unit], squad_hps: Array, ifv_hps: Array) -> void:
	var squads := _of_type(units, &"pl_mech_infantry")
	var ifvs := _of_type(units, &"rosomak")
	for i in squads.size():
		squads[i].hp = squad_hps[i]
	for i in ifvs.size():
		ifvs[i].hp = ifv_hps[i]


# --- data ------------------------------------------------------------------------------------


func test_rosomak_data() -> void:
	assert_eq(ROSOMAK.id, &"rosomak")
	assert_eq(ROSOMAK.display_name, "KTO Rosomak")
	assert_eq(ROSOMAK.short_name, "ROSOM")
	assert_eq(ROSOMAK.unit_class, &"ifv")
	assert_eq(ROSOMAK.mobility, &"wheeled")
	assert_eq(
		[ROSOMAK.element_hp, ROSOMAK.move_points, ROSOMAK.attack, ROSOMAK.defense], [2, 4, 5, 2]
	)
	assert_eq(
		[ROSOMAK.effective_range_m, ROSOMAK.max_range_m, ROSOMAK.min_range_m], [1500, 3000, 0]
	)
	assert_eq(ROSOMAK.fire_mode, UnitDefinition.FIRE_DIRECT)
	assert_eq(ROSOMAK.element_shots, 2)
	assert_eq(ROSOMAK.damaged_effect, UnitDefinition.EFFECT_MOVE_MINUS_1)
	assert_eq(ROSOMAK.footprint_radius_m, 5)
	assert_eq(ROSOMAK.max_hp, 2, "never a company type: company max_hp = element HP")
	assert_eq(ExpansionRules.shipped().weight_of(ROSOMAK), 1)
	assert_eq(ExpansionRules.shipped().weight_of(SQUAD), 2)


func test_poland_fields_the_rosomak() -> void:
	var poland := FactionRegistry.get_faction(&"poland")
	assert_eq(poland.find_unit(&"rosomak"), ROSOMAK)
	assert_false(ROSOMAK in poland.default_force, "never a company of the default force")
	assert_true(FactionRegistry.get_faction(&"russia").find_unit(&"rosomak") == null)


func test_damaged_rosomak_loses_one_move() -> void:
	var state := Scenario.from_setup(_expanded_suwalki())
	var ifv := _of_type(_company_units(state, 0), &"rosomak")[0]
	assert_false(VehicleCombat.is_damaged(ifv))
	assert_eq(VehicleCombat.move_points(state, ifv), 4)
	ifv.hp = 1
	assert_eq(VehicleCombat.move_points(state, ifv), 3)
	assert_true(VehicleCombat.is_damaged(ifv))
	assert_eq(VehicleCombat.shots_at(ifv.definition, ifv.hp), 2, "an IFV keeps its 2 shots")


# --- expansion -------------------------------------------------------------------------------


func test_default_battle_pairs_every_polish_squad_with_a_rosomak() -> void:
	var setup := _expanded_suwalki()
	var state := Scenario.from_setup(setup)
	assert_true(state != null)
	var squads := 0
	var ifvs := 0
	for unit: Unit in state.units_of(0):
		if unit.definition.id == &"pl_mech_infantry":
			squads += 1
		elif unit.definition.id == &"rosomak":
			ifvs += 1
			assert_eq(unit.hp, 2)
	assert_eq([squads, ifvs], [10, 10], "20 mechanised units = 10 squads + 10 Rosomak")
	# 20 mechanised + 8 Abrams + 3 Homar-K (GDD worked result, per-side k).
	assert_eq(state.units_of(0).size(), 31)
	for index in [0, 2]:
		var units := _company_units(state, index)
		assert_eq(units.size(), 10)
		for i in range(0, units.size(), 2):
			assert_eq(units[i].definition.id, &"pl_mech_infantry")
			assert_eq(units[i + 1].definition.id, &"rosomak")
			assert_eq(units[i + 1].platoon, units[i].platoon, "a pair shares its platoon")


func test_full_strength_company_at_k_1_has_the_command_rosomak() -> void:
	var setup := BattleSetup.new()
	setup.factions = [&"poland", &"russia"] as Array[StringName]
	setup.vehicle_level = true
	setup.unit_cap = 60
	var company := BattleSetup.Company.new()
	company.player = 0
	company.unit_type = &"pl_mech_infantry"
	company.strength = SQUAD.max_hp
	setup.companies.append(company)
	setup.conditions.append(BattleSetup.Conditions.new())
	setup.conditions.append(BattleSetup.Conditions.new())
	var elements := CompanyExpansion.fieldable(CompanyExpansion.plan(setup).elements)
	assert_eq(elements.size(), 19)
	var ifvs := 0
	for element in elements:
		assert_true(element.definition != null)
		if element.unit_type == &"rosomak":
			ifvs += 1
	assert_eq(ifvs, 10, "9 paired + 1 command Rosomak")
	var last := elements[elements.size() - 1]
	assert_eq(last.unit_type, &"rosomak")
	assert_eq(last.platoon, "%s/p4" % CompanyExpansion.company_key(setup, 0))


func test_flag_off_has_no_rosomak() -> void:
	var state := Scenario.from_setup(Scenario.suwalki_battle_setup(5))
	assert_eq(state.units.size(), 10)
	for unit: Unit in state.units.values():
		assert_true(unit.definition.id != &"rosomak")


# --- losses back with the real IFVs (GDD "Losses back" worked examples) ----------------------


func test_losses_back_counts_the_rosomaks() -> void:
	var setup := _expanded_suwalki()
	assert_eq(setup.companies[0].strength, 10)
	var cases := [
		# [squad HPs, Rosomak HPs, strength back]
		[[4, 4, 4, 4, 4], [2, 2, 2, 2, 2], 10],
		[[4, 4, 4, 4, 2], [2, 2, 1, 0, 0], 8],  # (a) 10 x 11.5 / 15
		[[4, 4, 4, 4, 4], [0, 0, 0, 0, 0], 7],  # (b) 10 x 10 / 15
		[[0, 0, 0, 0, 0], [2, 2, 2, 2, 2], 3],  # (c) 10 x 5 / 15
		[[0, 0, 0, 0, 0], [1, 0, 0, 0, 0], 1],  # (d) 0.33 -> floor 1
		[[0, 0, 0, 0, 0], [0, 0, 0, 0, 0], 0],  # (e) destroyed
	]
	for case: Array in cases:
		var state := Scenario.from_setup(setup)
		_set_hps(_company_units(state, 0), case[0], case[1])
		var result := BattleResult.from_battle(setup, state)
		assert_eq(result.companies[0].strength_end, case[2], str(case))
		assert_eq(BattleResult.company_strengths(setup, state)[0], case[2], str(case))


func test_losses_back_of_a_company_entering_at_5() -> void:
	var setup := _expanded_suwalki()
	setup.companies[0].strength = 5
	var state := Scenario.from_setup(setup)
	var units := _company_units(state, 0)
	# 5 pairs at 5 / 10 -> 2.5 -> 3 pairs (sum of weights 9).
	assert_eq(_of_type(units, &"pl_mech_infantry").size(), 3)
	assert_eq(_of_type(units, &"rosomak").size(), 3)
	assert_eq(BattleResult.company_strengths(setup, state)[0], 5, "zero losses")
	_of_type(units, &"pl_mech_infantry")[2].hp = 0
	# One squad destroyed: 5 x 7 / 9 = 3.89 -> 4 (TASK-281 without the IFVs gave 3).
	assert_eq(BattleResult.company_strengths(setup, state)[0], 4)
