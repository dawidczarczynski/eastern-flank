extends TestCase
## Road furniture beside raised roads (TASK-301): it stands on the embankment, not at the old ground
## level, high ramps get guardrails, decks and buried places stay empty, and a map without
## grade-separated crossings gives the stretches it always gave.

const Elevation := preload("res://tests/unit/test_road_elevation.gd")
const Earthworks := preload("res://tests/unit/test_road_earthworks.gd")
const Fixtures := preload("res://tests/fixtures.gd")
const AREA := Rect2(-450, -350, 900, 700)

static var _rules: RoadFurnitureRules
static var _earth: RoadEarthworks
static var _runs: Array[Dictionary]


func before_all() -> void:
	_rules = RoadFurnitureRules.load_default()
	var grid := Fixtures.plains_grid(4)
	grid.set_roads(Elevation.overpass_roads())
	_earth = Earthworks.made(Elevation.overpass_roads(), Earthworks.flat)[1]
	_runs = RoadFurnitureRuns.runs_of(grid)


func after_all() -> void:
	_rules = null
	_earth = null
	_runs = []


static func _plan(earth: RoadEarthworks) -> Array[Dictionary]:
	var runs := _runs.duplicate(true)
	if earth != null:
		for run in earth.runs():
			runs[run]["decks"] = earth.deck_spans(run)
	var planner := RoadFurniturePlanner.new(_rules, runs, {}, 7)
	planner.earthworks = earth
	return planner.plan_rect(AREA)


static func _items(slices: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for slice in slices:
		var salt := RoadFurnitureItems.salt_of(_rules, slice["kind"])
		for k: int in slice["count"]:
			var item := RoadFurnitureItems.item(slice, slice["verts"], k, 7, salt)
			item["run"] = slice["run"]
			item["kind"] = slice["kind"]
			item["side"] = slice["side"]
			item["offset"] = slice["offset_m"]
			result.append(item)
	return result


func test_items_on_a_ramp_get_the_height_of_the_embankment() -> void:
	var slices := _plan(_earth)
	var mpu := MapScale.metres_per_unit
	var raised := 0
	for slice in slices:
		if slice["run"] != Elevation.SLIP:
			continue
		var one: Array[Dictionary] = [slice]
		var pack := RoadFurnitureTexture.pack(
			one, slice["kind"], _rules, mpu, func(_p: Vector2) -> float: return 0.0, _earth
		)
		var data: PackedFloat32Array = pack["data"]
		var first := RoadFurnitureTexture.HEADER_TEXELS * 4
		for v in int(data[1]):
			var s := data[first + 4 * v + 2]
			var height := data[first + 4 * v + 3] * mpu
			var road := _earth.raise_at(Elevation.SLIP, s)
			if road < 1.0:
				continue
			raised += 1
			# On the slope beside the verge: lower than the road by the slope, never at its foot.
			var beside := maxf(float(slice["offset_m"]) - _earth.bank(Elevation.SLIP).half, 0.0)
			assert_true(
				absf(height - (road - beside / RoadEarthworks.SLOPE)) < 0.3,
				"kind %d at %.0f m: %.2f, road %.2f" % [slice["kind"], s, height, road]
			)
	assert_true(raised > 10, "%d vertices checked" % raised)


func test_a_high_ramp_gets_guardrails_on_both_sides() -> void:
	var sides := {}
	for item in _items(_plan(_earth)):
		var high := _earth.raise_at(Elevation.SLIP, item["s"]) > 2.0
		if (
			item["run"] == Elevation.SLIP
			and item["kind"] == RoadFurnitureRules.Kind.GUARDRAIL
			and high
		):
			sides[item["side"]] = int(sides.get(item["side"], 0)) + 1
	assert_true(int(sides.get(1, 0)) > 3 and int(sides.get(-1, 0)) > 3, "rails: %s" % sides)


func test_nothing_stands_on_a_deck_or_inside_an_embankment() -> void:
	for item in _items(_plan(_earth)):
		for span in _earth.deck_spans(item["run"]):
			var s: float = item["s"]
			assert_true(s < span.x or s > span.y, "kind %d on the deck" % item["kind"])
		var own := maxf(_earth.height_at(item["run"], item["s"], item["side"], item["offset"]), 0.0)
		var over := _earth.height_over(item["position"], item["run"])
		assert_true(over <= own + 0.35, "kind %d buried by %.2f m" % [item["kind"], over - own])


func test_without_raised_roads_nothing_changes() -> void:
	assert_eq(_plan(RoadEarthworks.new()), _plan(null))
