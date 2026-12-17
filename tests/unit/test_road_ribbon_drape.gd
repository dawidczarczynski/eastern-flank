extends TestCase
## The real-road ribbon of a MapView (TASK-266) lies on the near mesh's triangles over the exact
## ground: each vertex is the LatticeDrape height (near lattice, TerrainSurface.ground_height)
## plus its class lift; the bridges and the hex ribbons keep the exact ground.

const Fixtures := preload("res://tests/fixtures.gd")

static var _shared: MapView


static func _grid() -> HexGrid:
	var grid := Fixtures.plains_grid(4)
	for c in grid.coords():
		grid.set_elevation(c, 0.3 * c.x + 0.2 * c.y + 0.1 * (c.x * c.y % 3))
	var roads := RoadGeometry.new()
	var runs: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(-400, -30), Vector2(0, 10), Vector2(400, 60)]),
		PackedVector2Array([Vector2(0, 10), Vector2(30, -300)]),
	]
	var way := 1
	for pts in runs:
		roads.run_way_ids.append(way)
		roads.run_starts.append(0)
		roads.run_sizes.append(pts.size())
		roads.run_classes.append(way + 2)
		roads.run_surfaces.append(0)
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(0)
		roads.run_layers.append(0)
		roads.run_points.append_array(pts)
		way += 1
	grid.set_roads(roads)
	return grid


func before_all() -> void:
	var features := GraphicsQuality.features(GraphicsQuality.Level.HIGH)
	features["foliage"] = false
	_shared = Fixtures.map_view(_grid(), features)


func after_all() -> void:
	_shared.free()


func test_road_vertices_lie_on_the_near_mesh_triangles_of_the_exact_ground() -> void:
	var node := _shared._tiles_root.get_node("Roads") as MeshInstance3D
	var vertices: PackedVector3Array = node.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_true(vertices.size() > 100, "%d vertices" % vertices.size())
	var data := RoadRibbons.mesh(_shared._grid)
	var points: PackedVector2Array = data["points"]
	var lifts: PackedFloat32Array = data["lift"]
	assert_eq(points.size(), vertices.size())
	var surface := _shared.surface()
	var origin := _shared.terrain().lattice.origin
	var off_exact := 0
	for k in vertices.size():
		var p := points[k]
		var want := (
			LatticeDrape.height_at(p, surface.ground_height, origin, TerrainNear.STEP) + lifts[k]
		)
		assert_true(
			absf(vertices[k].y - want) < 1e-5, "vertex %d: %f vs %f" % [k, vertices[k].y, want]
		)
		if absf(vertices[k].y - surface.ground_height(p.x, p.y) - lifts[k]) > 1e-6:
			off_exact += 1
	# On bent ground the triangles are not the exact surface everywhere (else the test proves nothing).
	assert_true(off_exact > 0, "the lattice drape differs from the exact ground somewhere")


func test_the_road_build_breakdown_is_recorded() -> void:
	for key: String in ["sites", "road_plan", "road_drape", "road_mesh", "roads", "bridges"]:
		assert_true(FeatureRibbons.stats.has(key), key)
	assert_true(int(FeatureRibbons.stats["road_points"]) > 0)
