extends TestCase
## The water look data (TASK-223i): colours per type, flow speed from the current, the bank
## reflection binding.


func test_the_shipped_look_is_valid() -> void:
	var look := WaterLookSettings.shipped()
	assert_true(look != null)
	assert_eq(look.problem(), "")


func test_rivers_are_olive_brown_lakes_blue_green_ponds_green() -> void:
	var look := WaterLookSettings.shipped()
	assert_true(look.river_shallow.g > look.river_shallow.r, "river: green-dominant olive / tea")
	assert_true(look.river_shallow.r > look.lake_shallow.r, "river: warmer than the lake")
	assert_true(look.lake_shallow.b >= look.lake_shallow.r, "lake: blue-green")
	assert_true(look.lake_deep.get_luminance() < look.lake_shallow.get_luminance(), "deep darker")
	assert_true(look.pond_shallow.g > look.pond_shallow.b, "pond: green")


func test_ripple_speed_follows_the_current_within_its_limits() -> void:
	var look := WaterLookSettings.shipped()
	assert_eq(look.ripple_speed(0.0), look.flow_min)
	assert_true(look.ripple_speed(0.8) > look.ripple_speed(0.3), "faster in a faster reach")
	assert_eq(look.ripple_speed(50.0), look.flow_max)


func test_a_small_still_body_is_a_pond() -> void:
	var look := WaterLookSettings.shipped()
	assert_true(look.is_pond(2000.0))
	assert_false(look.is_pond(500000.0))


func test_the_reach_plan_carries_the_current_per_vertex() -> void:
	var reach := WaterNetwork.Reach.new()
	reach.points = PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(200, 0)])
	reach.width = PackedFloat32Array([4.0, 4.0, 4.0])
	reach.surface = PackedFloat32Array([10.0, 9.9, 9.8])
	reach.current = PackedFloat32Array([0.2, 0.6, 1.0])
	var plan := WaterSurfaces.reach_plan(reach, WaterBankSettings.shipped())
	var current: PackedFloat32Array = plan["current"]
	assert_eq(current.size(), (plan["points"] as PackedVector2Array).size())
	assert_true(absf(current[0] - 0.2) < 1e-5)
	assert_eq(current[current.size() - 1], 1.0)
	for i in range(1, current.size()):
		assert_true(current[i] >= current[i - 1] - 1e-5, "current rises with the data")


func test_quality_switch_for_reflections() -> void:
	assert_true(GraphicsQuality.features(GraphicsQuality.Level.HIGH)["water_reflections"])
	assert_false(GraphicsQuality.features(GraphicsQuality.Level.LOW)["water_reflections"])


func test_bind_forest_turns_the_reflection_on_only_with_a_mask_and_quality() -> void:
	var root := Node3D.new()
	var instance := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.BACK])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var shader_material := ShaderMaterial.new()
	mesh.surface_set_material(0, shader_material)
	instance.mesh = mesh
	root.add_child(instance)
	var mask := Image.create(4, 4, false, Image.FORMAT_L8)
	WaterSurfaces.bind_forest(root, mask, Rect2(0, 0, 10, 10), {"water_reflections": false})
	assert_true(shader_material.get_shader_parameter(&"bank_reflection") == null)
	WaterSurfaces.bind_forest(root, null, Rect2(0, 0, 10, 10), {})
	assert_true(shader_material.get_shader_parameter(&"bank_reflection") == null)
	WaterSurfaces.bind_forest(root, mask, Rect2(0, 0, 10, 10), {})
	assert_true(shader_material.get_shader_parameter(&"bank_reflection") == true)
	root.free()
