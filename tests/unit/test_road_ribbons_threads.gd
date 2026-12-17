extends TestCase
## The road ribbon of a dense street grid built on worker threads (TASK-266) is the same mesh as
## built in one pass: strips, junction patches and bridge sites are made in blocks and joined in
## order.

const Fixtures := preload("res://tests/fixtures.gd")
## Streets per side of the grid: (SIDE - 1) * SIDE * 2 runs between SIDE * SIDE crossings, more
## than one worker block of runs, junction nodes and patches.
const SIDE := 24
const GAP_M := 60.0


static func _street_grid() -> HexGrid:
	var roads := RoadGeometry.new()
	var way := 1
	for line in SIDE:
		for k in SIDE - 1:
			for across in 2:
				var a := Vector2(k * GAP_M, line * GAP_M)
				var b := Vector2((k + 1) * GAP_M, line * GAP_M)
				# A gentle kink, so the courses get fillets.
				var mid := (a + b) * 0.5 + Vector2(0.0, 3.0 * sin(way))
				var pts := PackedVector2Array([a, mid, b])
				if across == 1:
					for i in pts.size():
						pts[i] = Vector2(pts[i].y, pts[i].x)
				roads.run_way_ids.append(way)
				roads.run_starts.append(0)
				roads.run_sizes.append(pts.size())
				roads.run_classes.append(1 + way % 6)
				roads.run_surfaces.append(way % 3)
				roads.run_widths.append(0.0)
				roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
				roads.run_flags.append(0)
				roads.run_layers.append(0)
				roads.run_points.append_array(pts)
				way += 1
	var grid := Fixtures.plains_grid(2)
	grid.set_roads(roads)
	return grid


func after_each() -> void:
	MapScale.reset()


func test_the_threaded_mesh_is_the_same_mesh() -> void:
	var grid := _street_grid()
	var joins := RoadRibbons.junctions(grid)
	assert_true(
		(joins["patches"] as Array).size() > RoadRibbons.PATCH_BLOCK,
		"%d patches" % (joins["patches"] as Array).size()
	)
	assert_true(grid.roads().run_count() > RoadRibbons.RUN_BLOCK)
	var alone := RoadRibbons.mesh(grid, [], false)
	var pooled := RoadRibbons.mesh(grid, [], true)
	for key: String in alone:
		assert_eq(pooled[key], alone[key], key)


func test_threaded_junctions_are_the_same_junctions() -> void:
	var grid := _street_grid()
	var alone := RoadRibbons.junctions(grid, false)
	var pooled := RoadRibbons.junctions(grid, true)
	assert_true(
		(alone["cuts"] as Dictionary).size() > RoadJunctions.NODE_BLOCK / 2, "enough junctions"
	)
	assert_eq(pooled["cuts"], alone["cuts"])
	assert_eq(pooled["tangents"], alone["tangents"])
	assert_eq(pooled["patches"], alone["patches"])
