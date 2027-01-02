extends TestCase
## TASK-285 (GDD "Vehicle-level battle units", "Single-unit rules" → IFV derivation, "Losses back"):
## the BMP-3 as a battle unit of its own and the TO&E variant `ru_motor_rifle_bmp_3` a formation
## may choose for its motor rifle companies – data, expansion, setup JSON, validation, the contact
## battle that carries it and losses back. Without the variant the company keeps its BTR-82As.

const Fixtures := preload("res://tests/fixtures.gd")

const Data := preload("res://tests/unit/test_contribution_data.gd")
const BMP := preload("res://data/units/bmp_3.tres")
const SQUAD := preload("res://data/units/ru_motor_rifle.tres")
const VARIANT := &"ru_motor_rifle_bmp_3"
## Setup indices of the two Russian motor rifle companies of `_suwalki()`.
const FIRST := 4
const SECOND := 5


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


## The default battle, vehicle-level, with a second motor rifle company in place of the first tank
## company; the first one has the variant.
static func _suwalki(cap := 0) -> BattleSetup:
	var setup := Scenario.suwalki_battle_setup(5)
	setup.vehicle_level = true
	setup.unit_cap = cap
	setup.companies[FIRST].toe = VARIANT
	setup.companies[SECOND].unit_type = &"ru_motor_rifle"
	setup.companies[SECOND].strength = SQUAD.max_hp
	return setup


## One full motor rifle company of player 1 with TO&E `toe`, no cap in the way (k = 1).
static func _one_company(toe: StringName) -> BattleSetup:
	var setup := BattleSetup.new()
	setup.factions = [&"poland", &"russia"] as Array[StringName]
	setup.vehicle_level = true
	setup.unit_cap = 60
	var company := BattleSetup.Company.new()
	company.player = 1
	company.unit_type = &"ru_motor_rifle"
	company.strength = SQUAD.max_hp
	company.toe = toe
	setup.companies.append(company)
	setup.conditions.append(BattleSetup.Conditions.new())
	setup.conditions.append(BattleSetup.Conditions.new())
	return setup


static func _json(d: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(d))


## Unit type -> planned units of setup company `index`.
static func _types(plan: CompanyExpansion.Plan, index: int) -> Dictionary:
	var counts := {}
	for element in plan.elements:
		if element.company_index == index:
			counts[element.unit_type] = counts.get(element.unit_type, 0) + 1
	return counts


## Units of setup company `index`, ascending id (= spawn order: squad, its BMP-3, …).
static func _company_units(state: GameState, index: int) -> Array[Unit]:
	var result: Array[Unit] = []
	var ids: Array = state.units.keys()
	ids.sort()
	for id: int in ids:
		var unit: Unit = state.units[id]
		if unit.company_index == index:
			result.append(unit)
	return result


## A Russian formation of one motor rifle and one tank company at (5, 0) with TO&E `toe`.
static func _placement(toe: StringName) -> FormationPlacement:
	var placement := Data.placement(&"ru", 1, Vector2i(5, 0))
	placement.definition.companies.push_front(SQUAD)
	placement.toe = toe
	return placement


static func _contact_setup(toe: StringName) -> BattleSetup:
	var state := Data.build(Data.definition(0))
	var ru := Formation.from_placement(_placement(toe))
	var pl := Formation.from_placement(Data.placement(&"pl", 0, Vector2i(4, 0)))
	state.formations.append(ru)
	state.formations.append(pl)
	return ContactRules._build_setup(state, ru, pl)


# --- data ------------------------------------------------------------------------------------


func test_bmp_3_data() -> void:
	assert_eq(BMP.id, &"bmp_3")
	assert_eq(BMP.display_name, "BMP-3")
	assert_eq(BMP.short_name, "BMP-3")
	assert_eq(BMP.unit_class, &"ifv")
	assert_eq(BMP.mobility, &"tracked")
	assert_eq([BMP.element_hp, BMP.move_points, BMP.attack, BMP.defense], [2, 5, 6, 2])
	assert_eq([BMP.effective_range_m, BMP.max_range_m, BMP.min_range_m], [1500, 3000, 0])
	assert_eq(BMP.fire_mode, UnitDefinition.FIRE_DIRECT)
	assert_eq(BMP.element_shots, 2)
	assert_eq(BMP.damaged_effect, UnitDefinition.EFFECT_MOVE_MINUS_1)
	assert_eq(BMP.footprint_radius_m, 5)
	assert_eq(BMP.max_hp, 2, "never a company type: company max_hp = element HP")
	assert_eq(BMP.move_sound, &"tracks")
	assert_eq(ExpansionRules.shipped().weight_of(BMP), 1)


func test_russia_fields_the_bmp_3() -> void:
	var russia := FactionRegistry.get_faction(&"russia")
	assert_eq(russia.find_unit(&"bmp_3"), BMP)
	assert_false(BMP in russia.default_force, "never a company of the default force")
	for other: StringName in [&"poland", &"belarus"]:
		assert_true(FactionRegistry.get_faction(other).find_unit(&"bmp_3") == null)


func test_tracked_ifv_leaves_track_marks() -> void:
	var path := PackedVector3Array([Vector3.ZERO, Vector3(1, 0, 0), Vector3(2, 0, 0)])
	var marks := GroundMarks.track_segments(path, BMP.unit_class, BMP.mobility)
	assert_false(marks.is_empty())
	for mark in marks:
		assert_eq(mark["kind"], GroundMarks.KIND_TRACK)
		assert_eq(mark["width"], EffectSizes.units(GroundMarks.IFV_TRACK_M))


# --- the variant's data ----------------------------------------------------------------------


func test_variant_has_the_structure_of_the_default() -> void:
	var base := CompanyToe.find(&"ru_motor_rifle")
	var variant := CompanyToe.find(VARIANT)
	assert_true(variant != null)
	assert_eq(variant.problem(), "")
	assert_eq(variant.company_unit, &"ru_motor_rifle")
	assert_eq(variant.real_total(), base.real_total())
	assert_eq(variant.platoon_size, base.platoon_size)
	assert_eq(variant.parts.size(), 1)
	assert_eq([variant.parts[0].unit, variant.parts[0].count], [&"ru_motor_rifle", 9])
	assert_eq([variant.parts[0].pair_with, variant.command_unit], [&"bmp_3", &"bmp_3"])
	assert_eq([base.parts[0].pair_with, base.command_unit], [&"btr_82a", &"btr_82a"])


func test_for_company_resolves_and_rejects() -> void:
	var base := CompanyToe.find(&"ru_motor_rifle")
	assert_eq(CompanyToe.for_company(&"ru_motor_rifle"), base)
	assert_eq(CompanyToe.for_company(&"ru_motor_rifle", VARIANT), CompanyToe.find(VARIANT))
	assert_true(CompanyToe.for_company(&"ru_motor_rifle", &"no_such_toe") == null)
	assert_true(CompanyToe.for_company(&"t72b3", VARIANT) == null, "TO&E of another company")
	assert_true(CompanyToe.for_company(&"bmp_3") == null, "a carrier is no company")


# --- expansion -------------------------------------------------------------------------------


func test_full_company_with_and_without_the_variant() -> void:
	var plan := CompanyExpansion.plan(_one_company(VARIANT))
	assert_eq(plan.error, "")
	assert_eq(_types(plan, 0), {&"ru_motor_rifle": 9, &"bmp_3": 10}, "9 paired + 1 command")
	assert_eq(CompanyExpansion.fieldable(plan.elements).size(), 19)
	assert_eq(plan.elements[18].unit_type, &"bmp_3")
	assert_eq(plan.elements[18].platoon, "s1c1/p4", "the command BMP-3 is alone")
	plan = CompanyExpansion.plan(_one_company(&""))
	assert_eq(_types(plan, 0), {&"ru_motor_rifle": 9, &"btr_82a": 10})


func test_plan_reports_a_bad_toe() -> void:
	for bad: StringName in [&"no_such_toe", &"t72b3"]:
		var plan := CompanyExpansion.plan(_one_company(bad))
		assert_true(plan.error.contains(String(bad)), plan.error)
		assert_true(plan.elements.is_empty())


func test_battle_mixes_both_company_types() -> void:
	var state := Scenario.from_setup(_suwalki())
	assert_true(state != null)
	assert_eq(state.units_of(1).size(), 29, "the variant does not change the unit count")
	var units := _company_units(state, FIRST)
	assert_eq(units.size(), 8)
	for i in range(0, units.size(), 2):
		assert_eq(units[i].definition.id, &"ru_motor_rifle")
		assert_eq(units[i + 1].definition, BMP)
		assert_eq(units[i + 1].platoon, units[i].platoon, "a pair shares its platoon")
	assert_eq(_company_units(state, SECOND)[1].definition.id, &"btr_82a")
	var bmp := units[1]
	assert_eq(VehicleCombat.move_points(state, bmp), 5)
	assert_eq(OrderRules.orders_for(bmp), [&"blind_fire"])
	bmp.hp = 1
	assert_eq(VehicleCombat.move_points(state, bmp), 4)
	assert_eq(VehicleCombat.shots_at(bmp.definition, bmp.hp), 2, "an IFV keeps its 2 shots")


func test_flag_off_ignores_the_variant() -> void:
	var setup := Scenario.suwalki_battle_setup(5)
	var before := Scenario.from_setup(setup).snapshot()
	setup.companies[FIRST].toe = VARIANT
	assert_eq(Scenario.from_setup(setup).snapshot(), before)


# --- setup JSON ------------------------------------------------------------------------------


func test_setup_round_trip_keeps_the_variant() -> void:
	var d := _json(_suwalki().to_dict())
	assert_eq(d["companies"][FIRST]["toe"], String(VARIANT))
	assert_false(d["companies"][SECOND].has("toe"), "written only when set")
	var loaded := BattleSetup.from_dict(d)
	assert_true(loaded != null)
	assert_eq(loaded.companies[FIRST].toe, VARIANT)
	assert_eq(loaded.companies[SECOND].toe, &"", "a setup without the key = the default")
	assert_eq(loaded.to_dict(), _suwalki().to_dict())


func test_setup_rejects_a_bad_toe() -> void:
	var good := _json(_suwalki().to_dict())
	for bad: Variant in ["no_such_toe", "t72b3", "", 3, null]:
		var d := good.duplicate(true)
		d["companies"][FIRST]["toe"] = bad
		assert_true(BattleSetup.from_dict(d) == null, "toe %s" % [bad])


# --- operation -------------------------------------------------------------------------------


func test_formation_gives_the_variant_to_its_matching_companies() -> void:
	var formation := Formation.from_placement(_placement(VARIANT))
	assert_eq(formation.companies[0].toe, VARIANT)
	assert_eq(formation.companies[1].toe, &"", "the tank company keeps its own TO&E")
	assert_eq(Formation.from_placement(_placement(&"")).companies[0].toe, &"")


func test_operation_validates_the_placement_toe() -> void:
	var cases := {&"": true, VARIANT: true, &"no_such_toe": false, &"pl_mech_infantry": false}
	for toe: StringName in cases:
		var op := Data.definition(1)
		op.countries[1].contribution[0] = _placement(toe)
		op.countries[1].contribution[0].coord = Vector2i(4, 0)
		assert_eq(Data.build(op) != null, cases[toe], "toe '%s'" % toe)


func test_contact_battle_carries_the_variant() -> void:
	BattleSetup.vehicle_level_default = true  # reset by after_each
	var setup := _contact_setup(VARIANT)
	assert_eq(setup.companies[0].toe, VARIANT)
	assert_eq(setup.companies[1].toe, &"")
	var loaded := BattleSetup.from_dict(_json(setup.to_dict()))
	assert_eq(loaded.to_dict(), setup.to_dict())
	assert_eq(
		_types(CompanyExpansion.plan(loaded), 0), {&"ru_motor_rifle": 9, &"bmp_3": 10}, "k = 1"
	)
	setup = _contact_setup(&"")
	assert_eq(_types(CompanyExpansion.plan(setup), 0), {&"ru_motor_rifle": 9, &"btr_82a": 10})


func test_contact_battle_without_the_flag_is_unchanged() -> void:
	assert_eq(_contact_setup(VARIANT).to_dict(), _contact_setup(&"").to_dict())


## TASK-308: in the shipped Suwalki Gap the 4th and 5th Motor Rifle Battalions ride the BMP-3, every
## other formation keeps its default TO&E.
func test_suwalki_gap_gives_the_bmp_3_to_two_battalions() -> void:
	var state := Operation.build(&"suwalki_gap", 1)
	var with_variant: Array[StringName] = []
	for formation in state.formations:
		for company in formation.companies:
			if company.toe != &"" and not with_variant.has(formation.id):
				with_variant.append(formation.id)
				assert_eq(company.toe, VARIANT, String(formation.id))
	with_variant.sort_custom(
		func(a: StringName, b: StringName) -> bool: return a.naturalnocasecmp_to(b) < 0
	)
	assert_eq(with_variant, [&"ru_mr_4", &"ru_mr_5"] as Array[StringName])


func test_contact_battles_of_the_two_battalions_field_the_bmp_3() -> void:
	for flag: bool in [true, false]:
		BattleSetup.vehicle_level_default = flag  # reset by after_each
		for id: StringName in [&"ru_mr_3", &"ru_mr_4", &"ru_mr_5"]:
			var state := Operation.build(&"suwalki_gap", 1)
			var ru := state.get_formation(id)
			var setup := ContactRules._build_setup(state, state.get_formation(&"pl_mech_4"), ru)
			var rides_bmp := false
			for company in setup.companies:
				rides_bmp = rides_bmp or company.toe == VARIANT
			assert_eq(rides_bmp, flag and id != &"ru_mr_3", "%s, flag %s" % [id, flag])
			if flag:
				var units := {}
				for index in setup.companies.size():
					units.merge(_types(CompanyExpansion.plan(setup), index))
				assert_eq(units.has(&"bmp_3"), id != &"ru_mr_3", "%s on the field" % id)
				assert_eq(units.has(&"btr_82a"), id == &"ru_mr_3", "%s keeps one kind" % id)


# --- losses back -----------------------------------------------------------------------------


func test_losses_back_counts_the_bmp_3s() -> void:
	# Cap 34 gives a motor rifle company 5 pairs (sum of weights 15), the GDD examples.
	var setup := _suwalki(34)
	var cases := [
		# [squad HPs, BMP-3 HPs, strength back]
		[[4, 4, 4, 4, 4], [2, 2, 2, 2, 2], 10],
		[[4, 4, 4, 4, 2], [2, 2, 1, 0, 0], 8],  # (a) 10 x 11.5 / 15
		[[4, 4, 4, 4, 4], [0, 0, 0, 0, 0], 7],  # (b) 10 x 10 / 15
		[[0, 0, 0, 0, 0], [2, 2, 2, 2, 2], 3],  # (c) 10 x 5 / 15
		[[0, 0, 0, 0, 0], [0, 0, 0, 0, 0], 0],  # (e) destroyed
	]
	var state := Scenario.from_setup(setup)
	var units := _company_units(state, FIRST)
	assert_eq(units.size(), 10)
	for case: Array in cases:
		for i in 5:
			units[2 * i].hp = case[0][i]
			assert_eq(units[2 * i + 1].definition, BMP)
			units[2 * i + 1].hp = case[1][i]
		var result := BattleResult.from_battle(setup, state)
		assert_eq(result.companies[FIRST].strength_end, case[2], str(case))
		assert_eq(result.companies[SECOND].strength_end, 10, "the BTR company is untouched")
