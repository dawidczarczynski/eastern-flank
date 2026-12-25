extends TestCase
## Road furniture by road class (TASK-218a): the rule table, and the stretches the planner makes for
## the fixtures of the task's acceptance criteria (one straight expressway, a village road, ...).
## The GPU draws what the planner says; tests/unit/test_road_furniture_field.gd covers the shader's
## twin of RoadFurnitureItems.

var _rules: RoadFurnitureRules


func before_each() -> void:
	_rules = RoadFurnitureRules.load_default()


func _run(a: Vector2, b: Vector2, klass: int, bridge := false) -> Dictionary:
	return _poly([a, b], klass, bridge)


func _poly(points: Array, klass: int, bridge := false) -> Dictionary:
	var styles := RoadStyles.load_default()
	var style := RoadStyles.make_style(klass, 0)
	return {
		"line": PackedVector2Array(points),
		"class": klass,
		"half_m": styles.width_m(style) * 0.5,
		"verge_m": styles.verge_m(style),
		"bridge": bridge,
	}


func _plan(
	runs: Array[Dictionary], rect: Rect2, world := {}, bridges: Array[Dictionary] = []
) -> Array[Dictionary]:
	return RoadFurniturePlanner.new(_rules, runs, world, 7, bridges).plan_rect(rect)


## Every item of `slices` of `kind` as {position, s, slice, k}.
func _items(runs: Array[Dictionary], slices: Array[Dictionary], kind: int) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var salt := RoadFurnitureItems.salt_of(_rules, kind)
	for slice in slices:
		if slice["kind"] != kind:
			continue
		var line := ScatterPolyline.packed(runs[slice["run"]]["line"])
		for k in int(slice["count"]):
			var item := RoadFurnitureItems.item(slice, line, k, 7, salt)
			item["slice"] = slice
			item["k"] = k
			result.append(item)
	return result


func _count(slices: Array[Dictionary], kind: int, side := 0) -> int:
	var n := 0
	for slice in slices:
		if slice["kind"] == kind and (side == 0 or slice["side"] == side):
			n += slice["count"]
	return n


func _expressway() -> Array[Dictionary]:
	var runs: Array[Dictionary] = [_poly([Vector2(0, 0), Vector2(500, 0), Vector2(1000, 0)], 1)]
	return runs


func test_rules_resource_has_every_kind_and_keeps_offsets_outside_the_verge() -> void:
	assert_true(_rules != null)
	assert_eq(_rules.problem(RoadStyles.load_default()), "")
	for kind in RoadFurnitureRules.ROW_KINDS:
		var any := false
		for row in _rules.rows:
			any = any or row.kind == kind
		assert_true(any, "a row of kind %d" % kind)
	assert_true(_rules.has_edge_lines(1) and _rules.has_edge_lines(2) and _rules.has_edge_lines(3))
	assert_false(_rules.has_edge_lines(4))


func test_changing_a_rule_value_changes_the_plan() -> void:
	var runs := _expressway()
	var rect := Rect2(-50, -50, 1100, 100)
	var before := _count(_plan(runs, rect), RoadFurnitureRules.Kind.GUARDRAIL)
	for row in _rules.rows:
		if row.kind == RoadFurnitureRules.Kind.GUARDRAIL and row.road_class == 1:
			row.spacing_m *= 2.0
	var after := _count(_plan(runs, rect), RoadFurnitureRules.Kind.GUARDRAIL)
	assert_true(before > 0 and absi(after * 2 - before) < 8, "%d -> %d" % [before, after])


func test_expressway_has_guardrails_on_both_sides_and_signs_but_no_lights_or_zebra() -> void:
	var runs := _expressway()
	var slices := _plan(runs, Rect2(-50, -50, 1100, 100))
	for side in [-1, 1]:
		var n := _count(slices, RoadFurnitureRules.Kind.GUARDRAIL, side)
		assert_true(n >= 240 and n <= 250, "guardrail items on side %d: %d" % [side, n])
	var signs := _count(slices, RoadFurnitureRules.Kind.SIGN)
	assert_true(signs >= 2 and signs <= 3, "a sign about every 400 m: %d" % signs)
	assert_eq(_count(slices, RoadFurnitureRules.Kind.ZEBRA), 0)
	assert_eq(_count(slices, RoadFurnitureRules.Kind.DELINEATOR), 0)
	# No street lights: the junction rule has none here (no junction).
	assert_eq(_count(slices, RoadFurnitureRules.Kind.LIGHT), 0)


func test_expressway_guardrail_has_gaps_at_a_junction_and_a_bridge() -> void:
	var runs := _expressway()
	runs.append(_poly([Vector2(500, -100), Vector2(500, 0), Vector2(500, 100)], 3))
	var bridge: Array[Dictionary] = [{"position": Vector2(800, 0), "span_m": 30.0}]
	var slices := _plan(runs, Rect2(-50, -150, 1100, 300), {}, bridge)
	var rails := _items(runs, slices, RoadFurnitureRules.Kind.GUARDRAIL)
	var near_junction := 0
	var on_bridge := 0
	for item in rails:
		if item["slice"]["run"] != 0:
			continue
		var s: float = item["s"]
		if absf(s - 500.0) < _rules.junction_gap_m:
			near_junction += 1
		if s > 800.0 - 15.0 - _rules.bridge_gap_m and s < 815.0 + _rules.bridge_gap_m:
			on_bridge += 1
	assert_eq(near_junction, 0, "no guardrail at the junction")
	assert_eq(on_bridge, 0, "no guardrail over the bridge deck")
	assert_true(rails.size() > 400, "rails elsewhere: %d" % rails.size())


func test_noise_screen_only_beside_a_building_within_80_m_over_its_span_plus_20_m() -> void:
	var runs: Array[Dictionary] = [_run(Vector2(0, 0), Vector2(600, 0), 1)]
	# A building 50 m north of the edge (z < 0 is the left of an eastbound road) at x 300..320.
	var near_building := func(p: Vector2) -> bool:
		return p.x >= 300 and p.x <= 320 and p.y <= -50 and p.y >= -60
	var slices := _plan(runs, Rect2(-50, -150, 700, 300), {"building": near_building})
	var screens := _items(runs, slices, RoadFurnitureRules.Kind.SCREEN)
	assert_true(screens.size() > 8, "screen panels: %d" % screens.size())
	var lo := INF
	var hi := -INF
	for item in screens:
		assert_eq(item["slice"]["side"], 1, "only on the building's side")
		lo = minf(lo, item["s"])
		hi = maxf(hi, item["s"])
	assert_true(
		lo >= 300.0 - 20.0 - 4.0 and lo <= 300.0 - 20.0 + 4.0, "starts 20 m before: %f" % lo
	)
	assert_true(hi >= 320.0 + 20.0 - 4.0 and hi <= 320.0 + 20.0 + 4.0, "ends 20 m after: %f" % hi)
	var far_building := func(p: Vector2) -> bool:
		return p.x >= 300 and p.x <= 320 and p.y <= -120 and p.y >= -130
	assert_eq(
		_count(
			_plan(runs, Rect2(-50, -150, 700, 300), {"building": far_building}),
			RoadFurnitureRules.Kind.SCREEN
		),
		0
	)


func test_village_road_has_give_way_on_the_minor_arm_lights_and_one_zebra() -> void:
	var runs: Array[Dictionary] = [
		_poly([Vector2(-400, 0), Vector2(100, 0)], 4),
		_poly([Vector2(100, -200), Vector2(100, 0), Vector2(100, 200)], 3),
	]
	var village := func(_p: Vector2) -> bool: return true
	var slices := _plan(runs, Rect2(-450, -250, 600, 500), {"built_up": village})
	var give_way := 1 << RoadFurnitureRules.SignType.GIVE_WAY
	var stop := 1 << RoadFurnitureRules.SignType.STOP
	var arm_signs := 0
	for slice in slices:
		if (
			slice["kind"] == RoadFurnitureRules.Kind.SIGN
			and (slice["param"] & (give_way | stop)) != 0
		):
			assert_eq(slice["run"], 0, "the give-way sign stands on the class-4 arm only")
			arm_signs += slice["count"]
	assert_eq(arm_signs, 1)
	assert_eq(
		_count(slices, RoadFurnitureRules.Kind.ZEBRA), 1, "one zebra crossing near the junction"
	)
	var lights := _items(runs, slices, RoadFurnitureRules.Kind.LIGHT).filter(
		func(i: Dictionary) -> bool: return i["slice"]["run"] == 0
	)
	assert_true(lights.size() >= 8, "street lights: %d" % lights.size())
	var sides := {}
	var s_values: Array[float] = []
	for item in lights:
		sides[item["slice"]["side"]] = true
		s_values.append(item["s"])
	assert_eq(sides.size(), 1, "on one side")
	s_values.sort()
	for i in range(1, s_values.size()):
		var gap := s_values[i] - s_values[i - 1]
		if gap < 60.0:
			assert_true(absf(gap - 40.0) <= 1.0 + 1e-6, "light spacing %f" % gap)
	# The same roads in open land: none of these.
	var open := _plan(runs, Rect2(-450, -250, 600, 500))
	assert_eq(_count(open, RoadFurnitureRules.Kind.LIGHT), 0)
	assert_eq(_count(open, RoadFurnitureRules.Kind.ZEBRA), 0)


func test_furniture_stays_off_ribbons_water_buildings_and_steep_slopes() -> void:
	var runs: Array[Dictionary] = [
		_run(Vector2(0, 0), Vector2(800, 0), 1),
		_run(Vector2(0, 20), Vector2(800, 20), 1),
		_poly([Vector2(300, -100), Vector2(300, 0), Vector2(300, 100)], 3),
	]
	var water := func(p: Vector2) -> bool: return p.x > 600.0 and p.x < 650.0
	var steep := func(p: Vector2) -> float: return p.x * 1.0 if p.x > 700.0 else 0.0
	var slices := _plan(runs, Rect2(-50, -150, 900, 300), {"water": water, "height": steep})
	for kind in RoadFurnitureRules.KIND_COUNT:
		for item in _items(runs, slices, kind):
			var pos: Vector2 = item["position"]
			assert_false(pos.x > 600.0 and pos.x < 650.0, "no furniture on water")
			assert_true(pos.x < 700.0 - 1.0, "none on a 100 % slope")
			for i in runs.size():
				if i == item["slice"]["run"]:
					continue
				var line: PackedVector2Array = runs[i]["line"]
				for k in line.size() - 1:
					var c := Geometry2D.get_closest_point_to_segment(pos, line[k], line[k + 1])
					assert_true(
						c.distance_to(pos) >= runs[i]["half_m"] + runs[i]["verge_m"],
						"kind %d at %s inside road %d" % [kind, pos, i]
					)
	assert_true(_count(slices, RoadFurnitureRules.Kind.GUARDRAIL) > 100)


func test_plan_is_deterministic_and_independent_of_the_chunking() -> void:
	var runs := _expressway()
	runs.append(_poly([Vector2(500, -100), Vector2(500, 0), Vector2(500, 100)], 3))
	var rect := Rect2(-50, -150, 1100, 300)
	var a := _plan(runs, rect)
	var b := _plan(runs, rect)
	assert_true(a == b, "same map twice, same output")
	var halves := _plan(runs, Rect2(-50, -150, 550, 300))
	halves.append_array(_plan(runs, Rect2(500, -150, 550, 300)))
	var whole := RoadFurniturePlanner.counts(a)
	var parts := RoadFurniturePlanner.counts(halves)
	assert_eq(parts, whole, "chunks give the same items as one plan")


func test_roads_without_a_class_or_a_row_get_no_furniture() -> void:
	var runs: Array[Dictionary] = [
		_run(Vector2(0, 0), Vector2(500, 0), 0), _run(Vector2(0, 50), Vector2(500, 50), 6)
	]
	assert_true(_plan(runs, Rect2(-50, -50, 600, 200)).is_empty())


func test_dual_carriageways_get_one_median_barrier_on_the_facing_side() -> void:
	var runs: Array[Dictionary] = [
		_run(Vector2(0, 0), Vector2(400, 0), 1),
		_run(Vector2(400, 20), Vector2(0, 20), 1),
	]
	var slices := _plan(runs, Rect2(-50, -80, 500, 160))
	var barriers := _items(runs, slices, RoadFurnitureRules.Kind.MEDIAN)
	assert_true(barriers.size() > 60, "median barrier items: %d" % barriers.size())
	for item in barriers:
		assert_eq(item["slice"]["run"], 0, "only the road with the lower id builds it")
		var pos: Vector2 = item["position"]
		assert_true(pos.y > 0.0 and pos.y < 20.0, "between the carriageways: %s" % pos)
	# A lone expressway has none.
	assert_eq(
		_count(_plan(_expressway(), Rect2(-50, -80, 1100, 160)), RoadFurnitureRules.Kind.MEDIAN), 0
	)
