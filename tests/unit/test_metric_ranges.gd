extends TestCase
## Ranges of the battle are metres (TASK-207, TASK-213, ADR 0029 decision 4): no unit or order has a
## range or a move counted in hexes, neither in its class nor in its file.

const DATA_DIRS: Array[String] = ["res://data/units", "res://data/orders", "res://data/rules"]
const ORDERS_DIR := "res://data/orders"
## A field of the hex battle rules: hex or tile counts, and the ranges without a metre suffix.
const HEX_FIELD := "(?m)^(\\w*(hex|tile)\\w*|(min|max|attack|effective)_range|class_ranges) = "


func _files(dir: String) -> Array[String]:
	var result: Array[String] = []
	for file in DirAccess.get_files_at(dir):
		if file.ends_with(".tres"):
			result.append(dir.path_join(file))
	return result


func test_lattice_spacing_is_that_of_the_imported_maps() -> void:
	# Centre-to-centre distance of two neighbouring tiles on a default-scale map.
	var map := TacticalMap.from_grid(HexGrid.new())
	var pitch := map.hex_centre(Vector2i(1, 0)).distance_to(map.hex_centre(Vector2i.ZERO))
	assert_true(absf(pitch - TacticalSpace.TILE_PITCH_M) < 1e-3, "pitch %f" % pitch)


func test_no_battle_data_file_has_a_hex_field() -> void:
	var pattern := RegEx.create_from_string(HEX_FIELD)
	assert_true(pattern.search("\nmax_range = 2\n") != null, "the pattern finds a hex field")
	assert_true(pattern.search("\nmax_range_m = 500\n") == null, "and leaves the metre ones")
	var checked := 0
	for dir in DATA_DIRS:
		for path in _files(dir):
			var found := pattern.search(FileAccess.get_file_as_string(path))
			assert_true(found == null, "%s: %s" % [path, found.get_string() if found else ""])
			checked += 1
	assert_true(checked >= 16, "units and orders were read (%d)" % checked)


func test_no_battle_data_class_has_a_hex_field() -> void:
	var pattern := RegEx.create_from_string(HEX_FIELD)
	for res: Resource in [UnitDefinition.new(), OrderDefinition.new()]:
		for property in res.get_property_list():
			var name := String(property["name"])
			assert_true(pattern.search(name + " = ") == null, name)


func test_ordered_fire_has_metre_ranges() -> void:
	for id: StringName in [&"blind_fire", &"smoke"]:
		var order := OrderRules.definition(id)
		assert_true(order.max_range_m > order.min_range_m, String(id))
	assert_eq(OrderRules.definition(&"blind_fire").range_m_for(&"mlrs"), Vector2i(750, 1500))
	assert_eq(OrderRules.definition(&"blind_fire").range_m_for(&"tank"), Vector2i(250, 500))


func test_smoke_cloud_has_a_radius() -> void:
	var smoke := OrderRules.definition(OrderRules.SMOKE)
	assert_true(smoke.radius_m > 0, "smoke radius_m")
