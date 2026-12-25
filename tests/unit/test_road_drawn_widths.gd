extends TestCase
## The steady street width of TASK-314: RoadDrawnWidths on fixture streets.

const TAG := RoadGeometry.WidthSource.TAG
const LANES := RoadGeometry.WidthSource.LANES
const CLASS := RoadGeometry.WidthSource.CLASS_DEFAULT


func after_each() -> void:
	MapScale.reset()
	VisualScale.reset()


func assert_near(actual: float, expected: float, within: float, message := "") -> void:
	assert_true(
		absf(actual - expected) <= within, "%.3f, not %.3f. %s" % [actual, expected, message]
	)


static func grid_of(runs: Array) -> HexGrid:
	var roads := RoadGeometry.new()
	for run: Dictionary in runs:
		var points: PackedVector2Array = run["points"]
		roads.run_way_ids.append(roads.run_count() + 1)
		roads.run_starts.append(0)
		roads.run_sizes.append(points.size())
		roads.run_classes.append(run.get("class", 2))
		roads.run_surfaces.append(0)
		roads.run_widths.append(run.get("width", 0.0))
		roads.run_width_sources.append(TAG if run.has("width") else CLASS)
		roads.run_flags.append(run.get("flags", 0))
		roads.run_layers.append(0)
		roads.run_points.append_array(points)
	var grid := HexGrid.new()
	grid.set_roads(roads)
	return grid


## Runs along z = 0, one behind the other: [length, width (0 = no data)].
static func chain(pieces: Array, class_id := 2) -> Array:
	var runs: Array = []
	var x := 0.0
	for piece: Array in pieces:
		var run := {
			"class": class_id,
			"points": PackedVector2Array([Vector2(x, 0), Vector2(x + piece[0], 0)])
		}
		if piece[1] > 0.0:
			run["width"] = piece[1]
		runs.append(run)
		x += piece[0]
	return runs


static func side_road(x: float, class_id := 4) -> Dictionary:
	return {"class": class_id, "points": PackedVector2Array([Vector2(x, 0), Vector2(x, 80)])}


static func widths_of(runs: Array) -> RoadDrawnWidths:
	return RoadDrawnWidths.of(grid_of(runs))


func _all(widths: RoadDrawnWidths, count: int, width: float) -> void:
	for run in count:
		assert_false(widths.is_tapered(run), "run %d" % run)
		assert_near(widths.half_at(run, 5.0) * 2.0, width, 0.001, "run %d" % run)


func test_a_street_keeps_its_measured_width_where_the_data_has_none() -> void:
	_all(widths_of(chain([[100, 7.0], [80, 0.0], [120, 7.0]])), 3, 7.0)


func test_a_run_of_nearly_the_same_width_takes_the_prevailing_one() -> void:
	_all(widths_of(chain([[100, 7.0], [80, 9.0], [120, 7.0]])), 3, 7.0)
	_all(widths_of(chain([[60, 7.0], [200, 8.0]])), 2, 8.0)


func test_a_short_narrow_piece_takes_the_width_of_its_neighbours() -> void:
	_all(widths_of(chain([[100, 10.5], [30, 7.0], [100, 10.5]])), 3, 10.5)
	var long := widths_of(chain([[100, 10.5], [60, 7.0], [100, 10.5]]))
	assert_near(long.half_at(1, 30.0) * 2.0, 7.0, 0.001, "a long one is real")


func test_one_measured_lane_does_not_widen_a_long_street_without_data() -> void:
	var widths := widths_of(chain([[400, 0.0], [70, 10.5], [400, 0.0]], 4))
	assert_near(widths.half_at(0, 100.0) * 2.0, 4.5, 0.001)
	assert_near(widths.half_at(1, 35.0) * 2.0, 10.5, 0.001)
	assert_near(widths.half_at(2, 100.0) * 2.0, 4.5, 0.001)


func test_a_short_piece_with_an_extra_lane_keeps_it() -> void:
	var widths := widths_of(chain([[100, 7.0], [30, 10.5], [100, 7.0]]))
	assert_near(widths.half_at(1, 15.0) * 2.0, 10.5, 0.05)
	assert_near(widths.half_at(1, 0.0) * 2.0, 7.0, 0.001)
	assert_near(widths.half_at(1, 30.0) * 2.0, 7.0, 0.001)


func test_another_class_or_kind_is_another_street() -> void:
	var runs := chain([[100, 7.0], [100, 0.0]])
	runs[1]["class"] = 3
	var widths := widths_of(runs)
	assert_near(widths.half_at(0, 5.0) * 2.0, 7.0, 0.001)
	assert_near(widths.half_at(1, 5.0) * 2.0, 5.0, 0.001)


func test_a_lane_more_begins_with_a_taper_and_is_whole_at_the_junction() -> void:
	# Two lanes, a turn lane over 60 m, a junction, two lanes again.
	var runs := chain([[200, 7.0], [60, 10.5], [200, 7.0]])
	runs.append(side_road(260.0))
	var grid := grid_of(runs)
	var widths := RoadDrawnWidths.of(grid)
	var before := widths.half_at(0, 200.0) * 2.0
	assert_near(before, 7.0, 0.001, "the narrow road keeps its width up to the lane")
	for run in [1, 2]:
		var along: PackedFloat32Array = widths.sections(run)[1]
		for at in along:
			var here := widths.half_at(run, at) * 2.0
			assert_true(absf(here - before) <= 0.15 + 0.001, "%.2f to %.2f m" % [before, here])
			before = here
	assert_near(widths.half_at(1, 31.0) * 2.0, 10.5, 0.001, "30 m long")
	assert_near(widths.half_at(1, 60.0) * 2.0, 10.5, 0.001, "whole at the junction")
	assert_near(widths.half_at(2, 0.0) * 2.0, 10.5, 0.001, "and across it")
	assert_near(widths.half_at(2, 8.0) * 2.0, 10.5, 0.001, "to the end of the kerb returns")
	assert_near(widths.half_at(2, 60.0) * 2.0, 7.0, 0.001)
	assert_near(widths.half(2) * 2.0, 10.5, 0.001, "the widest place of the run")


func test_the_width_stands_still_beside_a_junction_in_a_taper() -> void:
	var runs := chain([[200, 7.0], [200, 10.5]])
	runs[1]["points"] = PackedVector2Array([Vector2(200, 0), Vector2(215, 0), Vector2(400, 0)])
	runs.append(side_road(215.0))
	var widths := widths_of(runs)
	assert_near(widths.half_at(1, 9.0), widths.half_at(1, 21.0), 0.001)
	assert_near(widths.half_at(1, 80.0) * 2.0, 10.5, 0.001)


func test_a_taper_runs_on_where_the_way_is_split() -> void:
	var widths := widths_of(chain([[200, 7.0], [6, 14.0], [200, 14.0]]))
	assert_near(widths.half_at(1, 6.0), widths.half_at(2, 0.0), 0.001)
	assert_true(widths.half_at(1, 6.0) * 2.0 < 8.0)
	assert_near(widths.half_at(2, 24.5) * 2.0, 14.0, 0.001)


func test_a_bridge_keeps_one_width_and_the_road_meets_it() -> void:
	var runs := chain([[200, 7.0], [30, 10.5], [200, 7.0]])
	runs[1]["flags"] = RoadGeometry.FLAG_BRIDGE
	var widths := widths_of(runs)
	assert_false(widths.is_tapered(1))
	assert_near(widths.half_at(0, 200.0), widths.half_at(1, 0.0), 0.001)
	assert_near(widths.half_at(2, 0.0), widths.half_at(1, 30.0), 0.001)


func test_both_carriageways_begin_as_wide_as_the_road_they_split_from() -> void:
	var one_way := RoadGeometry.FLAG_ONEWAY
	var runs := chain([[200, 14.0]])
	for z: float in [12.0, -14.0]:
		var points := PackedVector2Array([Vector2(200, 0), Vector2(240, z), Vector2(400, z)])
		runs.append({"class": 2, "width": 7.0, "flags": one_way, "points": points})
	var widths := widths_of(runs)
	assert_false(widths.is_tapered(0))
	for run in [1, 2]:
		assert_near(widths.half_at(run, 0.0) * 2.0, 14.0, 0.001, "run %d" % run)
		assert_near(widths.half_at(run, 60.0) * 2.0, 7.0, 0.001, "run %d" % run)


func test_the_data_and_two_builds_stay_the_same() -> void:
	var runs := chain([[200, 7.0], [60, 10.5], [200, 0.0]])
	var grid := grid_of(runs)
	var a := RoadDrawnWidths.of(grid)
	assert_eq(grid.roads().run_width_m(2, RoadRibbons.styles()), 8.5)
	assert_true(a == RoadDrawnWidths.of(grid), "made once per map")
	var b := widths_of(runs)
	for run in 3:
		assert_eq(a.stations(run), b.stations(run))


func test_the_ribbon_follows_the_taper_in_every_chunk() -> void:
	MapScale.apply_map_id(&"suwalki_tactical")
	var runs := chain([[200, 7.0], [60, 10.5], [200, 7.0]])
	runs.append(side_road(260.0))
	var grid := grid_of(runs)
	var widths := RoadDrawnWidths.of(grid)
	var whole := RoadRibbons.mesh(grid)
	var custom: PackedFloat32Array = whole["custom1"]
	var uv: PackedVector2Array = whole["uv"]
	var seen := 0
	for v in uv.size():
		if custom[4 * v + 3] == 0.0 and absf(uv[v].y) > 1.0:
			var wide := custom[4 * v]
			var edge := absf(uv[v].y)
			assert_true(absf(edge - wide) < 0.01 or absf(edge - wide - custom[4 * v + 1]) < 0.01)
			seen += 1
	assert_true(seen > 100)
	assert_near(widths.half(1), 5.25, 0.001)
	var index := RoadRibbonChunks.new(grid)
	var triangles := 0
	for x in range(-1, 5):
		for z in range(-1, 2):
			var part := index.plan(Vector2.ZERO, 1.0, Vector2i(x, z))
			triangles += (part["indices"] as PackedInt32Array).size()
	assert_eq(triangles, (whole["indices"] as PackedInt32Array).size())


func test_a_short_carriageway_between_two_splits_narrows_and_widens_without_steps() -> void:
	# 14 m road, two 36 m one-way carriageways, 14 m road: the tapers of both splits overlap.
	var runs := chain([[200, 14.0]])
	for z: float in [6.0, -6.0]:
		var points := PackedVector2Array(
			[Vector2(200, 0), Vector2(210, z), Vector2(225, z), Vector2(235, 0)]
		)
		runs.append({"class": 2, "width": 7.0, "flags": RoadGeometry.FLAG_ONEWAY, "points": points})
	runs.append(
		{
			"class": 2,
			"width": 14.0,
			"points": PackedVector2Array([Vector2(235, 0), Vector2(435, 0)])
		}
	)
	var widths := widths_of(runs)
	for run in [1, 2]:
		var along: PackedFloat32Array = widths.sections(run)[1]
		assert_near(widths.half_at(run, 0.0) * 2.0, 14.0, 0.001)
		assert_near(widths.half_at(run, along[along.size() - 1]) * 2.0, 14.0, 0.001)
		var least := INF
		for k in range(1, along.size()):
			var here := widths.half_at(run, along[k]) * 2.0
			var before := widths.half_at(run, along[k - 1]) * 2.0
			assert_true(
				absf(here - before) <= 0.15 + 0.001,
				"%.2f to %.2f at %.1f" % [before, here, along[k]]
			)
			least = minf(least, here)
		assert_true(least < 11.0, "narrower between them: %.2f" % least)


## A house of 10 x 10 m from (`x`, `z`).
static func house(x: float, z: float) -> BuildingGeometry:
	return preload("res://tests/unit/test_town_paving.gd").buildings_of([Rect2(x, z, 10, 10)])


func test_a_road_grows_only_up_to_a_building() -> void:
	# The untagged middle takes the 7 m of its street; a house stands 3 m from its centre line.
	var runs := chain([[100, 7.0], [80, 0.0], [120, 7.0]], 4)
	var grid := grid_of(runs)
	grid.set_buildings(house(140, 3.0))
	var widths := RoadDrawnWidths.of(grid)
	assert_near(widths.level(1), 2.9, 0.03)
	assert_near(widths.half_at(0, 20.0), 3.5, 0.001, "the others keep theirs")
	assert_near(widths.half_at(0, 100.0), widths.half_at(1, 0.0), 0.001, "and meet it")
	# Closer than its own 4.5 m: it stays as it is in the data.
	grid = grid_of(runs)
	grid.set_buildings(house(140, 1.5))
	assert_near(RoadDrawnWidths.of(grid).level(1), 2.25, 0.001)


func test_a_taper_beside_a_building_lies_on_the_other_road() -> void:
	# Behind the junction the narrow road would begin at 10.5 m, a house stands 4 m off.
	var runs := chain([[200, 10.5], [200, 7.0]])
	runs.append(side_road(200.0))
	var grid := grid_of(runs)
	grid.set_buildings(house(205, -14.0))
	var widths := RoadDrawnWidths.of(grid)
	assert_near(widths.half_at(1, 0.0), 3.5, 0.001)
	assert_near(widths.half_at(0, 200.0), 3.5, 0.001)
	assert_near(widths.half_at(0, 100.0), 5.25, 0.001)
