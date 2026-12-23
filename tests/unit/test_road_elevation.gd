extends TestCase
## The height profile of the grade-separated crossings (TASK-255, RoadElevation): an overpass
## deck CLEARANCE_M + DECK_M over the lower road, ramps within the class grade down to the
## terrain, a slip road at a deck end sharing the node height, a valley viaduct, flat data errors
## counted, river bridges left alone, determinism.

const Fixtures := preload("res://tests/fixtures.gd")

## Run ids of the overpass fixture.
const EXPRESSWAY := 0
const DECK := 1
const SOUTH := 2
const NORTH := 3
const SLIP := 4


static func add_run(
	roads: RoadGeometry, pts: PackedVector2Array, klass: int, flags := 0, layer := 0
) -> void:
	roads.run_way_ids.append(roads.run_count() + 1)
	roads.run_starts.append(0)
	roads.run_sizes.append(pts.size())
	roads.run_classes.append(klass)
	roads.run_surfaces.append(0)
	roads.run_widths.append(0.0)
	roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
	roads.run_flags.append(flags)
	roads.run_layers.append(layer)
	roads.run_points.append_array(pts)


## A class-1 road along x at grade, a class-4 bridge run (layer 1) across it at 90 degrees with
## its two approaches, and a class-2 slip road leaving the north deck end.
static func overpass_roads() -> RoadGeometry:
	var roads := RoadGeometry.new()
	add_run(roads, PackedVector2Array([Vector2(-400, 0), Vector2(400, 0)]), 1)
	add_run(
		roads, PackedVector2Array([Vector2(0, -20), Vector2(0, 20)]), 4, RoadGeometry.FLAG_BRIDGE, 1
	)
	add_run(roads, PackedVector2Array([Vector2(0, -300), Vector2(0, -20)]), 4)
	add_run(roads, PackedVector2Array([Vector2(0, 20), Vector2(0, 300)]), 4)
	add_run(roads, PackedVector2Array([Vector2(0, 20), Vector2(120, 110), Vector2(300, 160)]), 2)
	return roads


## Ground heights (metres) of a gentle slope: 2 m + 1 % to the east.
static func slope(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in points:
		out.append(2.0 + 0.01 * p.x)
	return out


## A valley along x = 500: 12 m deep, 40 m wide.
static func valley(points: PackedVector2Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for p in points:
		out.append(-12.0 * exp(-pow((p.y) / 40.0, 2.0)) if absf(p.x - 500.0) < 50.0 else 0.0)
	return out


static func widths(roads: RoadGeometry) -> Array[PackedFloat32Array]:
	var half := PackedFloat32Array()
	var verge := PackedFloat32Array()
	for i in roads.run_count():
		half.append(roads.run_width_m(i, RoadRibbons.styles()) * 0.5)
		verge.append(RoadRibbons.verge_m(roads.run_style(i)))
	return [half, verge]


static func courses(roads: RoadGeometry) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for i in roads.run_count():
		out.append(roads.run_polyline(i))
	return out


static func solve(roads: RoadGeometry, ground: Callable, skip := Callable()) -> RoadElevation:
	var w := widths(roads)
	return RoadElevation.solve(roads, courses(roads), ground, w[0], w[1], Callable(), skip)


## Steepest grade between neighbouring raised samples of `prof`.
static func steepest(prof: RoadElevation.Profile) -> float:
	var worst := 0.0
	for k in range(1, prof.points.size()):
		if not (prof.raised(k - 1) and prof.raised(k)):
			continue
		var d := prof.along[k] - prof.along[k - 1]
		worst = maxf(worst, absf(prof.height[k] - prof.height[k - 1]) / d)
	return worst


func test_overpass_deck_stands_6_7_m_over_the_lower_road() -> void:
	var elevation := solve(overpass_roads(), slope)
	assert_eq(elevation.crossings.size(), 1, "one grade-separated crossing")
	var c: Dictionary = elevation.crossings[0]
	assert_eq(c["upper"], DECK)
	assert_eq(c["lower"], EXPRESSWAY)
	var deck := elevation.profile(DECK)
	assert_true(deck != null, "the bridge run is raised")
	var lower_surface := 2.0  # the slope at x = 0
	var top := deck.height_at(20.0)
	assert_true(
		absf(top - lower_surface - 6.7) <= 0.1, "deck top %.2f m over the road" % (top - 2.0)
	)
	for k in deck.points.size():
		assert_eq(deck.deck[k], 1, "every bridge sample is deck")
	assert_true(elevation.profile(EXPRESSWAY) == null, "the lower road is not raised")


func test_ramps_stay_within_the_class_grade_and_meet_the_terrain() -> void:
	var elevation := solve(overpass_roads(), slope)
	for run in [SOUTH, NORTH]:
		var prof := elevation.profile(run)
		assert_true(prof != null, "approach %d raised" % run)
		assert_true(
			steepest(prof) <= RoadElevation.GRADE_OTHER + 1e-4, "grade %.4f" % steepest(prof)
		)
		assert_eq(prof.deck[prof.points.size() / 2], 0, "an approach is an embankment")
		# The far end lies on the terrain: the ramp met it before.
		var last := prof.points.size() - 1 if run == NORTH else 0
		assert_true(not prof.raised(last), "approach %d ends on the ground" % run)
		# Where the ramp meets the terrain the height crosses the ground with no step.
		var found := false
		for k in range(1, prof.points.size()):
			if prof.raised(k - 1) != prof.raised(k):
				found = true
				var lo := k if prof.raised(k - 1) else k - 1
				var drop := prof.ground[lo] - prof.height[lo]
				assert_true(drop >= -RoadElevation.RAISED_MIN_M, "foot below or on the ground")
				assert_true(drop <= RoadElevation.GRADE_OTHER * RoadRibbons.MAX_STEP_M + 1e-3)
		assert_true(found, "the ramp of %d meets the terrain" % run)


func test_slip_road_rises_with_the_deck_end() -> void:
	var elevation := solve(overpass_roads(), slope)
	var deck := elevation.profile(DECK)
	var slip := elevation.profile(SLIP)
	assert_true(slip != null, "the slip road is raised")
	var node_deck := deck.height[deck.points.size() - 1]
	assert_true(absf(slip.height[0] - node_deck) <= 0.01, "one height at the node")
	assert_true(steepest(slip) <= RoadElevation.GRADE_MAIN + 1e-4, "grade %.4f" % steepest(slip))


func test_valley_viaduct_runs_straight_between_its_ends() -> void:
	var roads := RoadGeometry.new()
	add_run(
		roads,
		PackedVector2Array([Vector2(500, -100), Vector2(500, 100)]),
		3,
		RoadGeometry.FLAG_BRIDGE,
		1
	)
	var elevation := solve(roads, valley)
	var prof := elevation.profile(0)
	assert_true(prof != null, "the viaduct is raised")
	var a := prof.ground[0]
	var b := prof.ground[prof.points.size() - 1]
	for k in prof.points.size():
		var chord := lerpf(a, b, prof.along[k] / 200.0)
		assert_true(absf(prof.height[k] - chord) < 1e-3, "straight deck")
		assert_eq(prof.deck[k], 1)
	assert_eq(elevation.crossings.size(), 0)


func test_a_small_bridge_on_flat_ground_stays_flat() -> void:
	var roads := RoadGeometry.new()
	add_run(
		roads, PackedVector2Array([Vector2(0, -10), Vector2(0, 10)]), 4, RoadGeometry.FLAG_BRIDGE, 0
	)
	assert_true(solve(roads, slope).is_empty(), "no valley, no road below: not raised")


func test_two_layer_0_runs_crossing_stay_flat_and_are_counted() -> void:
	var roads := RoadGeometry.new()
	add_run(roads, PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 3)
	add_run(roads, PackedVector2Array([Vector2(0, -100), Vector2(0, 100)]), 4)
	var elevation := solve(roads, slope)
	assert_true(elevation.is_empty(), "nothing raised")
	assert_eq(RoadElevation.count_flat_crossings(roads, courses(roads)), 1, "counted")
	# Two layer-1 runs crossing (no bridge flag) are flat too, counted by the solver.
	var raised := RoadGeometry.new()
	add_run(raised, PackedVector2Array([Vector2(-100, 0), Vector2(100, 0)]), 3, 0, 1)
	add_run(raised, PackedVector2Array([Vector2(0, -100), Vector2(0, 100)]), 4, 0, 1)
	var both := solve(raised, slope)
	assert_true(both.is_empty())
	assert_eq(both.flat_crossings, 1)


func test_a_junction_with_a_shared_node_is_no_crossing() -> void:
	var roads := RoadGeometry.new()
	add_run(roads, PackedVector2Array([Vector2(-100, 0), Vector2(0, 0), Vector2(100, 0)]), 3)
	add_run(roads, PackedVector2Array([Vector2(0, -100), Vector2(0, 0), Vector2(0, 100)]), 4, 0, 1)
	var elevation := solve(roads, slope)
	assert_eq(elevation.crossings.size(), 0)
	assert_true(elevation.is_empty())


func test_a_river_bridge_is_left_to_the_water_bridges() -> void:
	var roads := overpass_roads()
	var skip := func(run: int) -> bool: return run == DECK
	var elevation := solve(roads, slope, skip)
	assert_true(elevation.is_empty(), "a skipped bridge run raises nothing")


func test_same_input_gives_the_same_profile() -> void:
	var a := solve(overpass_roads(), slope)
	var b := solve(overpass_roads(), slope)
	assert_eq(a.raised_runs(), b.raised_runs())
	for run in a.raised_runs():
		assert_eq(a.profile(run).height, b.profile(run).height, "run %d" % run)
		assert_eq(a.profile(run).deck, b.profile(run).deck, "run %d" % run)


func test_layer_only_upper_road_gets_a_deck_over_the_lower_road() -> void:
	var roads := RoadGeometry.new()
	add_run(roads, PackedVector2Array([Vector2(-400, 0), Vector2(400, 0)]), 1)
	add_run(roads, PackedVector2Array([Vector2(0, -300), Vector2(0, 300)]), 3, 0, 1)
	var elevation := solve(roads, slope)
	var prof := elevation.profile(1)
	assert_true(prof != null)
	assert_true(absf(prof.height_at(300.0) - 8.7) <= 0.1, "deck over the crossing")
	assert_eq(prof.deck[prof.along.bsearch(300.0)], 1, "deck over the lower road")
	assert_eq(prof.deck[0], 0, "embankment / ground at the ends")
	assert_true(steepest(prof) <= RoadElevation.GRADE_OTHER + 1e-4)


func test_patch_height_near_a_raised_node() -> void:
	var elevation := solve(overpass_roads(), slope)
	var deck := elevation.profile(DECK)
	var h := elevation.height_near(Vector2(0.5, 21.0), Vector2(0, 20))
	assert_true(absf(h - deck.height[deck.points.size() - 1]) < 0.3, "the node's height")
	assert_eq(elevation.height_near(Vector2(200, 0), Vector2(400, 0)), RoadElevation.NONE)


func test_a_short_slip_road_comes_down_to_the_lower_road() -> void:
	# 60 m from the deck's end to the expressway: too short for 5 %.
	var roads := RoadGeometry.new()
	add_run(roads, PackedVector2Array([Vector2(-400, 0), Vector2(60, 0), Vector2(400, 0)]), 1)
	add_run(
		roads, PackedVector2Array([Vector2(0, -20), Vector2(0, 20)]), 4, RoadGeometry.FLAG_BRIDGE, 1
	)
	add_run(roads, PackedVector2Array([Vector2(0, 20), Vector2(0, 300)]), 4)
	add_run(roads, PackedVector2Array([Vector2(0, 20), Vector2(60, 0)]), 2)
	var elevation := solve(roads, slope)
	var slip := elevation.profile(3)
	var last := slip.points.size() - 1
	assert_true(absf(slip.height[last] - slip.ground[last]) < 0.01, "no step at the lower road")
	assert_true(
		absf(slip.height[0] - elevation.profile(1).height[0]) < 0.01, "the deck's height at the top"
	)
	for k in range(1, last + 1):
		var fall := slip.height[k - 1] - slip.height[k]
		assert_true(fall > 0.0 and fall < 0.6, "even: %.2f m at sample %d" % [fall, k])
	assert_true(elevation.profile(0) == null, "the lower road stays down")


func test_the_ground_is_asked_twice() -> void:
	var asked := [0, 0]
	var ground := func(points: PackedVector2Array) -> PackedFloat32Array:
		asked[0] += 1
		asked[1] += points.size()
		return slope(points)
	var elevation := solve(overpass_roads(), ground)
	assert_eq(asked[0], 2, "queries")
	var samples := 0
	for run in elevation.raised_runs():
		samples += elevation.profile(run).points.size()
	assert_true(asked[1] < samples, "%d points for %d samples" % [asked[1], samples])
