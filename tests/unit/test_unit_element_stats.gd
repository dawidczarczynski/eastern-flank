extends TestCase
## TASK-283 (GDD "Single-unit stats"): element HP, shots, damage effect and footprint of the eight
## company units, and the vehicle-level expansion using element_hp.

const UNITS_DIR := "res://data/units"
## id -> [element_hp, element_shots, damaged_effect, footprint_radius_m]
const TABLE := {
	&"m1a2_sepv3": [4, 2, &"shots_halved", 6],
	&"t72b3": [3, 2, &"shots_halved", 6],
	&"homar_k": [2, 2, &"shots_halved", 7],
	&"bm27_uragan": [2, 2, &"shots_halved", 6],
	&"k9_thunder": [3, 2, &"shots_halved", 7],
	&"2s19_msta_s": [3, 2, &"shots_halved", 7],
	&"pl_mech_infantry": [4, 2, &"shots_halved", 15],
	&"ru_motor_rifle": [4, 2, &"shots_halved", 15],
	&"rosomak": [2, 2, &"move_minus_1", 5],
	&"btr_82a": [2, 2, &"move_minus_1", 5],
	&"bmp_3": [2, 2, &"move_minus_1", 5],
}


func after_each() -> void:
	BattleSetup.vehicle_level_default = false


func _unit(id: StringName) -> UnitDefinition:
	return load("%s/%s.tres" % [UNITS_DIR, id]) as UnitDefinition


func test_values_match_the_gdd_table() -> void:
	for id: StringName in TABLE:
		var d := _unit(id)
		var row: Array = TABLE[id]
		assert_eq(d.element_hp, row[0], "%s element_hp" % id)
		assert_eq(d.element_shots, row[1], "%s element_shots" % id)
		assert_eq(d.damaged_effect, row[2], "%s damaged_effect" % id)
		assert_eq(d.footprint_radius_m, row[3], "%s footprint" % id)


func test_element_hp_follows_the_rule() -> void:
	for file in DirAccess.get_files_at(UNITS_DIR):
		if not file.ends_with(".tres"):
			continue
		var d := load(UNITS_DIR.path_join(file)) as UnitDefinition
		assert_true(d.element_hp >= 2 and d.element_hp <= 4, "%s HP 2-4" % d.id)
		if d.unit_class == &"ifv":
			# Never a company type (TASK-284): light armoured vehicle HP 2, company max_hp = 2.
			assert_eq([d.element_hp, d.max_hp], [2, 2], "%s IFV HP" % d.id)
			continue
		assert_eq(d.element_hp, CompanyExpansion.round_half_up(0.4 * d.max_hp), "%s HP rule" % d.id)


func test_company_fields_unchanged() -> void:
	assert_eq(_unit(&"m1a2_sepv3").max_hp, 10)
	assert_eq(_unit(&"homar_k").max_hp, 6)


func test_expansion_uses_element_hp_with_the_flag() -> void:
	var setup := Scenario.suwalki_battle_setup(3)
	setup.vehicle_level = true
	var state := Scenario.from_setup(setup)
	assert_true(state != null)
	var checked := 0
	for unit: Unit in state.units.values():
		if unit.definition.id in TABLE:
			assert_eq(
				unit.hp, unit.definition.element_hp, "%s starts at element HP" % unit.definition.id
			)
			checked += 1
	assert_true(checked > 0)
	var off := Scenario.from_setup(Scenario.suwalki_battle_setup(3))
	for unit: Unit in off.units.values():
		assert_true(unit.hp > unit.definition.element_hp, "company unit keeps company HP")
