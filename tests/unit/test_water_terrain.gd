extends TestCase
## The render heightfield and the ground shaped by the water (TASK-223d, ADR 0034 decisions 2, 3):
## RenderHeightfield (25 m, chunked, smoothed DEM, not tied to hexes) and WaterTerrain (bed under
## the water, banks, cut bank on the outer side of a bend, floodplain on the inner side, lake beds
## at their own level), TerrainSurface reading it, and WaterValidator's ground rules at zero on the
## Suwalki data. Replaces the tests of the stop-gap RiverChannel.

const GROUND_RULES: Array[StringName] = [&"dry_bed", &"flooded_bank", &"shallow"]
const BOUNDS := Rect2(-1500.0, -1500.0, 3000.0, 3000.0)


func _settings(smoothing_m: float = 0.0) -> WaterTerrainSettings:
	var s := WaterTerrainSettings.shipped().duplicate() as WaterTerrainSettings
	s.smoothing_m = smoothing_m
	return s


func _add_reach(water: WaterGeometry, points: PackedVector2Array, width: float) -> void:
	water.reach_ids.append(water.reach_count() + 1)
	water.reach_starts.append(0)
	water.reach_sizes.append(points.size())
	water.reach_classes.append(WaterGeometry.ReachClass.RIVER)
	water.reach_flags.append(0)
	water.reach_names.append("")
	for p in points:
		water.reach_points.append(p)
		water.reach_widths.append(width)
		water.reach_width_sources.append(WaterGeometry.WidthSource.TAG)


func _add_lake(water: WaterGeometry, ring: PackedVector2Array, level: float) -> void:
	water.polygon_ids.append(water.polygon_count() + 1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(level)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(1)
	water.ring_sizes.append(ring.size())
	water.ring_points.append_array(ring)


static func _line(from: Vector2, to: Vector2, step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var count := maxi(1, ceili(from.distance_to(to) / step))
	for i in count + 1:
		out.append(from.lerp(to, float(i) / count))
	return out


static func _square(centre: Vector2, half: float) -> PackedVector2Array:
	return PackedVector2Array(
		[
			centre + Vector2(-half, -half),
			centre + Vector2(-half, half),
			centre + Vector2(half, half),
			centre + Vector2(half, -half),
		]
	)


## An arc of radius `radius` around the origin from -1 to 1 rad (flowing towards +angle).
static func _arc(radius: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in 41:
		var a := -1.0 + i * 0.05
		out.append(Vector2(cos(a), sin(a)) * radius)
	return out


func _terrain(water: WaterGeometry, dem: Callable, smoothing_m: float = 0.0) -> WaterTerrain:
	var s := _settings(smoothing_m)
	var field := RenderHeightfield.from_dem(dem, BOUNDS, s)
	return WaterTerrain.from_field(field, water, 1.0, Vector2(1.0, 0.0), s)


func _assert_near(actual: float, expected: float, eps: float, message := "") -> void:
	assert_true(absf(actual - expected) <= eps, "%f vs %f. %s" % [actual, expected, message])


func _flat(_p: Vector2) -> float:
	return 100.0


## A straight river 20 m wide along z = 0 over flat ground.
func _straight() -> WaterTerrain:
	var water := WaterGeometry.new()
	_add_reach(water, _line(Vector2(-1000, 0), Vector2(1000, 0), 15.0), 20.0)
	return _terrain(water, _flat)


func _counts(found: Array[Dictionary]) -> Dictionary:
	var counts := {}
	for rule in WaterValidator.RULES:
		counts[rule] = 0
	for v in found:
		counts[v["rule"]] += 1
	return counts


## WaterValidator measures in MapScale metres: run it with `metres_per_unit` active.
func _validate(terrain: WaterTerrain) -> Dictionary:
	var saved := MapScale.metres_per_unit
	MapScale.metres_per_unit = terrain.metres_per_unit
	var counts := _counts(terrain.validate())
	MapScale.metres_per_unit = saved
	return counts


# --- data -------------------------------------------------------------------------------------


func test_the_numbers_are_data_and_a_cut_bank_is_at_least_35_degrees() -> void:
	var s := WaterTerrainSettings.shipped()
	assert_true(s != null)
	assert_eq(s.problem(), "")
	assert_eq(s.cell_m, 25.0)
	assert_true(s.floodplain_max_m <= 1.5)
	var n := WaterNetworkSettings.shipped()
	assert_true(rad_to_deg(atan(n.cut_bank_steepness)) >= 35.0)


# --- heightfield ------------------------------------------------------------------------------


func test_the_heightfield_keeps_a_plane_and_is_chunked() -> void:
	var plane := func(p: Vector2) -> float: return 100.0 + 0.01 * p.x - 0.02 * p.y
	var field := RenderHeightfield.from_dem(plane, BOUNDS, _settings(75.0))
	field.prime(Rect2(0.0, 0.0, 3000.0, 1000.0))
	var span := field.cell_m * field.chunk_cells
	assert_eq(field.chunk_count(), (floori(3000.0 / span) + 1) * (floori(1000.0 / span) + 1))
	assert_eq(field.memory_bytes(), field.chunk_count() * (field.chunk_cells + 1) ** 2 * 4)
	for p: Vector2 in [Vector2(12.5, 7.0), Vector2(1610.0, 990.0), Vector2(2333.3, 401.0)]:
		_assert_near(field.height_m(p), plane.call(p), 1e-3)


func test_chunks_do_not_depend_on_the_build_order() -> void:
	var bumpy := func(p: Vector2) -> float: return 100.0 + 8.0 * sin(p.x / 90.0) * cos(p.y / 70.0)
	var a := RenderHeightfield.from_dem(bumpy, BOUNDS, _settings(75.0))
	var b := RenderHeightfield.from_dem(bumpy, BOUNDS, _settings(75.0))
	a.prime(Rect2(0.0, 0.0, 3200.0, 1600.0))
	b.prime(Rect2(1700.0, 0.0, 100.0, 100.0))
	b.prime(Rect2(0.0, 0.0, 3200.0, 1600.0))
	for key in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)]:
		var ca := a.chunk(key)
		var cb := b.chunk(key)
		assert_eq(ca.size(), cb.size())
		var worst := 0.0
		for i in ca.size():
			worst = maxf(worst, absf(ca[i] - cb[i]))
		assert_true(worst < 1e-4, "%s differs by %f" % [key, worst])


func test_the_heightfield_of_a_grid_is_smooth_not_tile_shaped() -> void:
	# A slope across the tiles: the old tile blend flattens out around every centre, the field
	# keeps the slope through it.
	var m := 144.0
	var grid := HexGrid.new()
	for row in 12:
		for col in 12:
			var c := MapGenerator.offset_to_axial(col, row)
			var w := Hex.to_world(c, TerrainField.HEX_SIZE)
			grid.set_terrain(c, Terrain.Type.PLAINS)
			grid.set_elevation_m(c, 100.0 + 0.02 * w.x * m)
	var field := RenderHeightfield.new(grid, m)
	field.prime(field.bounds())
	var centre3 := Hex.to_world(MapGenerator.offset_to_axial(6, 6), TerrainField.HEX_SIZE) * m
	var centre := Vector2(centre3.x, centre3.z)
	var rise := field.height_m(centre + Vector2(20, 0)) - field.height_m(centre - Vector2(20, 0))
	_assert_near(rise, 0.02 * 40.0, 0.02)
	# A lone 10 m tile is rounded off, not a flat-topped hexagon.
	grid.set_elevation_m(MapGenerator.offset_to_axial(6, 6), 130.0 + 0.02 * centre.x)
	var peak := RenderHeightfield.new(grid, m)
	peak.prime(peak.bounds())
	var top := peak.height_m(centre) - field.height_m(centre)
	var side := peak.height_m(centre + Vector2(60, 0)) - field.height_m(centre + Vector2(60, 0))
	assert_true(top < 30.0 and top > side and side > 0.0, "top %.2f side %.2f" % [top, side])


# --- rivers -----------------------------------------------------------------------------------


func test_the_bed_is_flat_in_the_middle_third_and_meets_the_surface_at_the_edge() -> void:
	var t := _straight()
	var reach := t.network.reaches[0]
	var i := reach.points.size() / 2
	var p := reach.points[i]
	var surface := reach.surface[i]
	var depth := reach.bed_depth[i]
	_assert_near(t.height_m(p), surface - depth, 1e-3)
	_assert_near(t.height_m(p + Vector2(0, 3.0)), surface - depth, 1e-3)  # within 10 / 3
	assert_true(t.height_m(p + Vector2(0, 7.0)) > surface - depth)
	assert_true(t.height_m(p + Vector2(0, 9.5)) < surface)
	_assert_near(t.height_m(p + Vector2(0, 10.0)), surface, 1e-3)
	assert_true(t.height_m(p + Vector2(0, 11.5)) > surface, "the bank is above the water")


func test_far_from_the_water_the_ground_is_the_dem() -> void:
	var t := _straight()
	assert_eq(t.height_m(Vector2(0.0, 600.0)), 100.0)
	assert_eq(t.height_m(Vector2(300.0, -900.0)), 100.0)


func test_the_outer_bank_of_a_bend_is_a_cut_bank_and_the_inner_one_a_floodplain() -> void:
	var radius := 150.0
	var water := WaterGeometry.new()
	_add_reach(water, _arc(radius), 20.0)
	# A valley along the river: the ground climbs away from it on both sides.
	var dem := func(p: Vector2) -> float: return 100.0 + 0.04 * absf(p.length() - radius)
	var t := _terrain(water, dem)
	var plain := t.settings.floodplain_width(20.0)
	for angle: float in [-0.3, 0.0, 0.3]:
		var dir := Vector2(cos(angle), sin(angle))
		var at := dir * radius
		var surface := t.network.surface_at(at)
		var steep := (
			(t.height_m(dir * (radius + 10.0 + 1.0)) - t.height_m(dir * (radius + 10.0 + 0.2)))
			/ 0.8
		)
		assert_true(
			rad_to_deg(atan(steep)) >= 35.0, "outer bank %.1f deg" % rad_to_deg(atan(steep))
		)
		assert_true(t.height_m(dir * (radius + 10.0 + 1.2)) >= surface + 1.0, "cut bank height")
		for run: float in [3.0, 15.0, 30.0, plain * 0.9]:
			var h := t.height_m(dir * (radius - 10.0 - run))
			assert_true(h > surface, "inner side above the water at %.0f m" % run)
			assert_true(
				h <= surface + 1.5 + 1e-3, "floodplain at %.0f m: %.2f" % [run, h - surface]
			)
		# The DEM there is far higher than the floodplain: it was lowered.
		assert_true(dem.call(dir * (radius - 10.0 - plain * 0.9)) > surface + 2.0)


func test_a_straight_river_is_clean_for_the_validator() -> void:
	var water := WaterGeometry.new()
	_add_reach(water, _arc(150.0), 20.0)
	_add_reach(water, _line(Vector2(-1000, 400), Vector2(1000, 420), 15.0), 8.0)
	var bumpy := func(p: Vector2) -> float: return 100.0 - 0.002 * p.x + 3.0 * sin(p.y / 60.0)
	var counts := _validate(_terrain(water, bumpy, 75.0))
	for rule in GROUND_RULES:
		assert_eq(counts[rule], 0, rule)


# --- lakes ------------------------------------------------------------------------------------


func test_a_lake_bed_lies_at_its_own_level_minus_the_shore_profile() -> void:
	for level: float in [95.0, 300.0]:
		var water := WaterGeometry.new()
		_add_lake(water, _square(Vector2(500, 500), 200.0), level)
		var t := _terrain(water, func(_p: Vector2) -> float: return level + 5.0)
		var s := t.settings
		_assert_near(t.height_m(Vector2(500, 500)), level - s.lake_max_depth_m, 1e-3)
		var shallow := t.height_m(Vector2(310, 500))  # 10 m inside the shore
		_assert_near(shallow, level - 10.0 * s.lake_shore_slope, 1e-3)
		_assert_near(t.height_m(Vector2(300, 520)), level, 1e-3)  # on the shoreline
		var bank := t.height_m(Vector2(296, 500))  # 4 m outside
		_assert_near(bank, level + 4.0 * s.lake_bank_slope, 1e-3)
		assert_eq(t.height_m(Vector2(0, 0)), level + 5.0)  # far away: the DEM


func test_a_lake_island_is_land() -> void:
	var water := WaterGeometry.new()
	water.polygon_ids.append(1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(90.0)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(2)
	for ring in [_square(Vector2.ZERO, 400.0), _square(Vector2.ZERO, 100.0)]:
		water.ring_sizes.append(ring.size())
		water.ring_points.append_array(ring)
	var t := _terrain(water, func(_p: Vector2) -> float: return 92.0)
	assert_true(t.height_m(Vector2(250, 0)) < 90.0, "water between shore and island")
	assert_true(t.height_m(Vector2(0, 0)) > 90.0, "the island is dry")
	assert_true(t.height_m(Vector2(95, 0)) > 90.0, "the island's beach is dry")


# --- the surface and determinism --------------------------------------------------------------


func test_two_builds_give_the_same_ground() -> void:
	var a := _straight()
	var b := _straight()
	for p: Vector2 in [Vector2(3, 4), Vector2(17, -12), Vector2(400, 33)]:
		assert_eq(a.height_m(p), b.height_m(p))


func test_terrain_surface_reads_the_water_terrain_and_units_stand_on_the_water() -> void:
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	var mpu := map.metres_per_world_unit()
	var surface := TerrainSurface.new(grid)
	surface.water = WaterTerrain.for_grid(grid, mpu)
	assert_true(surface.water != null)
	# A reach vertex on the map: the ground is the bed, units stand on the river surface.
	var reach := surface.water.network.reaches[0]
	for i in reach.points.size():
		var w := reach.points[i] / mpu
		if not grid.has_tile(Hex.from_world(Vector3(w.x, 0.0, w.y), TerrainField.HEX_SIZE)):
			continue
		var level := surface.water.to_world_y(reach.surface[i])
		_assert_near(surface.height_at(w.x, w.y), surface.water.height_at(w.x, w.y), 1e-5)
		assert_true(surface.height_at(w.x, w.y) < level)
		_assert_near(surface.ground_height(w.x, w.y), level, 1e-4)
		return
	_fail("no reach vertex on the map")


func test_the_drawn_height_follows_the_grid_relief() -> void:
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	var v := WaterTerrain.vertical_of(grid, map.metres_per_world_unit())
	for c in grid.coords():
		if grid.get_terrain(c) != Terrain.Type.WATER:
			_assert_near(grid.elevation_m(c) * v.x + v.y, grid.elevation(c), 1e-3)


# --- Suwalki ----------------------------------------------------------------------------------


func test_suwalki_battle_map_has_no_ground_errors_and_builds_in_budget() -> void:
	var map := ImportedMap.find(&"suwalki")
	var grid := map.to_grid()
	var started := Time.get_ticks_usec()
	var t := WaterTerrain.for_grid(grid, map.metres_per_world_unit())
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	var counts := _validate(t)
	print(
		(
			"  WaterTerrain suwalki: %.0f ms, %d chunks, %.2f MB, %s"
			% [ms, t.heightfield.chunk_count(), t.memory_bytes() / 1048576.0, counts]
		)
	)
	assert_true(ms < 1500.0, "build %.0f ms" % ms)
	for rule in GROUND_RULES:
		assert_eq(counts[rule], 0, rule)


## The cut of the theatre the terrain viewer shows at operational hex 47, 45, built as the battle
## builds its map (Scenario: the water gathered 500 m around the cut on first use).
func test_suwalki_theatre_cut_has_no_ground_errors_and_builds_in_budget() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapGenerator.offset_to_axial(47, 45))
	var grid := Scenario.from_setup(setup).grid
	var layer := TacticalLayer.find(setup.map_id)
	assert_true(grid.water() != null and grid.water().reach_count() > 0)
	var started := Time.get_ticks_usec()
	var t := WaterTerrain.for_grid(grid, layer.metres_per_world_unit())
	var ms := (Time.get_ticks_usec() - started) / 1000.0
	var counts := _validate(t)
	print(
		(
			"  WaterTerrain suwalki_theatre 47:45: %.0f ms, %d chunks, %.2f MB, %s"
			% [ms, t.heightfield.chunk_count(), t.memory_bytes() / 1048576.0, counts]
		)
	)
	assert_true(ms < 1500.0, "build %.0f ms" % ms)
	for rule in GROUND_RULES:
		assert_eq(counts[rule], 0, rule)
