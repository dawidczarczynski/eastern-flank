extends TestCase
## Build time of the road ribbon mesh (TASK-202): linear in the number of cross sections.

const Fixtures := preload("res://tests/fixtures.gd")
## ~20 000 cross sections (100 runs of 800 m at 4 m) must build well inside this budget.
const RUNS := 100
const BUDGET_MS := 1500.0


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


func test_twenty_thousand_sections_build_within_the_budget() -> void:
	VisualScale.apply(VisualScale.TRUE_PRESET)
	var roads := RoadGeometry.new()
	for r in RUNS:
		var pts := PackedVector2Array()
		for k in 41:
			pts.append(Vector2(-400.0 + 20.0 * k, 30.0 * r + 5.0 * sin(k * 0.5)))
		roads.run_way_ids.append(1000 + r)
		roads.run_starts.append(0)
		roads.run_sizes.append(pts.size())
		roads.run_classes.append(1 + r % 6)
		roads.run_surfaces.append(0)
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(0)
		roads.run_layers.append(0)
		roads.run_points.append_array(pts)
	var grid := Fixtures.plains_grid(2)
	grid.set_roads(roads)
	var started := Time.get_ticks_msec()
	var data := RoadRibbons.mesh(grid)
	var elapsed := Time.get_ticks_msec() - started
	var sections := (data["points"] as PackedVector2Array).size() / 4
	assert_true(sections >= 20000, "%d sections" % sections)
	assert_true(elapsed < BUDGET_MS, "%d sections took %d ms" % [sections, elapsed])
	print("road ribbon build: %d sections, %d ms" % [sections, elapsed])
