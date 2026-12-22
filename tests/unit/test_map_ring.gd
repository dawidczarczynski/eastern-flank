extends TestCase
## The land and water around an authored map (TASK-226a, MapRing): which water the model over the
## ring takes (rivers that cross the map, every lake), the heightfield reading the ring's real
## heights instead of the clamped edge tile, and generated maps keeping the old build.

const Fixtures := preload("res://tests/fixtures.gd")
const RECT := Rect2(0.0, 0.0, 1000.0, 1000.0)


func _reach(water: WaterGeometry, id: int, points: PackedVector2Array) -> void:
	water.reach_ids.append(id)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(WaterGeometry.ReachClass.RIVER)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(10.0)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)


func _polygon(water: WaterGeometry, id: int, kind: int, lo: Vector2, hi: Vector2) -> void:
	water.polygon_ids.append(id)
	water.polygon_kinds.append(kind)
	water.polygon_levels.append(100.0)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(1)
	water.ring_sizes.append(4)
	water.ring_points.append_array(
		PackedVector2Array([lo, Vector2(hi.x, lo.y), hi, Vector2(lo.x, hi.y)])
	)


func test_a_river_wholly_beyond_the_map_gets_no_reach() -> void:
	var water := WaterGeometry.new()
	_reach(water, 1, PackedVector2Array([Vector2(-500, 500), Vector2(500, 500)]))  # ends inside
	_reach(water, 2, PackedVector2Array([Vector2(-500, -300), Vector2(-100, -300)]))  # outside
	# Crosses the map with no vertex in it; its second run (same id) lies outside but is kept.
	_reach(water, 3, PackedVector2Array([Vector2(500, -200), Vector2(500, 1200)]))
	_reach(water, 3, PackedVector2Array([Vector2(500, 1500), Vector2(600, 1900)]))
	var out := MapRing.crossing_only(water, RECT)
	assert_eq(Array(out.reach_ids), [1, 3, 3])
	assert_eq(out.reach_points.size(), 6)
	assert_eq(out.problem(), "")


func test_lakes_stay_everywhere_and_river_areas_only_by_a_kept_reach_or_the_map() -> void:
	var water := WaterGeometry.new()
	_reach(water, 1, PackedVector2Array([Vector2(500, 500), Vector2(500, 2500)]))
	var still := WaterGeometry.PolygonKind.STILL
	var river := WaterGeometry.PolygonKind.RIVER
	_polygon(water, 10, still, Vector2(3000, 3000), Vector2(3100, 3100))  # off-map lake
	_polygon(water, 11, river, Vector2(450, 2000), Vector2(550, 2200))  # around the kept reach
	_polygon(water, 12, river, Vector2(-900, -900), Vector2(-800, -800))  # lone, off the map
	_polygon(water, 13, river, Vector2(900, 900), Vector2(1100, 1100))  # touches the map
	var out := MapRing.crossing_only(water, RECT)
	assert_eq(Array(out.polygon_ids), [10, 11, 13])
	assert_eq(out.problem(), "")


func test_the_layer_adds_only_lakes_clear_of_the_map_and_its_own_polygons() -> void:
	var inner := WaterGeometry.new()
	var still := WaterGeometry.PolygonKind.STILL
	_polygon(inner, 1, still, Vector2(800, 800), Vector2(1400, 1400))  # the map's, past its edge
	var outer := WaterGeometry.new()
	_polygon(outer, 7, still, Vector2(810, 810), Vector2(1390, 1390))  # the same lake again
	_polygon(outer, 8, still, Vector2(1300, 1350), Vector2(1600, 1600))  # overlaps the map's lake
	_polygon(outer, 9, still, Vector2(-200, 400), Vector2(100, 500))  # touches the map
	_polygon(outer, 10, still, Vector2(2000, 2000), Vector2(2200, 2200))  # clear of all
	var out := MapRing.merged(inner, outer, RECT)
	assert_eq(Array(out.polygon_ids), [1, 10])
	assert_eq(out.problem(), "")


## A field of a 3 x 3 grid at 10 m with off-map tiles at 50 m: the ring's tiles are read, not the
## nearest edge tile, and the source bounds grow over them.
func test_the_heightfield_reads_the_rings_real_heights_past_the_map() -> void:
	var grid := HexGrid.new()
	for r in 3:
		for q in 3:
			var c := MapTiles.offset_to_axial(q, r)
			grid.set_terrain(c, Terrain.Type.PLAINS)
			grid.set_elevation_m(c, 10.0)
	var ring := {}
	for r in range(-3, 6):
		for q in range(-3, 6):
			var c := MapTiles.offset_to_axial(q, r)
			if not grid.has_tile(c):
				ring[c] = 50.0
	var s := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	s.smoothing_m = 0.0
	var mpu := 100.0
	var plain := RenderHeightfield.new(grid, mpu, s)
	var field := RenderHeightfield.new(grid, mpu, s, ring)
	var far := Hex.to_world(MapTiles.offset_to_axial(-2, 4), Hex.SIZE)
	var p := Vector2(far.x, far.z) * mpu
	assert_eq(plain.dem_m(p), 10.0, "without a ring: the nearest edge tile")
	assert_eq(field.dem_m(p), 50.0)
	var centre := Hex.to_world(MapTiles.offset_to_axial(1, 1), Hex.SIZE)
	assert_eq(field.dem_m(Vector2(centre.x, centre.z) * mpu), 10.0, "the map's own tile")
	assert_true(field.bounds().encloses(plain.bounds()))
	assert_true(field.bounds().size.x > plain.bounds().size.x + 4.0 * mpu)


func test_corners_are_the_ring_surfaces() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 226
	for i in 200:
		var x := rng.randf_range(-30.0, 30.0)
		var z := rng.randf_range(-30.0, 30.0)
		assert_eq(MapRing.corners(x, z), RingSurface.corners(x, z))


func test_a_generated_map_has_no_ring_and_keeps_the_old_build() -> void:
	var grid := Fixtures.mixed_map(3)
	assert_eq(grid.ring(), null)
	assert_false(grid.may_have_ring())
	assert_eq(WaterTerrain.for_grid_ring(grid, 100.0), WaterTerrain.for_grid(grid, 100.0))


func test_a_copy_shares_no_array_with_the_original() -> void:
	var water := WaterGeometry.new()
	var still := WaterGeometry.PolygonKind.STILL
	_polygon(water, 1, still, Vector2(0, 0), Vector2(10, 10))
	_reach(water, 2, PackedVector2Array([Vector2(0, 0), Vector2(5, 5)]))
	var copy := MapRing.copy(water)
	assert_eq(copy.polygon_rings(0), water.polygon_rings(0))
	assert_eq(copy.reach_polyline(0), water.reach_polyline(0))
	var outer := WaterGeometry.new()
	_polygon(outer, 3, still, Vector2(3000, 3000), Vector2(3010, 3010))
	var merged := MapRing.merged(water, outer, RECT)
	assert_eq(merged.polygon_count(), 2)
	assert_eq(water.polygon_count(), 1, "the map's own water is left alone")
	assert_eq(water.ring_points.size(), 4)


func test_a_reach_cut_by_the_ring_starts_at_its_measured_width() -> void:
	var water := WaterGeometry.new()
	_reach(water, 1, PackedVector2Array([Vector2(3000, 0), Vector2(2990, 0), Vector2(2980, 0)]))
	_reach(water, 2, PackedVector2Array([Vector2(3000, 50), Vector2(2990, 50)]))
	water.reach_starts[0] = 40  # cut: the river runs on beyond the ring
	for k in 2:
		water.reach_width_sources[k] = WaterGeometry.WidthSource.CLASS_DEFAULT
		water.reach_widths[k] = 5.0
		water.reach_width_sources[3 + k] = WaterGeometry.WidthSource.CLASS_DEFAULT
	water.reach_widths[2] = 80.0
	water.reach_width_sources[2] = WaterGeometry.WidthSource.POLYGON
	MapRing.fill_cut_starts(water, RECT.grow(500.0))
	assert_eq(Array(water.reach_widths), [80.0, 80.0, 80.0, 10.0, 10.0])
	assert_eq(water.reach_width_sources[0], WaterGeometry.WidthSource.POLYGON)
	assert_eq(water.reach_width_sources[3], WaterGeometry.WidthSource.CLASS_DEFAULT, "a real start")


func test_the_ring_source_is_called_once_and_a_reset_clears_the_old_ring() -> void:
	var grid := HexGrid.new()
	var calls: Array[int] = [0]
	var made := MapRing.new()
	grid.set_ring_source(
		func() -> MapRing:
			calls[0] += 1
			return made
	)
	assert_true(grid.may_have_ring())
	assert_eq(calls[0], 0, "lazy: not called before the first ask")
	assert_eq(grid.ring(), made)
	assert_eq(grid.ring(), made)
	assert_eq(calls[0], 1)
	var other := MapRing.new()
	grid.set_ring_source(func() -> MapRing: return other)
	assert_eq(grid.ring(), other, "a new source replaces the old ring")


func test_a_null_ring_is_stored_and_not_asked_again() -> void:
	var grid := HexGrid.new()
	var calls: Array[int] = [0]
	grid.set_ring_source(
		func() -> MapRing:
			calls[0] += 1
			return null
	)
	assert_eq(grid.ring(), null)
	assert_eq(grid.ring(), null)
	assert_eq(calls[0], 1)
	assert_false(grid.may_have_ring())


func test_a_negative_ring_margin_is_a_problem() -> void:
	var s := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	assert_eq(s.problem(), "")
	assert_eq(s.ring_margin_units, 21.0)
	s.ring_margin_units = -1.0
	assert_eq(s.problem(), "ring_margin_units must not be negative")
