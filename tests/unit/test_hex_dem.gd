extends TestCase
## HexDem (TASK-223c): real metres at any point of a cut, linear between tile centres, the edge
## height off the grid.

const M := 100.0


func _grid() -> HexGrid:
	var grid := HexGrid.new()
	for row in 3:
		for col in 3:
			var c := MapGenerator.offset_to_axial(col, row)
			grid.set_terrain(c, Terrain.Type.PLAINS)
			grid.set_elevation_m(c, 10.0 * col + 100.0 * row)
	return grid


func _centre(col: int, row: int) -> Vector2:
	var w := Hex.to_world(MapGenerator.offset_to_axial(col, row), TerrainField.HEX_SIZE)
	return Vector2(w.x, w.z) * M


func test_a_tile_centre_reads_its_height() -> void:
	var dem := HexDem.new(_grid(), M)
	assert_true(absf(dem.height_at(_centre(1, 1)) - 110.0) < 1e-3)
	assert_true(absf(dem.height_at(_centre(2, 0)) - 20.0) < 1e-3)


func test_between_two_centres_it_is_linear() -> void:
	var dem := HexDem.new(_grid(), M)
	var mid := (_centre(1, 1) + _centre(2, 1)) * 0.5
	assert_true(absf(dem.height_at(mid) - 115.0) < 1e-3)


func test_it_is_continuous_across_a_tile_edge() -> void:
	var dem := HexDem.new(_grid(), M)
	var a := _centre(1, 1)
	var b := _centre(1, 2)
	var mid := (a + b) * 0.5
	var step := (b - a).normalized() * 0.01
	assert_true(absf(dem.height_at(mid - step) - dem.height_at(mid + step)) < 0.05)


func test_off_the_grid_it_reads_the_edge_tile() -> void:
	var dem := HexDem.new(_grid(), M)
	var far := _centre(2, 1) + Vector2(1000.0, 0.0)
	assert_true(absf(dem.height_at(far) - 120.0) < 1e-3)
