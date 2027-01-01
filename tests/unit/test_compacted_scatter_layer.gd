extends TestCase
## The shared compute-compacted scatter layer (TASK-236, ADR 0036 decision 6): the frustum rejection
## with the sun's margin (ScatterCull, the twin of scatter_compute.gdshaderinc), the std430 blocks
## described as data (Std430Block: offsets, bytes, the GLSL text the shaders carry), the common
## parameter block, the polyline placement (ScatterPolyline with a sample type in a test fixture)
## and the near shrubs' lists. The compute passes themselves need a GPU: here they must compile.

const SAMPLE_SHADER := "res://tests/fixtures/scatter_polyline_sample.glsl"
const COMPUTE_INCLUDE := "res://assets/shaders/scatter_compute.gdshaderinc"
const POLYLINE_INCLUDE := "res://assets/shaders/scatter_polyline.gdshaderinc"
## The sample type of the fixture shader: marker posts (spacing, jitter, offset, height, salts).
const POST_SPACING := 25.0
const POST_JITTER := 0.3
const POST_OFFSET := 3.0
const POST_SALT := 0x1234
const POST_SIDE_SALT := 0x1235


static func _camera() -> Camera3D:
	var camera := Camera3D.new()
	camera.fov = 60.0
	camera.near = 0.05
	camera.far = 4000.0
	# Looking north (-Z) from 10 m up, tilted down.
	camera.transform = Transform3D(Basis.from_euler(Vector3(deg_to_rad(-20.0), 0.0, 0.0)))
	camera.transform.origin = Vector3(0.0, 10.0, 0.0)
	return camera


## The frustum planes of a camera keep what is in front of it and drop what is behind or off to a
## side (Godot's plane convention: outward normals).
func test_the_frustum_keeps_items_in_front_and_drops_items_behind_or_aside() -> void:
	var camera := _camera()
	var planes := ScatterCull.planes_from(
		camera.transform, camera.fov, 16.0 / 9.0, camera.near, camera.far
	)
	assert_eq(planes.size(), 6)
	var none := Vector3.ZERO
	assert_true(ScatterCull.in_view(Vector3(0.0, 0.0, -50.0), 1.0, none, planes), "ahead")
	assert_false(ScatterCull.in_view(Vector3(0.0, 0.0, 50.0), 1.0, none, planes), "behind")
	assert_false(ScatterCull.in_view(Vector3(-200.0, 0.0, -50.0), 1.0, none, planes), "left")
	assert_false(ScatterCull.in_view(Vector3(200.0, 0.0, -50.0), 1.0, none, planes), "right")
	assert_false(ScatterCull.in_view(Vector3(0.0, 0.0, -5000.0), 1.0, none, planes), "too far")
	# A big sphere off the side still touches it.
	assert_true(ScatterCull.in_view(Vector3(-120.0, 0.0, -50.0), 100.0, none, planes), "big")
	# Headless the camera has no viewport: planes_of falls back to the same planes.
	assert_eq(ScatterCull.planes_of(camera).size(), 6)
	camera.free()


## An item just outside the picture whose shadow falls into it is kept (no shadow pop when the
## camera turns); one whose shadow falls away from the picture is dropped.
func test_the_shadow_sweep_keeps_items_whose_shadow_falls_into_the_view() -> void:
	# A camera at the origin looking north, frustum from planes built by hand: the left plane only
	# (x < -10 is out), so the test is exact.
	var planes := PackedVector4Array([Vector4(-1.0, 0.0, 0.0, 10.0)])
	var item := Vector3(-12.0, 5.0, -50.0)
	assert_false(ScatterCull.in_view(item, 1.0, Vector3.ZERO, planes), "no shadow: out")
	# The sun low in the west (towards -X): the shadow falls east, into the view.
	var west_sun := Vector3(-1.0, 0.3, 0.0).normalized()
	var sweep := ScatterCull.shadow_per_height(west_sun) * 10.0
	assert_true(sweep.x > 0.0, "the light travels east")
	assert_true(ScatterCull.in_view(item, 1.0, sweep, planes), "its shadow is in view")
	# The sun in the east: the shadow falls west, further out.
	var east_sweep := ScatterCull.shadow_per_height(Vector3(1.0, 0.3, 0.0).normalized()) * 10.0
	assert_false(ScatterCull.in_view(item, 1.0, east_sweep, planes), "its shadow is out too")
	# The sweep's length is the shadow of the item's height: height / sin(elevation).
	var length := ScatterCull.shadow_per_height(west_sun).length()
	assert_true(is_equal_approx(length, 1.0 / west_sun.y))


## The shader's rejection is the reference's expression, and the bounding sphere is the same.
func test_the_shader_rejection_is_the_reference_expression() -> void:
	var text := FileAccess.get_file_as_string(COMPUTE_INCLUDE)
	assert_true(text.contains("float d = dot(p.xyz, centre) - p.w;"))
	assert_true(text.contains("if (d + min(0.0, dot(p.xyz, sweep)) > radius) {"))
	assert_true(
		text.contains("float radius = sqrt(half_height * half_height + half_width * half_width);")
	)
	var sphere := ScatterCull.sphere(Vector3(1.0, 2.0, 3.0), 4.0, 1.5)
	assert_eq(sphere, Vector4(1.0, 4.0, 3.0, sqrt(4.0 + 2.25)))


## std430: scalars align to 4, vec2 to 8, vec3 / vec4 to 16; arrays of scalars have a stride of 4,
## of vec2 8, of vec3 16; the block's size rounds up to its widest member.
func test_std430_offsets_follow_the_layout_rules() -> void:
	var block := (
		Std430Block
		. new(
			[
				[&"a", "float"],
				[&"b", "vec2"],
				[&"c", "float", 3],
				[&"d", "vec3"],
				[&"e", "float"],
				[&"f", "vec3", 2],
				[&"g", "bool"],
				[&"h", "ivec2"],
				[&"i", "vec4", 2],
			]
		)
	)
	assert_eq(block.offset(&"a"), 0)
	assert_eq(block.offset(&"b"), 8)
	assert_eq(block.offset(&"c"), 16)
	assert_eq(block.offset(&"d"), 32)
	assert_eq(block.offset(&"e"), 44)
	assert_eq(block.offset(&"f"), 48)
	assert_eq(block.offset(&"g"), 80)
	assert_eq(block.offset(&"h"), 88)
	assert_eq(block.offset(&"i"), 96)
	assert_eq(block.size, 128)
	var bytes := block.pack(
		func(name: StringName) -> Variant:
			match name:
				&"b":
					return Vector2(1.5, 2.5)
				&"c":
					return PackedFloat32Array([7.0, 8.0])
				&"f":
					return PackedVector3Array([Vector3.ONE, Vector3(4.0, 5.0, 6.0)])
				&"g":
					return true
				&"h":
					return Vector2i(-3, 9)
			return null
	)
	assert_eq(bytes.size(), 128)
	assert_eq(bytes.decode_float(12), 2.5)
	assert_eq(bytes.decode_float(20), 8.0)
	assert_eq(bytes.decode_float(24), 0.0, "missing array element")
	assert_eq(bytes.decode_float(64 + 8), 6.0)
	assert_eq(bytes.decode_u32(80), 1)
	assert_eq(bytes.decode_s32(88), -3)
	assert_true(block.glsl("X", 3).contains("\tfloat c[3];\n\tvec3 d;"))


## The compute passes carry the declaration of their block as generated from the data: the shrubs'
## block (ShrubField.RULES_FIELDS) is the text of shrub_cells.glsl, and its values are the near
## shrub material's parameters.
func test_the_shrub_pass_declares_the_block_the_field_packs() -> void:
	var text := FileAccess.get_file_as_string(ShrubField.SHADER_CELLS)
	assert_true(text.contains(ShrubField.rules_block().glsl("ShrubRules", 3)), "block text")
	for n in ShrubField.RULES_TEXTURES.size():
		var binding := CompactedScatterLayer.TEXTURE_BINDING + n
		var line := (
			"layout(set = 0, binding = %d) uniform sampler2D %s;"
			% [binding, ShrubField.RULES_TEXTURES[n]]
		)
		assert_true(text.contains(line), line)
	var material := ShaderMaterial.new()
	material.set_shader_parameter(&"shrub_seed", 0xFFFFFFF0)
	material.set_shader_parameter(&"mesh_reach", 0.25)
	material.set_shader_parameter(&"use_near", true)
	var block := ShrubField.rules_block()
	var bytes := block.pack_material(material, {&"damage_depth_max": 0.75})
	assert_eq(bytes.decode_u32(block.offset(&"shrub_seed")), 0xFFFFFFF0)
	assert_eq(bytes.decode_float(block.offset(&"mesh_reach")), 0.25)
	assert_eq(bytes.decode_u32(block.offset(&"use_near")), 1)
	assert_eq(bytes.decode_float(block.offset(&"damage_depth_max")), 0.75)


## TASK-246: the per-kind size tables reach the pass element by element (std430: vec2 stride 8,
## float stride 4), in the order the shader declares them.
func test_the_shrub_block_carries_every_kind_size() -> void:
	var text := FileAccess.get_file_as_string(ShrubField.SHADER_CELLS)
	var a := text.find("\tvec2 kind_heights[6];\n\tfloat kind_width_share[6];")
	assert_true(a > 0, "the declaration")
	var material := ShaderMaterial.new()
	var heights := PackedVector2Array()
	var widths := PackedFloat32Array()
	for k in ShrubRules.KIND_COUNT:
		heights.append(Vector2(0.1 + k, 0.2 + k))
		widths.append(0.5 + k)
	material.set_shader_parameter(&"kind_heights", heights)
	material.set_shader_parameter(&"kind_width_share", widths)
	var block := ShrubField.rules_block()
	var bytes := block.pack_material(material, {})
	var at := block.offset(&"kind_heights")
	var width_at := block.offset(&"kind_width_share")
	assert_eq(at % 8, 0, "vec2 aligned")
	assert_eq(width_at, at + 8 * ShrubRules.KIND_COUNT, "no padding between the tables")
	for k in ShrubRules.KIND_COUNT:
		assert_true(absf(bytes.decode_float(at + 8 * k) - heights[k].x) < 1.0e-6, str(k))
		assert_true(absf(bytes.decode_float(at + 8 * k + 4) - heights[k].y) < 1.0e-6, str(k))
		assert_true(absf(bytes.decode_float(width_at + 4 * k) - widths[k]) < 1.0e-6, str(k))


## Every compute pass of a compacted layer compiles (glslang at import).
func test_the_compute_passes_compile() -> void:
	for path in [ForestFullTrees.SHADER_PATH, ShrubField.SHADER_CELLS, SAMPLE_SHADER]:
		var file := load(path) as RDShaderFile
		assert_true(file != null, "%s imported" % path)
		if file != null:
			assert_eq(file.get_spirv().compile_error_compute, "", path)


## A model with a shadow mesh gets a second node on the same list (TASK-342): the model casts no
## shadow, the second is drawn in the shadow passes only.
func test_a_shadow_mesh_draws_the_same_list() -> void:
	var layer := CompactedScatterLayer.new()
	var parent := Node3D.new()
	var light := BoxMesh.new()
	var material := StandardMaterial3D.new()
	var models: Array = [
		{"mesh": BoxMesh.new(), "material": material, "capacity": 10, "name": "a"},
		{
			"mesh": BoxMesh.new(),
			"material": material,
			"capacity": 20,
			"name": "b",
			"shadow_mesh": light
		},
	]
	layer.setup(parent, SAMPLE_SHADER, models, 64, Callable())
	assert_eq(layer.capacities(), PackedInt32Array([10, 20]), "no list of its own")
	assert_eq(layer.nodes().size(), 3)
	var casts: Array = layer.nodes().map(func(n: MultiMeshInstance3D) -> int: return n.cast_shadow)
	assert_eq(
		casts,
		[
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
			GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,
		]
	)
	var shadow := layer.nodes()[2]
	assert_eq(shadow.multimesh.mesh, light)
	assert_eq(shadow.multimesh.instance_count, 20)
	assert_eq(shadow.material_override, material)
	layer._counts = PackedInt32Array([0, 1])
	layer._limit_instances()
	assert_eq(
		shadow.multimesh.visible_instance_count, layer.nodes()[1].multimesh.visible_instance_count
	)
	layer.free_all()
	parent.free()


## The common block: the window, the camera and spacing, the view (cull on with six planes), then
## each list's capacity and first instance; its size is the include's.
func test_the_common_block_holds_window_view_and_lists() -> void:
	var layer := CompactedScatterLayer.new()
	var parent := Node3D.new()
	var mesh := BoxMesh.new()
	var material := StandardMaterial3D.new()
	var models: Array = []
	for n in 3:
		models.append({"mesh": mesh, "material": material, "capacity": 10 + n, "name": str(n)})
	layer.setup(parent, SAMPLE_SHADER, models, 64, Callable())
	assert_eq(layer.nodes().size(), 3)
	assert_eq(layer.capacities(), PackedInt32Array([10, 11, 12]))
	assert_eq(layer.nodes()[2].multimesh.instance_count, 12)
	assert_true(layer.nodes()[0].multimesh.use_custom_data)
	assert_false(layer.nodes()[0].visible, "hidden until active")
	var planes := PackedVector4Array()
	for k in 6:
		planes.append(Vector4(0.0, 0.0, 1.0, float(k)))
	layer.set_view(planes, Vector3(0.0, 1.0, 0.0))
	var b := layer.params_bytes(Vector3(1.0, 2.0, 3.0), 0.25, Rect2i(-4, 5, 30, 40))
	assert_eq(b.size(), CompactedScatterLayer.PARAMS_BYTES)
	assert_eq(b.decode_s32(0), -4)
	assert_eq(b.decode_s32(4), 5)
	assert_eq(b.decode_s32(8), 30)
	assert_eq(b.decode_s32(12), 40)
	assert_eq(b.decode_float(16), 1.0)
	assert_eq(b.decode_float(28), 0.25)
	assert_eq(b.decode_float(44), 1.0, "cull on")
	assert_eq(b.decode_float(36), -1.0, "the light falls straight down")
	assert_eq(
		b.decode_float(48 + 16 * 5 + 12),
		5.0 + CompactedScatterLayer.FRUSTUM_MARGIN_CELLS * 0.25,
		"sixth plane, widened by half a cell (jitter, a camera moving on)"
	)
	var lists := 48 + 16 * 6
	assert_eq(b.decode_u32(lists + 8), 12, "third capacity")
	assert_eq(b.decode_u32(lists + 4 * CompactedScatterLayer.MAX_LISTS + 8), 21, "third first")
	# Without planes nothing is culled.
	layer.set_view(PackedVector4Array(), Vector3.UP)
	assert_eq(layer.params_bytes(Vector3.ZERO, 1.0, Rect2i()).decode_float(44), 0.0)
	var text := FileAccess.get_file_as_string(COMPUTE_INCLUDE)
	assert_true(
		text.contains("const int SCATTER_MAX_LISTS = %d;" % CompactedScatterLayer.MAX_LISTS)
	)
	# The building mask's window rects close the block (TASK-195b), its textures at MASK_BINDING.
	var at := CompactedScatterLayer.MASK_RECTS_AT
	assert_eq(at, lists + 4 * CompactedScatterLayer.MAX_LISTS * 2)
	assert_eq(at + 32, CompactedScatterLayer.PARAMS_BYTES)
	var rects := BuildingMask.compute_rects()
	assert_eq(b.decode_float(at + 12), rects[0].w)
	assert_eq(b.decode_float(at + 16 + 8), rects[1].z)
	assert_true(text.contains("vec4 building_mask_near_rect;\n\tvec4 building_mask_far_rect;\n};"))
	for n in 2:
		assert_true(
			text.contains(
				(
					"layout(set = 0, binding = %d) uniform sampler2D %s;"
					% [CompactedScatterLayer.MASK_BINDING + n, BuildingMask.MAPS[n]]
				)
			)
		)
	layer.free_all()
	parent.free()


## The draw counts follow the counts read back, but never counts of a pass issued before a camera
## jump or of a rebuilt layer: until fresh counts arrive the whole capacity is drawn.
func test_stale_counts_never_limit_the_draw_after_a_jump() -> void:
	var layer := CompactedScatterLayer.new()
	var parent := Node3D.new()
	var models: Array = []
	for n in 2:
		models.append({"mesh": BoxMesh.new(), "material": null, "capacity": 100, "name": str(n)})
	layer.setup(parent, SAMPLE_SHADER, models, 16, Callable())
	var window := Rect2i(0, 0, 100, 100)
	assert_true(layer._jumped(Vector3.ZERO, 1.0, window), "the first pass")
	assert_false(layer._jumped(Vector3(3.0, 0.0, 0.0), 1.0, window), "a small move")
	assert_false(layer._jumped(Vector3(20.0, 0.0, 0.0), 1.0, window), "a fast pan")
	assert_true(layer._jumped(Vector3(80.0, 0.0, 0.0), 1.0, window), "a jump")
	var planes := PackedVector4Array()
	for k in 6:
		planes.append(Vector4(0.0, 0.0, 1.0, 0.0))
	layer.set_view(planes, Vector3.UP)
	assert_false(layer._jumped(Vector3(80.0, 0.0, 0.0), 1.0, window), "the first view")
	planes[0] = Vector4(1.0, 0.0, 0.0, 0.0)
	layer.set_view(planes, Vector3.UP)
	assert_true(layer._jumped(Vector3(80.0, 0.0, 0.0), 1.0, window), "a sharp turn")
	var multimesh: MultiMesh = layer.nodes()[0].multimesh
	var generation: int = layer._generation
	layer._seq = 5
	layer._fresh_from = 5
	layer._counts = PackedInt32Array()
	layer._limit_instances()
	assert_eq(multimesh.visible_instance_count, 100, "no counts: the whole capacity")
	layer._apply_counts(PackedInt32Array([10, 10]), generation, 4)
	assert_eq(multimesh.visible_instance_count, 100, "counts of the view before the jump")
	layer._apply_counts(PackedInt32Array([10, 10]), generation - 1, 5)
	assert_eq(multimesh.visible_instance_count, 100, "counts of an older generation")
	layer._apply_counts(PackedInt32Array([10, 10]), generation, 5)
	assert_eq(multimesh.visible_instance_count, 29, "fresh counts x 1.3 + 16")
	layer.free_all()
	assert_true(layer.nodes().is_empty())
	parent.free()


## Without a RenderingDevice (headless) a layer draws nothing and the owners keep their fallbacks.
func test_without_a_gpu_nothing_is_drawn() -> void:
	assert_false(CompactedScatterLayer.available(ShrubField.SHADER_CELLS))
	var layer := CompactedScatterLayer.new()
	var parent := Node3D.new()
	var model := {"mesh": BoxMesh.new(), "material": null, "capacity": 4, "name": "box"}
	layer.setup(parent, ShrubField.SHADER_CELLS, [model], 16, Callable())
	layer.set_active(true)
	assert_false(layer.gpu())
	assert_false(layer.nodes()[0].visible)
	layer.free_all()
	parent.free()


## The window around a point holds every cell whose centre lies within reach of it.
func test_the_window_covers_the_disk_of_reach() -> void:
	var spacing := 0.5
	var centre := Vector2(3.3, -1.7)
	var reach := 4.0
	var window := CompactedScatterLayer.window_around(centre, reach, spacing)
	for j in range(window.position.y - 2, window.end.y + 2):
		for i in range(window.position.x - 2, window.end.x + 2):
			var cell_centre := (Vector2(i, j) + Vector2(0.5, 0.5)) * spacing
			# Jittered points stay within half a cell of the centre.
			if cell_centre.distance_to(centre) < reach - spacing:
				assert_true(window.has_point(Vector2i(i, j)), "cell %d, %d" % [i, j])


## The near shrubs' lists hold every cell within the hand-over band's end (a list may get all of
## them: one variant per near chunk).
func test_a_shrub_list_holds_every_cell_of_the_band() -> void:
	var values := LookPreset.vegetation()
	var spacing := MapScale.to_units(float(values["shrub_cell_m"]))
	var reach := MapScale.to_units(float(values["shrub_mesh_range_m"]))
	var band := float(values["band_share"])
	var capacity := ShrubField.compacted_capacity(reach, band, spacing)
	var cells := PI * pow(reach * (1.0 + band) / spacing, 2.0)
	assert_true(capacity >= cells, "%d for %d cells" % [capacity, cells])
	assert_true(capacity < cells * 1.5, "%d for %d cells" % [capacity, cells])


## A polyline: the distance of every vertex along it, the point and tangent at a distance (clamped
## to the line), and the slots near a point.
func test_points_along_a_polyline() -> void:
	var points := PackedVector2Array([Vector2(0.0, 0.0), Vector2(30.0, 0.0), Vector2(30.0, -40.0)])
	assert_eq(ScatterPolyline.cumulative(points), PackedFloat32Array([0.0, 30.0, 70.0]))
	var line := ScatterPolyline.packed(points)
	assert_eq(line[2], Vector4(30.0, -40.0, 70.0, 0.0))
	assert_eq(ScatterPolyline.point_at(line, 10.0), Vector4(10.0, 0.0, 1.0, 0.0))
	assert_eq(ScatterPolyline.point_at(line, 50.0), Vector4(30.0, -20.0, 0.0, -1.0))
	assert_eq(ScatterPolyline.point_at(line, -5.0), Vector4(0.0, 0.0, 1.0, 0.0))
	assert_eq(ScatterPolyline.point_at(line, 99.0), Vector4(30.0, -40.0, 0.0, -1.0))
	# Near the far end only: the slots of the second segment.
	var window := ScatterPolyline.cell_window(line, 10.0, Vector2(35.0, -35.0), 8.0)
	assert_eq(window, Vector2i(3, 4))
	assert_eq(ScatterPolyline.cell_window(line, 10.0, Vector2(500.0, 500.0), 8.0), Vector2i.ZERO)


## The sample type of the fixture shader (marker posts): one post a slot, jittered along the line
## within its slot, `POST_OFFSET` to the left or the right of it by the slot's hash; deterministic,
## and the shader is the twin of the reference (same names, salts and expressions).
func test_the_sample_polyline_type_places_posts_along_the_line() -> void:
	var points := PackedVector2Array(
		[Vector2(0.0, 0.0), Vector2(200.0, 0.0), Vector2(200.0, 150.0)]
	)
	var line := ScatterPolyline.packed(points)
	var posts := _sample_posts(line, 7, Vector2i(0, 14))
	assert_eq(posts.size(), 14)
	var sides := {}
	for k in posts.size():
		var post: Vector4 = posts[k]
		var p := Vector2(post.x, post.y)
		# On one of the two segments, POST_OFFSET off it.
		var off := minf(
			Geometry2D.get_closest_point_to_segment(p, points[0], points[1]).distance_to(p),
			Geometry2D.get_closest_point_to_segment(p, points[1], points[2]).distance_to(p)
		)
		assert_true(absf(off - POST_OFFSET) < 1.0e-3 or k == 8, "post %d is %f off" % [k, off])
		sides[signf(post.z)] = true
	assert_eq(sides.size(), 2, "posts on both sides")
	assert_eq(_sample_posts(line, 7, Vector2i(0, 14)), posts, "deterministic")
	assert_true(_sample_posts(line, 8, Vector2i(0, 14)) != posts, "another line, other posts")
	var text := FileAccess.get_file_as_string(SAMPLE_SHADER)
	assert_true(text.contains("const uint POST_SALT = %du;" % POST_SALT))
	assert_true(text.contains("const uint POST_SIDE_SALT = %du;" % POST_SIDE_SALT))
	var include := FileAccess.get_file_as_string(POLYLINE_INCLUDE)
	assert_true(
		include.contains(
			"float s = (float(cell) + 0.5 + jitter * (veg_unit(h, 0) - 0.5)) * spacing;"
		)
	)
	assert_true(
		include.contains("return vec4(at.x + at.w * offset, at.y - at.z * offset, at.z, at.w);")
	)


## The fixture shader's posts by the reference: x, z of the post, the side (+1 left, -1 right).
static func _sample_posts(line: PackedVector4Array, line_id: int, window: Vector2i) -> Array:
	var seed_value := 4242
	var result: Array = []
	for cell in range(window.x, window.x + window.y):
		var side_hash := VegetationHash.cell_hash(
			seed_value, Vector2i(cell, line_id), POST_SIDE_SALT
		)
		var side := 1.0 if VegetationHash.unit(side_hash, 0) < 0.5 else -1.0
		var at := ScatterPolyline.slot_point(
			line,
			line_id,
			cell,
			POST_SPACING,
			POST_JITTER,
			side * POST_OFFSET,
			seed_value,
			POST_SALT
		)
		result.append(Vector4(at.x, at.y, side, 0.0))
	return result
