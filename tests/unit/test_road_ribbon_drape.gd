extends TestCase
## The real-road ribbon of a MapView (TASK-266) lies on the near mesh's triangles over the exact
## ground: each vertex is the LatticeDrape height (near lattice, TerrainSurface.ground_height)
## plus its class lift; the bridges and the hex ribbons keep the exact ground. Since TASK-275b the
## ribbon is built per chunk (RoadRibbonField) with the same heights.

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


## TASK-275b: the ribbon is the road_ribbons chunk layer; every chunk vertex has the height the
## whole-cut ribbon's LatticeDrape gives that point (the runs cross the chunk borders x = 0, z = 0,
## so near-lattice vertices shared by two chunks are sampled in both).
func test_road_vertices_lie_on_the_near_mesh_triangles_of_the_exact_ground() -> void:
	var field := _shared.road_ribbons()
	assert_true(field != null, "the road ribbon layer exists")
	var nodes := field.chunk_nodes()
	assert_true(nodes.size() >= 2, "%d road chunks" % nodes.size())
	var data := RoadRibbons.mesh(_shared._grid)
	var points: PackedVector2Array = data["points"]
	var lifts: PackedFloat32Array = data["lift"]
	var uv: PackedVector2Array = data["uv"]
	var surface := _shared.surface()
	var origin := _shared.terrain().lattice.origin
	var draped := LatticeDrape.drape(
		points, surface.ground_height, origin, TerrainNear.STEP, 0.0, false
	)
	var want := {}
	for k in points.size():
		# Rounded as the vertex is (float32 height + lift).
		want[_key(points[k], uv[k])] = Vector3(0.0, draped[k].y + lifts[k], 0.0).y
	var off_exact := 0
	var triangles := 0
	for node in nodes:
		var arrays := node.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var node_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		triangles += (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
		for k in vertices.size():
			var v := vertices[k]
			var key := _key(Vector2(v.x, v.z), node_uv[k])
			assert_true(want.has(key), "vertex %d of %s is a whole-cut vertex" % [k, node.name])
			assert_eq(v.y, float(want.get(key, NAN)), "vertex %d of %s" % [k, node.name])
			if absf(v.y - surface.ground_height(v.x, v.z)) > 0.02:
				off_exact += 1
	assert_eq(triangles, (data["indices"] as PackedInt32Array).size() / 3, "every triangle once")
	# On bent ground the triangles are not the exact surface everywhere (else the test proves nothing).
	assert_true(off_exact > 0, "the lattice drape differs from the exact ground somewhere")


static func _key(p: Vector2, uv: Vector2) -> PackedByteArray:
	return PackedFloat32Array([p.x, p.y, uv.x, uv.y]).to_byte_array()


func test_the_road_build_breakdown_is_recorded() -> void:
	for key: String in ["sites", "roads", "bridges"]:
		assert_true(FeatureRibbons.stats.has(key), key)
	var layer: Dictionary = _shared.chunks().stats()[RoadRibbonField.LAYER]
	assert_true(int(layer["live"]) > 0, "road chunks built")
	assert_true(float(layer["plan_ms"]) > 0.0, "their plan time is counted")
