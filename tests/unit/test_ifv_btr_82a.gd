extends TestCase
## TASK-286 (GDD "Vehicle-level battle units", "Single-unit rules" → IFV derivation, "Losses back"):
## the BTR-82A as a battle unit of its own – data, the Russian roster, the motor rifle TO&E pairs
## fielded in the expanded battle and losses back counting the real carriers.

const BTR := preload("res://data/units/btr_82a.tres")
const SQUAD := preload("res://data/units/ru_motor_rifle.tres")
## Setup indices of the Russian motor rifle companies in the Suwałki battle.
const MOTOR_RIFLE: Array[int] = [4, 6, 7, 8]


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


static func _expanded_suwalki(seed_value := 5) -> BattleSetup:
	var setup := Scenario.suwalki_battle_setup(seed_value)
	setup.vehicle_level = true
	return setup


## Units of setup company `index`, ascending id (= spawn order: squad, its BTR-82A, …).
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


## Sets the HPs of the squads and the BTR-82As of `units` (in id order).
static func _set_hps(units: Array[Unit], squad_hps: Array, ifv_hps: Array) -> void:
	var squads := _of_type(units, &"ru_motor_rifle")
	var ifvs := _of_type(units, &"btr_82a")
	for i in squads.size():
		squads[i].hp = squad_hps[i]
	for i in ifvs.size():
		ifvs[i].hp = ifv_hps[i]


# --- data ------------------------------------------------------------------------------------


func test_btr_82a_data() -> void:
	assert_eq(BTR.id, &"btr_82a")
	assert_eq(BTR.display_name, "BTR-82A")
	assert_eq(BTR.short_name, "BTR")
	assert_eq(BTR.unit_class, &"ifv")
	assert_eq(BTR.mobility, &"wheeled")
	assert_eq([BTR.element_hp, BTR.move_points, BTR.attack, BTR.defense], [2, 4, 5, 2])
	assert_eq([BTR.effective_range_m, BTR.max_range_m, BTR.min_range_m], [1500, 3000, 0])
	assert_eq(BTR.fire_mode, UnitDefinition.FIRE_DIRECT)
	assert_eq(BTR.element_shots, 2)
	assert_eq(BTR.damaged_effect, UnitDefinition.EFFECT_MOVE_MINUS_1)
	assert_eq(BTR.footprint_radius_m, 5)
	assert_eq(BTR.max_hp, 2, "never a company type: company max_hp = element HP")
	assert_eq(ExpansionRules.shipped().weight_of(BTR), 1)
	assert_eq(ExpansionRules.shipped().weight_of(SQUAD), 2)


func test_russia_fields_the_btr_82a() -> void:
	var russia := FactionRegistry.get_faction(&"russia")
	assert_eq(russia.find_unit(&"btr_82a"), BTR)
	assert_false(BTR in russia.default_force, "never a company of the default force")
	assert_true(FactionRegistry.get_faction(&"poland").find_unit(&"btr_82a") == null)


func test_damaged_btr_82a_loses_one_move() -> void:
	var state := Scenario.from_setup(_expanded_suwalki())
	var btr := _of_type(_company_units(state, MOTOR_RIFLE[0]), &"btr_82a")[0]
	assert_false(VehicleCombat.is_damaged(btr))
	assert_eq(VehicleCombat.move_points(state, btr), 4)
	btr.hp = 1
	assert_true(VehicleCombat.is_damaged(btr))
	assert_eq(VehicleCombat.move_points(state, btr), 3)
	assert_eq(VehicleCombat.shots_at(btr.definition, btr.hp), 2, "an IFV keeps its 2 shots")


# --- expansion -------------------------------------------------------------------------------


func test_default_battle_pairs_every_russian_squad_with_a_btr_82a() -> void:
	var state := Scenario.from_setup(_expanded_suwalki())
	assert_true(state != null)
	var russians := state.units_of(1)
	assert_eq(_of_type(russians, &"ru_motor_rifle").size(), 12)
	assert_eq(_of_type(russians, &"btr_82a").size(), 12)
	# 24 motor rifle units + 3 T-72B3 + 2 Uragan (GDD worked result, per-side k).
	assert_eq(russians.size(), 29)
	for index in MOTOR_RIFLE:
		var units := _company_units(state, index)
		assert_eq(units.size(), 6)
		for i in range(0, units.size(), 2):
			assert_eq(units[i].definition.id, &"ru_motor_rifle")
			assert_eq(units[i + 1].definition.id, &"btr_82a")
			assert_eq(units[i + 1].hp, 2)
			assert_eq(units[i + 1].platoon, units[i].platoon, "a pair shares its platoon")


func test_full_strength_company_at_k_1_has_the_command_btr() -> void:
	var setup := BattleSetup.new()
	setup.factions = [&"poland", &"russia"] as Array[StringName]
	setup.vehicle_level = true
	setup.unit_cap = 60
	var company := BattleSetup.Company.new()
	company.player = 1
	company.unit_type = &"ru_motor_rifle"
	company.strength = SQUAD.max_hp
	setup.companies.append(company)
	setup.conditions.append(BattleSetup.Conditions.new())
	setup.conditions.append(BattleSetup.Conditions.new())
	var elements := CompanyExpansion.fieldable(CompanyExpansion.plan(setup).elements)
	assert_eq(elements.size(), 19)
	var btrs := 0
	for element in elements:
		if element.unit_type == &"btr_82a":
			btrs += 1
	assert_eq(btrs, 10, "9 paired + 1 command BTR-82A")
	var last := elements[elements.size() - 1]
	assert_eq(last.unit_type, &"btr_82a")
	assert_eq(last.platoon, "%s/p4" % CompanyExpansion.company_key(setup, 0))


func test_flag_off_has_no_btr_82a() -> void:
	var state := Scenario.from_setup(Scenario.suwalki_battle_setup(5))
	assert_eq(state.units.size(), 10)
	for unit: Unit in state.units.values():
		assert_true(unit.definition.id != &"btr_82a")


# --- losses back with the real carriers (GDD "Losses back" worked examples) --------------------


## The GDD examples are of 5 pairs; cap 50 gives a motor rifle company k = 50 / 92 -> 5 pairs.
static func _five_pair_setup() -> BattleSetup:
	var setup := _expanded_suwalki()
	setup.unit_cap = 50
	return setup


## Checks [squad HPs, BTR-82A HPs, strength back] of the first motor rifle company.
func _check_losses_back(setup: BattleSetup, cases: Array) -> void:
	var index := MOTOR_RIFLE[0]
	for case: Array in cases:
		var state := Scenario.from_setup(setup)
		var units := _company_units(state, index)
		assert_eq(_of_type(units, &"ru_motor_rifle").size(), case[0].size())
		assert_eq(_of_type(units, &"btr_82a").size(), case[1].size())
		_set_hps(units, case[0], case[1])
		var result := BattleResult.from_battle(setup, state)
		assert_eq(result.companies[index].strength_end, case[2], str(case))
		assert_eq(BattleResult.company_strengths(setup, state)[index], case[2], str(case))


func test_losses_back_matches_the_gdd_examples() -> void:
	var setup := _five_pair_setup()
	assert_eq(setup.companies[MOTOR_RIFLE[0]].strength, 10)
	var cases := [
		[[4, 4, 4, 4, 4], [2, 2, 2, 2, 2], 10],
		[[4, 4, 4, 4, 2], [2, 2, 1, 0, 0], 8],  # (a) 10 x 11.5 / 15
		[[4, 4, 4, 4, 4], [0, 0, 0, 0, 0], 7],  # (b) 10 x 10 / 15
		[[0, 0, 0, 0, 0], [2, 2, 2, 2, 2], 3],  # (c) 10 x 5 / 15
		[[0, 0, 0, 0, 0], [1, 0, 0, 0, 0], 1],  # (d) 0.33 -> floor 1
		[[0, 0, 0, 0, 0], [0, 0, 0, 0, 0], 0],  # (e) destroyed
	]
	_check_losses_back(setup, cases)


func test_losses_back_of_a_company_entering_at_5() -> void:
	var setup := _five_pair_setup()
	setup.companies[MOTOR_RIFLE[0]].strength = 5
	# 5 pairs at 5 / 10 -> 3 pairs (sum of weights 9); one squad destroyed: 5 x 7 / 9 = 3.89 -> 4.
	_check_losses_back(setup, [[[4, 4, 4], [2, 2, 2], 5], [[4, 4, 0], [2, 2, 2], 4]])


func test_losses_back_in_the_default_battle() -> void:
	# 3 pairs, sum of weights 9.
	var cases := [
		[[4, 4, 4], [2, 2, 2], 10],
		[[4, 4, 0], [2, 2, 2], 8],  # 10 x 7 / 9 = 7.78
		[[4, 4, 4], [0, 0, 0], 7],  # 10 x 6 / 9 = 6.67
		[[0, 0, 0], [2, 2, 2], 3],  # 10 x 3 / 9 = 3.33
	]
	_check_losses_back(_expanded_suwalki(), cases)
