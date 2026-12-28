extends TestCase
## The real units of TASK-039a / TASK-176 / TASK-284 / TASK-286 (GDD "Stat derivation
## rules", "First rosters").

const Fixtures := preload("res://tests/fixtures.gd")
const UNITS_DIR := "res://data/units"
## id -> [display_name, short_name, unit_class, mobility, max_hp, move, attack, defense]
const TABLE := {
	&"m1a2_sepv3": ["M1A2 SEPv3 Abrams", "M1A2", &"tank", &"tracked", 10, 5, 7, 4],
	&"t72b3": ["T-72B3", "T-72B3", &"tank", &"tracked", 8, 5, 6, 4],
	&"homar_k": ["Homar-K", "HOMAR", &"mlrs", &"wheeled", 6, 3, 6, 1],
	&"k9_thunder": ["K9 Thunder", "K9", &"sp_artillery", &"tracked", 8, 3, 6, 2],
	&"2s19_msta_s": ["2S19 Msta-S", "Msta-S", &"sp_artillery", &"tracked", 8, 3, 6, 2],
	&"bm27_uragan": ["9K57 Uragan", "BM-27", &"mlrs", &"wheeled", 6, 3, 6, 1],
	&"pl_mech_infantry": ["Mechanised Infantry Squad", "INF", &"infantry", &"foot", 10, 3, 4, 3],
	&"ru_motor_rifle": ["Motor Rifle Squad", "INF", &"infantry", &"foot", 10, 3, 4, 3],
	&"rosomak": ["KTO Rosomak", "ROSOM", &"ifv", &"wheeled", 2, 4, 5, 2],
	&"btr_82a": ["BTR-82A", "BTR", &"ifv", &"wheeled", 2, 4, 5, 2],
	&"bmp_3": ["BMP-3", "BMP-3", &"ifv", &"tracked", 2, 5, 6, 2],
}

## id -> [fire mode, effective m, max m, min m, effective hexes, max hexes, min hexes] (TASK-131a)
const RANGES := {
	&"m1a2_sepv3": [&"direct", 2000, 3500, 0, 8, 14, 0],
	&"t72b3": [&"direct", 2000, 3000, 0, 8, 12, 0],
	&"homar_k": [&"indirect", 70000, 80000, 750, 280, 320, 3],
	&"k9_thunder": [&"indirect", 35000, 40000, 750, 140, 160, 3],
	&"2s19_msta_s": [&"indirect", 21600, 24700, 750, 86, 98, 3],
	&"bm27_uragan": [&"indirect", 30000, 35000, 750, 120, 140, 3],
	&"pl_mech_infantry": [&"direct", 500, 750, 0, 2, 3, 0],
	&"ru_motor_rifle": [&"direct", 500, 750, 0, 2, 3, 0],
	&"rosomak": [&"direct", 1500, 3000, 0, 6, 12, 0],
	&"btr_82a": [&"direct", 1500, 3000, 0, 6, 12, 0],
	&"bmp_3": [&"direct", 1500, 3000, 0, 6, 12, 0],
}


func _definitions() -> Array[UnitDefinition]:
	var result: Array[UnitDefinition] = []
	for file in DirAccess.get_files_at(UNITS_DIR):
		if file.ends_with(".tres"):
			result.append(load(UNITS_DIR.path_join(file)) as UnitDefinition)
	return result


func _unit(id: StringName) -> UnitDefinition:
	return load("%s/%s.tres" % [UNITS_DIR, id]) as UnitDefinition


func test_exactly_the_real_units_exist() -> void:
	var ids: Array[StringName] = []
	for definition in _definitions():
		ids.append(definition.id)
	ids.sort()
	var expected: Array[StringName] = []
	expected.assign(TABLE.keys())
	expected.sort()
	assert_eq(ids, expected)
	for old in ["infantry", "cavalry", "rocket_artillery"]:
		assert_false(FileAccess.file_exists("%s/%s.tres" % [UNITS_DIR, old]), old + " deleted")


func test_definitions_match_the_table() -> void:
	for id: StringName in TABLE:
		var d := _unit(id)
		assert_true(d != null, "%s loads" % id)
		if d == null:
			continue
		assert_eq(d.id, id)
		assert_eq(
			[
				d.display_name,
				d.short_name,
				d.unit_class,
				d.mobility,
				d.max_hp,
				d.move_points,
				d.attack,
				d.defense,
			],
			TABLE[id],
			String(id)
		)


func test_ranges_match_the_table() -> void:
	for id: StringName in RANGES:
		var d := _unit(id)
		assert_eq(
			[
				d.fire_mode,
				d.effective_range_m,
				d.max_range_m,
				d.min_range_m,
				d.effective_hexes(),
				d.max_hexes(),
				d.min_hexes(),
			],
			RANGES[id],
			String(id)
		)


func test_attack_range_property_is_gone() -> void:
	var names: Array[String] = []
	for property in UnitDefinition.new().get_property_list():
		names.append(String(property["name"]))
	assert_false("attack_range" in names)


func test_hex_conversion_rounds_minimum_up_and_ranges_down() -> void:
	var d := UnitDefinition.new()
	d.effective_range_m = 749
	d.max_range_m = 1000
	d.min_range_m = 251
	assert_eq([d.effective_hexes(), d.max_hexes(), d.min_hexes()], [2, 4, 2])
	d.min_range_m = 0
	assert_eq(d.min_hexes(), 0)


func test_short_names_fit_the_label() -> void:
	for definition in _definitions():
		assert_true(definition.short_name.length() <= 6, String(definition.id))


func test_class_labels_translate() -> void:
	var previous := TranslationServer.get_locale()
	TranslationServer.set_locale("pl")
	assert_eq(String(TranslationServer.translate("TNK")), "CZOŁ")
	assert_eq(String(TranslationServer.translate("INF")), "PIECH")
	assert_eq(String(TranslationServer.translate("CLASS_TANK")), "Czołg")
	assert_eq(String(TranslationServer.translate("CLASS_MLRS")), "Artyleria rakietowa")
	assert_eq(String(TranslationServer.translate("CLASS_INFANTRY")), "Piechota")
	assert_eq(String(TranslationServer.translate("CLASS_SP_ARTILLERY")), "Haubica samobieżna")
	assert_eq(String(TranslationServer.translate("CLASS_IFV")), "BWP")
	assert_eq(String(TranslationServer.translate("ROSOM")), "ROSOM")
	TranslationServer.set_locale("en")
	assert_eq(String(TranslationServer.translate("CLASS_IFV")), "IFV")
	assert_eq(String(TranslationServer.translate("TNK")), "TNK")
	assert_eq(String(TranslationServer.translate("CLASS_TANK")), "Tank")
	TranslationServer.set_locale(previous)


## Damage of `attacker_id` hitting `defender_id` standing on `terrain`.
func _damage(
	attacker_id: StringName, defender_id: StringName, terrain := Terrain.Type.PLAINS
) -> int:
	var state := Fixtures.battle(Fixtures.plains_grid(2), 2, 1)
	state.map.grid().set_terrain(Vector2i(1, 0), terrain)
	var attacker := state.add_unit(0, _unit(attacker_id), Fixtures.at(Vector2i.ZERO))
	var defender := state.add_unit(1, _unit(defender_id), Fixtures.at(Vector2i(1, 0)))
	return AttackCommand.compute_damage(state, attacker, defender)


func test_damage_spot_checks() -> void:
	assert_eq(_damage(&"m1a2_sepv3", &"t72b3"), 3)
	assert_eq(_damage(&"t72b3", &"m1a2_sepv3"), 2)
	assert_eq(_damage(&"m1a2_sepv3", &"bm27_uragan"), 6)
	assert_eq(_damage(&"homar_k", &"bm27_uragan"), 5)
	assert_eq(_damage(&"ru_motor_rifle", &"m1a2_sepv3"), 1)
	assert_eq(_damage(&"k9_thunder", &"ru_motor_rifle"), 3)
	assert_eq(_damage(&"k9_thunder", &"t72b3"), 2)
	assert_eq(_damage(&"k9_thunder", &"bm27_uragan"), 5)
	assert_eq(_damage(&"homar_k", &"k9_thunder"), 4)
	assert_eq(_damage(&"t72b3", &"pl_mech_infantry"), 3)
	assert_eq(_damage(&"m1a2_sepv3", &"ru_motor_rifle", Terrain.Type.HILLS), 2)
