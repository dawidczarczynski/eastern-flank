extends TestCase
## The earth under the raised roads (TASK-301, RoadEarthworks): one embankment under parallel
## carriageways, the footprint the plants are kept off, the heights the furniture stands on.

const Elevation := preload("res://tests/unit/test_road_elevation.gd")
const Fixtures := preload("res://tests/fixtures.gd")


func after_each() -> void:
	MapScale.reset()


static func flat(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(points.size())
	return out


## Two class-1 carriageways `apart` metres from each other (centre lines), both over a road.
static func parallel_roads(apart: float) -> RoadGeometry:
	var roads := RoadGeometry.new()
	Elevation.add_run(roads, PackedVector2Array([Vector2(-400, 0), Vector2(400, 0)]), 3)
	for x: float in [0.0, apart]:
		Elevation.add_run(
			roads,
			PackedVector2Array([Vector2(x, -20), Vector2(x, 20)]),
			1,
			RoadGeometry.FLAG_BRIDGE,
			1
		)
		Elevation.add_run(roads, PackedVector2Array([Vector2(x, 20), Vector2(x, 300)]), 1)
	return roads


## [elevation, earthworks, half, verge] of `roads`.
static func made(roads: RoadGeometry, ground: Callable) -> Array:
	var w := Elevation.widths(roads)
	var elevation := Elevation.solve(roads, ground)
	return [elevation, RoadEarthworks.of(elevation, ground, w[0], w[1]), w[0], w[1]]


func test_parallel_carriageways_share_one_embankment() -> void:
	var all := made(parallel_roads(16.0), flat)
	var earth: RoadEarthworks = all[1]
	var left := earth.bank(2)
	var right := earth.bank(4)
	assert_true(left != null and right != null)
	# Between the two verges the earth is as high as the roads, all the way across.
	for z: float in [25.0, 50.0, 80.0]:
		var top := left.profile.height_at(z - 20.0)
		assert_true(top > 1.0, "raised at z %.0f" % z)
		for x in range(0, 17):
			var h := earth.height_over(Vector2(x, z))
			assert_true(absf(h - top) < 0.1, "x %d z %.0f: %.2f, road %.2f" % [x, z, h, top])
	# The outer slopes still run down to the terrain.
	assert_eq(left.shared.count(1), right.shared.count(1))
	assert_true(earth.height_over(Vector2(-left.half - 9.0, 25.0)) < 1.0)
	# The drawn halves meet: a vertex of each lies on or past the middle between them.
	var middle := 8.0
	var k := left.top.size() / 4
	var reaches := [0.0, 0.0]
	for side in 2:
		if left.shared[2 * k + side] == 1:
			reaches[0] = left.feet[2 * k + side].x
		if right.shared[2 * k + side] == 1:
			reaches[1] = right.feet[2 * k + side].x
	assert_true(reaches[0] >= middle and reaches[1] <= middle, "no gap: %s" % [reaches])
	assert_true(reaches[0] - reaches[1] < 1.0, "hardly any overlap")


func test_a_wide_gap_keeps_two_embankments_and_the_change_is_gradual() -> void:
	var bottoms := PackedFloat32Array()
	for apart: float in [16.0, 24.0, 28.0, 32.0, 36.0, 40.0, 60.0]:
		var all := made(parallel_roads(apart), flat)
		var earth: RoadEarthworks = all[1]
		var bottom := earth.height_over(Vector2(apart * 0.5, 25.0))
		bottoms.append(maxf(bottom, 0.0))
	for i in range(1, bottoms.size()):
		assert_true(bottoms[i] <= bottoms[i - 1] + 0.01, "deeper with the gap: %s" % bottoms)
		assert_true(bottoms[i - 1] - bottoms[i] < 4.5, "no sudden change: %s" % bottoms)
	assert_eq(bottoms[-1], 0.0, "far apart: the terrain lies between them")


func test_one_road_keeps_its_plain_slopes() -> void:
	var all := made(Elevation.overpass_roads(), Elevation.slope)
	var earth: RoadEarthworks = all[1]
	var bank := earth.bank(Elevation.SOUTH)
	assert_eq(bank.shared.count(1), 0)
	for k in bank.top.size():
		if is_nan(bank.feet[2 * k].x):
			continue
		for side in 2:
			var foot := bank.feet[2 * k + side]
			var p := Vector2(foot.x, foot.z)
			var ground := Elevation.slope(PackedVector2Array([p]))[0]
			assert_true(absf(foot.y - (ground - RoadEarthworks.FOOT_SINK_M)) < 1e-3)
			var run := p.distance_to(bank.profile.points[k]) - bank.half
			var fall := bank.top[k] - ground
			assert_true(absf(run - RoadEarthworks.SLOPE * fall) < 0.5, "1 : 1.5")


func test_height_beside_the_road_follows_the_slope() -> void:
	var all := made(Elevation.overpass_roads(), flat)
	var earth: RoadEarthworks = all[1]
	var bank := earth.bank(Elevation.NORTH)
	var top := bank.profile.height_at(10.0)
	assert_true(absf(earth.height_at(Elevation.NORTH, 10.0, 1, 1.0) - top) < 1e-3, "on the road")
	for side: int in [1, -1]:
		var beside := earth.height_at(Elevation.NORTH, 10.0, side, bank.half + 1.5)
		assert_true(absf(beside - (top - 1.0)) < 0.1, "1.5 m past the edge: 1 m lower")
		assert_eq(
			earth.height_at(Elevation.NORTH, 10.0, side, bank.half + 12.0), RoadElevation.NONE
		)
	assert_eq(earth.height_at(Elevation.EXPRESSWAY, 10.0, 1, 1.0), RoadElevation.NONE)
	assert_eq(earth.height_at(Elevation.NORTH, 275.0, 1, 1.0), RoadElevation.NONE, "at grade")


func test_the_whole_footprint_is_kept_clear_of_plants() -> void:
	var grid := Fixtures.plains_grid(4)
	grid.set_roads(Elevation.overpass_roads())
	var mpu := MapScale.metres_per_unit
	var earth: RoadEarthworks = made(Elevation.overpass_roads(), flat)[1]
	# 7 m beside the south approach near the deck: past the road's own clearance, on the slope.
	var bank := earth.bank(Elevation.SOUTH)
	var slope := Vector2(bank.half + 7.0, -30.0) / mpu
	var beyond := Vector2(bank.half + 16.0, -30.0) / mpu
	assert_true(earth.height_over(slope * mpu) > 0.5, "the point is under the slope")
	assert_true(FeatureRibbonPlanner.is_clear(grid, slope.x, slope.y), "before: a tree stood there")
	assert_true(TreeFeatures._off_ribbons(grid, slope.x, slope.y), "before: a roadside row too")
	var before := FeatureRibbonPlanner.clearance_index(grid)
	FeatureRibbonPlanner.set_footprints(grid, &"roads", earth.footprints(mpu))
	assert_true(not FeatureRibbonPlanner.is_clear(grid, slope.x, slope.y), "none on the slope")
	assert_true(FeatureRibbonPlanner.is_clear(grid, beyond.x, beyond.y), "beside it they stand")
	var near := RibbonNearCells.new(grid, 0.2)
	assert_true(not near.is_clear(slope.x, slope.y) and near.is_clear(beyond.x, beyond.y))
	for cells: RibbonNearCells in [null, near]:
		assert_true(not TreeFeatures._off_ribbons(grid, slope.x, slope.y, cells), "no roadside row")
		assert_true(TreeFeatures._off_ribbons(grid, beyond.x, beyond.y, cells))
	for kind: int in before:
		if kind != FeatureRibbonPlanner.Kind.EARTHWORK:
			assert_eq(FeatureRibbonPlanner.clearance_index(grid)[kind], before[kind], "as before")
	# Every foot on the terrain is covered.
	for foot in bank.feet:
		if not is_nan(foot.x):
			assert_true(not FeatureRibbonPlanner.is_clear(grid, foot.x / mpu, foot.z / mpu))
	# A second source (the railways) adds to the first; an empty one takes its own back.
	var line: Array[PackedVector2Array] = [PackedVector2Array([Vector2(3, 3), Vector2(3, 4)])]
	var half: Array[PackedFloat32Array] = [PackedFloat32Array([0.1, 0.1])]
	var other := {"lines": line, "half_widths": half, "discs": PackedVector3Array()}
	FeatureRibbonPlanner.set_footprints(grid, &"rail", other)
	assert_true(not FeatureRibbonPlanner.is_clear(grid, 3.05, 3.5))
	assert_true(not FeatureRibbonPlanner.is_clear(grid, slope.x, slope.y))
	FeatureRibbonPlanner.set_footprints(grid, &"rail", {})
	assert_true(FeatureRibbonPlanner.is_clear(grid, 3.05, 3.5))
	FeatureRibbonPlanner.clear_footprints(grid)
	assert_true(FeatureRibbonPlanner.is_clear(grid, slope.x, slope.y))


func test_the_masks_and_the_forest_leave_the_footprint_free() -> void:
	var grid := Fixtures.plains_grid(4)
	grid.set_roads(Elevation.overpass_roads())
	var mpu := MapScale.metres_per_unit
	var earth: RoadEarthworks = made(Elevation.overpass_roads(), flat)[1]
	var plan := earth.footprints(mpu)
	var area := Rect2(-1, -1, 4, 4)
	var slope := Vector2(earth.bank(Elevation.SOUTH).half + 7.0, -30.0) / mpu
	var bare := VegetationMasks.build(area, {"grid": grid})
	var with := VegetationMasks.build(area, {"grid": grid, "footprints": plan})
	assert_true(bare.habitat_at(slope.x, slope.y) != VegetationMasks.Habitat.KEEP_OFF)
	assert_eq(with.habitat_at(slope.x, slope.y), VegetationMasks.Habitat.KEEP_OFF)
	var size := ForestMaskSource.mask_size(area, ForestFill.MASK_PER_UNIT)
	var stand := Image.create(size.x, size.y, false, Image.FORMAT_L8)
	stand.fill(Color.WHITE)
	assert_true(ForestFill.clear_footprints(stand, area, {}) == stand, "nothing: untouched")
	var cleared := ForestFill.clear_footprints(stand, area, plan)
	var texel := Vector2i(((slope - area.position) * ForestFill.MASK_PER_UNIT).floor())
	assert_eq(cleared.get_pixelv(texel).r, 0.0)
	assert_eq(cleared.get_pixel(size.x - 1, size.y - 1).r, 1.0)
