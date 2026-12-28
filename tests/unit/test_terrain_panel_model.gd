extends TestCase

const Fixtures := preload("res://tests/fixtures.gd")
const _MPU := 250.0 / Hex.SQRT3


func _grid_with(t: Terrain.Type, elevation: float, offset := Vector2i(2, 4)) -> HexGrid:
	var grid := Fixtures.plains_grid(0)
	var c := MapTiles.offset_to_axial(offset.x, offset.y)
	grid.set_terrain(c, t)
	grid.set_elevation(c, elevation)
	return grid


func _build(grid: HexGrid, offset := Vector2i(2, 4), cost := -1, left := 0) -> Dictionary:
	return TerrainPanelModel.build(grid, MapTiles.offset_to_axial(offset.x, offset.y), cost, left)


func test_hex_is_one_based_zero_padded() -> void:
	var m := _build(_grid_with(Terrain.Type.PLAINS, 0.0))
	assert_eq(m["hex"], "03·05")


func test_hex_two_digits() -> void:
	var grid := _grid_with(Terrain.Type.PLAINS, 0.0, Vector2i(11, 9))
	assert_eq(_build(grid, Vector2i(11, 9))["hex"], "12·10")


func test_plains() -> void:
	var m := _build(_grid_with(Terrain.Type.PLAINS, 0.0))
	assert_eq(m["name"], "Plains")
	assert_eq(m["move"], "1")
	assert_eq(m["defense"], "+0")
	assert_eq(m["tags"], PackedStringArray())


func test_names_come_from_definitions() -> void:
	assert_eq(_build(_grid_with(Terrain.Type.FOREST, 0.0))["name"], "Forest")
	assert_eq(_build(_grid_with(Terrain.Type.HILLS, 0.0))["name"], "Hills")
	assert_eq(_build(_grid_with(Terrain.Type.WATER, 0.0))["name"], "Water")


func test_forest_values_from_data() -> void:
	var grid := _grid_with(Terrain.Type.FOREST, 0.0)
	var c := MapTiles.offset_to_axial(2, 4)
	var m := _build(grid)
	assert_eq(m["move"], str(grid.move_cost(c)))
	assert_eq(m["defense"], "+%d" % grid.defense_bonus(c))


func test_water_is_impassable() -> void:
	var m := _build(_grid_with(Terrain.Type.WATER, 0.0))
	assert_eq(m["move"], "—")
	assert_eq(m["defense"], "—")
	assert_eq(m["tags"], PackedStringArray(["Impassable"]))


func test_real_terrain_shows_the_real_metres() -> void:
	var grid := _grid_with(Terrain.Type.PLAINS, 0.2)
	grid.set_elevation_m(MapTiles.offset_to_axial(2, 4), 183.6)
	assert_eq(_build(grid)["elevation"], "184 m")


func test_elevation_formula() -> void:
	assert_eq(_build(_grid_with(Terrain.Type.PLAINS, 0.2))["elevation"], "96 m")
	assert_eq(_build(_grid_with(Terrain.Type.PLAINS, -0.3))["elevation"], "12 m")
	assert_eq(_build(_grid_with(Terrain.Type.PLAINS, 1.0))["elevation"], "432 m")


func test_path_text_and_raw_values() -> void:
	var m := _build(_grid_with(Terrain.Type.PLAINS, 0.0), Vector2i(2, 4), 2, 3)
	assert_eq(m["path"], "2 / 3 MP")
	assert_eq(m["path_cost"], 2.0)
	assert_eq(m["moves_left"], 3.0)
	var part := TerrainPanelModel.build(
		_grid_with(Terrain.Type.PLAINS, 0.0), Vector2i(2, 4), 1.44, 3.0
	)
	assert_eq(part["path"], "1.4 / 3 MP", "a part of a point shows one decimal")


func test_no_path_is_empty() -> void:
	var m := _build(_grid_with(Terrain.Type.PLAINS, 0.0), Vector2i(2, 4), -1, 3)
	assert_eq(m["path"], "")
	assert_eq(m["path_cost"], -1.0)


func test_city_name_is_empty_without_a_city() -> void:
	assert_eq(_build(_grid_with(Terrain.Type.PLAINS, 0.0))["city"], "")


func test_city_name_is_passed_through() -> void:
	var grid := _grid_with(Terrain.Type.PLAINS, 0.0)
	var c := MapTiles.offset_to_axial(2, 4)
	assert_eq(TerrainPanelModel.build(grid, c, -1, 0, "Gdańsk")["city"], "Gdańsk")


func test_path_row_only_for_a_valid_move_target() -> void:
	assert_eq(_build(_grid_with(Terrain.Type.PLAINS, 0.0), Vector2i(2, 4), -1, 5)["path"], "")
	assert_eq(
		_build(_grid_with(Terrain.Type.PLAINS, 0.0), Vector2i(2, 4), 0, 5)["path"], "0 / 5 MP"
	)


# --- TASK-108: real-terrain types, roads and rivers ---


func test_urban_and_marsh_values() -> void:
	var urban := _build(_grid_with(Terrain.Type.URBAN, 0.2))
	assert_eq([urban["name"], urban["move"], urban["defense"]], ["Urban", "1", "+2"])
	var marsh := _build(_grid_with(Terrain.Type.MARSH, 0.1))
	assert_eq([marsh["name"], marsh["move"], marsh["defense"]], ["Marsh", "2", "+0"])
	var fields := _build(_grid_with(Terrain.Type.FIELDS, 0.2))
	assert_eq([fields["name"], fields["move"], fields["defense"]], ["Fields", "1", "+0"])


func test_road_and_river_tags() -> void:
	var grid := _grid_with(Terrain.Type.FOREST, 0.2)
	var c := MapTiles.offset_to_axial(2, 4)
	assert_eq(_build(grid)["tags"], PackedStringArray())
	grid.set_road_links(c, 1 << 2)
	assert_eq(_build(grid)["tags"], PackedStringArray(["Road"]))
	grid.set_river_links(c, 1 << 5)
	assert_eq(_build(grid)["tags"], PackedStringArray(["Road", "River +1"]))
	assert_eq(_build(grid)["move"], "2", "the card shows the terrain cost")


# --- TASK-299: railway line ---


## Metres (x east, y south of tile (0, 0)'s centre) of the centre of an offset tile, plus a shift.
func _metres(offset: Vector2i, shift := Vector2.ZERO) -> Vector2:
	var world := Hex.to_world(MapTiles.offset_to_axial(offset.x, offset.y), Hex.SIZE)
	return Vector2(world.x, world.z) * _MPU + shift


func _rail_build(grid: HexGrid, offset := Vector2i(2, 4)) -> Dictionary:
	return TerrainPanelModel.build(
		grid, MapTiles.offset_to_axial(offset.x, offset.y), -1, 0, "", _MPU
	)


func _identity(text: String) -> String:
	return text


func test_no_rail_line_without_rail_links() -> void:
	var grid := _grid_with(Terrain.Type.PLAINS, 0.0)
	var c := MapTiles.offset_to_axial(2, 4)
	assert_eq(_rail_build(grid)["rail"], "")
	grid.set_rail_style(c, RailStyle.make(RailStyle.Kind.MAIN, 0))
	assert_eq(_rail_build(grid)["rail"], "", "a style alone is no railway")
	assert_eq(TerrainPanelModel.rail_text(_rail_build(grid), _identity), "")


func test_rail_line_describes_the_style() -> void:
	var grid := _grid_with(Terrain.Type.PLAINS, 0.0)
	var c := MapTiles.offset_to_axial(2, 4)
	var style := RailStyle.make(RailStyle.Kind.MAIN, RailStyle.FLAG_ELECTRIFIED)
	grid.set_rail_links(c, 1 << 0 | 1 << 3)
	grid.set_rail_style(c, style)
	var m := _rail_build(grid)
	assert_eq(m["rail"], RailStyle.describe(style))
	assert_eq(m["rail"], "main line, electrified")
	assert_eq(m["tags"], PackedStringArray(), "the rail line is no movement tag")
	assert_eq(TerrainPanelModel.rail_text(m, _identity), "main line, electrified")


func test_rail_points_of_the_hex_with_kind_and_name() -> void:
	var grid := _grid_with(Terrain.Type.URBAN, 0.0)
	var c := MapTiles.offset_to_axial(2, 4)
	grid.set_rail_links(c, 1 << 0)
	grid.set_rail_style(c, RailStyle.make(RailStyle.Kind.MAIN, RailStyle.FLAG_DOUBLE))
	var points: Array[RailPoint] = [
		RailPoint.make(
			RailPoint.Kind.STATION, "Suwałki", _metres(Vector2i(2, 4), Vector2(30, -20))
		),
		RailPoint.make(
			RailPoint.Kind.LEVEL_CROSSING, "", _metres(Vector2i(2, 4), Vector2(-40, 10))
		),
		RailPoint.make(RailPoint.Kind.LEVEL_CROSSING, "", _metres(Vector2i(2, 4), Vector2(50, 40))),
		RailPoint.make(RailPoint.Kind.HALT, "Elsewhere", _metres(Vector2i(3, 4))),
	]
	grid.set_rail_points(points)
	var m := _rail_build(grid)
	assert_eq(
		m["rail_points"],
		[
			{"kind": "Station", "name": "Suwałki", "count": 1},
			{"kind": "Level crossing", "name": "", "count": 2},
		]
	)
	assert_eq(
		TerrainPanelModel.rail_text(m, _identity),
		"main line, double track · Station Suwałki · Level crossing ×2"
	)
	var other := _rail_build(grid, Vector2i(3, 4))
	assert_eq(other["rail"], "", "no links in the neighbour")
	assert_eq(other["rail_points"], [{"kind": "Halt", "name": "Elsewhere", "count": 1}])
	assert_eq(TerrainPanelModel.rail_text(other, _identity), "Halt Elsewhere")


func test_rail_text_translates_every_word() -> void:
	var grid := _grid_with(Terrain.Type.PLAINS, 0.0)
	var c := MapTiles.offset_to_axial(2, 4)
	grid.set_rail_links(c, 1)
	grid.set_rail_style(
		c,
		RailStyle.make(
			RailStyle.Kind.SIDING,
			RailStyle.FLAG_ELECTRIFIED | RailStyle.Structure.BRIDGE << RailStyle.STRUCTURE_SHIFT
		)
	)
	var points: Array[RailPoint] = [
		RailPoint.make(RailPoint.Kind.HALT, "Binduga", _metres(Vector2i(2, 4)))
	]
	grid.set_rail_points(points)
	var upper := func(text: String) -> String: return "<%s>" % text
	assert_eq(
		TerrainPanelModel.rail_text(_rail_build(grid), upper),
		"<siding / yard>, <electrified>, <bridge> · <Halt> Binduga"
	)


func test_rail_words_are_translation_keys() -> void:
	var keys := {}
	var file := FileAccess.open("res://assets/i18n/strings.csv", FileAccess.READ)
	while file != null and not file.eof_reached():
		keys[file.get_csv_line()[0]] = true
	var words: Array[String] = ["electrified", "double track"]
	for word: StringName in RailStyle.KIND_NAMES.values() + RailStyle.STRUCTURE_NAMES.values():
		words.append(String(word))
	for word: String in TerrainPanelModel.RAIL_POINT_KINDS.values():
		words.append(word)
	for word in words:
		assert_true(keys.has(word), "'%s' is not in strings.csv" % word)
