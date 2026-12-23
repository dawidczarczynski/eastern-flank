extends TestCase
## TASK-281 (ADR 0046, GDD "Units" → "Vehicle-level battle units"): TO&E data, the cap factor k
## (per side / per battle), unit counts, strength scaling, platoons and the deterministic
## expansion plan of CompanyExpansion.

const Fixtures := preload("res://tests/fixtures.gd")
const PL_RU: Array[StringName] = [&"poland", &"russia"]


## A setup with every company at full strength (unless `strengths` says otherwise, by setup
## index), no map: `forces[player]` = the company unit definitions of that player.
static func _setup(forces: Array, cap: int, strengths := {}) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.factions = PL_RU.duplicate()
	setup.vehicle_level = true
	setup.unit_cap = cap
	for player in forces.size():
		setup.conditions.append(BattleSetup.Conditions.new())
		for definition: UnitDefinition in forces[player]:
			var company := BattleSetup.Company.new()
			company.player = player
			company.unit_type = definition.id
			company.strength = strengths.get(setup.companies.size(), definition.max_hp)
			setup.companies.append(company)
	return setup


static func _default_battle(cap := 32, strengths := {}) -> BattleSetup:
	return _setup(
		[
			FactionRegistry.get_faction(&"poland").default_force,
			FactionRegistry.get_faction(&"russia").default_force
		],
		cap,
		strengths
	)


static func _contact(pl_formation: String, ru_formation: String) -> BattleSetup:
	var pl := load("res://data/formations/%s.tres" % pl_formation) as FormationDefinition
	var ru := load("res://data/formations/%s.tres" % ru_formation) as FormationDefinition
	return _setup([pl.companies, ru.companies], 60)


static func _per_battle() -> ExpansionRules:
	var rules := ExpansionRules.shipped().duplicate() as ExpansionRules
	rules.k_mode = ExpansionRules.K_PER_BATTLE
	return rules


## Planned units (IFVs included) of `player`.
static func _count(plan: CompanyExpansion.Plan, player: int) -> int:
	var n := 0
	for element in plan.elements:
		if element.player == player:
			n += 1
	return n


## Planned units of setup company `index`.
static func _company(plan: CompanyExpansion.Plan, index: int) -> Array[CompanyExpansion.Element]:
	var result: Array[CompanyExpansion.Element] = []
	for element in plan.elements:
		if element.company_index == index:
			result.append(element)
	return result


static func _types(elements: Array[CompanyExpansion.Element]) -> Dictionary:
	var counts := {}
	for element in elements:
		counts[element.unit_type] = counts.get(element.unit_type, 0) + 1
	return counts


# --- data -----------------------------------------------------------------------------------


func test_toe_data_matches_the_gdd_table() -> void:
	var expected := {
		&"pl_mech_infantry": [19, 3, &"rosomak"],
		&"ru_motor_rifle": [19, 3, &"btr_82a"],
		&"m1a2_sepv3": [14, 4, &""],
		&"t72b3": [10, 3, &""],
		&"homar_k": [6, 3, &""],
		&"bm27_uragan": [6, 3, &""],
		&"k9_thunder": [6, 3, &""],
		&"2s19_msta_s": [6, 3, &""],
	}
	for id: StringName in expected:
		var toe := CompanyToe.find(id)
		assert_true(toe != null, "TO&E of %s" % id)
		if toe == null:
			continue
		assert_eq(toe.problem(), "", String(id))
		assert_eq(toe.company_unit, id)
		assert_eq(toe.real_total(), expected[id][0], "real total of %s" % id)
		assert_eq(toe.platoon_size, expected[id][1], "platoon size of %s" % id)
		assert_eq(toe.command_unit, expected[id][2], "command unit of %s" % id)
	var mech := CompanyToe.find(&"pl_mech_infantry")
	assert_eq(mech.parts.size(), 1)
	assert_eq(mech.parts[0].unit, &"pl_mech_infantry")
	assert_eq(mech.parts[0].count, 9)
	assert_eq(mech.parts[0].pair_with, &"rosomak")
	assert_true(CompanyToe.find(&"no_such_unit") == null)


func test_every_unit_has_a_toe() -> void:
	for file in DirAccess.get_files_at("res://data/units"):
		if not file.ends_with(".tres"):
			continue
		var definition := load("res://data/units/" + file) as UnitDefinition
		if definition.unit_class == &"ifv":
			# A carrier is part of its squads' company, never a company type (TASK-284).
			assert_true(CompanyToe.find(definition.id) == null, "no TO&E of %s" % definition.id)
			continue
		assert_true(CompanyToe.find(definition.id) != null, "TO&E of %s" % definition.id)


func test_expansion_rules_data() -> void:
	var rules := ExpansionRules.shipped()
	assert_eq(rules.problem(), "")
	assert_eq(rules.k_mode, ExpansionRules.K_PER_SIDE)
	assert_eq(rules.scenario_unit_cap, 32)
	assert_eq(rules.contact_unit_cap, 60)
	assert_eq(rules.squad_weight, 2)
	assert_eq(rules.carrier_weight, 1)
	assert_eq(rules.other_weight, 1)
	var bad := rules.duplicate() as ExpansionRules
	bad.k_mode = &"sideways"
	assert_true(bad.problem() != "")


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


func test_flag_is_off_by_default_and_caps_come_from_data() -> void:
	assert_false(BattleSetup.vehicle_level_default, "no test leaks the dev flag")
	var setup := BattleSetup.new()
	assert_false(setup.vehicle_level)
	# 0 = the rules' scenario cap, resolved only when a battle expands.
	assert_eq(setup.unit_cap, 0)
	assert_eq(setup.effective_unit_cap(ExpansionRules.shipped()), 32)
	setup.unit_cap = 20
	assert_eq(setup.effective_unit_cap(ExpansionRules.shipped()), 20)
	assert_false(Scenario.suwalki_battle_setup(1).vehicle_level)
	var contact := Scenario.contact_battle_setup(1)
	assert_false(contact.vehicle_level)
	assert_eq(contact.unit_cap, 0, "flag off: the expansion rules are not read")


# --- the cap factor and the worked results ----------------------------------------------------


func test_default_battle_per_side() -> void:
	var plan := CompanyExpansion.plan(_default_battle())
	assert_eq(plan.error, "")
	assert_eq(_count(plan, 0), 31)
	assert_eq(_count(plan, 1), 29)
	assert_true(absf(plan.k[0] - 32.0 / 58.0) < 1e-6)
	assert_true(absf(plan.k[1] - 32.0 / 92.0) < 1e-6)
	# Poland: squad, Abrams, squad, Homar-K -> 5 + 5 pairs, 8 Abrams, 3 Homar-K.
	assert_eq(_types(_company(plan, 0)), {&"pl_mech_infantry": 5, &"rosomak": 5})
	assert_eq(_types(_company(plan, 1)), {&"m1a2_sepv3": 8})
	assert_eq(_types(_company(plan, 2)), {&"pl_mech_infantry": 5, &"rosomak": 5})
	assert_eq(_types(_company(plan, 3)), {&"homar_k": 3})
	# Russia: 4 motor rifle companies of 3 + 3, 3 T-72B3, 2 Uragan.
	assert_eq(_types(_company(plan, 4)), {&"ru_motor_rifle": 3, &"btr_82a": 3})
	assert_eq(_types(_company(plan, 5)), {&"t72b3": 3})
	assert_eq(_types(_company(plan, 9)), {&"bm27_uragan": 2})


func test_contact_battalions_per_side_at_cap_60() -> void:
	var plan := CompanyExpansion.plan(_contact("pl_mech_battalion", "ru_motor_rifle_battalion"))
	assert_eq(_count(plan, 0), 59)
	assert_eq(_count(plan, 1), 58)
	assert_eq(_types(_company(plan, 7)), {&"ru_motor_rifle": 6, &"btr_82a": 6})
	assert_eq(_types(_company(plan, 13)), {&"bm27_uragan": 4})
	plan = CompanyExpansion.plan(_contact("pl_tank_battalion", "ru_tank_battalion"))
	assert_eq(_count(plan, 0), 60)
	assert_eq(_count(plan, 1), 56)
	assert_eq(_types(_company(plan, 0)), {&"m1a2_sepv3": 10})
	assert_eq(_types(_company(plan, 4)), {&"pl_mech_infantry": 6, &"rosomak": 6})
	assert_eq(_types(_company(plan, 5)), {&"k9_thunder": 4})
	assert_eq(_types(_company(plan, 7)), {&"t72b3": 7})
	assert_eq(_types(_company(plan, 13)), {&"2s19_msta_s": 4})


func test_per_battle_variant() -> void:
	var plan := CompanyExpansion.plan(_default_battle(), _per_battle())
	assert_eq(_count(plan, 0), 19)
	assert_eq(_count(plan, 1), 29)
	assert_true(absf(plan.k[0] - plan.k[1]) < 1e-9)
	assert_eq(_types(_company(plan, 0)), {&"pl_mech_infantry": 3, &"rosomak": 3})
	assert_eq(_types(_company(plan, 1)), {&"m1a2_sepv3": 5})
	assert_eq(_types(_company(plan, 3)), {&"homar_k": 2})
	plan = CompanyExpansion.plan(
		_contact("pl_mech_battalion", "ru_motor_rifle_battalion"), _per_battle()
	)
	assert_eq(_count(plan, 0), 59)
	assert_eq(_count(plan, 1), 48)
	assert_eq(_types(_company(plan, 7)), {&"ru_motor_rifle": 5, &"btr_82a": 5})
	assert_eq(_types(_company(plan, 10)), {&"t72b3": 5})
	assert_eq(_types(_company(plan, 13)), {&"bm27_uragan": 3})


func test_over_the_cap_lowers_k_until_it_fits() -> void:
	var mech := FactionRegistry.get_faction(&"poland").find_unit(&"pl_mech_infantry")
	var tanks := FactionRegistry.get_faction(&"russia").find_unit(&"t72b3")
	# 3 x 19 = 57 real, k = 10 / 57 = 0.175 -> 9 x k = 1.58 -> 2 pairs = 12 > 10; lowered to
	# k < 1.5 / 9 -> 1 pair per company = 6.
	var plan := CompanyExpansion.plan(_setup([[mech, mech, mech], [tanks]], 10))
	assert_eq(_count(plan, 0), 6)
	assert_true(plan.k[0] < 1.5 / 9.0)
	assert_true(plan.k[0] > 1.5 / 9.0 - 0.011)
	# Every part at 1 and still over the cap: it stops there (Russia: 10 x 3 / 10 = 3 fits).
	plan = CompanyExpansion.plan(_setup([[mech, mech, mech], [tanks]], 3))
	assert_eq(_count(plan, 0), 6)
	assert_eq(_count(plan, 1), 3)


func test_command_unit_only_at_k_1_and_full_strength() -> void:
	var mech := FactionRegistry.get_faction(&"poland").find_unit(&"pl_mech_infantry")
	var tanks := FactionRegistry.get_faction(&"russia").find_unit(&"t72b3")
	var plan := CompanyExpansion.plan(_setup([[mech], [tanks]], 32))
	assert_eq(plan.k[0], 1.0)
	assert_eq(_types(_company(plan, 0)), {&"pl_mech_infantry": 9, &"rosomak": 10})
	assert_eq(_count(plan, 1), 10)
	# Strength 9 / 10: 9 x 0.9 = 8.1 -> 8 pairs, no command vehicle.
	plan = CompanyExpansion.plan(_setup([[mech], [tanks]], 32, {0: 9}))
	assert_eq(_types(_company(plan, 0)), {&"pl_mech_infantry": 8, &"rosomak": 8})


func test_below_strength_scales_the_company() -> void:
	# Abrams n 8 at 5 / 10 -> 4; mechanised 5 pairs at 5 / 10 -> 3 pairs, at 1 / 10 -> 1 pair;
	# T-72B3 n 3 at 3 / 8 -> 1. k is unchanged (it counts the real totals).
	var plan := CompanyExpansion.plan(_default_battle(32, {0: 5, 1: 5, 2: 1, 5: 3}))
	assert_eq(_types(_company(plan, 0)), {&"pl_mech_infantry": 3, &"rosomak": 3})
	assert_eq(_types(_company(plan, 1)), {&"m1a2_sepv3": 4})
	assert_eq(_types(_company(plan, 2)), {&"pl_mech_infantry": 1, &"rosomak": 1})
	assert_eq(_types(_company(plan, 5)), {&"t72b3": 1})
	assert_true(absf(plan.k[0] - 32.0 / 58.0) < 1e-6)


func test_round_half_up() -> void:
	assert_eq(CompanyExpansion.round_half_up(2.5), 3)
	assert_eq(CompanyExpansion.round_half_up(2.4999), 2)
	assert_eq(CompanyExpansion.round_half_up(0.5), 1)
	assert_eq(CompanyExpansion.round_half_up(9.0 * (30.0 / 60.0)), 5)
	assert_eq(CompanyExpansion.round_half_up(0.0), 0)


# --- platoons ------------------------------------------------------------------------------


func test_platoons_at_k_1() -> void:
	var poland := FactionRegistry.get_faction(&"poland")
	var russia := FactionRegistry.get_faction(&"russia")
	var setup := _setup(
		[
			[poland.find_unit(&"m1a2_sepv3"), poland.find_unit(&"pl_mech_infantry")],
			[russia.find_unit(&"t72b3")]
		],
		60
	)
	setup.companies[0].ref = "pl_tank_battalion/1"
	var plan := CompanyExpansion.plan(setup)
	assert_eq(
		_platoon_sizes(_company(plan, 0)),
		{
			"pl_tank_battalion/1/p1": 4,
			"pl_tank_battalion/1/p2": 4,
			"pl_tank_battalion/1/p3": 3,
			"pl_tank_battalion/1/p4": 3
		}
	)
	# 9 pairs in 3 platoons of 3 pairs, the command vehicle alone in p4.
	assert_eq(
		_platoon_sizes(_company(plan, 1)), {"s0c2/p1": 6, "s0c2/p2": 6, "s0c2/p3": 6, "s0c2/p4": 1}
	)
	var command := _company(plan, 1).back() as CompanyExpansion.Element
	assert_eq(command.unit_type, &"rosomak")
	assert_eq(command.platoon, "s0c2/p4")
	assert_eq(
		_platoon_sizes(_company(plan, 2)), {"s1c1/p1": 3, "s1c1/p2": 3, "s1c1/p3": 2, "s1c1/p4": 2}
	)
	for element in _company(plan, 0):
		assert_eq(element.company_key, "pl_tank_battalion/1")
	for element in _company(plan, 2):
		assert_eq(element.company_key, "s1c1")


func test_platoons_spread_evenly_and_pairs_stay_together() -> void:
	var plan := CompanyExpansion.plan(_default_battle())
	# 5 pairs, platoon size 3 -> 2 platoons: 3 pairs then 2 pairs; squad then its carrier.
	var mech := _company(plan, 0)
	assert_eq(_platoon_sizes(mech), {"s0c1/p1": 6, "s0c1/p2": 4})
	for i in range(0, mech.size(), 2):
		assert_eq(mech[i].unit_type, &"pl_mech_infantry")
		assert_eq(mech[i + 1].unit_type, &"rosomak")
		assert_eq(mech[i].platoon, mech[i + 1].platoon)
	assert_eq(_platoon_sizes(_company(plan, 1)), {"s0c2/p1": 4, "s0c2/p2": 4})
	assert_eq(_platoon_sizes(_company(plan, 3)), {"s0c4/p1": 3})
	assert_eq(_platoon_sizes(_company(plan, 9)), {"s1c6/p1": 2})


static func _platoon_sizes(elements: Array[CompanyExpansion.Element]) -> Dictionary:
	var sizes := {}
	for element in elements:
		sizes[element.platoon] = sizes.get(element.platoon, 0) + 1
	return sizes


# --- determinism and problems --------------------------------------------------------------


func test_plan_is_deterministic() -> void:
	var a := CompanyExpansion.plan(_contact("pl_mech_battalion", "ru_motor_rifle_battalion"))
	var b := CompanyExpansion.plan(_contact("pl_mech_battalion", "ru_motor_rifle_battalion"))
	assert_eq(a.elements.size(), b.elements.size())
	for i in a.elements.size():
		assert_eq(a.elements[i].to_dict(), b.elements[i].to_dict())


func test_unknown_company_type_is_a_plan_error() -> void:
	var setup := _default_battle()
	setup.companies[0].unit_type = &"no_such_unit"
	assert_true(CompanyExpansion.plan(setup).error != "")


func test_fieldable_drops_carriers_missing_from_the_roster() -> void:
	var setup := _default_battle()
	for element in CompanyExpansion.plan(setup).elements:
		assert_true(element.definition != null, String(element.unit_type))
	# Lithuania and Belarus reuse the squads without the carriers of Poland / Russia.
	setup.factions = [&"lithuania", &"belarus"] as Array[StringName]
	var plan := CompanyExpansion.plan(setup)
	for element in plan.elements:
		var carrier := element.unit_type in [&"rosomak", &"btr_82a"]
		assert_eq(element.definition == null, carrier, String(element.unit_type))
	assert_eq(plan.elements.size(), 60)
	assert_eq(CompanyExpansion.fieldable(plan.elements).size(), 38)
