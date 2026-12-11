extends TestCase
## No plants on the real roads (TASK-202): forest, shrub / grass masks and tree lines read the road
## polylines through FeatureRibbonPlanner, with a crown clearance beyond the verge.

const Fixtures := preload("res://tests/fixtures.gd")

var _styles := RoadStyles.load_default()


func before_each() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


func _line(a: Vector2, b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, b])


func _straight(klass: int) -> Dictionary:
	return {"points": _line(Vector2(-100, 0), Vector2(100, 0)), "class": klass}


func _roads(runs: Array[Dictionary]) -> RoadGeometry:
	var roads := RoadGeometry.new()
	for run in runs:
		var pts: PackedVector2Array = run["points"]
		roads.run_way_ids.append(100)
		roads.run_starts.append(0)
		roads.run_sizes.append(pts.size())
		roads.run_classes.append(run["class"])
		roads.run_surfaces.append(0)
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(0)
		roads.run_layers.append(0)
		roads.run_points.append_array(pts)
	return roads


func _grid(runs: Array[Dictionary]) -> HexGrid:
	var grid := Fixtures.plains_grid(4)
	grid.set_roads(_roads(runs))
	return grid


func _forest_grid(runs: Array[Dictionary]) -> HexGrid:
	var grid := Fixtures.plains_grid(3)
	for c in grid.coords():
		grid.set_terrain(c, Terrain.Type.FOREST)
	grid.set_roads(_roads(runs))
	return grid


func test_forest_stays_off_the_polyline_roads_with_a_crown_clearance() -> void:
	var mpu := MapScale.metres_per_unit
	var run := {"points": _line(Vector2(-400, 0), Vector2(400, 0)), "class": 4}
	var grid := _forest_grid([run])
	var fill := ForestFill.new(
		grid, func(_x: float, _z: float) -> float: return 0.5, 1, Rect2(-4.0, -4.0, 8.0, 8.0)
	)
	# Every centreline point and the carriageway + verge are kept off.
	for x in range(-300, 300, 25):
		assert_false(fill.mask_allows(x / mpu, 0.0), "centreline at %d m" % x)
		assert_false(fill.mask_allows(x / mpu, 3.0 / mpu), "verge at %d m" % x)
	var half := 4.5 * 0.5 + _styles.verge_m(RoadStyles.make_style(4, 0))
	var reach := (half + 3.0) / mpu - 1.5 / ForestFill.MASK_PER_UNIT
	var trees := fill.plan_rect(Rect2(-2.0, -1.0, 4.0, 2.0))
	assert_true(trees.size() > 500, "%d trees" % trees.size())
	for tree in trees:
		var p: Vector3 = tree["position"]
		if absf(p.x * mpu) < 380.0:
			assert_true(absf(p.z) >= reach, "tree %s is off the road" % p)


func test_vegetation_masks_receive_the_polyline_roads() -> void:
	var grid := _grid([_straight(3)])
	var inputs := VegetationMasks._ribbon_inputs(grid)
	assert_eq((inputs["roads"] as Array).size(), 1)
	var mpu := MapScale.metres_per_unit
	var line: PackedVector2Array = (inputs["roads"] as Array)[0][0]
	assert_true(line[0].distance_to(Vector2(-100.0, 0.0) / mpu) < 1e-5)


func test_roadside_trees_and_solitary_trees_keep_a_crown_off_the_road() -> void:
	var mpu := MapScale.metres_per_unit
	var grid := _grid([_straight(1)])
	var half_m := 3.75 + _styles.verge_m(RoadStyles.make_style(1, 0))
	# The avenue of a wide road is moved out by its width.
	var extra := TreeFeatures.roadside_extra_m(grid, 0)
	assert_true(extra > 0.0)
	var line := PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)])
	for key in 6:
		for p in TreeFeatures.roadside_positions(line, key, Rect2(), extra):
			assert_true(absf(p.y) >= half_m + TreeFeatures.ROAD_CROWN_CLEAR_M - 0.31)
	# No tree trunk on the road or within a crown radius of its verge.
	assert_false(TreeFeatures._off_ribbons(grid, 0.0, 1.0 / mpu))
	assert_false(TreeFeatures._off_ribbons(grid, 0.0, (half_m + 1.0) / mpu))
	assert_true(TreeFeatures._off_ribbons(grid, 0.0, (half_m + 3.0) / mpu))
	# Balanced and maps without roads: the avenue is not moved.
	VisualScale.reset()
	assert_eq(TreeFeatures.roadside_extra_m(grid, 0), 0.0)


func test_no_avenue_along_paths_and_a_new_roads_object_is_noticed() -> void:
	var path := {"points": _line(Vector2(-100, 300), Vector2(100, 300)), "class": 6}
	var grid := _grid([_straight(4), path])
	assert_true(TreeFeatures.roadside_allowed(grid, 0), "residential road")
	assert_false(TreeFeatures.roadside_allowed(grid, 1), "path")
	# set_roads on the same grid is noticed (the active cache is keyed on the roads version).
	assert_true(RoadRibbons.active(grid))
	grid.set_roads(RoadGeometry.new())
	assert_false(RoadRibbons.active(grid))
	assert_false(FeatureRibbonPlanner.has_features(grid))
	grid.set_roads(_roads([_straight(4)]))
	assert_true(FeatureRibbonPlanner.has_features(grid))
