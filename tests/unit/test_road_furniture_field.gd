extends TestCase
## The GPU half of the road furniture (TASK-218a, ADR 0042): meshes, the stretch texture, the
## shader's twin of RoadFurnitureItems, the sign atlas and the chunk layer on a small map.

const Fixtures := preload("res://tests/fixtures.gd")


func before_each() -> void:
	pass


func after_each() -> void:
	VisualScale.reset()
	MapScale.reset()


func _roads(runs: Array[Dictionary]) -> RoadGeometry:
	var roads := RoadGeometry.new()
	var way := 100
	for run in runs:
		var pts: PackedVector2Array = run["points"]
		roads.run_way_ids.append(way)
		way += 1
		roads.run_starts.append(0)
		roads.run_sizes.append(pts.size())
		roads.run_classes.append(run["class"])
		roads.run_surfaces.append(1)
		roads.run_widths.append(0.0)
		roads.run_width_sources.append(RoadGeometry.WidthSource.CLASS_DEFAULT)
		roads.run_flags.append(0)
		roads.run_layers.append(0)
		roads.run_points.append_array(pts)
	return roads


func _grid() -> HexGrid:
	var grid := Fixtures.plains_grid(4)
	(
		grid
		. set_roads(
			_roads(
				[
					{
						"points": PackedVector2Array([Vector2(20, 100), Vector2(520, 100)]),
						"class": 1
					},
				]
			)
		)
	)
	return grid


func test_every_mesh_is_small_and_the_sign_has_a_plate() -> void:
	var rules := RoadFurnitureRules.load_default()
	for kind in RoadFurnitureRules.KIND_COUNT:
		var mesh := RoadFurnitureMeshes.mesh_of(kind, rules)
		var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		assert_true(
			vertices.size() > 0 and vertices.size() / 3 < 300,
			"kind %d: %d" % [kind, vertices.size() / 3]
		)
	var colours: PackedColorArray = (
		RoadFurnitureMeshes
		. mesh_of(RoadFurnitureRules.Kind.SIGN, rules)
		. surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	)
	var plate := 0
	for c in colours:
		plate += 1 if c.a > 0.5 else 0
	assert_eq(plate, 6, "one plate quad")


func test_sign_atlas_draws_every_tile() -> void:
	var image := RoadSignAtlas.image()
	assert_eq(
		image.get_size(),
		Vector2i(
			RoadSignAtlas.TILE * RoadSignAtlas.COLUMNS, RoadSignAtlas.TILE * RoadSignAtlas.ROWS
		)
	)
	for type in RoadFurnitureRules.SignType.size():
		var cx := (type % RoadSignAtlas.COLUMNS) * RoadSignAtlas.TILE + RoadSignAtlas.TILE / 2
		var cy := (type / RoadSignAtlas.COLUMNS) * RoadSignAtlas.TILE + RoadSignAtlas.TILE / 2
		assert_true(image.get_pixel(cx, cy).a > 0.99, "tile %d has a picture in its middle" % type)


func test_texture_holds_every_stretch_with_its_instance_range() -> void:
	var rules := RoadFurnitureRules.load_default()
	var line := PackedVector2Array([Vector2(0, 0), Vector2(500, 0)])
	var runs: Array[Dictionary] = [
		{"line": line, "class": 1, "half_m": 3.75, "verge_m": 1.5, "bridge": false}
	]
	var slices := RoadFurniturePlanner.new(rules, runs).plan_rect(Rect2(-50, -50, 600, 100))
	var packed := RoadFurnitureTexture.pack(
		slices, RoadFurnitureRules.Kind.GUARDRAIL, rules, 1.0, Callable()
	)
	assert_eq(
		packed["instances"], RoadFurniturePlanner.counts(slices)[RoadFurnitureRules.Kind.GUARDRAIL]
	)
	var data: PackedFloat32Array = packed["data"]
	assert_eq(data.size(), packed["height"] * RoadFurnitureTexture.WIDTH * 4)
	# The second stretch starts after the first's instances.
	assert_eq(data[RoadFurnitureTexture.HEADER_TEXELS * 4 + 2], data[3])
	var none := RoadFurnitureTexture.pack(
		slices, RoadFurnitureRules.Kind.ZEBRA, rules, 1.0, Callable()
	)
	assert_eq(none["instances"], 0)


func test_the_reference_hash_has_fixed_values_the_shader_twin_must_reproduce() -> void:
	# Pinned numbers: road_furniture.gdshader computes the same through forest_tile_seed /
	# forest_unit (the shared forest_hash include), so a change of either side shows here.
	var salt := RoadFurnitureItems.salt_of(RoadFurnitureRules.new(), RoadFurnitureRules.Kind.SIGN)
	assert_eq(salt, 0x7D10 + 3)
	var h := RoadFurnitureItems.cell_hash(12345, 3, 17, salt)
	assert_eq(h, 394364979)
	assert_true(absf(VegetationHash.unit(h, RoadFurnitureItems.PART_JITTER) - 0.72813) < 1.0e-4)
	assert_true(absf(VegetationHash.unit(h, RoadFurnitureItems.PART_SIGN) - 0.78451) < 1.0e-4)
	var slice := {"run": 3, "cell0": 10, "s_first": 5.0, "step": 40.0, "jitter_m": 8.0}
	assert_true(absf(RoadFurnitureItems.item_s(slice, 7, 12345, salt) - 286.82507) < 1.0e-3)


func test_field_exists_only_with_roads() -> void:
	var grid := _grid()
	assert_true(RoadFurnitureField.active(grid))
	assert_false(RoadFurnitureField.active(Fixtures.plains_grid(2)), "no roads")
	var field := RoadFurnitureField.new()
	assert_false(
		field.setup(Fixtures.plains_grid(2), Rect2(), Callable(), Callable(), null, null, null, 1)
	)
	field.free()


func test_chunk_layer_builds_nodes_and_reports_counts_in_the_manager_stats() -> void:
	var grid := _grid()
	var field := RoadFurnitureField.new()
	var area := Rect2(-10, -10, 20, 20)
	var ground := func(_x: float, _z: float) -> float: return 0.0
	assert_true(field.setup(grid, area, ground, ground, null, null, null, 7))
	var layer := field.chunk_layer()
	var plan: Variant = layer.plan(Vector2i(0, 0))
	assert_true(
		plan is Dictionary and not (plan as Dictionary).is_empty(), "the road lies in chunk 0, 0"
	)
	layer.build_chunk.call(Vector2i(0, 0), plan)
	assert_true(field.get_child_count() >= 2 + 7, "warm-ups, guardrail and sign")
	var manager := ChunkManager.new()
	manager.register(layer)
	var stats: Dictionary = manager.stats()[RoadFurnitureField.LAYER]
	assert_true(stats["guardrail"] > 100, "guardrail items: %d" % stats["guardrail"])
	assert_true(stats.has("sign") and stats.has("light") and stats.has("draws"))
	assert_true(stats["draws"] >= 2)
	layer.free_chunk.call(Vector2i(0, 0))
	assert_eq(field.get_child_count(), RoadFurnitureRules.KIND_COUNT, "only the warm-ups stay")
	field.free()


func test_every_street_set_and_yard_variant_reaches_its_shape() -> void:
	# road_furniture.gdshader keeps the vertices whose UV.x is the stretch's param (texel 2).
	var rules := RoadFurnitureRules.load_default()
	var code: String = RoadFurnitureField.SHADER.code
	assert_true(code.contains("is_set && int(UV.x + 0.5) != int(h2.x)"), "the variant cut")
	for item in TownFurniture.DRAWN.size():
		var kind: int = TownFurniture.DRAWN[item][0]
		if kind not in TownFurniture.SMALL_KINDS:
			continue
		var variant: int = TownFurniture.DRAWN[item][1]
		var slice := TownFurniture.slice_of(
			{"item": item, "position": Vector2(10, 20), "dir": Vector2.RIGHT, "lift": 0.0}
		)
		var packed := RoadFurnitureTexture.pack([slice], kind, rules, 1.0, Callable())
		assert_eq(int(packed["data"][8]), variant, "param of item %d" % item)
		var mesh := RoadFurnitureMeshes.mesh_of(kind, rules)
		var drawn := 0
		for uv: Vector2 in mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]:
			drawn += 1 if int(uv.x + 0.5) == variant else 0
		assert_true(drawn > 0, "item %d has no shape" % item)
