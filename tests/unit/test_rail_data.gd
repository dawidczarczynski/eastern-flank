extends TestCase
## Railway data (TASK-219a): rail links / style / points in HexGrid, ImportedMap, TacticalChunk and
## TacticalLayer; no rail data = no rail links and no points, older chunks still load.

const SAMPLE_MAP := "res://tests/fixtures/maps/sample_map.tres"


func _grid() -> HexGrid:
	var grid := HexGrid.new()
	for q in range(0, 6):
		grid.set_terrain(Vector2i(q, 0), Terrain.Type.PLAINS)
	return grid


func _link(grid: HexGrid, a: Vector2i, b: Vector2i) -> void:
	var dir := Hex.DIRECTIONS.find(b - a)
	grid.set_rail_links(a, grid.rail_links(a) | (1 << dir))
	grid.set_rail_links(b, grid.rail_links(b) | (1 << ((dir + 3) % 6)))


func test_a_grid_without_rail_has_none() -> void:
	var grid := _grid()
	assert_eq(grid.rail_links(Vector2i(1, 0)), 0)
	assert_eq(grid.rail_style(Vector2i(1, 0)), 0)
	assert_false(grid.has_rail())
	assert_eq(grid.rail_points().size(), 0)


func test_grid_stores_links_style_and_points_and_bumps_the_version() -> void:
	var grid := _grid()
	var links_before := grid.links_version()
	var rail_before := grid.rail_version()
	_link(grid, Vector2i(1, 0), Vector2i(2, 0))
	grid.set_rail_style(Vector2i(1, 0), RailStyle.make(RailStyle.Kind.MAIN, RailStyle.FLAG_DOUBLE))
	grid.set_rail_points([RailPoint.make(RailPoint.Kind.HALT, "X", Vector2(10, 20))])
	assert_true(grid.has_rail())
	assert_eq(grid.rail_links(Vector2i(1, 0)), 1)
	assert_eq(grid.rail_links(Vector2i(2, 0)), 1 << 3)
	assert_true(RailStyle.is_double(grid.rail_style(Vector2i(1, 0))))
	assert_eq(grid.rail_points()[0].display_name, "X")
	assert_false(grid.has_links(), "rail does not count as road or river links")
	assert_eq(grid.links_version(), links_before, "rail leaves links_version alone")
	assert_true(grid.rail_version() > rail_before)


func test_rail_does_not_change_the_step_cost() -> void:
	var grid := _grid()
	var plain := grid.step_cost(Vector2i(1, 0), Vector2i(2, 0))
	_link(grid, Vector2i(1, 0), Vector2i(2, 0))
	assert_eq(grid.step_cost(Vector2i(1, 0), Vector2i(2, 0)), plain)


func test_style_byte_fields() -> void:
	var style := RailStyle.make(
		RailStyle.Kind.SECONDARY,
		RailStyle.FLAG_ELECTRIFIED | (RailStyle.Structure.TUNNEL << RailStyle.STRUCTURE_SHIFT)
	)
	assert_eq(RailStyle.kind_of(style), RailStyle.Kind.SECONDARY)
	assert_true(RailStyle.is_electrified(style))
	assert_false(RailStyle.is_double(style))
	assert_eq(RailStyle.structure_of(style), RailStyle.Structure.TUNNEL)
	assert_eq(RailStyle.describe(style), "secondary line, electrified, tunnel")
	assert_eq(RailStyle.describe(0), "")


func test_a_map_without_rail_gives_no_rail() -> void:
	var map := load(SAMPLE_MAP) as ImportedMap
	assert_eq(map.problem(), "")
	var grid := map.to_grid()
	assert_false(grid.has_rail())
	assert_eq(grid.rail_points().size(), 0)


func test_imported_map_rail_round_trips_into_the_grid() -> void:
	var map := (load(SAMPLE_MAP) as ImportedMap).duplicate() as ImportedMap
	var rows := PackedStringArray()
	for row in map.height:
		rows.append(".".repeat(map.width))
	var land := Vector2i(-1, -1)
	for row in map.height:
		for col in range(map.width - 1):
			if land.x < 0 and _is_land(map, col, row) and _is_land(map, col + 1, row):
				land = Vector2i(col, row)
	assert_true(land.x >= 0)
	# A link east from `land` and back west from its neighbour (bit 0 / bit 3).
	rows[land.y] = _set_char(rows[land.y], land.x, ImportedMap.LINK_CHARS[1])
	rows[land.y] = _set_char(rows[land.y], land.x + 1, ImportedMap.LINK_CHARS[1 << 3])
	map.rail_rows = rows
	var style := PackedByteArray()
	style.resize(map.width * map.height)
	style[land.y * map.width + land.x] = RailStyle.make(
		RailStyle.Kind.MAIN, RailStyle.FLAG_ELECTRIFIED
	)
	map.rail_style = style
	map.rail_point_kinds = PackedInt32Array([RailPoint.Kind.STATION])
	map.rail_point_names = PackedStringArray(["Test"])
	map.rail_point_positions = PackedVector2Array([Vector2(12.5, -3.0)])
	assert_eq(map.problem(), "")
	var grid := map.to_grid()
	var axial := MapTiles.offset_to_axial(land.x, land.y)
	assert_eq(grid.rail_links(axial), 1)
	assert_true(RailStyle.is_electrified(grid.rail_style(axial)))
	assert_eq(grid.rail_style(MapTiles.offset_to_axial(land.x + 1, land.y)), 0)
	assert_eq(grid.rail_points().size(), 1)
	assert_eq(grid.rail_points()[0].display_name, "Test")
	assert_eq(grid.rail_points()[0].position, Vector2(12.5, -3.0))


func test_imported_map_rejects_bad_rail_data() -> void:
	var map := (load(SAMPLE_MAP) as ImportedMap).duplicate() as ImportedMap
	map.rail_style = PackedByteArray([1, 2, 3])
	assert_true(map.problem() != "")
	map.rail_style = PackedByteArray()
	map.rail_point_kinds = PackedInt32Array([1])
	assert_true(map.problem() != "")


func test_chunk_without_rail_planes_still_decodes() -> void:
	var chunk := TacticalChunk.new()
	chunk.width = 3
	chunk.height = 2
	var old := PackedByteArray()
	old.resize(TacticalChunk.BASE_PLANES * 6)
	old.fill(7)
	chunk.data = old.compress(FileAccess.COMPRESSION_DEFLATE)
	var planes := chunk.decode()
	assert_eq(planes.size(), TacticalChunk.PLANES * 6)
	assert_eq(planes[0], 7)
	assert_eq(planes[4 * 6 + 5], 7)
	assert_eq(planes[5 * 6], 0, "no rail links")
	assert_eq(planes[6 * 6 + 5], 0, "no rail style")
	assert_eq(chunk.rail_points().size(), 0)


func test_chunk_with_rail_planes_decodes_them() -> void:
	var chunk := TacticalChunk.new()
	chunk.width = 2
	chunk.height = 2
	var all := PackedByteArray()
	all.resize(TacticalChunk.PLANES * 4)
	all[5 * 4 + 1] = 9
	all[6 * 4 + 1] = 0x13
	chunk.data = all.compress(FileAccess.COMPRESSION_DEFLATE)
	var planes := chunk.decode()
	assert_eq(planes[5 * 4 + 1], 9)
	assert_eq(planes[6 * 4 + 1], 0x13)
	chunk.rail_point_kinds = PackedInt32Array([RailPoint.Kind.LEVEL_CROSSING])
	chunk.rail_point_names = PackedStringArray([""])
	chunk.rail_point_positions = PackedVector2Array([Vector2(1, 2)])
	assert_eq(chunk.rail_points()[0].kind, RailPoint.Kind.LEVEL_CROSSING)


func test_layer_from_grid_carries_rail_into_a_cut() -> void:
	var grid := HexGrid.new()
	for r in 4:
		for c in 4:
			grid.set_terrain(MapTiles.offset_to_axial(c, r), Terrain.Type.PLAINS)
	var a := MapTiles.offset_to_axial(1, 2)
	var b := MapTiles.offset_to_axial(2, 2)
	_link(grid, a, b)
	grid.set_rail_style(a, RailStyle.make(RailStyle.Kind.LIGHT, RailStyle.FLAG_DOUBLE))
	var layer := TacticalLayer.from_grid(grid, 4, 4, 250.0, 0.0, 0.0, 4)
	var cut := layer.region_grid(Rect2i(1, 2, 2, 2))
	assert_eq(cut.rail_links(MapTiles.offset_to_axial(0, 0)), 1)
	assert_eq(cut.rail_links(MapTiles.offset_to_axial(1, 0)), 1 << 3)
	assert_true(RailStyle.is_double(cut.rail_style(MapTiles.offset_to_axial(0, 0))))


## The north-west corner of the shipped layer (Baltic Sea) has no railway.
func test_a_shipped_cut_without_railways_gives_no_rail() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	assert_true(layer != null)
	var cut := layer.region_grid(Rect2i(0, 0, 8, 8))
	assert_false(cut.has_rail())
	assert_eq(cut.rail_points().size(), 0)


## TASK-299: the shipped layer carries the railways of OSM (imported with --railways): the cut
## around Suwałki station has rail links and the station itself.
func test_shipped_layer_has_the_railway_at_suwalki() -> void:
	var layer := TacticalLayer.find(&"suwalki_tactical")
	var station := Vector2(175215.8, 149697.8)  # metres in the layer frame (chunk 5_5)
	var axial := Hex.from_world(
		Vector3(station.x, 0.0, station.y) / layer.metres_per_world_unit(), Hex.SIZE
	)
	var offset := MapTiles.axial_to_offset(axial)
	var cut := layer.region_grid(Rect2i(offset.x - 4, (offset.y - 4) / 2 * 2, 8, 8))  # even row
	assert_true(cut.has_rail())
	var names: Array[String] = []
	for point in cut.rail_points():
		if point.kind == RailPoint.Kind.STATION:
			names.append(point.display_name)
	assert_true("Suwałki" in names, str(names))


func _is_land(map: ImportedMap, col: int, row: int) -> bool:
	return map.terrain_rows[row][col] != "W"


func _set_char(text: String, index: int, ch: String) -> String:
	return text.substr(0, index) + ch + text.substr(index + 1)


func test_cut_keeps_only_its_rail_points_in_the_cut_frame() -> void:
	var grid := HexGrid.new()
	for r in 4:
		for c in 8:
			grid.set_terrain(MapTiles.offset_to_axial(c, r), Terrain.Type.PLAINS)
	var layer := TacticalLayer.from_grid(grid, 8, 4, 250.0, 0.0, 0.0, 4)
	var spot := (
		Hex.to_world(MapTiles.offset_to_axial(5, 2), Hex.SIZE) * layer.metres_per_world_unit()
	)
	var out := (
		Hex.to_world(MapTiles.offset_to_axial(1, 0), Hex.SIZE) * layer.metres_per_world_unit()
	)
	var chunk := TacticalChunk.new()
	chunk.rail_point_kinds = PackedInt32Array([RailPoint.Kind.STATION, RailPoint.Kind.HALT])
	chunk.rail_point_names = PackedStringArray(["In", "Out"])
	chunk.rail_point_positions = PackedVector2Array(
		[Vector2(spot.x, spot.z), Vector2(out.x, out.z)]
	)
	layer.add_cover_chunk(Vector2i(1, 0), chunk)
	var cut := layer.region_grid(Rect2i(4, 0, 4, 4))
	var points := cut.rail_points()
	assert_eq(points.size(), 1)
	assert_eq(points[0].display_name, "In")
	var local := (
		Hex.to_world(MapTiles.offset_to_axial(1, 2), Hex.SIZE) * layer.metres_per_world_unit()
	)
	assert_true(points[0].position.distance_to(Vector2(local.x, local.z)) < 0.01)


func test_a_map_without_rail_leaves_the_rail_version_alone() -> void:
	var grid := (load(SAMPLE_MAP) as ImportedMap).to_grid()
	assert_eq(grid.rail_version(), 0)
