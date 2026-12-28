# gdlint: disable=max-public-methods
extends TestCase
## The render heightfield and the ground shaped by the water (TASK-223d, ADR 0034 decisions 2, 3):
## RenderHeightfield (25 m, chunked, smoothed DEM, not tied to hexes) and WaterTerrain (bed under
## the water, banks, cut bank on the outer side of a bend, floodplain on the inner side, lake beds
## at their own level), TerrainSurface reading it, and WaterValidator's ground rules at zero on the
## Suwalki data. Replaces the tests of the stop-gap RiverChannel.

const Fixtures := preload("res://tests/fixtures.gd")
const GROUND_RULES: Array[StringName] = [&"dry_bed", &"flooded_bank", &"shallow"]
const BOUNDS := Rect2(-1500.0, -1500.0, 3000.0, 3000.0)
## Mesh steps of the drawn-height tests (TASK-278; world units, 1 m a unit in the fixture): a fine
## one, the near mesh's 4.5 m and one wider than the narrowest channel (the lifted branch).
const DRAWN_STEPS: Array[float] = [0.05, 4.5, 10.0]

## The TASK-275q fixture's terrain, built once per run.
static var _shared: WaterTerrain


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
			var c := MapTiles.offset_to_axial(col, row)
			var w := Hex.to_world(c, Hex.SIZE)
			grid.set_terrain(c, Terrain.Type.PLAINS)
			grid.set_elevation_m(c, 100.0 + 0.02 * w.x * m)
	var field := RenderHeightfield.new(grid, m)
	field.prime(field.bounds())
	var centre3 := Hex.to_world(MapTiles.offset_to_axial(6, 6), Hex.SIZE) * m
	var centre := Vector2(centre3.x, centre3.z)
	var rise := field.height_m(centre + Vector2(20, 0)) - field.height_m(centre - Vector2(20, 0))
	_assert_near(rise, 0.02 * 40.0, 0.02)
	# A lone 10 m tile is rounded off, not a flat-topped hexagon.
	grid.set_elevation_m(MapTiles.offset_to_axial(6, 6), 130.0 + 0.02 * centre.x)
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


## TASK-247: a pond whose level (from finer data) lies far above or below the smoothed DEM gets a
## bank that slopes back into the DEM – no plateau with a vertical cut at the edge of the shore
## band, no pit wall – within `lake_fade_max_slope`.
func test_a_pond_off_the_dem_level_slopes_back_without_a_cut() -> void:
	for offset: float in [12.0, -12.0]:
		var water := WaterGeometry.new()
		_add_lake(water, _square(Vector2.ZERO, 10.0), 100.0 + offset)
		var t := _terrain(water, _flat)
		var s := t.settings
		var steepest := 0.0
		var previous := t.height_m(Vector2(10.0, 0.0))
		for k in range(1, 600):
			var h := t.height_m(Vector2(10.0 + k * 0.5, 0.0))
			steepest = maxf(steepest, absf(h - previous) / 0.5)
			previous = h
		assert_true(
			steepest <= s.lake_fade_max_slope * 1.05,
			(
				"offset %.0f: steepest bank %.3f (limit %.3f)"
				% [offset, steepest, s.lake_fade_max_slope]
			)
		)
		_assert_near(previous, 100.0, 1e-3, "back on the DEM 300 m out")


## TASK-247: the near mesh (4.5 m) and the coarse lattice (36 m) sample the same ground; around a
## pond off the DEM level they must describe the same relief on land (the ground between lattice
## nodes is smooth enough to be interpolated), here within 1.5 m.
func test_near_and_lattice_spacings_agree_around_a_raised_pond() -> void:
	var water := WaterGeometry.new()
	_add_lake(water, _square(Vector2.ZERO, 10.0), 112.0)
	var t := _terrain(water, _flat)
	var coarse := 36.0
	var worst := 0.0
	for j in range(-12, 12):
		for i in range(-12, 12):
			var p0 := Vector2(i, j) * coarse
			if Rect2(p0, Vector2(coarse, coarse)).intersects(Rect2(-16, -16, 32, 32)):
				continue  # a cell over the pond and its bank top: finer than the lattice step
			var h00 := t.height_m(p0)
			var h10 := t.height_m(p0 + Vector2(coarse, 0.0))
			var h01 := t.height_m(p0 + Vector2(0.0, coarse))
			var h11 := t.height_m(p0 + Vector2(coarse, coarse))
			for b in 8:
				for a in 8:
					var u := a / 8.0
					var v := b / 8.0
					var p := p0 + Vector2(u, v) * coarse
					var lattice := lerpf(lerpf(h00, h10, u), lerpf(h01, h11, u), v)
					worst = maxf(worst, absf(t.height_m(p) - lattice))
	assert_true(worst <= 1.5, "near vs lattice differ by %.2f m" % worst)


## TASK-247: RenderHeightfield.add_offsets adds a bilinear offset grid to the built lattice points;
## points off the grid get nothing, the last row and column are the grid's own values.
func test_add_offsets_is_bilinear_on_the_grid_and_nothing_off_it() -> void:
	var field := RenderHeightfield.from_dem(_flat, BOUNDS, _settings())
	field.prime(Rect2(-100.0, -100.0, 1400.0, 1400.0))
	# 3 x 3 grid 50 m apart from (0, 0): only the middle and the last corner are non-zero.
	var offsets := PackedFloat32Array([0, 0, 0, 0, 4, 0, 0, 0, 8])
	field.add_offsets(Vector2.ZERO, 50.0, Vector2i(3, 3), offsets)
	_assert_near(field.height_m(Vector2(50.0, 50.0)), 104.0, 1e-4, "a grid point")
	_assert_near(field.height_m(Vector2(25.0, 25.0)), 101.0, 1e-4, "bilinear: 4 / 4")
	_assert_near(field.height_m(Vector2(75.0, 75.0)), 103.0, 1e-4, "bilinear: (4 + 8) / 4")
	_assert_near(field.height_m(Vector2(100.0, 100.0)), 108.0, 1e-4, "the last row and column")
	_assert_near(field.height_m(Vector2(125.0, 100.0)), 100.0, 1e-4, "off the grid: nothing")
	_assert_near(field.height_m(Vector2(-25.0, 50.0)), 100.0, 1e-4, "before the grid: nothing")
	_assert_near(field.height_m(Vector2(1000.0, 1000.0)), 100.0, 1e-4, "a chunk with no offsets")


## Largest change of `t`'s ground between samples `step` m apart along `from` -> `to`.
func _steepest_step(t: WaterTerrain, from: Vector2, to: Vector2, step: float) -> float:
	var count := ceili(from.distance_to(to) / step)
	var worst := 0.0
	var previous := t.height_m(from)
	for k in range(1, count + 1):
		var h := t.height_m(from.lerp(to, float(k) / count))
		worst = maxf(worst, absf(h - previous))
		previous = h
	return worst


## TASK-247: two ponds at different levels whose shore bands overlap: no step where the nearest
## shore changes from one to the other (banks averaged by inverse squared distance).
func test_two_overlapping_ponds_leave_no_step_between_them() -> void:
	var water := WaterGeometry.new()
	_add_lake(water, _square(Vector2(-35.0, 0.0), 10.0), 100.5)
	_add_lake(water, _square(Vector2(35.0, 0.0), 10.0), 103.0)
	var t := _terrain(water, _flat)
	for z: float in [0.0, 7.0, 30.0]:
		var worst := _steepest_step(t, Vector2(-25.0, z), Vector2(25.0, z), 0.25)
		assert_true(worst <= 0.15, "z %.0f: step %.3f m in 0.25 m between the ponds" % [z, worst])


## TASK-247: a pond far below the DEM beside a river: its hollow neither cuts a step into the
## river's bank nor lowers the bank below the river's water.
func test_a_pond_in_a_hollow_beside_a_river_keeps_the_bank_dry_and_continuous() -> void:
	var water := WaterGeometry.new()
	_add_reach(water, _line(Vector2(-1000, 0), Vector2(1000, 0), 15.0), 20.0)
	_add_lake(water, _square(Vector2(0.0, 60.0), 15.0), 92.0)
	var t := _terrain(water, _flat)
	var reach := t.network.reaches[0]
	var i := reach.points.size() / 2
	var p := reach.points[i]
	for x: float in [-60.0, -20.0, 0.0, 20.0, 60.0]:
		var surface := t.network.surface_at(Vector2(p.x + x, p.y))
		var bank := t.height_m(Vector2(p.x + x, p.y + 10.0 + WaterValidator.BANK_PROBE_M))
		assert_true(
			bank >= surface - 0.05, "x %.0f: bank %.2f below the water %.2f" % [x, bank, surface]
		)
		var worst := _steepest_step(t, Vector2(p.x + x, 10.5), Vector2(p.x + x, 44.0), 0.25)
		assert_true(worst <= 0.25, "x %.0f: step %.3f m in 0.25 m" % [x, worst])
	assert_eq(_validate(t)[&"flooded_bank"], 0)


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


# --- the water level --------------------------------------------------------------------------


## A lake with an island, a river through it and a river beside it, as the level queries see them.
func _lake_and_rivers() -> WaterTerrain:
	var water := WaterGeometry.new()
	water.polygon_ids.append(1)
	water.polygon_kinds.append(WaterGeometry.PolygonKind.STILL)
	water.polygon_levels.append(90.0)
	water.polygon_level_sources.append(WaterGeometry.LevelSource.TAG)
	water.polygon_ring_counts.append(2)
	for ring in [_square(Vector2(-500, 0), 300.0), _square(Vector2(-500, 0), 60.0)]:
		water.ring_sizes.append(ring.size())
		water.ring_points.append_array(ring)
	_add_reach(water, _line(Vector2(-1200, 500), Vector2(1200, 500), 15.0), 24.0)
	_add_reach(water, _arc(700.0), 8.0)
	return _terrain(water, func(p: Vector2) -> float: return 100.0 + p.x * 0.004)


## Far from all water `water_level_at` answers from the shore and reach indices: everywhere it
## is exactly the network's surface (NAN on land), in the lake, on the island, in and beside the
## rivers and off the indexed area.
func test_the_water_level_is_the_networks_surface_everywhere() -> void:
	var t := _lake_and_rivers()
	var wet := 0
	for z in range(-1700, 1700, 9):
		for x in range(-1700, 1700, 9):
			var p := Vector2(x + 0.37, z + 0.61)
			var expected := t.network.surface_at(p)
			var level := t.water_level_at(p.x, p.y)
			if is_nan(expected):
				assert_true(is_nan(level), "dry at %s: %f" % [p, level])
				if is_nan(level):
					continue
				return
			wet += 1
			assert_eq(level, t.to_world_y(expected), "at %s" % p)
	assert_true(wet > 1000, "wet samples %d" % wet)


## The road drape asks the water level of every ribbon point (millions in a town cut): on land
## away from the water it must not walk a lake's shore.
func test_the_water_level_on_dry_land_beside_a_big_lake_is_cheap() -> void:
	var water := WaterGeometry.new()
	# A long diagonal lake with a detailed shore: its box covers dry land on both sides.
	var ring := _line(Vector2(-1000, -1000), Vector2(1000, 1000), 0.2)
	ring.append_array(_line(Vector2(1000, 1060), Vector2(-1000, -940), 0.2))
	_add_lake(water, ring, 90.0)
	var t := _terrain(water, _flat)
	var points := PackedVector2Array()
	for z in range(-1000, 1000, 20):
		for x in range(-1000, 1000, 20):
			if absf(x - z) > 300.0:
				points.append(Vector2(x, z))
	var started := Time.get_ticks_usec()
	for p in points:
		assert_true(is_nan(t.water_level_at(p.x, p.y)))
	var us := float(Time.get_ticks_usec() - started) / points.size()
	assert_true(us < 10.0, "%.1f us per point over %d points" % [us, points.size()])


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
		if not grid.has_tile(Hex.from_world(Vector3(w.x, 0.0, w.y), Hex.SIZE)):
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
	assert_eq(_zones_hold(t), "")
	for rule in GROUND_RULES:
		assert_eq(counts[rule], 0, rule)


## The cut of the theatre the terrain viewer shows at operational hex 47, 45, built as the battle
## builds its map (Scenario: the water gathered 500 m around the cut on first use).
func test_suwalki_theatre_cut_has_no_ground_errors_and_builds_in_budget() -> void:
	var setup := TerrainViewSetup.build(&"suwalki_theatre", MapTiles.offset_to_axial(47, 45))
	var grid := Scenario.from_setup(setup).map.grid()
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
	# TASK-275q: + ~0.25 s for the dry raster and the tight segment index (cap 1 s at Vilnius).
	assert_true(ms < 1700.0, "build %.0f ms" % ms)
	for rule in GROUND_RULES:
		assert_eq(counts[rule], 0, rule)


# --- the dry fast path (TASK-275q) -------------------------------------------------------------


func _fixture() -> WaterTerrain:
	if _shared == null:
		_shared = Fixtures.lake_and_rivers_water()
	return _shared


## The same terrain without the dry raster (every query takes the full path).
func _without_raster() -> WaterTerrain:
	var t := Fixtures.lake_and_rivers_water()
	t._dry_dims = Vector2i.ZERO
	return t


## Points where the answers change: a jittered 45 m lattice over the indexed area and beyond it,
## plus points just inside and outside every segment's zone and half width (with DRY_MARGIN_M) and
## the shore band of every shore edge.
func _probe_points(t: WaterTerrain) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 2751
	var box := t.area.grow(60.0)
	for j in ceili(box.size.y / 45.0):
		for i in ceili(box.size.x / 45.0):
			pts.append(box.position + Vector2(i + rng.randf(), j + rng.randf()) * 45.0)
	var stride := WaterTerrain.STRIDE
	# The live segments: the last `_segment_count` of `_seg` (all of them since TASK-275q).
	for s in range(t._seg.size() / stride - _segment_count(t), t._seg.size() / stride, 3):
		var o := s * stride
		var a := Vector2(t._seg[o], t._seg[o + 1])
		var b := Vector2(t._seg[o + 2], t._seg[o + 3])
		var n := (b - a).orthogonal().normalized()
		var mid := (a + b) * 0.5
		var hw := (t._seg[o + 5] + t._seg[o + 5 + WaterTerrain._END]) * 0.5
		for d: float in [t._seg[o + stride - 1], hw + WaterTerrain.DRY_MARGIN_M, hw]:
			for e: float in [-0.02, 0.0, 0.02]:
				pts.append(mid + n * (d + e))
				pts.append(mid - n * (d + e))
	for e in range(0, t._edges.size() / WaterTerrain._EDGE, 2):
		var o := e * WaterTerrain._EDGE
		var a := Vector2(t._edges[o], t._edges[o + 1])
		var b := Vector2(t._edges[o + 2], t._edges[o + 3])
		var n := (b - a).orthogonal().normalized()
		var mid := (a + b) * 0.5
		for d: float in [t._band, WaterTerrain.DRY_MARGIN_M, 0.0]:
			for k: float in [-0.02, 0.02]:
				pts.append(mid + n * (d + k))
				pts.append(mid - n * (d + k))
	return pts


## Segments of the network's reaches (what `_index_reaches` indexes).
static func _segment_count(t: WaterTerrain) -> int:
	var count := 0
	for reach in t.network.reaches:
		count += reach.points.size() - 1
	return count


## Every segment's zone lies beyond its widest half width plus DRY_MARGIN_M: `_shape` and `_dry`
## skip a segment at d >= zone before the dryness test (the old `_dry` tested every segment).
static func _zones_hold(t: WaterTerrain) -> String:
	var stride := WaterTerrain.STRIDE
	for s in t._seg.size() / stride:
		var o := s * stride
		var hw := maxf(t._seg[o + 5], t._seg[o + 5 + WaterTerrain._END])
		if not t._seg[o + stride - 1] > hw + WaterTerrain.DRY_MARGIN_M:
			return "segment %d: zone %f, half width %f" % [s, t._seg[o + stride - 1], hw]
	return ""


## Whether point `p` lies within segment `s`'s zone.
static func _reaches(t: WaterTerrain, s: int, p: Vector2) -> bool:
	var o := s * WaterTerrain.STRIDE
	var a := Vector2(t._seg[o], t._seg[o + 1])
	var b := Vector2(t._seg[o + 2], t._seg[o + 3])
	var q := a.lerp(b, WaterGeom.project(p, a, b))
	return q.distance_to(p) < t._seg[o + WaterTerrain.STRIDE - 1]


static func _same(a: float, b: float) -> bool:
	return a == b or (is_nan(a) and is_nan(b))


## Recorded from the shaping before TASK-275q (Dictionary shore distances, one index): the fixture's
## height, shore share, water level and drawn height at a 40 m lattice, bit for bit. Re-record only
## when the ground's shape is changed on purpose.
func test_the_fixtures_ground_is_bit_identical_to_the_recorded_values() -> void:
	var t := _fixture()
	var values := PackedFloat64Array()
	for j in 75:
		for i in 75:
			var p := Vector2(-1500.0 + i * 40.0 + 0.37, -1500.0 + j * 40.0 + 0.61)
			values.append(t.height_at(p.x, p.y))
			values.append(t.shore_at(p.x, p.y))
			var level := t.water_level_at(p.x, p.y)
			values.append(-1e30 if is_nan(level) else level)
			values.append(t.drawn_height_at(p.x, p.y, 4.5))
	assert_eq(values.to_byte_array().hex_encode().md5_text(), "a795ae62f96ea0ba7c33850f717b8b76")


## Recorded from the code before TASK-275q (git 1b02caa) at `_probe_points` – around every
## zone, half width, DRY_MARGIN_M and shore band: height, water level and shore share, bit for bit.
func test_the_ground_at_the_probe_points_is_bit_identical_to_the_recorded_values() -> void:
	var t := _fixture()
	var values := PackedFloat64Array()
	for p in _probe_points(t):
		values.append(t.height_at(p.x, p.y))
		var level := t.water_level_at(p.x, p.y)
		values.append(-1e30 if is_nan(level) else level)
		values.append(t.shore_at(p.x, p.y))
	assert_eq(values.to_byte_array().hex_encode().md5_text(), "3750a625ec890db0cb7ffbafc035b4d4")


func test_every_zone_lies_beyond_the_half_width_and_the_dry_margin() -> void:
	assert_eq(_zones_hold(_fixture()), "")


## The reaches are indexed twice when a pond pulls the heightfield: `_seg` holds one copy.
func test_the_segments_are_indexed_once_after_a_pull() -> void:
	var t := _fixture()
	var pulled := false
	for fade in t._fades:
		pulled = pulled or fade > t.settings.fade_m
	assert_true(pulled, "the fixture's pond pulls the ground")
	assert_eq(t._seg.size(), _segment_count(t) * WaterTerrain.STRIDE)


## A: the dry raster changes no answer: with it and without it every query gives the same value,
## bit for bit, at points around every zone, half width, DRY_MARGIN_M and shore band.
func test_the_dry_raster_changes_no_value() -> void:
	var fast := _fixture()
	var slow := _without_raster()
	var pts := _probe_points(fast)
	var hits := 0
	for p in pts:
		var x := p.x
		var z := p.y
		assert_true(_same(fast.height_at(x, z), slow.height_at(x, z)), "height at %s" % p)
		assert_true(_same(fast.water_level_at(x, z), slow.water_level_at(x, z)), "level at %s" % p)
		var g := fast.height_and_dry(p)
		assert_eq(g, Vector2(slow.height_m(p), 1.0 if slow._dry(p) else 0.0), "fused at %s" % p)
		if fast._dry_cell(p) == WaterTerrain.DEM_CELL:
			hits += 1
	assert_true(hits > pts.size() / 3, "%d of %d points in dry cells" % [hits, pts.size()])


## B: the fused pass's dryness is `_dry` exactly, also without the raster.
func test_the_fused_pass_is_dry_exactly_where_dry_is() -> void:
	var slow := _without_raster()
	var wet := 0
	for p in _probe_points(slow):
		var dry := slow._dry(p)
		assert_eq(slow.height_and_dry(p).y, 1.0 if dry else 0.0, "at %s" % p)
		wet += 0 if dry else 1
	assert_true(wet > 100, "%d wet points" % wet)


## A: a DEM cell lies beyond every segment's zone and every shore band, with no water body, and a
## dry cell holds no water: dense samples of every such cell beside a lower one say so.
func test_the_dry_raster_is_conservative() -> void:
	var t := _fixture()
	var size := WaterTerrain.DRY_CELL_M
	var dims := t._dry_dims
	var checked := [0, 0]
	for j in range(1, dims.y - 1):
		for i in range(1, dims.x - 1):
			var v := t._dry_cells[j * dims.x + i]
			var edge := false
			for n: Vector2i in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				edge = edge or t._dry_cells[(j + n.y) * dims.x + i + n.x] < v
			if v == 0 or not edge:
				continue
			for f: Vector2 in [
				Vector2(0, 0),
				Vector2(0.999, 0),
				Vector2(0, 0.999),
				Vector2(0.999, 0.999),
				Vector2(0.5, 0.5)
			]:
				var p := t.area.position + (Vector2(i, j) + f) * size
				checked[v - 1] += 1
				assert_true(t._dry(p), "wet point %s in a dry cell" % p)
				if v != WaterTerrain.DEM_CELL:
					continue
				var shore := t._cell_index(p, t._shore_cell, t._shore_dims)
				assert_eq(t._inside[shore], 0, "in a body at %s" % p)
				assert_eq(t._edge_start[shore], t._edge_start[shore + 1], "shore edges at %s" % p)
				var cell := t._cell_index(p, t.settings.index_cell_m, t._seg_dims)
				for k in range(t._seg_start[cell], t._seg_start[cell + 1]):
					assert_false(_reaches(t, t._seg_list[k], p), "in reach at %s" % p)
	assert_true(checked[0] > 500 and checked[1] > 500, "samples %s" % [checked])


## C: the tight segment index lists every segment whose zone reaches a point of its cell, in the
## order of the full index.
func test_the_tight_segment_index_keeps_every_segment_in_reach() -> void:
	var t := _fixture()
	var listed := 0
	for p in _probe_points(t):
		var cell := t._cell_index(p, t.settings.index_cell_m, t._seg_dims)
		if cell < 0:
			continue
		var tight := t._zone_list.slice(t._zone_start[cell], t._zone_start[cell + 1])
		var order := -1
		for k in range(t._seg_start[cell], t._seg_start[cell + 1]):
			var s := t._seg_list[k]
			var at := tight.find(s)
			if at >= 0:
				assert_true(at > order, "order at %s" % p)
				order = at
			elif _reaches(t, s, p):
				_fail("segment %d reaches %s but is not listed" % [s, p])
				return
		listed += tight.size()
	assert_true(listed > 0)


## A dry-cell hit is the DEM (rounded as the full path rounds it) with no water level; a point off
## the indexed area takes the full path.
func test_a_dry_cell_is_the_dem_and_off_the_area_is_the_full_path() -> void:
	var t := _fixture()
	var slow := _without_raster()
	var p := Vector2(1100.0, -1100.0)
	assert_eq(t._dry_cell(p), WaterTerrain.DEM_CELL)
	var dem := Vector2(t.heightfield.height_m(p), 0.0).x
	assert_eq(t.height_and_dry(p), Vector2(dem, 1.0))
	assert_eq(t.height_at(p.x, p.y), t.to_world_y(dem))
	assert_true(is_nan(t.water_level_at(p.x, p.y)))
	for off: Vector2 in [t.area.end + Vector2(5, 5), t.area.position - Vector2(3, 1)]:
		assert_true(t._cell_index(off, t.settings.index_cell_m, t._seg_dims) < 0)
		assert_eq(t._dry_cell(off), 0)
		assert_eq(t.height_and_dry(off), Vector2(slow.height_m(off), 0.0))
		assert_true(_same(t.water_level_at(off.x, off.y), slow.water_level_at(off.x, off.y)))


func test_the_dry_raster_is_deterministic() -> void:
	var a := _fixture()
	var b := Fixtures.lake_and_rivers_water()
	assert_true(a._dry_cells.size() > 0)
	assert_eq(a._dry_cells, b._dry_cells)
	assert_eq(a._zone_list, b._zone_list)


## Read-only after the build: threads get the main thread's values.
func test_threads_read_the_same_ground() -> void:
	var t := _fixture()
	var pts := _probe_points(t).slice(0, 3000)
	var expected := PackedFloat64Array()
	for p in pts:
		expected.append(t.height_at(p.x, p.y))
		var level := t.water_level_at(p.x, p.y)
		expected.append(-1.0 if is_nan(level) else level)
	var results: Array[PackedFloat64Array] = [
		PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array()
	]
	var threads: Array[Thread] = []
	for i in results.size():
		var thread := Thread.new()
		thread.start(
			func() -> void:
				var out := PackedFloat64Array()
				for p in pts:
					out.append(t.height_at(p.x, p.y))
					var level := t.water_level_at(p.x, p.y)
					out.append(-1.0 if is_nan(level) else level)
				results[i] = out
		)
		threads.append(thread)
	for thread in threads:
		thread.wait_to_finish()
	for r in results:
		assert_eq(r, expected)


# --- the drawn height, single and batched (TASK-278) --------------------------------------------


## The probe points plus points off the indexed area (the full path) as two coordinate arrays.
func _probe_xz(t: WaterTerrain) -> Array[PackedFloat64Array]:
	var xs := PackedFloat64Array()
	var zs := PackedFloat64Array()
	for p in _probe_points(t):
		xs.append(p.x)
		zs.append(p.y)
	for off: Vector2 in [t.area.end + Vector2(5, 5), t.area.position - Vector2(3, 1)]:
		xs.append(off.x)
		zs.append(off.y)
	return [xs, zs]


## A dry (DEM) cell needs no carving: every segment's zone reaches further than the carve fade,
## so `drawn_height_at` there is the DEM, the same with and without the raster, bit for bit, at
## points around every zone, half width and shore band, for every mesh step.
func test_the_drawn_height_is_the_same_with_and_without_the_raster() -> void:
	var fast := _fixture()
	var slow := _without_raster()
	var hits := 0
	for p in _probe_points(fast):
		for step in DRAWN_STEPS:
			var a := fast.drawn_height_at(p.x, p.y, step)
			var b := slow.drawn_height_at(p.x, p.y, step)
			assert_true(_same(a, b), "drawn at %s step %s: %f vs %f" % [p, step, a, b])
		if fast._dry_cell(p) == WaterTerrain.DEM_CELL:
			hits += 1
	assert_true(hits > 1000, "%d points in dry cells" % hits)


## A carve fade wider than a zone's margin (a coarse mesh) must not take the dry-cell shortcut:
## the values stay the full path's.
func test_a_carve_wider_than_the_zones_takes_the_full_path() -> void:
	var fast := _fixture()
	var slow := _without_raster()
	var step := fast._carve_margin / fast.settings.carve_fade_steps + 5.0
	var carved := 0
	for p in _probe_points(fast):
		var a := fast.drawn_height_at(p.x, p.y, step)
		assert_true(_same(a, slow.drawn_height_at(p.x, p.y, step)), "drawn at %s" % p)
		if fast._dry_cell(p) == WaterTerrain.DEM_CELL and a != fast.height_at(p.x, p.y):
			carved += 1
	assert_true(carved > 0, "a coarse mesh carves some points of dry cells")


## The batch equals one `drawn_height_at` per point (and the path without the raster) at shore,
## river, lake, island, dry and off-area points, for every mesh step.
func test_a_batch_of_drawn_heights_equals_single_calls() -> void:
	var t := _fixture()
	var slow := _without_raster()
	var xz := _probe_xz(t)
	for step in DRAWN_STEPS:
		var batch := t.drawn_heights(xz[0], xz[1], step)
		assert_eq(batch.size(), xz[0].size())
		for k in xz[0].size():
			var single := t.drawn_height_at(xz[0][k], xz[1][k], step)
			var at := "(%f, %f) step %s" % [xz[0][k], xz[1][k], step]
			assert_true(_same(batch[k], single), "batch at " + at)
			assert_true(_same(batch[k], slow.drawn_height_at(xz[0][k], xz[1][k], step)), at)


## A point's batched height does not depend on its neighbours in the batch: shuffled and split
## batches give the same value per point.
func test_drawn_heights_do_not_depend_on_order_or_batch_size() -> void:
	var t := _fixture()
	var xz := _probe_xz(t)
	var n := xz[0].size()
	var whole := t.drawn_heights(xz[0], xz[1], 4.5)
	var order := range(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = 278
	for k in range(n - 1, 0, -1):
		var j := rng.randi_range(0, k)
		var swap: int = order[k]
		order[k] = order[j]
		order[j] = swap
	for size: int in [1, 7, 333, n]:
		var start := 0
		while start < n:
			var xs := PackedFloat64Array()
			var zs := PackedFloat64Array()
			for k in range(start, mini(start + size, n)):
				xs.append(xz[0][order[k]])
				zs.append(xz[1][order[k]])
			var part := t.drawn_heights(xs, zs, 4.5)
			for k in xs.size():
				assert_true(
					_same(part[k], whole[order[start + k]]), "size %d, point %d" % [size, k]
				)
			start += size
	assert_eq(t.drawn_heights(PackedFloat64Array(), PackedFloat64Array(), 4.5).size(), 0)


## The carve raster is conservative: wherever it says carve-free, the carve loop with a fade of
## CARVE_FREE_M lowers and lifts nothing (points across every segment's half width + the reach).
func test_the_carve_raster_is_conservative() -> void:
	var t := _fixture()
	assert_eq(t._carve_cells.size(), t._dry_cells.size())
	var step := WaterTerrain.CARVE_FREE_M / t.settings.carve_fade_steps / t.metres_per_unit
	var stride := WaterTerrain.STRIDE
	var pts := _probe_points(t)
	for s in range(0, t._seg.size() / stride, 2):
		var o := s * stride
		var a := Vector2(t._seg[o], t._seg[o + 1])
		var b := Vector2(t._seg[o + 2], t._seg[o + 3])
		var n := (b - a).orthogonal().normalized()
		var hw := maxf(t._seg[o + 5], t._seg[o + 5 + WaterTerrain._END])
		for f: float in [0.0, 0.3, 0.7]:
			for e: float in [-0.3, 0.0, 0.1, 0.26, 0.5, 2.0, 6.0]:
				var q := a.lerp(b, f)
				pts.append(q + n * (hw + WaterTerrain.CARVE_FREE_M + e))
				pts.append(q - n * (hw + WaterTerrain.CARVE_FREE_M + e))
	var free := 0
	var near := 0
	for p in pts:
		var i := floori((p.x - t.area.position.x) / WaterTerrain.DRY_CELL_M)
		var j := floori((p.y - t.area.position.y) / WaterTerrain.DRY_CELL_M)
		if i < 0 or j < 0 or i >= t._dry_dims.x or j >= t._dry_dims.y:
			continue
		if t._carve_cells[j * t._dry_dims.x + i] != 1:
			continue
		free += 1
		var h := t.height_m(p)
		assert_eq(WaterDrawn.carved(t, p, h, step), t.to_world_y(h), "carved at %s" % p)
		if t._dry_cell(p) != WaterTerrain.DEM_CELL:
			near += 1
	assert_true(near > 100, "%d carve-free points outside DEM cells (%d in all)" % [near, free])


## A fade wider than CARVE_FREE_M (but within every zone's margin) does not read the carve raster:
## the values stay the full path's, and some points of non-DEM cells are carved.
func test_a_fade_beyond_the_carve_raster_takes_the_full_path() -> void:
	var fast := _fixture()
	var slow := _without_raster()
	var fade := (WaterTerrain.CARVE_FREE_M + fast._carve_margin) * 0.5
	assert_true(fade > WaterTerrain.CARVE_FREE_M + 5.0, "margin %f" % fast._carve_margin)
	var step := fade / fast.settings.carve_fade_steps
	var carved := 0
	for p in _probe_points(fast):
		var a := fast.drawn_height_at(p.x, p.y, step)
		assert_true(_same(a, slow.drawn_height_at(p.x, p.y, step)), "drawn at %s" % p)
		if fast._dry_cell(p) != WaterTerrain.DEM_CELL and a != fast.height_at(p.x, p.y):
			carved += 1
	assert_true(carved > 0, "the wide fade carves some points")


func test_the_carve_raster_is_deterministic() -> void:
	assert_eq(_fixture()._carve_cells, Fixtures.lake_and_rivers_water()._carve_cells)
